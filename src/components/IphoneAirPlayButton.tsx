import { Airplay, ArrowRight, Gamepad2, Tv, X } from 'lucide-react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { useState } from 'react';
import { getKinoDesktop } from '@/src/lib/desktop';

interface WebKitVideoEl extends HTMLVideoElement {
  webkitShowPlaybackTargetPicker?: () => void;
}

interface IphoneAirPlayButtonProps {
  modelLabel: string;
  externalDisplayConnected?: boolean;
  externalDisplayResolution?: string | null;
  onOpenLiveTv: () => void;
}

export function IphoneAirPlayButton({
  modelLabel,
  externalDisplayConnected = false,
  externalDisplayResolution = null,
  onOpenLiveTv,
}: IphoneAirPlayButtonProps) {
  const prefersReducedMotion = useReducedMotion();
  const [showGuide, setShowGuide] = useState(false);

  const isIosApp = getKinoDesktop()?.platform === 'ios';

  const handleAirPlay = () => {
    // Only invoke WebKit's playback target picker when a real video stream is loaded.
    // Calling it on an empty <video> causes iOS to connect AirPlay audio-only.
    const activeVideo = Array.from(document.querySelectorAll('video')).find(
      (v) => v.readyState >= 1 && (v.currentSrc || v.src) && v.videoWidth > 0,
    ) as WebKitVideoEl | undefined;

    if (activeVideo && typeof activeVideo.webkitShowPlaybackTargetPicker === 'function') {
      try {
        activeVideo.webkitShowPlaybackTargetPicker();
        return;
      } catch {
        // Fall through to the full-screen TV guide sheet
      }
    }

    setShowGuide(true);
  };

  return (
    <>
      <motion.button
        type="button"
        onClick={handleAirPlay}
        whileTap={prefersReducedMotion ? undefined : { scale: 0.97 }}
        transition={{ duration: 0.22, ease: [0.22, 1, 0.36, 1] }}
        aria-label={externalDisplayConnected ? 'TV Display Connected — View Controls' : 'Cast to Apple TV'}
        className={`group relative w-full overflow-hidden rounded-[20px] border p-4 sm:p-5 text-left cursor-pointer transition-colors duration-200 ${
          externalDisplayConnected
            ? 'border-[#E50914]/40 bg-[#121317] shadow-[0_20px_50px_-20px_rgba(229,9,20,0.4)]'
            : 'border-white/10 bg-[#121317] hover:bg-[#1C1E26] shadow-[0_20px_50px_-20px_rgba(124,92,255,0.35)]'
        }`}
      >
        {/* Soft shimmering gradient sweep */}
        {!prefersReducedMotion && (
          <motion.span
            aria-hidden="true"
            animate={{ x: ['-120%', '140%'] }}
            transition={{ duration: 4.6, repeat: Infinity, repeatDelay: 2.2, ease: 'easeInOut' }}
            className={`pointer-events-none absolute inset-y-0 w-1/2 -skew-x-12 ${
              externalDisplayConnected
                ? 'bg-[linear-gradient(90deg,transparent,rgba(229,9,20,0.12),transparent)]'
                : 'bg-[linear-gradient(90deg,transparent,rgba(124,92,255,0.14),transparent)]'
            }`}
          />
        )}

        {/* Ambient glow corner */}
        <span
          aria-hidden="true"
          className={`pointer-events-none absolute -top-12 -left-10 w-44 h-44 rounded-full blur-3xl ${
            externalDisplayConnected ? 'bg-[#E50914]/15' : 'bg-[#7C5CFF]/20'
          }`}
        />

        <div className="relative z-10 flex items-center justify-between gap-4">
          <div className="flex items-center gap-4 min-w-0">
            {/* Animated concentric AirPlay beacon */}
            <div className="relative flex h-14 w-14 shrink-0 items-center justify-center">
              {!prefersReducedMotion && (
                <>
                  <motion.span
                    aria-hidden="true"
                    animate={{ scale: [0.9, 1.55], opacity: [0.55, 0] }}
                    transition={{ duration: 2.2, repeat: Infinity, ease: 'easeOut' }}
                    className={`absolute inset-0 rounded-[12px] border ${
                      externalDisplayConnected ? 'border-[#E50914]/60' : 'border-[#7C5CFF]/60'
                    }`}
                  />
                  <motion.span
                    aria-hidden="true"
                    animate={{ scale: [0.9, 1.85], opacity: [0.35, 0] }}
                    transition={{ duration: 2.2, delay: 0.75, repeat: Infinity, ease: 'easeOut' }}
                    className={`absolute inset-0 rounded-[12px] border ${
                      externalDisplayConnected ? 'border-[#E50914]/35' : 'border-[#7C5CFF]/35'
                    }`}
                  />
                </>
              )}
              <span
                className={`relative flex h-14 w-14 items-center justify-center rounded-[12px] text-[#FFFFFF] ${
                  externalDisplayConnected
                    ? 'bg-[#E50914] shadow-[0_12px_28px_-8px_rgba(229,9,20,0.6)]'
                    : 'bg-[#7C5CFF] shadow-[0_12px_28px_-8px_rgba(124,92,255,0.6)]'
                }`}
              >
                {externalDisplayConnected ? (
                  <Tv className="w-7 h-7 stroke-[2]" aria-hidden="true" />
                ) : (
                  <Airplay className="w-7 h-7 stroke-[2]" aria-hidden="true" />
                )}
              </span>
            </div>

            <div className="min-w-0 space-y-1">
              <div className="flex items-center gap-2">
                <span className="kino-section-title text-[#FFFFFF]">
                  {externalDisplayConnected ? 'Playing on TV' : 'Watch on Apple TV'}
                </span>
              </div>
              <p className="kino-caption text-[#A7ABBD] leading-snug">
                {externalDisplayConnected
                  ? `Full 16:9 HD${externalDisplayResolution ? ` (${externalDisplayResolution})` : ''} active`
                  : 'Full-screen HD TV mode or direct video AirPlay'}
              </p>
              {modelLabel && !externalDisplayConnected && (
                <p className="text-[11px] font-medium uppercase tracking-wider text-[#A7ABBD]/70">
                  Avoids audio-only AirPlay · {modelLabel}
                </p>
              )}
            </div>
          </div>

          <span className="kino-btn-glass shrink-0 rounded-full min-h-[44px] inline-flex items-center px-4 text-xs font-semibold text-[#FFFFFF]">
            {externalDisplayConnected ? 'HD On' : 'Guide'}
          </span>
        </div>
      </motion.button>

      <AnimatePresence>
        {showGuide && (
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: 0.22 }}
            className="fixed inset-0 z-50 flex items-end justify-center bg-[#000000]/80 backdrop-blur-md p-4 pb-[max(1rem,env(safe-area-inset-bottom))]"
            role="dialog"
            aria-modal="true"
            aria-label="Apple TV AirPlay guide"
            onClick={() => setShowGuide(false)}
          >
            <motion.div
              initial={prefersReducedMotion ? false : { y: 28, opacity: 0 }}
              animate={{ y: 0, opacity: 1 }}
              exit={prefersReducedMotion ? undefined : { y: 24, opacity: 0 }}
              transition={{ duration: 0.25, ease: [0.22, 1, 0.36, 1] }}
              onClick={(e) => e.stopPropagation()}
              className="w-full max-w-md rounded-[20px] border border-white/10 bg-[#121317] p-6 space-y-5 shadow-2xl"
            >
              <div className="flex items-center justify-between gap-3">
                <div className="flex items-center gap-3">
                  <span className="w-11 h-11 rounded-[12px] bg-[#7C5CFF]/20 border border-[#7C5CFF]/40 flex items-center justify-center text-[#7C5CFF]">
                    <Airplay className="w-5 h-5" aria-hidden="true" />
                  </span>
                  <div>
                    <h2 className="kino-section-title text-[#FFFFFF]">Watch on Apple TV</h2>
                    <p className="kino-caption text-[#A7ABBD]">Best quality &amp; remote control</p>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => setShowGuide(false)}
                  aria-label="Close Apple TV guide"
                  className="w-11 h-11 rounded-full bg-white/10 hover:bg-white/15 flex items-center justify-center text-[#FFFFFF] transition-colors cursor-pointer"
                >
                  <X className="w-4 h-4" aria-hidden="true" />
                </button>
              </div>

              <div className="space-y-3 text-[15px] text-[#A7ABBD] leading-relaxed">
                <div className="rounded-[12px] border border-[#7C5CFF]/30 bg-[#7C5CFF]/10 p-4 space-y-1">
                  <p className="text-xs font-semibold uppercase tracking-wider text-[#FFFFFF]">
                    1 · Sharpest Quality (Direct HD AirPlay)
                  </p>
                  <p className="text-[13px] leading-snug text-[#A7ABBD]">
                    Open any direct <strong className="text-[#FFFFFF]">Live TV</strong> channel first, then tap
                    the <strong className="text-[#FFFFFF]">AirPlay icon inside the video player</strong>. Your
                    Apple TV streams full HD video straight from the source instead of mirroring your phone screen.
                  </p>
                </div>

                <div className="rounded-[12px] border border-white/10 bg-[#1C1E26] p-4 space-y-1">
                  <p className="text-xs font-semibold uppercase tracking-wider text-[#FFFFFF]">
                    2 · Full-Screen TV Mirroring
                  </p>
                  <p className="text-[13px] leading-snug text-[#A7ABBD]">
                    Swipe down from the top-right corner of your iPhone, tap{' '}
                    <strong className="text-[#FFFFFF]">Screen Mirroring</strong>, and pick your Apple TV.
                    {isIosApp
                      ? ' Kino automatically switches the TV to native 16:9 HD desktop layout and turns your iPhone into a D-pad remote.'
                      : ' For crisp 16:9 instead of a portrait strip, rotate your iPhone sideways or open inside the Kino iOS app.'}
                  </p>
                </div>

                <div className="rounded-[12px] border border-white/10 bg-[#1C1E26] p-4 space-y-1 flex gap-3 items-start">
                  <Gamepad2 className="w-4 h-4 text-[#7C5CFF] shrink-0 mt-0.5" aria-hidden="true" />
                  <p className="text-[13px] leading-snug text-[#A7ABBD]">
                    <strong className="text-[#FFFFFF]">Apple TV Remote:</strong> Screen Mirroring cannot send
                    Siri Remote arrows back to an iPhone browser. For native Siri Remote control, install{' '}
                    <strong className="text-[#FFFFFF]">KinoTV</strong> on Apple TV, or use the iPhone D-pad
                    remote while mirroring in the Kino iOS app.
                  </p>
                </div>
              </div>

              <button
                type="button"
                onClick={() => {
                  setShowGuide(false);
                  onOpenLiveTv();
                }}
                className="kino-btn-primary w-full inline-flex items-center justify-center gap-2 min-h-[48px] px-4 rounded-full text-[15px] font-semibold active:scale-[0.97] transition-transform cursor-pointer"
              >
                <Tv className="w-4 h-4" aria-hidden="true" />
                <span>Open Live TV (Direct HD AirPlay)</span>
                <ArrowRight className="w-4 h-4" aria-hidden="true" />
              </button>
            </motion.div>
          </motion.div>
        )}
      </AnimatePresence>
    </>
  );
}
