import SwiftUI

struct SearchView: View {
    @Environment(LibraryStore.self) private var library
    var pageStartToken: Int = 0
    let onPlayStream: (PlayableStream) -> Void
    var onOpenInBrowser: ((String) -> Void)? = nil

    private enum PageFocusTarget: Hashable { case start }
    @FocusState private var pageFocus: PageFocusTarget?

    @State private var query = ""
    @State private var filterKind: String = "all"
    @State private var results: [MediaItem] = []
    @State private var trendingPicks: [MediaItem] = []
    @State private var isSearching = false
    @State private var isLoadingID = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    @State private var showIdLauncher = false
    @State private var idKind: MediaKind = .movie
    @State private var idValue = ""
    @State private var idError: String?
    @State private var launchedItem: MediaItem? = nil

    private let kinds: [(id: String, label: String)] = [
        ("all", "All"),
        ("movie", "Movies"),
        ("tv", "Shows"),
        ("anime", "Anime")
    ]

    private let columns = [
        GridItem(.adaptive(minimum: 248, maximum: 288), spacing: 36, alignment: .top)
    ]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 34) {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("DISCOVER")
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .tracking(2.2)
                                    .foregroundStyle(KinoTheme.accentSoft)
                                Text("Search Library")
                                    .font(.system(size: 46, weight: .bold))
                                    .foregroundStyle(KinoTheme.textPrimary)
                            }
                            Spacer()
                            Button {
                                showIdLauncher = true
                            } label: {
                                Label(isLoadingID ? "Opening…" : "Find by ID", systemImage: "number")
                                    .font(.callout.weight(.semibold))
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                            .disabled(isLoadingID)
                        }
                        .id("page-top")

                        HStack(spacing: 16) {
                            TextField("Search movies, series, anime…", text: $query)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .onSubmit {
                                    triggerImmediateSearch()
                                }
                                .frame(maxWidth: 680)
                                .focused($pageFocus, equals: .start)

                            Button {
                                triggerImmediateSearch()
                            } label: {
                                Label("Search", systemImage: "magnifyingglass")
                                    .font(.callout.weight(.bold))
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())

                            if !query.isEmpty {
                                Button("Clear") {
                                    searchTask?.cancel()
                                    query = ""
                                    results = []
                                    errorMessage = nil
                                }
                                .buttonStyle(KinoGlassPillButtonStyle())
                            }
                        }
                        .focusSection()

                        HStack(spacing: 8) {
                            ForEach(kinds, id: \.id) { opt in
                                let isActive = filterKind == opt.id
                                Button(opt.label) {
                                    filterKind = opt.id
                                    if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                                        triggerImmediateSearch()
                                    }
                                }
                                .buttonStyle(KinoSegmentButtonStyle(isActive: isActive))
                            }
                        }
                        .padding(7)
                        .kinoPanel(cornerRadius: 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .focusSection()
                    }
                    .padding(.horizontal, 68)
                    .padding(.top, 26)

                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(KinoTheme.gold)
                            .padding(.horizontal, 68)
                    }

                    if isLoadingID {
                        HStack(spacing: 14) {
                            ProgressView().tint(KinoTheme.accentSoft)
                            Text("Loading title details…")
                                .foregroundStyle(KinoTheme.textSecondary)
                        }
                        .padding(.horizontal, 68)
                    }

                    if isSearching {
                        KinoSkeletonGrid(count: 8, minWidth: 248, cardHeight: 372)
                            .padding(.horizontal, 68)
                    } else if !results.isEmpty {
                        KinoSectionHeader(title: "Results", badge: "\(results.count)")
                            .padding(.horizontal, 68)

                        LazyVGrid(columns: columns, spacing: 44) {
                            ForEach(results, id: \.uniqueKey) { item in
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
                                    Button("Mark Watched") {
                                        library.markWatchedToggle(item)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 68)
                        .padding(.vertical, 16)
                    } else if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                        VStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 40))
                                .foregroundStyle(KinoTheme.textMuted)
                            Text("No results found for \"\(query)\"")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(KinoTheme.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 80)
                    } else if !trendingPicks.isEmpty {
                        KinoSectionHeader(
                            title: "Trending Right Now",
                            badge: "Popular",
                            subtitle: "Jump straight into today's most watched movies and series"
                        )
                        .padding(.horizontal, 68)

                        LazyVGrid(columns: columns, spacing: 44) {
                            ForEach(trendingPicks.prefix(12), id: \.uniqueKey) { item in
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
                                }
                            }
                        }
                        .padding(.horizontal, 68)
                        .padding(.vertical, 16)
                    }

                    Spacer(minLength: 72)
                }
            }
            .background(KinoBackdropCanvas())
            .navigationDestination(for: MediaItem.self) { item in
                TitleDetailView(item: item, onPlayStream: onPlayStream, onOpenInBrowser: onOpenInBrowser)
            }
            .navigationDestination(item: $launchedItem) { item in
                TitleDetailView(item: item, onPlayStream: onPlayStream, onOpenInBrowser: onOpenInBrowser)
            }
            .sheet(isPresented: $showIdLauncher) {
                idLauncherSheet
            }
            .task {
                if trendingPicks.isEmpty {
                    if let top = try? await library.api.fetchTopTen(base: library.serverURL, kind: "all") {
                        trendingPicks = top.items.map(\.item)
                    }
                }
            }
            .onChange(of: query) { _, newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                searchTask?.cancel()
                if trimmed.count < 2 {
                    results = []
                    isSearching = false
                    return
                }
                searchTask = Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    await runSearch(for: trimmed, kind: filterKind)
                }
            }
            .defaultFocus($pageFocus, .start)
            .onChange(of: pageStartToken) { _, next in
                guard next > 0 else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo("page-top", anchor: .top)
                }
            }
            .onDisappear {
                searchTask?.cancel()
            }
            }
        }
    }

    private var idLauncherSheet: some View {
        VStack(spacing: 28) {
            Text("Open Title by ID")
                .font(.title2.bold())
                .foregroundStyle(KinoTheme.textPrimary)

            HStack(spacing: 12) {
                ForEach(MediaKind.allCases, id: \.rawValue) { kind in
                    Button(kind.label) {
                        idKind = kind
                    }
                    .buttonStyle(KinoSegmentButtonStyle(isActive: idKind == kind))
                }
            }

            TextField(idKind == .anime ? "Anime ID (e.g. 21)" : "Catalog ID (e.g. 693134)", text: $idValue)
                .keyboardType(.numberPad)
                .frame(maxWidth: 640)

            if let idError {
                Text(idError)
                    .font(.caption)
                    .foregroundStyle(KinoTheme.live)
            }

            HStack(spacing: 20) {
                Button("Open Title") {
                    guard let parsed = Int(idValue.trimmingCharacters(in: .whitespaces)), parsed > 0 else {
                        idError = "Enter a valid numeric ID."
                        return
                    }
                    idError = nil
                    showIdLauncher = false
                    isLoadingID = true
                    Task {
                        if let detail = try? await library.api.fetchTitleDetails(base: library.serverURL, kind: idKind, id: parsed) {
                            launchedItem = MediaItem(
                                kind: detail.kind,
                                id: detail.id,
                                title: detail.title,
                                year: detail.year,
                                synopsis: detail.overview,
                                genres: detail.genres,
                                rating: detail.rating,
                                runtime: detail.runtime,
                                seasonsCount: detail.seasons?.count,
                                episodeCount: detail.episodeCount,
                                posterUrl: detail.posterUrl,
                                backdropUrl: detail.backdropUrl
                            )
                        } else {
                            launchedItem = MediaItem(
                                kind: idKind,
                                id: parsed,
                                title: "\(idKind.label) #\(parsed)",
                                year: nil,
                                synopsis: nil,
                                genres: nil,
                                rating: nil,
                                runtime: nil,
                                seasonsCount: nil,
                                episodeCount: nil,
                                posterUrl: nil,
                                backdropUrl: nil
                            )
                        }
                        isLoadingID = false
                    }
                }
                .buttonStyle(KinoPrimaryPillButtonStyle())

                Button("Cancel") {
                    showIdLauncher = false
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }
        }
        .padding(60)
        .background(KinoBackdropCanvas())
    }

    private func triggerImmediateSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        searchTask?.cancel()
        guard trimmed.count >= 2 else { return }
        searchTask = Task {
            await runSearch(for: trimmed, kind: filterKind)
        }
    }

    @MainActor
    private func runSearch(for trimmed: String, kind: String) async {
        isSearching = true
        errorMessage = nil
        do {
            let response = try await library.api.search(base: library.serverURL, query: trimmed, kind: kind)
            guard !Task.isCancelled else { return }
            results = response.results
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
        if !Task.isCancelled {
            isSearching = false
        }
    }
}
