import { Maximize2, Radio, X } from 'lucide-react';
import { HlsStreamPlayer } from '@/src/components/HlsStreamPlayer';
import type { MiniPlayerState } from '@/src/types/media';

interface MiniPlayerProps {
  state: MiniPlayerState | null;
  onExpand: () => void;
  onClose: () => void;
}

export function MiniPlayer({ state, onExpand, onClose }: MiniPlayerProps) {
  if (!state) return null;

  return (
    <aside
      aria-label={`Mini player: ${state.title}`}
      className="fixed bottom-[calc(92px+env(safe-area-inset-bottom,0px))] md:bottom-5 right-4 z-[52] w-[300px] sm:w-[360px] rounded-[20px] overflow-hidden bg-[#121317]/95 backdrop-blur-xl border border-white/10 shadow-[0_24px_60px_rgba(0,0,0,0.85)]"
    >
      <div className="px-3.5 py-2 flex items-center justify-between gap-2 border-b border-white/10">
        <div className="flex items-center gap-2 min-w-0">
          {state.type === 'tv' ? (
            <span className="kino-live-badge inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[10px] font-semibold tracking-wider shrink-0">
              <Radio className="w-2.5 h-2.5 animate-pulse" aria-hidden="true" />
              LIVE
            </span>
          ) : (
            <span className="text-[11px] font-medium uppercase tracking-wider text-[#A7ABBD] shrink-0">
              Trailer
            </span>
          )}
          <p className="text-xs font-semibold text-[#FFFFFF] truncate">{state.title}</p>
        </div>
        <div className="flex items-center gap-1 shrink-0">
          <button
            type="button"
            onClick={onExpand}
            aria-label="Expand player"
            title="Expand"
            className="w-9 h-9 rounded-full hover:bg-white/10 text-[#A7ABBD] hover:text-[#FFFFFF] flex items-center justify-center transition-all duration-200 active:scale-[0.97] cursor-pointer"
          >
            <Maximize2 className="w-4 h-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close mini player"
            title="Close"
            className="w-9 h-9 rounded-full hover:bg-white/10 text-[#A7ABBD] hover:text-[#FFFFFF] flex items-center justify-center transition-all duration-200 active:scale-[0.97] cursor-pointer"
          >
            <X className="w-4 h-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      <div className="aspect-video w-full bg-[#000000] relative">
        {state.type === 'tv' ? (
          <HlsStreamPlayer url={state.url} title={state.title} />
        ) : (
          <iframe
            key={state.videoId}
            src={`https://www.youtube-nocookie.com/embed/${state.videoId}?autoplay=1&rel=0&modestbranding=1`}
            title={`${state.title} Trailer`}
            allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
            allowFullScreen
            className="w-full h-full border-0"
          />
        )}
      </div>
    </aside>
  );
}
