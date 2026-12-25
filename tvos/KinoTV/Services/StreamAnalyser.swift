import Foundation
import Observation

/// Represents a single playable server or feed candidate checked by the Active Stream Analyser.
struct StreamCandidate: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let urlString: String
    let isDirectVideo: Bool
    let isBackup: Bool

    init(
        id: String = UUID().uuidString,
        label: String,
        urlString: String,
        isDirectVideo: Bool = false,
        isBackup: Bool = false
    ) {
        self.id = id
        self.label = label
        self.urlString = urlString
        self.isDirectVideo = isDirectVideo
        self.isBackup = isBackup
    }
}

enum StreamProbeState: Hashable, Sendable {
    case pending
    case checking
    case ready(latencyMs: Int)
    case winner(latencyMs: Int)
    case failed
}

struct StreamProbeSnapshot: Identifiable, Hashable, Sendable {
    let candidate: StreamCandidate
    var state: StreamProbeState
    var id: String { candidate.id }
}

/// Fast concurrent stream & server analyser for Movies, TV Shows, Anime, Sports, and Live TV.
/// Probes every candidate server in parallel and immediately selects the first healthy server
/// that responds — cancelling slower probes so playback starts as fast as possible.
@Observable
final class StreamAnalyser: @unchecked Sendable {
    private(set) var isAnalysing = false
    private(set) var currentTitle = ""
    private(set) var currentSubtitle = ""
    private(set) var snapshots: [StreamProbeSnapshot] = []
    private(set) var winningLabel: String?
    private(set) var winningLatencyMs: Int?

    /// Short-lived cache of healthy server latencies keyed by stream URL or host.
    private var winnerCache: [String: (urlString: String, latencyMs: Int, timestamp: Date)] = [:]
    private var hostLatencyMs: [String: Int] = [:]
    private var activeTask: Task<Void, Never>?

    private let cacheTTL: TimeInterval = 180
    private let probeSession: URLSession

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 3.2
        cfg.timeoutIntervalForResource = 4.2
        cfg.waitsForConnectivity = false
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept": "*/*"
        ]
        self.probeSession = URLSession(configuration: cfg)
    }

    // MARK: - Candidate Builders

    static func candidates(
        for item: MediaItem,
        season: Int = 1,
        episode: Int = 1,
        startTime: Double = 0,
        preferredServer: String = "",
        subtitleLang: String = "en",
        savedDirectURL: String? = nil,
        forceBackupFirst: Bool = false
    ) -> [StreamCandidate] {
        var list: [StreamCandidate] = []

        if !forceBackupFirst,
           let direct = savedDirectURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !direct.isEmpty,
           sanitizeURL(direct) != nil {
            list.append(StreamCandidate(
                id: "direct-\(item.uniqueKey)",
                label: "HD Direct",
                urlString: direct,
                isDirectVideo: true,
                isBackup: false
            ))
        }

        let backupURL = KinoPlayerURL.anthra(for: item, season: season, episode: episode, startTime: startTime)

        if item.kind == .anime {
            list.append(StreamCandidate(
                id: "anime-primary",
                label: "Primary HD",
                urlString: backupURL,
                isDirectVideo: false,
                isBackup: false
            ))
            return list
        }

        if forceBackupFirst {
            list.append(StreamCandidate(
                id: "alt-server",
                label: "Alternate Server",
                urlString: backupURL,
                isDirectVideo: false,
                isBackup: true
            ))
        }

        var servers = KinoPlayerURL.vidfastServers
        let cleanPref = preferredServer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanPref.isEmpty, let idx = servers.firstIndex(of: cleanPref) {
            servers.remove(at: idx)
            servers.insert(cleanPref, at: 0)
        }

        for srv in servers {
            let url = KinoPlayerURL.vidfast(
                for: item,
                season: season,
                episode: episode,
                startTime: startTime,
                server: srv,
                subtitleLang: subtitleLang
            )
            list.append(StreamCandidate(
                id: "srv-\(srv.lowercased())",
                label: srv,
                urlString: url,
                isDirectVideo: false,
                isBackup: false
            ))
        }

        if !forceBackupFirst {
            list.append(StreamCandidate(
                id: "alt-server",
                label: "Alternate Server",
                urlString: backupURL,
                isDirectVideo: false,
                isBackup: true
            ))
        }

        return list
    }

    static func candidates(for event: SportsDirectoryItem) -> [StreamCandidate] {
        var list: [StreamCandidate] = []
        let directSet = Set(event.directVideoSources.map(\.embedUrl))
        for (idx, src) in event.sources.enumerated() {
            let label = src.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Feed \(idx + 1)"
                : src.label
            list.append(StreamCandidate(
                id: "sport-\(event.id)-\(idx)",
                label: label,
                urlString: src.embedUrl,
                isDirectVideo: directSet.contains(src.embedUrl),
                isBackup: idx > 0
            ))
        }
        return list
    }

    static func candidates(directURL: String?, fallbackURL: String?, name: String) -> [StreamCandidate] {
        var list: [StreamCandidate] = []
        if let directURL = directURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !directURL.isEmpty,
           sanitizeURL(directURL) != nil {
            list.append(StreamCandidate(
                id: "live-direct-\(name)",
                label: "HD Live",
                urlString: directURL,
                isDirectVideo: true,
                isBackup: false
            ))
        }
        if let fallbackURL = fallbackURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !fallbackURL.isEmpty,
           sanitizeURL(fallbackURL) != nil,
           fallbackURL != directURL {
            list.append(StreamCandidate(
                id: "live-web-\(name)",
                label: "Live TV",
                urlString: fallbackURL,
                isDirectVideo: false,
                isBackup: true
            ))
        }
        return list
    }

    // MARK: - Control

    @MainActor
    func cancel() {
        activeTask?.cancel()
        activeTask = nil
        isAnalysing = false
        winningLabel = nil
        winningLatencyMs = nil
    }

    /// Launches a visible, super-fast parallel analysis and invokes `onWinner` with the
    /// first healthy server that responds (plus the ordered list for instant fallback switching).
    @MainActor
    func launchFastest(
        title: String,
        subtitle: String = "",
        candidates: [StreamCandidate],
        cacheKey: String? = nil,
        onWinner: @escaping @MainActor (StreamCandidate, [StreamCandidate]) -> Void
    ) {
        guard !candidates.isEmpty else { return }

        // Single candidate: no need to delay playback with an overlay
        if candidates.count == 1 {
            let only = candidates[0]
            Task { @MainActor in
                onWinner(only, [only])
            }
            return
        }

        cancel()

        // Order candidates by known fast host latency first
        let ordered = candidates.sorted { lhs, rhs in
            if lhs.isDirectVideo != rhs.isDirectVideo {
                return lhs.isDirectVideo && !rhs.isDirectVideo
            }
            let lHost = URL(string: lhs.urlString)?.host ?? ""
            let rHost = URL(string: rhs.urlString)?.host ?? ""
            let lScore = hostLatencyMs[lHost] ?? 9999
            let rScore = hostLatencyMs[rHost] ?? 9999
            return lScore < rScore
        }

        currentTitle = title
        currentSubtitle = subtitle
        winningLabel = nil
        winningLatencyMs = nil
        snapshots = ordered.map { StreamProbeSnapshot(candidate: $0, state: .checking) }
        isAnalysing = true

        activeTask = Task { [weak self] in
            guard let self else { return }
            let winner = await self.raceCandidates(ordered, cacheKey: cacheKey)
            guard !Task.isCancelled else { return }

            let chosen = winner?.candidate ?? ordered[0]
            let latency = winner?.latencyMs ?? 0

            await MainActor.run {
                self.winningLabel = chosen.label
                self.winningLatencyMs = latency > 0 ? latency : nil
                for idx in self.snapshots.indices {
                    if self.snapshots[idx].candidate.id == chosen.id {
                        self.snapshots[idx].state = .winner(latencyMs: latency)
                    }
                }
            }

            // Brief beat so the user sees the green winning server before opening immediately
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }

            // Reorder list with winner first, then fastest-ready, then remaining fallbacks
            let fallbackOrder = await MainActor.run { () -> [StreamCandidate] in
                var sorted: [StreamCandidate] = [chosen]
                let readyOnes = self.snapshots
                    .filter { $0.candidate.id != chosen.id }
                    .compactMap { snap -> (StreamCandidate, Int)? in
                        if case .ready(let ms) = snap.state { return (snap.candidate, ms) }
                        return nil
                    }
                    .sorted { $0.1 < $1.1 }
                    .map(\.0)
                sorted.append(contentsOf: readyOnes)
                let rest = ordered.filter { cand in
                    !sorted.contains { $0.id == cand.id }
                }
                sorted.append(contentsOf: rest)
                self.isAnalysing = false
                return sorted
            }

            await MainActor.run {
                onWinner(chosen, fallbackOrder)
            }
        }
    }

    // MARK: - Parallel Racing Engine

    private func raceCandidates(
        _ candidates: [StreamCandidate],
        cacheKey: String?
    ) async -> (candidate: StreamCandidate, latencyMs: Int)? {
        // Fast path: verify recently winning server first while keeping real latency truth
        if let cacheKey {
            let cached = await MainActor.run { self.winnerCache[cacheKey] }
            if let cached,
               Date().timeIntervalSince(cached.timestamp) < cacheTTL,
               let matched = candidates.first(where: { $0.urlString == cached.urlString }) {
                let quick = await probe(matched)
                if let ms = quick {
                    return (matched, ms)
                }
                await MainActor.run {
                    if let idx = self.snapshots.firstIndex(where: { $0.candidate.id == matched.id }) {
                        self.snapshots[idx].state = .failed
                    }
                }
            }
        }

        return await withTaskGroup(of: (candidate: StreamCandidate, latencyMs: Int?).self) { group in
            for candidate in candidates {
                group.addTask { [weak self] in
                    guard let self else { return (candidate, nil) }
                    let ms = await self.probe(candidate)
                    return (candidate, ms)
                }
            }

            var firstWinner: (candidate: StreamCandidate, latencyMs: Int)?

            for await result in group {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }

                await MainActor.run {
                    if let idx = self.snapshots.firstIndex(where: { $0.candidate.id == result.candidate.id }) {
                        if let ms = result.latencyMs {
                            self.snapshots[idx].state = .ready(latencyMs: ms)
                        } else {
                            self.snapshots[idx].state = .failed
                        }
                    }
                }

                if let ms = result.latencyMs {
                    if let host = URL(string: result.candidate.urlString)?.host {
                        await MainActor.run {
                            self.hostLatencyMs[host] = ms
                        }
                    }
                    if firstWinner == nil {
                        firstWinner = (result.candidate, ms)
                        if let cacheKey {
                            await MainActor.run {
                                self.winnerCache[cacheKey] = (result.candidate.urlString, ms, Date())
                            }
                        }
                        // Return immediately on the very first healthy response & cancel slower servers!
                        group.cancelAll()
                        return firstWinner
                    }
                }
            }

            return firstWinner
        }
    }

    private func probe(_ candidate: StreamCandidate) async -> Int? {
        guard let url = sanitizeURL(candidate.urlString) else { return nil }
        let start = Date()

        // Try lightweight range GET first (works reliably on HLS playlists, MP4s, and HTML embeds)
        if let ms = await performProbe(url: url, method: "GET", ranged: true, expectStream: candidate.isDirectVideo, start: start) {
            return ms
        }
        guard !Task.isCancelled else { return nil }
        // Some servers reject Range requests — fall back to HEAD
        return await performProbe(url: url, method: "HEAD", ranged: false, expectStream: false, start: start)
    }

    private func performProbe(
        url: URL,
        method: String,
        ranged: Bool,
        expectStream: Bool,
        start: Date
    ) async -> Int? {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 3.0
        req.cachePolicy = .reloadIgnoringLocalCacheData
        if ranged {
            req.setValue("bytes=0-1024", forHTTPHeaderField: "Range")
        }

        do {
            let (data, response) = try await probeSession.data(for: req)
            guard let http = response as? HTTPURLResponse else { return nil }
            let code = http.statusCode
            // Accept healthy responses; 403/405 can occur on strict bot-protected embed HEAD requests,
            // so only accept 2xx/3xx on ranged GET (plus valid playlist signature for direct streams).
            guard (200...399).contains(code) else { return nil }

            if expectStream {
                let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                let isM3U = url.absoluteString.lowercased().contains(".m3u8")
                    || ctype.contains("mpegurl")
                    || ctype.contains("video/")
                    || ctype.contains("octet-stream")
                if !isM3U {
                    let snippet = String(data: data.prefix(128), encoding: .utf8) ?? ""
                    if !snippet.contains("#EXTM3U") {
                        return nil
                    }
                }
            } else {
                // Reject obviously empty 200 HTML error pages on embeds
                if method == "GET" && data.isEmpty && code == 200 {
                    return nil
                }
            }

            let elapsed = max(1, Int(Date().timeIntervalSince(start) * 1000))
            return elapsed
        } catch {
            return nil
        }
    }
}
