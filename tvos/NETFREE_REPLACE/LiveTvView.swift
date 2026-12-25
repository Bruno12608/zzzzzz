import SwiftUI
import UIKit

/// Maps channel IDs to raster (PNG/JPG) logos hosted on the Kino server so Apple TV renders
/// crisp real broadcaster marks (tvOS AsyncImage does not natively render SVGs).
enum BroadcastLogoURL {
    private static let rasterFiles: [String: String] = [
        "kanaal-z": "kanaal-z.png",
        "matele": "matele.png",
        "fun-vision": "fun-vision.png",
        "radio-538": "radio-538.png",
        "dance-tv": "dance-tv.jpg",
        "beattv": "beattv.png",
        "at5": "at5.png",
        "1twente": "1twente.png",
        "a1-tv": "a1-tv.png",
        "altena-tv": "altena-tv.png",
        "dtv-denbosch": "dtv-denbosch.png",
    ]

    static func url(for channelId: String, serverURL: String) -> URL? {
        guard let file = rasterFiles[channelId] else { return nil }
        let base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty else { return nil }
        return URL(string: "\(base)/tv-logos/\(file)")
    }
}

/// Reusable sleek broadcast tile matching the Kino web app's Live TV cards.
struct LiveChannelBroadcastTile: View {
    let channel: LiveTvChannel
    let serverURL: String
    var isFavorite: Bool = false
    var guideChannel: TvGuideChannel? = nil
    var width: CGFloat = 392
    var height: CGFloat = 248

    private var nowProgram: TvGuideProgram? {
        guideChannel?.programs.first(where: \.isLiveNow)
    }

    private var nextProgram: TvGuideProgram? {
        let nowMs = Date().timeIntervalSince1970 * 1000
        return guideChannel?.programs.first { $0.startMs > nowMs }
    }

    var body: some View {
        let dot = Color(hex: tvNetworkAccentColor(for: guideChannel?.network ?? channel.group))
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: channel.toneHex.map { Color(hex: $0) },
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [Color.white.opacity(0.12), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: width * 0.72
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    if let logoURL = BroadcastLogoURL.url(for: channel.id, serverURL: serverURL) {
                        AsyncImage(url: logoURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxWidth: 110, maxHeight: 48, alignment: .leading)
                            default:
                                monogramBadge
                            }
                        }
                    } else {
                        monogramBadge
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        if isFavorite {
                            Image(systemName: "star.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(KinoTheme.gold)
                                .padding(6)
                                .background(Color.black.opacity(0.60), in: Circle())
                                .overlay(Circle().strokeBorder(KinoTheme.gold.opacity(0.35), lineWidth: 1))
                        }
                        Text("HD LIVE")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(KinoTheme.emerald)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(KinoTheme.emerald.opacity(0.30), lineWidth: 1))
                        HStack(spacing: 6) {
                            KinoLiveDot()
                            Text("ON AIR")
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .tracking(0.9)
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(KinoTheme.live.opacity(0.28), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(KinoTheme.live.opacity(0.55), lineWidth: 1))
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Circle().fill(dot).frame(width: 8, height: 8)
                        Text(channel.name)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(KinoTheme.textPrimary)
                            .lineLimit(1)
                    }

                    if let now = nowProgram {
                        Text("NOW: \(now.title)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        HStack(spacing: 8) {
                            Text(now.timeRangeLabel)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(KinoTheme.textSecondary)
                            if let meta = now.metadataLine {
                                Text("· \(meta)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(KinoTheme.accentSoft)
                                    .lineLimit(1)
                            }
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.18))
                                Capsule()
                                    .fill(LinearGradient(colors: [dot, KinoTheme.accentSoft], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(8, geo.size.width * now.progressFraction))
                            }
                        }
                        .frame(height: 4)
                        .padding(.top, 2)

                        if let next = nextProgram {
                            Text("Next \(next.startTimeLabel) · \(next.title)")
                                .font(.system(size: 12))
                                .foregroundStyle(KinoTheme.textMuted)
                                .lineLimit(1)
                        }
                    } else {
                        Text("\(channel.group) · \(channel.category)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(KinoTheme.accentSoft)
                            .lineLimit(1)
                        Text(channel.tagline)
                            .font(.system(size: 13))
                            .foregroundStyle(KinoTheme.textSecondary)
                            .lineLimit(2)
                    }
                }
            }
            .padding(22)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.08), .clear, .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .allowsHitTesting(false)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), KinoTheme.border, Color.white.opacity(0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.1
                )
        )
    }

    private var monogramBadge: some View {
        Text(channel.monogram)
            .font(.system(size: 26, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
    }
}

private struct OfficialTvAppLink: Identifiable {
    let id: String
    let name: String
    let network: String
    let monogram: String
    let urlString: String
    let toneHex: [String]
}

private enum OfficialTvAppCatalog {
    static let links: [OfficialTvAppLink] = [
        OfficialTvAppLink(id: "vrt-1", name: "VRT 1", network: "VRT MAX", monogram: "1", urlString: "https://www.vrt.be/vrtmax/livestream/video/vrt1/", toneHex: ["#15252D", "#070C0F"]),
        OfficialTvAppLink(id: "vrt-canvas", name: "VRT Canvas", network: "VRT MAX", monogram: "C", urlString: "https://www.vrt.be/vrtmax/livestream/video/vrt-canvas/", toneHex: ["#1B263B", "#080C12"]),
        OfficialTvAppLink(id: "vrt-nws", name: "VRT NWS", network: "VRT MAX", monogram: "NWS", urlString: "https://www.vrt.be/vrtmax/livestream/video/vrtnws/", toneHex: ["#162738", "#070D14"]),
        OfficialTvAppLink(id: "vrt-sporza", name: "Sporza", network: "VRT MAX", monogram: "S", urlString: "https://www.vrt.be/vrtmax/livestream/video/sporza/", toneHex: ["#122419", "#090C10"]),
        OfficialTvAppLink(id: "ketnet", name: "Ketnet", network: "VRT MAX", monogram: "K", urlString: "https://www.vrt.be/vrtmax/livestream/video/ketnet/", toneHex: ["#241C2B", "#0A0B11"]),
        OfficialTvAppLink(id: "vtm", name: "VTM", network: "VTM GO", monogram: "VTM", urlString: "https://www.vtmgo.be/vtmgo/live-kijken/vtm", toneHex: ["#2D1614", "#0C0707"]),
        OfficialTvAppLink(id: "vtm2", name: "VTM 2", network: "VTM GO", monogram: "2", urlString: "https://www.vtmgo.be/vtmgo/live-kijken/vtm2", toneHex: ["#24182E", "#0A070F"]),
        OfficialTvAppLink(id: "vtm3", name: "VTM 3", network: "VTM GO", monogram: "3", urlString: "https://www.vtmgo.be/vtmgo/live-kijken/vtm3", toneHex: ["#1B2032", "#090B12"]),
        OfficialTvAppLink(id: "vtm4", name: "VTM 4", network: "VTM GO", monogram: "4", urlString: "https://www.vtmgo.be/vtmgo/live-kijken/vtm4", toneHex: ["#2A1E15", "#0C0907"]),
        OfficialTvAppLink(id: "vtm-gold", name: "VTM Gold", network: "VTM GO", monogram: "G", urlString: "https://www.vtmgo.be/vtmgo/live-kijken/vtm-gold", toneHex: ["#2C2312", "#0D0A06"]),
        OfficialTvAppLink(id: "play-live", name: "Play Live", network: "Play", monogram: "P", urlString: "https://www.play.tv/live-kijken/play", toneHex: ["#2A141A", "#0A0B10"]),
        OfficialTvAppLink(id: "play-fictie", name: "Play Fictie", network: "Play", monogram: "PF", urlString: "https://www.play.tv/live-kijken/play-fictie", toneHex: ["#261621", "#0A0B11"]),
        OfficialTvAppLink(id: "play-actie", name: "Play Actie", network: "Play", monogram: "PA", urlString: "https://www.play.tv/live-kijken/play-actie", toneHex: ["#2B1618", "#0B0B10"]),
        OfficialTvAppLink(id: "play-crime", name: "Play Crime", network: "Play", monogram: "PC", urlString: "https://www.play.tv/live-kijken/play-crime", toneHex: ["#191E2A", "#090B10"]),
        OfficialTvAppLink(id: "play-nostalgie", name: "Play Nostalgie", network: "Play", monogram: "PN", urlString: "https://www.play.tv/live-kijken/play-nostalgie", toneHex: ["#261B16", "#0B0B10"]),
        OfficialTvAppLink(id: "play-kerst", name: "Play Kerst", network: "Play", monogram: "PK", urlString: "https://www.play.tv/live-kijken/play-kerst", toneHex: ["#14241F", "#080C0E"]),
    ]
}

struct LiveTvView: View {
    @Environment(LibraryStore.self) private var library
    var pageStartToken: Int = 0
    let onPlayStream: (PlayableStream) -> Void
    var onOpenInBrowser: ((String) -> Void)? = nil

    private enum PageFocusTarget: Hashable {
        case start
        case tab(String)
    }
    @FocusState private var pageFocus: PageFocusTarget?

    @State private var selectedTab: String = "gids"
    @State private var selectedGroup: String = "All"
    @State private var guideChannels: [TvGuideChannel] = []
    @State private var availableDates: [String] = []
    @State private var selectedDate: String = ""
    @State private var guideError: String?
    @State private var appAlertMessage: String?
    @State private var guideQuery = ""
    @State private var hdOnlyGuide = false

    private let mainTabs: [(id: String, label: String)] = [
        ("gids", "TV Gids"),
        ("channels", "Live Channels"),
        ("apps", "Belgian Live")
    ]

    private var filteredGuideChannels: [TvGuideChannel] {
        let q = guideQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return guideChannels.filter { ch in
            if hdOnlyGuide && matchingDirectChannel(for: ch) == nil { return false }
            guard !q.isEmpty else { return true }
            if ch.name.lowercased().contains(q) || ch.network.lowercased().contains(q) { return true }
            return ch.programs.contains { $0.title.lowercased().contains(q) }
        }
    }

    private func networkAccent(for network: String) -> Color {
        Color(hex: tvNetworkAccentColor(for: network))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 36) {
                    headerSection
                        .id("page-top")
                        .padding(.horizontal, 68)
                        .padding(.top, 26)

                    // Starred favorites shelf
                    let favChannels = LiveTvCatalog.channels.filter { library.isFavoriteChannel($0.id) }
                    if !favChannels.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            KinoSectionHeader(title: "Favorites", badge: "\(favChannels.count)")
                                .padding(.horizontal, 68)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 26) {
                                    ForEach(favChannels) { channel in
                                        channelTileButton(channel)
                                    }
                                }
                                .padding(.horizontal, 68)
                                .padding(.vertical, 16)
                            }
                        }
                    }

                    if selectedTab == "gids" {
                        tvGidsTab
                    } else if selectedTab == "channels" {
                        liveChannelsTab
                    } else {
                        officialAppsTab
                    }

                    Spacer(minLength: 72)
                }
            }
            .background(KinoBackdropCanvas())
            .task {
                if guideChannels.isEmpty {
                    await loadGuide(date: nil)
                }
            }
            .defaultFocus($pageFocus, .start)
            .onChange(of: pageStartToken) { _, next in
                guard next > 0 else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo("page-top", anchor: .top)
                }
            }
            .alert("Channel Unavailable", isPresented: Binding(
                get: { appAlertMessage != nil },
                set: { if !$0 { appAlertMessage = nil } }
            )) {
                Button("OK", role: .cancel) { appAlertMessage = nil }
            } message: {
                Text(appAlertMessage ?? "")
            }
            }
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        KinoLiveDot()
                        Text("LIVE BROADCASTS")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .tracking(2.2)
                            .foregroundStyle(KinoTheme.accentSoft)
                    }
                    Text("TV & TV Gids")
                        .font(.system(size: 48, weight: .bold))
                        .foregroundStyle(KinoTheme.textPrimary)
                    Text("Belgian TV Gids schedules, direct HD channels, and in-app VRT MAX, VTM GO, and Play live streams.")
                        .font(.callout)
                        .foregroundStyle(KinoTheme.textSecondary)
                }

                Spacer()

                Button {
                    Task { await loadGuide(date: selectedDate.isEmpty ? nil : selectedDate) }
                } label: {
                    Label("Refresh Guide", systemImage: "arrow.clockwise")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }

            HStack(spacing: 8) {
                ForEach(mainTabs, id: \.id) { tab in
                    let isActive = selectedTab == tab.id
                    Button(tab.label) {
                        withAnimation(.easeOut(duration: 0.14)) {
                            selectedTab = tab.id
                        }
                    }
                    .buttonStyle(KinoSegmentButtonStyle(isActive: isActive))
                    .focused($pageFocus, equals: tab.id == "gids" ? .start : .tab(tab.id))
                }
            }
            .padding(7)
            .kinoPanel(cornerRadius: 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
    }

    // MARK: - TV Gids Tab

    private var tvGidsTab: some View {
        VStack(alignment: .leading, spacing: 36) {
            // Date Switcher
            if availableDates.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(availableDates, id: \.self) { dateKey in
                            Button(dateKey) {
                                selectedDate = dateKey
                                Task { await loadGuide(date: dateKey) }
                            }
                            .buttonStyle(KinoSegmentButtonStyle(isActive: selectedDate == dateKey))
                        }
                    }
                    .padding(.horizontal, 68)
                    .padding(.vertical, 6)
                }
                .focusSection()
            }

            // On Air Right Now
            if !onAirNow.isEmpty {
                VStack(alignment: .leading, spacing: 18) {
                    KinoSectionHeader(
                        title: "On Air Right Now",
                        badge: "\(onAirNow.count) live",
                        subtitle: selectedDate.isEmpty ? "Live Belgian broadcast schedule" : "Belgian TV schedule · \(selectedDate)"
                    )
                    .padding(.horizontal, 68)

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 28) {
                            ForEach(onAirNow, id: \.channel.id) { entry in
                                onAirCard(channel: entry.channel, program: entry.program)
                            }
                        }
                        .padding(.horizontal, 68)
                        .padding(.vertical, 16)
                    }
                }
            }

            // Full TV Gids Matrix with search & HD filter
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom, spacing: 20) {
                    KinoSectionHeader(
                        title: "Schedule",
                        badge: selectedDate.isEmpty ? "Today" : selectedDate,
                        subtitle: "Select a channel to watch live, or tap the bell to save a reminder"
                    )
                    Spacer()
                    TextField("Search channels or shows…", text: $guideQuery)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(maxWidth: 360)
                    Button {
                        hdOnlyGuide.toggle()
                    } label: {
                        Label("HD Only", systemImage: hdOnlyGuide ? "checkmark.circle.fill" : "sparkles.tv")
                    }
                    .buttonStyle(KinoSegmentButtonStyle(isActive: hdOnlyGuide))
                }
                .padding(.horizontal, 68)
                .focusSection()

                if let guideError {
                    Text(guideError)
                        .font(.callout)
                        .foregroundStyle(KinoTheme.gold)
                        .padding(.horizontal, 68)
                } else if guideChannels.isEmpty {
                    KinoSkeletonGrid(count: 4, minWidth: 680, cardHeight: 132)
                        .padding(.horizontal, 68)
                } else if filteredGuideChannels.isEmpty {
                    Text("No channels or shows match your filter.")
                        .foregroundStyle(KinoTheme.textMuted)
                        .padding(.horizontal, 68)
                        .padding(.vertical, 24)
                } else {
                    LazyVStack(spacing: 16) {
                        ForEach(filteredGuideChannels) { ch in
                            guideRow(ch)
                        }
                    }
                    .padding(.horizontal, 68)
                }
            }
        }
    }

    // MARK: - Live Channels Tab

    private var liveChannelsTab: some View {
        VStack(alignment: .leading, spacing: 36) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(["All"] + LiveTvCatalog.groups, id: \.self) { group in
                        Button(group) {
                            selectedGroup = group
                        }
                        .buttonStyle(KinoSegmentButtonStyle(isActive: selectedGroup == group))
                    }
                }
                .padding(.horizontal, 68)
                .padding(.vertical, 6)
            }

            let activeGroups = selectedGroup == "All"
                ? LiveTvCatalog.groups
                : LiveTvCatalog.groups.filter { $0 == selectedGroup }

            ForEach(activeGroups, id: \.self) { group in
                let channels = LiveTvCatalog.channels.filter { $0.group == group }
                VStack(alignment: .leading, spacing: 18) {
                    KinoSectionHeader(title: group, badge: "\(channels.count) HD")
                        .padding(.horizontal, 68)

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 28) {
                            ForEach(channels) { channel in
                                VStack(spacing: 10) {
                                    channelTileButton(channel)
                                    Button {
                                        library.toggleFavoriteChannel(channel.id)
                                    } label: {
                                        Label(
                                            library.isFavoriteChannel(channel.id) ? "Starred" : "Favorite",
                                            systemImage: library.isFavoriteChannel(channel.id) ? "star.fill" : "star"
                                        )
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(library.isFavoriteChannel(channel.id) ? KinoTheme.gold : KinoTheme.textSecondary)
                                    }
                                    .buttonStyle(KinoPlainFocusStyle(cornerRadius: 999))
                                }
                            }
                        }
                        .padding(.horizontal, 68)
                        .padding(.vertical, 20)
                    }
                }
            }
        }
    }

    // MARK: - Official Apps Tab

    private var officialAppsTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            KinoSectionHeader(
                title: "Belgian Live Channels",
                badge: "In-App",
                subtitle: "Plays directly inside Kino Theater — no official app required"
            )
            .padding(.horizontal, 68)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 290, maximum: 350), spacing: 28)],
                spacing: 28
            ) {
                ForEach(OfficialTvAppCatalog.links) { appLink in
                    officialAppCard(appLink)
                }
            }
            .padding(.horizontal, 68)
        }
    }

    // MARK: - Card Builders

    private func channelTileButton(_ channel: LiveTvChannel) -> some View {
        let matched = matchTvGuideChannel(id: channel.id, name: channel.name, in: guideChannels)
        let nowTitle = matched?.programs.first(where: \.isLiveNow)?.title
        let queue = LiveTvCatalog.channels.map {
            LiveZapChannel(
                id: $0.id,
                title: $0.name,
                subtitle: "\($0.group) · \($0.category)",
                urlString: $0.streamUrl
            )
        }
        let idx = LiveTvCatalog.channels.firstIndex(where: { $0.id == channel.id }) ?? 0

        return Button {
            library.recordTvWatch(
                id: channel.id,
                name: channel.name,
                subtitle: nowTitle ?? "\(channel.group) · \(channel.category)",
                monogram: channel.monogram,
                toneHex: channel.toneHex,
                streamUrl: channel.streamUrl
            )
            if let stream = PlayableStream(
                id: channel.id,
                title: channel.name,
                subtitle: nowTitle ?? "\(channel.group) · \(channel.category)",
                urlString: channel.streamUrl,
                isLive: true,
                channelQueue: queue,
                channelIndex: idx
            ) {
                onPlayStream(stream)
            }
        } label: {
            LiveChannelBroadcastTile(
                channel: channel,
                serverURL: library.serverURL,
                isFavorite: library.isFavoriteChannel(channel.id),
                guideChannel: matched
            )
        }
        .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.05))
        .contextMenu {
            Button(library.isFavoriteChannel(channel.id) ? "Remove from Favorites" : "Add to Favorites") {
                library.toggleFavoriteChannel(channel.id)
            }
        }
    }

    private var onAirNow: [(channel: TvGuideChannel, program: TvGuideProgram)] {
        guideChannels.compactMap { ch in
            guard let prog = ch.programs.first(where: \.isLiveNow) else { return nil }
            return (ch, prog)
        }
    }

    private func onAirCard(channel: TvGuideChannel, program: TvGuideProgram) -> some View {
        let dot = networkAccent(for: channel.network)
        let direct = matchingDirectChannel(for: channel)
        let nextProg = channel.programs.first { $0.startMs > Date().timeIntervalSince1970 * 1000 }
        return Button {
            tuneGuideChannel(channel, programTitle: program.title)
        } label: {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Circle().fill(dot).frame(width: 9, height: 9)
                        Text(channel.name)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    Text(direct != nil ? "HD Live" : "Live TV")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(direct != nil ? KinoTheme.emerald : KinoTheme.accentSoft)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    Spacer()
                    HStack(spacing: 6) {
                        KinoLiveDot()
                        Text("ON AIR")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                }

                Text(program.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(KinoTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text(program.timeRangeLabel)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(KinoTheme.textSecondary)
                    if let meta = program.metadataLine {
                        Text("· \(meta)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(KinoTheme.accentSoft)
                            .lineLimit(1)
                    }
                }

                if let desc = program.cleanDescription {
                    Text(desc)
                        .font(.system(size: 13))
                        .foregroundStyle(KinoTheme.textMuted)
                        .lineLimit(2)
                } else {
                    Spacer(minLength: 4)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(LinearGradient(colors: [dot, KinoTheme.accentSoft], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(8, geo.size.width * program.progressFraction))
                    }
                }
                .frame(height: 5)

                if let next = nextProg {
                    Text("Next \(next.startTimeLabel) · \(next.title)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(KinoTheme.textMuted)
                        .lineLimit(1)
                }
            }
            .padding(22)
            .frame(width: 430, height: 242, alignment: .leading)
            .kinoPanel(cornerRadius: 20)
        }
        .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.04))
    }

    private func officialAppCard(_ link: OfficialTvAppLink) -> some View {
        let matched = matchTvGuideChannel(id: link.id, name: link.name, in: guideChannels)
        let nowProg = matched?.programs.first(where: \.isLiveNow)
        let nextProg = matched?.programs.first { $0.startMs > Date().timeIntervalSince1970 * 1000 }
        let dot = networkAccent(for: link.network)

        return Button {
            library.recordTvWatch(
                id: link.id,
                name: link.name,
                subtitle: nowProg?.title ?? "\(link.network) · In-App Live",
                monogram: link.monogram,
                toneHex: link.toneHex,
                officialUrl: link.urlString
            )
            playInAppOrFallback(urlString: link.urlString, appName: link.network)
        } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: link.toneHex.map { Color(hex: $0) },
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(link.monogram)
                            .font(.system(size: 24, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Spacer()
                        HStack(spacing: 6) {
                            KinoLiveDot()
                            Text(nowProg != nil ? "ON AIR" : "LIVE")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.50), in: Capsule())
                    }

                    Spacer(minLength: 6)

                    HStack(spacing: 7) {
                        Circle().fill(dot).frame(width: 8, height: 8)
                        Text(link.name)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(KinoTheme.textPrimary)
                            .lineLimit(1)
                    }

                    if let now = nowProg {
                        Text(now.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text(now.timeRangeLabel)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(KinoTheme.textSecondary)
                            if let cat = now.primaryCategory {
                                Text("· \(cat)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(KinoTheme.accentSoft)
                                    .lineLimit(1)
                            }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.18))
                                Capsule()
                                    .fill(LinearGradient(colors: [dot, KinoTheme.accentSoft], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(8, geo.size.width * now.progressFraction))
                            }
                        }
                        .frame(height: 4)
                        if let next = nextProg {
                            Text("Next \(next.startTimeLabel) · \(next.title)")
                                .font(.system(size: 12))
                                .foregroundStyle(KinoTheme.textMuted)
                                .lineLimit(1)
                        }
                    } else {
                        Text("\(link.network) · Plays in Kino")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(KinoTheme.accentSoft)
                            .lineLimit(1)
                    }
                }
                .padding(22)
            }
            .frame(height: 224)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KinoTheme.border, lineWidth: 1))
        }
        .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.04))
    }

    private func guideRow(_ channel: TvGuideChannel) -> some View {
        let nowProgram = channel.programs.first(where: \.isLiveNow)
        let upcoming = channel.programs.filter { $0.startMs > Date().timeIntervalSince1970 * 1000 }.prefix(3)
        let direct = matchingDirectChannel(for: channel)
        let dot = networkAccent(for: channel.network)

        return HStack(spacing: 16) {
            Button {
                tuneGuideChannel(channel, programTitle: nowProgram?.title)
            } label: {
                HStack(alignment: .center, spacing: 30) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Circle().fill(dot).frame(width: 9, height: 9)
                            Text(channel.name)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(KinoTheme.textPrimary)
                                .lineLimit(1)
                        }
                        Text(direct != nil ? "\(channel.network) · HD Live" : "\(channel.network) · Live TV")
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                            .foregroundStyle(direct != nil ? KinoTheme.emerald : KinoTheme.accentSoft)
                    }
                    .frame(width: 260, alignment: .leading)

                    VStack(alignment: .leading, spacing: 8) {
                        if let now = nowProgram {
                            HStack(spacing: 10) {
                                Text("NOW")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(KinoTheme.live, in: Capsule())
                                Text(now.title)
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(KinoTheme.textPrimary)
                                    .lineLimit(1)
                                if let meta = now.metadataLine {
                                    Text(meta)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(KinoTheme.accentSoft)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3)
                                        .background(Color.white.opacity(0.07), in: Capsule())
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(now.timeRangeLabel)
                                    .font(.system(size: 15, design: .monospaced))
                                    .foregroundStyle(KinoTheme.textSecondary)
                            }

                            if let desc = now.cleanDescription {
                                Text(desc)
                                    .font(.system(size: 14))
                                    .foregroundStyle(KinoTheme.textSecondary)
                                    .lineLimit(2)
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.10))
                                    Capsule()
                                        .fill(LinearGradient(colors: [dot, KinoTheme.accentSoft], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(8, geo.size.width * now.progressFraction))
                                }
                            }
                            .frame(height: 5)
                        } else {
                            Text("No live program right now")
                                .font(.callout)
                                .foregroundStyle(KinoTheme.textMuted)
                        }

                        if !upcoming.isEmpty {
                            HStack(spacing: 24) {
                                ForEach(Array(upcoming)) { prog in
                                    HStack(spacing: 8) {
                                        Text(prog.startTimeLabel)
                                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(KinoTheme.accentSoft)
                                        Text(prog.title)
                                            .font(.system(size: 15))
                                            .foregroundStyle(KinoTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(direct != nil ? KinoTheme.emerald : KinoTheme.accentSoft)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                .kinoPanel(cornerRadius: 18)
            }
            .buttonStyle(KinoFocusCardStyle(cornerRadius: 18, scale: 1.02))

            if let nextProg = upcoming.first {
                let remId = "\(channel.id):\(nextProg.id)"
                let saved = library.hasReminder(remId)
                Button {
                    library.toggleReminder(TvReminder(
                        id: remId,
                        channelName: channel.name,
                        network: channel.network,
                        title: nextProg.title,
                        startMs: nextProg.startMs,
                        timeRangeLabel: nextProg.timeRangeLabel,
                        liveUrl: channel.liveUrl
                    ))
                } label: {
                    Image(systemName: saved ? "bell.fill" : "bell")
                        .foregroundStyle(saved ? KinoTheme.gold : KinoTheme.textSecondary)
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }
        }
    }

    private func tuneGuideChannel(_ channel: TvGuideChannel, programTitle: String?) {
        let direct = matchingDirectChannel(for: channel)
        let inAppURL = normalizeInAppLiveURL(channel.liveUrl, channelName: channel.name)
        library.recordTvWatch(
            id: direct?.id ?? channel.id,
            name: channel.name,
            subtitle: programTitle ?? channel.network,
            monogram: channel.monogram,
            toneHex: channel.tone,
            streamUrl: direct?.streamUrl,
            officialUrl: inAppURL
        )

        let candidates = StreamAnalyser.candidates(
            directURL: direct?.streamUrl,
            fallbackURL: inAppURL.isEmpty ? nil : inAppURL,
            name: channel.name
        )
        guard !candidates.isEmpty else { return }

        library.streamAnalyser.launchFastest(
            title: channel.name,
            subtitle: "Checking live broadcast sources…",
            candidates: candidates,
            cacheKey: "tv:\(direct?.id ?? channel.id)"
        ) { winner, ordered in
            if winner.isDirectVideo,
               let stream = PlayableStream(
                id: direct?.id ?? channel.id,
                title: direct?.name ?? channel.name,
                subtitle: programTitle ?? channel.network,
                urlString: winner.urlString,
                isLive: true,
                fallbackURLs: ordered.filter { $0.isDirectVideo && $0.urlString != winner.urlString }.map(\.urlString)
               ) {
                onPlayStream(stream)
            } else {
                library.activeTheaterSession = TheaterSession(
                    primaryURL: winner.urlString,
                    alternateURL: ordered.dropFirst().first?.urlString,
                    title: channel.name,
                    subtitle: programTitle ?? channel.network,
                    mediaItem: nil,
                    season: 1,
                    episode: 1,
                    episodeTitle: nil,
                    durationSeconds: 0,
                    isBackupActive: winner.isBackup,
                    candidates: ordered,
                    activeCandidateIndex: 0
                )
                playInAppOrFallback(urlString: winner.urlString, appName: channel.network)
            }
        }
    }

    private func matchingDirectChannel(for guideChannel: TvGuideChannel) -> LiveTvChannel? {
        LiveTvCatalog.channels.first { direct in
            matchTvGuideChannel(id: direct.id, name: direct.name, in: [guideChannel]) != nil
        }
    }

    /// Rewrites universal app-launch links into real web live-stream URLs so channels stay inside Kino.
    private func normalizeInAppLiveURL(_ raw: String, channelName: String = "") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var rewritten = trimmed.replacingOccurrences(of: "https://link.vtmgo.be/", with: "https://www.vtmgo.be/")
        rewritten = rewritten.replacingOccurrences(of: "http://link.vtmgo.be/", with: "https://www.vtmgo.be/")
        rewritten = rewritten.replacingOccurrences(of: "/livestream/video/canvas/", with: "/livestream/video/vrt-canvas/")
        rewritten = rewritten.replacingOccurrences(of: "https://www.goplay.be/live-kijken/play-4", with: "https://www.play.tv/live-kijken/play")
        rewritten = rewritten.replacingOccurrences(of: "https://www.goplay.be/live-kijken/play-5", with: "https://www.play.tv/live-kijken/play-fictie")
        rewritten = rewritten.replacingOccurrences(of: "https://www.goplay.be/live-kijken/play-6", with: "https://www.play.tv/live-kijken/play-actie")
        rewritten = rewritten.replacingOccurrences(of: "https://www.goplay.be/live-kijken/play-7", with: "https://www.play.tv/live-kijken/play-crime")
        if rewritten.isEmpty {
            let key = channelName.lowercased()
            if let match = OfficialTvAppCatalog.links.first(where: { key.contains($0.name.lowercased()) }) {
                return match.urlString
            }
        }
        return rewritten
    }

    private func playInAppOrFallback(urlString: String, appName: String) {
        let targetURL = normalizeInAppLiveURL(urlString)
        guard let url = URL(string: targetURL),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            appAlertMessage = "No playable stream URL found for \(appName)."
            return
        }
        if let onOpenInBrowser {
            onOpenInBrowser(targetURL)
            return
        }
        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { opened in
            if !opened {
                DispatchQueue.main.async {
                    appAlertMessage = "Could not open \(appName) directly."
                }
            }
        }
    }

    @MainActor
    private func loadGuide(date: String?) async {
        guideError = nil
        do {
            let response = try await library.api.fetchTvGuide(base: library.serverURL, date: date)
            guideChannels = response.channels
            availableDates = response.availableDates
            selectedDate = response.selectedDate
        } catch {
            guideError = error.localizedDescription
        }
    }
}
