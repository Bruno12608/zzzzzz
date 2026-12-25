import AVFoundation
import AVKit
import SwiftUI

/// Native tvOS HD player with smart preferred-subtitle selection & language cycling,
/// ±15s skip controls, live channel zapping (Prev/Next), reconnect for live streams,
/// end-of-playback handling, and per-profile Continue Watching progress saving.
struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    let stream: PlayableStream

    @State private var player: AVPlayer?
    @State private var statusObservation: NSKeyValueObservation?
    @State private var endObserver: NSObjectProtocol?
    @State private var progressTimer: Task<Void, Never>?
    @State private var hudHideTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var isMuted = false
    @State private var subtitleOptions: [AVMediaSelectionOption] = []
    @State private var selectedSubtitleIndex: Int = -1 // -1 = Off
    @State private var isPlaying = true
    @State private var showHUD = true
    @State private var didFinish = false
    @State private var currentChannelIndex: Int = 0
    @State private var fallbackIndex: Int = 0
    @State private var didSeekInitial = false
    @State private var isTornDown = false
    @State private var flashIcon: String?
    @State private var flashLabel: String?
    @State private var flashTask: Task<Void, Never>?

    private var activeChannelMeta: (title: String, subtitle: String?, url: URL) {
        if !stream.channelQueue.isEmpty,
           currentChannelIndex >= 0,
           currentChannelIndex < stream.channelQueue.count {
            let ch = stream.channelQueue[currentChannelIndex]
            return (ch.title, ch.subtitle, URL(string: ch.urlString) ?? stream.url)
        }
        return (stream.title, stream.subtitle, stream.url)
    }

    private var currentSubtitleLabel: String {
        guard selectedSubtitleIndex >= 0, selectedSubtitleIndex < subtitleOptions.count else {
            return "CC Off"
        }
        let opt = subtitleOptions[selectedSubtitleIndex]
        return opt.extendedLanguageTag?.uppercased() ?? "CC On"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            if let errorMessage {
                VStack(spacing: 24) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.orange)

                    Text("Playback Error")
                        .font(.title2.bold())
                        .foregroundStyle(KinoTheme.textPrimary)

                    Text(errorMessage)
                        .font(.body)
                        .foregroundStyle(KinoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 720)

                    HStack(spacing: 20) {
                        Button("Retry") {
                            self.errorMessage = nil
                            fallbackIndex = 0
                            setupPlayer(url: activeChannelMeta.url)
                        }
                        .buttonStyle(KinoPrimaryPillButtonStyle())

                        Button("Close") {
                            saveProgressNow()
                            dismiss()
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())
                    }
                }
                .padding(60)
            } else if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()

                if didFinish && !stream.isLive {
                    VStack(spacing: 22) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(KinoTheme.emerald)
                        Text("Playback Complete")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        Text(stream.title)
                            .font(.callout)
                            .foregroundStyle(KinoTheme.textSecondary)
                        HStack(spacing: 18) {
                            Button("Replay") {
                                didFinish = false
                                player.seek(to: .zero)
                                player.play()
                                isPlaying = true
                                scheduleHUDHide()
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())

                            Button("Done") {
                                dismiss()
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                        }
                    }
                    .padding(50)
                    .kinoPanel(cornerRadius: 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.65).ignoresSafeArea())
                }

                if showHUD && !didFinish {
                    VStack(spacing: 0) {
                        HStack(alignment: .center, spacing: 14) {
                            // Explicit labeled Go Back button on top-left
                            Button {
                                saveProgressNow()
                                dismiss()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 16, weight: .bold))
                                    Text("Go Back")
                                        .font(.system(size: 16, weight: .semibold))
                                }
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())

                            // Title Badge with rich glass depth
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 10) {
                                    if stream.isLive {
                                        HStack(spacing: 7) {
                                            KinoLiveDot()
                                            Text("LIVE")
                                                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                                                .tracking(1.1)
                                                .foregroundStyle(Color(hex: "#FCA5A5"))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 3)
                                        .background(KinoTheme.live.opacity(0.22), in: Capsule())
                                    }
                                    Text(activeChannelMeta.title)
                                        .font(.system(size: 21, weight: .bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                if let subtitle = activeChannelMeta.subtitle, !subtitle.isEmpty {
                                    Text(subtitle)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.72))
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .kinoPanel(cornerRadius: 18)

                            Spacer()

                            HStack(spacing: 10) {
                                // Channel Zapping for Live TV
                                if stream.isLive && stream.channelQueue.count > 1 {
                                    Button {
                                        zapChannel(delta: -1)
                                    } label: {
                                        Image(systemName: "chevron.left")
                                            .font(.system(size: 16, weight: .bold))
                                    }
                                    .buttonStyle(KinoGlassPillButtonStyle())

                                    Button {
                                        zapChannel(delta: 1)
                                    } label: {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 16, weight: .bold))
                                    }
                                    .buttonStyle(KinoGlassPillButtonStyle())
                                }

                                if !stream.isLive {
                                    Button {
                                        seek(by: -15)
                                    } label: {
                                        Image(systemName: "gobackward.15")
                                            .font(.system(size: 17, weight: .semibold))
                                    }
                                    .buttonStyle(KinoGlassPillButtonStyle())
                                }

                                Button {
                                    togglePlayPause()
                                } label: {
                                    Label(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                }
                                .buttonStyle(KinoPrimaryPillButtonStyle())

                                if !stream.isLive {
                                    Button {
                                        seek(by: 15)
                                    } label: {
                                        Image(systemName: "goforward.15")
                                            .font(.system(size: 17, weight: .semibold))
                                    }
                                    .buttonStyle(KinoGlassPillButtonStyle())
                                } else {
                                    Button {
                                        fallbackIndex = 0
                                        setupPlayer(url: activeChannelMeta.url)
                                        triggerFlash(icon: "arrow.clockwise", label: "Reconnecting")
                                        scheduleHUDHide()
                                    } label: {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 16, weight: .semibold))
                                    }
                                    .buttonStyle(KinoGlassPillButtonStyle())
                                }

                                Button {
                                    toggleMute()
                                    triggerFlash(icon: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: isMuted ? "Muted" : "Audio On")
                                    scheduleHUDHide()
                                } label: {
                                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                }
                                .buttonStyle(KinoGlassPillButtonStyle())

                                if !subtitleOptions.isEmpty {
                                    Button {
                                        cycleSubtitles()
                                        scheduleHUDHide()
                                    } label: {
                                        Label(currentSubtitleLabel, systemImage: selectedSubtitleIndex >= 0 ? "captions.bubble.fill" : "captions.bubble")
                                            .font(.system(size: 15, weight: .semibold))
                                    }
                                    .buttonStyle(KinoSegmentButtonStyle(isActive: selectedSubtitleIndex >= 0))
                                }
                            }
                        }
                        .padding(.horizontal, 40)
                        .padding(.top, 34)
                        .padding(.bottom, 18)
                        .background(
                            LinearGradient(
                                colors: [Color.black.opacity(0.84), Color.black.opacity(0.42), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .ignoresSafeArea(edges: .top)
                        )

                        Spacer()
                    }
                    .transition(.opacity.animation(.easeOut(duration: 0.22)))
                }

                // Subtle center action toast (Play / Pause / ±15s / Channel zap)
                if let icon = flashIcon, let label = flashLabel, !didFinish {
                    VStack(spacing: 12) {
                        Image(systemName: icon)
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(.white)
                        Text(label)
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .tracking(1.6)
                            .foregroundStyle(KinoTheme.accentSoft)
                    }
                    .padding(.horizontal, 38)
                    .padding(.vertical, 26)
                    .kinoPanel(cornerRadius: 26)
                    .shadow(color: .black.opacity(0.75), radius: 34, y: 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            } else {
                VStack(spacing: 18) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.25)
                    Text("Loading stream…")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(KinoTheme.textSecondary)
                    Button {
                        dismiss()
                    } label: {
                        Label("Go Back", systemImage: "chevron.left")
                    }
                    .buttonStyle(KinoGlassPillButtonStyle())
                    .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            currentChannelIndex = stream.channelIndex
            setupPlayer(url: activeChannelMeta.url)
            scheduleHUDHide()
        }
        .onDisappear {
            saveProgressNow()
            teardownPlayer()
        }
        .onPlayPauseCommand {
            togglePlayPause()
        }
        .onMoveCommand { direction in
            switch direction {
            case .up:
                withAnimation(.easeOut(duration: 0.18)) { showHUD = true }
                scheduleHUDHide()
            case .down:
                if showHUD && isPlaying {
                    withAnimation(.easeOut(duration: 0.18)) { showHUD = false }
                } else {
                    withAnimation(.easeOut(duration: 0.18)) { showHUD = true }
                    scheduleHUDHide()
                }
            case .left:
                if stream.isLive && stream.channelQueue.count > 1 {
                    zapChannel(delta: -1)
                } else if !stream.isLive {
                    seek(by: -15)
                }
            case .right:
                if stream.isLive && stream.channelQueue.count > 1 {
                    zapChannel(delta: 1)
                } else if !stream.isLive {
                    seek(by: 15)
                }
            @unknown default:
                break
            }
        }
        .onExitCommand {
            saveProgressNow()
            dismiss()
        }
    }

    private func setupPlayer(url: URL) {
        teardownPlayer()
        isTornDown = false
        didFinish = false
        errorMessage = nil
        didSeekInitial = false
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.allowsExternalPlayback = true
        newPlayer.isMuted = isMuted

        let resumeTarget = (!stream.isLive && stream.resumeSeconds > 5) ? stream.resumeSeconds : 0

        statusObservation = item.observe(\.status, options: [.new]) { observedItem, _ in
            DispatchQueue.main.async {
                guard !isTornDown, player === newPlayer, newPlayer.currentItem === observedItem else { return }
                if observedItem.status == .failed {
                    // Automatically try the next analyser-ranked backup feed before surfacing an error
                    if fallbackIndex < stream.fallbackURLs.count,
                       let nextURL = URL(string: stream.fallbackURLs[fallbackIndex]) {
                        fallbackIndex += 1
                        setupPlayer(url: nextURL)
                    } else {
                        errorMessage = observedItem.error?.localizedDescription ?? "This stream could not be loaded."
                    }
                } else if observedItem.status == .readyToPlay {
                    if resumeTarget > 5 && !didSeekInitial {
                        didSeekInitial = true
                        let target = CMTime(seconds: resumeTarget, preferredTimescale: 600)
                        newPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                    detectAndApplyPreferredSubtitles(in: observedItem)
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            if !stream.isLive {
                saveProgressNow(completed: true)
                didFinish = true
                isPlaying = false
            }
        }

        player = newPlayer
        newPlayer.play()
        isPlaying = true

        if !stream.isLive && stream.mediaItem != nil {
            progressTimer = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled else { break }
                    await MainActor.run { saveProgressNow() }
                }
            }
        }
    }

    private func zapChannel(delta: Int) {
        let count = stream.channelQueue.count
        guard count > 1 else { return }
        currentChannelIndex = (currentChannelIndex + delta + count) % count
        fallbackIndex = 0
        let ch = stream.channelQueue[currentChannelIndex]
        if let url = URL(string: ch.urlString) {
            setupPlayer(url: url)
            triggerFlash(icon: delta > 0 ? "chevron.right.2" : "chevron.left.2", label: ch.title)
            withAnimation { showHUD = true }
            scheduleHUDHide()
        }
    }

    private func seek(by seconds: Double) {
        guard let player, let item = player.currentItem else { return }
        let cur = player.currentTime().seconds
        let dur = item.duration.seconds
        guard cur.isFinite else { return }
        let maxTime = (dur.isFinite && dur > 0) ? dur : cur + 300
        let target = max(0, min(maxTime, cur + seconds))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        triggerFlash(
            icon: seconds < 0 ? "gobackward.15" : "goforward.15",
            label: seconds < 0 ? "-15 SEC" : "+15 SEC"
        )
        scheduleHUDHide()
    }

    private func detectAndApplyPreferredSubtitles(in item: AVPlayerItem) {
        let pref = library.preferredSubtitle.lowercased()
        Task {
            if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible), !group.options.isEmpty {
                await MainActor.run {
                    subtitleOptions = group.options
                    if pref == "off" {
                        item.select(nil, in: group)
                        selectedSubtitleIndex = -1
                    } else if let idx = group.options.firstIndex(where: {
                        ($0.extendedLanguageTag ?? "").lowercased().hasPrefix(pref)
                    }) {
                        item.select(group.options[idx], in: group)
                        selectedSubtitleIndex = idx
                    } else if let current = item.currentMediaSelection.selectedMediaOption(in: group),
                              let idx = group.options.firstIndex(of: current) {
                        selectedSubtitleIndex = idx
                    } else {
                        selectedSubtitleIndex = -1
                    }
                }
            } else {
                await MainActor.run {
                    subtitleOptions = []
                    selectedSubtitleIndex = -1
                }
            }
        }
    }

    private func cycleSubtitles() {
        guard let item = player?.currentItem, !subtitleOptions.isEmpty else { return }
        Task {
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
                  !group.options.isEmpty else { return }
            await MainActor.run {
                let nextIdx = selectedSubtitleIndex + 1
                if nextIdx >= group.options.count {
                    item.select(nil, in: group)
                    selectedSubtitleIndex = -1
                } else {
                    item.select(group.options[nextIdx], in: group)
                    selectedSubtitleIndex = nextIdx
                }
            }
        }
    }

    private func togglePlayPause() {
        guard let player else { return }
        if player.rate > 0 {
            player.pause()
            isPlaying = false
            triggerFlash(icon: "pause.fill", label: "PAUSED")
            withAnimation { showHUD = true }
            hudHideTask?.cancel()
        } else {
            player.play()
            isPlaying = true
            triggerFlash(icon: "play.fill", label: "PLAYING")
            withAnimation { showHUD = true }
            scheduleHUDHide()
        }
    }

    private func triggerFlash(icon: String, label: String) {
        flashTask?.cancel()
        withAnimation(.spring(response: 0.24, dampingFraction: 0.8)) {
            flashIcon = icon
            flashLabel = label
        }
        flashTask = Task {
            try? await Task.sleep(for: .milliseconds(1050))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.22)) {
                    flashIcon = nil
                    flashLabel = nil
                }
            }
        }
    }

    private func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
    }

    private func saveProgressNow(completed: Bool = false) {
        guard !stream.isLive,
              let mediaItem = stream.mediaItem,
              let player,
              let item = player.currentItem else { return }
        let position = player.currentTime().seconds
        let duration = item.duration.seconds
        guard position.isFinite && (position > 3 || completed) else { return }
        let safeDuration = (duration.isFinite && duration > 0) ? duration : max(position + 120, 600)
        library.upsertProgress(
            item: mediaItem,
            season: stream.season,
            episode: stream.episode,
            episodeTitle: stream.episodeTitle,
            position: completed ? safeDuration : position,
            duration: safeDuration,
            completed: completed,
            streamUrl: stream.url.absoluteString
        )
    }

    private func scheduleHUDHide() {
        hudHideTask?.cancel()
        hudHideTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation { showHUD = false }
            }
        }
    }

    private func teardownPlayer() {
        isTornDown = true
        flashTask?.cancel()
        flashTask = nil
        progressTimer?.cancel()
        progressTimer = nil
        hudHideTask?.cancel()
        hudHideTask = nil
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }
}
