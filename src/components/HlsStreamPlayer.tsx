import Hls from 'hls.js';
import {
  Airplay,
  Maximize2,
  Pause,
  PictureInPicture2,
  Play,
  RotateCw,
  Settings2,
  Subtitles,
  Volume2,
  VolumeX,
} from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { buildHlsProxyUrl } from '@/src/lib/api';

interface HlsStreamPlayerProps {
  url: string;
  title: string;
}

interface WebKitVideoElement extends HTMLVideoElement {
  webkitShowPlaybackTargetPicker?: () => void;
  webkitCurrentPlaybackTargetIsWireless?: boolean;
  webkitEnterFullscreen?: () => void;
  webkitExitFullscreen?: () => void;
  webkitDisplayingFullscreen?: boolean;
  webkitSupportsPresentationMode?: (mode: 'inline' | 'picture-in-picture' | 'fullscreen') => boolean;
  webkitSetPresentationMode?: (mode: 'inline' | 'picture-in-picture' | 'fullscreen') => void;
  webkitPresentationMode?: 'inline' | 'picture-in-picture' | 'fullscreen';
}

interface WebKitPlaybackTargetAvailabilityEvent extends Event {
  availability?: 'available' | 'not-available';
}

interface QualityLevel {
  index: number;
  label: string;
  height: number;
  bitrate: number;
}

type StreamMode = 'auto' | 'compat' | 'proxy';

const isVrtLiveUrl = (u: string): boolean => /vrtcdn\.be/i.test(u);

export function HlsStreamPlayer({ url, title }: HlsStreamPlayerProps) {
  const containerRef = useRef<HTMLDivElement>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const hlsRef = useRef<Hls | null>(null);
  const qualityMenuRef = useRef<HTMLDivElement>(null);

  const [playing, setPlaying] = useState(false);
  const [muted, setMuted] = useState(false);
  const [volume, setVolume] = useState(1);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [reloadNonce, setReloadNonce] = useState(0);
  const [streamMode, setStreamMode] = useState<StreamMode>('auto');
  const [forceHlsJs, setForceHlsJs] = useState(false);
  const [supportsAirPlay, setSupportsAirPlay] = useState(false);
  const [airPlayAvailable, setAirPlayAvailable] = useState(false);
  const [isAirPlaying, setIsAirPlaying] = useState(false);
  const [qualityLevels, setQualityLevels] = useState<QualityLevel[]>([]);
  const [selectedLevel, setSelectedLevel] = useState<number>(-1);
  const [activeLevel, setActiveLevel] = useState<number>(-1);
  const [showQualityMenu, setShowQualityMenu] = useState(false);
  const [autoRecoveredNotice, setAutoRecoveredNotice] = useState<string | null>(null);
  const [hasSubtitles, setHasSubtitles] = useState(false);
  const [subtitlesEnabled, setSubtitlesEnabled] = useState(false);

  const isAlreadyProxied = url.startsWith('/api/sports/hls-proxy');
  const canProxy = !isAlreadyProxied && /^https?:\/\//i.test(url);
  const isVrt = isVrtLiveUrl(url);
  const useProxy = streamMode === 'proxy';

  // For VRT (or compat mode), serve a reordered master playlist with direct CDN segments
  // so Apple TV / Safari immediately locks onto crisp HD (or rock-solid 25/30fps Main Profile
  // in compat mode) with zero Node segment-proxy latency.
  const activeUrl = (() => {
    if (!canProxy) return url;
    if (streamMode === 'proxy') return buildHlsProxyUrl(url);
    if (streamMode === 'compat') {
      return buildHlsProxyUrl(url, undefined, { compat: true, hd: true, direct: true });
    }
    if (isVrt) {
      return buildHlsProxyUrl(url, undefined, { hd: true, direct: true });
    }
    return url;
  })();

  useEffect(() => {
    setStreamMode('auto');
    setForceHlsJs(false);
    setAutoRecoveredNotice(null);
  }, [url]);

  // Detect WebKit AirPlay support & wireless target status on Safari / iOS
  useEffect(() => {
    const video = videoRef.current as WebKitVideoElement | null;
    if (!video) return;

    const canPickTarget = typeof video.webkitShowPlaybackTargetPicker === 'function';
    setSupportsAirPlay(canPickTarget);
    if (video.webkitCurrentPlaybackTargetIsWireless) {
      setIsAirPlaying(true);
    }

    const onAvailability = (ev: Event) => {
      const e = ev as WebKitPlaybackTargetAvailabilityEvent;
      setAirPlayAvailable(e.availability === 'available');
    };

    const onWirelessChanged = () => {
      setIsAirPlaying(Boolean(video.webkitCurrentPlaybackTargetIsWireless));
    };

    video.addEventListener('webkitplaybacktargetavailabilitychanged', onAvailability);
    video.addEventListener('webkitcurrentplaybacktargetiswirelesschanged', onWirelessChanged);

    return () => {
      video.removeEventListener('webkitplaybacktargetavailabilitychanged', onAvailability);
      video.removeEventListener('webkitcurrentplaybacktargetiswirelesschanged', onWirelessChanged);
    };
  }, []);

  // Re-kick GPU video compositing when reparented onto an external AirPlay TV screen
  useEffect(() => {
    const onExternalDisplay = () => {
      const video = videoRef.current;
      if (!video) return;
      video.style.transform = 'translate3d(0,0,0.01px)';
      requestAnimationFrame(() => {
        if (!video.isConnected) return;
        video.style.transform = 'translate3d(0,0,0)';
        if (video.paused && playing) {
          video.play().catch(() => {});
        }
      });
    };
    window.addEventListener('kino-external-display', onExternalDisplay);
    return () => window.removeEventListener('kino-external-display', onExternalDisplay);
  }, [playing]);

  // Load stream — prefer native HLS on Safari/iOS for direct wireless AirPlay,
  // with instant HD startup & automatic black-video-with-audio recovery.
  useEffect(() => {
    const video = videoRef.current;
    if (!video) return;

    setLoading(true);
    setError(null);
    setQualityLevels([]);
    setSelectedLevel(-1);
    setActiveLevel(-1);
    setShowQualityMenu(false);
    setHasSubtitles(false);
    setSubtitlesEnabled(false);
    let hls: Hls | null = null;
    let cancelled = false;
    let blackFrameTimer: number | null = null;
    let lastTimeSeen = -1;
    let audioOnlyTicks = 0;

    const isHlsSource =
      /\.m3u8(\?|$)/i.test(url) ||
      url.toLowerCase().includes('m3u8') ||
      activeUrl.startsWith('/api/sports/hls-proxy');
    const canPlayNativeHls =
      !forceHlsJs &&
      (video.canPlayType('application/vnd.apple.mpegurl') !== '' ||
        video.canPlayType('application/x-mpegURL') !== '');

    const pickBestHdLevel = (
      rawLevels: Array<{ height?: number; bitrate?: number; frameRate?: number }>,
    ): number => {
      if (rawLevels.length === 0) return -1;
      const scored = rawLevels.map((lvl, idx) => ({
        idx,
        height: lvl.height || 0,
        bitrate: lvl.bitrate || 0,
        fps: lvl.frameRate || 25,
      }));
      if (streamMode === 'compat') {
        const safe = scored.filter((l) => l.height > 0 && l.height <= 1080 && l.fps <= 31);
        if (safe.length > 0) {
          safe.sort((a, b) => b.height - a.height || b.bitrate - a.bitrate);
          return safe[0].idx;
        }
      }
      const hd = scored.filter((l) => l.height >= 720 && l.height <= 1080);
      if (hd.length > 0) {
        hd.sort((a, b) => b.height - a.height || b.bitrate - a.bitrate);
        return hd[0].idx;
      }
      scored.sort((a, b) => b.height - a.height || b.bitrate - a.bitrate);
      return scored[0].idx;
    };

    const startHlsJs = (sourceUrl: string) => {
      if (cancelled) return;
      hls = new Hls({
        enableWorker: true,
        lowLatencyMode: false,
        startLevel: -1,
        // Start fast at crisp HD instead of spending seconds ramping up from blurry 270p
        abrEwmaDefaultEstimate: 6_500_000,
        abrBandWidthFactor: 0.9,
        abrBandWidthUpFactor: 0.85,
        startFragPrefetch: true,
        capLevelToPlayerSize: false,
        maxBufferLength: 10,
        maxMaxBufferLength: 24,
        backBufferLength: 10,
        liveSyncDurationCount: 2,
        manifestLoadingMaxRetry: 3,
        levelLoadingMaxRetry: 3,
        fragLoadingMaxRetry: 4,
      });
      hlsRef.current = hls;
      hls.loadSource(sourceUrl);
      hls.attachMedia(video);

      hls.on(Hls.Events.MANIFEST_PARSED, (_ev, data) => {
        if (cancelled) return;
        setLoading(false);
        const rawLevels = data.levels ?? [];
        const heightCounts = new Map<number, number>();
        for (const lvl of rawLevels) {
          const h = lvl.height || 0;
          if (h > 0) heightCounts.set(h, (heightCounts.get(h) ?? 0) + 1);
        }
        const parsedLevels: QualityLevel[] = rawLevels
          .map((lvl, index) => {
            const height = lvl.height || 0;
            const bitrate = lvl.bitrate || 0;
            const mbps = bitrate > 0 ? `${(bitrate / 1_000_000).toFixed(1)} Mbps` : '';
            const fpsTag = lvl.frameRate && lvl.frameRate >= 48 ? `${Math.round(lvl.frameRate)}` : '';
            const baseRes = height > 0 ? `${height}p${fpsTag}` : '';
            const label =
              baseRes
                ? (heightCounts.get(height) ?? 0) > 1 && mbps
                  ? `${baseRes} (${mbps})`
                  : baseRes
                : mbps || `Level ${index + 1}`;
            return { index, label, height, bitrate };
          })
          .sort((a, b) => b.height - a.height || b.bitrate - a.bitrate);
        setQualityLevels(parsedLevels);

        // Immediately jump to crisp HD (<= 1080p) on load so TV & AirPlay look sharp right away
        const preferredIdx = pickBestHdLevel(rawLevels);
        if (preferredIdx >= 0 && hls) {
          hls.startLevel = preferredIdx;
          hls.nextLoadLevel = preferredIdx;
          if (streamMode === 'compat') {
            hls.currentLevel = preferredIdx;
            setSelectedLevel(preferredIdx);
          }
        }

        video.play().catch(() => {
          setPlaying(false);
        });
      });

      hls.on(Hls.Events.LEVEL_SWITCHED, (_ev, data) => {
        if (cancelled) return;
        setActiveLevel(data.level);
      });

      hls.on(Hls.Events.SUBTITLE_TRACKS_UPDATED, (_ev, data) => {
        if (cancelled) return;
        const count = data.subtitleTracks?.length ?? 0;
        setHasSubtitles(count > 0 || (video.textTracks?.length ?? 0) > 0);
      });

      hls.on(Hls.Events.ERROR, (_ev, data) => {
        if (cancelled) return;
        if (data.fatal) {
          if (data.type === Hls.ErrorTypes.MEDIA_ERROR) {
            hls?.recoverMediaError();
            return;
          }
          // If the optimized direct-segment manifest hit a CORS or host issue, retry raw URL once
          if (streamMode === 'auto' && isVrt && sourceUrl !== url) {
            hls?.destroy();
            if (hlsRef.current === hls) hlsRef.current = null;
            startHlsJs(url);
            return;
          }
          setLoading(false);
          setError(
            useProxy
              ? 'Unable to load this stream even via IkBetaalJustNiksNET Proxy. It may be offline or geo-blocked.'
              : 'Unable to load this stream right now. It may be offline or block browser playback (CORS).',
          );
          hls?.destroy();
          if (hlsRef.current === hls) hlsRef.current = null;
        }
      });
    };

    if (isHlsSource && canPlayNativeHls) {
      // Native Safari/iOS AVFoundation HLS enables true direct AirPlay (no screen mirroring)
      video.src = activeUrl;
      video.load();
      video.play().catch(() => {
        setPlaying(false);
      });
    } else if (isHlsSource && Hls.isSupported()) {
      startHlsJs(activeUrl);
    } else {
      video.src = activeUrl;
      video.load();
      video.play().catch(() => {
        setPlaying(false);
      });
    }

    // Watchdog: detect VRT / AirPlay "black video with sound still playing" and auto-recover
    blackFrameTimer = window.setInterval(() => {
      if (cancelled || !video) return;
      const wireless = Boolean((video as WebKitVideoElement).webkitCurrentPlaybackTargetIsWireless);
      // During wireless direct AirPlay handoff the Apple TV owns video rendering, so videoWidth can be 0 locally.
      if (wireless) {
        audioOnlyTicks = 0;
        return;
      }
      const advancing = !video.paused && video.currentTime > 0 && video.currentTime !== lastTimeSeen;
      lastTimeSeen = video.currentTime;
      if (advancing && video.readyState >= 2 && video.videoWidth === 0) {
        audioOnlyTicks += 1;
        // First nudge WebKit's GPU compositor surface
        if (audioOnlyTicks === 2) {
          video.style.transform = 'translate3d(0,0,0.01px)';
          requestAnimationFrame(() => {
            if (video.isConnected) video.style.transform = 'translate3d(0,0,0)';
          });
        }
        // Still black with sound playing after ~2.8s -> auto-switch to compatible H.264 Main Profile
        if (audioOnlyTicks >= 4 && streamMode !== 'compat' && canProxy) {
          audioOnlyTicks = 0;
          setAutoRecoveredNotice('Switched to compatible HD video mode');
          setStreamMode('compat');
          if (Hls.isSupported()) {
            setForceHlsJs(true);
          }
          window.setTimeout(() => setAutoRecoveredNotice(null), 3500);
        }
      } else {
        audioOnlyTicks = 0;
      }
    }, 700);

    return () => {
      cancelled = true;
      if (blackFrameTimer !== null) window.clearInterval(blackFrameTimer);
      if (hls) {
        hls.destroy();
        if (hlsRef.current === hls) hlsRef.current = null;
      }
      video.pause();
      video.removeAttribute('src');
      video.load();
    };
  }, [activeUrl, url, streamMode, useProxy, reloadNonce, forceHlsJs, isVrt, canProxy]);

  // Wire Media Session metadata so iPhone Lock Screen & Apple TV Remote display stream controls
  useEffect(() => {
    if (!('mediaSession' in navigator)) return;
    try {
      navigator.mediaSession.metadata = new MediaMetadata({
        title,
        artist: 'Live Stream',
      });
      navigator.mediaSession.setActionHandler('play', () => {
        videoRef.current?.play().catch(() => {});
      });
      navigator.mediaSession.setActionHandler('pause', () => {
        videoRef.current?.pause();
      });
    } catch {
      // MediaSession not supported in this context
    }
  }, [title]);

  const togglePlay = () => {
    const video = videoRef.current;
    if (!video) return;
    if (video.paused) {
      video.play().catch(() => {});
    } else {
      video.pause();
    }
  };

  const toggleMute = () => {
    const video = videoRef.current;
    if (!video) return;
    video.muted = !video.muted;
    setMuted(video.muted);
  };

  const toggleSubtitles = (): boolean => {
    const hls = hlsRef.current;
    if (hls && hls.subtitleTracks.length > 0) {
      const next = hls.subtitleTrack === -1 ? 0 : -1;
      hls.subtitleTrack = next;
      hls.subtitleDisplay = next !== -1;
      setSubtitlesEnabled(next !== -1);
      return true;
    }
    const video = videoRef.current;
    if (video && video.textTracks && video.textTracks.length > 0) {
      const tracks = Array.from(video.textTracks);
      const preferred = tracks.filter(
        (t) => t.kind === 'subtitles' || t.kind === 'captions',
      );
      const pool = preferred.length > 0 ? preferred : tracks;
      const anyShowing = pool.some((t) => t.mode === 'showing');
      if (anyShowing) {
        pool.forEach((t) => {
          t.mode = 'disabled';
        });
        setSubtitlesEnabled(false);
      } else {
        pool.forEach((t, idx) => {
          t.mode = idx === 0 ? 'showing' : 'disabled';
        });
        setSubtitlesEnabled(true);
      }
      return true;
    }
    return false;
  };

  // Detect native HLS text tracks so the CC button appears automatically when available
  useEffect(() => {
    const video = videoRef.current;
    if (!video || !video.textTracks) return;
    const syncTracks = () => {
      const tracks = Array.from(video.textTracks);
      const ccTracks = tracks.filter(
        (t) => t.kind === 'subtitles' || t.kind === 'captions',
      );
      const pool = ccTracks.length > 0 ? ccTracks : tracks;
      setHasSubtitles(pool.length > 0 || (hlsRef.current?.subtitleTracks.length ?? 0) > 0);
      setSubtitlesEnabled(pool.some((t) => t.mode === 'showing'));
    };
    syncTracks();
    video.textTracks.addEventListener('addtrack', syncTracks);
    video.textTracks.addEventListener('removetrack', syncTracks);
    video.textTracks.addEventListener('change', syncTracks);
    return () => {
      video.textTracks.removeEventListener('addtrack', syncTracks);
      video.textTracks.removeEventListener('removetrack', syncTracks);
      video.textTracks.removeEventListener('change', syncTracks);
    };
  }, [activeUrl, reloadNonce]);

  // Listen to iPhone AirPlay remote Mute & Subtitles buttons
  useEffect(() => {
    const onRemoteMute = (ev: Event) => {
      const video = videoRef.current;
      if (!video) return;
      ev.preventDefault();
      video.muted = !video.muted;
      setMuted(video.muted);
    };
    const onRemoteSubtitles = (ev: Event) => {
      if (toggleSubtitles()) {
        ev.preventDefault();
      }
    };
    window.addEventListener('kino-tv-mute', onRemoteMute);
    window.addEventListener('kino-tv-subtitles', onRemoteSubtitles);
    return () => {
      window.removeEventListener('kino-tv-mute', onRemoteMute);
      window.removeEventListener('kino-tv-subtitles', onRemoteSubtitles);
    };
  }, []);

  const handleVolume = (val: number) => {
    const video = videoRef.current;
    if (!video) return;
    const clamped = Math.min(1, Math.max(0, val));
    video.volume = clamped;
    video.muted = clamped === 0;
    setVolume(clamped);
    setMuted(clamped === 0);
  };

  useEffect(() => {
    if (!showQualityMenu) return;
    const onPointerDown = (e: PointerEvent) => {
      if (qualityMenuRef.current && !qualityMenuRef.current.contains(e.target as Node)) {
        setShowQualityMenu(false);
      }
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setShowQualityMenu(false);
    };
    document.addEventListener('pointerdown', onPointerDown);
    document.addEventListener('keydown', onKeyDown);
    return () => {
      document.removeEventListener('pointerdown', onPointerDown);
      document.removeEventListener('keydown', onKeyDown);
    };
  }, [showQualityMenu]);

  const handleSelectQuality = (levelIndex: number) => {
    setSelectedLevel(levelIndex);
    if (hlsRef.current) {
      hlsRef.current.currentLevel = levelIndex;
    }
    setShowQualityMenu(false);
  };

  const handleSelectStreamMode = (next: StreamMode) => {
    setError(null);
    setStreamMode(next);
    setForceHlsJs(next === 'compat' && Hls.isSupported());
    setReloadNonce((n) => n + 1);
    setShowQualityMenu(false);
  };

  const activeQualityLabel = (() => {
    if (streamMode === 'compat') return 'Compat';
    if (streamMode === 'proxy') return 'Proxy';
    if (selectedLevel >= 0) {
      return qualityLevels.find((l) => l.index === selectedLevel)?.label ?? 'HD';
    }
    const active = qualityLevels.find((l) => l.index === activeLevel);
    return active && active.height > 0 ? `${active.height}p` : 'HD';
  })();

  const triggerAirPlay = () => {
    const video = videoRef.current as WebKitVideoElement | null;
    if (!video || typeof video.webkitShowPlaybackTargetPicker !== 'function') return;
    try {
      video.webkitShowPlaybackTargetPicker();
    } catch {
      // Ignore if browser blocks picker outside gesture
    }
  };

  const togglePip = async () => {
    const video = videoRef.current as WebKitVideoElement | null;
    if (!video) return;
    try {
      if (document.pictureInPictureEnabled) {
        if (document.pictureInPictureElement) {
          await document.exitPictureInPicture();
        } else {
          await video.requestPictureInPicture();
        }
        return;
      }
      if (
        typeof video.webkitSupportsPresentationMode === 'function' &&
        video.webkitSupportsPresentationMode('picture-in-picture') &&
        typeof video.webkitSetPresentationMode === 'function'
      ) {
        const nextMode =
          video.webkitPresentationMode === 'picture-in-picture'
            ? 'inline'
            : 'picture-in-picture';
        video.webkitSetPresentationMode(nextMode);
      }
    } catch {
      // PiP not allowed by browser state
    }
  };

  const toggleFullscreen = async () => {
    const el = containerRef.current;
    const video = videoRef.current as WebKitVideoElement | null;
    try {
      if (document.fullscreenElement) {
        await document.exitFullscreen();
        return;
      }
      if (video?.webkitDisplayingFullscreen && typeof video.webkitExitFullscreen === 'function') {
        video.webkitExitFullscreen();
        return;
      }
      if (el && typeof el.requestFullscreen === 'function') {
        await el.requestFullscreen();
        return;
      }
      if (video && typeof video.webkitEnterFullscreen === 'function') {
        video.webkitEnterFullscreen();
      }
    } catch {
      if (video && typeof video.webkitEnterFullscreen === 'function') {
        try {
          video.webkitEnterFullscreen();
        } catch {
          // Ignore fullscreen denial
        }
      }
    }
  };

  return (
    <div
      ref={containerRef}
      className="relative w-full aspect-video rounded-[12px] overflow-hidden bg-[#000000] border border-white/10 flex flex-col justify-between group"
    >
      <video
        ref={videoRef}
        playsInline
        autoPlay
        preload="auto"
        disableRemotePlayback={false}
        style={{ transform: 'translate3d(0,0,0)', willChange: 'transform' }}
        {...({
          'webkit-playsinline': 'true',
          'x-webkit-airplay': 'allow',
          airplay: 'allow',
        } as Record<string, string>)}
        onClick={togglePlay}
        onLoadedMetadata={() => setLoading(false)}
        onPlay={() => {
          setPlaying(true);
          setLoading(false);
        }}
        onPause={() => setPlaying(false)}
        onWaiting={() => setLoading(true)}
        onPlaying={() => setLoading(false)}
        onCanPlay={() => setLoading(false)}
        onError={() => {
          // If the HD-reordered manifest failed on native Safari, fall back cleanly once to raw URL
          if (streamMode === 'auto' && isVrt && videoRef.current && videoRef.current.src.includes('/api/sports/hls-proxy')) {
            videoRef.current.src = url;
            videoRef.current.load();
            videoRef.current.play().catch(() => {});
            return;
          }
          setLoading(false);
          setError('Unable to play this video source.');
        }}
        aria-label={title}
        className="w-full h-full object-contain bg-[#000000] cursor-pointer"
      />

      {/* Compact status pill instead of obscuring the video frame when AirPlay is active */}
      {isAirPlaying && (
        <div className="pointer-events-none absolute top-3 right-3 flex items-center gap-2 rounded-full bg-[#121317]/85 backdrop-blur-xl border border-white/15 px-3.5 py-1.5 text-[11px] font-semibold text-[#FFFFFF]">
          <Airplay className="w-3.5 h-3.5 text-[#7C5CFF]" aria-hidden="true" />
          <span>AirPlay Active</span>
        </div>
      )}

      {autoRecoveredNotice && (
        <div className="pointer-events-none absolute top-3 left-3 rounded-full bg-[#121317]/90 backdrop-blur-xl border border-white/15 px-3.5 py-1.5 text-[11px] font-medium text-[#FFFFFF]">
          {autoRecoveredNotice}
        </div>
      )}

      {loading && !error && !isAirPlaying && (
        <div className="pointer-events-none absolute inset-0 flex items-center justify-center bg-[#000000]/25">
          <div className="w-10 h-10 rounded-full border-2 border-white/20 border-t-[#7C5CFF] animate-spin" />
        </div>
      )}

      {!playing && !loading && !error && !isAirPlaying && (
        <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
          <button
            type="button"
            onClick={togglePlay}
            aria-label="Play"
            className="pointer-events-auto w-16 h-16 sm:w-20 sm:h-20 rounded-full bg-[#FFFFFF]/90 hover:bg-[#FFFFFF] text-[#000000] flex items-center justify-center shadow-[0_18px_48px_rgba(0,0,0,0.65)] transition-all duration-200 active:scale-[0.97] cursor-pointer"
          >
            <Play className="w-7 h-7 sm:w-8 sm:h-8 fill-current ml-1" aria-hidden="true" />
          </button>
        </div>
      )}

      {error && (
        <div className="absolute inset-0 flex flex-col items-center justify-center gap-4 p-6 text-center bg-[#000000]/90 backdrop-blur-sm">
          <p className="kino-body text-[#A7ABBD] max-w-md">{error}</p>
          <div className="flex flex-wrap items-center justify-center gap-2.5">
            <button
              type="button"
              onClick={() => {
                setError(null);
                setReloadNonce((n) => n + 1);
              }}
              className="kino-btn-primary inline-flex items-center gap-2 min-h-[44px] px-5 rounded-full text-xs font-semibold active:scale-[0.97] transition-transform cursor-pointer"
            >
              <RotateCw className="w-3.5 h-3.5" aria-hidden="true" />
              Retry Stream
            </button>
            {canProxy && streamMode !== 'compat' && (
              <button
                type="button"
                onClick={() => handleSelectStreamMode('compat')}
                className="kino-btn-glass inline-flex items-center gap-2 min-h-[44px] px-4 rounded-full text-[#FFFFFF] text-xs font-semibold active:scale-[0.97] transition-transform cursor-pointer"
              >
                Compat Mode (Fix Black Screen)
              </button>
            )}
            {canProxy && !useProxy && (
              <button
                type="button"
                onClick={() => handleSelectStreamMode('proxy')}
                className="kino-btn-glass inline-flex items-center gap-2 min-h-[44px] px-4 rounded-full text-[#FFFFFF] text-xs font-semibold active:scale-[0.97] transition-transform cursor-pointer"
              >
                <RotateCw className="w-3.5 h-3.5" aria-hidden="true" />
                Retry via IkBetaalJustNiksNET Proxy
              </button>
            )}
            {canProxy && streamMode !== 'auto' && (
              <button
                type="button"
                onClick={() => handleSelectStreamMode('auto')}
                className="kino-btn-glass inline-flex items-center gap-2 min-h-[44px] px-4 rounded-full text-[#FFFFFF] text-xs font-semibold active:scale-[0.97] transition-transform cursor-pointer"
              >
                Try Direct HD
              </button>
            )}
          </div>
        </div>
      )}

      {/* Minimal Apple TV controls overlay */}
      <div
        className={`absolute inset-x-0 bottom-0 bg-gradient-to-t from-[#000000]/92 via-[#000000]/50 to-transparent px-3 sm:px-4 pt-12 pb-3 flex items-center justify-between gap-2 transition-opacity duration-200 ${
          showQualityMenu || !playing ? 'opacity-100' : 'opacity-100 md:opacity-0 md:group-hover:opacity-100'
        }`}
      >
        <div className="flex items-center gap-2 sm:gap-3 min-w-0">
          <button
            type="button"
            data-tv-allow-compact="true"
            onClick={togglePlay}
            aria-label={playing ? 'Pause' : 'Play'}
            className="w-11 h-11 rounded-full bg-white/15 hover:bg-white/25 backdrop-blur-md flex items-center justify-center text-[#FFFFFF] shrink-0 transition-all duration-200 active:scale-[0.97] cursor-pointer"
          >
            {playing ? (
              <Pause className="w-4 h-4 fill-current" aria-hidden="true" />
            ) : (
              <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
            )}
          </button>

          <div className="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              data-tv-allow-compact="true"
              onClick={toggleMute}
              aria-label={muted ? 'Unmute' : 'Mute'}
              className="w-10 h-10 rounded-full hover:bg-white/15 flex items-center justify-center text-[#FFFFFF]/85 hover:text-[#FFFFFF] transition-colors cursor-pointer"
            >
              {muted || volume === 0 ? (
                <VolumeX className="w-4 h-4" aria-hidden="true" />
              ) : (
                <Volume2 className="w-4 h-4" aria-hidden="true" />
              )}
            </button>
            <input
              type="range"
              data-tv-skip="true"
              min={0}
              max={1}
              step={0.05}
              value={muted ? 0 : volume}
              onChange={(e) => handleVolume(Number(e.target.value))}
              aria-label="Volume"
              className="hidden sm:block w-20 accent-[#E50914] cursor-pointer"
            />
          </div>

          <span className="text-xs font-medium text-[#FFFFFF]/90 truncate max-w-[130px] sm:max-w-xs">
            {title}
          </span>
        </div>

        <div className="flex items-center gap-1 sm:gap-1.5 shrink-0">
          {hasSubtitles && (
            <button
              type="button"
              data-tv-allow-compact="true"
              onClick={toggleSubtitles}
              aria-label={subtitlesEnabled ? 'Turn off subtitles' : 'Turn on subtitles'}
              aria-pressed={subtitlesEnabled}
              title={subtitlesEnabled ? 'Subtitles On' : 'Subtitles Off'}
              className={`w-10 h-10 rounded-full flex items-center justify-center transition-all duration-200 active:scale-[0.97] cursor-pointer ${
                subtitlesEnabled
                  ? 'bg-[#FFFFFF] text-[#000000]'
                  : 'bg-white/12 text-[#FFFFFF]/85 hover:bg-white/22 hover:text-[#FFFFFF]'
              }`}
            >
              <Subtitles className="w-4 h-4" aria-hidden="true" />
            </button>
          )}
          {(qualityLevels.length > 1 || canProxy) && (
            <div ref={qualityMenuRef} className="relative">
              <button
                type="button"
                data-tv-allow-compact="true"
                onClick={() => setShowQualityMenu((v) => !v)}
                aria-label={`Video quality: ${activeQualityLabel}`}
                aria-expanded={showQualityMenu}
                aria-haspopup="menu"
                title="Stream quality & black-screen fix"
                className="min-h-[40px] px-3 rounded-full bg-white/12 hover:bg-white/22 backdrop-blur-md flex items-center gap-1.5 text-[11px] font-semibold text-[#FFFFFF] transition-all duration-200 active:scale-[0.97] cursor-pointer"
              >
                <Settings2 className="w-3.5 h-3.5" aria-hidden="true" />
                <span>{activeQualityLabel}</span>
              </button>
              {showQualityMenu && (
                <div
                  role="menu"
                  aria-label="Stream quality"
                  className="absolute right-0 bottom-12 min-w-[200px] rounded-[12px] border border-white/10 bg-[#121317]/95 backdrop-blur-xl py-1.5 shadow-2xl z-30"
                >
                  {canProxy && (
                    <>
                      <button
                        type="button"
                        role="menuitemradio"
                        aria-checked={streamMode === 'auto'}
                        onClick={() => handleSelectStreamMode('auto')}
                        className={`w-full px-3.5 py-2.5 text-left text-xs flex items-center justify-between gap-2 transition-colors cursor-pointer ${
                          streamMode === 'auto'
                            ? 'text-[#FFFFFF] font-semibold bg-[#7C5CFF]/25'
                            : 'text-[#A7ABBD] hover:bg-white/10 hover:text-[#FFFFFF]'
                        }`}
                      >
                        <span>Direct HD (Fast)</span>
                        <span className="text-[10px] font-semibold uppercase text-[#7C5CFF]">HD</span>
                      </button>
                      <button
                        type="button"
                        role="menuitemradio"
                        aria-checked={streamMode === 'compat'}
                        onClick={() => handleSelectStreamMode('compat')}
                        className={`w-full px-3.5 py-2.5 text-left text-xs flex items-center justify-between gap-2 transition-colors cursor-pointer ${
                          streamMode === 'compat'
                            ? 'text-[#FFFFFF] font-semibold bg-[#7C5CFF]/25'
                            : 'text-[#A7ABBD] hover:bg-white/10 hover:text-[#FFFFFF]'
                        }`}
                      >
                        <span>Fix Black Screen</span>
                        <span className="text-[10px] font-semibold uppercase text-[#A7ABBD]">25p</span>
                      </button>
                      <button
                        type="button"
                        role="menuitemradio"
                        aria-checked={streamMode === 'proxy'}
                        onClick={() => handleSelectStreamMode('proxy')}
                        className={`w-full px-3.5 py-2.5 text-left text-xs flex items-center justify-between gap-2 transition-colors cursor-pointer ${
                          streamMode === 'proxy'
                            ? 'text-[#FFFFFF] font-semibold bg-[#7C5CFF]/25'
                            : 'text-[#A7ABBD] hover:bg-white/10 hover:text-[#FFFFFF]'
                        }`}
                      >
                        <span>Proxy Relay</span>
                      </button>
                      {qualityLevels.length > 1 && (
                        <div className="my-1 border-t border-white/10" />
                      )}
                    </>
                  )}
                  {qualityLevels.length > 1 && (
                    <>
                      <button
                        type="button"
                        role="menuitemradio"
                        aria-checked={selectedLevel === -1}
                        onClick={() => handleSelectQuality(-1)}
                        className={`w-full px-3.5 py-2.5 text-left text-xs flex items-center justify-between gap-2 transition-colors cursor-pointer ${
                          selectedLevel === -1
                            ? 'text-[#FFFFFF] font-semibold bg-[#7C5CFF]/25'
                            : 'text-[#A7ABBD] hover:bg-white/10 hover:text-[#FFFFFF]'
                        }`}
                      >
                        <span>Auto</span>
                        {selectedLevel === -1 && activeLevel >= 0 && (
                          <span className="text-[10px] text-[#A7ABBD]">
                            {qualityLevels.find((l) => l.index === activeLevel)?.height
                              ? `${qualityLevels.find((l) => l.index === activeLevel)?.height}p`
                              : ''}
                          </span>
                        )}
                      </button>
                      {qualityLevels.map((lvl) => (
                        <button
                          key={lvl.index}
                          type="button"
                          role="menuitemradio"
                          aria-checked={selectedLevel === lvl.index}
                          onClick={() => handleSelectQuality(lvl.index)}
                          className={`w-full px-3.5 py-2.5 text-left text-xs flex items-center justify-between gap-2 transition-colors cursor-pointer ${
                            selectedLevel === lvl.index
                              ? 'text-[#FFFFFF] font-semibold bg-[#7C5CFF]/25'
                              : 'text-[#A7ABBD] hover:bg-white/10 hover:text-[#FFFFFF]'
                          }`}
                        >
                          <span>{lvl.label}</span>
                          {lvl.height >= 720 && (
                            <span className="text-[10px] font-semibold uppercase tracking-wider text-[#7C5CFF]">
                              HD
                            </span>
                          )}
                        </button>
                      ))}
                    </>
                  )}
                </div>
              )}
            </div>
          )}
          {supportsAirPlay && (
            <button
              type="button"
              data-tv-allow-compact="true"
              onClick={triggerAirPlay}
              aria-label={isAirPlaying ? 'AirPlay active — switch device' : 'Stream via AirPlay'}
              title={
                isAirPlaying
                  ? 'AirPlay active — tap to switch or disconnect'
                  : airPlayAvailable
                    ? 'Stream to Apple TV via AirPlay'
                    : 'Open AirPlay device picker'
              }
              className={`w-10 h-10 rounded-full flex items-center justify-center transition-all duration-200 active:scale-[0.97] cursor-pointer ${
                isAirPlaying
                  ? 'bg-[#FFFFFF] text-[#000000]'
                  : airPlayAvailable
                    ? 'bg-white/15 text-[#FFFFFF] hover:bg-white/25'
                    : 'hover:bg-white/15 text-[#FFFFFF]/85 hover:text-[#FFFFFF]'
              }`}
            >
              <Airplay className="w-4 h-4" aria-hidden="true" />
            </button>
          )}
          <button
            type="button"
            data-tv-allow-compact="true"
            onClick={togglePip}
            aria-label="Picture in Picture"
            className="w-10 h-10 rounded-full hover:bg-white/15 flex items-center justify-center text-[#FFFFFF]/85 hover:text-[#FFFFFF] transition-colors cursor-pointer"
          >
            <PictureInPicture2 className="w-4 h-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            data-tv-allow-compact="true"
            onClick={toggleFullscreen}
            aria-label="Toggle fullscreen"
            className="w-10 h-10 rounded-full hover:bg-white/15 flex items-center justify-center text-[#FFFFFF]/85 hover:text-[#FFFFFF] transition-colors cursor-pointer"
          >
            <Maximize2 className="w-4 h-4" aria-hidden="true" />
          </button>
        </div>
      </div>
    </div>
  );
}
