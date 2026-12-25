import Combine
import SwiftUI
import UIKit
import WebKit

/// Hosts the active WKWebView edge-to-edge in native full-resolution 16:9 landscape on an
/// external AirPlay / HDMI display while the iPhone stays locked upright as a D-pad remote.
@MainActor
final class ExternalDisplayManager: ObservableObject {
    static let shared = ExternalDisplayManager()

    @Published private(set) var isExternalConnected: Bool = false
    @Published private(set) var externalResolutionLabel: String = ""
    /// When false, the separate external UIWindow is torn down so standard AirPlay Screen Mirroring works normally.
    @Published var tvModeEnabled: Bool = true {
        didSet {
            if tvModeEnabled {
                checkExistingExternalScenes()
            } else {
                detachExternalWindow(keepMirroring: true)
            }
        }
    }

    private(set) var externalWindow: UIWindow?
    private weak var mainWebView: WKWebView?
    private weak var overlayWebView: WKWebView?
    private weak var mainHostContainer: UIView?
    private weak var overlayHostContainer: UIView?
    private var showingOverlay: Bool = false
    private var cancellables: Set<AnyCancellable> = []

    weak var browserState: TvBrowserState?

    private init() {
        NotificationCenter.default.publisher(for: UIScene.didActivateNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self, self.tvModeEnabled,
                      let scene = note.object as? UIWindowScene else { return }
                if self.isExternalScene(scene) {
                    self.attachExternalScene(scene)
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIScene.willConnectNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self, self.tvModeEnabled,
                      let scene = note.object as? UIWindowScene else { return }
                if self.isExternalScene(scene) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        self.attachExternalScene(scene)
                    }
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let scene = note.object as? UIWindowScene else { return }
                if self?.externalWindow?.windowScene == scene {
                    self?.detachExternalWindow(keepMirroring: false)
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIScreen.didConnectNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.tvModeEnabled else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self.checkExistingExternalScenes()
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIScreen.didDisconnectNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.detachExternalWindow(keepMirroring: false)
            }
            .store(in: &cancellables)
    }

    func bind(state: TvBrowserState) {
        self.browserState = state
        showingOverlay = state.isOverlayOpen
        state.$isOverlayOpen
            .receive(on: RunLoop.main)
            .sink { [weak self] isOpen in
                self?.showingOverlay = isOpen
                self?.routeActiveWebView()
            }
            .store(in: &cancellables)
        if tvModeEnabled {
            checkExistingExternalScenes()
        }
    }

    func registerMainWebView(_ webView: WKWebView, in host: UIView) {
        mainWebView = webView
        mainHostContainer = host
        routeActiveWebView()
    }

    func registerOverlayWebView(_ webView: WKWebView, in host: UIView) {
        overlayWebView = webView
        overlayHostContainer = host
        routeActiveWebView()
    }

    func unregisterOverlayWebView(_ webView: WKWebView) {
        if overlayWebView === webView {
            overlayWebView = nil
            overlayHostContainer = nil
            routeActiveWebView()
        }
    }

    /// Dispatches Apple TV-style spatial navigation and media commands to the active TV WKWebView.
    func sendRemoteCommand(_ command: String) {
        let activeWebView = (showingOverlay ? overlayWebView : mainWebView) ?? mainWebView
        guard let webView = activeWebView else { return }

        let escaped = command.replacingOccurrences(of: "'", with: "")

        // Shared deep DOM helper that searches Shadow DOMs and same-origin iframes
        // so Play/Pause, Sound, and Subtitles work on every stream player.
        let deepHelpers = """
        function collectRoots(r, out){out=out||[];out.push(r);try{r.querySelectorAll('*').forEach(function(el){if(el.shadowRoot)collectRoots(el.shadowRoot,out);if(el.tagName==='IFRAME'){try{if(el.contentDocument&&out.indexOf(el.contentDocument)===-1)collectRoots(el.contentDocument,out);}catch(e){}}});}catch(e){}return out;}
        function queryAllDeep(sel){var out=[];var roots=collectRoots(document);for(var i=0;i<roots.length;i++){try{roots[i].querySelectorAll(sel).forEach(function(el){out.push(el);});}catch(e){}}return out;}
        function isVis(el){if(!el||el.disabled||el.getAttribute('aria-disabled')==='true')return false;var s=el.ownerDocument.defaultView?el.ownerDocument.defaultView.getComputedStyle(el):null;if(s&&(s.display==='none'||s.visibility==='hidden'||Number(s.opacity||1)<0.08))return false;var r=el.getBoundingClientRect();return r.width>=16&&r.height>=16;}
        function pickVideo(){var vs=queryAllDeep('video').filter(function(v){return v.readyState>=1||v.currentSrc||v.src;});if(!vs.length)return null;var best=vs[vs.length-1];var bs=-1;for(var i=0;i<vs.length;i++){var v=vs[i];var r=v.getBoundingClientRect();var vis=(r.width>=100&&r.height>=60)?1:0;var pl=!v.paused?500000:0;var sc=vis*1000000+pl+(r.width*r.height)+i;if(sc>=bs){bs=sc;best=v;}}return best;}
        """

        let playPauseFallbackJS = """
        (function(){
          \(deepHelpers)
          var v=pickVideo();
          if(v){
            if(v.paused){
              v.play().catch(function(){
                var pb=queryAllDeep('.vjs-big-play-button,.plyr__control--overlaid,button[aria-label="Play" i],button[aria-label*="afspelen" i]').find(isVis);
                if(pb)pb.click();
              });
            }else{
              v.pause();
            }
            return 'ok';
          }
          var btn=queryAllDeep('.vjs-big-play-button,.plyr__control--overlaid,[aria-label="Play" i],[aria-label="Pause" i],[aria-label*="afspelen" i],[aria-label*="pauze" i],button[class*="play" i]').find(isVis);
          if(btn){btn.click();return 'ok';}
          var cta=queryAllDeep('[data-tv-primary="true"],button,a,[role="button"]').find(function(el){
            if(!isVis(el))return false;
            var t=(el.innerText||el.textContent||el.getAttribute('aria-label')||'').replace(/\\s+/g,' ').trim();
            return /^(watch( now)?|play( now| live)?|afspelen|kijk( live| nu)?|start)$/i.test(t);
          });
          if(cta){cta.click();return 'ok';}
          return 'none';
        })();
        """

        let muteFallbackJS = """
        (function(){
          \(deepHelpers)
          var ms=queryAllDeep('video,audio').filter(function(m){return m.readyState>=1||m.currentSrc||m.src;});
          if(ms.length){
            var p=pickVideo()||ms[ms.length-1];
            var next=!p.muted;
            for(var i=0;i<ms.length;i++){ms[i].muted=next;}
            return next?'muted':'unmuted';
          }
          var mb=queryAllDeep('[aria-label*="mute" i],[aria-label*="unmute" i],[aria-label*="geluid" i],[aria-label*="dempen" i],.vjs-mute-control,.plyr__control[data-plyr="mute"]').find(isVis);
          if(mb){mb.click();return 'toggled';}
          return 'none';
        })();
        """

        let subtitlesFallbackJS = """
        (function(){
          \(deepHelpers)
          var v=pickVideo();
          if(v&&v.textTracks&&v.textTracks.length>0){
            var all=Array.prototype.slice.call(v.textTracks);
            var cc=all.filter(function(t){return t.kind==='subtitles'||t.kind==='captions';});
            var pool=cc.length?cc:all;
            var any=pool.some(function(t){return t.mode==='showing';});
            if(any){
              pool.forEach(function(t){t.mode='disabled';});
              return 'off';
            }else{
              pool.forEach(function(t,idx){t.mode=(idx===0)?'showing':'disabled';});
              return 'on';
            }
          }
          var cb=queryAllDeep('[aria-label*="subtitle" i],[aria-label*="caption" i],[aria-label*="ondertitel" i],[title*="subtitle" i],[title*="caption" i],[title*="ondertitel" i],.vjs-subs-caps-button,.plyr__control[data-plyr="captions"],button[data-testid*="subtitle" i],button[data-testid*="caption" i]').find(isVis);
          if(cb){cb.click();return 'toggled';}
          return 'none';
        })();
        """

        if showingOverlay {
            switch escaped {
            case "back":
                if webView.canGoBack {
                    webView.goBack()
                } else {
                    browserState?.closeOverlay()
                }
                return
            case "home":
                browserState?.closeOverlay()
                return
            case "playPause":
                webView.evaluateJavaScript(playPauseFallbackJS, completionHandler: nil)
                return
            case "mute":
                webView.evaluateJavaScript(muteFallbackJS) { [weak self] result, _ in
                    let status = result as? String
                    Task { @MainActor in
                        if status == "muted" {
                            self?.browserState?.isMuted = true
                        } else if status == "unmuted" {
                            self?.browserState?.isMuted = false
                        } else {
                            self?.browserState?.isMuted.toggle()
                        }
                    }
                }
                return
            case "subtitles":
                webView.evaluateJavaScript(subtitlesFallbackJS) { [weak self] result, _ in
                    let status = result as? String
                    Task { @MainActor in
                        if status == "on" {
                            self?.browserState?.subtitlesEnabled = true
                        } else if status == "off" {
                            self?.browserState?.subtitlesEnabled = false
                        } else {
                            self?.browserState?.subtitlesEnabled.toggle()
                        }
                    }
                }
                return
            case "select":
                let selectJS = """
                (function(){
                  \(deepHelpers)
                  var ae=document.activeElement;
                  if(ae&&ae!==document.body&&ae!==document.documentElement&&typeof ae.click==='function'){ae.click();return;}
                  var v=pickVideo();
                  if(v){if(v.paused){v.play().catch(function(){});}else{v.pause();}return;}
                  var btn=queryAllDeep('.vjs-big-play-button,.plyr__control--overlaid,[aria-label*="Play" i],[aria-label*="Afspelen" i],button[class*="play" i]').find(isVis);
                  if(btn)btn.click();
                })();
                """
                webView.evaluateJavaScript(selectJS, completionHandler: nil)
                return
            case "up":
                webView.evaluateJavaScript("window.scrollBy({top:-260,behavior:'smooth'});", completionHandler: nil)
                return
            case "down":
                webView.evaluateJavaScript("window.scrollBy({top:260,behavior:'smooth'});", completionHandler: nil)
                return
            case "left":
                webView.evaluateJavaScript("window.scrollBy({left:-260,behavior:'smooth'});", completionHandler: nil)
                return
            case "right":
                webView.evaluateJavaScript("window.scrollBy({left:260,behavior:'smooth'});", completionHandler: nil)
                return
            default:
                return
            }
        }

        // Main Kino web app: prefer window.__kinoRemoteCommand, with direct deep-DOM fallback
        // for Play/Pause, Mute, and Subtitles so controls always work even on cached builds.
        if escaped == "mute" {
            let js = "Boolean(window.__kinoRemoteCommand && window.__kinoRemoteCommand('mute'));"
            webView.evaluateJavaScript(js) { [weak self, weak webView] result, _ in
                let handled = (result as? Bool) ?? false
                guard let webView else { return }
                if !handled {
                    webView.evaluateJavaScript(muteFallbackJS) { [weak self] fbResult, _ in
                        let status = fbResult as? String
                        Task { @MainActor in
                            if status == "muted" {
                                self?.browserState?.isMuted = true
                            } else if status == "unmuted" {
                                self?.browserState?.isMuted = false
                            } else {
                                self?.browserState?.isMuted.toggle()
                            }
                        }
                    }
                } else {
                    let checkMuted = "(function(){\(deepHelpers)var v=pickVideo();return v?String(Boolean(v.muted)):'toggle';})();"
                    webView.evaluateJavaScript(checkMuted) { [weak self] mRes, _ in
                        let s = mRes as? String
                        Task { @MainActor in
                            if s == "true" {
                                self?.browserState?.isMuted = true
                            } else if s == "false" {
                                self?.browserState?.isMuted = false
                            } else {
                                self?.browserState?.isMuted.toggle()
                            }
                        }
                    }
                }
            }
            return
        }

        if escaped == "subtitles" {
            let js = "Boolean(window.__kinoRemoteCommand && window.__kinoRemoteCommand('subtitles'));"
            webView.evaluateJavaScript(js) { [weak self, weak webView] result, _ in
                let handled = (result as? Bool) ?? false
                if !handled {
                    guard let webView else { return }
                    webView.evaluateJavaScript(subtitlesFallbackJS) { [weak self] fbResult, _ in
                        let status = fbResult as? String
                        Task { @MainActor in
                            if status == "on" {
                                self?.browserState?.subtitlesEnabled = true
                            } else if status == "off" {
                                self?.browserState?.subtitlesEnabled = false
                            } else {
                                self?.browserState?.subtitlesEnabled.toggle()
                            }
                        }
                    }
                } else {
                    Task { @MainActor in
                        self?.browserState?.subtitlesEnabled.toggle()
                    }
                }
            }
            return
        }

        if escaped == "playPause" {
            let js = "Boolean(window.__kinoRemoteCommand && window.__kinoRemoteCommand('playPause'));"
            webView.evaluateJavaScript(js) { [weak webView] result, _ in
                let handled = (result as? Bool) ?? false
                if !handled {
                    webView?.evaluateJavaScript(playPauseFallbackJS, completionHandler: nil)
                }
            }
            return
        }

        let js = "window.__kinoRemoteCommand && window.__kinoRemoteCommand('\(escaped)');"
        webView.evaluateJavaScript(js) { [weak self] _, _ in
            if ["up", "down", "left", "right", "select", "back", "home"].contains(escaped) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    self?.syncRemoteState()
                }
            }
        }
    }

    /// Clicks the matching TopBar navigation tab or action button (Search / Mail) inside Kino.
    func navigateTopBar(_ target: String) {
        if showingOverlay {
            browserState?.closeOverlay()
        }
        guard let webView = mainWebView else { return }

        if ["home", "movies-tv", "sports", "tv", "mylist"].contains(target) {
            browserState?.activeSection = target
        }

        let safeTarget = target.replacingOccurrences(of: "'", with: "")
        let js = """
        (function(){
          var t='\(safeTarget)';
          var header=document.getElementById('kino-topbar');
          if(!header)return 'no-header';
          function clickBtn(btn){if(btn){btn.click();return 'ok';}return 'miss';}
          if(t==='search'){
            return clickBtn(header.querySelector('button[aria-label="Search library"],button[aria-label*="Search" i]'));
          }
          if(t==='mail'){
            return clickBtn(header.querySelector('button[aria-label*="Gmail" i],button[title*="Gmail" i]'));
          }
          var labels={
            'home':'home',
            'movies-tv':'movies',
            'sports':'sports',
            'tv':'tv',
            'mylist':'my list'
          };
          var want=labels[t]||t;
          var btns=Array.prototype.slice.call(header.querySelectorAll('nav button'));
          // Prefer visible button matching desktop or mobile nav
          var hit=btns.find(function(b){
            var r=b.getBoundingClientRect();
            if(r.width<8||r.height<8)return false;
            var txt=(b.textContent||'').replace(/\\s+/g,' ').trim().toLowerCase();
            if(want==='tv')return txt==='tv';
            return txt.indexOf(want)===0||txt.indexOf(want)!==-1;
          })||btns.find(function(b){
            var txt=(b.textContent||'').replace(/\\s+/g,' ').trim().toLowerCase();
            if(want==='tv')return txt==='tv';
            return txt.indexOf(want)===0||txt.indexOf(want)!==-1;
          });
          return clickBtn(hit);
        })();
        """
        webView.evaluateJavaScript(js) { [weak self] _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self?.syncRemoteState()
            }
        }
    }

    /// Reads the currently highlighted element label and active navigation section from the TV WebView.
    func syncRemoteState() {
        guard !showingOverlay, let webView = mainWebView else { return }
        let js = """
        (function(){
          if(typeof window.__kinoGetRemoteState==='function'){
            var st=window.__kinoGetRemoteState();
            return JSON.stringify({focusedLabel:st.focusedLabel||'',activeSection:st.activeSection||'home'});
          }
          var el=document.querySelector('[data-tv-focused="true"]');
          var label='';
          if(el){
            var a=(el.getAttribute('aria-label')||'').trim();
            if(a&&!/^open\\s/i.test(a)){label=a;}
            else{
              var h=el.querySelector('h1,h2,h3,h4,[data-title],strong');
              if(h&&h.textContent)label=h.textContent;
              else{
                var img=el.querySelector('img[alt]');
                if(img&&img.alt)label=img.alt;
                else label=el.innerText||el.textContent||a;
              }
            }
            label=String(label||'').replace(/\\s+/g,' ').trim().slice(0,44);
          }
          var section='home';
          var header=document.getElementById('kino-topbar');
          if(header){
            var navBtns=Array.prototype.slice.call(header.querySelectorAll('nav button'));
            var active=navBtns.find(function(b){
              return b.getAttribute('aria-current')==='page'||String(b.className||'').indexOf('text-[#050609]')!==-1;
            });
            var txt=active?(active.textContent||'').trim().toLowerCase():'';
            if(txt.indexOf('movies')!==-1)section='movies-tv';
            else if(txt.indexOf('sports')!==-1)section='sports';
            else if(txt==='tv')section='tv';
            else if(txt.indexOf('list')!==-1)section='mylist';
          }
          return JSON.stringify({focusedLabel:label,activeSection:section});
        })();
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let jsonString = result as? String,
                  let data = jsonString.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return
            }
            let label = (dict["focusedLabel"] as? String) ?? ""
            let section = (dict["activeSection"] as? String) ?? "home"
            Task { @MainActor in
                if self?.browserState?.focusedLabel != label {
                    self?.browserState?.focusedLabel = label
                }
                if self?.browserState?.activeSection != section {
                    self?.browserState?.activeSection = section
                }
            }
        }
    }

    private func isExternalScene(_ scene: UIWindowScene) -> Bool {
        if #available(iOS 16.0, *) {
            return scene.session.role == .windowExternalDisplayNonInteractive
        }
        return scene.session.role == .windowExternalDisplay
    }

    private func hasAnyExternalScreen() -> Bool {
        if UIApplication.shared.connectedScenes.contains(where: {
            ($0 as? UIWindowScene).map(isExternalScene) == true
        }) {
            return true
        }
        return UIScreen.screens.count > 1
    }

    private func preferredResolutionLabel(fallback: String) -> String {
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene, isExternalScene(windowScene) {
                return configureHighestQuality(for: windowScene.screen)
            }
        }
        if UIScreen.screens.count > 1, let externalScreen = UIScreen.screens.first(where: { $0 !== UIScreen.main }) {
            return configureHighestQuality(for: externalScreen)
        }
        return fallback
    }

    /// Selects the highest available widescreen resolution mode and disables overscan insets so
    /// AirPlay renders razor-sharp native pixels edge-to-edge instead of a blurred, scaled viewport.
    private func configureHighestQuality(for screen: UIScreen) -> String {
        screen.overscanCompensation = .none
        let bestMode = screen.availableModes.max { a, b in
            let areaA = a.size.width * a.size.height
            let areaB = b.size.width * b.size.height
            if areaA != areaB { return areaA < areaB }
            // Break ties in favor of 16:9 landscape aspect ratio for TVs
            let ratioA = a.size.height > 0 ? abs((a.size.width / a.size.height) - (16.0 / 9.0)) : 99
            let ratioB = b.size.height > 0 ? abs((b.size.width / b.size.height) - (16.0 / 9.0)) : 99
            return ratioA > ratioB
        }
        if let bestMode {
            screen.currentMode = bestMode
            let w = Int(bestMode.size.width.rounded())
            let h = Int(bestMode.size.height.rounded())
            return "\(w)×\(h)"
        }
        let native = screen.nativeBounds.size
        if native.width > 0 && native.height > 0 {
            return "\(Int(native.width.rounded()))×\(Int(native.height.rounded()))"
        }
        let b = screen.bounds.size
        return "\(Int((b.width * screen.scale).rounded()))×\(Int((b.height * screen.scale).rounded()))"
    }

    private func checkExistingExternalScenes() {
        guard tvModeEnabled else { return }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene,
                  isExternalScene(windowScene) else { continue }
            attachExternalScene(windowScene)
            return
        }
    }

    private func attachExternalScene(_ scene: UIWindowScene) {
        guard tvModeEnabled else { return }
        // Wait until we actually have a WKWebView to avoid flashing a blank black screen.
        guard mainWebView != nil || overlayWebView != nil else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak scene] in
                guard let self, let scene, self.tvModeEnabled else { return }
                self.attachExternalScene(scene)
            }
            return
        }

        let resolutionLabel = configureHighestQuality(for: scene.screen)

        if externalWindow?.windowScene == scene {
            externalWindow?.frame = scene.coordinateSpace.bounds
            externalWindow?.contentScaleFactor = scene.screen.scale
            externalResolutionLabel = resolutionLabel
            browserState?.setExternalDisplayConnected(true, resolution: resolutionLabel)
            routeActiveWebView()
            return
        }

        let bounds = scene.coordinateSpace.bounds.width > 0
            ? scene.coordinateSpace.bounds
            : scene.screen.bounds

        let window = UIWindow(windowScene: scene)
        window.frame = bounds
        window.isOpaque = true
        window.contentScaleFactor = scene.screen.scale
        window.layer.contentsScale = scene.screen.scale
        window.backgroundColor = UIColor(red: 4 / 255, green: 5 / 255, blue: 8 / 255, alpha: 1)

        let rootVC = ExternalTvViewController()
        rootVC.view.frame = window.bounds
        rootVC.view.isOpaque = true
        rootVC.view.contentScaleFactor = scene.screen.scale
        rootVC.view.layer.contentsScale = scene.screen.scale
        rootVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        rootVC.view.backgroundColor = UIColor(red: 4 / 255, green: 5 / 255, blue: 8 / 255, alpha: 1)
        rootVC.onRemoteCommand = { [weak self] cmd in
            Task { @MainActor in
                self?.sendRemoteCommand(cmd)
            }
        }

        window.rootViewController = rootVC
        window.isHidden = false
        window.layoutIfNeeded()

        externalWindow = window
        externalResolutionLabel = resolutionLabel
        isExternalConnected = true
        browserState?.setExternalDisplayConnected(true, resolution: resolutionLabel)
        routeActiveWebView()
        rootVC.becomeFirstResponder()

        // Force a second layout + WebKit repaint once the external AirPlay screen settles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.forceExternalRepaint()
        }
    }

    private func detachExternalWindow(keepMirroring: Bool) {
        let previousResolution = externalResolutionLabel

        // Move both WebViews safely back to their iPhone host containers before hiding the TV window.
        place(mainWebView, inside: mainHostContainer, isExternal: false, isMainApp: true)
        place(overlayWebView, inside: overlayHostContainer, isExternal: false, isMainApp: false)

        externalWindow?.isHidden = true
        externalWindow?.rootViewController = nil
        externalWindow = nil

        if keepMirroring {
            externalResolutionLabel = ""
            isExternalConnected = false
            browserState?.setExternalDisplayConnected(false, resolution: nil)
        } else {
            let stillConnected = hasAnyExternalScreen()
            let nextResolution = stillConnected ? preferredResolutionLabel(fallback: previousResolution) : ""
            externalResolutionLabel = nextResolution
            isExternalConnected = stillConnected
            browserState?.setExternalDisplayConnected(
                stillConnected,
                resolution: stillConnected && !nextResolution.isEmpty ? nextResolution : nil
            )
        }
    }

    private func place(_ webView: WKWebView?, inside container: UIView?, isExternal: Bool, isMainApp: Bool) {
        guard let webView, let container else { return }

        let obsidian = UIColor(red: 5 / 255, green: 6 / 255, blue: 9 / 255, alpha: 1)
        // Never set WKWebView.isOpaque = true: WebKit paints a solid white backing store
        // before first frame, after reparenting, or when a WebContent process resets.
        webView.isOpaque = false
        webView.backgroundColor = obsidian
        webView.scrollView.backgroundColor = obsidian
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        if #available(iOS 15.0, *) {
            webView.underPageBackgroundColor = obsidian
        }

        let hasValidBounds = container.bounds.width > 1 && container.bounds.height > 1
        let targetScale = isExternal
            ? (externalWindow?.windowScene?.screen.scale ?? UIScreen.main.scale)
            : UIScreen.main.scale

        if hasValidBounds {
            webView.contentScaleFactor = targetScale
            webView.layer.contentsScale = targetScale
            webView.scrollView.contentScaleFactor = targetScale
            webView.scrollView.layer.contentsScale = targetScale
            webView.scrollView.minimumZoomScale = 1.0
            webView.scrollView.maximumZoomScale = 1.0
            if webView.scrollView.zoomScale != 1.0 {
                webView.scrollView.setZoomScale(1.0, animated: false)
            }
            if #available(iOS 14.0, *), webView.pageZoom != 1.0 {
                webView.pageZoom = 1.0
            }
        }

        if isMainApp {
            let desiredMode: WKWebpagePreferences.ContentMode = isExternal ? .desktop : .mobile
            let desiredUA = isExternal ? TvBrowserState.desktopUserAgent : TvBrowserState.mobileUserAgent
            if webView.configuration.defaultWebpagePreferences.preferredContentMode != desiredMode {
                webView.configuration.defaultWebpagePreferences.preferredContentMode = desiredMode
            }
            if webView.customUserAgent != desiredUA {
                webView.customUserAgent = desiredUA
            }
        }

        if webView.superview !== container {
            webView.removeFromSuperview()
            // Frame + autoresizingMask is far more reliable than Auto Layout when reparenting WKWebView across UIWindowScenes.
            webView.translatesAutoresizingMaskIntoConstraints = true
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            webView.frame = container.bounds
            container.addSubview(webView)
        } else if webView.frame != container.bounds {
            webView.frame = container.bounds
        }

        // Reset any hidden/zero alpha inherited from SwiftUI container transitions.
        webView.isHidden = false
        webView.alpha = 1
        webView.superview?.isHidden = false
        webView.superview?.alpha = 1
        webView.setNeedsLayout()
        webView.layoutIfNeeded()
        webView.setNeedsDisplay()

        let w = Int(container.bounds.width.rounded())
        let h = Int(container.bounds.height.rounded())
        if isExternal {
            webView.evaluateJavaScript(
                """
                window.__KINO_EXTERNAL_TV__ = true;
                document.documentElement.setAttribute('data-display', 'tv');
                document.documentElement.setAttribute('data-tv-remote', 'active');
                document.documentElement.removeAttribute('data-device');
                var vp = document.querySelector('meta[name="viewport"]');
                if (vp) vp.setAttribute('content', 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover');
                window.dispatchEvent(new CustomEvent('kino-external-display', { detail: { connected: true, width: \(w), height: \(h), scale: \(targetScale) } }));
                window.dispatchEvent(new Event('resize'));
                requestAnimationFrame(function(){
                  window.scrollBy(0, 1);
                  window.scrollBy(0, -1);
                  (function wakeVideos(r){
                    r.querySelectorAll('video').forEach(function(v){
                      var prev = v.style.transform;
                      v.style.transform = 'translate3d(0,0,0.01px)';
                      requestAnimationFrame(function(){ v.style.transform = prev || ''; });
                      if (v.paused && (v.readyState >= 1 || v.currentSrc)) {
                        v.play().catch(function(){});
                      }
                    });
                    r.querySelectorAll('*').forEach(function(el){
                      if (el.shadowRoot) wakeVideos(el.shadowRoot);
                    });
                  })(document);
                });
                """,
                completionHandler: nil
            )
        } else {
            webView.evaluateJavaScript(
                """
                window.__KINO_EXTERNAL_TV__ = false;
                document.documentElement.removeAttribute('data-display');
                window.dispatchEvent(new CustomEvent('kino-external-display', { detail: { connected: false } }));
                window.dispatchEvent(new Event('resize'));
                """,
                completionHandler: nil
            )
        }
    }

    private func forceExternalRepaint() {
        guard let window = externalWindow, let tvRoot = window.rootViewController?.view else { return }
        if let scene = window.windowScene {
            externalResolutionLabel = configureHighestQuality(for: scene.screen)
            let bounds = scene.coordinateSpace.bounds.width > 0
                ? scene.coordinateSpace.bounds
                : scene.screen.bounds
            if window.frame != bounds {
                window.frame = bounds
            }
            window.contentScaleFactor = scene.screen.scale
        }
        tvRoot.frame = window.bounds
        tvRoot.setNeedsLayout()
        tvRoot.layoutIfNeeded()
        routeActiveWebView()
    }

    private func routeActiveWebView() {
        guard let tvRoot = externalWindow?.rootViewController?.view else {
            // No AirPlay TV window active — keep both WebViews on the iPhone.
            place(mainWebView, inside: mainHostContainer, isExternal: false, isMainApp: true)
            place(overlayWebView, inside: overlayHostContainer, isExternal: false, isMainApp: false)
            return
        }

        // Move the active view horizontally onto the 16:9 TV / MacBook without reloading.
        if showingOverlay, let overlay = overlayWebView {
            place(mainWebView, inside: mainHostContainer, isExternal: false, isMainApp: true)
            place(overlay, inside: tvRoot, isExternal: true, isMainApp: false)
        } else {
            place(overlayWebView, inside: overlayHostContainer, isExternal: false, isMainApp: false)
            place(mainWebView, inside: tvRoot, isExternal: true, isMainApp: true)
        }
    }
}

/// Minimal edge-to-edge landscape TV viewport controller that also forwards hardware
/// remote / keyboard D-pad presses into the active Kino WebView.
private final class ExternalTvViewController: UIViewController {
    private let spinner = UIActivityIndicatorView(style: .large)
    private let statusLabel = UILabel()
    var onRemoteCommand: ((String) -> Void)?

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 4 / 255, green: 5 / 255, blue: 8 / 255, alpha: 1)

        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()

        statusLabel.text = "Connecting Kino in HD…"
        statusLabel.textColor = UIColor.white.withAlphaComponent(0.72)
        statusLabel.font = .systemFont(ofSize: 17, weight: .medium)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(spinner)
        view.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -14),
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 14),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            switch press.type {
            case .upArrow:
                onRemoteCommand?("up")
                handled = true
            case .downArrow:
                onRemoteCommand?("down")
                handled = true
            case .leftArrow:
                onRemoteCommand?("left")
                handled = true
            case .rightArrow:
                onRemoteCommand?("right")
                handled = true
            case .select:
                onRemoteCommand?("select")
                handled = true
            case .menu:
                onRemoteCommand?("back")
                handled = true
            case .playPause:
                onRemoteCommand?("playPause")
                handled = true
            default:
                break
            }
        }
        if !handled {
            super.pressesBegan(presses, with: event)
        }
    }
}

/// Wrapper container UIView so SwiftUI always owns a stable host view while the
/// WKWebView can be seamlessly reparented to an AirPlay TV display and back.
final class WebViewHostContainer: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 5 / 255, green: 6 / 255, blue: 9 / 255, alpha: 1)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = UIColor(red: 5 / 255, green: 6 / 255, blue: 9 / 255, alpha: 1)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for subview in subviews where subview is WKWebView {
            if subview.frame != bounds {
                subview.frame = bounds
                subview.setNeedsLayout()
                subview.layoutIfNeeded()
            }
        }
    }
}
