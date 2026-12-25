import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var state: TvBrowserState
    @EnvironmentObject private var externalDisplay: ExternalDisplayManager

    var body: some View {
        ZStack {
            Color(red: 5 / 255, green: 6 / 255, blue: 9 / 255)
                .ignoresSafeArea()

            BridgeWebView()
                .ignoresSafeArea()

            if state.isOverlayOpen {
                TvOverlayContainer()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(!externalDisplay.isExternalConnected)
                    .zIndex(20)
            }

            if externalDisplay.isExternalConnected {
                AirPlayRemoteOverlay()
                    .transition(.opacity)
                    .zIndex(30)
            }

            if !externalDisplay.isExternalConnected && state.mainIsLoading && state.mainLoadError == nil {
                VStack(spacing: 16) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.25)
                    Text("Loading Kino…")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                    Button("Server URL") {
                        state.showSettings = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.1), in: Capsule())
                }
            }

            if let loadError = state.mainLoadError {
                offlineBanner(message: loadError)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.88), value: state.isOverlayOpen)
        .sheet(isPresented: $state.showSettings) {
            ServerSettingsSheet()
                .environmentObject(state)
        }
    }

    private func offlineBanner(message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
            Text("Can’t Reach Kino")
                .font(.title3.bold())
                .foregroundStyle(.white)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            HStack(spacing: 12) {
                Button("Retry") {
                    state.mainLoadError = nil
                    state.mainReloadNonce += 1
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)

                Button("Server URL") {
                    state.showSettings = true
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
        }
        .padding(28)
        .background(Color(red: 14 / 255, green: 17 / 255, blue: 26 / 255).opacity(0.96), in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.12), lineWidth: 1))
        .padding(24)
    }
}

private struct TvOverlayContainer: View {
    @EnvironmentObject private var state: TvBrowserState
    @State private var showControlsBar = true

    var body: some View {
        VStack(spacing: 0) {
            if showControlsBar {
                overlayToolbar
            }

            if state.overlayIsLoading && state.overlayProgress > 0 && state.overlayProgress < 1 {
                ProgressView(value: state.overlayProgress)
                    .progressViewStyle(.linear)
                    .tint(.white)
                    .frame(height: 2)
            }

            ZStack(alignment: .topTrailing) {
                TvOverlayWebView()
                    .ignoresSafeArea(edges: showControlsBar ? .bottom : .all)

                if !showControlsBar {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControlsBar = true
                        }
                    } label: {
                        Image(systemName: "chevron.down.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white.opacity(0.85), .black.opacity(0.55))
                    }
                    .padding(12)
                    .accessibilityLabel("Show controls")
                }

                if let error = state.overlayError {
                    VStack(spacing: 12) {
                        Text("Could not load broadcaster page")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                        Button("Try Again") {
                            state.overlayError = nil
                            state.overlayReloadNonce += 1
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white)
                        .foregroundStyle(.black)
                    }
                    .padding(22)
                    .background(Color(red: 14 / 255, green: 17 / 255, blue: 26 / 255).opacity(0.95), in: RoundedRectangle(cornerRadius: 20))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.75))
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
    }

    private var overlayToolbar: some View {
        HStack(spacing: 10) {
            Button {
                state.closeOverlay()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                    Text("Kino")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.14), in: Capsule())
            }

            HStack(spacing: 4) {
                Button {
                    state.overlayBackNonce += 1
                } label: {
                    Image(systemName: "chevron.backward")
                        .frame(width: 28, height: 28)
                }
                .disabled(!state.overlayCanGoBack)
                .opacity(state.overlayCanGoBack ? 1 : 0.35)

                Button {
                    state.overlayForwardNonce += 1
                } label: {
                    Image(systemName: "chevron.forward")
                        .frame(width: 28, height: 28)
                }
                .disabled(!state.overlayCanGoForward)
                .opacity(state.overlayCanGoForward ? 1 : 0.35)
            }
            .foregroundStyle(.white)

            Text(state.overlayTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let promptNet = state.promptSaveNetwork {
                Button {
                    state.showSettings = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Save \(promptNet.uppercased())")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white, in: Capsule())
                }
            } else if let hint = state.authStatusHint {
                Text(hint)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.14), in: Capsule())
            }

            Menu {
                Button {
                    state.toggleDesktopUAForCurrentHost()
                } label: {
                    Label(
                        state.useDesktopUAForCurrentHost ? "Request Mobile Website" : "Request Desktop Website",
                        systemImage: state.useDesktopUAForCurrentHost ? "iphone" : "desktopcomputer"
                    )
                }

                Button {
                    state.overlayReloadNonce += 1
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showControlsBar = false
                    }
                } label: {
                    Label("Hide Top Bar", systemImage: "arrow.up.left.and.arrow.down.right")
                }

                if let url = state.overlayURL {
                    Divider()
                    Link(destination: url) {
                        Label("Open in Safari", systemImage: "safari")
                    }
                }

                Button {
                    state.autoFillEnabled.toggle()
                } label: {
                    Label(
                        state.autoFillEnabled ? "Auto-Fill Logins: On" : "Auto-Fill Logins: Off",
                        systemImage: state.autoFillEnabled ? "key.fill" : "key"
                    )
                }

                Divider()
                Button {
                    state.showSettings = true
                } label: {
                    Label("Server URL & Logins", systemImage: "gearshape")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Browser options")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(red: 8 / 255, green: 10 / 255, blue: 15 / 255))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 0.5)
        }
    }
}

private struct AirPlayRemoteOverlay: View {
    @EnvironmentObject private var state: TvBrowserState
    @EnvironmentObject private var externalDisplay: ExternalDisplayManager

    @Namespace private var navIndicatorNamespace
    @State private var isTouching: Bool = false
    @State private var touchLocation: CGPoint = .zero
    @State private var dragAnchor: CGPoint?
    @State private var didEmitSwipe: Bool = false
    @State private var activeDirection: String?
    @State private var rippleScale: CGFloat = 0.4
    @State private var rippleOpacity: Double = 0.0
    @State private var rippleLocation: CGPoint = .zero
    @State private var lightHaptic = UIImpactFeedbackGenerator(style: .light)
    @State private var mediumHaptic = UIImpactFeedbackGenerator(style: .medium)

    private let swipeStepThreshold: CGFloat = 46
    private let flickThreshold: CGFloat = 56
    private let tapMaxDistance: CGFloat = 18

    private let topNavItems: [(id: String, label: String)] = [
        ("home", "Home"),
        ("movies-tv", "Movies & TV"),
        ("sports", "Sports"),
        ("tv", "TV"),
        ("mylist", "My List"),
    ]

    private func trigger(_ command: String, strong: Bool = false) {
        if strong {
            mediumHaptic.impactOccurred()
        } else {
            lightHaptic.impactOccurred()
        }
        externalDisplay.sendRemoteCommand(command)
    }

    private func navigate(_ target: String) {
        lightHaptic.impactOccurred()
        externalDisplay.navigateTopBar(target)
    }

    private func pulseDirection(_ dir: String) {
        withAnimation(.easeOut(duration: 0.11)) {
            activeDirection = dir
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(.easeOut(duration: 0.30)) {
                if activeDirection == dir {
                    activeDirection = nil
                }
            }
        }
    }

    private func pulseTap(at location: CGPoint) {
        rippleLocation = location
        rippleScale = 0.32
        rippleOpacity = 0.85
        withAnimation(.easeOut(duration: 0.40)) {
            rippleScale = 1.7
            rippleOpacity = 0.0
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            // Live AirPlay connection indicator
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.32))
                        .frame(width: 12, height: 12)
                    Circle()
                        .fill(Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255))
                        .frame(width: 6, height: 6)
                }
                Text(
                    externalDisplay.externalResolutionLabel.isEmpty
                        ? "AirPlay HD"
                        : externalDisplay.externalResolutionLabel
                )
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.06), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.11), lineWidth: 1))

            Spacer()

            // Matching right-side TopBar quick actions: Mail · Search · Mirror · Settings
            HStack(spacing: 7) {
                headerIconButton(icon: "envelope", label: "Mail") {
                    navigate("mail")
                }

                headerIconButton(
                    icon: "magnifyingglass",
                    label: "Search",
                    tint: Color(red: 165 / 255, green: 180 / 255, blue: 252 / 255),
                    accentBorder: true
                ) {
                    navigate("search")
                }

                headerIconButton(icon: "rectangle.on.rectangle", label: "Mirror Screen") {
                    lightHaptic.impactOccurred()
                    externalDisplay.tvModeEnabled.toggle()
                }

                headerIconButton(icon: "gearshape", label: "Settings") {
                    lightHaptic.impactOccurred()
                    state.showSettings = true
                }
            }
        }
    }

    private func headerIconButton(
        icon: String,
        label: String,
        tint: Color = .white,
        accentBorder: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(tint.opacity(0.92))
                .frame(width: 34, height: 34)
                .background(
                    accentBorder
                        ? Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255).opacity(0.18)
                        : Color.white.opacity(0.07),
                    in: Circle()
                )
                .overlay(
                    Circle()
                        .stroke(
                            accentBorder
                                ? Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255).opacity(0.45)
                                : Color.white.opacity(0.11),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Exact mirror of the web app's TopBar floating segmented navigation pill.
    private var topNavigationBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(topNavItems, id: \.id) { item in
                    navTabButton(item: item)
                }
            }
            .padding(4)
        }
        .background(Color(red: 11 / 255, green: 14 / 255, blue: 22 / 255).opacity(0.92), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func navTabButton(item: (id: String, label: String)) -> some View {
        let isSelected = !state.isOverlayOpen && state.activeSection == item.id
        let textColor: Color = isSelected
            ? Color(red: 5 / 255, green: 6 / 255, blue: 9 / 255)
            : Color.white.opacity(0.76)
        let activeFill = LinearGradient(
            colors: [Color.white, Color(red: 231 / 255, green: 236 / 255, blue: 248 / 255)],
            startPoint: .top,
            endPoint: .bottom
        )

        return Button {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                state.activeSection = item.id
            }
            navigate(item.id)
        } label: {
            Text(item.label)
                .font(.system(size: 12.5, weight: isSelected ? .bold : .medium))
                .foregroundStyle(textColor)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(activeFill)
                            .shadow(color: Color.white.opacity(0.18), radius: 8, y: 2)
                            .matchedGeometryEffect(id: "remoteNavPill", in: navIndicatorNamespace)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    /// Shows exactly what item or channel is currently focused on the TV.
    private var selectionReadout: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255))
                .frame(width: 7, height: 7)
                .shadow(color: Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255).opacity(0.9), radius: 5)

            Text(state.isOverlayOpen ? "WATCHING" : "SELECTED")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(Color(red: 165 / 255, green: 180 / 255, blue: 252 / 255).opacity(0.92))

            Text(
                state.isOverlayOpen
                    ? state.overlayTitle
                    : (state.focusedLabel.isEmpty ? "Swipe to select" : state.focusedLabel)
            )
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(
                (state.isOverlayOpen || !state.focusedLabel.isEmpty)
                    ? Color.white
                    : Color.white.opacity(0.55)
            )
            .lineLimit(1)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.16), value: state.focusedLabel)

            Spacer(minLength: 0)

            if state.isOverlayOpen {
                Button {
                    lightHaptic.impactOccurred()
                    state.closeOverlay()
                } label: {
                    Text("Back to Kino")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(red: 14 / 255, green: 17 / 255, blue: 28 / 255).opacity(0.90), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255).opacity(0.32),
                            Color.white.opacity(0.08),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1
                )
        )
    }

    private var trackpadSurface: some View {
        GeometryReader { geo in
            let size = geo.size
            let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)

            ZStack {
                // Machined obsidian glass slab
                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 25 / 255, green: 29 / 255, blue: 42 / 255),
                                Color(red: 14 / 255, green: 16 / 255, blue: 24 / 255),
                                Color(red: 10 / 255, green: 12 / 255, blue: 18 / 255),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Subtle machined micro dot-grid texture
                Canvas { context, canvasSize in
                    let spacing: CGFloat = 22
                    let cols = Int(canvasSize.width / spacing)
                    let rows = Int(canvasSize.height / spacing)
                    guard cols > 0, rows > 0 else { return }
                    let xOffset = (canvasSize.width - CGFloat(cols - 1) * spacing) / 2
                    let yOffset = (canvasSize.height - CGFloat(rows - 1) * spacing) / 2
                    for r in 0..<rows {
                        for c in 0..<cols {
                            let pt = CGPoint(
                                x: xOffset + CGFloat(c) * spacing,
                                y: yOffset + CGFloat(r) * spacing
                            )
                            let rect = CGRect(x: pt.x - 1, y: pt.y - 1, width: 2, height: 2)
                            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.045)))
                        }
                    }
                }
                .clipShape(shape)
                .allowsHitTesting(false)

                // Soft indigo-white radial sensor light under the thumb
                if isTouching {
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.24),
                            Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255).opacity(0.20),
                            Color.clear,
                        ],
                        center: UnitPoint(
                            x: max(0, min(1, touchLocation.x / max(1, size.width))),
                            y: max(0, min(1, touchLocation.y / max(1, size.height)))
                        ),
                        startRadius: 6,
                        endRadius: 150
                    )
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }

                // Crisp edge beam on swipe (directional feedback with zero arrows)
                if let dir = activeDirection {
                    edgeHighlight(for: dir)
                        .clipShape(shape)
                        .allowsHitTesting(false)
                }

                // Expanding ripple ring from exact tap point
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.9), Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255).opacity(0.6)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 2.2
                    )
                    .frame(width: 82, height: 82)
                    .scaleEffect(rippleScale)
                    .opacity(rippleOpacity)
                    .position(
                        x: rippleLocation.x > 0 ? rippleLocation.x : size.width / 2,
                        y: rippleLocation.y > 0 ? rippleLocation.y : size.height / 2
                    )
                    .allowsHitTesting(false)

                // Minimal centered anodized jewel dot
                ZStack {
                    Circle()
                        .fill(Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255).opacity(isTouching ? 0.35 : 0.14))
                        .frame(width: isTouching ? 22 : 16, height: isTouching ? 22 : 16)
                    Circle()
                        .fill(Color.white.opacity(isTouching ? 0.85 : 0.28))
                        .frame(width: isTouching ? 7 : 5, height: isTouching ? 7 : 5)
                }
                .animation(.easeOut(duration: 0.16), value: isTouching)
                .allowsHitTesting(false)

                // Whisper-subtle instruction when idle
                VStack {
                    Spacer()
                    Text("Swipe to move  ·  Tap to open")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(isTouching ? 0.0 : 0.34))
                        .padding(.bottom, 18)
                        .animation(.easeOut(duration: 0.18), value: isTouching)
                }
                .allowsHitTesting(false)

                // Outer specular bezel
                shape
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isTouching ? 0.42 : 0.24),
                                Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255).opacity(isTouching ? 0.30 : 0.10),
                                Color.white.opacity(0.08),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.25
                    )
            }
            .shadow(color: .black.opacity(0.65), radius: 26, y: 14)
            .shadow(
                color: Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255).opacity(isTouching ? 0.16 : 0.05),
                radius: 28,
                y: 6
            )
            .contentShape(shape)
            .scaleEffect(isTouching ? 0.990 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.80), value: isTouching)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if !isTouching {
                            lightHaptic.prepare()
                            mediumHaptic.prepare()
                            isTouching = true
                            dragAnchor = value.startLocation
                            didEmitSwipe = false
                        }
                        touchLocation = value.location

                        let anchor = dragAnchor ?? value.startLocation
                        let dx = value.location.x - anchor.x
                        let dy = value.location.y - anchor.y
                        let absX = abs(dx)
                        let absY = abs(dy)

                        if max(absX, absY) >= swipeStepThreshold {
                            let dir: String
                            if absX >= absY {
                                dir = dx > 0 ? "right" : "left"
                            } else {
                                dir = dy > 0 ? "down" : "up"
                            }
                            trigger(dir, strong: false)
                            pulseDirection(dir)
                            didEmitSwipe = true
                            dragAnchor = value.location
                        }
                    }
                    .onEnded { value in
                        let totalDx = value.translation.width
                        let totalDy = value.translation.height
                        let totalDist = hypot(totalDx, totalDy)

                        if !didEmitSwipe {
                            let predDx = value.predictedEndTranslation.width
                            let predDy = value.predictedEndTranslation.height
                            let predDist = hypot(predDx, predDy)

                            if totalDist <= tapMaxDistance && predDist < flickThreshold {
                                trigger("select", strong: true)
                                pulseTap(at: value.location)
                            } else if max(abs(predDx), abs(predDy)) >= flickThreshold {
                                let dir: String
                                if abs(predDx) >= abs(predDy) {
                                    dir = predDx > 0 ? "right" : "left"
                                } else {
                                    dir = predDy > 0 ? "down" : "up"
                                }
                                trigger(dir, strong: false)
                                pulseDirection(dir)
                            }
                        }

                        isTouching = false
                        dragAnchor = nil
                        didEmitSwipe = false
                    }
            )
        }
    }

    @ViewBuilder
    private func edgeHighlight(for direction: String) -> some View {
        let primary = Color(red: 165 / 255, green: 180 / 255, blue: 252 / 255).opacity(0.38)
        let soft = Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255).opacity(0.10)
        switch direction {
        case "up":
            LinearGradient(colors: [primary, soft, .clear], startPoint: .top, endPoint: .center)
        case "down":
            LinearGradient(colors: [primary, soft, .clear], startPoint: .bottom, endPoint: .center)
        case "left":
            LinearGradient(colors: [primary, soft, .clear], startPoint: .leading, endPoint: .center)
        default:
            LinearGradient(colors: [primary, soft, .clear], startPoint: .trailing, endPoint: .center)
        }
    }

    private func deckButton(
        icon: String,
        label: String,
        size: CGFloat = 56,
        isActive: Bool = false,
        prominent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let topColor: Color = prominent
            ? Color.white
            : (isActive ? Color.white : Color.white.opacity(0.11))
        let bottomColor: Color = prominent
            ? Color(red: 229 / 255, green: 234 / 255, blue: 248 / 255)
            : (isActive ? Color(red: 226 / 255, green: 232 / 255, blue: 244 / 255) : Color.white.opacity(0.05))
        let fillGradient = LinearGradient(
            colors: [topColor, bottomColor],
            startPoint: .top,
            endPoint: .bottom
        )
        let strokeColor: Color = Color.white.opacity(prominent || isActive ? 0.55 : 0.14)
        let iconColor: Color = (prominent || isActive)
            ? Color(red: 5 / 255, green: 6 / 255, blue: 9 / 255)
            : Color.white.opacity(0.95)
        let shadowColor: Color = prominent ? Color.white.opacity(0.22) : Color.black.opacity(0.35)

        return Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    if prominent {
                        Circle()
                            .fill(Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255).opacity(0.24))
                            .frame(width: size + 12, height: size + 12)
                    }

                    Circle()
                        .fill(fillGradient)
                        .frame(width: size, height: size)
                        .overlay(Circle().stroke(strokeColor, lineWidth: 1))
                        .shadow(color: shadowColor, radius: prominent ? 16 : 8, y: 4)

                    Image(systemName: icon)
                        .font(.system(size: prominent ? 23 : 18.5, weight: .semibold))
                        .foregroundStyle(iconColor)
                }

                Text(label)
                    .font(.system(size: 10.5, weight: isActive || prominent ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(isActive || prominent ? 0.94 : 0.62))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    var body: some View {
        ZStack {
            // Flagship obsidian backdrop with restrained radial cinema indigo glow
            LinearGradient(
                colors: [
                    Color(red: 8 / 255, green: 10 / 255, blue: 17 / 255),
                    Color(red: 4 / 255, green: 5 / 255, blue: 8 / 255),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [
                    Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255).opacity(0.18),
                    Color.clear,
                ],
                center: .init(x: 0.5, y: 0.44),
                startRadius: 30,
                endRadius: 310
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 13) {
                headerBar

                topNavigationBar

                selectionReadout

                // Precision arrowless swipe trackpad
                trackpadSurface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(minHeight: 220, maxHeight: 370)

                // Sculpted obsidian control deck
                VStack(spacing: 14) {
                    HStack(spacing: 0) {
                        Spacer()
                        deckButton(icon: "chevron.backward", label: "Back", size: 58) {
                            if state.isOverlayOpen {
                                lightHaptic.impactOccurred()
                                if state.overlayCanGoBack {
                                    state.overlayBackNonce += 1
                                } else {
                                    state.closeOverlay()
                                }
                            } else {
                                trigger("back", strong: false)
                            }
                        }
                        Spacer()
                        deckButton(icon: "playpause.fill", label: "Play", size: 70, prominent: true) {
                            trigger("playPause", strong: true)
                        }
                        Spacer()
                        deckButton(icon: "house.fill", label: "Home", size: 58) {
                            if state.isOverlayOpen {
                                lightHaptic.impactOccurred()
                                state.closeOverlay()
                            } else {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                                    state.activeSection = "home"
                                }
                                trigger("home", strong: false)
                            }
                        }
                        Spacer()
                    }

                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 1)
                        .padding(.horizontal, 18)

                    HStack(spacing: 0) {
                        Spacer()
                        deckButton(
                            icon: state.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                            label: state.isMuted ? "Muted" : "Sound",
                            size: 50,
                            isActive: state.isMuted
                        ) {
                            trigger("mute", strong: false)
                        }
                        Spacer()
                        deckButton(
                            icon: state.subtitlesEnabled ? "captions.bubble.fill" : "captions.bubble",
                            label: state.subtitlesEnabled ? "CC On" : "Subtitles",
                            size: 50,
                            isActive: state.subtitlesEnabled
                        ) {
                            trigger("subtitles", strong: false)
                        }
                        Spacer()
                        deckButton(icon: "arrow.clockwise", label: "Reload", size: 50) {
                            lightHaptic.impactOccurred()
                            if state.isOverlayOpen {
                                state.overlayReloadNonce += 1
                            } else {
                                state.mainReloadNonce += 1
                            }
                        }
                        Spacer()
                    }
                }
                .padding(.vertical, 16)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 16 / 255, green: 19 / 255, blue: 29 / 255).opacity(0.92),
                            Color(red: 9 / 255, green: 11 / 255, blue: 17 / 255).opacity(0.96),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 30, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 20, y: 10)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .onAppear {
            externalDisplay.syncRemoteState()
        }
    }
}

private struct ServerSettingsSheet: View {
    @EnvironmentObject private var state: TvBrowserState
    @Environment(\.dismiss) private var dismiss
    @State private var draftURL: String = ""
    @State private var editingNetwork: String?
    @State private var draftEmail: String = ""
    @State private var draftPassword: String = ""
    @State private var saveError: String?
    @State private var quickEmail: String = ""
    @State private var quickPassword: String = ""
    @State private var quickTargets: Set<String> = ["vtm", "vrt", "play"]
    @State private var quickFeedback: String?

    private let networks: [(id: String, label: String)] = [
        ("vtm", "VTM GO (DPG)"),
        ("vrt", "VRT MAX"),
        ("play", "Play"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Kino Server URL") {
                    TextField("https://...", text: $draftURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button("Reset to Default") {
                        draftURL = TvBrowserState.defaultServerURL
                    }
                }

                Section {
                    TextField("Email (uses connected Gmail by default)", text: $quickEmail)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)
                    SecureField("Password for selected broadcasters", text: $quickPassword)
                    HStack(spacing: 8) {
                        ForEach(networks, id: \.id) { net in
                            let selected = quickTargets.contains(net.id)
                            Button {
                                if selected {
                                    quickTargets.remove(net.id)
                                } else {
                                    quickTargets.insert(net.id)
                                }
                            } label: {
                                Text(net.id.uppercased())
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selected ? .black : .primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(selected ? Color.white : Color.secondary.opacity(0.18), in: Capsule())
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    Button("Save Login for Selected") {
                        let res = state.saveSharedCredential(
                            email: quickEmail,
                            password: quickPassword,
                            networks: Array(quickTargets)
                        )
                        if (res["ok"] as? Bool) == true {
                            let count = (res["count"] as? Int) ?? 0
                            quickPassword = ""
                            quickFeedback = "Saved to iOS Keychain for \(count) broadcaster\(count == 1 ? "" : "s")."
                        } else {
                            quickFeedback = (res["error"] as? String) ?? "Could not save."
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    if let quickFeedback {
                        Text(quickFeedback)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Quick Setup — All Broadcasters")
                } footer: {
                    Text("Enter one email and password to enable automatic sign-in across VTM GO (DPG Media), VRT MAX, and Play. Stored only inside your iPhone’s encrypted Keychain.")
                }

                Section {
                    Toggle("Auto-Fill Broadcaster Logins", isOn: $state.autoFillEnabled)
                    ForEach(networks, id: \.id) { net in
                        let saved = KeychainVault.load(network: net.id)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(net.label)
                                    .font(.body.weight(.medium))
                                if let saved, let hint = KeychainVault.maskEmail(saved.email) {
                                    Text("Saved (\(hint))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("Not saved")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if saved != nil {
                                Button("Remove", role: .destructive) {
                                    state.deleteCredential(network: net.id)
                                    if editingNetwork == net.id {
                                        editingNetwork = nil
                                        draftEmail = ""
                                        draftPassword = ""
                                    }
                                }
                                .buttonStyle(.borderless)
                            }
                            Button("Sign Up") {
                                state.openGuidedSignup(network: net.id)
                            }
                            .buttonStyle(.borderless)
                            Button(saved != nil ? "Edit" : "Add") {
                                editingNetwork = net.id
                                draftEmail = saved?.email ?? state.connectedEmail ?? ""
                                draftPassword = ""
                                saveError = nil
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    if let editing = editingNetwork,
                       let label = networks.first(where: { $0.id == editing })?.label {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(label) Login")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("Email address", text: $draftEmail)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.emailAddress)
                            SecureField("Password (stored in iOS Keychain)", text: $draftPassword)
                            if let saveError {
                                Text(saveError)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            HStack {
                                Button("Cancel") {
                                    editingNetwork = nil
                                    draftEmail = ""
                                    draftPassword = ""
                                    saveError = nil
                                }
                                .buttonStyle(.bordered)
                                Spacer()
                                Button("Save Login") {
                                    let res = state.saveCredential(
                                        network: editing,
                                        email: draftEmail,
                                        password: draftPassword
                                    )
                                    if (res["ok"] as? Bool) == true {
                                        editingNetwork = nil
                                        draftEmail = ""
                                        draftPassword = ""
                                        saveError = nil
                                    } else {
                                        saveError = (res["error"] as? String) ?? "Could not save login."
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Saved Logins (iOS Keychain)")
                } footer: {
                    Text("Stored only inside your iPhone’s encrypted Keychain—never sent to any server. Automatically fills matching HTTPS broadcaster login pages when your session expires.")
                }
            }
            .id(state.vaultVersion)
            .navigationTitle("Kino iOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmed = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            state.serverURLString = trimmed
                            state.mainLoadError = nil
                            state.mainReloadNonce += 1
                        }
                        dismiss()
                    }
                }
            }
            .onAppear {
                draftURL = state.serverURLString
                if quickEmail.isEmpty {
                    quickEmail = state.connectedEmail ?? ""
                }
                if let promptNet = state.promptSaveNetwork {
                    editingNetwork = promptNet
                    draftEmail = KeychainVault.load(network: promptNet)?.email ?? state.connectedEmail ?? ""
                }
            }
        }
    }
}
