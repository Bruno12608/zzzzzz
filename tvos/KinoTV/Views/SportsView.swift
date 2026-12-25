import SwiftUI

struct SportsView: View {
    @Environment(LibraryStore.self) private var library
    var pageStartToken: Int = 0
    let onPlayStream: (PlayableStream) -> Void
    var onOpenInBrowser: ((String) -> Void)? = nil

    private enum PageFocusTarget: Hashable {
        case start
        case tab(String)
    }
    @FocusState private var pageFocus: PageFocusTarget?

    @State private var fixtures: [SportsFixture] = []
    @State private var directoryItems: [SportsDirectoryItem] = []
    @State private var statusFilter: String = "all"
    @State private var categoryFilter: String = "All"
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var showAddStream = false
    @State private var newName = ""
    @State private var newURL = ""
    @State private var streamError: String?
    @State private var feedPickerItem: SportsDirectoryItem? = nil
    @State private var scoreRefreshTask: Task<Void, Never>?

    private struct StatusOption: Identifiable {
        let id: String
        let label: String
        let icon: String
    }

    private let statusTabs: [StatusOption] = [
        StatusOption(id: "all", label: "All Events", icon: "square.grid.2x2"),
        StatusOption(id: "live", label: "Live Now", icon: "dot.radiowaves.left.and.right"),
        StatusOption(id: "24/7", label: "24/7 Live", icon: "tv"),
        StatusOption(id: "upcoming", label: "Upcoming", icon: "clock"),
        StatusOption(id: "hd", label: "HD Streams", icon: "sparkles.tv")
    ]

    private var availableCategories: [String] {
        var set = Set<String>()
        for item in directoryItems where !item.category.isEmpty {
            set.insert(item.category)
        }
        return ["All"] + set.sorted()
    }

    private var filteredDirectory: [SportsDirectoryItem] {
        directoryItems.filter { item in
            let matchesStatus: Bool
            switch statusFilter {
            case "live": matchesStatus = item.isLive
            case "24/7": matchesStatus = item.is247
            case "upcoming": matchesStatus = !item.isLive && !item.is247
            case "hd": matchesStatus = !item.directVideoSources.isEmpty
            default: matchesStatus = true
            }
            let matchesCat = categoryFilter == "All" || item.category == categoryFilter
            return matchesStatus && matchesCat
        }
    }

    private var liveCount: Int {
        directoryItems.filter(\.isLive).count
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 36) {
                    headerSection
                        .id("page-top")
                        .padding(.horizontal, 68)
                        .padding(.top, 26)

                    // Clean, full-width filter deck (predictable Up/Down movement between tabs, filters, scores & broadcasts)
                    filterDeck
                        .padding(.horizontal, 68)

                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(KinoTheme.gold)
                            .padding(.horizontal, 68)
                    }

                    // Saved custom sports streams
                    if !library.customStreams.isEmpty {
                        VStack(alignment: .leading, spacing: 18) {
                            KinoSectionHeader(title: "Custom Streams", badge: "\(library.customStreams.count)")
                                .padding(.horizontal, 68)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 26) {
                                    ForEach(library.customStreams) { saved in
                                        customStreamCard(saved)
                                    }
                                }
                                .padding(.horizontal, 68)
                                .padding(.vertical, 14)
                            }
                        }
                        .focusSection()
                    }

                    // Live Scores & Fixtures ticker (tappable to jump to matching broadcast!)
                    if !fixtures.isEmpty {
                        VStack(alignment: .leading, spacing: 18) {
                            KinoSectionHeader(
                                title: "Live Scores & Fixtures",
                                badge: "\(fixtures.filter(\.isLive).count) live",
                                subtitle: "Select a match to open its live broadcast"
                            )
                            .padding(.horizontal, 68)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 24) {
                                    ForEach(fixtures.prefix(24)) { fixture in
                                        scoreCard(fixture)
                                    }
                                }
                                .padding(.horizontal, 68)
                                .padding(.vertical, 14)
                            }
                        }
                        .focusSection()
                    }

                    // Broadcast Grid
                    if !filteredDirectory.isEmpty {
                        VStack(alignment: .leading, spacing: 18) {
                            KinoSectionHeader(
                                title: "Broadcasts",
                                badge: "\(filteredDirectory.count)",
                                subtitle: "Select any match to watch — events with multiple feeds let you choose your source"
                            )
                            .padding(.horizontal, 68)

                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 30, alignment: .top), count: 3),
                                spacing: 30
                            ) {
                                ForEach(filteredDirectory.prefix(48)) { event in
                                    broadcastCard(event)
                                }
                            }
                            .padding(.horizontal, 68)
                        }
                        .focusSection()
                    } else if isLoading {
                        KinoSkeletonGrid(count: 6, minWidth: 380, cardHeight: 236)
                            .padding(.horizontal, 68)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "sportscourt")
                                .font(.system(size: 38))
                                .foregroundStyle(KinoTheme.textMuted)
                            Text("No broadcasts match the selected filter.")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(KinoTheme.textPrimary)
                            Button("Show All Events") {
                                statusFilter = "all"
                                categoryFilter = "All"
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                            .padding(.top, 6)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                    }

                    Spacer(minLength: 72)
                }
            }
            .background(KinoBackdropCanvas())
            .sheet(isPresented: $showAddStream) {
                addStreamSheet
            }
            .sheet(item: $feedPickerItem) { event in
                feedPickerSheet(for: event)
            }
            .task {
                if fixtures.isEmpty && directoryItems.isEmpty {
                    await load()
                }
            }
            .defaultFocus($pageFocus, .start)
            .onChange(of: pageStartToken) { _, next in
                guard next > 0 else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo("page-top", anchor: .top)
                }
            }
            .onAppear { startScoreAutoRefresh() }
            .onDisappear { scoreRefreshTask?.cancel() }
            }
        }
    }

    // MARK: - Header & Clean Filter Deck

    private var headerSection: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    KinoLiveDot()
                    Text("LIVE SPORTS HUB")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .tracking(2.2)
                        .foregroundStyle(KinoTheme.accentSoft)
                }
                Text("Sports")
                    .font(.system(size: 48, weight: .bold))
                    .foregroundStyle(KinoTheme.textPrimary)
                Text("Live scoreboards, upcoming fixtures, and multi-feed coverage.")
                    .font(.callout)
                    .foregroundStyle(KinoTheme.textSecondary)
            }
            Spacer()
            HStack(spacing: 14) {
                Button {
                    showAddStream = true
                } label: {
                    Label("Add Stream", systemImage: "plus")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(KinoGlassPillButtonStyle())

                Button {
                    Task { await load() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }
        }
    }

    private var filterDeck: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(statusTabs) { tab in
                    let isActive = statusFilter == tab.id
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            statusFilter = tab.id
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if tab.id == "live" {
                                Circle()
                                    .fill(isActive ? KinoTheme.live : KinoTheme.live.opacity(0.85))
                                    .frame(width: 8, height: 8)
                            } else {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            Text(tab.label)
                                .font(.system(size: 16, weight: isActive ? .bold : .semibold))
                            if tab.id == "live" && liveCount > 0 {
                                Text("\(liveCount)")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(isActive ? Color.black.opacity(0.14) : KinoTheme.live.opacity(0.28), in: Capsule())
                            }
                        }
                    }
                    .buttonStyle(KinoSegmentButtonStyle(isActive: isActive))
                    .focused($pageFocus, equals: tab.id == "all" ? .start : .tab(tab.id))
                }
            }
            .padding(7)
            .kinoPanel(cornerRadius: 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()

            if availableCategories.count > 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(availableCategories, id: \.self) { cat in
                            let isActive = categoryFilter == cat
                            Button(cat) {
                                withAnimation(.easeOut(duration: 0.12)) {
                                    categoryFilter = cat
                                }
                            }
                            .buttonStyle(KinoSegmentButtonStyle(isActive: isActive))
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
            }
        }
    }

    // MARK: - Cards

    private func customStreamCard(_ saved: CustomStream) -> some View {
        Button {
            if let stream = PlayableStream(
                id: saved.id,
                title: saved.name,
                subtitle: saved.category,
                urlString: saved.url,
                isLive: true
            ) {
                onPlayStream(stream)
            }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(KinoTheme.emerald)
                    Spacer()
                    Text("HD STREAM")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(KinoTheme.emerald)
                }
                Text(saved.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(KinoTheme.textPrimary)
                    .lineLimit(1)
                Text(saved.category)
                    .font(.caption)
                    .foregroundStyle(KinoTheme.textSecondary)
            }
            .padding(24)
            .frame(width: 320, height: 158, alignment: .leading)
            .kinoPanel(cornerRadius: 20)
        }
        .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.04))
        .contextMenu {
            Button("Play Stream") {
                if let stream = PlayableStream(
                    id: saved.id,
                    title: saved.name,
                    subtitle: saved.category,
                    urlString: saved.url,
                    isLive: true
                ) {
                    onPlayStream(stream)
                }
            }
            Button("Remove Stream", role: .destructive) {
                library.removeCustomStream(saved)
            }
        }
    }

    private func scoreCard(_ fixture: SportsFixture) -> some View {
        let matched = findMatchingBroadcast(for: fixture)
        return Button {
            if let matched {
                handleEventTap(matched)
            } else if liveCount > 0 {
                withAnimation(.easeOut(duration: 0.14)) {
                    statusFilter = "live"
                    categoryFilter = "All"
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(fixture.league.uppercased())
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(KinoTheme.accentSoft)
                        .lineLimit(1)
                    Spacer()
                    if fixture.isLive {
                        HStack(spacing: 5) {
                            KinoLiveDot()
                            Text(fixture.statusDetail)
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                    } else {
                        Text(fixture.statusDetail)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(KinoTheme.textMuted)
                    }
                }

                if let home = fixture.home, let away = fixture.away {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            KinoTeamLogo(urlString: home.logoUrl, size: 26)
                            Text(home.name)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(KinoTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(home.score ?? "–")
                                .font(.system(size: 22, weight: .bold, design: .monospaced))
                                .foregroundStyle(fixture.isLive ? .white : KinoTheme.textSecondary)
                        }
                        HStack(spacing: 10) {
                            KinoTeamLogo(urlString: away.logoUrl, size: 26)
                            Text(away.name)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(KinoTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(away.score ?? "–")
                                .font(.system(size: 22, weight: .bold, design: .monospaced))
                                .foregroundStyle(fixture.isLive ? .white : KinoTheme.textSecondary)
                        }
                    }
                } else {
                    Text(fixture.name)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(KinoTheme.textPrimary)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    Image(systemName: matched != nil ? "play.fill" : "dot.radiowaves.left.and.right")
                        .font(.system(size: 10))
                    Text(matched != nil ? "Watch Live" : (fixture.isLive ? "Browse Live Feeds" : "Scheduled"))
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(matched != nil ? KinoTheme.emerald : KinoTheme.textMuted)
            }
            .padding(22)
            .frame(width: 392, height: 192, alignment: .topLeading)
            .kinoPanel(cornerRadius: 20)
        }
        .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.035))
    }

    private func broadcastCard(_ item: SportsDirectoryItem) -> some View {
        let colors = item.tone.count >= 2 ? item.tone.map { Color(hex: $0) } : [Color(hex: "#182132"), Color(hex: "#0A0D14")]
        let hasDirect = !item.directVideoSources.isEmpty

        return Button {
            handleEventTap(item)
        } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)

                if let posterURL = sanitizeURL(item.posterUrl) {
                    AsyncImage(url: posterURL) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .opacity(0.68)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 236)
                    .clipped()
                    .layoutPriority(-1)
                }

                LinearGradient(
                    colors: [Color.black.opacity(0.50), Color.black.opacity(0.35), Color.black.opacity(0.95)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        HStack(spacing: 8) {
                            if item.isLive { KinoLiveDot() }
                            Text(item.formattedKickoff)
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(item.isLive ? Color(hex: "#FCA5A5") : (item.is247 ? Color(hex: "#7DD3FC") : Color(hex: "#D1D6E0")))
                        }
                        Spacer()
                        Text(hasDirect ? "HD STREAM" : item.providerLabel)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(hasDirect ? KinoTheme.emerald : .white.opacity(0.76))
                    }

                    Spacer()

                    HStack(alignment: .bottom, spacing: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            if item.homeLogo != nil || item.awayLogo != nil {
                                HStack(spacing: 10) {
                                    KinoTeamLogo(urlString: item.homeLogo, size: 32)
                                    KinoTeamLogo(urlString: item.awayLogo, size: 32)
                                }
                            }
                            Text(item.title)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                            Text("\(item.league)\(item.sources.count > 1 ? " · \(item.sources.count) feeds" : "")")
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.68))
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
            .frame(height: 236)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.04))
        .contextMenu {
            Button("Auto · Fastest Feed") {
                handleEventTap(item)
            }
            if item.sources.count > 1 {
                Button("Choose Feed (\(item.sources.count))") {
                    feedPickerItem = item
                }
            }
        }
    }

    // MARK: - Multi-Feed Picker & Add Stream Sheets

    private func feedPickerSheet(for event: SportsDirectoryItem) -> some View {
        VStack(spacing: 26) {
            VStack(spacing: 8) {
                Text(event.title)
                    .font(.title2.bold())
                    .foregroundStyle(KinoTheme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text("Choose a broadcast feed for \(event.league)")
                    .font(.callout)
                    .foregroundStyle(KinoTheme.textSecondary)
            }

            VStack(spacing: 14) {
                Button {
                    feedPickerItem = nil
                    let candidates = StreamAnalyser.candidates(for: event)
                    library.streamAnalyser.launchFastest(
                        title: event.title,
                        subtitle: "Racing \(candidates.count) sports feeds in parallel…",
                        candidates: candidates,
                        cacheKey: "sport:\(event.id)"
                    ) { winner, ordered in
                        let src = event.sources.first(where: { $0.embedUrl == winner.urlString })
                            ?? SportsDirectorySource(label: winner.label, embedUrl: winner.urlString)
                        launchSource(src, for: event, isDirect: winner.isDirectVideo, orderedCandidates: ordered)
                    }
                } label: {
                    HStack {
                        Image(systemName: "bolt.fill")
                            .font(.title3)
                            .foregroundStyle(KinoTheme.gold)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Auto · Fastest Feed")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(KinoTheme.textPrimary)
                            Text("Checks all \(event.sources.count) feeds in parallel and plays the first one ready")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(KinoTheme.gold)
                        }
                        Spacer()
                        Image(systemName: "play.fill")
                            .foregroundStyle(KinoTheme.textPrimary)
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
                    .frame(maxWidth: 720)
                    .kinoPanel(cornerRadius: 18)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(KinoTheme.gold.opacity(0.45), lineWidth: 1.5)
                    )
                }
                .buttonStyle(KinoFocusCardStyle(cornerRadius: 18, scale: 1.03))

                ForEach(Array(event.sources.enumerated()), id: \.offset) { idx, source in
                    let isDirect = event.directVideoSources.contains { $0.embedUrl == source.embedUrl }
                    Button {
                        feedPickerItem = nil
                        launchSource(source, for: event, isDirect: isDirect)
                    } label: {
                        HStack {
                            Image(systemName: isDirect ? "sparkles.tv" : "play.rectangle.fill")
                                .font(.title3)
                                .foregroundStyle(isDirect ? KinoTheme.emerald : KinoTheme.accentSoft)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.label.isEmpty ? "Feed \(idx + 1)" : source.label)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(KinoTheme.textPrimary)
                                Text(isDirect ? "HD In-App Player" : "Web Broadcast")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(isDirect ? KinoTheme.emerald : KinoTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                                .foregroundStyle(KinoTheme.textPrimary)
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 18)
                        .frame(maxWidth: 720)
                        .kinoPanel(cornerRadius: 18)
                    }
                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 18, scale: 1.03))
                }
            }

            Button("Cancel") {
                feedPickerItem = nil
            }
            .buttonStyle(KinoGlassPillButtonStyle())
            .padding(.top, 8)
        }
        .padding(60)
        .background(KinoBackdropCanvas())
    }

    private var addStreamSheet: some View {
        VStack(spacing: 26) {
            Text("Add Custom Sports Stream")
                .font(.title2.bold())
                .foregroundStyle(KinoTheme.textPrimary)

            Text("Enter a valid streaming link to watch inside the built-in HD player.")
                .font(.callout)
                .foregroundStyle(KinoTheme.textSecondary)
                .multilineTextAlignment(.center)

            TextField("Channel or match name", text: $newName)
                .frame(maxWidth: 900)

            TextField("https://example.com/live/stream", text: $newURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .frame(maxWidth: 900)

            if let streamError {
                Text(streamError)
                    .font(.caption)
                    .foregroundStyle(KinoTheme.live)
            }

            HStack(spacing: 22) {
                Button("Save & Watch") {
                    guard library.addCustomStream(name: newName, category: "Live Sports", urlString: newURL),
                          let stream = PlayableStream(
                            title: newName.isEmpty ? "Live Sports" : newName,
                            subtitle: "HD Stream",
                            urlString: newURL,
                            isLive: true
                          ) else {
                        streamError = "Enter a valid https:// or http:// stream URL."
                        return
                    }
                    streamError = nil
                    newName = ""
                    newURL = ""
                    showAddStream = false
                    onPlayStream(stream)
                }
                .buttonStyle(KinoPrimaryPillButtonStyle())

                Button("Cancel") {
                    showAddStream = false
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }
        }
        .padding(60)
        .background(KinoBackdropCanvas())
    }

    // MARK: - Actions & Auto-Refresh

    private func handleEventTap(_ item: SportsDirectoryItem) {
        let candidates = StreamAnalyser.candidates(for: item)
        if candidates.count > 1 {
            // Race all sports feeds in parallel & auto-play the very first working feed!
            library.streamAnalyser.launchFastest(
                title: item.title,
                subtitle: "Checking \(candidates.count) sports feeds in parallel…",
                candidates: candidates,
                cacheKey: "sport:\(item.id)"
            ) { winner, ordered in
                let src = item.sources.first(where: { $0.embedUrl == winner.urlString })
                    ?? SportsDirectorySource(label: winner.label, embedUrl: winner.urlString)
                launchSource(src, for: item, isDirect: winner.isDirectVideo, orderedCandidates: ordered)
            }
            return
        }
        library.recordSportsWatch(item: item)
        if let source = item.directVideoSources.first {
            launchSource(source, for: item, isDirect: true, orderedCandidates: candidates)
        } else if let embedURL = item.sources.first?.embedUrl, let onOpenInBrowser {
            library.activeTheaterSession = nil
            onOpenInBrowser(embedURL)
        } else {
            newName = item.title
            showAddStream = true
        }
    }

    private func launchSource(
        _ source: SportsDirectorySource,
        for item: SportsDirectoryItem,
        isDirect: Bool,
        orderedCandidates: [StreamCandidate] = []
    ) {
        library.recordSportsWatch(item: item, streamUrl: isDirect ? source.embedUrl : nil)
        let ordered = orderedCandidates.isEmpty ? StreamAnalyser.candidates(for: item) : orderedCandidates
        if isDirect,
           let stream = PlayableStream(
            id: item.id,
            title: item.title,
            subtitle: "\(item.league) · \(source.label)",
            urlString: source.embedUrl,
            isLive: item.isLive,
            fallbackURLs: ordered.filter { $0.isDirectVideo && $0.urlString != source.embedUrl }.map(\.urlString)
           ) {
            onPlayStream(stream)
        } else if let onOpenInBrowser {
            library.activeTheaterSession = TheaterSession(
                primaryURL: source.embedUrl,
                alternateURL: ordered.first(where: { $0.urlString != source.embedUrl })?.urlString,
                title: item.title,
                subtitle: item.league,
                mediaItem: nil,
                season: 1,
                episode: 1,
                episodeTitle: nil,
                durationSeconds: 0,
                isBackupActive: false,
                candidates: ordered,
                activeCandidateIndex: ordered.firstIndex(where: { $0.urlString == source.embedUrl }) ?? 0
            )
            onOpenInBrowser(source.embedUrl)
        }
    }

    private func findMatchingBroadcast(for fixture: SportsFixture) -> SportsDirectoryItem? {
        let stopWords: Set<String> = ["fc", "ac", "sc", "cf", "afc", "rc", "sv", "bv", "fk", "sk", "real", "new", "los", "las", "san", "st", "united", "city", "town", "athletic", "sporting", "inter", "club", "team", "the"]
        func keywords(from raw: String) -> [String] {
            raw.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 4 && !stopWords.contains($0) }
        }
        let homeFull = fixture.home?.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let awayFull = fixture.away?.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let homeKeys = keywords(from: homeFull)
        let awayKeys = keywords(from: awayFull)
        guard !homeFull.isEmpty || !awayFull.isEmpty else { return nil }

        return directoryItems.first { item in
            let title = item.title.lowercased()
            let exactHome = homeFull.count >= 4 && title.contains(homeFull)
            let exactAway = awayFull.count >= 4 && title.contains(awayFull)
            if exactHome && exactAway { return true }
            let keyHome = homeKeys.contains { title.contains($0) }
            let keyAway = awayKeys.contains { title.contains($0) }
            if !homeKeys.isEmpty && !awayKeys.isEmpty {
                return keyHome && keyAway
            }
            return exactHome || exactAway
        }
    }

    private func startScoreAutoRefresh() {
        scoreRefreshTask?.cancel()
        scoreRefreshTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { break }
                if let scoresResp = try? await library.api.fetchSportsScores(base: library.serverURL) {
                    await MainActor.run {
                        fixtures = scoresResp.fixtures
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
            async let scoresTask = library.api.fetchSportsScores(base: library.serverURL)
            async let dirTask = library.api.fetchSportsDirectory(base: library.serverURL)
            let (scoresResp, dirResp) = try await (scoresTask, dirTask)
            fixtures = scoresResp.fixtures
            directoryItems = dirResp.items.sorted { lhs, rhs in
                let score: (SportsDirectoryItem) -> Int = { $0.isLive ? 0 : ($0.is247 ? 1 : 2) }
                return score(lhs) < score(rhs)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
