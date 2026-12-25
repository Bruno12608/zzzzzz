import SwiftUI
import AVFoundation

@main
struct KinoTVApp: App {
    @State private var library = LibraryStore()
    @State private var activeStream: PlayableStream?

    var body: some Scene {
        WindowGroup {
            KinoRootShell(onPlayStream: { stream in
                activeStream = stream
            })
            .environment(library)
            .preferredColorScheme(.dark)
            .fullScreenCover(item: $activeStream) { stream in
                PlayerView(stream: stream)
                    .environment(library)
            }
        }
    }
}

/// Custom floating liquid-glass shell mirroring the Kino web app's TopBar & BrandLogo
/// instead of a generic Apple TV system TabView.
struct KinoRootShell: View {
    @Environment(LibraryStore.self) private var library
    let onPlayStream: (PlayableStream) -> Void

    @State private var activeSection: KinoNavSection = .home
    @State private var previousSection: KinoNavSection = .home
    @State private var discoverInitialKind: String = "all"
    @State private var discoverRequestToken: Int = 0
    @State private var browserURL: String?
    @State private var showProfilePicker = false
    @State private var hasChosenProfileForMovies = false
    @State private var profilePickerOpenedByUser = false
    @State private var welcomeProfile: KinoProfile?
    @State private var welcomeTask: Task<Void, Never>?
    @State private var profileGateTask: Task<Void, Never>?
    @State private var pageStartToken: Int = 0

    private var isBlockingOverlayOpen: Bool {
        showProfilePicker || library.streamAnalyser.isAnalysing || welcomeProfile != nil
    }

    private func triggerProfileWelcome(_ profile: KinoProfile) {
        welcomeTask?.cancel()
        welcomeTask = Task {
            await MainActor.run {
                welcomeProfile = profile
            }
            // Exact web cinema timeline (~2.35s total including exit fade)
            try? await Task.sleep(for: .milliseconds(2150))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.38)) {
                    welcomeProfile = nil
                }
            }
        }
    }

    private func openInTheater(_ urlString: String) {
        if activeSection != .browser {
            previousSection = activeSection
        }
        browserURL = urlString
        withAnimation(.easeOut(duration: 0.16)) {
            activeSection = .browser
        }
    }

    private func navigateToSection(_ section: KinoNavSection, kind: String? = nil) {
        profileGateTask?.cancel()
        profileGateTask = nil

        if section == .browser {
            if activeSection != .browser {
                previousSection = activeSection
            }
            browserURL = nil
            library.activeTheaterSession = nil
        } else if section == .search {
            if activeSection != .search && activeSection != .browser {
                previousSection = activeSection
            }
        } else if section == .moviesTV, let kind {
            discoverInitialKind = kind
            discoverRequestToken += 1
        }
        if activeSection != section {
            // Leaving Movies & TV Shows via the top bar immediately closes the inline profile gate.
            if showProfilePicker && section != .moviesTV {
                withAnimation(.easeOut(duration: 0.14)) {
                    showProfilePicker = false
                    profilePickerOpenedByUser = false
                }
            }
            pageStartToken += 1
            withAnimation(.easeOut(duration: 0.12)) {
                activeSection = section
            }
        } else if section != .browser {
            // Re-selecting the active tab scrolls back to the top-left beginning of the page.
            pageStartToken += 1
        }
        // Mirror the web app: show the full-screen profile chooser BELOW the top bar on entering Movies & TV Shows.
        if section == .moviesTV && library.requireProfilePickerOnMovies && !hasChosenProfileForMovies && !showProfilePicker && welcomeProfile == nil {
            profileGateTask = Task {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    if activeSection == .moviesTV && !hasChosenProfileForMovies && welcomeProfile == nil {
                        profilePickerOpenedByUser = true
                        withAnimation(.easeOut(duration: 0.22)) {
                            showProfilePicker = true
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cachedTab<Content: View>(_ section: KinoNavSection, @ViewBuilder content: () -> Content) -> some View {
        let isActive = (activeSection == section)
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            .disabled(!isActive)
            .accessibilityHidden(!isActive)
            .zIndex(isActive ? 2 : 0)
    }

    var body: some View {
        ZStack(alignment: .top) {
            KinoBackdropCanvas()

            // Primary tabs stay mounted so left/right swiping on the top bar is instant (zero reloads).
            ZStack {
                cachedTab(.home) {
                    HomeView(
                        pageStartToken: activeSection == .home ? pageStartToken : 0,
                        onPlayStream: onPlayStream,
                        onNavigate: { section, kind in
                            navigateToSection(section, kind: kind)
                        },
                        onOpenInBrowser: openInTheater
                    )
                }

                cachedTab(.moviesTV) {
                    DiscoverView(
                        initialKind: discoverInitialKind,
                        requestToken: discoverRequestToken,
                        pageStartToken: activeSection == .moviesTV ? pageStartToken : 0,
                        onPlayStream: onPlayStream,
                        onOpenInBrowser: openInTheater,
                        onOpenProfilePicker: {
                            profilePickerOpenedByUser = true
                            withAnimation(.easeOut(duration: 0.22)) {
                                showProfilePicker = true
                            }
                        }
                    )
                }

                cachedTab(.sports) {
                    SportsView(
                        pageStartToken: activeSection == .sports ? pageStartToken : 0,
                        onPlayStream: onPlayStream,
                        onOpenInBrowser: openInTheater
                    )
                }

                cachedTab(.tv) {
                    LiveTvView(
                        pageStartToken: activeSection == .tv ? pageStartToken : 0,
                        onPlayStream: onPlayStream,
                        onOpenInBrowser: openInTheater
                    )
                }

                cachedTab(.myList) {
                    SettingsView(
                        pageStartToken: activeSection == .myList ? pageStartToken : 0,
                        onPlayStream: onPlayStream,
                        onOpenInBrowser: openInTheater,
                        onOpenProfilePicker: {
                            profilePickerOpenedByUser = true
                            withAnimation(.easeOut(duration: 0.22)) {
                                showProfilePicker = true
                            }
                        },
                        onSelectProfile: { profileId in
                            hasChosenProfileForMovies = true
                            library.switchProfile(profileId)
                            triggerProfileWelcome(KinoProfile.find(profileId))
                        }
                    )
                }

                cachedTab(.search) {
                    SearchView(
                        pageStartToken: activeSection == .search ? pageStartToken : 0,
                        onPlayStream: onPlayStream,
                        onOpenInBrowser: openInTheater
                    )
                }

                // Browser is mounted only when active so audio/video halts immediately on Back.
                if activeSection == .browser {
                    BrowserView(
                        initialURL: browserURL,
                        onPlayStream: onPlayStream,
                        onClose: {
                            browserURL = nil
                            library.activeTheaterSession = nil
                            withAnimation(.easeOut(duration: 0.16)) {
                                activeSection = previousSection == .browser ? .home : previousSection
                            }
                        }
                    )
                    .zIndex(10)
                }
            }
            .padding(.top, (activeSection == .moviesTV || activeSection == .browser) ? 0 : 102)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .disabled(isBlockingOverlayOpen)
            .allowsHitTesting(!isBlockingOverlayOpen)
            .accessibilityHidden(isBlockingOverlayOpen)
            .focusSection()
            .zIndex(1)

            // Full-screen inline "Who's Watching?" overlay covering EVERYTHING EXCEPT the Top Bar.
            if showProfilePicker && activeSection != .browser {
                KinoProfilePickerSheet(
                    activeProfileId: library.activeProfileId,
                    showCloseButton: profilePickerOpenedByUser || hasChosenProfileForMovies,
                    autoFocusOnAppear: profilePickerOpenedByUser,
                    onSelect: { id in
                        hasChosenProfileForMovies = true
                        profilePickerOpenedByUser = false
                        library.switchProfile(id)
                        let chosen = KinoProfile.find(id)
                        withAnimation(.easeOut(duration: 0.18)) {
                            showProfilePicker = false
                        }
                        triggerProfileWelcome(chosen)
                    },
                    onDismiss: {
                        hasChosenProfileForMovies = true
                        profilePickerOpenedByUser = false
                        withAnimation(.easeOut(duration: 0.18)) {
                            showProfilePicker = false
                        }
                    }
                )
                .padding(.top, 102)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focusSection()
                .transition(.opacity)
                .zIndex(60)
            }

            // Signature floating liquid-glass TopBar — always above content AND above the profile chooser.
            if activeSection != .browser {
                KinoTopBar(
                    activeSection: activeSection,
                    activeProfile: library.activeProfile,
                    onSelectSection: { section in
                        navigateToSection(section)
                    },
                    onOpenProfilePicker: {
                        profileGateTask?.cancel()
                        profilePickerOpenedByUser = true
                        withAnimation(.easeOut(duration: 0.22)) {
                            showProfilePicker.toggle()
                        }
                    }
                )
                .disabled(library.streamAnalyser.isAnalysing || welcomeProfile != nil)
                .allowsHitTesting(!(library.streamAnalyser.isAnalysing || welcomeProfile != nil))
                .ignoresSafeArea(edges: .horizontal)
                .zIndex(100)
            }

            // Live Active Stream Analyser overlay (races all servers in parallel & auto-plays the fastest!)
            if library.streamAnalyser.isAnalysing {
                KinoStreamAnalyserOverlay(analyser: library.streamAnalyser)
                    .transition(.opacity)
                    .zIndex(450)
            }

            // Full-screen Netflix-style "ta-dum" curtain zoom animation mirroring ProfileIntroAnimation.tsx
            if let profile = welcomeProfile {
                KinoProfileWelcomeOverlay(
                    profile: profile,
                    playChime: library.introChimeEnabled,
                    onSkip: {
                        welcomeTask?.cancel()
                        withAnimation(.easeOut(duration: 0.22)) {
                            welcomeProfile = nil
                        }
                    }
                )
                .id(profile.id)
                .transition(.opacity)
                .zIndex(500)
            }
        }
        .background(KinoTheme.background.ignoresSafeArea())
    }
}

/// Exact tvOS recreation of the web app's Netflix-style `ProfileIntroAnimation.tsx`:
/// ambient profile-tinted bloom, 11 symmetric kinetic vertical light ribbons expanding outward,
/// Stage 1 rounded-square profile spotlight zoom, Stage 2 monumental zooming `IkBetaalJustNiksNET`
/// wordmark with diagonal sheen sweep, and synthesized cinema "ta-dum" chime.
private struct KinoCinemaRibbon: Identifiable {
    let id: Int
    let x: CGFloat
    let width: CGFloat
    let opacity: Double
    let delay: Double
    let scaleY: CGFloat
}

private enum KinoCinemaChime {
    private static var player: AVAudioPlayer?

    static func play() {
        let sampleRate = 44100.0
        let duration = 1.65
        let frames = Int(sampleRate * duration)
        var samples = [Int16](repeating: 0, count: frames)

        let swellFreqs: [Double] = [110.0, 164.81, 220.0, 329.63]
        for i in 0..<frames {
            let t = Double(i) / sampleRate

            // Master envelope (mirrors web playCinemaChime)
            let masterEnv: Double
            if t < 0.06 {
                masterEnv = t / 0.06
            } else if t < 0.35 {
                masterEnv = 1.0 - 0.35 * ((t - 0.06) / 0.29)
            } else {
                masterEnv = max(0, 0.65 * exp(-3.4 * (t - 0.35)))
            }

            // Sub-bass "ta-" hit (68Hz -> 55Hz)
            let subFreq = 68.0 - 13.0 * min(1.0, t / 0.24)
            let subEnv = t < 0.45 ? exp(-5.8 * t) : 0.0
            let sub = sin(2.0 * .pi * subFreq * t) * subEnv * 0.52

            // Resonant "-dum" fifth swell starting at 0.14s
            var swell = 0.0
            if t >= 0.14 {
                let ts = t - 0.14
                let attack = min(1.0, ts / 0.10)
                let decay = exp(-2.25 * ts)
                let env = attack * decay
                for (idx, f) in swellFreqs.enumerated() {
                    let weight = idx == 0 ? 0.28 : 0.13
                    let fundamental = sin(2.0 * .pi * f * ts)
                    let harmonic = idx % 2 == 0 ? 0.28 * sin(4.0 * .pi * f * ts) : 0.0
                    swell += (fundamental + harmonic) * weight * env
                }
            }

            let mixed = max(-0.98, min(0.98, (sub + swell) * masterEnv * 0.72))
            samples[i] = Int16(mixed * Double(Int16.max))
        }

        // Encode minimal mono 16-bit PCM WAV in memory
        var wav = Data()
        let dataSize = UInt32(samples.count * 2)
        let chunkSize = 36 + dataSize
        if let riff = "RIFF".data(using: .ascii) { wav.append(riff) }
        withUnsafeBytes(of: chunkSize.littleEndian) { wav.append(contentsOf: $0) }
        if let wave = "WAVEfmt ".data(using: .ascii) { wav.append(wave) }
        withUnsafeBytes(of: UInt32(16).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(1).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(1).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(44100).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(88200).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(2).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(16).littleEndian) { wav.append(contentsOf: $0) }
        if let dataTag = "data".data(using: .ascii) { wav.append(dataTag) }
        withUnsafeBytes(of: dataSize.littleEndian) { wav.append(contentsOf: $0) }
        samples.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                wav.append(UnsafeBufferPointer(start: UnsafeRawPointer(base).assumingMemoryBound(to: UInt8.self), count: buf.count * 2))
            }
        }

        DispatchQueue.main.async {
            if let audio = try? AVAudioPlayer(data: wav) {
                audio.volume = 0.65
                audio.prepareToPlay()
                audio.play()
                player = audio
            }
        }
    }
}

struct KinoProfileWelcomeOverlay: View {
    let profile: KinoProfile
    var playChime: Bool = true
    let onSkip: () -> Void

    private static let ribbons: [KinoCinemaRibbon] = [
        .init(id: 0, x: -46, width: 18, opacity: 0.30, delay: 0.04, scaleY: 1.30),
        .init(id: 1, x: -34, width: 28, opacity: 0.56, delay: 0.02, scaleY: 1.45),
        .init(id: 2, x: -22, width: 14, opacity: 0.44, delay: 0.06, scaleY: 1.25),
        .init(id: 3, x: -13, width: 34, opacity: 0.85, delay: 0.01, scaleY: 1.60),
        .init(id: 4, x: -5, width: 16, opacity: 0.66, delay: 0.05, scaleY: 1.40),
        .init(id: 5, x: 0, width: 24, opacity: 0.96, delay: 0.00, scaleY: 1.75),
        .init(id: 6, x: 6, width: 14, opacity: 0.72, delay: 0.03, scaleY: 1.45),
        .init(id: 7, x: 14, width: 32, opacity: 0.84, delay: 0.02, scaleY: 1.55),
        .init(id: 8, x: 24, width: 16, opacity: 0.50, delay: 0.05, scaleY: 1.30),
        .init(id: 9, x: 35, width: 28, opacity: 0.54, delay: 0.03, scaleY: 1.42),
        .init(id: 10, x: 47, width: 18, opacity: 0.28, delay: 0.06, scaleY: 1.25),
    ]

    // Choreographed stage states matching web keyframes
    @State private var glowOpacity: Double = 0
    @State private var glowScale: CGFloat = 0.52

    @State private var avatarOpacity: Double = 0
    @State private var avatarScale: CGFloat = 0.72
    @State private var avatarOffsetY: CGFloat = 18

    @State private var ribbonsActive = false
    @State private var ribbonsSpread: CGFloat = 0.36
    @State private var ribbonsStretchY: CGFloat = 0.58
    @State private var ribbonsOpacity: Double = 0

    @State private var wordmarkOpacity: Double = 0
    @State private var wordmarkScale: CGFloat = 0.76
    @State private var sheenProgress: CGFloat = -1.25
    @State private var sheenOpacity: Double = 0
    @State private var subtitleOpacity: Double = 0
    @State private var subtitleOffsetY: CGFloat = 14

    @State private var animTask: Task<Void, Never>?

    private var primaryColor: Color { Color(hex: profile.toneHex.first ?? "#6366F1") }
    private var secondaryColor: Color { Color(hex: profile.toneHex.last ?? "#1D4ED8") }

    var body: some View {
        ZStack {
            // Pitch-obsidian cinema canvas
            Color(hex: "#030406").ignoresSafeArea()

            // Radial bloom tinted to picked profile
            RadialGradient(
                colors: [
                    primaryColor.opacity(0.68),
                    secondaryColor.opacity(0.28),
                    .clear
                ],
                center: .center,
                startRadius: 20,
                endRadius: 680
            )
            .scaleEffect(glowScale)
            .opacity(glowOpacity)
            .blur(radius: 36)
            .ignoresSafeArea()

            // Iconic 11 vertical kinetic light ribbons zooming outward like a theatrical curtain
            ZStack {
                ForEach(Self.ribbons) { bar in
                    let isCenter = bar.id == 5
                    let gradColors: [Color] = isCenter
                        ? [.clear, .white, primaryColor, .clear]
                        : (bar.id % 2 == 0
                            ? [.clear, primaryColor, secondaryColor, .clear]
                            : [.clear, .white.opacity(0.82), primaryColor.opacity(0.85), .clear])

                    Capsule()
                        .fill(LinearGradient(colors: gradColors, startPoint: .top, endPoint: .bottom))
                        .frame(width: bar.width, height: 760)
                        .scaleEffect(x: 1, y: ribbonsActive ? bar.scaleY : 0.05)
                        .opacity(ribbonsActive ? bar.opacity : 0)
                        .shadow(color: primaryColor.opacity(0.75), radius: 22)
                        .offset(x: bar.x * 7.8)
                        .animation(
                            .timingCurve(0.16, 1.0, 0.3, 1.0, duration: 1.25).delay(bar.delay),
                            value: ribbonsActive
                        )
                }
            }
            .scaleEffect(x: ribbonsSpread, y: ribbonsStretchY)
            .opacity(ribbonsOpacity)
            .allowsHitTesting(false)

            // Stage 1: Rounded-square profile avatar spotlight (exact web shape)
            VStack(spacing: 24) {
                ZStack {
                    RoundedRectangle(cornerRadius: 42, style: .continuous)
                        .fill(LinearGradient(colors: [primaryColor, secondaryColor], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 210, height: 210)
                        .blur(radius: 38)
                        .opacity(0.72)

                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .fill(LinearGradient(colors: [primaryColor, secondaryColor], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 184, height: 184)
                        .overlay(
                            Text(profile.initials)
                                .font(.system(size: 86, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 34, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.32), lineWidth: 2.5)
                        )
                        .shadow(color: .black.opacity(0.85), radius: 42, y: 18)
                }

                Text(profile.name)
                    .font(.system(size: 38, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.95))
            }
            .opacity(avatarOpacity)
            .scaleEffect(avatarScale)
            .offset(y: avatarOffsetY)
            .allowsHitTesting(false)

            // Stage 2: Monumental IkBetaalJustNiksNET wordmark zooming toward viewer + diagonal sheen sweep
            VStack(spacing: 22) {
                ZStack {
                    HStack(spacing: 0) {
                        Text("Ik")
                            .foregroundStyle(.white)
                        Text("Betaal")
                            .foregroundStyle(primaryColor)
                        Text("Just")
                            .foregroundStyle(.white)
                        Text("Niks")
                            .foregroundStyle(primaryColor)

                        Text("NET")
                            .font(.system(size: 56, weight: .black))
                            .tracking(2.0)
                            .foregroundStyle(Color(hex: "#080A0F"))
                            .padding(.horizontal, 22)
                            .padding(.vertical, 8)
                            .background(
                                LinearGradient(
                                    colors: [primaryColor, .white],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .rotationEffect(.degrees(-4))
                            .shadow(color: primaryColor.opacity(0.75), radius: 24, y: 6)
                            .padding(.leading, 18)
                    }
                    .font(.system(size: 92, weight: .black))
                    .tracking(-2.4)
                    .shadow(color: primaryColor.opacity(0.78), radius: 38)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                    // Diagonal cinema sheen sweep across wordmark
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.62), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 220)
                        .rotationEffect(.degrees(18))
                        .offset(x: geo.size.width * sheenProgress)
                        .opacity(sheenOpacity)
                    }
                    .frame(height: 150)
                    .allowsHitTesting(false)
                }
                .padding(.horizontal, 60)

                Text("MOVIES & TV SHOWS  ·  \(profile.name.uppercased())")
                    .font(.system(size: 19, weight: .bold, design: .monospaced))
                    .tracking(6.0)
                    .foregroundStyle(.white.opacity(0.82))
                    .opacity(subtitleOpacity)
                    .offset(y: subtitleOffsetY)
            }
            .opacity(wordmarkOpacity)
            .scaleEffect(wordmarkScale)
            .allowsHitTesting(false)

            // Cinema vignette
            RadialGradient(
                colors: [.clear, Color(hex: "#020305").opacity(0.88)],
                center: .center,
                startRadius: 340,
                endRadius: 1080
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Subtle skip cue
            VStack {
                Spacer()
                Text("PRESS MENU TO SKIP")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .tracking(3.2)
                    .foregroundStyle(.white.opacity(0.30))
                    .padding(.bottom, 34)
            }
        }
        .onAppear { runChoreography() }
        .onDisappear { animTask?.cancel() }
        .onExitCommand { onSkip() }
        .onPlayPauseCommand { onSkip() }
    }

    private func runChoreography() {
        animTask?.cancel()
        if playChime {
            KinoCinemaChime.play()
        }

        if UIAccessibility.isReduceMotionEnabled {
            glowOpacity = 0.65
            glowScale = 1.0
            avatarOpacity = 0
            wordmarkOpacity = 1.0
            wordmarkScale = 1.0
            subtitleOpacity = 0.90
            subtitleOffsetY = 0
            animTask = Task {
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                await MainActor.run { onSkip() }
            }
            return
        }

        // 0.00s: Bloom + Avatar spotlight enter
        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.55)) {
            glowOpacity = 0.88
            glowScale = 1.15
            avatarOpacity = 1.0
            avatarScale = 1.0
            avatarOffsetY = 0
        }

        animTask = Task {
            // 0.36s: Kinetic vertical ribbons ignite & Stage 2 wordmark begins zooming in
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                ribbonsActive = true
                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.52)) {
                    ribbonsOpacity = 1.0
                    ribbonsSpread = 1.0
                    ribbonsStretchY = 1.15
                }
                withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.42)) {
                    avatarOpacity = 0.0
                    avatarScale = 1.56
                    avatarOffsetY = -28
                }
                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.65)) {
                    wordmarkOpacity = 1.0
                    wordmarkScale = 1.0
                }
            }

            // 0.72s: Subtitle fades in + diagonal cinema sheen sweeps across the wordmark
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.42)) {
                    subtitleOpacity = 0.90
                    subtitleOffsetY = 0
                }
                sheenOpacity = 1.0
                withAnimation(.easeInOut(duration: 0.78)) {
                    sheenProgress = 1.35
                }
                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 1.0)) {
                    glowScale = 1.72
                    glowOpacity = 0.52
                    ribbonsSpread = 2.65
                    ribbonsStretchY = 1.52
                }
            }

            // 1.48s: Final theatrical zoom-through transition into Movies & TV Shows
            try? await Task.sleep(for: .milliseconds(760))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.68)) {
                    wordmarkScale = 1.92
                    wordmarkOpacity = 0.0
                    subtitleOpacity = 0.0
                    subtitleOffsetY = -12
                    sheenOpacity = 0.0
                    ribbonsSpread = 4.9
                    ribbonsStretchY = 2.1
                    ribbonsOpacity = 0.0
                    glowScale = 2.25
                    glowOpacity = 0.0
                }
            }
        }
    }
}

// MARK: - Active Stream Analyser Overlay

struct KinoStreamAnalyserOverlay: View {
    let analyser: StreamAnalyser

    var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()

            VStack(spacing: 26) {
                HStack(spacing: 12) {
                    if analyser.winningLabel != nil {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(KinoTheme.emerald)
                    } else {
                        ProgressView()
                            .tint(KinoTheme.accentSoft)
                            .scaleEffect(1.1)
                    }
                    Text(analyser.winningLabel != nil ? "FASTEST SERVER FOUND" : "ACTIVE STREAM ANALYSER")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .tracking(2.2)
                        .foregroundStyle(analyser.winningLabel != nil ? KinoTheme.emerald : KinoTheme.accentSoft)
                }

                VStack(spacing: 6) {
                    Text(analyser.currentTitle)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(KinoTheme.textPrimary)
                        .lineLimit(1)
                    if let winner = analyser.winningLabel {
                        Text("Starting on \(winner)\(analyser.winningLatencyMs.map { " · \($0) ms" } ?? "")")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(KinoTheme.emerald)
                    } else {
                        Text(analyser.currentSubtitle.isEmpty ? "Checking \(analyser.snapshots.count) servers in parallel…" : analyser.currentSubtitle)
                            .font(.system(size: 18))
                            .foregroundStyle(KinoTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                // Live per-server probe status grid
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(analyser.snapshots) { snap in
                        serverProbeChip(snap)
                    }
                }
                .frame(maxWidth: 880)

                Button("Cancel") {
                    analyser.cancel()
                }
                .buttonStyle(KinoGlassPillButtonStyle())
                .padding(.top, 4)
            }
            .padding(.horizontal, 52)
            .padding(.vertical, 42)
            .frame(maxWidth: 980)
            .kinoPanel(cornerRadius: 30)
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(
                        analyser.winningLabel != nil ? KinoTheme.emerald.opacity(0.55) : KinoTheme.borderStrong,
                        lineWidth: 1.5
                    )
            )
            .shadow(color: .black.opacity(0.82), radius: 44, y: 20)
        }
        .onExitCommand {
            analyser.cancel()
        }
    }

    private func serverProbeChip(_ snap: StreamProbeSnapshot) -> some View {
        let isWinner: Bool
        let isReady: Bool
        let isFailed: Bool
        let statusText: String
        let dotColor: Color

        switch snap.state {
        case .pending:
            isWinner = false; isReady = false; isFailed = false
            statusText = "Waiting"
            dotColor = KinoTheme.textMuted
        case .checking:
            isWinner = false; isReady = false; isFailed = false
            statusText = "Checking…"
            dotColor = KinoTheme.accentSoft
        case .ready(let ms):
            isWinner = false; isReady = true; isFailed = false
            statusText = "\(ms) ms"
            dotColor = KinoTheme.emerald
        case .winner(let ms):
            isWinner = true; isReady = true; isFailed = false
            statusText = ms > 0 ? "FASTEST · \(ms) ms" : "SELECTED"
            dotColor = KinoTheme.emerald
        case .failed:
            isWinner = false; isReady = false; isFailed = true
            statusText = "Offline"
            dotColor = KinoTheme.live.opacity(0.65)
        }

        return HStack(spacing: 10) {
            Circle()
                .fill(dotColor)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(snap.candidate.label)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(isFailed ? KinoTheme.textMuted : KinoTheme.textPrimary)
                    .lineLimit(1)
                Text(statusText)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isWinner || isReady ? KinoTheme.emerald : KinoTheme.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            isWinner ? KinoTheme.emerald.opacity(0.16) : Color.white.opacity(isFailed ? 0.025 : 0.055),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isWinner ? KinoTheme.emerald.opacity(0.85) : Color.white.opacity(0.08),
                    lineWidth: isWinner ? 2 : 1
                )
        )
    }
}

// MARK: - TopBar & BrandLogo (Exact Web Match + Smart tvOS Swiping)

private enum TopBarFocusItem: Hashable {
    case tab(KinoNavSection)
    case browser
    case search
    case profile
}

struct KinoTopBar: View {
    let activeSection: KinoNavSection
    let activeProfile: KinoProfile
    let onSelectSection: (KinoNavSection) -> Void
    let onOpenProfilePicker: () -> Void

    @FocusState private var focusedItem: TopBarFocusItem?
    @Namespace private var topBarScope

    var body: some View {
        HStack(spacing: 18) {
            // Brand Logo — decorative only (non-focusable so remote movement stays crisp & fast)
            KinoBrandLogo(compact: true)
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
                .fixedSize(horizontal: true, vertical: false)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            Spacer(minLength: 8)

            // Floating liquid-glass segmented navigation track — press Select to switch tabs cleanly
            // without accidentally opening another tab while moving toward Search, Profile, or content below.
            HStack(spacing: 4) {
                ForEach(KinoNavSection.primaryTabs) { section in
                    Button {
                        onSelectSection(section)
                    } label: {
                        Text(section.label)
                            .font(.system(size: 17, weight: activeSection == section ? .bold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(
                        KinoTopNavPillStyle(isActive: activeSection == section)
                    )
                    .focused($focusedItem, equals: .tab(section))
                    .prefersDefaultFocus(activeSection == section, in: topBarScope)
                }
            }
            .padding(5)
            .background(
                Capsule()
                    .fill(Color(hex: "#0D1018").opacity(0.88))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.18), Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.68), radius: 22, y: 10)

            Spacer(minLength: 8)

            // Right utility actions: Browser, Search, Profile (guaranteed visible on every tab)
            HStack(spacing: 10) {
                Button {
                    onSelectSection(.browser)
                } label: {
                    Image(systemName: "globe")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(KinoTopUtilityButtonStyle(isActive: activeSection == .browser))
                .fixedSize(horizontal: true, vertical: false)
                .focused($focusedItem, equals: .browser)

                Button {
                    onSelectSection(.search)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(activeSection == .search ? Color(hex: "#050609") : KinoTheme.accentSoft)
                        Text("Search")
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(KinoTopUtilityButtonStyle(isActive: activeSection == .search))
                .fixedSize(horizontal: true, vertical: false)
                .focused($focusedItem, equals: .search)

                Button {
                    onOpenProfilePicker()
                } label: {
                    HStack(spacing: 8) {
                        KinoProfileAvatar(profile: activeProfile, size: 32)
                        Text(activeProfile.name)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, 10)
                }
                .buttonStyle(KinoTopUtilityButtonStyle(isActive: false))
                .fixedSize(horizontal: true, vertical: false)
                .focused($focusedItem, equals: .profile)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 48)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .background(
            LinearGradient(
                colors: [
                    Color(hex: "#040508").opacity(0.96),
                    Color(hex: "#040508").opacity(0.80),
                    Color(hex: "#040508").opacity(0.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .focusScope(topBarScope)
        .focusSection()
    }
}

/// Precision-crafted geometric Ø-Play mark + alternating white / Telenet-yellow wordmark.
struct KinoBrandLogo: View {
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 8 : 12) {
            // Golden broadcast squircle with slashed zero & play portal
            ZStack {
                RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#FFD633"), Color(hex: "#FFC421"), Color(hex: "#E59D00")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: KinoTheme.gold.opacity(0.55), radius: 14, y: 4)

                // Gloss sheen
                RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.36), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )

                // Zero ring + play triangle + diagonal slash
                ZStack {
                    Circle()
                        .strokeBorder(Color(hex: "#101E28"), lineWidth: compact ? 2.8 : 3.6)
                        .frame(width: compact ? 18 : 22, height: compact ? 18 : 22)

                    Image(systemName: "play.fill")
                        .font(.system(size: compact ? 8 : 10, weight: .black))
                        .foregroundStyle(Color(hex: "#101E28"))
                        .offset(x: 1)

                    Rectangle()
                        .fill(KinoTheme.gold)
                        .frame(width: compact ? 24 : 30, height: compact ? 3 : 3.8)
                        .rotationEffect(.degrees(-45))

                    Rectangle()
                        .fill(Color(hex: "#101E28"))
                        .frame(width: compact ? 22 : 28, height: compact ? 1.2 : 1.6)
                        .rotationEffect(.degrees(-45))
                }
            }
            .frame(width: compact ? 32 : 40, height: compact ? 32 : 40)

            // Alternating white / #FFC421 wordmark + tilted NET badge
            HStack(spacing: 0) {
                Text("Ik")
                    .foregroundStyle(Color(hex: "#F7F9FC"))
                Text("Betaal")
                    .foregroundStyle(KinoTheme.gold)
                Text("Just")
                    .foregroundStyle(Color(hex: "#F7F9FC"))
                Text("Niks")
                    .foregroundStyle(KinoTheme.gold)

                Text("NET")
                    .font(.system(size: compact ? 11 : 13, weight: .black))
                    .tracking(0.6)
                    .foregroundStyle(Color(hex: "#0F1B24"))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(KinoTheme.gold, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .shadow(color: KinoTheme.gold.opacity(0.6), radius: 10, y: 2)
                    .padding(.leading, 6)
            }
            .font(.system(size: compact ? 18 : 22, weight: .heavy))
            .tracking(-0.6)
        }
    }
}

struct KinoProfileAvatar: View {
    let profile: KinoProfile
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            LinearGradient(
                colors: profile.toneHex.map { Color(hex: $0) },
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Text(profile.initials)
                .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
    }
}

struct KinoProfilePickerSheet: View {
    let activeProfileId: String
    var showCloseButton: Bool = true
    var autoFocusOnAppear: Bool = false
    let onSelect: (String) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedProfileId: String?
    @Namespace private var pickerScope
    @State private var appeared = false

    private var focusedProfile: KinoProfile {
        KinoProfile.find(focusedProfileId ?? activeProfileId)
    }

    var body: some View {
        let glowPrimary = Color(hex: focusedProfile.toneHex.first ?? "#6366F1")
        let glowSecondary = Color(hex: focusedProfile.toneHex.last ?? "#1D4ED8")

        ZStack {
            // Fills the entire viewport below the Top Bar (keeps the Top Bar crisp & scrollable!)
            Color(hex: "#040508").opacity(0.97)
                .ignoresSafeArea(edges: [.horizontal, .bottom])

            RadialGradient(
                colors: [
                    glowPrimary.opacity(0.40),
                    glowSecondary.opacity(0.18),
                    .clear
                ],
                center: .init(x: 0.5, y: 0.48),
                startRadius: 30,
                endRadius: 860
            )
            .ignoresSafeArea(edges: [.horizontal, .bottom])
            .animation(.easeInOut(duration: 0.36), value: focusedProfileId)

            VStack(spacing: 46) {
                VStack(spacing: 12) {
                    Text("Who's Watching?")
                        .font(.system(size: 56, weight: .bold))
                        .tracking(-1.0)
                        .foregroundStyle(KinoTheme.textPrimary)

                    Text("Separate My List, watch history, likes, TV reminders & smart picks for every profile.")
                        .font(.system(size: 20))
                        .foregroundStyle(KinoTheme.textSecondary)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 14)

                HStack(spacing: 44) {
                    ForEach(Array(KinoProfile.household.enumerated()), id: \.element.id) { idx, profile in
                        let isActive = profile.id == activeProfileId
                        let isCardFocused = focusedProfileId == profile.id
                        let hasAnyFocus = focusedProfileId != nil
                        let c1 = Color(hex: profile.toneHex.first ?? "#6366F1")
                        let c2 = Color(hex: profile.toneHex.last ?? "#1D4ED8")

                        Button {
                            onSelect(profile.id)
                        } label: {
                            KinoProfilePickerCardContent(
                                profile: profile,
                                primaryColor: c1,
                                secondaryColor: c2,
                                isActive: isActive,
                                isCardFocused: isCardFocused,
                                isDimmed: hasAnyFocus && !isCardFocused
                            )
                        }
                        .buttonStyle(KinoProfileCardButtonStyle(primaryColor: c1, secondaryColor: c2))
                        .focused($focusedProfileId, equals: profile.id)
                        .prefersDefaultFocus(isActive, in: pickerScope)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 28)
                        .animation(.spring(response: 0.55, dampingFraction: 0.78).delay(0.05 + Double(idx) * 0.05), value: appeared)
                    }
                }

                Text(focusedProfile.description)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(glowPrimary.opacity(0.92))
                    .shadow(color: glowPrimary.opacity(0.42), radius: 14)
                    .opacity(appeared ? 1 : 0)
                    .animation(.easeInOut(duration: 0.25), value: focusedProfileId)

                if showCloseButton {
                    Button("Close") {
                        onDismiss()
                    }
                    .buttonStyle(KinoGlassPillButtonStyle())
                }
            }
            .focusScope(pickerScope)
            .padding(.horizontal, 64)
            .padding(.vertical, 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.easeOut(duration: 0.30)) {
                appeared = true
            }
            if autoFocusOnAppear {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    focusedProfileId = activeProfileId
                }
            }
        }
        .onExitCommand {
            onDismiss()
        }
    }
}

private struct KinoProfilePickerCardContent: View {
    let profile: KinoProfile
    let primaryColor: Color
    let secondaryColor: Color
    let isActive: Bool
    let isCardFocused: Bool
    let isDimmed: Bool
    @Environment(\.isFocused) private var envFocused

    private var highlighted: Bool { envFocused || isCardFocused }

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                // Soft ambient halo bloom tinted to this profile's signature color
                RoundedRectangle(cornerRadius: 44, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [primaryColor, secondaryColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 214, height: 214)
                    .blur(radius: highlighted ? 34 : 18)
                    .opacity(highlighted ? 0.72 : (isActive ? 0.26 : 0.0))

                // Main rounded-square profile tile with liquid-glass specular sheen
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [primaryColor, secondaryColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 192, height: 192)
                    .overlay(
                        // Top-left diagonal glass sheen
                        LinearGradient(
                            colors: [
                                Color.white.opacity(highlighted ? 0.36 : 0.14),
                                Color.white.opacity(0.06),
                                .clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .center
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                    )
                    .overlay(
                        Text(profile.initials)
                            .font(.system(size: 86, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(
                                color: highlighted ? .black.opacity(0.45) : .black.opacity(0.28),
                                radius: highlighted ? 12 : 8,
                                y: 4
                            )
                    )
                    // Inner crisp glass hairline rim
                    .overlay(
                        RoundedRectangle(cornerRadius: 34, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(highlighted ? 0.55 : (isActive ? 0.38 : 0.14)),
                                lineWidth: highlighted ? 1.5 : 1.2
                            )
                    )
                    // Outer luminous gradient focus frame hugging the avatar tightly
                    .overlay(
                        RoundedRectangle(cornerRadius: 39, style: .continuous)
                            .strokeBorder(
                                highlighted
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            colors: [.white, primaryColor, .white.opacity(0.92), primaryColor.opacity(0.85)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    : AnyShapeStyle(isActive ? Color.white.opacity(0.45) : Color.clear),
                                lineWidth: highlighted ? 4.5 : (isActive ? 2.5 : 0)
                            )
                            .padding(-7)
                    )
                    .shadow(
                        color: highlighted ? primaryColor.opacity(0.78) : (isActive ? primaryColor.opacity(0.35) : .black.opacity(0.55)),
                        radius: highlighted ? 30 : 18,
                        y: highlighted ? 18 : 10
                    )
            }

            VStack(spacing: 7) {
                Text(profile.name)
                    .font(.system(size: 25, weight: highlighted ? .heavy : .bold))
                    .foregroundStyle(highlighted ? .white : KinoTheme.textPrimary.opacity(isDimmed ? 0.65 : 0.92))
                    .shadow(color: highlighted ? primaryColor.opacity(0.55) : .clear, radius: 12)
                    .scaleEffect(highlighted ? 1.07 : 1.0)
                    .lineLimit(1)

                Text(isActive ? "ACTIVE PROFILE" : profile.starterGenres.prefix(2).joined(separator: " · "))
                    .font(.system(size: 13, weight: .semibold, design: isActive ? .monospaced : .default))
                    .foregroundStyle(
                        isActive
                            ? KinoTheme.emerald
                            : (highlighted ? Color.white.opacity(0.86) : KinoTheme.textMuted)
                    )
                    .lineLimit(1)

                // Sleek glowing indicator bar underneath the focused profile name
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [primaryColor.opacity(0.4), .white, primaryColor.opacity(0.4)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: highlighted ? 48 : 0, height: 4)
                    .opacity(highlighted ? 1 : 0)
                    .shadow(color: primaryColor.opacity(0.9), radius: 8)
            }
        }
        .opacity(isDimmed && !highlighted ? 0.66 : 1.0)
        .offset(y: highlighted ? -10 : 0)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: highlighted)
        .animation(.easeOut(duration: 0.2), value: isDimmed)
    }
}

private struct KinoProfileCardButtonStyle: ButtonStyle {
    let primaryColor: Color
    let secondaryColor: Color

    func makeBody(configuration: Configuration) -> some View {
        KinoProfileCardButtonBody(configuration: configuration, primaryColor: primaryColor, secondaryColor: secondaryColor)
    }
}

private struct KinoProfileCardButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let primaryColor: Color
    let secondaryColor: Color
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : (isFocused ? 1.10 : 1.0))
            .zIndex(isFocused ? 20 : 0)
            .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isFocused)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

// MARK: - Editorial Obsidian Cinema Palette

enum KinoTheme {
    static let background = Color(hex: "#040508")
    static let surface = Color(hex: "#0A0C12")
    static let surfaceElevated = Color(hex: "#121622")
    static let surfaceGlassTop = Color(red: 18/255, green: 20/255, blue: 28/255).opacity(0.84)
    static let surfaceGlassBottom = Color(red: 10/255, green: 11/255, blue: 16/255).opacity(0.94)

    static let border = Color.white.opacity(0.085)
    static let borderStrong = Color.white.opacity(0.20)
    static let specularTop = Color.white.opacity(0.11)

    static let textPrimary = Color(hex: "#F5F6F8")
    static let textSecondary = Color(hex: "#A9B2C3")
    static let textMuted = Color(hex: "#727B8E")

    static let accent = Color(hex: "#6366F1")
    static let accentSoft = Color(hex: "#818CF8")
    static let accentDeep = Color(hex: "#4338CA")
    static let live = Color(hex: "#EF4444")
    static let emerald = Color(hex: "#10B981")
    static let gold = Color(hex: "#FFC421")
}

/// Ambient radial glows matching `body::before` in the Kino web app with layered depth.
struct KinoBackdropCanvas: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#030407"), Color(hex: "#06080E"), Color(hex: "#030407")],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [KinoTheme.accent.opacity(0.24), KinoTheme.accentDeep.opacity(0.08), .clear],
                center: .init(x: 0.48, y: -0.06),
                startRadius: 30,
                endRadius: 980
            )

            RadialGradient(
                colors: [KinoTheme.gold.opacity(0.095), .clear],
                center: .init(x: 0.94, y: 0.08),
                startRadius: 18,
                endRadius: 680
            )

            RadialGradient(
                colors: [Color(hex: "#38BDF8").opacity(0.085), .clear],
                center: .init(x: 0.05, y: 0.44),
                startRadius: 20,
                endRadius: 640
            )

            RadialGradient(
                colors: [Color(hex: "#8B5CF6").opacity(0.08), .clear],
                center: .init(x: 0.86, y: 0.84),
                startRadius: 20,
                endRadius: 720
            )

            // Subtle cinema edge vignette for deep contrast & shelf readability
            RadialGradient(
                colors: [.clear, Color.black.opacity(0.46)],
                center: .center,
                startRadius: 520,
                endRadius: 1380
            )
        }
        .ignoresSafeArea()
    }
}

/// Subtle pulsing crimson dot matching `.kino-live-dot`.
struct KinoLiveDot: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(KinoTheme.live.opacity(0.45))
                .frame(width: 14, height: 14)
                .scaleEffect(pulse ? 1.55 : 0.9)
                .opacity(pulse ? 0.0 : 0.85)
            Circle()
                .fill(KinoTheme.live)
                .frame(width: 9, height: 9)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}

/// Sculpted obsidian glass panel with top specular highlight, inner bevel & soft shadow.
struct KinoPanelModifier: ViewModifier {
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 22/255, green: 25/255, blue: 36/255).opacity(0.88),
                            Color(red: 11/255, green: 13/255, blue: 20/255).opacity(0.95)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    LinearGradient(
                        colors: [Color.white.opacity(0.065), Color.clear, Color.black.opacity(0.18)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.18), Color.white.opacity(0.075), Color.white.opacity(0.025)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
    }
}

extension View {
    func kinoPanel(cornerRadius: CGFloat = 20) -> some View {
        modifier(KinoPanelModifier(cornerRadius: cornerRadius))
    }
}

// MARK: - Sculpted Button & Focus Styles

struct KinoFocusCardStyle: ButtonStyle {
    var cornerRadius: CGFloat = 18
    var scale: CGFloat = 1.045

    func makeBody(configuration: Configuration) -> some View {
        KinoFocusCardBody(configuration: configuration, cornerRadius: cornerRadius, scale: scale)
    }
}

private struct KinoFocusCardBody: View {
    let configuration: ButtonStyleConfiguration
    let cornerRadius: CGFloat
    let scale: CGFloat
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .overlay(
                ZStack {
                    if isFocused {
                        // Outer soft sapphire halo
                        RoundedRectangle(cornerRadius: cornerRadius + 4, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [KinoTheme.accentSoft.opacity(0.9), KinoTheme.accent.opacity(0.55), Color.white.opacity(0.45)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 2
                            )
                            .padding(-6)

                        // Crisp inner rim
                        RoundedRectangle(cornerRadius: cornerRadius + 1, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.98), Color(hex: "#DCE3FF").opacity(0.85)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 2.5
                            )
                            .padding(-2)
                    }
                }
            )
            .scaleEffect(configuration.isPressed ? scale * 0.96 : (isFocused ? scale : 1.0))
            .shadow(
                color: isFocused ? KinoTheme.accent.opacity(0.52) : Color.black.opacity(0.52),
                radius: isFocused ? 30 : 14,
                x: 0,
                y: isFocused ? 18 : 8
            )
            .zIndex(isFocused ? 20 : 0)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isFocused)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct KinoTopNavPillStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        KinoTopNavPillBody(configuration: configuration, isActive: isActive)
    }
}

private struct KinoTopNavPillBody: View {
    let configuration: ButtonStyleConfiguration
    let isActive: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .foregroundStyle(isFocused ? Color(hex: "#06080E") : (isActive ? Color.white : Color(hex: "#9DA7BA")))
            .background(backgroundView)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        isFocused
                            ? Color.white
                            : (isActive ? Color.white.opacity(0.28) : Color.clear),
                        lineWidth: isFocused ? 2 : 1
                    )
            )
            .overlay(alignment: .bottom) {
                if isActive && !isFocused {
                    Capsule()
                        .fill(KinoTheme.accentSoft)
                        .frame(width: 22, height: 2.5)
                        .padding(.bottom, 4)
                        .shadow(color: KinoTheme.accentSoft.opacity(0.85), radius: 5)
                }
            }
            .scaleEffect(configuration.isPressed ? 0.95 : (isFocused ? 1.05 : 1.0))
            .shadow(color: isFocused ? KinoTheme.accent.opacity(0.55) : (isActive ? KinoTheme.accent.opacity(0.26) : .clear), radius: 14, y: 5)
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }

    @ViewBuilder
    private var backgroundView: some View {
        if isFocused {
            LinearGradient(colors: [Color(hex: "#FFFFFF"), Color(hex: "#DFE6F6")], startPoint: .top, endPoint: .bottom)
        } else if isActive {
            LinearGradient(colors: [Color(hex: "#252C44").opacity(0.96), Color(hex: "#151927").opacity(0.96)], startPoint: .top, endPoint: .bottom)
        } else {
            Color.clear
        }
    }
}

private struct KinoTopUtilityButtonStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        KinoTopUtilityBody(configuration: configuration, isActive: isActive)
    }
}

private struct KinoTopUtilityBody: View {
    let configuration: ButtonStyleConfiguration
    let isActive: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .foregroundStyle(isFocused ? Color(hex: "#06080E") : KinoTheme.textPrimary)
            .background(backgroundView)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        isFocused ? Color.white : (isActive ? KinoTheme.accentSoft.opacity(0.65) : Color.white.opacity(0.16)),
                        lineWidth: isFocused ? 2 : 1
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.95 : (isFocused ? 1.06 : 1.0))
            .shadow(color: isFocused ? KinoTheme.accent.opacity(0.52) : .clear, radius: 16, y: 6)
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }

    @ViewBuilder
    private var backgroundView: some View {
        if isFocused {
            LinearGradient(colors: [Color.white, Color(hex: "#E1E7F5")], startPoint: .top, endPoint: .bottom)
        } else if isActive {
            LinearGradient(colors: [KinoTheme.accent.opacity(0.45), KinoTheme.accentDeep.opacity(0.55)], startPoint: .top, endPoint: .bottom)
        } else {
            LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct KinoPlainFocusStyle: ButtonStyle {
    var cornerRadius: CGFloat = 14

    func makeBody(configuration: Configuration) -> some View {
        KinoPlainFocusBody(configuration: configuration, cornerRadius: cornerRadius)
    }
}

private struct KinoPlainFocusBody: View {
    let configuration: ButtonStyleConfiguration
    let cornerRadius: CGFloat
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isFocused ? Color.white.opacity(0.92) : Color.clear,
                        lineWidth: isFocused ? 2.5 : 0
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.96 : (isFocused ? 1.05 : 1.0))
            .shadow(color: isFocused ? KinoTheme.accent.opacity(0.52) : .clear, radius: 16, y: 6)
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }
}

struct KinoPrimaryPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        KinoPillBody(configuration: configuration, variant: .primary)
    }
}

struct KinoGlassPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        KinoPillBody(configuration: configuration, variant: .glass)
    }
}

struct KinoAccentPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        KinoPillBody(configuration: configuration, variant: .accent)
    }
}

private struct KinoPillBody: View {
    enum Variant { case primary, glass, accent }
    let configuration: ButtonStyleConfiguration
    let variant: Variant
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .padding(.horizontal, 26)
            .padding(.vertical, 13)
            .foregroundStyle(foregroundColor)
            .background(backgroundView)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                // Inner top glass bevel sheen
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(isFocused ? 0.24 : 0.12), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(borderGradient, lineWidth: isFocused ? 2.2 : 1.1)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : (isFocused ? 1.05 : 1.0))
            .shadow(
                color: shadowColor,
                radius: isFocused ? 24 : 12,
                x: 0,
                y: isFocused ? 10 : 5
            )
            .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isFocused)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary: return Color(hex: "#05070C")
        case .glass: return isFocused ? Color(hex: "#06080E") : KinoTheme.textPrimary
        case .accent: return .white
        }
    }

    @ViewBuilder
    private var backgroundView: some View {
        switch variant {
        case .primary:
            // Sculpted brushed ivory-champagne metallic finish (not flat white)
            LinearGradient(
                colors: isFocused
                    ? [Color(hex: "#FFFFFF"), Color(hex: "#FFE7A3"), Color(hex: "#E8C66D")]
                    : [Color(hex: "#FAFBFD"), Color(hex: "#E4E9F4"), Color(hex: "#CBD4E6")],
                startPoint: .top,
                endPoint: .bottom
            )
        case .glass:
            if isFocused {
                LinearGradient(
                    colors: [Color(hex: "#FFFFFF"), Color(hex: "#DDE5F6")],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [Color(hex: "#23293B").opacity(0.86), Color(hex: "#121622").opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        case .accent:
            LinearGradient(
                colors: isFocused
                    ? [Color(hex: "#8F93FF"), Color(hex: "#6366F1"), Color(hex: "#4A46DF")]
                    : [Color(hex: "#7376FA"), Color(hex: "#524FE5"), Color(hex: "#3E3BC2")],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private var borderGradient: LinearGradient {
        if isFocused {
            return LinearGradient(colors: [.white, KinoTheme.accentSoft.opacity(0.8)], startPoint: .top, endPoint: .bottom)
        }
        switch variant {
        case .primary:
            return LinearGradient(colors: [Color.white.opacity(0.95), Color.black.opacity(0.2)], startPoint: .top, endPoint: .bottom)
        case .glass:
            return LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.07)], startPoint: .top, endPoint: .bottom)
        case .accent:
            return LinearGradient(colors: [Color.white.opacity(0.45), KinoTheme.accentDeep.opacity(0.6)], startPoint: .top, endPoint: .bottom)
        }
    }

    private var shadowColor: Color {
        switch variant {
        case .primary: return isFocused ? KinoTheme.gold.opacity(0.42) : Color.black.opacity(0.48)
        case .glass: return isFocused ? KinoTheme.accent.opacity(0.46) : Color.black.opacity(0.38)
        case .accent: return isFocused ? KinoTheme.accent.opacity(0.78) : KinoTheme.accent.opacity(0.42)
        }
    }
}

struct KinoSegmentButtonStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        KinoSegmentBody(configuration: configuration, isActive: isActive)
    }
}

private struct KinoSegmentBody: View {
    let configuration: ButtonStyleConfiguration
    let isActive: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .foregroundStyle(isFocused ? Color(hex: "#06080E") : (isActive ? Color.white : KinoTheme.textSecondary))
            .background(backgroundView)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isFocused
                            ? Color.white
                            : (isActive ? KinoTheme.accentSoft.opacity(0.72) : Color.white.opacity(0.11)),
                        lineWidth: isFocused ? 2 : 1
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.96 : (isFocused ? 1.05 : 1.0))
            .shadow(color: isFocused ? KinoTheme.accent.opacity(0.48) : (isActive ? KinoTheme.accent.opacity(0.28) : .clear), radius: 14, y: 5)
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }

    @ViewBuilder
    private var backgroundView: some View {
        if isFocused {
            LinearGradient(colors: [.white, Color(hex: "#E1E7F5")], startPoint: .top, endPoint: .bottom)
        } else if isActive {
            LinearGradient(colors: [KinoTheme.accent.opacity(0.68), KinoTheme.accentDeep.opacity(0.84)], startPoint: .top, endPoint: .bottom)
        } else {
            LinearGradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct KinoSectionHeader: View {
    let title: String
    var badge: String? = nil
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 14) {
                // Signature cinema accent lead bar
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [KinoTheme.accentSoft, KinoTheme.gold],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 4, height: 28)
                    .shadow(color: KinoTheme.accent.opacity(0.7), radius: 6)

                Text(title)
                    .font(.system(size: 30, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(KinoTheme.textPrimary)

                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(KinoTheme.accentSoft)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 4)
                        .background(KinoTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(KinoTheme.accentSoft.opacity(0.28), lineWidth: 1)
                        )
                }
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(KinoTheme.textMuted)
                    .padding(.leading, 18)
            }
        }
    }
}

// MARK: - Skeleton Shimmer Loaders

struct KinoShimmerBlock: View {
    var cornerRadius: CGFloat = 18
    @State private var phase: CGFloat = -1.2

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(KinoTheme.surfaceElevated)
            .overlay(
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.085), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: max(80, geo.size.width * 0.55))
                    .offset(x: geo.size.width * phase)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
            )
            .onAppear {
                withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                    phase = 1.4
                }
            }
    }
}

struct KinoSkeletonShelf: View {
    var count: Int = 6
    var width: CGFloat = 248
    var height: CGFloat = 372

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            KinoShimmerBlock(cornerRadius: 10)
                .frame(width: 280, height: 30)
                .padding(.horizontal, 68)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 34) {
                    ForEach(0..<count, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 12) {
                            KinoShimmerBlock(cornerRadius: 20)
                                .frame(width: width, height: height)
                            KinoShimmerBlock(cornerRadius: 6)
                                .frame(width: width * 0.72, height: 18)
                            KinoShimmerBlock(cornerRadius: 6)
                                .frame(width: width * 0.42, height: 13)
                        }
                    }
                }
                .padding(.horizontal, 68)
                .padding(.vertical, 10)
            }
        }
    }
}

struct KinoSkeletonGrid: View {
    var count: Int = 6
    var minWidth: CGFloat = 380
    var cardHeight: CGFloat = 236

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: minWidth, maximum: minWidth + 90), spacing: 30)],
            spacing: 30
        ) {
            ForEach(0..<count, id: \.self) { _ in
                KinoShimmerBlock(cornerRadius: 20)
                    .frame(height: cardHeight)
            }
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF)
        default:
            (r, g, b) = (10, 12, 18)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
