import SwiftUI

/// 3-Pillar Command Hub mirroring `src/components/HomeHubView.tsx`,
/// followed by Top 10 Trending and curated catalog shelves.
struct HomeView: View {
    @Environment(LibraryStore.self) private var library
    var pageStartToken: Int = 0
    let onPlayStream: (PlayableStream) -> Void
    let onNavigate: (KinoNavSection, String?) -> Void
    let onOpenInBrowser: (String) -> Void

    private enum PageFocusTarget: Hashable { case start }
    @FocusState private var pageFocus: PageFocusTarget?

    @State private var now = Date()
    @State private var topTen: [MediaItem] = []
    @State private var popularMovies: [MediaItem] = []
    @State private var popularSeries: [MediaItem] = []
    @State private var liveSports: [SportsDirectoryItem] = []
    @State private var guideChannels: [TvGuideChannel] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var mediaSlideIdx = 0
    @State private var clockTask: Task<Void, Never>?
    @State private var slideTask: Task<Void, Never>?

    private var summaryLine: String {
        var parts: [String] = []
        let cwCount = library.everyoneWatching.count
        if cwCount > 0 { parts.append("\(cwCount) movies & shows") }
        if !library.recentSports.isEmpty { parts.append("\(library.recentSports.count) sports") }
        if !library.recentTv.isEmpty {
            parts.append("\(library.recentTv.count) \(library.recentTv.count == 1 ? "channel" : "channels")")
        }
        return parts.isEmpty ? "Movies & TV Shows · Sports · Live TV" : parts.joined(separator: " · ")
    }

    private var timeString: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: now)
    }

    private var dateString: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "EEE, MMM d"
        return fmt.string(from: now)
    }

    private var liveNowCount: Int {
        liveSports.filter(\.isLive).count
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 44) {
                    homeHeader
                        .id("page-top")
                        .padding(.horizontal, 68)
                        .padding(.top, 26)
                        .focusSection()

                    if let errorMessage {
                        HStack(spacing: 18) {
                            Image(systemName: "wifi.slash")
                                .font(.title2)
                                .foregroundStyle(KinoTheme.gold)
                            Text(errorMessage)
                                .foregroundStyle(KinoTheme.textSecondary)
                            Spacer()
                            Button("Retry") {
                                Task { await load() }
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())
                        }
                        .padding(24)
                        .kinoPanel(cornerRadius: 20)
                        .padding(.horizontal, 68)
                        .focusSection()
                    }

                    // Pillar 1: Movies & TV Shows (full-width across top)
                    moviesAndTvPillar
                        .padding(.horizontal, 68)
                        .focusSection()

                    // Pillars 2 & 3: Sports (left) + TV (right) aligned evenly
                    HStack(alignment: .top, spacing: 32) {
                        sportsPillar
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .focusSection()
                        tvPillar
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .focusSection()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 68)
                    .focusSection()

                    // Editorial shelves below the 3-pillar hub
                    if !topTen.isEmpty {
                        MediaShelfRow(
                            title: "Trending Now",
                            badge: "Top 10",
                            subtitle: "Most watched movies and series today",
                            items: topTen,
                            showRanks: true
                        )
                    }

                    if !popularMovies.isEmpty {
                        MediaShelfRow(
                            title: "Popular Movies",
                            subtitle: "Curated cinema picks ready to explore",
                            items: popularMovies
                        )
                    }

                    if !popularSeries.isEmpty {
                        MediaShelfRow(
                            title: "Popular Series",
                            subtitle: "Acclaimed television & binge-worthy seasons",
                            items: popularSeries
                        )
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
            .task {
                if topTen.isEmpty && popularMovies.isEmpty {
                    await load()
                }
            }
            .onAppear {
                startTimers()
            }
            .defaultFocus($pageFocus, .start)
            .onChange(of: pageStartToken) { _, next in
                guard next > 0 else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo("page-top", anchor: .top)
                }
            }
            .onDisappear {
                clockTask?.cancel()
                slideTask?.cancel()
            }
            }
        }
    }

    // MARK: - Editorial Header

    private var homeHeader: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .bottom, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text("COMMAND HUB")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .tracking(2.2)
                            .foregroundStyle(KinoTheme.accentSoft)
                        if liveNowCount > 0 {
                            HStack(spacing: 6) {
                                KinoLiveDot()
                                Text("\(liveNowCount) LIVE NOW")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .tracking(1.0)
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(KinoTheme.live.opacity(0.22), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(KinoTheme.live.opacity(0.45), lineWidth: 1))
                        }
                    }

                    Text("Home")
                        .font(.system(size: 54, weight: .bold))
                        .tracking(-1.2)
                        .foregroundStyle(KinoTheme.textPrimary)

                    Text(summaryLine)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color(hex: "#98A2B4"))
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 3) {
                    Text(timeString)
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .foregroundStyle(KinoTheme.textPrimary)
                    Text(dateString.uppercased())
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .tracking(1.4)
                        .foregroundStyle(KinoTheme.gold.opacity(0.9))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .kinoPanel(cornerRadius: 16)
            }

            // Left-aligned page start action bar so pressing Down from the top bar always begins on the left.
            HStack(spacing: 12) {
                if let latestAction = latestResumeAction {
                    Button {
                        latestAction.action()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 16, weight: .bold))
                            Text(latestAction.label)
                                .font(.system(size: 18, weight: .bold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: 420)
                    }
                    .buttonStyle(KinoPrimaryPillButtonStyle())
                    .focused($pageFocus, equals: .start)
                } else {
                    Button {
                        onNavigate(.moviesTV, "all")
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 16, weight: .bold))
                            Text("Explore Movies & TV")
                                .font(.system(size: 18, weight: .bold))
                        }
                    }
                    .buttonStyle(KinoPrimaryPillButtonStyle())
                    .focused($pageFocus, equals: .start)
                }

                Button("Sports") {
                    onNavigate(.sports, nil)
                }
                .buttonStyle(KinoGlassPillButtonStyle())

                Button("Live TV") {
                    onNavigate(.tv, nil)
                }
                .buttonStyle(KinoGlassPillButtonStyle())

                Spacer()
            }

            Rectangle()
                .fill(Color.white.opacity(0.065))
                .frame(height: 1)
        }
    }

    private var latestResumeAction: (label: String, action: () -> Void)? {
        if let top = library.continueWatching.first {
            return (
                label: "Resume \(top.title)",
                action: { resumeEntry(top) }
            )
        }
        if let sport = library.recentSports.first {
            return (
                label: "Resume \(sport.title)",
                action: { openRecentSport(sport) }
            )
        }
        if let tv = library.recentTv.first {
            return (
                label: "Tune \(tv.name)",
                action: { openRecentTv(tv) }
            )
        }
        if let first = topTen.first {
            return (
                label: "Explore \(first.title)",
                action: { onNavigate(.moviesTV, "all") }
            )
        }
        return nil
    }

    // MARK: - Pillar 1: Movies & TV Shows

    private var moviesAndTvPillar: some View {
        let watching = library.everyoneWatching
        let saved = library.watchlist

        return VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("Movies & TV Shows")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(KinoTheme.textPrimary)
                    Text(watching.isEmpty ? (saved.isEmpty ? "Ready to watch" : "\(saved.count) saved") : "\(watching.count) watching")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(KinoTheme.textMuted)
                }

                Spacer()

                HStack(spacing: 8) {
                    Button("Movies") {
                        onNavigate(.moviesTV, "movie")
                    }
                    .buttonStyle(KinoSegmentButtonStyle(isActive: false))

                    Button("TV Shows") {
                        onNavigate(.moviesTV, "tv")
                    }
                    .buttonStyle(KinoSegmentButtonStyle(isActive: false))

                    Button {
                        onNavigate(.moviesTV, "all")
                    } label: {
                        HStack(spacing: 6) {
                            Text("Open All")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(KinoGlassPillButtonStyle())
                }
            }

            if !watching.isEmpty {
                let safeIdx = mediaSlideIdx % watching.count
                let featured = watching[safeIdx]
                let secondary = Array(watching.enumerated().filter { $0.offset != safeIdx }.prefix(4).map(\.element))

                HStack(alignment: .top, spacing: 26) {
                    featuredWatchingTile(featured, totalCount: watching.count, currentIdx: safeIdx)
                        .frame(maxWidth: .infinity)

                    if !secondary.isEmpty {
                        VStack(spacing: 10) {
                            ForEach(secondary) { entry in
                                secondaryWatchingRow(entry)
                            }
                        }
                        .frame(width: 500)
                    }
                }
            } else if !saved.isEmpty {
                let featured = saved[0]
                HStack(alignment: .top, spacing: 26) {
                    NavigationLink(value: featured) {
                        showcaseBannerTile(
                            title: featured.title,
                            subtitle: "Saved in My List · \(featured.kind.label) · \(featured.displayYear)",
                            imageURL: featured.resolvedBackdropURL,
                            buttonLabel: "Open"
                        )
                    }
                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.02))
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 10) {
                        ForEach(saved.dropFirst().prefix(4), id: \.uniqueKey) { item in
                            NavigationLink(value: item) {
                                HStack(spacing: 14) {
                                    AsyncImage(url: item.resolvedBackdropURL) { phase in
                                        if case .success(let image) = phase {
                                            image.resizable().aspectRatio(contentMode: .fill)
                                        } else {
                                            KinoTheme.surfaceElevated
                                        }
                                    }
                                    .frame(width: 96, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title)
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundStyle(KinoTheme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(item.kind.label) · \(item.displayYear)")
                                            .font(.system(size: 14, design: .monospaced))
                                            .foregroundStyle(KinoTheme.textMuted)
                                    }
                                    Spacer()
                                    Image(systemName: "play.fill")
                                        .font(.caption)
                                        .foregroundStyle(KinoTheme.textSecondary)
                                }
                                .padding(12)
                                .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(KinoFocusCardStyle(cornerRadius: 14, scale: 1.02))
                        }
                    }
                    .frame(width: 480)
                }
            } else {
                // Twin showcase cards matching HomeHubView empty state
                HStack(spacing: 24) {
                    Button {
                        onNavigate(.moviesTV, "movie")
                    } label: {
                        showcaseBannerTile(
                            title: "Movies",
                            subtitle: "Start a film and resume right here.",
                            imageURL: popularMovies.first?.resolvedBackdropURL,
                            buttonLabel: "Browse"
                        )
                    }
                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.03))

                    Button {
                        onNavigate(.moviesTV, "tv")
                    } label: {
                        showcaseBannerTile(
                            title: "TV Shows",
                            subtitle: "Track episodes and binge lists.",
                            imageURL: popularSeries.first?.resolvedBackdropURL,
                            buttonLabel: "Browse"
                        )
                    }
                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.03))
                }
            }
        }
        .padding(30)
        .kinoPanel(cornerRadius: 26)
    }

    private func featuredWatchingTile(_ entry: WatchProgressEntry, totalCount: Int, currentIdx: Int) -> some View {
        let profile = KinoProfile.find(entry.profileId)
        return Button {
            resumeEntry(entry)
        } label: {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: entry.toMediaItem.resolvedBackdropURL) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        KinoTheme.surfaceElevated
                    }
                }
                .frame(height: 318)
                .frame(maxWidth: .infinity)
                .clipped()

                LinearGradient(
                    colors: [Color.black.opacity(0.28), Color.black.opacity(0.18), Color.black.opacity(0.94)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 0) {
                    // Profile pill + episode label
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            KinoProfileAvatar(profile: profile, size: 26)
                            Text(profile.name)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 14)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))

                        Text("\(entry.kind.label) · \(entry.episodeLabel)")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.84))
                        Spacer()
                    }

                    Spacer()

                    HStack(alignment: .bottom, spacing: 18) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.title)
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(entry.completed ? "Finished" : "Paused at \(entry.formattedPosition)\(entry.episodeTitle.map { " · \($0)" } ?? "")")
                                .font(.system(size: 15, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                        }

                        Spacer()

                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [.white, Color(hex: "#E7ECF6")], startPoint: .top, endPoint: .bottom))
                                .frame(width: 54, height: 54)
                                .shadow(color: .white.opacity(0.35), radius: 14, y: 4)
                            Image(systemName: "play.fill")
                                .font(.system(size: 20, weight: .black))
                                .foregroundStyle(Color(hex: "#050609"))
                                .offset(x: 2)
                        }
                    }
                    .padding(.bottom, 14)

                    // Progress bar
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.22))
                            Capsule()
                                .fill(LinearGradient(colors: [Color(hex: "#CFD7E4"), .white], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, geo.size.width * entry.progressRatio))
                        }
                    }
                    .frame(height: 5)

                    if totalCount > 1 {
                        HStack(spacing: 8) {
                            ForEach(0..<min(totalCount, 10), id: \.self) { idx in
                                Capsule()
                                    .fill(idx == currentIdx ? Color.white : Color.white.opacity(0.32))
                                    .frame(width: idx == currentIdx ? 28 : 8, height: 6)
                            }
                        }
                        .padding(.top, 12)
                    }
                }
                .padding(24)
            }
            .frame(height: 318)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
        }
        .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.025))
    }

    private func secondaryWatchingRow(_ entry: WatchProgressEntry) -> some View {
        let profile = KinoProfile.find(entry.profileId)
        return Button {
            resumeEntry(entry)
        } label: {
            HStack(spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    AsyncImage(url: entry.toMediaItem.resolvedBackdropURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().aspectRatio(contentMode: .fill)
                        } else {
                            KinoTheme.surfaceElevated
                        }
                    }
                    .frame(width: 102, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    KinoProfileAvatar(profile: profile, size: 22)
                        .padding(4)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(KinoTheme.textPrimary)
                        .lineLimit(1)
                    Text("\(profile.name) · \(entry.episodeLabel) · \(entry.formattedPosition)")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(KinoTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer()
                Image(systemName: "play.fill")
                    .font(.caption)
                    .foregroundStyle(KinoTheme.textSecondary)
            }
            .padding(12)
            .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        }
        .buttonStyle(KinoFocusCardStyle(cornerRadius: 14, scale: 1.02))
    }

    private func showcaseBannerTile(title: String, subtitle: String, imageURL: URL?, buttonLabel: String) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let imageURL {
                AsyncImage(url: imageURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        KinoTheme.surfaceElevated
                    }
                }
                .frame(height: 256)
                .frame(maxWidth: .infinity)
                .clipped()
            } else {
                LinearGradient(
                    colors: [KinoTheme.surfaceElevated, Color(hex: "#0A0C12")],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
                .frame(height: 256)
            }

            LinearGradient(
                colors: [Color.black.opacity(0.28), Color.black.opacity(0.55), Color.black.opacity(0.95)],
                startPoint: .top,
                endPoint: .bottom
            )

            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer()
                Text(buttonLabel)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(hex: "#050609"))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(LinearGradient(colors: [.white, Color(hex: "#E7ECF6")], startPoint: .top, endPoint: .bottom), in: Capsule())
            }
            .padding(24)
        }
        .frame(height: 256)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    // MARK: - Pillar 2: Sports

    private var sportsPillar: some View {
        let recent = library.recentSports
        let featuredRecent = recent.first
        let fallbackLive = liveSports.first

        return VStack(alignment: .leading, spacing: 22) {
            HStack {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Sports")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(KinoTheme.textPrimary)
                    Text(!recent.isEmpty ? "\(recent.count) recent" : (liveNowCount > 0 ? "\(liveNowCount) live now" : (isLoading ? "Loading…" : "Live hub")))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(KinoTheme.textMuted)
                }
                Spacer()
                Button {
                    onNavigate(.sports, nil)
                } label: {
                    HStack(spacing: 6) {
                        Text("Open Sports")
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                    }
                    .font(.system(size: 15, weight: .semibold))
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }

            if let entry = featuredRecent {
                Button {
                    openRecentSport(entry)
                } label: {
                    sportHighlightTile(
                        title: entry.title,
                        subtitle: "\(entry.league) · \(entry.providerLabel)",
                        statusLabel: entry.status == "live" ? "LIVE" : formatRelativeDate(entry.watchedAt),
                        isLive: entry.status == "live",
                        posterURL: sanitizeURL(entry.posterUrl),
                        homeLogo: entry.homeLogo,
                        awayLogo: entry.awayLogo,
                        toneHex: entry.tone
                    )
                }
                .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.03))

                ForEach(recent.dropFirst().prefix(3)) { sub in
                    Button {
                        openRecentSport(sub)
                    } label: {
                        HStack(spacing: 14) {
                            KinoTeamLogo(urlString: sub.homeLogo, size: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sub.title)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(KinoTheme.textPrimary)
                                    .lineLimit(1)
                                Text("\(sub.league) · \(formatRelativeDate(sub.watchedAt))")
                                    .font(.system(size: 13))
                                    .foregroundStyle(KinoTheme.textMuted)
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                                .font(.caption)
                                .foregroundStyle(KinoTheme.textSecondary)
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 14, scale: 1.02))
                }
            } else if let live = fallbackLive {
                Button {
                    library.recordSportsWatch(item: live)
                    if let direct = live.directVideoSources.first,
                       let stream = PlayableStream(id: live.id, title: live.title, subtitle: live.league, urlString: direct.embedUrl, isLive: live.isLive) {
                        onPlayStream(stream)
                    } else if let embed = live.sources.first?.embedUrl {
                        onOpenInBrowser(embed)
                    } else {
                        onNavigate(.sports, nil)
                    }
                } label: {
                    sportHighlightTile(
                        title: live.title,
                        subtitle: "\(live.league) · \(live.providerLabel)",
                        statusLabel: live.formattedKickoff,
                        isLive: live.isLive,
                        posterURL: sanitizeURL(live.posterUrl),
                        homeLogo: live.homeLogo,
                        awayLogo: live.awayLogo,
                        toneHex: live.tone
                    )
                }
                .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.03))

                ForEach(liveSports.dropFirst().prefix(3)) { sub in
                    Button {
                        library.recordSportsWatch(item: sub)
                        if let direct = sub.directVideoSources.first,
                           let stream = PlayableStream(id: sub.id, title: sub.title, subtitle: sub.league, urlString: direct.embedUrl, isLive: sub.isLive) {
                            onPlayStream(stream)
                        } else if let embed = sub.sources.first?.embedUrl {
                            onOpenInBrowser(embed)
                        } else {
                            onNavigate(.sports, nil)
                        }
                    } label: {
                        HStack(spacing: 14) {
                            KinoTeamLogo(urlString: sub.homeLogo, size: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sub.title)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(KinoTheme.textPrimary)
                                    .lineLimit(1)
                                Text("\(sub.league) · \(sub.formattedKickoff)")
                                    .font(.system(size: 13))
                                    .foregroundStyle(KinoTheme.textMuted)
                            }
                            Spacer()
                            if sub.isLive { KinoLiveDot() }
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 14, scale: 1.02))
                }
            } else {
                Button {
                    onNavigate(.sports, nil)
                } label: {
                    sportHighlightTile(
                        title: "Live Sports & Fixtures",
                        subtitle: "Scoreboards, live matches, and HD streams",
                        statusLabel: "SPORTS HUB",
                        isLive: false,
                        posterURL: nil,
                        homeLogo: nil,
                        awayLogo: nil,
                        toneHex: ["#1A2238", "#0A0D14"]
                    )
                }
                .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.03))
            }
            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(maxHeight: .infinity, alignment: .top)
        .kinoPanel(cornerRadius: 26)
    }

    private func sportHighlightTile(
        title: String,
        subtitle: String,
        statusLabel: String,
        isLive: Bool,
        posterURL: URL?,
        homeLogo: String?,
        awayLogo: String?,
        toneHex: [String]
    ) -> some View {
        let colors = toneHex.count >= 2 ? toneHex.map { Color(hex: $0) } : [Color(hex: "#182132"), Color(hex: "#090C12")]
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)

            if let posterURL {
                AsyncImage(url: posterURL) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .opacity(0.72)
                    }
                }
                .frame(height: 230)
                .frame(maxWidth: .infinity)
                .clipped()
            }

            LinearGradient(
                colors: [Color.black.opacity(0.35), Color.black.opacity(0.45), Color.black.opacity(0.95)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    if isLive { KinoLiveDot() }
                    Text(statusLabel)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(isLive ? Color(hex: "#FCA5A5") : .white.opacity(0.85))
                    Spacer()
                }
                Spacer()
                HStack(alignment: .bottom, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        if homeLogo != nil || awayLogo != nil {
                            HStack(spacing: 10) {
                                KinoTeamLogo(urlString: homeLogo, size: 32)
                                KinoTeamLogo(urlString: awayLogo, size: 32)
                            }
                        }
                        Text(title)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(subtitle)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [.white, Color(hex: "#E7ECF6")], startPoint: .top, endPoint: .bottom))
                            .frame(width: 46, height: 46)
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .black))
                            .foregroundStyle(Color(hex: "#050609"))
                            .offset(x: 1)
                    }
                }
            }
            .padding(22)
        }
        .frame(height: 230)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    // MARK: - Pillar 3: Live TV (Complete EPG Metadata)

    private struct HomeTvSlot: Identifiable {
        let id: String
        let name: String
        let network: String
        let fallbackSubtitle: String
        let monogram: String
        let toneHex: [String]
        let isDirectHD: Bool
        let streamUrl: String?
        let officialUrl: String?
        let watchedAt: Date?
        let guideChannel: TvGuideChannel?

        var nowProgram: TvGuideProgram? {
            guideChannel?.programs.first(where: \.isLiveNow)
        }

        var nextProgram: TvGuideProgram? {
            let nowMs = Date().timeIntervalSince1970 * 1000
            return guideChannel?.programs.first { $0.startMs > nowMs }
        }
    }

    private var homeTvSlots: [HomeTvSlot] {
        let recent = library.recentTv
        if !recent.isEmpty {
            return Array(recent.prefix(4).map { entry in
                let matched = matchTvGuideChannel(id: entry.id, name: entry.name, in: guideChannels)
                return HomeTvSlot(
                    id: entry.id,
                    name: entry.name,
                    network: matched?.network ?? (entry.streamUrl != nil ? "Direct HD" : "Live TV"),
                    fallbackSubtitle: entry.subtitle,
                    monogram: entry.monogram,
                    toneHex: entry.toneHex,
                    isDirectHD: entry.streamUrl != nil,
                    streamUrl: entry.streamUrl,
                    officialUrl: entry.officialUrl ?? matched?.liveUrl,
                    watchedAt: entry.watchedAt,
                    guideChannel: matched
                )
            })
        }

        // Prefer guide channels currently on air so Home TV pillar immediately shows complete live metadata
        let onAirGuide = guideChannels.filter { $0.programs.contains(where: \.isLiveNow) }
        if !onAirGuide.isEmpty {
            return Array(onAirGuide.prefix(4).map { gch in
                let direct = LiveTvCatalog.channels.first { d in
                    matchTvGuideChannel(id: d.id, name: d.name, in: [gch]) != nil
                }
                return HomeTvSlot(
                    id: direct?.id ?? gch.id,
                    name: gch.name,
                    network: gch.network,
                    fallbackSubtitle: direct.map { "\($0.group) · \($0.category)" } ?? gch.network,
                    monogram: gch.monogram,
                    toneHex: gch.tone,
                    isDirectHD: direct != nil,
                    streamUrl: direct?.streamUrl,
                    officialUrl: gch.liveUrl,
                    watchedAt: nil,
                    guideChannel: gch
                )
            })
        }

        return Array(LiveTvCatalog.channels.prefix(4).map { ch in
            let matched = matchTvGuideChannel(id: ch.id, name: ch.name, in: guideChannels)
            return HomeTvSlot(
                id: ch.id,
                name: ch.name,
                network: matched?.network ?? ch.group,
                fallbackSubtitle: "\(ch.group) · \(ch.category) · \(ch.tagline)",
                monogram: ch.monogram,
                toneHex: ch.toneHex,
                isDirectHD: true,
                streamUrl: ch.streamUrl,
                officialUrl: matched?.liveUrl,
                watchedAt: nil,
                guideChannel: matched
            )
        })
    }

    private var tvPillar: some View {
        let slots = homeTvSlots
        let liveGuideCount = guideChannels.filter { $0.programs.contains(where: \.isLiveNow) }.count
        let headerMeta: String = {
            if liveGuideCount > 0 { return "\(liveGuideCount) on air now" }
            if !library.recentTv.isEmpty { return "\(library.recentTv.count) recent" }
            return "\(LiveTvCatalog.channels.count) HD channels"
        }()

        return VStack(alignment: .leading, spacing: 22) {
            HStack {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("TV")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(KinoTheme.textPrimary)
                    Text(headerMeta)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(KinoTheme.textMuted)
                }
                Spacer()
                Button {
                    onNavigate(.tv, nil)
                } label: {
                    HStack(spacing: 6) {
                        Text("Open TV")
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                    }
                    .font(.system(size: 15, weight: .semibold))
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }

            if let featured = slots.first {
                Button {
                    openTvSlot(featured)
                } label: {
                    tvHighlightTile(featured)
                }
                .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.03))

                ForEach(slots.dropFirst()) { slot in
                    Button {
                        openTvSlot(slot)
                    } label: {
                        tvSecondaryRow(slot)
                    }
                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 14, scale: 1.02))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(maxHeight: .infinity, alignment: .top)
        .kinoPanel(cornerRadius: 26)
    }

    private func tvHighlightTile(_ slot: HomeTvSlot) -> some View {
        let colors = slot.toneHex.count >= 2 ? slot.toneHex.map { Color(hex: $0) } : [Color(hex: "#152330"), Color(hex: "#090C12")]
        let dot = Color(hex: tvNetworkAccentColor(for: slot.network))
        let nowProg = slot.nowProgram
        let nextProg = slot.nextProgram

        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color.white.opacity(0.14), .clear], center: .topTrailing, startRadius: 10, endRadius: 380)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    if let logoURL = BroadcastLogoURL.url(for: slot.id, serverURL: library.serverURL) {
                        AsyncImage(url: logoURL) { phase in
                            if case .success(let image) = phase {
                                image.resizable().aspectRatio(contentMode: .fit)
                                    .frame(maxWidth: 112, maxHeight: 46, alignment: .leading)
                            } else {
                                Text(slot.monogram)
                                    .font(.system(size: 24, weight: .black, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    } else {
                        Text(slot.monogram)
                            .font(.system(size: 24, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Circle().fill(dot).frame(width: 8, height: 8)
                            Text(slot.name)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        Text("\(slot.network) · \(slot.isDirectHD ? "HD Live" : "Live TV")")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(slot.isDirectHD ? KinoTheme.emerald : KinoTheme.accentSoft)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        KinoLiveDot()
                        Text(nowProg != nil ? "ON AIR" : "LIVE")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.54), in: Capsule())
                }

                Spacer(minLength: 10)

                HStack(alignment: .bottom, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let now = nowProg {
                            HStack(spacing: 8) {
                                Text("NOW")
                                    .font(.system(size: 11, weight: .black, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(KinoTheme.live, in: Capsule())
                                Text(now.timeRangeLabel)
                                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.84))
                                if let meta = now.metadataLine {
                                    Text("· \(meta)")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(KinoTheme.accentSoft)
                                        .lineLimit(1)
                                }
                            }

                            Text(now.title)
                                .font(.system(size: 23, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            if let desc = now.cleanDescription {
                                Text(desc)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.76))
                                    .lineLimit(2)
                            }
                        } else {
                            Text(slot.name)
                                .font(.system(size: 23, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(slot.fallbackSubtitle)
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(2)
                        }
                    }

                    Spacer()

                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [.white, Color(hex: "#E7ECF6")], startPoint: .top, endPoint: .bottom))
                            .frame(width: 46, height: 46)
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .black))
                            .foregroundStyle(Color(hex: "#050609"))
                            .offset(x: 1)
                    }
                }

                if let now = nowProg {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.18))
                            Capsule()
                                .fill(LinearGradient(colors: [dot, KinoTheme.accentSoft], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, geo.size.width * now.progressFraction))
                        }
                    }
                    .frame(height: 5)
                    .padding(.top, 12)
                }

                if let next = nextProg {
                    HStack(spacing: 6) {
                        Text("NEXT")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.60))
                        Text(next.startTimeLabel)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(KinoTheme.accentSoft)
                        Text(next.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }
                    .padding(.top, 8)
                }
            }
            .padding(22)
        }
        .frame(height: 266)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }

    private func tvSecondaryRow(_ slot: HomeTvSlot) -> some View {
        let dot = Color(hex: tvNetworkAccentColor(for: slot.network))
        let nowProg = slot.nowProgram
        let nextProg = slot.nextProgram

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                tvMonogramChip(monogram: slot.monogram, toneHex: slot.toneHex)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Circle().fill(dot).frame(width: 7, height: 7)
                        Text(slot.name)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(KinoTheme.textPrimary)
                            .lineLimit(1)
                        Text(slot.isDirectHD ? "HD" : "LIVE")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(slot.isDirectHD ? KinoTheme.emerald : KinoTheme.accentSoft)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.06), in: Capsule())
                    }

                    if let now = nowProg {
                        Text("\(now.title) · \(now.timeRangeLabel)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(KinoTheme.textSecondary)
                            .lineLimit(1)
                        if let meta = now.metadataLine ?? nextProg.map({ "Next \($0.startTimeLabel): \($0.title)" }) {
                            Text(meta)
                                .font(.system(size: 12))
                                .foregroundStyle(KinoTheme.textMuted)
                                .lineLimit(1)
                        }
                    } else if let watchedAt = slot.watchedAt {
                        Text("\(slot.fallbackSubtitle) · \(formatRelativeDate(watchedAt))")
                            .font(.system(size: 13))
                            .foregroundStyle(KinoTheme.textMuted)
                            .lineLimit(1)
                    } else {
                        Text(slot.fallbackSubtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(KinoTheme.textMuted)
                            .lineLimit(1)
                    }
                }

                Spacer()
                if nowProg != nil {
                    KinoLiveDot()
                } else {
                    Image(systemName: "play.fill").font(.caption).foregroundStyle(KinoTheme.textSecondary)
                }
            }

            if let now = nowProg {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(LinearGradient(colors: [dot, KinoTheme.accentSoft], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(8, geo.size.width * now.progressFraction))
                    }
                }
                .frame(height: 3.5)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
    }

    private func tvMonogramChip(monogram: String, toneHex: [String]) -> some View {
        let colors = toneHex.count >= 2 ? toneHex.map { Color(hex: $0) } : [KinoTheme.surfaceElevated, KinoTheme.surface]
        return Text(monogram)
            .font(.system(size: 16, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 56, height: 40)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    // MARK: - Actions & Data Loading

    private func resumeEntry(_ entry: WatchProgressEntry) {
        let mediaItem = entry.toMediaItem
        let startTime = entry.completed ? 0 : entry.position
        let candidates = StreamAnalyser.candidates(
            for: mediaItem,
            season: entry.season,
            episode: entry.episode,
            startTime: startTime,
            preferredServer: library.preferredServer,
            subtitleLang: library.preferredSubtitle,
            savedDirectURL: entry.streamUrl
        )
        library.streamAnalyser.launchFastest(
            title: entry.title,
            subtitle: "Checking \(candidates.count) servers for fastest start…",
            candidates: candidates,
            cacheKey: "media:\(entry.key)"
        ) { winner, ordered in
            if winner.isDirectVideo,
               let stream = PlayableStream(
                id: entry.key,
                title: entry.title,
                subtitle: entry.episodeLabel,
                urlString: winner.urlString,
                isLive: false,
                resumeSeconds: startTime,
                mediaItem: mediaItem,
                season: entry.season,
                episode: entry.episode,
                episodeTitle: entry.episodeTitle,
                fallbackURLs: ordered.filter { $0.isDirectVideo && $0.urlString != winner.urlString }.map(\.urlString)
               ) {
                onPlayStream(stream)
            } else {
                library.activeTheaterSession = TheaterSession(
                    primaryURL: winner.urlString,
                    alternateURL: ordered.dropFirst().first?.urlString,
                    title: entry.title,
                    subtitle: entry.kind == .movie ? nil : entry.episodeLabel,
                    mediaItem: mediaItem,
                    season: entry.season,
                    episode: entry.episode,
                    episodeTitle: entry.episodeTitle,
                    durationSeconds: max(entry.duration, 5400),
                    isBackupActive: winner.isBackup,
                    candidates: ordered,
                    activeCandidateIndex: 0
                )
                onOpenInBrowser(winner.urlString)
            }
        }
    }

    private func openRecentSport(_ entry: RecentSportsEntry) {
        let candidates = StreamAnalyser.candidates(
            directURL: entry.streamUrl,
            fallbackURL: entry.pageUrl,
            name: entry.title
        )
        guard !candidates.isEmpty else {
            onNavigate(.sports, nil)
            return
        }
        library.streamAnalyser.launchFastest(
            title: entry.title,
            subtitle: "Checking \(candidates.count) sports feeds…",
            candidates: candidates,
            cacheKey: "sport:\(entry.id)"
        ) { winner, ordered in
            if winner.isDirectVideo,
               let stream = PlayableStream(
                id: entry.id,
                title: entry.title,
                subtitle: entry.league,
                urlString: winner.urlString,
                isLive: entry.status == "live",
                fallbackURLs: ordered.filter { $0.isDirectVideo && $0.urlString != winner.urlString }.map(\.urlString)
               ) {
                onPlayStream(stream)
            } else {
                library.activeTheaterSession = TheaterSession(
                    primaryURL: winner.urlString,
                    alternateURL: ordered.dropFirst().first?.urlString,
                    title: entry.title,
                    subtitle: entry.league,
                    mediaItem: nil,
                    season: 1,
                    episode: 1,
                    episodeTitle: nil,
                    durationSeconds: 0,
                    isBackupActive: winner.isBackup,
                    candidates: ordered,
                    activeCandidateIndex: 0
                )
                onOpenInBrowser(winner.urlString)
            }
        }
    }

    private func openRecentTv(_ entry: RecentTvEntry) {
        let candidates = StreamAnalyser.candidates(
            directURL: entry.streamUrl,
            fallbackURL: entry.officialUrl,
            name: entry.name
        )
        guard !candidates.isEmpty else {
            onNavigate(.tv, nil)
            return
        }
        library.streamAnalyser.launchFastest(
            title: entry.name,
            subtitle: "Checking live TV sources…",
            candidates: candidates,
            cacheKey: "tv:\(entry.id)"
        ) { winner, ordered in
            if winner.isDirectVideo,
               let stream = PlayableStream(
                id: entry.id,
                title: entry.name,
                subtitle: entry.subtitle,
                urlString: winner.urlString,
                isLive: true,
                fallbackURLs: ordered.filter { $0.isDirectVideo && $0.urlString != winner.urlString }.map(\.urlString)
               ) {
                onPlayStream(stream)
            } else {
                library.activeTheaterSession = TheaterSession(
                    primaryURL: winner.urlString,
                    alternateURL: ordered.dropFirst().first?.urlString,
                    title: entry.name,
                    subtitle: entry.subtitle,
                    mediaItem: nil,
                    season: 1,
                    episode: 1,
                    episodeTitle: nil,
                    durationSeconds: 0,
                    isBackupActive: winner.isBackup,
                    candidates: ordered,
                    activeCandidateIndex: 0
                )
                onOpenInBrowser(winner.urlString)
            }
        }
    }

    private func openTvSlot(_ slot: HomeTvSlot) {
        let subtitle = slot.nowProgram?.title ?? slot.fallbackSubtitle
        library.recordTvWatch(
            id: slot.id,
            name: slot.name,
            subtitle: subtitle,
            monogram: slot.monogram,
            toneHex: slot.toneHex,
            streamUrl: slot.streamUrl,
            officialUrl: slot.officialUrl
        )
        let candidates = StreamAnalyser.candidates(
            directURL: slot.streamUrl,
            fallbackURL: slot.officialUrl,
            name: slot.name
        )
        guard !candidates.isEmpty else {
            onNavigate(.tv, nil)
            return
        }
        library.streamAnalyser.launchFastest(
            title: slot.name,
            subtitle: "Checking live TV sources…",
            candidates: candidates,
            cacheKey: "tv:\(slot.id)"
        ) { winner, ordered in
            if winner.isDirectVideo,
               let stream = PlayableStream(
                id: slot.id,
                title: slot.name,
                subtitle: subtitle,
                urlString: winner.urlString,
                isLive: true,
                fallbackURLs: ordered.filter { $0.isDirectVideo && $0.urlString != winner.urlString }.map(\.urlString)
               ) {
                onPlayStream(stream)
            } else {
                library.activeTheaterSession = TheaterSession(
                    primaryURL: winner.urlString,
                    alternateURL: ordered.dropFirst().first?.urlString,
                    title: slot.name,
                    subtitle: subtitle,
                    mediaItem: nil,
                    season: 1,
                    episode: 1,
                    episodeTitle: nil,
                    durationSeconds: 0,
                    isBackupActive: winner.isBackup,
                    candidates: ordered,
                    activeCandidateIndex: 0
                )
                onOpenInBrowser(winner.urlString)
            }
        }
    }

    private func startTimers() {
        clockTask?.cancel()
        clockTask = Task {
            while !Task.isCancelled {
                await MainActor.run { now = Date() }
                try? await Task.sleep(for: .seconds(20))
            }
        }
        slideTask?.cancel()
        slideTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5.5))
                guard !Task.isCancelled else { break }
                await MainActor.run {
                    if library.everyoneWatching.count > 1 {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            mediaSlideIdx += 1
                        }
                    }
                }
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            async let topTask = library.api.fetchTopTen(base: library.serverURL, kind: "all")
            async let moviesTask = library.api.fetchDiscover(base: library.serverURL, kind: "movie", sort: "popular", page: 1)
            async let tvTask = library.api.fetchDiscover(base: library.serverURL, kind: "tv", sort: "popular", page: 1)
            async let sportsTask = library.api.fetchSportsDirectory(base: library.serverURL)
            async let guideTask = library.api.fetchTvGuide(base: library.serverURL)

            let (topResp, moviesResp, tvResp) = try await (topTask, moviesTask, tvTask)
            topTen = topResp.items.map(\.item)
            popularMovies = moviesResp.results
            popularSeries = tvResp.results
            if let sportsResp = try? await sportsTask {
                liveSports = sportsResp.items.sorted { lhs, rhs in
                    let score: (SportsDirectoryItem) -> Int = { $0.isLive ? 0 : ($0.is247 ? 1 : 2) }
                    return score(lhs) < score(rhs)
                }
            }
            if let guideResp = try? await guideTask {
                guideChannels = guideResp.channels
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
