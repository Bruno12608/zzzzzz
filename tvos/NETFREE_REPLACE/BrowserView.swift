import Combine
import Darwin
import ObjectiveC.runtime
import SwiftUI
import UIKit

/// Built-in tvOS WebKit browser inspired by Orbrisa (`fdm96/Orbrisa`) and `tvOSBrowser`.
/// Loads Apple's private `WebKit.framework` (or `UIWebView` fallback) dynamically at runtime
/// using `dlopen` + Objective-C runtime so there is NO compile-time WebKit import and NO iframe sandbox.
///
/// NOTE: Because this uses tvOS private APIs, TestFlight / App Store Connect will reject
/// builds containing it. Sideload directly from Xcode onto your Apple TV instead.
/// With a paid Apple Developer account, sideloaded builds stay active for 1 full year.
@MainActor
final class DynamicWebBrowserController: ObservableObject {
    enum EngineKind: String {
        case wkWebView = "WKWebView"
        case uiWebView = "UIWebView"
        case unavailable = "Unavailable"
    }

    private static var loadAttempted = false
    private static var loadedEngine: EngineKind = .unavailable
    private static var lastDiagnostic = ""
    private static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    @Published private(set) var isAvailable = false
    @Published private(set) var engineKind: EngineKind = .unavailable
    @Published private(set) var diagnosticInfo = ""
    @Published private(set) var currentURLString = ""
    @Published private(set) var pageTitle = ""
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isPlaying = false
    @Published private(set) var userPaused = false
    @Published var statusMessage: String?

    /// On-screen cursor coordinates in normalized [0, 1] viewport space.
    @Published var cursorX: CGFloat = 0.5
    @Published var cursorY: CGFloat = 0.5
    @Published var cursorEnabled = false

    weak var webView: UIView?
    private var lastLoadedURL: String?
    private var isTornDown = false
    private var pauseSweepTask: Task<Void, Never>?

    /// Document-start zero-ad & popup shield injected into main frame and all embedded player frames.
    /// Automatically stands down on official Belgian broadcaster SPAs so DRM players (e.g. VRT MAX) never crash.
    static let adShieldScript: String = #"""
    (function() {
      try {
        var host = (location && location.hostname ? location.hostname : '').toLowerCase();
        var official = [
          'vrt.be', 'vrtmax', 'canvas.be', 'ketnet.be', 'sporza.be',
          'vtmgo.be', 'vtm.be', 'play.tv', 'goplay.be', 'streamz.be',
          'rtbf.be', 'auvio.rtbf.be', 'npo.nl', 'npostart.nl'
        ];
        for (var oh = 0; oh < official.length; oh++) {
          if (host.indexOf(official[oh]) !== -1) return;
        }
      } catch (e) {}

      if (window.__kinoAdShieldInstalled) return;
      window.__kinoAdShieldInstalled = true;
      window.__kinoUserPaused = false;

      var AD_HOST_RE = /(doubleclick\.net|googlesyndication\.com|googleadservices\.com|adservice\.google|adnxs\.com|popads\.net|popcash\.net|propellerads|adsterra|exoclick|juicyads|trafficjunky|hilltopads|clickadu|monetag|onclickalgo|onclickads|taboola\.com|outbrain\.com|mgid\.com|revcontent\.com|criteo\.com|rubiconproject\.com|pubmatic\.com|openx\.net|casalemedia\.com|smartadserver\.com|adsrvr\.org|advertising\.com|yieldmo\.com|sharethrough\.com|indexexchange\.com|imasdk\.googleapis\.com|springserve\.com|spotxchange\.com|vidible\.tv|aniview\.com|teads\.tv|inmobi\.com|unityads|applovin|ironsrc|vungle|bidswitch|adroll|adform|adcolony|zergnet|adblade|popunder|redirect|shorte\.st|adf\.ly|ouo\.io|linkvertise|bc\.vc|1xbet|melbet|mostbet|betway|bet365|stake\.com|roobet|parimatch|ggbet|bwin|unibet|napoleon|casino|poker|slot)/i;

      var AD_SELECTOR_CSS = [
        '[id*="google_ads" i]', '[id*="ad-container" i]', '[id*="ad_container" i]',
        '[id*="ad-banner" i]', '[id*="ad_banner" i]', '[id*="ad-overlay" i]', '[id*="ad_overlay" i]',
        '[id*="pause-ad" i]', '[id*="pause_ad" i]', '[id*="pausead" i]',
        '[id*="preroll" i]', '[id*="midroll" i]', '[id*="postroll" i]',
        '[id*="popunder" i]', '[id*="popup-ad" i]', '[id*="modal-ad" i]',
        '[class*="ad-container" i]', '[class*="ad_container" i]',
        '[class*="ad-banner" i]', '[class*="ad_banner" i]',
        '[class*="ad-overlay" i]', '[class*="ad_overlay" i]',
        '[class*="ad-wrapper" i]', '[class*="ad-slot" i]', '[class*="ad-unit" i]',
        '[class*="ad-box" i]', '[class*="ad-blocker" i]', '[class*="adsbox" i]',
        '[class*="pause-ad" i]', '[class*="pause_ad" i]', '[class*="pausead" i]', '[class*="pause-overlay-ad" i]',
        '[class*="paused-ad" i]', '[class*="video-ad" i]', '[class*="player-ad" i]',
        '[class*="ima-ad" i]', '[class*="ima-container" i]', '[class*="vjs-ad" i]', '[class*="jw-ads" i]',
        '[class*="preroll" i]', '[class*="midroll" i]', '[class*="postroll" i]',
        '[class*="popunder" i]', '[class*="popup-overlay" i]', '[class*="floating-ad" i]',
        '[class*="sticky-ad" i]', '[class*="bottom-ad" i]', '[class*="sponsor-banner" i]',
        '[data-ad]', '[data-ad-slot]', '[data-ad-client]', '[data-ad-unit]', '[data-testid*="ad-" i]',
        '.adsbygoogle', '.ad-zone', '.advertisement', '.sponsored-content', '.promo-overlay',
        'ins.adsbygoogle', 'iframe[src*="doubleclick"]', 'iframe[src*="googlesyndication"]',
        'iframe[src*="exoclick"]', 'iframe[src*="popads"]', 'iframe[src*="adsterra"]',
        'iframe[src*="propeller"]', 'iframe[src*="juicyads"]', 'iframe[src*="trafficjunky"]',
        'iframe[src*="clickadu"]', 'iframe[src*="hilltopads"]', 'iframe[src*="imasdk"]',
        'iframe[src*="mgid"]', 'iframe[src*="taboola"]', 'iframe[src*="outbrain"]',
        'iframe[id*="google_ads" i]', 'a[href*="1xbet"]', 'a[href*="melbet"]',
        'a[href*="mostbet"]', 'a[href*="betway"]', 'a[href*="stake.com"]', 'a[href*="popads"]'
      ].join(', ');

      function isAdURL(url) {
        if (!url || typeof url !== 'string') return false;
        return AD_HOST_RE.test(url);
      }

      // 1. Neutralize popup windows & blocking dialogs without breaking player checks
      var noop = function() {};
      var fakeWindow = {
        closed: true, close: noop, focus: noop, blur: noop, postMessage: noop,
        document: { write: noop, writeln: noop, close: noop, open: noop },
        location: { href: 'about:blank', replace: noop, assign: noop }
      };
      try {
        Object.defineProperty(window, 'open', { value: function() { return fakeWindow; }, writable: false, configurable: true });
      } catch (e) {
        try { window.open = function() { return fakeWindow; }; } catch (e2) {}
      }
      try { window.alert = noop; } catch (e) {}
      try { window.confirm = function() { return false; }; } catch (e) {}
      try { window.prompt = function() { return null; }; } catch (e) {}

      // 2. Neutralize scripted clicks & fetches to ad/popunder endpoints
      try {
        var origAnchorClick = HTMLAnchorElement.prototype.click;
        HTMLAnchorElement.prototype.click = function() {
          var href = this.getAttribute('href') || this.href || '';
          if (this.target === '_blank' || isAdURL(href)) {
            if (isAdURL(href)) return;
            this.removeAttribute('target');
          }
          return origAnchorClick.apply(this, arguments);
        };
      } catch (e) {}

      try {
        var origFetch = window.fetch;
        if (typeof origFetch === 'function') {
          window.fetch = function(input) {
            var url = typeof input === 'string' ? input : (input && input.url ? input.url : '');
            if (isAdURL(url) || /\/(vast|vmap|preroll|midroll|popunder|pagead)\b/i.test(url)) {
              return Promise.resolve(new Response('', { status: 204 }));
            }
            return origFetch.apply(this, arguments);
          };
        }
      } catch (e) {}

      try {
        var origXhrOpen = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function(method, url) {
          if (isAdURL(String(url || '')) || /\/(vast|vmap|preroll|midroll|popunder|pagead)\b/i.test(String(url || ''))) {
            this.__kinoBlockedXhr = true;
            return origXhrOpen.call(this, method, 'about:blank', true);
          }
          return origXhrOpen.apply(this, arguments);
        };
        var origXhrSend = XMLHttpRequest.prototype.send;
        XMLHttpRequest.prototype.send = function() {
          if (this.__kinoBlockedXhr) return;
          return origXhrSend.apply(this, arguments);
        };
      } catch (e) {}

      // 3. Inject CSS ad-hiding stylesheet immediately
      window.__kinoInjectAdCSS = function(doc) {
        if (!doc) return;
        try {
          if (doc.getElementById('kino-ad-shield-css')) return;
          var style = doc.createElement('style');
          style.id = 'kino-ad-shield-css';
          style.textContent = AD_SELECTOR_CSS + ' { display: none !important; visibility: hidden !important; opacity: 0 !important; pointer-events: none !important; width: 0 !important; height: 0 !important; max-width: 0 !important; max-height: 0 !important; overflow: hidden !important; z-index: -99999 !important; } html, body { overflow: hidden !important; background: #000 !important; }';
          (doc.head || doc.documentElement).appendChild(style);
        } catch (e) {}
      };

      // 4. Block click-jacking / target="_blank" / ad redirects on capture phase
      document.addEventListener('click', function(ev) {
        try {
          var t = ev.target;
          var a = t && t.closest ? t.closest('a') : null;
          if (a) {
            var href = a.getAttribute('href') || a.href || '';
            if (isAdURL(href)) {
              ev.preventDefault();
              ev.stopImmediatePropagation();
              return false;
            }
            if (a.target === '_blank') {
              a.removeAttribute('target');
            }
          }
        } catch (e) {}
      }, true);

      // 5. Collect accessible documents (main doc + same-origin iframes)
      window.__kinoCollectDocs = function() {
        var docs = [document];
        try {
          var frames = document.querySelectorAll('iframe');
          for (var i = 0; i < frames.length; i++) {
            try {
              if (frames[i].contentDocument) docs.push(frames[i].contentDocument);
            } catch (e) {}
          }
        } catch (e) {}
        return docs;
      };

      function isPlayerChrome(el) {
        if (!el || el.nodeType !== 1) return true;
        if (el.tagName === 'VIDEO' || el.tagName === 'AUDIO' || el.tagName === 'CANVAS') return true;
        if (el.querySelector && el.querySelector('video, iframe[src*="embed"], iframe[src*="player"], iframe[src*="vidfast"], iframe[src*="anthra"], iframe[src*="m3u8"]')) {
          return true;
        }
        var cls = (String(el.className || '') + ' ' + String(el.id || '')).toLowerCase();
        if (/vjs-control|plyr__control|jw-control|art-control|dplayer-controller|shaka-controls|fp-controls|subtitle|caption/.test(cls)) {
          return true;
        }
        return false;
      }

      function removeAdNode(el) {
        try {
          if (!el || isPlayerChrome(el)) return false;
          el.style.setProperty('display', 'none', 'important');
          el.style.setProperty('visibility', 'hidden', 'important');
          el.style.setProperty('pointer-events', 'none', 'important');
          el.style.setProperty('opacity', '0', 'important');
          if (el.parentNode && el.tagName !== 'BODY' && el.tagName !== 'HTML') {
            el.parentNode.removeChild(el);
          }
          return true;
        } catch (e) { return false; }
      }

      // 6. Aggressive Ad & Pause-Screen Ad Sweeper
      window.__kinoPurgeAds = function(includePauseOverlays) {
        var docs = window.__kinoCollectDocs();
        var removed = 0;
        var vw = window.innerWidth || 1920;
        var vh = window.innerHeight || 1080;

        for (var d = 0; d < docs.length; d++) {
          var doc = docs[d];
          window.__kinoInjectAdCSS(doc);

          // Remove matching ad selectors
          try {
            var adNodes = doc.querySelectorAll(AD_SELECTOR_CSS);
            for (var i = 0; i < adNodes.length; i++) {
              if (removeAdNode(adNodes[i])) removed++;
            }
          } catch (e) {}

          // Remove third-party ad iframes
          try {
            var iframes = doc.querySelectorAll('iframe');
            for (var fi = 0; fi < iframes.length; fi++) {
              var fr = iframes[fi];
              var fsrc = (fr.getAttribute('src') || fr.src || '').toLowerCase();
              var rect = fr.getBoundingClientRect();
              var tinyHidden = (rect.width <= 3 && rect.height <= 3 && fsrc && !/player|embed|video|stream/.test(fsrc));
              if (isAdURL(fsrc) || tinyHidden) {
                if (removeAdNode(fr)) removed++;
              }
            }
          } catch (e) {}

          // Remove transparent click-jacking overlays & high-z-index pause-screen ad cards
          try {
            var nodes = doc.querySelectorAll('div, section, aside, a, span');
            for (var n = 0; n < nodes.length; n++) {
              var el = nodes[n];
              if (isPlayerChrome(el)) continue;
              var cs = doc.defaultView ? doc.defaultView.getComputedStyle(el) : null;
              if (!cs) continue;
              if (cs.display === 'none' || cs.visibility === 'hidden') continue;
              var pos = cs.position;
              if (pos !== 'fixed' && pos !== 'absolute') continue;
              var z = parseInt(cs.zIndex, 10) || 0;
              if (z < 20) continue;
              var r = el.getBoundingClientRect();
              if (r.width < 120 || r.height < 60) continue;

              var text = ((el.innerText || '') + ' ' + (el.className || '') + ' ' + (el.id || '') + ' ' + (el.getAttribute('href') || '')).toLowerCase();
              var hasAdLink = false;
              try {
                var links = el.querySelectorAll('a[href]');
                for (var li = 0; li < links.length; li++) {
                  var lh = links[li].getAttribute('href') || links[li].href || '';
                  if (links[li].target === '_blank' || isAdURL(lh)) {
                    hasAdLink = true;
                    break;
                  }
                }
              } catch (e) {}

              var coversMost = (r.width >= vw * 0.55 && r.height >= vh * 0.55);
              var isTransparentShield = coversMost && (cs.backgroundColor === 'rgba(0, 0, 0, 0)' || cs.backgroundColor === 'transparent' || parseFloat(cs.opacity || '1') < 0.08) && (el.innerText || '').trim().length < 8;
              var looksLikeAdWord = /\b(advertisement|sponsored|ad\s*break|skip\s*ad|close\s*ad|pause[\s_-]*ad|download\s*now|register\s*now|claim\s*bonus|bet\s*now|play\s*now|open\s*app|disable\s*adblock|turn\s*off\s*adblock|adblock\s*detected|you\s*won|free\s*spin|vpn\s*required|watch\s*in\s*hd\s*free)\b/i.test(text);
              var isPauseBanner = includePauseOverlays && (hasAdLink || looksLikeAdWord || (z >= 999 && !el.querySelector('button[aria-label*="play" i], .vjs-big-play-button, .plyr__control--overlaid') && el.querySelector('img, iframe')));

              if (isTransparentShield || hasAdLink || looksLikeAdWord || isPauseBanner || (z >= 2147483000 && !el.querySelector('video'))) {
                if (removeAdNode(el)) removed++;
              }
            }
          } catch (e) {}

          // Auto-click any visible "Skip Ad" button
          try {
            var skipBtns = doc.querySelectorAll('button, [role="button"], .ytp-ad-skip-button, .videoAdUiSkipButton, [class*="skip-ad" i], [class*="skip_ad" i], [aria-label*="skip ad" i]');
            for (var sb = 0; sb < skipBtns.length; sb++) {
              var sTxt = (skipBtns[sb].innerText || skipBtns[sb].getAttribute('aria-label') || '').toLowerCase();
              if (/skip\s*ad|close\s*ad|dismiss/.test(sTxt)) {
                try { skipBtns[sb].click(); removed++; } catch (e) {}
              }
            }
          } catch (e) {}

          // Fast-forward preroll/midroll ad videos safely if player marks itself in ad mode
          try {
            var adPlayer = doc.querySelector('.ad-showing, .vjs-ad-playing, .jw-flag-ads, .ima-ad-container');
            if (adPlayer) {
              var adVids = adPlayer.querySelectorAll('video');
              for (var av = 0; av < adVids.length; av++) {
                try {
                  adVids[av].muted = true;
                  if (isFinite(adVids[av].duration) && adVids[av].duration > 0 && adVids[av].duration < 180) {
                    adVids[av].currentTime = adVids[av].duration;
                  }
                } catch (e) {}
              }
            }
          } catch (e) {}

          // Hook native video pause events to immediately purge any pause-screen ad
          try {
            var vids = doc.querySelectorAll('video');
            for (var v = 0; v < vids.length; v++) {
              if (!vids[v].__kinoPauseHooked) {
                vids[v].__kinoPauseHooked = true;
                vids[v].addEventListener('pause', function() {
                  setTimeout(function() { if (window.__kinoPurgeAds) window.__kinoPurgeAds(true); }, 60);
                  setTimeout(function() { if (window.__kinoPurgeAds) window.__kinoPurgeAds(true); }, 250);
                  setTimeout(function() { if (window.__kinoPurgeAds) window.__kinoPurgeAds(true); }, 650);
                }, true);
              }
            }
          } catch (e) {}
        }
        return removed;
      };

      function startShield() {
        window.__kinoInjectAdCSS(document);
        window.__kinoPurgeAds(window.__kinoUserPaused === true);
        if (!window.__kinoAdObserver && document.documentElement) {
          window.__kinoAdObserver = new MutationObserver(function() {
            if (window.__kinoAdDebounce) return;
            window.__kinoAdDebounce = setTimeout(function() {
              window.__kinoAdDebounce = null;
              window.__kinoPurgeAds(window.__kinoUserPaused === true);
            }, 220);
          });
          try {
            window.__kinoAdObserver.observe(document.documentElement, { childList: true, subtree: true });
          } catch (e) {}
        }
      }

      if (document.documentElement) {
        startShield();
      } else {
        document.addEventListener('DOMContentLoaded', startShield, { once: true });
      }
      window.addEventListener('load', function() {
        setTimeout(function() { window.__kinoPurgeAds(window.__kinoUserPaused === true); }, 250);
      }, { once: true });
    })();
    """#

    static func isOfficialBroadcasterURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        let hosts = [
            "vrt.be", "vrtmax", "canvas.be", "ketnet.be", "sporza.be",
            "vtmgo.be", "vtm.be", "play.tv", "goplay.be", "streamz.be",
            "rtbf.be", "auvio.rtbf.be", "npo.nl", "npostart.nl"
        ]
        return hosts.contains { lower.contains($0) }
    }

    init() {
        Self.ensureWebKitLoaded()
        engineKind = Self.loadedEngine
        isAvailable = (Self.loadedEngine != .unavailable)
        diagnosticInfo = Self.lastDiagnostic
    }

    private static func candidateRoots() -> [String] {
        var roots: [String] = [""]
        let env = ProcessInfo.processInfo.environment
        for key in ["SIMULATOR_RUNTIME_ROOT", "DYLD_ROOT_PATH", "IPHONE_SIMULATOR_ROOT"] {
            if let val = env[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !val.isEmpty,
               !roots.contains(val) {
                roots.append(val)
            }
        }
        return roots
    }

    private static func detectEngine() -> EngineKind {
        if NSClassFromString("WKWebView") != nil {
            return .wkWebView
        }
        if NSClassFromString("UIWebView") != nil {
            return .uiWebView
        }
        return .unavailable
    }

    private static func ensureWebKitLoaded() {
        let existing = detectEngine()
        if existing != .unavailable {
            loadedEngine = existing
            loadAttempted = true
            return
        }
        if loadAttempted { return }
        loadAttempted = true

        let relBinaries = [
            "/System/Library/Frameworks/JavaScriptCore.framework/JavaScriptCore",
            "/System/Library/PrivateFrameworks/WebCore.framework/WebCore",
            "/System/Library/Frameworks/WebKit.framework/WebKit",
            "/System/Library/PrivateFrameworks/WebKit.framework/WebKit",
            "/System/Library/PrivateFrameworks/WebKitLegacy.framework/WebKitLegacy",
            "/System/Library/Frameworks/UIKit.framework/UIKit",
            "/System/Library/PrivateFrameworks/UIKitCore.framework/UIKitCore",
        ]

        let relBundles = [
            "/System/Library/Frameworks/WebKit.framework",
            "/System/Library/PrivateFrameworks/WebKit.framework",
            "/System/Library/PrivateFrameworks/WebKitLegacy.framework",
        ]

        var notes: [String] = []
        let roots = candidateRoots()

        for root in roots {
            for rel in relBinaries {
                let fullPath = root + rel
                let handle = dlopen(fullPath, RTLD_NOW | RTLD_GLOBAL)
                if handle != nil {
                    let found = detectEngine()
                    if found == .wkWebView {
                        loadedEngine = .wkWebView
                        lastDiagnostic = "Loaded \(found.rawValue) via \(fullPath)"
                        return
                    }
                } else if rel.contains("WebKit"), let errPtr = dlerror() {
                    notes.append("\(rel.split(separator: "/").last ?? "WebKit"): \(String(cString: errPtr))")
                }
            }

            for rel in relBundles {
                let fullPath = root + rel
                if let bundle = Bundle(path: fullPath), bundle.load() {
                    let found = detectEngine()
                    if found == .wkWebView {
                        loadedEngine = .wkWebView
                        lastDiagnostic = "Loaded \(found.rawValue) bundle"
                        return
                    }
                }
            }
        }

        let finalEngine = detectEngine()
        loadedEngine = finalEngine
        if finalEngine != .unavailable {
            lastDiagnostic = "Using \(finalEngine.rawValue) fallback"
        } else {
            #if targetEnvironment(simulator)
            let envLabel = "tvOS Simulator"
            #else
            let envLabel = "Apple TV device"
            #endif
            let osVer = ProcessInfo.processInfo.operatingSystemVersionString
            let detail = notes.prefix(2).joined(separator: " · ")
            lastDiagnostic = "\(envLabel) (\(osVer)) — \(detail.isEmpty ? "No WKWebView or UIWebView binary exposed" : detail)"
        }
    }

    /// Creates the underlying WebView without synchronously mutating `@Published` properties
    /// so it is safe to call inside `UIViewRepresentable.makeUIView`.
    func createWebView(frame: CGRect) -> UIView {
        isTornDown = false
        Self.ensureWebKitLoaded()
        let diag = Self.lastDiagnostic

        var createdView: UIView?
        var resolvedEngine: EngineKind = .unavailable
        var resolvedDiagnostic = diag

        if let wkClass = NSClassFromString("WKWebView") as? UIView.Type {
            let config = makeConfiguration()
            if let view = instantiateWKWebView(wkClass: wkClass, frame: frame, config: config) {
                view.backgroundColor = .black
                view.isOpaque = true
                view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                view.translatesAutoresizingMaskIntoConstraints = true

                // Use a standard desktop Safari user agent so streaming pages do not block tvOS.
                let uaSel = NSSelectorFromString("setCustomUserAgent:")
                if view.responds(to: uaSel) {
                    _ = view.perform(uaSel, with: Self.desktopUA as NSString)
                }

                if let scrollView = safeValue(forKey: "scrollView", on: view) as? UIScrollView {
                    scrollView.contentInsetAdjustmentBehavior = .never
                    scrollView.backgroundColor = .black
                }

                createdView = view
                resolvedEngine = .wkWebView
            } else {
                resolvedDiagnostic = "WKWebView failed to initialize on this tvOS build."
            }
        }

        if createdView == nil, let uiClass = NSClassFromString("UIWebView") as? UIView.Type {
            UserDefaults.standard.register(defaults: ["UserAgent": Self.desktopUA])
            let view = uiClass.init(frame: frame)
            view.backgroundColor = .black
            view.isOpaque = true
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.translatesAutoresizingMaskIntoConstraints = true

            safeSetValue(NSNumber(value: true), forKey: "allowsInlineMediaPlayback", on: view)
            safeSetValue(NSNumber(value: false), forKey: "mediaPlaybackRequiresUserAction", on: view)
            safeSetValue(NSNumber(value: true), forKey: "scalesPageToFit", on: view)

            if let scrollView = safeValue(forKey: "scrollView", on: view) as? UIScrollView {
                scrollView.contentInsetAdjustmentBehavior = .never
                scrollView.backgroundColor = .black
            }

            createdView = view
            resolvedEngine = .uiWebView
        }

        if let view = createdView {
            self.webView = view
            Task { @MainActor [weak self] in
                guard let self, !self.isTornDown else { return }
                self.engineKind = resolvedEngine
                self.isAvailable = true
                self.diagnosticInfo = resolvedDiagnostic
            }
            return view
        }

        let fallback = UIView(frame: frame)
        fallback.backgroundColor = UIColor(red: 0.03, green: 0.03, blue: 0.05, alpha: 1)
        Task { @MainActor [weak self] in
            guard let self, !self.isTornDown else { return }
            self.engineKind = .unavailable
            self.isAvailable = false
            self.diagnosticInfo = resolvedDiagnostic
        }
        return fallback
    }

    func stopAndCleanup() {
        isTornDown = true
        pauseSweepTask?.cancel()
        pauseSweepTask = nil
        guard let view = webView else { return }
        performNoArg("stopLoading")
        let loadSel = NSSelectorFromString("loadRequest:")
        if view.responds(to: loadSel), let blank = URL(string: "about:blank") {
            _ = view.perform(loadSel, with: URLRequest(url: blank) as NSURLRequest)
        }
        webView = nil
        lastLoadedURL = nil
    }

    private func makeConfiguration() -> NSObject? {
        guard let configClass = NSClassFromString("WKWebViewConfiguration") as? NSObject.Type else {
            return nil
        }
        let config = configClass.init()

        // Allow inline playback & autoplay without user-gesture lockouts.
        safeSetValue(NSNumber(value: true), forKey: "allowsInlineMediaPlayback", on: config)
        safeSetValue(NSNumber(value: 0), forKey: "mediaTypesRequiringUserActionForPlayback", on: config)

        // Enable JavaScript and prevent popup windows from crashing or hijacking the view.
        if let prefs = safeValue(forKey: "preferences", on: config) as? NSObject {
            safeSetValue(NSNumber(value: true), forKey: "javaScriptEnabled", on: prefs)
            safeSetValue(NSNumber(value: false), forKey: "javaScriptCanOpenWindowsAutomatically", on: prefs)
        }

        // Register document-start zero-ad WKUserScript into main frame AND all player iframes.
        if let ucc = safeValue(forKey: "userContentController", on: config) as? NSObject,
           let scriptClass = NSClassFromString("WKUserScript") as? NSObject.Type {
            let allocSel = NSSelectorFromString("alloc")
            let initSel = NSSelectorFromString("initWithSource:injectionTime:forMainFrameOnly:")
            if let allocMethod = class_getClassMethod(scriptClass, allocSel),
               let initMethod = class_getInstanceMethod(scriptClass, initSel),
               method_getNumberOfArguments(initMethod) == 5 {
                typealias AllocFn = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
                typealias InitScriptFn = @convention(c) (Unmanaged<AnyObject>, Selector, NSString, Int, Bool) -> Unmanaged<AnyObject>?
                let allocFn = unsafeBitCast(method_getImplementation(allocMethod), to: AllocFn.self)
                let initFn = unsafeBitCast(method_getImplementation(initMethod), to: InitScriptFn.self)
                if let allocated = allocFn(scriptClass, allocSel),
                   let initialized = initFn(allocated, initSel, Self.adShieldScript as NSString, 0, false) {
                    let userScript = initialized.takeRetainedValue()
                    let addSel = NSSelectorFromString("addUserScript:")
                    if ucc.responds(to: addSel) {
                        _ = ucc.perform(addSel, with: userScript)
                    }
                }
            }
        }

        return config
    }

    private func instantiateWKWebView(wkClass: UIView.Type, frame: CGRect, config: NSObject?) -> UIView? {
        guard let config else {
            return wkClass.init(frame: frame)
        }
        let allocSel = NSSelectorFromString("alloc")
        let initSel = NSSelectorFromString("initWithFrame:configuration:")
        guard let allocMethod = class_getClassMethod(wkClass, allocSel),
              let initMethod = class_getInstanceMethod(wkClass, initSel),
              method_getNumberOfArguments(initMethod) == 4 else {
            return wkClass.init(frame: frame)
        }
        typealias AllocFn = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        typealias InitFn = @convention(c) (Unmanaged<AnyObject>, Selector, CGRect, AnyObject) -> Unmanaged<AnyObject>?
        let allocFn = unsafeBitCast(method_getImplementation(allocMethod), to: AllocFn.self)
        let initFn = unsafeBitCast(method_getImplementation(initMethod), to: InitFn.self)
        guard let allocated = allocFn(wkClass, allocSel) else {
            return wkClass.init(frame: frame)
        }
        guard let initialized = initFn(allocated, initSel, frame, config) else {
            return nil
        }
        return (initialized.takeRetainedValue() as? UIView) ?? nil
    }

    func load(urlString: String) {
        guard !isTornDown else { return }
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let normalized: String
        if trimmed.contains("://") {
            normalized = trimmed
        } else if trimmed.contains(".") && !trimmed.contains(" ") {
            normalized = "https://\(trimmed)"
        } else {
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            normalized = "https://www.google.com/search?q=\(encoded)"
        }

        guard let url = URL(string: normalized),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "about"].contains(scheme),
              let view = webView else {
            statusMessage = "Enter a valid URL or search query."
            return
        }

        statusMessage = nil
        userPaused = false
        isPlaying = false
        currentURLString = url.absoluteString
        lastLoadedURL = url.absoluteString

        let loadSel = NSSelectorFromString("loadRequest:")
        if view.responds(to: loadSel) {
            let request = URLRequest(url: url) as NSURLRequest
            _ = view.perform(loadSel, with: request)
        }
    }

    func loadIfNeeded(urlString: String) {
        guard !isTornDown, webView != nil else { return }
        if lastLoadedURL == urlString { return }
        load(urlString: urlString)
    }

    func goBack() {
        performNoArg("goBack")
    }

    func goForward() {
        performNoArg("goForward")
    }

    func reload() {
        performNoArg("reload")
    }

    func scrollBy(deltaY: CGFloat) {
        guard let scrollView = webView.flatMap({ safeValue(forKey: "scrollView", on: $0) as? UIScrollView }) else {
            return
        }
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let nextY = min(maxY, max(0, scrollView.contentOffset.y + deltaY))
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: nextY), animated: true)
    }

    func moveCursor(dx: CGFloat, dy: CGFloat) {
        cursorX = min(0.98, max(0.02, cursorX + dx))
        cursorY = min(0.96, max(0.04, cursorY + dy))
    }

    func clickAtCursor() {
        let js = """
        (function() {
          var x = Math.round(window.innerWidth * \(cursorX));
          var y = Math.round(window.innerHeight * \(cursorY));
          var el = document.elementFromPoint(x, y);
          if (!el) return 'none';
          var target = el.closest('a, button, [role="button"], video, input, select') || el;
          if (target.tagName === 'VIDEO') {
            if (target.paused) { target.play().catch(function(){}); } else { target.pause(); }
            return 'video';
          }
          target.click();
          return target.tagName || 'clicked';
        })();
        """
        evaluateJavaScript(js) { [weak self] result, _ in
            Task { @MainActor in
                if let tag = result as? String, tag == "none" {
                    self?.statusMessage = "Nothing clickable under cursor."
                }
            }
        }
    }

    /// Scans the active page for direct HLS (.m3u8) or MP4 streams and hands off to native AVPlayer.
    func extractStreamURL(completion: @escaping @MainActor (String?) -> Void) {
        let js = """
        (function() {
          var isDirect = function(u) {
            return typeof u === 'string' && /^https?:\\/\\//i.test(u) && /\\.(m3u8|mp4)(\\?|#|$)/i.test(u);
          };
          var videos = Array.from(document.querySelectorAll('video'));
          for (var i = 0; i < videos.length; i++) {
            var v = videos[i];
            if (isDirect(v.currentSrc)) return v.currentSrc;
            if (isDirect(v.src)) return v.src;
            var sources = Array.from(v.querySelectorAll('source'));
            for (var j = 0; j < sources.length; j++) {
              if (isDirect(sources[j].src)) return sources[j].src;
            }
          }
          var entries = (window.performance && performance.getEntriesByType)
            ? performance.getEntriesByType('resource')
            : [];
          for (var k = entries.length - 1; k >= 0; k--) {
            if (isDirect(entries[k].name)) return entries[k].name;
          }
          return '';
        })();
        """
        evaluateJavaScript(js) { result, _ in
            let found = (result as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            Task { @MainActor in
                completion((found?.isEmpty == false) ? found : nil)
            }
        }
    }

    /// Runs the zero-ad & pause-screen ad sweeper immediately (safe no-op on official broadcasters).
    func purgeAdsNow(includePauseOverlays: Bool = false) {
        guard !isTornDown, !Self.isOfficialBroadcasterURL(currentURLString) else { return }
        let flag = includePauseOverlays ? "true" : "false"
        let js = """
        (function() {
          if (typeof window.__kinoPurgeAds === 'function') {
            return window.__kinoPurgeAds(\(flag));
          }
          return 0;
        })();
        """
        evaluateJavaScript(js, completion: nil)
    }

    /// Repeatedly sweeps away delayed pause-screen ads right after pausing playback.
    func schedulePauseAdSweep() {
        pauseSweepTask?.cancel()
        guard !isTornDown, !Self.isOfficialBroadcasterURL(currentURLString) else { return }
        pauseSweepTask = Task { [weak self] in
            let delays: [Double] = [0.06, 0.22, 0.55, 1.1, 2.0, 3.2]
            for seconds in delays {
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { return }
                await MainActor.run {
                    guard let self, !self.isTornDown else { return }
                    self.purgeAdsNow(includePauseOverlays: true)
                }
            }
        }
    }

    /// Seeks the active video forward or backward by `seconds` (works with direct `<video>` & iframe players).
    func seekBy(seconds: Double) {
        guard !isTornDown else { return }
        let js = """
        (function() {
          var docs = (typeof window.__kinoCollectDocs === 'function') ? window.__kinoCollectDocs() : [document];
          var delta = \(seconds);
          for (var d = 0; d < docs.length; d++) {
            var vids = docs[d].querySelectorAll('video');
            for (var i = 0; i < vids.length; i++) {
              var v = vids[i];
              if (v.readyState >= 1) {
                var dur = isFinite(v.duration) && v.duration > 0 ? v.duration : (v.currentTime + 600);
                v.currentTime = Math.max(0, Math.min(dur, v.currentTime + delta));
                return 'seeked';
              }
            }
          }
          var frames = document.querySelectorAll('iframe');
          for (var f = 0; f < frames.length; f++) {
            var win = frames[f].contentWindow;
            if (!win) continue;
            try { win.postMessage({ method: 'seekBy', seconds: delta }, '*'); } catch (e) {}
            try { win.postMessage({ type: 'SEEK_BY', seconds: delta }, '*'); } catch (e) {}
          }
          return 'none';
        })();
        """
        evaluateJavaScript(js, completion: nil)
    }

    /// Injects full zero-ad shield + smart autoplay MutationObserver (respects user pauses).
    /// Skipped on official broadcaster SPAs (VRT MAX, VTM GO, Play, etc.) to prevent player crashes.
    func injectPopupBlocker() {
        guard !isTornDown, !Self.isOfficialBroadcasterURL(currentURLString) else { return }
        evaluateJavaScript(Self.adShieldScript, completion: nil)
        let js = """
        (function() {
          if (!window.__kinoBrowserShield) {
            window.__kinoBrowserShield = true;
            window.__kinoUserPaused = false;
          }

          if (typeof window.__kinoPurgeAds === 'function') {
            window.__kinoPurgeAds(window.__kinoUserPaused === true);
          }

          if (typeof window.__kinoCollectDocs !== 'function') {
            window.__kinoCollectDocs = function() {
              var docs = [document];
              var frames = document.querySelectorAll('iframe');
              for (var i = 0; i < frames.length; i++) {
                try {
                  if (frames[i].contentDocument) docs.push(frames[i].contentDocument);
                } catch (e) {}
              }
              return docs;
            };
          }

          window.__kinoRealClick = function(el) {
            if (!el) return;
            try {
              var rect = el.getBoundingClientRect();
              var opts = { bubbles: true, cancelable: true, view: window, clientX: rect.left + rect.width / 2, clientY: rect.top + rect.height / 2 };
              el.dispatchEvent(new MouseEvent('pointerdown', opts));
              el.dispatchEvent(new MouseEvent('mousedown', opts));
              el.dispatchEvent(new MouseEvent('pointerup', opts));
              el.dispatchEvent(new MouseEvent('mouseup', opts));
              if (typeof el.click === 'function') el.click();
            } catch (e) {
              try { if (typeof el.click === 'function') el.click(); } catch (e2) {}
            }
          };

          window.__kinoIsSafePlayButton = function(el) {
            if (!el || el.nodeType !== 1) return false;
            var meta = ((el.getAttribute('aria-label') || '') + ' ' + (el.getAttribute('title') || '') + ' ' + (el.className || '') + ' ' + (el.innerText || '')).toLowerCase();
            if (/ad|promo|download|share|close|dismiss|skip|next|prev|back|mute|volume|fullscreen|setting|subtit|caption|server|source|login|signup/.test(meta)) {
              return false;
            }
            var r = el.getBoundingClientRect();
            return r.width >= 20 && r.height >= 20;
          };

          window.__kinoForcePlay = function() {
            if (window.__kinoUserPaused) return 'user-paused';
            var docs = window.__kinoCollectDocs();

            // 1. Check if any video is already actively playing
            for (var d = 0; d < docs.length; d++) {
              var vids = docs[d].querySelectorAll('video');
              for (var i = 0; i < vids.length; i++) {
                var v = vids[i];
                if (!v.paused && !v.ended && v.readyState >= 2) {
                  return 'playing';
                }
              }
            }

            // 2. Directly force paused video elements to play (unmuted first, muted fallback)
            for (var d2 = 0; d2 < docs.length; d2++) {
              var vids2 = docs[d2].querySelectorAll('video');
              for (var j = 0; j < vids2.length; j++) {
                var vid = vids2[j];
                vid.autoplay = true;
                vid.playsInline = true;
                try { vid.setAttribute('playsinline', ''); } catch (e) {}
                if (vid.paused && !vid.ended) {
                  var p = null;
                  try { p = vid.play(); } catch (e) {}
                  if (p && typeof p.catch === 'function') {
                    p.catch(function() {
                      if (!window.__kinoUserPaused) {
                        vid.muted = true;
                        try { vid.play().catch(function(){}); } catch (e2) {}
                      }
                    });
                  }
                  return 'started';
                }
              }
            }

            // 3. Click known big-play overlays across all player engines
            var selectors = [
              '.vjs-big-play-button',
              '.plyr__control--overlaid',
              '.jw-icon-display',
              '.art-state',
              '.art-icon-play',
              '.dplayer-play-icon',
              '.shaka-play-button',
              '.fp-play',
              '.clappr-play-button',
              '.big-play-button',
              '.play-button',
              '.play-btn',
              '.btn-play',
              '[data-action="play" i]',
              '[data-testid*="play" i]',
              'button[aria-label*="play" i]',
              '[role="button"][aria-label*="play" i]',
              'button.play'
            ];
            for (var d3 = 0; d3 < docs.length; d3++) {
              for (var k = 0; k < selectors.length; k++) {
                var candidates = docs[d3].querySelectorAll(selectors[k]);
                for (var c = 0; c < candidates.length; c++) {
                  var btn = candidates[c];
                  if (window.__kinoIsSafePlayButton(btn)) {
                    window.__kinoRealClick(btn);
                    return 'clicked';
                  }
                }
              }
            }

            // 4. Smart center-screen play overlay fallback
            try {
              var center = document.elementFromPoint(Math.round(window.innerWidth / 2), Math.round(window.innerHeight / 2));
              if (center) {
                var target = center.closest('button, [role="button"], .play, [class*="play" i]');
                if (target && window.__kinoIsSafePlayButton(target)) {
                  window.__kinoRealClick(target);
                  return 'clicked-center';
                }
              }
            } catch (e) {}

            // 5. Hint embedded cross-origin iframes via safe postMessage APIs
            try {
              var iframes = document.querySelectorAll('iframe');
              for (var f = 0; f < iframes.length; f++) {
                var win = iframes[f].contentWindow;
                if (!win) continue;
                try { win.postMessage({ event: 'command', func: 'playVideo', args: '' }, '*'); } catch (e) {}
                try { win.postMessage(JSON.stringify({ event: 'command', func: 'playVideo', args: '' }), '*'); } catch (e) {}
                try { win.postMessage({ method: 'play' }, '*'); } catch (e) {}
                try { win.postMessage({ type: 'PLAY' }, '*'); } catch (e) {}
              }
            } catch (e) {}

            return 'idle';
          };

          if (!window.__kinoForceObserver && document.documentElement) {
            window.__kinoForceObserver = new MutationObserver(function() {
              if (window.__kinoUserPaused) return;
              if (window.__kinoObserveTimer) return;
              window.__kinoObserveTimer = setTimeout(function() {
                window.__kinoObserveTimer = null;
                if (!window.__kinoUserPaused && typeof window.__kinoForcePlay === 'function') {
                  window.__kinoForcePlay();
                }
              }, 350);
            });
            try {
              window.__kinoForceObserver.observe(document.documentElement, { childList: true, subtree: true });
            } catch (e) {}
          }
        })();
        """
        evaluateJavaScript(js, completion: nil)
    }

    /// Aggressively forces embedded movies, TV shows, and streams to start playing without pausing active videos.
    func autoTriggerPlay() {
        guard !isTornDown, !userPaused, !Self.isOfficialBroadcasterURL(currentURLString) else { return }
        injectPopupBlocker()
        let js = """
        (function() {
          if (typeof window.__kinoForcePlay === 'function') {
            return window.__kinoForcePlay();
          }
          return 'idle';
        })();
        """
        evaluateJavaScript(js) { [weak self] result, _ in
            guard let state = result as? String else { return }
            Task { @MainActor in
                if state == "playing" || state == "started" {
                    self?.isPlaying = true
                }
            }
        }
    }

    /// Reliably toggles Pause / Play for both direct `<video>` tags and embedded players (respecting user choice).
    func togglePlayPause() {
        injectPopupBlocker()
        let targetPause = isPlaying
        let js = """
        (function() {
          var docs = (typeof window.__kinoCollectDocs === 'function') ? window.__kinoCollectDocs() : [document];
          var videos = [];
          for (var d = 0; d < docs.length; d++) {
            var found = docs[d].querySelectorAll('video');
            for (var i = 0; i < found.length; i++) videos.push(found[i]);
          }

          if (videos.length > 0) {
            var anyPlaying = videos.some(function(v) { return !v.paused && !v.ended; });
            if (anyPlaying) {
              window.__kinoUserPaused = true;
              for (var j = 0; j < videos.length; j++) {
                try { videos[j].pause(); } catch (e) {}
              }
              return 'paused';
            } else {
              window.__kinoUserPaused = false;
              var v = videos[0];
              try { v.muted = false; } catch (e) {}
              var p = null;
              try { p = v.play(); } catch (e) {}
              if (p && typeof p.catch === 'function') {
                p.catch(function() {
                  v.muted = true;
                  try { v.play().catch(function(){}); } catch (e2) {}
                });
              }
              return 'playing';
            }
          }

          // Fallback for custom / iframe players when <video> isn't directly accessible
          var wantPause = \(targetPause ? "true" : "false");
          window.__kinoUserPaused = wantPause;
          var playSelectors = wantPause
            ? ['button[aria-label*="pause" i]', '[role="button"][aria-label*="pause" i]', '.vjs-play-control.vjs-playing', '.plyr__controls [data-plyr="play"]', '.jw-icon-playback', '.art-control-playAndPause', '.dplayer-play-icon']
            : ['.vjs-big-play-button', '.plyr__control--overlaid', '.jw-icon-display', '.big-play-button', '.play-button', 'button[aria-label*="play" i]', '[role="button"][aria-label*="play" i]', '.vjs-play-control', '.plyr__controls [data-plyr="play"]', '.jw-icon-playback', '.art-control-playAndPause', '.dplayer-play-icon'];

          for (var d2 = 0; d2 < docs.length; d2++) {
            for (var s = 0; s < playSelectors.length; s++) {
              var el = docs[d2].querySelector(playSelectors[s]);
              if (el && typeof window.__kinoRealClick === 'function') {
                window.__kinoRealClick(el);
                return wantPause ? 'paused' : 'playing';
              }
            }
          }

          // PostMessage API toggle for cross-origin iframes
          var iframes = document.querySelectorAll('iframe');
          for (var f = 0; f < iframes.length; f++) {
            var win = iframes[f].contentWindow;
            if (!win) continue;
            var fn = wantPause ? 'pauseVideo' : 'playVideo';
            var meth = wantPause ? 'pause' : 'play';
            try { win.postMessage({ event: 'command', func: fn, args: '' }, '*'); } catch (e) {}
            try { win.postMessage(JSON.stringify({ event: 'command', func: fn, args: '' }), '*'); } catch (e) {}
            try { win.postMessage({ method: meth }, '*'); } catch (e) {}
            try { win.postMessage({ type: wantPause ? 'PAUSE' : 'PLAY' }, '*'); } catch (e) {}
          }

          // Last resort: tap center of viewport
          try {
            var center = document.elementFromPoint(Math.round(window.innerWidth / 2), Math.round(window.innerHeight / 2));
            if (center && typeof window.__kinoRealClick === 'function') {
              window.__kinoRealClick(center);
            }
          } catch (e) {}

          return wantPause ? 'paused' : 'playing';
        })();
        """
        evaluateJavaScript(js) { [weak self] result, _ in
            guard let state = result as? String else { return }
            Task { @MainActor in
                guard let self, !self.isTornDown else { return }
                if state == "paused" {
                    self.userPaused = true
                    self.isPlaying = false
                    self.purgeAdsNow(includePauseOverlays: true)
                    self.schedulePauseAdSweep()
                } else if state == "playing" {
                    self.pauseSweepTask?.cancel()
                    self.userPaused = false
                    self.isPlaying = true
                    self.purgeAdsNow(includePauseOverlays: false)
                }
            }
        }
    }

    func refreshMetadata() {
        guard !isTornDown, let view = webView, view.window != nil else { return }
        if let url = safeValue(forKey: "URL", on: view) as? URL {
            currentURLString = url.absoluteString
        } else if let req = safeValue(forKey: "request", on: view) as? NSURLRequest,
                  let url = req.url {
            currentURLString = url.absoluteString
        }

        if let title = safeValue(forKey: "title", on: view) as? String, !title.isEmpty {
            pageTitle = title
        }

        if let back = safeValue(forKey: "canGoBack", on: view) as? Bool {
            canGoBack = back
        }
        if let fwd = safeValue(forKey: "canGoForward", on: view) as? Bool {
            canGoForward = fwd
        }

        // Do not run aggressive JS polling or DOM MutationObservers on official broadcaster SPAs (e.g. VRT MAX)
        // because they use heavy React/DRM/EME players where injected scripts can trigger WebContent crashes.
        guard !Self.isOfficialBroadcasterURL(currentURLString) else { return }

        injectPopupBlocker()

        // Keep Play/Pause HUD state synced with actual <video> playback state
        let stateJS = """
        (function() {
          var docs = (typeof window.__kinoCollectDocs === 'function') ? window.__kinoCollectDocs() : [document];
          for (var d = 0; d < docs.length; d++) {
            var vids = docs[d].querySelectorAll('video');
            for (var i = 0; i < vids.length; i++) {
              if (!vids[i].paused && !vids[i].ended && vids[i].readyState >= 2) return 'playing';
              if (vids[i].paused) return 'paused';
            }
          }
          return 'unknown';
        })();
        """
        evaluateJavaScript(stateJS) { [weak self] result, _ in
            guard let state = result as? String, state != "unknown" else { return }
            Task { @MainActor [weak self] in
                guard let self, !self.isTornDown else { return }
                self.isPlaying = (state == "playing")
            }
        }
    }

    private func evaluateJavaScript(_ script: String, completion: ((Any?, Error?) -> Void)?) {
        guard !isTornDown, let view = webView, view.window != nil else {
            completion?(nil, nil)
            return
        }
        let sel = NSSelectorFromString("evaluateJavaScript:completionHandler:")
        if let method = class_getInstanceMethod(type(of: view), sel),
           method_getNumberOfArguments(method) == 4 {
            // Use AnyObject? (exact ObjC `id _Nullable`) to match WKWebView's IMP signature safely on ARM64.
            typealias EvalBlock = @convention(block) (AnyObject?, NSError?) -> Void
            typealias EvalFn = @convention(c) (AnyObject, Selector, NSString, EvalBlock?) -> Void
            let fn = unsafeBitCast(method_getImplementation(method), to: EvalFn.self)
            let block: EvalBlock?
            if let handler = completion {
                block = { [weak self] (value: AnyObject?, error: NSError?) in
                    Task { @MainActor in
                        guard let self, !self.isTornDown else { return }
                        handler(value, error)
                    }
                }
            } else {
                block = nil
            }
            fn(view, sel, script as NSString, block)
            return
        }

        // Legacy UIWebView fallback on tvOS
        let legacySel = NSSelectorFromString("stringByEvaluatingJavaScriptFromString:")
        if view.responds(to: legacySel) {
            let result = view.perform(legacySel, with: script as NSString)?.takeUnretainedValue() as? String
            completion?(result, nil)
            return
        }

        completion?(nil, nil)
    }

    private func performNoArg(_ selectorName: String) {
        guard let view = webView else { return }
        let sel = NSSelectorFromString(selectorName)
        if view.responds(to: sel) {
            _ = view.perform(sel)
        }
    }

    private func safeValue(forKey key: String, on object: NSObject) -> Any? {
        let getter = NSSelectorFromString(key)
        guard object.responds(to: getter) else { return nil }
        return object.value(forKey: key)
    }

    private func safeSetValue(_ value: Any, forKey key: String, on object: NSObject) {
        guard key.count > 0 else { return }
        let capitalized = key.prefix(1).uppercased() + key.dropFirst()
        let setter = NSSelectorFromString("set\(capitalized):")
        guard object.responds(to: setter) else { return }
        object.setValue(value, forKey: key)
    }
}

private struct DynamicWKWebViewContainer: UIViewRepresentable {
    let controller: DynamicWebBrowserController
    let initialURL: String

    private var defaultFrame: CGRect {
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            return scene.coordinateSpace.bounds
        }
        return CGRect(x: 0, y: 0, width: 1920, height: 1080)
    }

    func makeUIView(context: Context) -> UIView {
        let view = controller.createWebView(frame: defaultFrame)
        let target = initialURL
        Task { @MainActor in
            controller.loadIfNeeded(urlString: target)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        // Navigation is driven explicitly by the controller.
    }
}

private struct BrowserBookmark: Identifiable {
    let id: String
    let label: String
    let url: String
}

private enum BrowserFocusTarget: Hashable {
    case screen
    case back
    case seekBack
    case playPause
    case seekForward
    case switchServer
    case markWatched
    case cursorToggle
    case hdPlayer
    case controlsToggle
}

struct BrowserView: View {
    @Environment(LibraryStore.self) private var library
    let initialURL: String?
    let onPlayStream: (PlayableStream) -> Void
    var onClose: (() -> Void)? = nil

    @StateObject private var controller = DynamicWebBrowserController()
    @State private var addressText = ""
    @State private var showControls = false
    @State private var showTheaterHUD = true
    @State private var syncTask: Task<Void, Never>?
    @State private var autoPlayTask: Task<Void, Never>?
    @State private var hudHideTask: Task<Void, Never>?
    @State private var flashIcon: String?
    @State private var flashLabel: String?
    @State private var flashDetail: String?
    @State private var flashTask: Task<Void, Never>?
    @FocusState private var browserFocus: BrowserFocusTarget?

    private var bookmarks: [BrowserBookmark] {
        [
            BrowserBookmark(id: "kino", label: "Kino Web", url: library.serverURL),
            BrowserBookmark(id: "tim", label: "Sports", url: "https://tim-streams.com/"),
            BrowserBookmark(id: "offside", label: "Offside", url: "https://offside.st/"),
            BrowserBookmark(id: "vrt", label: "VRT MAX", url: "https://www.vrt.be/vrtmax/kijk/"),
            BrowserBookmark(id: "vtm", label: "VTM GO", url: "https://www.vtmgo.be/vtmgo/live-kijken/vtm"),
            BrowserBookmark(id: "play", label: "Play", url: "https://www.play.tv/"),
            BrowserBookmark(id: "google", label: "Google", url: "https://www.google.com/"),
        ]
    }

    private var startURL: String {
        if let initialURL, !initialURL.isEmpty { return initialURL }
        return library.serverURL
    }

    private var isActiveTheater: Bool {
        isTheaterURL(initialURL)
    }

    private var isOfficialBroadcaster: Bool {
        DynamicWebBrowserController.isOfficialBroadcasterURL(controller.currentURLString.isEmpty ? startURL : controller.currentURLString)
    }

    private func isTheaterURL(_ raw: String?) -> Bool {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        if raw == library.serverURL { return false }
        let lower = raw.lowercased()
        return lower.contains("player.vidfast.vc")
            || lower.contains("player.anthra.to")
            || lower.contains("/embed")
            || lower.contains("embed.")
            || lower.contains("tim-streams")
            || lower.contains("offside.st")
            || lower.contains("vrt.be/vrtmax")
            || lower.contains("vtmgo.be")
            || lower.contains("play.tv")
            || lower.contains(".m3u8")
            || lower.contains(".mp4")
    }

    private func triggerFlash(icon: String, label: String, detail: String? = nil) {
        flashTask?.cancel()
        withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
            flashIcon = icon
            flashLabel = label
            flashDetail = detail
        }
        flashTask = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.24)) {
                    flashIcon = nil
                    flashLabel = nil
                    flashDetail = nil
                }
            }
        }
    }

    private func performTogglePlayPause() {
        let wasPlaying = controller.isPlaying && !controller.userPaused
        controller.togglePlayPause()
        if wasPlaying {
            triggerFlash(
                icon: "pause.fill",
                label: "PAUSED",
                detail: isOfficialBroadcaster ? nil : "AD SHIELD ACTIVE"
            )
            withAnimation(.easeOut(duration: 0.18)) { showTheaterHUD = true }
            hudHideTask?.cancel()
        } else {
            triggerFlash(icon: "play.fill", label: "PLAYING")
            scheduleHUDHide()
        }
    }

    private func performSeek(by seconds: Double) {
        controller.seekBy(seconds: seconds)
        triggerFlash(
            icon: seconds < 0 ? "gobackward.15" : "goforward.15",
            label: seconds < 0 ? "-15 SEC" : "+15 SEC"
        )
        scheduleHUDHide()
    }

    private func scheduleHUDHide() {
        hudHideTask?.cancel()
        guard isActiveTheater, !showControls, !controller.cursorEnabled else { return }
        hudHideTask = Task {
            try? await Task.sleep(for: .seconds(5.0))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard controller.isPlaying, !controller.userPaused, browserFocus == .screen else { return }
                withAnimation(.easeOut(duration: 0.28)) {
                    showTheaterHUD = false
                }
            }
        }
    }

    private func handoffNativeStream() {
        controller.extractStreamURL { found in
            if let found,
               let stream = PlayableStream(
                title: controller.pageTitle.isEmpty ? "Live Broadcast" : controller.pageTitle,
                subtitle: "HD Player",
                urlString: found,
                isLive: true
               ) {
                onPlayStream(stream)
            } else {
                triggerFlash(icon: "exclamationmark.circle", label: "PRESS PLAY FIRST")
                controller.statusMessage = "No direct HD stream detected yet. Press Play on the video first."
            }
        }
    }

    private func switchTheaterServer() {
        guard let session = library.activeTheaterSession else { return }

        if session.candidates.count > 1 {
            let nextIdx = (session.activeCandidateIndex + 1) % session.candidates.count
            let nextCand = session.candidates[nextIdx]
            library.activeTheaterSession = TheaterSession(
                primaryURL: session.primaryURL,
                alternateURL: session.alternateURL,
                title: session.title,
                subtitle: session.subtitle,
                mediaItem: session.mediaItem,
                season: session.season,
                episode: session.episode,
                episodeTitle: session.episodeTitle,
                durationSeconds: session.durationSeconds,
                isBackupActive: nextCand.isBackup,
                candidates: session.candidates,
                activeCandidateIndex: nextIdx,
                episodeStillUrl: session.episodeStillUrl
            )
            addressText = nextCand.urlString
            controller.statusMessage = "Switched to \(nextCand.label)"
            triggerFlash(icon: "arrow.triangle.2.circlepath", label: nextCand.label.uppercased(), detail: "AD SHIELD ACTIVE")
            controller.load(urlString: nextCand.urlString)
            scheduleAutoPlay()
            return
        }

        guard let alt = session.alternateURL else { return }
        let target = session.isBackupActive ? session.primaryURL : alt
        library.activeTheaterSession = TheaterSession(
            primaryURL: session.primaryURL,
            alternateURL: session.alternateURL,
            title: session.title,
            subtitle: session.subtitle,
            mediaItem: session.mediaItem,
            season: session.season,
            episode: session.episode,
            episodeTitle: session.episodeTitle,
            durationSeconds: session.durationSeconds,
            isBackupActive: !session.isBackupActive,
            candidates: session.candidates,
            activeCandidateIndex: session.activeCandidateIndex,
            episodeStillUrl: session.episodeStillUrl
        )
        addressText = target
        triggerFlash(icon: "arrow.triangle.2.circlepath", label: !session.isBackupActive ? "BACKUP SERVER" : "PRIMARY SERVER")
        controller.load(urlString: target)
        scheduleAutoPlay()
    }

    private func markSessionWatched() {
        guard let session = library.activeTheaterSession,
              let media = session.mediaItem else { return }
        library.upsertProgress(
            item: media,
            season: session.season,
            episode: session.episode,
            episodeTitle: session.episodeTitle,
            position: session.durationSeconds,
            duration: session.durationSeconds,
            completed: true,
            episodeStillUrl: session.episodeStillUrl
        )
        triggerFlash(icon: "checkmark.circle.fill", label: "MARKED WATCHED")
        controller.statusMessage = "Marked as watched."
    }

    private func scheduleAutoPlay() {
        autoPlayTask?.cancel()
        // Never run aggressive auto-click/MutationObserver loops on official broadcaster SPAs like VRT MAX.
        if DynamicWebBrowserController.isOfficialBroadcasterURL(addressText.isEmpty ? startURL : addressText) {
            return
        }
        autoPlayTask = Task {
            let delays: [Double] = [0.7, 1.5, 2.6, 4.0, 5.8, 7.8]
            for seconds in delays {
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { return }
                let shouldStop = await MainActor.run { () -> Bool in
                    if controller.userPaused || controller.isPlaying || DynamicWebBrowserController.isOfficialBroadcasterURL(controller.currentURLString) {
                        return true
                    }
                    controller.purgeAdsNow(includePauseOverlays: false)
                    controller.autoTriggerPlay()
                    return false
                }
                if shouldStop { return }
            }
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            if controller.isAvailable {
                DynamicWKWebViewContainer(controller: controller, initialURL: startURL)
                    .ignoresSafeArea()
                    .overlay {
                        if controller.cursorEnabled {
                            GeometryReader { geo in
                                Circle()
                                    .fill(KinoTheme.gold)
                                    .frame(width: 22, height: 22)
                                    .overlay(Circle().stroke(Color.black.opacity(0.85), lineWidth: 3))
                                    .shadow(color: .black.opacity(0.65), radius: 6)
                                    .position(
                                        x: geo.size.width * controller.cursorX,
                                        y: geo.size.height * controller.cursorY
                                    )
                                    .allowsHitTesting(false)
                            }
                            .ignoresSafeArea()
                        }
                    }

                // Full-screen focusable playback toggle surface in theater mode:
                // Select the movie screen & click Select on the Apple TV Remote to Pause / Play cleanly.
                if isActiveTheater && !showControls && !controller.cursorEnabled {
                    Button {
                        performTogglePlayPause()
                    } label: {
                        ZStack {
                            Color.clear
                                .contentShape(Rectangle())

                            // Subtle paused scrim & Play prompt when user paused playback
                            if controller.userPaused && flashIcon == nil {
                                VStack(spacing: 12) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.black.opacity(0.65))
                                            .frame(width: 96, height: 96)
                                        Circle()
                                            .strokeBorder(
                                                browserFocus == .screen ? Color.white : Color.white.opacity(0.35),
                                                lineWidth: browserFocus == .screen ? 3 : 1.5
                                            )
                                            .frame(width: 96, height: 96)
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 36, weight: .bold))
                                            .foregroundStyle(.white)
                                            .offset(x: 3)
                                    }
                                    Text("PAUSED · CLICK TO RESUME")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .tracking(1.8)
                                        .foregroundStyle(.white.opacity(0.92))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 6)
                                        .background(Color.black.opacity(0.62), in: Capsule())
                                }
                                .shadow(color: .black.opacity(0.65), radius: 24)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea()
                    }
                    .buttonStyle(KinoSilentScreenToggleStyle())
                    .focused($browserFocus, equals: .screen)
                    .zIndex(5)
                }
            } else {
                VStack(spacing: 22) {
                    Image(systemName: "play.rectangle.on.rectangle")
                        .font(.system(size: 56))
                        .foregroundStyle(KinoTheme.textMuted)
                    Text("Web video engine unavailable on this tvOS build")
                        .font(.title2.bold())
                        .foregroundStyle(KinoTheme.textPrimary)
                    Text("This tvOS version restricts embedded web video playback. Live TV channels and HD sports streams still play directly in the built-in HD player.")
                        .font(.callout)
                        .foregroundStyle(KinoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 820)
                    Text("Movies & shows also play instantly at kino-studio-3498.ai.studio on iPhone, Mac, or any browser.")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KinoTheme.accentSoft)
                        .multilineTextAlignment(.center)
                    if !controller.diagnosticInfo.isEmpty {
                        Text(controller.diagnosticInfo)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(KinoTheme.textMuted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 920)
                    }
                    if let onClose {
                        Button {
                            onClose()
                        } label: {
                            Label("Go Back to Kino", systemImage: "chevron.left")
                        }
                        .buttonStyle(KinoPrimaryPillButtonStyle())
                        .padding(.top, 8)
                    }
                }
                .padding(60)
            }

            // Center sculpted glass flash indicator (Pause / Play / ±15s / Server Switch)
            if let icon = flashIcon, let label = flashLabel {
                VStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 42, weight: .bold))
                        .foregroundStyle(.white)
                    Text(label)
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .tracking(2.0)
                        .foregroundStyle(.white)
                    if let detail = flashDetail {
                        Text(detail)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .tracking(1.6)
                            .foregroundStyle(KinoTheme.emerald)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 28)
                .kinoPanel(cornerRadius: 26)
                .shadow(color: .black.opacity(0.78), radius: 36, y: 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
                .zIndex(30)
            }

            if showControls && controller.isAvailable {
                VStack(spacing: 14) {
                    // Navigation + address bar
                    HStack(spacing: 12) {
                        if let onClose {
                            Button { onClose() } label: {
                                Label("Go Back", systemImage: "chevron.left")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                        }

                        Button { controller.goBack() } label: {
                            Image(systemName: "arrow.left")
                        }
                        .buttonStyle(.bordered)
                        .disabled(!controller.canGoBack)

                        Button { controller.goForward() } label: {
                            Image(systemName: "arrow.right")
                        }
                        .buttonStyle(.bordered)
                        .disabled(!controller.canGoForward)

                        Button { controller.reload() } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)

                        TextField("Enter URL or search…", text: $addressText)
                            .onSubmit {
                                controller.load(urlString: addressText)
                            }

                        Button("Go") {
                            controller.load(urlString: addressText)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(KinoTheme.accent)

                        Button {
                            handoffNativeStream()
                        } label: {
                            Label("HD Player", systemImage: "play.circle.fill")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            controller.cursorEnabled.toggle()
                        } label: {
                            Image(systemName: controller.cursorEnabled ? "cursorarrow.click" : "hand.tap")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            showControls = false
                            showTheaterHUD = true
                            browserFocus = isActiveTheater && !controller.cursorEnabled ? .screen : .back
                        } label: {
                            Image(systemName: "eye.slash")
                        }
                        .buttonStyle(.bordered)
                    }

                    // Bookmarks + Siri Remote quick actions
                    HStack(spacing: 12) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(bookmarks) { bm in
                                    Button(bm.label) {
                                        addressText = bm.url
                                        controller.load(urlString: bm.url)
                                    }
                                    .buttonStyle(.bordered)
                                    .font(.caption)
                                }
                            }
                        }

                        Spacer()

                        HStack(spacing: 8) {
                            Button("Up") { controller.moveCursor(dx: 0, dy: -0.07) }
                            Button("Down") { controller.moveCursor(dx: 0, dy: 0.07) }
                            Button("Left") { controller.moveCursor(dx: -0.07, dy: 0) }
                            Button("Right") { controller.moveCursor(dx: 0.07, dy: 0) }
                            Button("Click") { controller.clickAtCursor() }
                                .buttonStyle(.borderedProminent)
                                .tint(KinoTheme.gold)
                                .foregroundStyle(.black)
                            Button("Scroll ↓") { controller.scrollBy(deltaY: 420) }
                            Button("Scroll ↑") { controller.scrollBy(deltaY: -420) }
                        }
                        .buttonStyle(.bordered)
                        .font(.caption2)
                    }

                    if let status = controller.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 22)
                .background(Color(hex: "#07080B").opacity(0.94))
                .zIndex(40)
            } else if controller.isAvailable && (showTheaterHUD || controller.cursorEnabled || controller.userPaused) {
                // Sleek floating theater HUD — explicit Go Back, metadata badge, remote controls & ad shield indicator
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        if let onClose {
                            Button {
                                onClose()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 16, weight: .bold))
                                    Text("Go Back")
                                        .font(.system(size: 16, weight: .semibold))
                                }
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                            .focused($browserFocus, equals: .back)
                        }

                        if let session = library.activeTheaterSession {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.title)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    if let subtitle = session.subtitle, !subtitle.isEmpty {
                                        Text(subtitle)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(KinoTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    if !isOfficialBroadcaster {
                                        HStack(spacing: 4) {
                                            Image(systemName: "shield.checkmark.fill")
                                                .font(.system(size: 11, weight: .bold))
                                            Text("Ad Shield")
                                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        }
                                        .foregroundStyle(KinoTheme.emerald)
                                    }
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .kinoPanel(cornerRadius: 16)
                        }

                        Spacer()

                        HStack(spacing: 9) {
                            Button {
                                performSeek(by: -15)
                            } label: {
                                Image(systemName: "gobackward.15")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                            .focused($browserFocus, equals: .seekBack)

                            Button {
                                performTogglePlayPause()
                            } label: {
                                Label(
                                    controller.userPaused ? "Resume" : (controller.isPlaying ? "Pause" : "Play"),
                                    systemImage: (controller.isPlaying && !controller.userPaused) ? "pause.fill" : "play.fill"
                                )
                                .font(.system(size: 15, weight: .semibold))
                            }
                            .buttonStyle(KinoPrimaryPillButtonStyle())
                            .focused($browserFocus, equals: .playPause)

                            Button {
                                performSeek(by: 15)
                            } label: {
                                Image(systemName: "goforward.15")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                            .focused($browserFocus, equals: .seekForward)

                            if let session = library.activeTheaterSession,
                               session.candidates.count > 1 || session.alternateURL != nil {
                                let nextLabel: String = {
                                    if session.candidates.count > 1 {
                                        let nextIdx = (session.activeCandidateIndex + 1) % session.candidates.count
                                        return session.candidates[nextIdx].label
                                    }
                                    return session.isBackupActive ? "Primary" : "Backup"
                                }()
                                Button {
                                    switchTheaterServer()
                                } label: {
                                    Label(nextLabel, systemImage: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .buttonStyle(KinoGlassPillButtonStyle())
                                .focused($browserFocus, equals: .switchServer)
                            }

                            if let session = library.activeTheaterSession, session.mediaItem != nil {
                                Button {
                                    markSessionWatched()
                                } label: {
                                    Image(systemName: "checkmark.circle")
                                        .font(.system(size: 17, weight: .semibold))
                                }
                                .buttonStyle(KinoGlassPillButtonStyle())
                                .focused($browserFocus, equals: .markWatched)
                            }

                            Button {
                                controller.cursorEnabled.toggle()
                                if controller.cursorEnabled {
                                    triggerFlash(icon: "cursorarrow.click", label: "CURSOR MODE")
                                } else {
                                    triggerFlash(icon: "hand.tap.fill", label: "CLICK TO PAUSE")
                                    browserFocus = .screen
                                }
                            } label: {
                                Image(systemName: controller.cursorEnabled ? "cursorarrow.click" : "hand.tap")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                            .focused($browserFocus, equals: .cursorToggle)

                            Button {
                                handoffNativeStream()
                            } label: {
                                Label("HD", systemImage: "play.circle.fill")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                            .focused($browserFocus, equals: .hdPlayer)

                            Button {
                                showControls = true
                            } label: {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .buttonStyle(KinoGlassPillButtonStyle())
                            .focused($browserFocus, equals: .controlsToggle)
                        }
                    }
                    .padding(.horizontal, 36)
                    .padding(.top, 28)
                    .padding(.bottom, 18)
                    .background(
                        LinearGradient(
                            colors: [Color.black.opacity(0.84), Color.black.opacity(0.42), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea(edges: .top)
                    )
                }
                .focusSection()
                .zIndex(20)
                .transition(.opacity.animation(.easeOut(duration: 0.22)))
            }
        }
        .onAppear {
            let theater = isTheaterURL(initialURL)
            let isBroadcaster = DynamicWebBrowserController.isOfficialBroadcasterURL(startURL)
            addressText = startURL
            showControls = !theater
            showTheaterHUD = true
            controller.cursorEnabled = isBroadcaster
            if theater && !isBroadcaster {
                scheduleAutoPlay()
                scheduleHUDHide()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(120))
                    browserFocus = .screen
                }
            }
            syncTask?.cancel()
            syncTask = Task {
                // Allow initial WebContent bootstrap before reading metadata
                try? await Task.sleep(for: .seconds(1.8))
                while !Task.isCancelled {
                    await MainActor.run {
                        controller.refreshMetadata()
                    }
                    try? await Task.sleep(for: .seconds(1.8))
                }
            }
        }
        .onChange(of: initialURL) { _, next in
            if let next, !next.isEmpty {
                let theater = isTheaterURL(next)
                let isBroadcaster = DynamicWebBrowserController.isOfficialBroadcasterURL(next)
                addressText = next
                showControls = !theater
                showTheaterHUD = true
                controller.cursorEnabled = isBroadcaster
                controller.load(urlString: next)
                if theater && !isBroadcaster {
                    scheduleAutoPlay()
                    scheduleHUDHide()
                    browserFocus = .screen
                }
            }
        }
        .onDisappear {
            syncTask?.cancel()
            syncTask = nil
            autoPlayTask?.cancel()
            autoPlayTask = nil
            hudHideTask?.cancel()
            hudHideTask = nil
            flashTask?.cancel()
            flashTask = nil
            controller.stopAndCleanup()
        }
        .onMoveCommand { direction in
            guard isActiveTheater, !showControls, !controller.cursorEnabled else { return }
            switch direction {
            case .up:
                withAnimation(.easeOut(duration: 0.18)) { showTheaterHUD = true }
                browserFocus = .playPause
                hudHideTask?.cancel()
            case .down:
                if browserFocus != .screen {
                    browserFocus = .screen
                    scheduleHUDHide()
                } else {
                    withAnimation(.easeOut(duration: 0.18)) { showTheaterHUD = true }
                    scheduleHUDHide()
                }
            case .left:
                if browserFocus == .screen {
                    performSeek(by: -15)
                }
            case .right:
                if browserFocus == .screen {
                    performSeek(by: 15)
                }
            @unknown default:
                break
            }
        }
        .onExitCommand {
            if showControls && isActiveTheater {
                showControls = false
                showTheaterHUD = true
                browserFocus = !controller.cursorEnabled ? .screen : .back
            } else if !isActiveTheater && controller.canGoBack {
                controller.goBack()
            } else if let onClose {
                onClose()
            } else {
                showControls.toggle()
            }
        }
        .onPlayPauseCommand {
            if controller.isAvailable {
                performTogglePlayPause()
            } else {
                showControls.toggle()
            }
        }
    }
}

private struct KinoSilentScreenToggleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.94 : 1.0)
    }
}
