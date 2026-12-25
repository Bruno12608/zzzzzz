import Foundation

// MARK: - Navigation & Profiles

enum KinoNavSection: String, CaseIterable, Identifiable, Hashable {
    case home
    case moviesTV
    case sports
    case tv
    case myList
    case search
    case browser

    var id: String { rawValue }

    var label: String {
        switch self {
        case .home: return "Home"
        case .moviesTV: return "Movies & TV Shows"
        case .sports: return "Sports"
        case .tv: return "TV"
        case .myList: return "My List"
        case .search: return "Search"
        case .browser: return "Browser"
        }
    }

    static let primaryTabs: [KinoNavSection] = [.home, .moviesTV, .sports, .tv, .myList]
}

struct KinoProfile: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let initials: String
    let toneHex: [String]
    let starterGenres: [String]
    let description: String

    static let household: [KinoProfile] = [
        KinoProfile(
            id: "yves",
            name: "Yves",
            initials: "Y",
            toneHex: ["#3B82F6", "#1D4ED8"],
            starterGenres: ["Drama", "History", "Crime", "Thriller"],
            description: "Prestige drama, history & crime thrillers"
        ),
        KinoProfile(
            id: "yves-jr",
            name: "Yves de Kleine",
            initials: "Y",
            toneHex: ["#10B981", "#047857"],
            starterGenres: ["Action", "Sci-Fi", "Adventure", "Animation"],
            description: "Action, sci-fi & big adventures"
        ),
        KinoProfile(
            id: "bruno",
            name: "Bruno",
            initials: "B",
            toneHex: ["#EF4444", "#991B1B"],
            starterGenres: ["Sci-Fi", "Thriller", "Mystery", "Action"],
            description: "Sci-fi epics & mind-benders"
        ),
        KinoProfile(
            id: "fleur",
            name: "Fleur",
            initials: "F",
            toneHex: ["#EC4899", "#9D174D"],
            starterGenres: ["Drama", "Romance", "Comedy", "Fantasy"],
            description: "Heartfelt drama, romance & witty series"
        ),
        KinoProfile(
            id: "kyra",
            name: "KIKI",
            initials: "K",
            toneHex: ["#F59E0B", "#B45309"],
            starterGenres: ["Mystery", "Psychological", "Fantasy", "Drama"],
            description: "Atmospheric mysteries & acclaimed series"
        ),
    ]

    static let defaultID = "bruno"

    static func find(_ id: String) -> KinoProfile {
        household.first { $0.id == id } ?? household[2]
    }
}

// MARK: - Playback & Watch History

struct LiveZapChannel: Hashable, Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let urlString: String
}

struct TheaterSession: Hashable {
    let primaryURL: String
    let alternateURL: String?
    let title: String
    let subtitle: String?
    let mediaItem: MediaItem?
    let season: Int
    let episode: Int
    let episodeTitle: String?
    let durationSeconds: Double
    let isBackupActive: Bool
    var candidates: [StreamCandidate] = []
    var activeCandidateIndex: Int = 0
    var episodeStillUrl: String? = nil
}

struct PlayableStream: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String?
    let url: URL
    let isLive: Bool
    var resumeSeconds: Double = 0
    var mediaItem: MediaItem? = nil
    var season: Int = 1
    var episode: Int = 1
    var episodeTitle: String? = nil
    var channelQueue: [LiveZapChannel] = []
    var channelIndex: Int = 0
    var fallbackURLs: [String] = []

    init?(
        id: String = UUID().uuidString,
        title: String,
        subtitle: String? = nil,
        urlString: String,
        isLive: Bool = false,
        resumeSeconds: Double = 0,
        mediaItem: MediaItem? = nil,
        season: Int = 1,
        episode: Int = 1,
        episodeTitle: String? = nil,
        channelQueue: [LiveZapChannel] = [],
        channelIndex: Int = 0,
        fallbackURLs: [String] = []
    ) {
        guard let parsed = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return nil
        }
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.url = parsed
        self.isLive = isLive
        self.resumeSeconds = resumeSeconds
        self.mediaItem = mediaItem
        self.season = season
        self.episode = episode
        self.episodeTitle = episodeTitle
        self.channelQueue = channelQueue
        self.channelIndex = channelIndex
        self.fallbackURLs = fallbackURLs
    }
}

struct WatchProgressEntry: Codable, Identifiable, Hashable {
    let key: String
    let profileId: String
    let kind: MediaKind
    let id: Int
    let title: String
    let year: String
    let synopsis: String
    let genres: [String]
    let posterUrl: String?
    let backdropUrl: String?
    let season: Int
    let episode: Int
    let episodeTitle: String?
    var position: Double
    var duration: Double
    var completed: Bool
    var updatedAt: Date
    var streamUrl: String?
    var episodeStillUrl: String? = nil

    var resolvedThumbnailURL: URL? {
        sanitizeURL(episodeStillUrl) ?? sanitizeURL(backdropUrl) ?? sanitizeURL(posterUrl)
    }

    var progressRatio: Double {
        if completed { return 1.0 }
        guard duration > 0 else { return 0.12 }
        return min(1.0, max(0.04, position / duration))
    }

    var toMediaItem: MediaItem {
        MediaItem(
            kind: kind,
            id: id,
            title: title,
            year: year,
            synopsis: synopsis,
            genres: genres,
            rating: nil,
            runtime: nil,
            seasonsCount: nil,
            episodeCount: nil,
            posterUrl: posterUrl,
            backdropUrl: backdropUrl
        )
    }

    var episodeLabel: String {
        if kind == .movie { return "Movie" }
        if kind == .anime { return "EP \(episode)" }
        return "S\(season) · E\(episode)"
    }

    var formattedPosition: String {
        if completed { return "Watched" }
        return formatTimecode(position)
    }
}

struct RecentSportsEntry: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let league: String
    let category: String
    let providerLabel: String
    let status: String
    let posterUrl: String?
    let homeLogo: String?
    let awayLogo: String?
    let tone: [String]
    let streamUrl: String?
    let pageUrl: String?
    var watchedAt: Date
}

struct RecentTvEntry: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let monogram: String
    let toneHex: [String]
    let streamUrl: String?
    let officialUrl: String?
    var watchedAt: Date
}

struct TvReminder: Codable, Identifiable, Hashable {
    let id: String
    let channelName: String
    let network: String
    let title: String
    let startMs: Double
    let timeRangeLabel: String
    let liveUrl: String
}

struct CustomStream: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var category: String
    var url: String
    var addedAt: Date = Date()
}

// MARK: - Zero-URL Streaming Builders (Mirrors web src/lib/vidfast.ts & src/lib/anthra.ts)

enum KinoPlayerURL {
    static let vidfastOrigin = "https://player.vidfast.vc"
    static let anthraOrigin = "https://player.anthra.to"
    static let vidfastServers: [String] = ["vRapid", "vBlaze", "Cobra", "Bravo", "Delta"]
    static let subtitleOptions: [(code: String, label: String)] = [
        ("en", "EN"),
        ("nl", "NL"),
        ("fr", "FR"),
        ("de", "DE"),
        ("es", "ES"),
        ("off", "Off")
    ]

    static func primary(
        for item: MediaItem,
        season: Int = 1,
        episode: Int = 1,
        startTime: Double = 0,
        server: String? = nil,
        subtitleLang: String? = "en"
    ) -> String {
        if item.kind == .anime {
            return anthra(for: item, season: season, episode: episode, startTime: startTime)
        }
        return vidfast(
            for: item,
            season: season,
            episode: episode,
            startTime: startTime,
            server: server,
            subtitleLang: subtitleLang
        )
    }

    static func vidfast(
        for item: MediaItem,
        season: Int = 1,
        episode: Int = 1,
        startTime: Double = 0,
        server: String? = nil,
        subtitleLang: String? = "en"
    ) -> String {
        let safeId = max(1, item.id)
        let path = item.kind == .tv
            ? "/tv/\(safeId)/\(max(1, season))/\(max(1, episode))"
            : "/movie/\(safeId)"
        var components = URLComponents(string: vidfastOrigin + path)
        var query: [URLQueryItem] = [
            URLQueryItem(name: "autoPlay", value: "true"),
            URLQueryItem(name: "title", value: "true"),
            URLQueryItem(name: "poster", value: "true"),
            URLQueryItem(name: "hideServer", value: "false"),
            URLQueryItem(name: "fullscreenButton", value: "true"),
            URLQueryItem(name: "playerId", value: "kino"),
            URLQueryItem(name: "theme", value: "f0f1f3")
        ]
        if item.kind == .tv {
            query.append(URLQueryItem(name: "nextButton", value: "true"))
            query.append(URLQueryItem(name: "autoNext", value: "true"))
        }
        if startTime >= 10 {
            query.append(URLQueryItem(name: "startAt", value: String(min(172800, Int(startTime)))))
        }
        if let server = server?.trimmingCharacters(in: .whitespacesAndNewlines), !server.isEmpty {
            query.append(URLQueryItem(name: "server", value: server))
        }
        if let sub = subtitleLang?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !sub.isEmpty, sub != "off", sub != "auto" {
            query.append(URLQueryItem(name: "sub", value: sub))
        }
        components?.queryItems = query
        return components?.url?.absoluteString ?? "\(vidfastOrigin)\(path)?autoPlay=true"
    }

    static func anthra(
        for item: MediaItem,
        season: Int = 1,
        episode: Int = 1,
        startTime: Double = 0
    ) -> String {
        let safeId = max(1, item.id)
        let path: String
        switch item.kind {
        case .movie:
            path = "/movie/\(safeId)"
        case .tv:
            path = "/tv/\(safeId)/\(max(1, season))/\(max(1, episode))"
        case .anime:
            path = "/anime/\(safeId)/\(max(1, episode))"
        }
        var components = URLComponents(string: anthraOrigin + path)
        var query: [URLQueryItem] = [
            URLQueryItem(name: "color", value: "F0F1F3"),
            URLQueryItem(name: "autoplay", value: "1")
        ]
        if startTime >= 10 {
            query.append(URLQueryItem(name: "t", value: String(min(172800, Int(startTime)))))
        }
        components?.queryItems = query
        return components?.url?.absoluteString ?? "\(anthraOrigin)\(path)?autoplay=1"
    }
}

// MARK: - Media Catalog (/api/discover, /api/top10, /api/search, /api/recommendations)

enum MediaKind: String, Codable, CaseIterable, Hashable {
    case movie
    case tv
    case anime

    var label: String {
        switch self {
        case .movie: return "Movie"
        case .tv: return "Series"
        case .anime: return "Anime"
        }
    }
}

struct MediaItem: Codable, Identifiable, Hashable {
    let kind: MediaKind
    let id: Int
    let title: String
    let year: String?
    let synopsis: String?
    let genres: [String]?
    let rating: Double?
    let runtime: Int?
    let seasonsCount: Int?
    let episodeCount: Int?
    let posterUrl: String?
    let backdropUrl: String?

    var uniqueKey: String { "\(kind.rawValue):\(id)" }
    var displayYear: String { year ?? "" }
    var displaySynopsis: String { synopsis ?? "" }
    var displayGenres: [String] { genres ?? [] }

    var resolvedPosterURL: URL? { sanitizeURL(posterUrl) }
    var resolvedBackdropURL: URL? { sanitizeURL(backdropUrl) ?? sanitizeURL(posterUrl) }

    var formattedRuntime: String? {
        guard let runtime, runtime > 0 else { return nil }
        let h = runtime / 60
        let m = runtime % 60
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        return "\(m)m"
    }
}

struct DiscoverResponse: Codable {
    let results: [MediaItem]
    let page: Int?
    let hasMore: Bool?
    let catalogSource: String?
}

struct TopTenEntry: Codable, Identifiable, Hashable {
    let rank: Int
    let item: MediaItem
    var id: String { "\(rank)-\(item.uniqueKey)" }
}

struct TopTenResponse: Codable {
    let items: [TopTenEntry]
    let source: String?
    let updatedAt: String?
}

struct SearchResponse: Codable {
    let results: [MediaItem]
    let catalogSource: String?
}

struct RecommendationsResponse: Codable {
    let results: [MediaItem]
    let tmdbConfigured: Bool?
}

// MARK: - Title Details (/api/title)

struct SeasonSummary: Codable, Identifiable, Hashable {
    let season: Int
    let episodes: Int
    let name: String?
    var id: Int { season }
}

struct CastMember: Codable, Hashable, Identifiable {
    let name: String
    let character: String?
    let photoUrl: String?
    var id: String { "\(name)-\(character ?? "")" }

    var initials: String {
        name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

struct EpisodeItem: Codable, Identifiable, Hashable {
    let number: Int
    let title: String
    let overview: String?
    let stillUrl: String?
    let runtime: Int?
    var airDate: String? = nil
    var rating: Double? = nil
    var id: Int { number }

    var formattedAirDate: String? {
        guard let raw = airDate?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let inFmt = DateFormatter()
        inFmt.locale = Locale(identifier: "en_US_POSIX")
        inFmt.dateFormat = "yyyy-MM-dd"
        if let date = inFmt.date(from: raw) {
            let outFmt = DateFormatter()
            outFmt.dateFormat = "MMM d, yyyy"
            return outFmt.string(from: date)
        }
        return raw
    }
}

struct TitleDetails: Codable, Hashable {
    let kind: MediaKind
    let id: Int
    let title: String
    var tagline: String? = nil
    var status: String? = nil
    let year: String?
    let overview: String?
    let genres: [String]?
    let rating: Double?
    var voteCount: Int? = nil
    let runtime: Int?
    let posterUrl: String?
    let backdropUrl: String?
    let episodeCount: Int?
    let seasons: [SeasonSummary]?
    let episodes: [EpisodeItem]?
    let cast: [String]?
    var castProfiles: [CastMember]? = nil
    let directors: [String]?
    let source: String?
}

struct TitleDetailsResponse: Codable {
    let title: TitleDetails
}

// MARK: - Live TV & Belgian EPG (/api/tv/guide)

struct LiveTvChannel: Identifiable, Hashable {
    let id: String
    let name: String
    let group: String
    let category: String
    let tagline: String
    let streamUrl: String
    let monogram: String
    let toneHex: [String]
    let featured: Bool
}

struct TvGuideProgram: Codable, Identifiable, Hashable {
    let id: String
    let channelId: String
    let title: String
    let description: String?
    let startIso: String
    let stopIso: String
    let startMs: Double
    let stopMs: Double
    let categories: [String]?
    let episodeNum: String?
    let year: String?
    let iconUrl: String?

    var isLiveNow: Bool {
        let nowMs = Date().timeIntervalSince1970 * 1000
        return nowMs >= startMs && nowMs < stopMs
    }

    var progressFraction: Double {
        let nowMs = Date().timeIntervalSince1970 * 1000
        let duration = max(1, stopMs - startMs)
        return min(1.0, max(0.0, (nowMs - startMs) / duration))
    }

    var timeRangeLabel: String {
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        let start = Date(timeIntervalSince1970: startMs / 1000)
        let stop = Date(timeIntervalSince1970: stopMs / 1000)
        return "\(fmt.string(from: start)) – \(fmt.string(from: stop))"
    }

    var startTimeLabel: String {
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        return fmt.string(from: Date(timeIntervalSince1970: startMs / 1000))
    }

    var primaryCategory: String? {
        guard let cat = categories?.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            return nil
        }
        return cat.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var cleanDescription: String? {
        guard let desc = description?.trimmingCharacters(in: .whitespacesAndNewlines), !desc.isEmpty else {
            return nil
        }
        return desc
    }

    var metadataLine: String? {
        var parts: [String] = []
        if let cat = primaryCategory { parts.append(cat) }
        if let ep = episodeNum?.trimmingCharacters(in: .whitespacesAndNewlines), !ep.isEmpty {
            parts.append(ep)
        }
        if let yr = year?.trimmingCharacters(in: .whitespacesAndNewlines), !yr.isEmpty {
            parts.append(yr)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct TvGuideChannel: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let network: String
    let monogram: String
    let tone: [String]
    let liveUrl: String
    let programs: [TvGuideProgram]
}

struct TvGuideResponse: Codable {
    let updatedAt: String
    let availableDates: [String]
    let selectedDate: String
    let channels: [TvGuideChannel]
}

// MARK: - Sports (/api/sports/directory, /api/sports/scores)

struct SportsTeamSide: Codable, Hashable {
    let name: String
    let abbr: String
    let score: String?
    let logoUrl: String?
}

struct SportsFixture: Codable, Identifiable, Hashable {
    let id: String
    let sport: String
    let league: String
    let name: String
    let shortName: String
    let statusState: String // "pre", "in", "post"
    let statusDetail: String
    let startTime: String
    let venue: String?
    let home: SportsTeamSide?
    let away: SportsTeamSide?

    var isLive: Bool { statusState == "in" }
}

struct SportsScoresResponse: Codable {
    let fixtures: [SportsFixture]
    let updatedAt: Double?
}

struct SportsDirectorySource: Codable, Hashable {
    let label: String
    let embedUrl: String

    var isDirectVideo: Bool {
        let lower = embedUrl.lowercased()
        return lower.contains(".m3u8") || lower.contains(".mp4") || lower.contains(".mov")
    }
}

struct SportsDirectoryItem: Codable, Identifiable, Hashable {
    let id: String
    let provider: String
    let providerLabel: String
    let title: String
    let category: String
    let league: String
    let status: String // "live", "upcoming", "24/7"
    let startsAt: String
    let posterUrl: String?
    let homeTeam: String?
    let awayTeam: String?
    let homeLogo: String?
    let awayLogo: String?
    let tone: [String]
    let sources: [SportsDirectorySource]
    let pageUrl: String?

    var directVideoSources: [SportsDirectorySource] {
        sources.filter(\.isDirectVideo)
    }

    var isLive: Bool { status == "live" }
    var is247: Bool { status == "24/7" }

    var formattedKickoff: String {
        if isLive { return "LIVE" }
        if is247 { return "24/7" }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: startsAt) ?? ISO8601DateFormatter().date(from: startsAt) {
            let fmt = DateFormatter()
            fmt.dateFormat = "E HH:mm"
            return fmt.string(from: date)
        }
        return status.uppercased()
    }
}

struct SportsDirectoryCounts: Codable, Hashable {
    let total: Int
    let live: Int
    let channels: Int
    let upcoming: Int
}

struct SportsDirectoryResponse: Codable {
    let updatedAt: String
    let counts: SportsDirectoryCounts
    let items: [SportsDirectoryItem]
}

// MARK: - Helpers

func sanitizeURL(_ raw: String?) -> URL? {
    guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
          !raw.isEmpty,
          let url = URL(string: raw),
          let scheme = url.scheme?.lowercased(),
          scheme == "https" || scheme == "http" else {
        return nil
    }
    return url
}

func formatTimecode(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds >= 0 else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 {
        return String(format: "%d:%02d:%02d", h, m, s)
    }
    return String(format: "%d:%02d", m, s)
}

func formatRelativeDate(_ date: Date) -> String {
    let diff = max(0, Int(Date().timeIntervalSince(date)))
    if diff < 60 { return "Just now" }
    let mins = diff / 60
    if mins < 60 { return "\(mins)m ago" }
    let hrs = mins / 60
    if hrs < 24 { return "\(hrs)h ago" }
    let days = hrs / 24
    return days == 1 ? "Yesterday" : "\(days)d ago"
}

/// Cross-references a Live TV channel ID/name against the loaded Belgian TV Gids channels.
func matchTvGuideChannel(id: String = "", name: String, in guideChannels: [TvGuideChannel]) -> TvGuideChannel? {
    let idKey = id.lowercased()
    let nameKey = name.lowercased()
        .replacingOccurrences(of: "hd", with: "")
        .replacingOccurrences(of: "live", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)

    guard !guideChannels.isEmpty else { return nil }

    return guideChannels.first { ch in
        let gId = ch.id.lowercased()
        let gName = ch.name.lowercased()
        if !idKey.isEmpty && gId == idKey { return true }
        if !nameKey.isEmpty && (gName == nameKey || gName.contains(nameKey) || nameKey.contains(gName)) {
            return true
        }
        if (idKey == "vrt-1" || nameKey == "vrt 1") && (gName.contains("vrt 1") || gName.contains("een") || gName.contains("één")) { return true }
        if (idKey == "vrt-canvas" || nameKey.contains("canvas")) && gName.contains("canvas") { return true }
        if (idKey == "ketnet" || nameKey.contains("ketnet")) && gName.contains("ketnet") { return true }
        if (idKey == "vrt-nws" || nameKey.contains("nws")) && (gName.contains("nws") || gName.contains("news")) { return true }
        if (idKey == "vrt-sporza" || nameKey.contains("sporza")) && gName.contains("sporza") { return true }
        if idKey == "vtm" && gName == "vtm" { return true }
        if idKey == "vtm2" && (gName == "vtm 2" || gName == "vtm2") { return true }
        if idKey == "vtm3" && (gName == "vtm 3" || gName == "vtm3") { return true }
        if idKey == "vtm4" && (gName == "vtm 4" || gName == "vtm4") { return true }
        if idKey == "vtm-gold" && gName.contains("gold") { return true }
        if idKey == "play-live" && (gName == "play" || gName == "play4" || gName == "play 4") { return true }
        if idKey == "play-fictie" && (gName.contains("fictie") || gName == "play5" || gName == "play 5") { return true }
        if idKey == "play-actie" && (gName.contains("actie") || gName == "play6" || gName == "play 6") { return true }
        if idKey == "play-crime" && (gName.contains("crime") || gName == "play7" || gName == "play 7") { return true }
        if idKey == "kanaal-z" && gName.contains("kanaal z") { return true }
        if idKey == "vrt-stubru" && gName.contains("stubru") { return true }
        if idKey == "vrt-klara" && gName.contains("klara") { return true }
        if idKey == "vrt-radio1" && gName.contains("radio 1") { return true }
        if idKey == "vrt-radio2" && gName.contains("radio 2") { return true }
        if idKey == "matele" && (gName.contains("matélé") || gName.contains("matele")) { return true }
        if idKey == "qmusic-live" && gName.contains("qmusic") { return true }
        if idKey == "radio-538" && gName.contains("538") { return true }
        if idKey == "at5" && gName.contains("at5") { return true }
        return false
    }
}

func tvNetworkAccentColor(for network: String) -> String {
    switch network {
    case "VRT MAX", "VRT": return "#38BDF8"
    case "VTM GO", "VTM": return "#FB7185"
    case "Play": return "#C084FC"
    case "NPO", "Regional": return "#FB923C"
    default: return "#818CF8"
    }
}
