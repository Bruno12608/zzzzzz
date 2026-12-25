import Foundation
import Observation

/// Per-profile container so every household member has genuinely separate
/// My List, taste feedback, favorite channels, recents, and TV reminders.
private struct ProfileScopedData: Codable {
    var watchlist: [MediaItem] = []
    var likedKeys: Set<String> = []
    var dislikedKeys: Set<String> = []
    var favoriteChannelIds: Set<String> = []
    var recentSports: [RecentSportsEntry] = []
    var recentTv: [RecentTvEntry] = []
    var reminders: [TvReminder] = []
}

@Observable
final class LibraryStore {
    private let serverURLKey = "kino.serverURL"
    private let activeProfileKey = "kino.activeProfile"
    private let profileDataKey = "kino.profileData.v3"
    private let customStreamsKey = "kino.customStreams"
    private let progressKey = "kino.watchProgress.v2"
    private let preferredServerKey = "kino.vidfast.server"
    private let preferredSubtitleKey = "kino.subtitle.lang"
    private let introChimeEnabledKey = "kino.introChimeEnabled"
    private let requireProfilePickerKey = "kino.requireProfilePicker"

    // Legacy global keys (migrated once into the active profile)
    private let legacyWatchlistKey = "kino.watchlist"
    private let legacyLikedKey = "kino.likedKeys"
    private let legacyDislikedKey = "kino.dislikedKeys"
    private let legacyFavoriteTvKey = "kino.tv.favorites.v1"
    private let legacyRecentSportsKey = "kino.recentSports.v1"
    private let legacyRecentTvKey = "kino.recentTv.v1"
    private let legacyRemindersKey = "kino.tv.reminders.v1"

    let api = KinoAPI()
    let streamAnalyser = StreamAnalyser()

    var serverURL: String {
        didSet {
            let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
                UserDefaults.standard.set(trimmed, forKey: serverURLKey)
            }
        }
    }

    var preferredServer: String {
        didSet { UserDefaults.standard.set(preferredServer, forKey: preferredServerKey) }
    }

    var preferredSubtitle: String {
        didSet { UserDefaults.standard.set(preferredSubtitle, forKey: preferredSubtitleKey) }
    }

    var introChimeEnabled: Bool {
        didSet { UserDefaults.standard.set(introChimeEnabled, forKey: introChimeEnabledKey) }
    }

    var requireProfilePickerOnMovies: Bool {
        didSet { UserDefaults.standard.set(requireProfilePickerOnMovies, forKey: requireProfilePickerKey) }
    }

    var activeProfileId: String {
        didSet { UserDefaults.standard.set(activeProfileId, forKey: activeProfileKey) }
    }

    /// Transient metadata for the currently playing Theater stream (enables Server switching & Mark Completed).
    var activeTheaterSession: TheaterSession? = nil

    private var profileStore: [String: ProfileScopedData] {
        didSet { save(profileStore, key: profileDataKey) }
    }

    var customStreams: [CustomStream] {
        didSet { save(customStreams, key: customStreamsKey) }
    }

    var allProgress: [WatchProgressEntry] {
        didSet { save(allProgress, key: progressKey) }
    }

    private func currentBucket() -> ProfileScopedData {
        profileStore[activeProfileId] ?? ProfileScopedData()
    }

    private func updateCurrentBucket(_ mutate: (inout ProfileScopedData) -> Void) {
        var bucket = profileStore[activeProfileId] ?? ProfileScopedData()
        mutate(&bucket)
        profileStore[activeProfileId] = bucket
    }

    // Per-profile computed collections
    var watchlist: [MediaItem] { currentBucket().watchlist }
    var likedKeys: Set<String> { currentBucket().likedKeys }
    var dislikedKeys: Set<String> { currentBucket().dislikedKeys }
    var favoriteChannelIds: Set<String> { currentBucket().favoriteChannelIds }
    var recentSports: [RecentSportsEntry] { currentBucket().recentSports }
    var recentTv: [RecentTvEntry] { currentBucket().recentTv }
    var reminders: [TvReminder] { currentBucket().reminders }

    var activeProfile: KinoProfile {
        KinoProfile.find(activeProfileId)
    }

    /// Active profile's Continue Watching sorted most-recent first.
    var continueWatching: [WatchProgressEntry] {
        allProgress
            .filter { $0.profileId == activeProfileId }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Household-wide watching feed shown inside the Home Hub pillar.
    var everyoneWatching: [WatchProgressEntry] {
        allProgress.sorted { $0.updatedAt > $1.updatedAt }
    }

    init() {
        let defaults = UserDefaults.standard
        let savedURL = defaults.string(forKey: serverURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if savedURL.hasPrefix("https://") || savedURL.hasPrefix("http://"),
           !savedURL.contains("ais-pre-") {
            self.serverURL = savedURL
        } else {
            self.serverURL = KinoAPI.defaultBaseURL
            defaults.set(KinoAPI.defaultBaseURL, forKey: serverURLKey)
        }
        self.preferredServer = defaults.string(forKey: preferredServerKey) ?? ""
        self.preferredSubtitle = defaults.string(forKey: preferredSubtitleKey) ?? "en"
        self.introChimeEnabled = defaults.object(forKey: introChimeEnabledKey) as? Bool ?? true
        self.requireProfilePickerOnMovies = defaults.object(forKey: requireProfilePickerKey) as? Bool ?? true
        let activeId = defaults.string(forKey: activeProfileKey) ?? KinoProfile.defaultID
        self.activeProfileId = activeId
        self.customStreams = Self.load([CustomStream].self, key: customStreamsKey) ?? []
        self.allProgress = Self.load([WatchProgressEntry].self, key: progressKey) ?? []

        if let migrated = Self.load([String: ProfileScopedData].self, key: profileDataKey) {
            self.profileStore = migrated
        } else {
            // One-time seamless migration of legacy global arrays into the current profile
            let legacy = ProfileScopedData(
                watchlist: Self.load([MediaItem].self, key: legacyWatchlistKey) ?? [],
                likedKeys: Set(Self.load([String].self, key: legacyLikedKey) ?? []),
                dislikedKeys: Set(Self.load([String].self, key: legacyDislikedKey) ?? []),
                favoriteChannelIds: Set(Self.load([String].self, key: legacyFavoriteTvKey) ?? []),
                recentSports: Self.load([RecentSportsEntry].self, key: legacyRecentSportsKey) ?? [],
                recentTv: Self.load([RecentTvEntry].self, key: legacyRecentTvKey) ?? [],
                reminders: Self.load([TvReminder].self, key: legacyRemindersKey) ?? []
            )
            let store = [activeId: legacy]
            self.profileStore = store
            if let data = try? JSONEncoder().encode(store) {
                defaults.set(data, forKey: profileDataKey)
            }
        }
    }

    // MARK: - Profiles

    func switchProfile(_ id: String) {
        activeProfileId = id
    }

    // MARK: - Watchlist (Per Profile)

    func isSaved(_ item: MediaItem) -> Bool {
        watchlist.contains { $0.uniqueKey == item.uniqueKey }
    }

    func toggleWatchlist(_ item: MediaItem) {
        updateCurrentBucket { bucket in
            if let idx = bucket.watchlist.firstIndex(where: { $0.uniqueKey == item.uniqueKey }) {
                bucket.watchlist.remove(at: idx)
            } else {
                bucket.watchlist.insert(item, at: 0)
            }
        }
    }

    // MARK: - Taste Feedback (Per Profile)

    func feedback(for item: MediaItem) -> String? {
        if likedKeys.contains(item.uniqueKey) { return "like" }
        if dislikedKeys.contains(item.uniqueKey) { return "dislike" }
        return nil
    }

    func toggleLike(_ item: MediaItem) {
        updateCurrentBucket { bucket in
            if bucket.likedKeys.contains(item.uniqueKey) {
                bucket.likedKeys.remove(item.uniqueKey)
            } else {
                bucket.likedKeys.insert(item.uniqueKey)
                bucket.dislikedKeys.remove(item.uniqueKey)
            }
        }
    }

    func toggleDislike(_ item: MediaItem) {
        updateCurrentBucket { bucket in
            if bucket.dislikedKeys.contains(item.uniqueKey) {
                bucket.dislikedKeys.remove(item.uniqueKey)
            } else {
                bucket.dislikedKeys.insert(item.uniqueKey)
                bucket.likedKeys.remove(item.uniqueKey)
            }
        }
    }

    // MARK: - Continue Watching / Progress

    func progressKey(for kind: MediaKind, id: Int, season: Int = 1, episode: Int = 1) -> String {
        kind == .movie ? "\(kind.rawValue):\(id)" : "\(kind.rawValue):\(id):s\(season)e\(episode)"
    }

    func latestProgress(for item: MediaItem) -> WatchProgressEntry? {
        continueWatching.first { $0.kind == item.kind && $0.id == item.id }
    }

    /// Returns the most recent progress specifically within a given season.
    func latestProgress(for item: MediaItem, season: Int) -> WatchProgressEntry? {
        continueWatching.first { $0.kind == item.kind && $0.id == item.id && $0.season == season }
    }

    func episodeProgress(for item: MediaItem, season: Int, episode: Int) -> WatchProgressEntry? {
        let key = progressKey(for: item.kind, id: item.id, season: season, episode: episode)
        return allProgress.first { $0.profileId == activeProfileId && $0.key == key }
    }

    func upsertProgress(
        item: MediaItem,
        season: Int = 1,
        episode: Int = 1,
        episodeTitle: String? = nil,
        position: Double,
        duration: Double,
        completed: Bool = false,
        streamUrl: String? = nil,
        episodeStillUrl: String? = nil
    ) {
        let key = progressKey(for: item.kind, id: item.id, season: season, episode: episode)
        let existingStill = allProgress.first { $0.profileId == activeProfileId && $0.key == key }?.episodeStillUrl
        let entry = WatchProgressEntry(
            key: key,
            profileId: activeProfileId,
            kind: item.kind,
            id: item.id,
            title: item.title,
            year: item.displayYear,
            synopsis: item.displaySynopsis,
            genres: item.displayGenres,
            posterUrl: item.posterUrl,
            backdropUrl: item.backdropUrl,
            season: season,
            episode: episode,
            episodeTitle: episodeTitle,
            position: max(0, position),
            duration: max(0, duration),
            completed: completed || (duration > 60 && position / duration >= 0.92),
            updatedAt: Date(),
            streamUrl: streamUrl,
            episodeStillUrl: episodeStillUrl ?? existingStill
        )
        allProgress.removeAll { $0.profileId == activeProfileId && $0.key == key }
        allProgress.insert(entry, at: 0)
        if allProgress.count > 120 {
            allProgress = Array(allProgress.prefix(120))
        }
    }

    func markWatchedToggle(_ item: MediaItem) {
        if let latest = latestProgress(for: item), latest.completed {
            removeProgress(profileId: activeProfileId, key: latest.key)
        } else {
            let duration = Double((item.runtime ?? 100) * 60)
            upsertProgress(item: item, season: 1, episode: 1, position: duration, duration: duration, completed: true)
        }
    }

    func markSeasonWatched(item: MediaItem, season: Int, episodes: [EpisodeItem]) {
        for ep in episodes {
            upsertProgress(
                item: item,
                season: season,
                episode: ep.number,
                episodeTitle: ep.title,
                position: Double((ep.runtime ?? 42) * 60),
                duration: Double((ep.runtime ?? 42) * 60),
                completed: true
            )
        }
    }

    func removeProgress(profileId: String, key: String) {
        allProgress.removeAll { $0.profileId == profileId && $0.key == key }
    }

    func clearHistory() {
        allProgress.removeAll { $0.profileId == activeProfileId }
    }

    // MARK: - Live TV Favorites, Recents & Reminders (Per Profile)

    func isFavoriteChannel(_ id: String) -> Bool {
        favoriteChannelIds.contains(id)
    }

    func toggleFavoriteChannel(_ id: String) {
        updateCurrentBucket { bucket in
            if bucket.favoriteChannelIds.contains(id) {
                bucket.favoriteChannelIds.remove(id)
            } else {
                bucket.favoriteChannelIds.insert(id)
            }
        }
    }

    func recordTvWatch(
        id: String,
        name: String,
        subtitle: String,
        monogram: String,
        toneHex: [String],
        streamUrl: String? = nil,
        officialUrl: String? = nil
    ) {
        updateCurrentBucket { bucket in
            bucket.recentTv.removeAll { $0.id == id }
            let entry = RecentTvEntry(
                id: id,
                name: name,
                subtitle: subtitle,
                monogram: monogram,
                toneHex: toneHex,
                streamUrl: streamUrl,
                officialUrl: officialUrl,
                watchedAt: Date()
            )
            bucket.recentTv.insert(entry, at: 0)
            if bucket.recentTv.count > 16 {
                bucket.recentTv = Array(bucket.recentTv.prefix(16))
            }
        }
    }

    func removeRecentTv(_ id: String) {
        updateCurrentBucket { bucket in
            bucket.recentTv.removeAll { $0.id == id }
        }
    }

    func hasReminder(_ id: String) -> Bool {
        reminders.contains { $0.id == id }
    }

    func toggleReminder(_ reminder: TvReminder) {
        updateCurrentBucket { bucket in
            if let idx = bucket.reminders.firstIndex(where: { $0.id == reminder.id }) {
                bucket.reminders.remove(at: idx)
            } else {
                bucket.reminders.insert(reminder, at: 0)
            }
        }
    }

    func removeReminder(_ id: String) {
        updateCurrentBucket { bucket in
            bucket.reminders.removeAll { $0.id == id }
        }
    }

    // MARK: - Sports Recents (Per Profile)

    func recordSportsWatch(item: SportsDirectoryItem, streamUrl: String? = nil) {
        updateCurrentBucket { bucket in
            bucket.recentSports.removeAll { $0.id == item.id }
            let entry = RecentSportsEntry(
                id: item.id,
                title: item.title,
                league: item.league,
                category: item.category,
                providerLabel: item.providerLabel,
                status: item.status,
                posterUrl: item.posterUrl,
                homeLogo: item.homeLogo,
                awayLogo: item.awayLogo,
                tone: item.tone,
                streamUrl: streamUrl ?? item.directVideoSources.first?.embedUrl,
                pageUrl: item.sources.first?.embedUrl ?? item.pageUrl,
                watchedAt: Date()
            )
            bucket.recentSports.insert(entry, at: 0)
            if bucket.recentSports.count > 16 {
                bucket.recentSports = Array(bucket.recentSports.prefix(16))
            }
        }
    }

    func removeRecentSports(_ id: String) {
        updateCurrentBucket { bucket in
            bucket.recentSports.removeAll { $0.id == id }
        }
    }

    // MARK: - Custom Streams (Household-shared)

    func addCustomStream(name: String, category: String, urlString: String) -> Bool {
        guard let validURL = sanitizeURL(urlString) else { return false }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = CustomStream(
            name: cleanName.isEmpty ? (validURL.host ?? "Custom Stream") : cleanName,
            category: category.isEmpty ? "HD Stream" : category,
            url: validURL.absoluteString
        )
        customStreams.removeAll { $0.url == entry.url }
        customStreams.insert(entry, at: 0)
        return true
    }

    func removeCustomStream(_ stream: CustomStream) {
        customStreams.removeAll { $0.id == stream.id }
    }

    // MARK: - Persistence Helpers

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
