import SwiftUI

private struct RecommendationShelf: Identifiable {
    let id: String
    let seedTitle: String
    let items: [MediaItem]
}

/// Netflix-style Movies & TV Shows catalog view mirroring `MoviesAndTvView.tsx` + `HeroSpotlight.tsx`:
/// full-bleed rotating Hero Spotlight with Surprise Me, Continue Watching 16:9 row,
/// personalized "Because You Watched" & "We Think You'll Like" shelves powered by /api/recommendations,
/// Top 10 Today sculptural row, "Let Us Surprise You" shuffle banner, curated genre/mood shelves,
/// and the full filterable catalog grid below.
struct DiscoverView: View {
    @Environment(LibraryStore.self) private var library
    var initialKind: String = "all"
    var requestToken: Int = 0
    var pageStartToken: Int = 0
    let onPlayStream: (PlayableStream) -> Void
    let onOpenInBrowser: (String) -> Void
    var onOpenProfilePicker: (() -> Void)? = nil

    private enum PageFocusTarget: Hashable { case start }
    @FocusState private var pageFocus: PageFocusTarget?

    @State private var selectedKind: String = "all"
    @State private var selectedSort: String = "popular"
    @State private var selectedGenre: String = "All"
    @State private var selectedMood: String? = nil

    @State private var topTen: [MediaItem] = []
    @State private var items: [MediaItem] = []
    @State private var becauseYouWatched: [RecommendationShelf] = []
    @State private var weThinkYouLike: [MediaItem] = []
    @State private var criticallyAcclaimed: [MediaItem] = []
    @State private var actionThrills: [MediaItem] = []
    @State private var sciFiFantasy: [MediaItem] = []
    @State private var comedyFeelGood: [MediaItem] = []
    @State private var crimeMystery: [MediaItem] = []
    @State private var familyAnimation: [MediaItem] = []
    @State private var animeHits: [MediaItem] = []

    @State private var surprisePick: MediaItem?
    @State private var surpriseSheetItem: MediaItem?
    @State private var surpriseFive: [MediaItem] = []
    @State private var showSurpriseDeck = false

    @State private var currentPage = 1
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var isLoadingShelves = false
    @State private var errorMessage: String?
    @State private var spotlightIndex = 0
    @State private var spotlightTask: Task<Void, Never>?
    @State private var initialized = false
    @State private var loadRequestId = 0
    @FocusState private var heroFocused: Bool

    private let kinds: [(label: String, value: String)] = [
        ("All", "all"),
        ("Movies", "movie"),
        ("TV Shows", "tv"),
        ("Anime", "anime")
    ]

    private let sorts: [(label: String, value: String)] = [
        ("Popular", "popular"),
        ("Top Rated", "top_rated"),
        ("Newest", "newest")
    ]

    private let genres = [
        "All", "Action", "Adventure", "Animation", "Comedy", "Crime",
        "Documentary", "Drama", "Family", "Fantasy", "History", "Horror",
        "Mystery", "Romance", "Sci-Fi", "Thriller"
    ]

    private let moods: [(id: String, label: String, genre: String?, kind: String?)] = [
        ("short", "Under 100 min", nil, "movie"),
        ("true-story", "True Story", "Documentary", nil),
        ("dark-crime", "Dark Crime", "Crime", nil),
        ("feel-good", "Feel-Good", "Comedy", nil),
        ("binge", "Weekend Binge", nil, "tv"),
        ("epic", "Epic Adventure", "Adventure", nil),
        ("critics", "Top Rated 7.5+", nil, nil)
    ]

    private let columns = [
        GridItem(.adaptive(minimum: 248, maximum: 288), spacing: 36, alignment: .top)
    ]

    private var spotlightItems: [MediaItem] {
        let pool = topTen.isEmpty ? items : topTen
        return Array(pool.prefix(6))
    }

    private var activeHero: MediaItem? {
        guard !spotlightItems.isEmpty else { return nil }
        return spotlightItems[spotlightIndex % spotlightItems.count]
    }

    private var isUnfilteredBrowse: Bool {
        selectedGenre == "All" && selectedMood == nil
    }

    private var displayItems: [MediaItem] {
        if selectedMood == "critics" {
            return items.filter { ($0.rating ?? 0) >= 7.5 }
        }
        if selectedMood == "short" {
            return items.filter { ($0.runtime ?? 95) <= 105 }
        }
        return items
    }

    private var surprisePool: [MediaItem] {
        var seen = Set<String>()
        var combined: [MediaItem] = []
        let sources: [[MediaItem]] = [
            weThinkYouLike,
            becauseYouWatched.flatMap(\.items),
            topTen,
            criticallyAcclaimed,
            actionThrills,
            sciFiFantasy,
            comedyFeelGood,
            crimeMystery,
            familyAnimation,
            animeHits,
            items
        ]
        for list in sources {
            for item in list {
                if !seen.contains(item.uniqueKey) && !library.dislikedKeys.contains(item.uniqueKey) {
                    seen.insert(item.uniqueKey)
                    combined.append(item)
                }
            }
        }
        let highRated = combined.filter { ($0.rating ?? 0) >= 6.8 }
        return highRated.isEmpty ? combined : highRated
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 46) {
                    if let hero = activeHero {
                        heroSpotlight(for: hero)
                            .id("page-top")
                            .focusSection()
                    } else {
                        Spacer()
                            .frame(height: 118)
                            .id("page-top")
                    }

                    // Active profile personalization bar + Switch Profile + Surprise Me
                    profileStripBar
                        .padding(.horizontal, 68)
                        .focusSection()

                    // Continue Watching widescreen 16:9 row
                    let cw = library.continueWatching
                    if !cw.isEmpty {
                        VStack(alignment: .leading, spacing: 18) {
                            KinoSectionHeader(
                                title: "Continue Watching",
                                badge: library.activeProfile.name,
                                subtitle: "Pick up right where you left off"
                            )
                            .padding(.horizontal, 68)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 28) {
                                    ForEach(cw) { entry in
                                        NavigationLink(value: entry.toMediaItem) {
                                            ContinueWatchingCard(entry: entry)
                                        }
                                        .buttonStyle(KinoFocusCardStyle(cornerRadius: 18, scale: 1.04))
                                    }
                                }
                                .padding(.horizontal, 68)
                                .padding(.vertical, 20)
                            }
                        }
                        .focusSection()
                    }

                    // Top 10 sculptural row
                    if !topTen.isEmpty && isUnfilteredBrowse {
                        MediaShelfRow(
                            title: "Top 10 Today",
                            badge: "Global",
                            subtitle: "Most popular movies & series right now",
                            items: topTen,
                            showRanks: true
                        )
                        .focusSection()
                    }

                    // Netflix-style personalized & curated discovery shelves
                    if isUnfilteredBrowse {
                        if !weThinkYouLike.isEmpty {
                            MediaShelfRow(
                                title: "We Think You'll Like",
                                badge: library.activeProfile.name,
                                subtitle: "Curated from \(library.activeProfile.name)'s taste · \(library.activeProfile.starterGenres.prefix(3).joined(separator: ", "))",
                                items: weThinkYouLike
                            )
                            .focusSection()
                        }

                        ForEach(becauseYouWatched) { shelf in
                            MediaShelfRow(
                                title: "Because You Watched \(shelf.seedTitle)",
                                badge: "Recommended",
                                subtitle: "Similar stories, tone, and standout casts",
                                items: shelf.items
                            )
                            .focusSection()
                        }

                        // Dedicated "Let Us Surprise You" shuffle banner
                        surpriseBannerCard
                            .padding(.horizontal, 68)
                            .focusSection()

                        if !library.watchlist.isEmpty {
                            MediaShelfRow(
                                title: "From Your List",
                                badge: "\(library.watchlist.count)",
                                subtitle: "Saved titles ready to play tonight",
                                items: library.watchlist
                            )
                            .focusSection()
                        }

                        if !criticallyAcclaimed.isEmpty {
                            MediaShelfRow(
                                title: "Critically Acclaimed",
                                badge: "Top Rated",
                                subtitle: "Highest-rated films and series loved by viewers",
                                items: criticallyAcclaimed
                            )
                            .focusSection()
                        }

                        if !actionThrills.isEmpty {
                            MediaShelfRow(
                                title: "Action & Thrills",
                                subtitle: "Adrenaline-packed blockbusters and high-stakes rides",
                                items: actionThrills
                            )
                            .focusSection()
                        }

                        if !sciFiFantasy.isEmpty {
                            MediaShelfRow(
                                title: "Sci-Fi & Fantasy",
                                subtitle: "Big worlds, mind-benders, and visionary epics",
                                items: sciFiFantasy
                            )
                            .focusSection()
                        }

                        if !comedyFeelGood.isEmpty {
                            MediaShelfRow(
                                title: "Comedy & Feel-Good",
                                subtitle: "Easy watches, sharp laughs, and comfort favorites",
                                items: comedyFeelGood
                            )
                            .focusSection()
                        }

                        if !crimeMystery.isEmpty {
                            MediaShelfRow(
                                title: "Crime & Mystery",
                                subtitle: "Twisty investigations, noir thrillers, and slow burns",
                                items: crimeMystery
                            )
                            .focusSection()
                        }

                        if !familyAnimation.isEmpty {
                            MediaShelfRow(
                                title: "Family & Animation",
                                subtitle: "Heartwarming animated features and adventures for all ages",
                                items: familyAnimation
                            )
                            .focusSection()
                        }

                        if !animeHits.isEmpty {
                            MediaShelfRow(
                                title: "Anime Hits",
                                badge: "Featured",
                                subtitle: "Trending anime series ready to stream in one click",
                                items: animeHits
                            )
                            .focusSection()
                        }

                        if isLoadingShelves && weThinkYouLike.isEmpty && criticallyAcclaimed.isEmpty {
                            KinoSkeletonShelf(count: 6)
                        }
                    }

                    // Filter Deck (Kind + Sort + Genres + Moods)
                    VStack(alignment: .leading, spacing: 20) {
                        KinoSectionHeader(
                            title: isUnfilteredBrowse ? "Browse Full Catalog" : "Filtered Results",
                            badge: selectedGenre == "All" ? nil : selectedGenre,
                            subtitle: "Filter by type, sort order, genre, or tonight's mood"
                        )
                        filterDeck
                    }
                    .padding(.horizontal, 68)

                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(KinoTheme.gold)
                            .padding(.horizontal, 68)
                    }

                    LazyVGrid(columns: columns, spacing: 44) {
                        ForEach(displayItems, id: \.uniqueKey) { item in
                            NavigationLink(value: item) {
                                MediaPosterCard(item: item)
                            }
                            .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.05))
                            .contextMenu {
                                Button(library.isSaved(item) ? "Remove from My List" : "Add to My List") {
                                    library.toggleWatchlist(item)
                                }
                                Button(library.feedback(for: item) == "like" ? "Remove Like" : "Like") {
                                    library.toggleLike(item)
                                }
                                Button(library.latestProgress(for: item)?.completed == true ? "Mark Unwatched" : "Mark Watched") {
                                    library.markWatchedToggle(item)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 68)
                    .padding(.vertical, 16)

                    if isLoading {
                        HStack {
                            Spacer()
                            ProgressView().tint(KinoTheme.accentSoft).scaleEffect(1.25)
                            Spacer()
                        }
                        .padding(.vertical, 28)
                    } else if hasMore {
                        HStack {
                            Spacer()
                            Button("Load More Titles") {
                                Task { await loadPage(currentPage + 1) }
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())
                            Spacer()
                        }
                        .padding(.vertical, 28)
                    }

                    Spacer(minLength: 72)
                }
            }
            .background(KinoBackdropCanvas())
            .navigationDestination(for: MediaItem.self) { item in
                TitleDetailView(
                    item: item,
                    onPlayStream: onPlayStream,
                    onOpenInBrowser: onOpenInBrowser
                )
            }
            .navigationDestination(item: $surpriseSheetItem) { item in
                TitleDetailView(
                    item: item,
                    onPlayStream: onPlayStream,
                    onOpenInBrowser: onOpenInBrowser
                )
            }
            .fullScreenCover(isPresented: $showSurpriseDeck) {
                SurpriseFiveCardOverlay(
                    profileName: library.activeProfile.name,
                    profileToneHex: library.activeProfile.toneHex,
                    picks: surpriseFive,
                    onSelectDetails: { chosen in
                        showSurpriseDeck = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                            surpriseSheetItem = chosen
                        }
                    },
                    onPlayNow: { chosen in
                        showSurpriseDeck = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                            playTitle(
                                chosen,
                                season: 1,
                                episode: 1,
                                episodeTitle: nil,
                                startTime: 0,
                                duration: Double((chosen.runtime ?? 105) * 60)
                            )
                        }
                    },
                    onDealAgain: {
                        surpriseFive = generateFiveSurprisePicks(excluding: Set(surpriseFive.map(\.uniqueKey)))
                    },
                    onClose: {
                        showSurpriseDeck = false
                    }
                )
            }
            .task {
                if !initialized {
                    selectedKind = initialKind
                    initialized = true
                    await loadInitial()
                }
            }
            .onChange(of: requestToken) { _, _ in
                if initialized && selectedKind != initialKind {
                    selectedKind = initialKind
                    selectedMood = nil
                    Task { await reload() }
                }
            }
            .onChange(of: library.activeProfileId) { _, _ in
                if initialized {
                    Task { await loadPersonalizedShelves() }
                }
            }
            .defaultFocus($pageFocus, .start)
            .onChange(of: pageStartToken) { _, next in
                guard next > 0 else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo("page-top", anchor: .top)
                }
            }
            .onAppear { startSpotlightTimer() }
            .onDisappear { spotlightTask?.cancel() }
            }
        }
    }

    // MARK: - Profile Strip & Surprise Banner

    private var profileStripBar: some View {
        HStack(spacing: 22) {
            KinoProfileAvatar(profile: library.activeProfile, size: 54)

            VStack(alignment: .leading, spacing: 4) {
                Text("Picked for \(library.activeProfile.name)")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(KinoTheme.textPrimary)
                Text(library.activeProfile.description)
                    .font(.system(size: 15))
                    .foregroundStyle(KinoTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                openSurpriseFiveDeck()
            } label: {
                Label("Surprise Me (5 Picks)", systemImage: "sparkles")
                    .font(.system(size: 17, weight: .bold))
            }
            .buttonStyle(KinoAccentPillButtonStyle())

            if let onOpenProfilePicker {
                Button {
                    onOpenProfilePicker()
                } label: {
                    Label("Switch Profile", systemImage: "person.2.fill")
                        .font(.system(size: 17, weight: .semibold))
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .kinoPanel(cornerRadius: 24)
    }

    private var surpriseBannerCard: some View {
        let preview = surprisePick ?? surprisePool.first
        return ZStack(alignment: .leading) {
            LinearGradient(
                colors: [
                    Color(hex: "#1C1A3C"),
                    Color(hex: "#121728"),
                    Color(hex: "#0A0C14")
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let backdrop = preview?.resolvedBackdropURL {
                AsyncImage(url: backdrop) { phase in
                    if case .success(let img) = phase {
                        img
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .opacity(0.32)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 230)
                .clipped()
                .layoutPriority(-1)
            }

            LinearGradient(
                colors: [
                    Color(hex: "#0B0D16").opacity(0.95),
                    Color(hex: "#0B0D16").opacity(0.76),
                    Color(hex: "#0B0D16").opacity(0.32)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            HStack(spacing: 32) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(KinoTheme.gold)
                        Text("CAN'T DECIDE TONIGHT?")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .tracking(1.8)
                            .foregroundStyle(KinoTheme.gold)
                    }

                    Text("Let Us Surprise You")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(KinoTheme.textPrimary)

                    if let pick = preview {
                        Text("Try: \(pick.title)\(pick.displayYear.isEmpty ? "" : " (\(pick.displayYear))")\(pick.rating.map { String(format: " · ★ %.1f", $0) } ?? "")")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Color(hex: "#D1D6E0"))
                            .lineLimit(1)
                    } else {
                        Text("We'll pick a top-rated movie or series tailored for \(library.activeProfile.name).")
                            .font(.system(size: 18))
                            .foregroundStyle(KinoTheme.textSecondary)
                    }
                }

                Spacer()

                HStack(spacing: 14) {
                    Button {
                        openSurpriseFiveDeck()
                    } label: {
                        Label("Reveal 5 Picks", systemImage: "sparkles")
                            .font(.system(size: 18, weight: .bold))
                    }
                    .buttonStyle(KinoPrimaryPillButtonStyle())

                    Button {
                        shuffleSurprisePreview()
                    } label: {
                        Label("Shuffle Preview", systemImage: "shuffle")
                            .font(.system(size: 18, weight: .semibold))
                    }
                    .buttonStyle(KinoGlassPillButtonStyle())

                    if let pick = preview {
                        NavigationLink(value: pick) {
                            Label("Details", systemImage: "info.circle")
                                .font(.system(size: 18, weight: .semibold))
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())
                    }
                }
            }
            .padding(.horizontal, 38)
            .padding(.vertical, 32)
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [KinoTheme.accentSoft.opacity(0.45), KinoTheme.border, Color.white.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
    }

    // MARK: - HeroSpotlight (Exact Web Match + Surprise Me)

    private func heroSpotlight(for item: MediaItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: item.resolvedBackdropURL) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .transition(.opacity.animation(.easeInOut(duration: 0.6)))
                } else {
                    LinearGradient(
                        colors: [KinoTheme.surfaceElevated, KinoTheme.background],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                }
            }
            .id(item.uniqueKey)
            .frame(maxWidth: .infinity)
            .frame(height: 670)
            .clipped()
            .layoutPriority(-1)

            LinearGradient(
                colors: [
                    KinoTheme.background.opacity(0.45),
                    KinoTheme.background.opacity(0.22),
                    KinoTheme.background.opacity(0.86),
                    KinoTheme.background
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [
                    KinoTheme.background.opacity(0.95),
                    KinoTheme.background.opacity(0.58),
                    KinoTheme.background.opacity(0.10),
                    .clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            HStack(alignment: .bottom, spacing: 40) {
                VStack(alignment: .leading, spacing: 18) {
                    // Metadata line
                    HStack(spacing: 12) {
                        Text(item.kind.label)
                            .foregroundStyle(Color(hex: "#CFD6E3"))
                        if !item.displayYear.isEmpty {
                            Text("·").foregroundStyle(Color.white.opacity(0.3))
                            Text(item.displayYear).foregroundStyle(Color(hex: "#CFD6E3"))
                        }
                        if let rt = item.formattedRuntime {
                            Text("·").foregroundStyle(Color.white.opacity(0.3))
                            Text(rt).foregroundStyle(Color(hex: "#CFD6E3"))
                        }
                        if !item.displayGenres.isEmpty {
                            Text("·").foregroundStyle(Color.white.opacity(0.3))
                            Text(item.displayGenres.prefix(2).joined(separator: ", "))
                                .foregroundStyle(KinoTheme.accentSoft)
                        }
                        if let rating = item.rating, rating > 0 {
                            Text("·").foregroundStyle(Color.white.opacity(0.3))
                            HStack(spacing: 5) {
                                Image(systemName: "star.fill").foregroundStyle(KinoTheme.gold)
                                Text(String(format: "%.1f", rating)).foregroundStyle(.white)
                            }
                        }
                    }
                    .font(.system(size: 18, weight: .semibold))

                    Text(item.title)
                        .font(.system(size: 62, weight: .bold))
                        .foregroundStyle(KinoTheme.textPrimary)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.6), radius: 18, y: 6)

                    if !item.displaySynopsis.isEmpty {
                        Text(item.displaySynopsis)
                            .font(.system(size: 20))
                            .foregroundStyle(Color(hex: "#D1D6E0").opacity(0.92))
                            .lineLimit(3)
                            .frame(maxWidth: 820, alignment: .leading)
                    }

                    HStack(spacing: 16) {
                        if let prog = library.latestProgress(for: item), !prog.completed {
                            Button {
                                playTitle(item, season: prog.season, episode: prog.episode, episodeTitle: prog.episodeTitle, startTime: prog.position, duration: max(prog.duration, 5400))
                            } label: {
                                Label("Resume \(prog.formattedPosition)", systemImage: "play.fill")
                                    .font(.system(size: 19, weight: .bold))
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())
                            .focused($pageFocus, equals: .start)
                        } else {
                            Button {
                                playTitle(item, season: 1, episode: 1, episodeTitle: nil, startTime: 0, duration: Double((item.runtime ?? 105) * 60))
                            } label: {
                                Label("Watch Now", systemImage: "play.fill")
                                    .font(.system(size: 19, weight: .bold))
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())
                            .focused($pageFocus, equals: .start)
                        }

                        NavigationLink(value: item) {
                            Label("Details", systemImage: "info.circle")
                                .font(.system(size: 19, weight: .semibold))
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())

                        Button {
                            library.toggleWatchlist(item)
                        } label: {
                            Label(
                                library.isSaved(item) ? "In My List" : "My List",
                                systemImage: library.isSaved(item) ? "checkmark" : "plus"
                            )
                            .font(.system(size: 19, weight: .semibold))
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())

                        Button {
                            openSurpriseFiveDeck()
                        } label: {
                            Label("Surprise Me", systemImage: "sparkles")
                                .font(.system(size: 19, weight: .semibold))
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())
                    }
                    .padding(.top, 8)
                }

                Spacer()

                // Slide indicators + prev/next controls
                if spotlightItems.count > 1 {
                    HStack(spacing: 18) {
                        HStack(spacing: 8) {
                            ForEach(0..<spotlightItems.count, id: \.self) { idx in
                                let active = idx == (spotlightIndex % spotlightItems.count)
                                Capsule()
                                    .fill(active ? Color.white : Color.white.opacity(0.28))
                                    .frame(width: active ? 42 : 10, height: 7)
                                    .animation(.easeOut(duration: 0.25), value: spotlightIndex)
                            }
                        }

                        Button {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                spotlightIndex = (spotlightIndex - 1 + spotlightItems.count) % spotlightItems.count
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(Color.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(KinoPlainFocusStyle(cornerRadius: 999))

                        Button {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                spotlightIndex = (spotlightIndex + 1) % spotlightItems.count
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(Color.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(KinoPlainFocusStyle(cornerRadius: 999))
                    }
                    .padding(.bottom, 12)
                }
            }
            .padding(.horizontal, 68)
            .padding(.bottom, 52)
            .focused($heroFocused)
            .focusSection()
        }
        .frame(height: 670)
    }

    // MARK: - Filter Deck

    private var filterDeck: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 24) {
                HStack(spacing: 8) {
                    ForEach(kinds, id: \.value) { option in
                        Button(option.label) {
                            selectedKind = option.value
                            selectedMood = nil
                            Task { await reload() }
                        }
                        .buttonStyle(KinoSegmentButtonStyle(isActive: selectedKind == option.value))
                    }
                }
                .padding(7)
                .kinoPanel(cornerRadius: 16)
                .focusSection()

                HStack(spacing: 8) {
                    ForEach(sorts, id: \.value) { option in
                        Button(option.label) {
                            selectedSort = option.value
                            Task { await reload() }
                        }
                        .buttonStyle(KinoSegmentButtonStyle(isActive: selectedSort == option.value))
                    }
                }
                .padding(7)
                .kinoPanel(cornerRadius: 16)
                .focusSection()

                Spacer()
            }

            // Genres horizontal strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(genres, id: \.self) { genre in
                        Button(genre) {
                            selectedGenre = genre
                            selectedMood = nil
                            Task { await reload() }
                        }
                        .buttonStyle(KinoSegmentButtonStyle(isActive: selectedGenre == genre && selectedMood == nil))
                    }
                }
                .padding(.vertical, 6)
            }
            .focusSection()

            // Mood quick-filters
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(moods, id: \.id) { mood in
                        Button(mood.label) {
                            if selectedMood == mood.id {
                                selectedMood = nil
                                selectedGenre = "All"
                            } else {
                                selectedMood = mood.id
                                if let g = mood.genre { selectedGenre = g } else { selectedGenre = "All" }
                                if let k = mood.kind { selectedKind = k }
                                if mood.id == "critics" { selectedSort = "top_rated" }
                            }
                            Task { await reload() }
                        }
                        .buttonStyle(KinoSegmentButtonStyle(isActive: selectedMood == mood.id))
                    }
                }
                .padding(.vertical, 4)
            }
            .focusSection()
        }
    }

    // MARK: - Actions

    private func playTitle(
        _ item: MediaItem,
        season: Int,
        episode: Int,
        episodeTitle: String?,
        startTime: Double,
        duration: Double
    ) {
        let candidates = StreamAnalyser.candidates(
            for: item,
            season: season,
            episode: episode,
            startTime: startTime,
            preferredServer: library.preferredServer,
            subtitleLang: library.preferredSubtitle
        )
        let safeDuration = max(duration, 5400)

        library.streamAnalyser.launchFastest(
            title: item.title,
            subtitle: "Checking \(candidates.count) servers for fastest start…",
            candidates: candidates,
            cacheKey: "media:\(item.uniqueKey):s\(season)e\(episode)"
        ) { winner, ordered in
            library.upsertProgress(
                item: item,
                season: season,
                episode: episode,
                episodeTitle: episodeTitle,
                position: max(startTime, 10),
                duration: safeDuration
            )
            library.activeTheaterSession = TheaterSession(
                primaryURL: winner.urlString,
                alternateURL: ordered.dropFirst().first?.urlString,
                title: item.title,
                subtitle: item.kind == .movie ? nil : "S\(season) · E\(episode)",
                mediaItem: item,
                season: season,
                episode: episode,
                episodeTitle: episodeTitle,
                durationSeconds: safeDuration,
                isBackupActive: winner.isBackup,
                candidates: ordered,
                activeCandidateIndex: 0
            )
            onOpenInBrowser(winner.urlString)
        }
    }

    private func shuffleSurprisePreview() {
        let pool = surprisePool
        guard !pool.isEmpty else { return }
        if pool.count == 1 {
            surprisePick = pool[0]
            return
        }
        let candidates = pool.filter { $0.uniqueKey != surprisePick?.uniqueKey }
        surprisePick = (candidates.isEmpty ? pool : candidates).randomElement()
    }

    private func generateFiveSurprisePicks(excluding previousKeys: Set<String> = []) -> [MediaItem] {
        let pool = surprisePool
        guard !pool.isEmpty else { return [] }
        let watchedKeys = Set(library.continueWatching.map { "\($0.kind.rawValue):\($0.id)" })

        // Strongly prefer personalized recommendations & unwatched titles first
        var prioritized: [MediaItem] = []
        var seen = Set<String>()
        func addIfEligible(_ item: MediaItem, allowPrevious: Bool = false) {
            guard !seen.contains(item.uniqueKey) else { return }
            guard !library.dislikedKeys.contains(item.uniqueKey) else { return }
            if !allowPrevious && previousKeys.contains(item.uniqueKey) { return }
            seen.insert(item.uniqueKey)
            prioritized.append(item)
        }

        let personal = (weThinkYouLike + becauseYouWatched.flatMap(\.items)).shuffled()
        for item in personal where !watchedKeys.contains(item.uniqueKey) {
            addIfEligible(item)
        }
        for item in pool.shuffled() where !watchedKeys.contains(item.uniqueKey) {
            addIfEligible(item)
        }
        // Fallback if pool is tiny or user watched almost everything
        if prioritized.count < 5 {
            for item in pool.shuffled() {
                addIfEligible(item, allowPrevious: true)
                if prioritized.count >= 5 { break }
            }
        }
        return Array(prioritized.prefix(5))
    }

    private func openSurpriseFiveDeck() {
        let dealt = generateFiveSurprisePicks()
        guard !dealt.isEmpty else { return }
        surpriseFive = dealt
        surprisePick = dealt.first
        showSurpriseDeck = true
    }

    private func pickSurpriseAndOpen(autoplay: Bool) {
        openSurpriseFiveDeck()
    }

    // MARK: - Networking & Timer

    private func startSpotlightTimer() {
        spotlightTask?.cancel()
        spotlightTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, spotlightItems.count > 1, !heroFocused else { continue }
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.45)) {
                        spotlightIndex = (spotlightIndex + 1) % spotlightItems.count
                    }
                }
            }
        }
    }

    @MainActor
    private func loadInitial() async {
        async let topTask = library.api.fetchTopTen(base: library.serverURL, kind: "all")
        async let discoverTask = reload()
        async let curatedTask = loadCuratedGenreShelves()

        if let topResp = try? await topTask {
            topTen = topResp.items.map(\.item)
        }
        await discoverTask
        await curatedTask
        await loadPersonalizedShelves()
        if surprisePick == nil {
            shuffleSurprisePreview()
        }
    }

    @MainActor
    private func loadCuratedGenreShelves() async {
        isLoadingShelves = true
        async let acclaimedTask = library.api.fetchDiscover(base: library.serverURL, kind: "all", sort: "top_rated", page: 1)
        async let actionTask = library.api.fetchDiscover(base: library.serverURL, kind: "all", sort: "popular", genre: "Action", page: 1)
        async let sciFiTask = library.api.fetchDiscover(base: library.serverURL, kind: "all", sort: "popular", genre: "Sci-Fi", page: 1)
        async let comedyTask = library.api.fetchDiscover(base: library.serverURL, kind: "all", sort: "popular", genre: "Comedy", page: 1)
        async let crimeTask = library.api.fetchDiscover(base: library.serverURL, kind: "all", sort: "popular", genre: "Crime", page: 1)
        async let animationTask = library.api.fetchDiscover(base: library.serverURL, kind: "all", sort: "popular", genre: "Animation", page: 1)
        async let animeTask = library.api.fetchDiscover(base: library.serverURL, kind: "anime", sort: "popular", page: 1)

        if let r = try? await acclaimedTask { criticallyAcclaimed = filterDisliked(r.results) }
        if let r = try? await actionTask { actionThrills = filterDisliked(r.results) }
        if let r = try? await sciFiTask { sciFiFantasy = filterDisliked(r.results) }
        if let r = try? await comedyTask { comedyFeelGood = filterDisliked(r.results) }
        if let r = try? await crimeTask { crimeMystery = filterDisliked(r.results) }
        if let r = try? await animationTask { familyAnimation = filterDisliked(r.results) }
        if let r = try? await animeTask { animeHits = filterDisliked(r.results) }
        isLoadingShelves = false
    }

    @MainActor
    private func loadPersonalizedShelves() async {
        isLoadingShelves = true
        let profile = library.activeProfile
        let topKeys = Set(topTen.map(\.uniqueKey))

        // 1. Build up to 2 distinct movie/TV seeds for "Because You Watched <Title>"
        var seeds: [MediaItem] = []
        var seenSeedKeys = Set<String>()

        func appendSeed(_ item: MediaItem) {
            guard item.kind == .movie || item.kind == .tv else { return }
            guard !seenSeedKeys.contains(item.uniqueKey) else { return }
            seenSeedKeys.insert(item.uniqueKey)
            seeds.append(item)
        }

        // Prefer active profile's recent watch history
        for entry in library.continueWatching {
            appendSeed(entry.toMediaItem)
            if seeds.count >= 2 { break }
        }
        // Then liked items from watchlist or top ten
        if seeds.count < 2 {
            for item in library.watchlist where library.likedKeys.contains(item.uniqueKey) {
                appendSeed(item)
                if seeds.count >= 2 { break }
            }
        }
        // Graceful fallback to Top 10 so shelves are always vibrant even for brand-new profiles
        if seeds.count < 2 {
            for item in topTen {
                appendSeed(item)
                if seeds.count >= 2 { break }
            }
        }

        // Fetch recommendations for up to 2 seeds + starter-genre picks in parallel
        let seed0 = seeds.indices.contains(0) ? seeds[0] : nil
        let seed1 = seeds.indices.contains(1) ? seeds[1] : nil
        let starterGenre0 = profile.starterGenres.indices.contains(0) ? profile.starterGenres[0] : "Drama"
        let starterGenre1 = profile.starterGenres.indices.contains(1) ? profile.starterGenres[1] : "Thriller"

        async let rec0Task = fetchRecsSafely(for: seed0)
        async let rec1Task = fetchRecsSafely(for: seed1)
        async let taste0Task = fetchDiscoverSafely(genre: starterGenre0, sort: "top_rated")
        async let taste1Task = fetchDiscoverSafely(genre: starterGenre1, sort: "popular")

        let rec0 = await rec0Task
        let rec1 = await rec1Task
        let taste0 = await taste0Task
        let taste1 = await taste1Task

        var builtShelves: [RecommendationShelf] = []
        if let s = seed0, let list = rec0?.results {
            let clean = filterDisliked(list).filter { $0.uniqueKey != s.uniqueKey }
            if !clean.isEmpty {
                builtShelves.append(RecommendationShelf(id: "seed-\(s.uniqueKey)", seedTitle: s.title, items: Array(clean.prefix(16))))
            }
        }
        if let s = seed1, let list = rec1?.results {
            let clean = filterDisliked(list).filter { $0.uniqueKey != s.uniqueKey }
            if !clean.isEmpty {
                builtShelves.append(RecommendationShelf(id: "seed-\(s.uniqueKey)", seedTitle: s.title, items: Array(clean.prefix(16))))
            }
        }
        becauseYouWatched = builtShelves

        // 2. Blend "We Think You'll Like" from recommendations + profile's starter genres, avoiding duplicates & Top 10
        var seen = topKeys
        var blended: [MediaItem] = []
        let sources: [[MediaItem]] = [
            rec0?.results ?? [],
            taste0?.results ?? [],
            rec1?.results ?? [],
            taste1?.results ?? []
        ]
        let maxLen = sources.map(\.count).max() ?? 0
        for idx in 0..<maxLen {
            for src in sources where idx < src.count {
                let candidate = src[idx]
                if !seen.contains(candidate.uniqueKey) && !library.dislikedKeys.contains(candidate.uniqueKey) {
                    seen.insert(candidate.uniqueKey)
                    blended.append(candidate)
                }
            }
            if blended.count >= 20 { break }
        }
        weThinkYouLike = blended
        isLoadingShelves = false
    }

    private func fetchRecsSafely(for seed: MediaItem?) async -> RecommendationsResponse? {
        guard let seed else { return nil }
        return try? await library.api.fetchRecommendations(base: library.serverURL, kind: seed.kind, id: seed.id)
    }

    private func fetchDiscoverSafely(genre: String, sort: String) async -> DiscoverResponse? {
        try? await library.api.fetchDiscover(base: library.serverURL, kind: "all", sort: sort, genre: genre, page: 1)
    }

    private func filterDisliked(_ list: [MediaItem]) -> [MediaItem] {
        list.filter { !library.dislikedKeys.contains($0.uniqueKey) }
    }

    @MainActor
    private func reload() async {
        items = []
        currentPage = 1
        hasMore = false
        await loadPage(1)
    }

    @MainActor
    private func loadPage(_ page: Int) async {
        loadRequestId += 1
        let reqId = loadRequestId
        isLoading = true
        errorMessage = nil
        do {
            let response = try await library.api.fetchDiscover(
                base: library.serverURL,
                kind: selectedKind,
                sort: selectedSort,
                genre: selectedGenre == "All" ? nil : selectedGenre,
                page: page
            )
            guard reqId == loadRequestId else { return }
            let existingKeys = Set(items.map(\.uniqueKey))
            let uniqueNew = response.results.filter { !existingKeys.contains($0.uniqueKey) }
            items.append(contentsOf: uniqueNew)
            currentPage = page
            hasMore = response.hasMore ?? false
        } catch {
            guard reqId == loadRequestId else { return }
            errorMessage = error.localizedDescription
        }
        if reqId == loadRequestId {
            isLoading = false
        }
    }
}

// MARK: - 5-Card Animated "Let Us Surprise You" Picker

private struct SurpriseFiveCardOverlay: View {
    let profileName: String
    let profileToneHex: [String]
    let picks: [MediaItem]
    let onSelectDetails: (MediaItem) -> Void
    let onPlayNow: (MediaItem) -> Void
    let onDealAgain: () -> Void
    let onClose: () -> Void

    @State private var dealRound = 0
    @State private var dealtFlags: [Bool] = [false, false, false, false, false]
    @State private var headerVisible = false
    @State private var selectedIndex: Int = 2
    @State private var dealTask: Task<Void, Never>?
    @FocusState private var focusedIndex: Int?
    @Namespace private var deckScope

    private var accentColor: Color { Color(hex: profileToneHex.first ?? "#6366F1") }
    private var focusedItem: MediaItem? {
        guard !picks.isEmpty else { return nil }
        let idx = max(0, min(picks.count - 1, focusedIndex ?? selectedIndex))
        return picks[idx]
    }

    private func fanAngle(for idx: Int, count: Int) -> Double {
        let mid = Double(count - 1) / 2.0
        return (Double(idx) - mid) * 2.8
    }

    private func fanOffsetY(for idx: Int, count: Int) -> CGFloat {
        let mid = Double(count - 1) / 2.0
        let dist = abs(Double(idx) - mid)
        return CGFloat(dist * dist * 8.0)
    }

    private func stackStartOffsetX(for idx: Int, count: Int) -> CGFloat {
        let mid = Double(count - 1) / 2.0
        return CGFloat((mid - Double(idx)) * 255.0)
    }

    var body: some View {
        ZStack {
            // Pitch-obsidian cinema canvas
            Color(hex: "#030407").ignoresSafeArea()

            // Blurred full-bleed backdrop crossfading to the currently focused card
            if let backdrop = focusedItem?.resolvedBackdropURL {
                AsyncImage(url: backdrop) { phase in
                    if case .success(let img) = phase {
                        img
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .opacity(0.28)
                            .blur(radius: 26)
                            .transition(.opacity.animation(.easeInOut(duration: 0.45)))
                    }
                }
                .id(focusedItem?.uniqueKey ?? "none")
                .ignoresSafeArea()
            }

            RadialGradient(
                colors: [accentColor.opacity(0.32), .clear],
                center: .center,
                startRadius: 40,
                endRadius: 820
            )
            .ignoresSafeArea()

            LinearGradient(
                colors: [Color(hex: "#040508").opacity(0.84), Color(hex: "#040508").opacity(0.55), Color(hex: "#040508").opacity(0.95)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 30) {
                // Header
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(KinoTheme.gold)
                        Text("PICKED JUST FOR \(profileName.uppercased())")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .tracking(3.4)
                            .foregroundStyle(KinoTheme.gold)
                    }

                    Text("Let Us Surprise You")
                        .font(.system(size: 50, weight: .bold))
                        .tracking(-1.0)
                        .foregroundStyle(.white)

                    Text("5 hand-picked titles we think you'll love — choose one to play or explore.")
                        .font(.system(size: 19))
                        .foregroundStyle(KinoTheme.textSecondary)
                }
                .opacity(headerVisible ? 1 : 0)
                .offset(y: headerVisible ? 0 : -14)

                // 5-Card Theatrical Deal Row
                HStack(spacing: 28) {
                    ForEach(Array(picks.enumerated()), id: \.element.uniqueKey) { idx, item in
                        let isDealt = idx < dealtFlags.count && dealtFlags[idx]
                        let isFocused = focusedIndex == idx
                        let tilt = isFocused ? 0.0 : (isDealt ? fanAngle(for: idx, count: picks.count) : Double(idx - 2) * 8.0)
                        let yOff = isFocused ? -14.0 : (isDealt ? fanOffsetY(for: idx, count: picks.count) : 130.0)
                        let xOff = isDealt ? 0.0 : stackStartOffsetX(for: idx, count: picks.count)

                        Button {
                            onSelectDetails(item)
                        } label: {
                            SurprisePickCard(item: item, pickNumber: idx + 1, isFocused: isFocused, accentColor: accentColor)
                        }
                        .buttonStyle(KinoFocusCardStyle(cornerRadius: 22, scale: 1.07))
                        .focused($focusedIndex, equals: idx)
                        .prefersDefaultFocus(idx == min(2, max(0, picks.count - 1)), in: deckScope)
                        .rotationEffect(.degrees(tilt))
                        .offset(x: xOff, y: yOff)
                        .scaleEffect(isDealt ? 1.0 : 0.46)
                        .opacity(isDealt ? 1.0 : 0.0)
                        .zIndex(isFocused ? 40 : Double(10 - abs(idx - 2)))
                        .animation(.spring(response: 0.62, dampingFraction: 0.72), value: isDealt)
                        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: isFocused)
                    }
                }
                .focusScope(deckScope)
                .focusSection()
                .padding(.vertical, 16)

                // Focused Card Live Preview Panel
                if let item = focusedItem {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            Text(item.title)
                                .font(.system(size: 32, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            if let rating = item.rating, rating > 0 {
                                HStack(spacing: 5) {
                                    Image(systemName: "star.fill").foregroundStyle(KinoTheme.gold)
                                    Text(String(format: "%.1f", rating)).foregroundStyle(.white)
                                }
                                .font(.system(size: 18, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.10), in: Capsule())
                            }
                        }

                        HStack(spacing: 10) {
                            Text(item.kind.label)
                            if !item.displayYear.isEmpty { Text("· \(item.displayYear)") }
                            if let rt = item.formattedRuntime { Text("· \(rt)") }
                            if !item.displayGenres.isEmpty {
                                Text("· \(item.displayGenres.prefix(3).joined(separator: ", "))")
                                    .foregroundStyle(KinoTheme.accentSoft)
                            }
                        }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(KinoTheme.textSecondary)

                        if !item.displaySynopsis.isEmpty {
                            Text(item.displaySynopsis)
                                .font(.system(size: 17))
                                .foregroundStyle(Color(hex: "#D5DBE7"))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .frame(maxWidth: 940)
                        }

                        HStack(spacing: 16) {
                            Button {
                                onPlayNow(item)
                            } label: {
                                Label("Watch Now", systemImage: "play.fill")
                                    .font(.system(size: 18, weight: .bold))
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())

                            Button {
                                onSelectDetails(item)
                            } label: {
                                Label("Details", systemImage: "info.circle")
                                    .font(.system(size: 18, weight: .semibold))
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())

                            Button {
                                onDealAgain()
                                dealRound += 1
                                playDealAnimation()
                            } label: {
                                Label("Deal 5 New Picks", systemImage: "shuffle")
                                    .font(.system(size: 18, weight: .semibold))
                            }
                            .buttonStyle(KinoAccentPillButtonStyle())

                            Button("Close") {
                                onClose()
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                        }
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 22)
                    .kinoPanel(cornerRadius: 24)
                    .padding(.horizontal, 68)
                    .focusSection()
                    .animation(.easeOut(duration: 0.22), value: item.uniqueKey)
                }
            }
            .padding(.vertical, 36)
        }
        .onAppear { playDealAnimation() }
        .onDisappear { dealTask?.cancel() }
        .onChange(of: focusedIndex) { _, next in
            if let next { selectedIndex = next }
        }
        .onExitCommand { onClose() }
    }

    private func playDealAnimation() {
        dealTask?.cancel()
        dealtFlags = Array(repeating: false, count: max(5, picks.count))
        headerVisible = false
        withAnimation(.easeOut(duration: 0.35)) {
            headerVisible = true
        }
        let targetFocus = min(2, max(0, picks.count - 1))
        let total = picks.count
        dealTask = Task {
            for idx in 0..<total {
                let waitMs = idx == 0 ? 90 : 110
                try? await Task.sleep(for: .milliseconds(waitMs))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    if idx < dealtFlags.count {
                        withAnimation(.spring(response: 0.62, dampingFraction: 0.72)) {
                            dealtFlags[idx] = true
                        }
                    }
                    if idx == targetFocus {
                        selectedIndex = targetFocus
                        focusedIndex = targetFocus
                    }
                }
            }
        }
    }
}

private struct SurprisePickCard: View {
    let item: MediaItem
    let pickNumber: Int
    let isFocused: Bool
    let accentColor: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            AsyncImage(url: item.resolvedPosterURL) { phase in
                switch phase {
                case .success(let img):
                    img
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                default:
                    LinearGradient(
                        colors: [KinoTheme.surfaceElevated, KinoTheme.surface],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay(
                        VStack(spacing: 10) {
                            Image(systemName: "film")
                                .font(.system(size: 36))
                                .foregroundStyle(KinoTheme.textMuted)
                            Text(item.title)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(KinoTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 14)
                        }
                    )
                }
            }
            .frame(width: 266, height: 398)
            .clipped()

            LinearGradient(
                colors: [.clear, .clear, Color.black.opacity(0.88)],
                startPoint: .top,
                endPoint: .bottom
            )

            // Top badge: Pick #1..5 + Star rating
            HStack {
                Text("#\(pickNumber)")
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .foregroundStyle(Color(hex: "#050609"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        LinearGradient(colors: [KinoTheme.gold, .white], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: Capsule()
                    )
                Spacer()
                if let rating = item.rating, rating > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill").foregroundStyle(KinoTheme.gold)
                        Text(String(format: "%.1f", rating)).foregroundStyle(.white)
                    }
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.72), in: Capsule())
                }
            }
            .padding(14)

            // Bottom title overlay
            VStack {
                Spacer()
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(item.kind.label)\(item.displayYear.isEmpty ? "" : " · \(item.displayYear)")")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.76))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        }
        .frame(width: 266, height: 398)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [isFocused ? .white : accentColor.opacity(0.45), Color.white.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isFocused ? 2.5 : 1.2
                )
        )
        .shadow(color: isFocused ? accentColor.opacity(0.55) : .black.opacity(0.75), radius: isFocused ? 30 : 18, y: 12)
    }
}
