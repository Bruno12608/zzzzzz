import SwiftUI

struct SettingsView: View {
    @Environment(LibraryStore.self) private var library
    var pageStartToken: Int = 0
    let onPlayStream: (PlayableStream) -> Void
    var onOpenInBrowser: ((String) -> Void)? = nil
    var onOpenProfilePicker: (() -> Void)? = nil
    var onSelectProfile: ((String) -> Void)? = nil

    private enum PageFocusTarget: Hashable {
        case start
        case tab(String)
    }
    @FocusState private var pageFocus: PageFocusTarget?

    @State private var filterKind: String = "all"
    @State private var draftServerURL = ""
    @State private var connectionStatus: String?
    @State private var newStreamName = ""
    @State private var newStreamURL = ""
    @State private var streamFeedback: String?
    @State private var showClearHistoryConfirm = false

    private let kinds: [(id: String, label: String)] = [
        ("all", "All"),
        ("movie", "Movies"),
        ("tv", "Shows"),
        ("anime", "Anime")
    ]

    private let columns = [
        GridItem(.adaptive(minimum: 244, maximum: 284), spacing: 34, alignment: .top)
    ]

    private var filteredWatchlist: [MediaItem] {
        library.watchlist.filter { filterKind == "all" || $0.kind.rawValue == filterKind }
    }

    var body: some View {
        @Bindable var lib = library
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 44) {
                    // Header
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("LIBRARY & SETTINGS")
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .tracking(2.2)
                                .foregroundStyle(KinoTheme.accentSoft)
                            Text("My List")
                                .font(.system(size: 48, weight: .bold))
                                .foregroundStyle(KinoTheme.textPrimary)
                            Text("\(library.watchlist.count) saved · \(library.continueWatching.count) in history · \(library.reminders.count) reminders · \(library.activeProfile.name)")
                                .font(.callout)
                                .foregroundStyle(KinoTheme.textSecondary)
                        }
                        .id("page-top")

                        // Left-aligned start bar so pressing Down from the top bar always lands on the left.
                        HStack(spacing: 14) {
                            HStack(spacing: 8) {
                                ForEach(kinds, id: \.id) { opt in
                                    let isActive = filterKind == opt.id
                                    Button(opt.label) {
                                        withAnimation(.easeOut(duration: 0.12)) {
                                            filterKind = opt.id
                                        }
                                    }
                                    .buttonStyle(KinoSegmentButtonStyle(isActive: isActive))
                                    .focused($pageFocus, equals: opt.id == "all" ? .start : .tab(opt.id))
                                }
                            }
                            .padding(7)
                            .kinoPanel(cornerRadius: 16)

                            if let onOpenProfilePicker {
                                Button {
                                    onOpenProfilePicker()
                                } label: {
                                    HStack(spacing: 8) {
                                        KinoProfileAvatar(profile: library.activeProfile, size: 28)
                                        Text("Switch Profile")
                                            .font(.callout.weight(.semibold))
                                    }
                                }
                                .buttonStyle(KinoGlassPillButtonStyle())
                            }

                            Spacer()
                        }
                        .focusSection()

                        Rectangle()
                            .fill(Color.white.opacity(0.08))
                            .frame(height: 1)
                    }
                    .padding(.horizontal, 68)
                    .padding(.top, 26)

                    // Saved Watchlist Grid (per profile)
                    if filteredWatchlist.isEmpty {
                        HStack(spacing: 16) {
                            Image(systemName: "bookmark")
                                .font(.title2)
                                .foregroundStyle(KinoTheme.accentSoft)
                            Text("Nothing saved for \(library.activeProfile.name) yet. Add movies, shows, or anime to keep them ready right here.")
                                .font(.callout)
                                .foregroundStyle(KinoTheme.textSecondary)
                        }
                        .padding(32)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .kinoPanel(cornerRadius: 22)
                        .padding(.horizontal, 68)
                    } else {
                        LazyVGrid(columns: columns, spacing: 42) {
                            ForEach(filteredWatchlist, id: \.uniqueKey) { item in
                                VStack(spacing: 10) {
                                    NavigationLink(value: item) {
                                        MediaPosterCard(item: item)
                                    }
                                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.05))
                                    .contextMenu {
                                        Button("Remove from My List", role: .destructive) {
                                            library.toggleWatchlist(item)
                                        }
                                        Button("Mark Watched") {
                                            library.markWatchedToggle(item)
                                        }
                                    }

                                    Button("Remove", role: .destructive) {
                                        library.toggleWatchlist(item)
                                    }
                                    .buttonStyle(KinoPlainFocusStyle(cornerRadius: 999))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(KinoTheme.textMuted)
                                }
                            }
                        }
                        .padding(.horizontal, 68)
                    }

                    // Watch History Row with confirmation alert
                    if !library.continueWatching.isEmpty {
                        VStack(alignment: .leading, spacing: 18) {
                            HStack {
                                KinoSectionHeader(
                                    title: "Watch History",
                                    badge: "\(library.continueWatching.count)",
                                    subtitle: "Recent progress for \(library.activeProfile.name)"
                                )
                                Spacer()
                                Button("Clear History", role: .destructive) {
                                    showClearHistoryConfirm = true
                                }
                                .buttonStyle(KinoGlassPillButtonStyle())
                            }
                            .padding(.horizontal, 68)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 28) {
                                    ForEach(library.continueWatching) { entry in
                                        NavigationLink(value: entry.toMediaItem) {
                                            ContinueWatchingCard(entry: entry)
                                        }
                                        .buttonStyle(KinoFocusCardStyle(cornerRadius: 18, scale: 1.04))
                                        .contextMenu {
                                            Button("Remove from History", role: .destructive) {
                                                library.removeProgress(profileId: entry.profileId, key: entry.key)
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 68)
                                .padding(.vertical, 18)
                            }
                        }
                    }

                    // Upcoming TV Reminders (per profile)
                    if !library.reminders.isEmpty {
                        VStack(alignment: .leading, spacing: 18) {
                            KinoSectionHeader(
                                title: "Saved TV Reminders",
                                badge: "\(library.reminders.count)",
                                subtitle: "Programs bookmarked for \(library.activeProfile.name)"
                            )

                            ForEach(library.reminders) { rem in
                                HStack(spacing: 20) {
                                    Image(systemName: "bell.fill")
                                        .font(.title3)
                                        .foregroundStyle(KinoTheme.gold)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(rem.title)
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundStyle(KinoTheme.textPrimary)
                                        Text("\(rem.channelName) · \(rem.network) · \(rem.timeRangeLabel)")
                                            .font(.system(size: 14, design: .monospaced))
                                            .foregroundStyle(KinoTheme.textSecondary)
                                    }
                                    Spacer()
                                    if !rem.liveUrl.isEmpty, let onOpenInBrowser {
                                        Button("Watch Channel") {
                                            onOpenInBrowser(rem.liveUrl)
                                        }
                                        .buttonStyle(KinoAccentPillButtonStyle())
                                    }
                                    Button("Remove", role: .destructive) {
                                        library.removeReminder(rem.id)
                                    }
                                    .buttonStyle(KinoGlassPillButtonStyle())
                                }
                                .padding(20)
                                .kinoPanel(cornerRadius: 18)
                            }
                        }
                        .padding(30)
                        .kinoPanel(cornerRadius: 24)
                        .padding(.horizontal, 68)
                    }

                    // Playback & App Preferences
                    VStack(alignment: .leading, spacing: 22) {
                        KinoSectionHeader(
                            title: "Playback Preferences",
                            subtitle: "Default server, subtitle language, and intro settings"
                        )

                        VStack(alignment: .leading, spacing: 14) {
                            Text("DEFAULT STREAM SERVER")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(KinoTheme.textMuted)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    Button("Automatic") {
                                        library.preferredServer = ""
                                    }
                                    .buttonStyle(KinoSegmentButtonStyle(isActive: library.preferredServer.isEmpty))
                                    ForEach(KinoPlayerURL.vidfastServers, id: \.self) { srv in
                                        Button(srv) {
                                            library.preferredServer = srv
                                        }
                                        .buttonStyle(KinoSegmentButtonStyle(isActive: library.preferredServer == srv))
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }

                        VStack(alignment: .leading, spacing: 14) {
                            Text("PREFERRED SUBTITLES")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(KinoTheme.textMuted)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(KinoPlayerURL.subtitleOptions, id: \.code) { opt in
                                        Button(opt.label) {
                                            library.preferredSubtitle = opt.code
                                        }
                                        .buttonStyle(KinoSegmentButtonStyle(isActive: library.preferredSubtitle == opt.code))
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }

                        HStack(spacing: 28) {
                            Toggle("Intro Sound Effects", isOn: $lib.introChimeEnabled)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(KinoTheme.textPrimary)
                                .frame(maxWidth: 420)

                            Toggle("Ask Profile on Movies & TV", isOn: $lib.requireProfilePickerOnMovies)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(KinoTheme.textPrimary)
                                .frame(maxWidth: 460)
                        }
                        .padding(.top, 6)
                    }
                    .padding(30)
                    .kinoPanel(cornerRadius: 24)
                    .padding(.horizontal, 68)
                    .focusSection()

                    // Household Profile Switcher (now plays Netflix-style welcome animation!)
                    VStack(alignment: .leading, spacing: 20) {
                        KinoSectionHeader(
                            title: "Household Profiles",
                            subtitle: "Each profile has its own My List, Watch History, Likes, Favorites & Reminders"
                        )

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 20) {
                                ForEach(KinoProfile.household) { profile in
                                    let active = profile.id == library.activeProfileId
                                    Button {
                                        if let onSelectProfile {
                                            onSelectProfile(profile.id)
                                        } else {
                                            library.switchProfile(profile.id)
                                        }
                                    } label: {
                                        HStack(spacing: 14) {
                                            KinoProfileAvatar(profile: profile, size: 52)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(profile.name)
                                                    .font(.system(size: 19, weight: .bold))
                                                    .foregroundStyle(KinoTheme.textPrimary)
                                                Text(active ? "Active Profile" : profile.starterGenres.prefix(2).joined(separator: " · "))
                                                    .font(.system(size: 13))
                                                    .foregroundStyle(active ? KinoTheme.emerald : KinoTheme.textMuted)
                                            }
                                        }
                                        .padding(.horizontal, 20)
                                        .padding(.vertical, 16)
                                        .kinoPanel(cornerRadius: 20)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                                .strokeBorder(active ? KinoTheme.emerald.opacity(0.65) : Color.clear, lineWidth: 2)
                                        )
                                    }
                                    .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.04))
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    .padding(30)
                    .kinoPanel(cornerRadius: 24)
                    .padding(.horizontal, 68)
                    .focusSection()

                    // Custom Channels & Streams
                    VStack(alignment: .leading, spacing: 22) {
                        KinoSectionHeader(
                            title: "Custom Channels & Streams",
                            badge: "HD Player",
                            subtitle: "Add personal broadcast links to play inside the built-in HD player"
                        )

                        HStack(spacing: 16) {
                            TextField("Channel name", text: $newStreamName)
                                .frame(maxWidth: 360)
                            TextField("https://example.com/live/stream", text: $newStreamURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .frame(maxWidth: 620)
                            Button("Add") {
                                if library.addCustomStream(name: newStreamName, category: "HD Stream", urlString: newStreamURL) {
                                    newStreamName = ""
                                    newStreamURL = ""
                                    streamFeedback = "Stream saved."
                                } else {
                                    streamFeedback = "Enter a valid https:// or http:// URL."
                                }
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())
                        }

                        if let streamFeedback {
                            Text(streamFeedback)
                                .font(.caption)
                                .foregroundStyle(KinoTheme.accentSoft)
                        }

                        ForEach(library.customStreams) { saved in
                            HStack(spacing: 22) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(saved.name)
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundStyle(KinoTheme.textPrimary)
                                    Text(saved.url)
                                        .font(.system(size: 14, design: .monospaced))
                                        .foregroundStyle(KinoTheme.textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("Play") {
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
                                .buttonStyle(KinoAccentPillButtonStyle())
                                Button("Remove", role: .destructive) {
                                    library.removeCustomStream(saved)
                                }
                                .buttonStyle(KinoGlassPillButtonStyle())
                            }
                            .padding(22)
                            .kinoPanel(cornerRadius: 18)
                        }
                    }
                    .padding(30)
                    .kinoPanel(cornerRadius: 24)
                    .padding(.horizontal, 68)

                    // Server Connection
                    VStack(alignment: .leading, spacing: 20) {
                        KinoSectionHeader(
                            title: "Server Connection",
                            subtitle: "Connects Apple TV to your catalog, search, TV Gids, and live scores."
                        )

                        HStack(spacing: 16) {
                            TextField("https://kino-studio-3498.ai.studio", text: $draftServerURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .onSubmit {
                                    library.serverURL = draftServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                    Task { await testServer() }
                                }
                                .frame(maxWidth: 760)
                            Button("Save & Test") {
                                library.serverURL = draftServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                Task { await testServer() }
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())
                            Button("Reset Default") {
                                draftServerURL = KinoAPI.defaultBaseURL
                                library.serverURL = KinoAPI.defaultBaseURL
                                Task { await testServer() }
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                        }

                        if let connectionStatus {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(connectionStatus.contains("Connected") ? KinoTheme.emerald : KinoTheme.gold)
                                    .frame(width: 9, height: 9)
                                Text(connectionStatus)
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(connectionStatus.contains("Connected") ? KinoTheme.emerald : KinoTheme.gold)
                            }
                        }
                    }
                    .padding(30)
                    .kinoPanel(cornerRadius: 24)
                    .padding(.horizontal, 68)

                    Spacer(minLength: 72)
                }
            }
            .background(KinoBackdropCanvas())
            .navigationDestination(for: MediaItem.self) { item in
                TitleDetailView(item: item, onPlayStream: onPlayStream, onOpenInBrowser: onOpenInBrowser)
            }
            .defaultFocus($pageFocus, .start)
            .onChange(of: pageStartToken) { _, next in
                guard next > 0 else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo("page-top", anchor: .top)
                }
            }
            .onAppear {
                draftServerURL = library.serverURL
            }
            .alert("Clear Watch History?", isPresented: $showClearHistoryConfirm) {
                Button("Clear History", role: .destructive) {
                    library.clearHistory()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently clears all watch progress for \(library.activeProfile.name).")
            }
            }
        }
    }

    @MainActor
    private func testServer() async {
        connectionStatus = "Testing connection…"
        do {
            let ok = try await library.api.testConnection(base: library.serverURL)
            connectionStatus = ok ? "Connected." : "Server responded unexpectedly."
        } catch {
            connectionStatus = "Connection failed: \(error.localizedDescription)"
        }
    }
}
