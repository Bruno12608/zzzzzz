import { Film, Info, Play, RefreshCw, Sparkles, X } from 'lucide-react';
import { useEffect } from 'react';
import { MediaImage } from '@/src/components/MediaImage';
import { itemKey } from '@/src/data/catalog';
import { formatKindLabel } from '@/src/lib/format';
import type { MediaItem } from '@/src/types/media';

interface QuickPickModalProps {
  open: boolean;
  profileName: string;
  picks: MediaItem[];
  reasonByKey: Map<string, string>;
  onClose: () => void;
  onShuffle: () => void;
  onPlay: (item: MediaItem) => void;
  onWatchTrailer: (item: MediaItem) => void;
  onSelect: (item: MediaItem) => void;
}

export function QuickPickModal({
  open,
  profileName,
  picks,
  reasonByKey,
  onClose,
  onShuffle,
  onPlay,
  onWatchTrailer,
  onSelect,
}: QuickPickModalProps) {
  useEffect(() => {
    if (!open) return;
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => {
      document.body.style.overflow = prev;
      window.removeEventListener('keydown', onKey);
    };
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div
      className="kino-backdrop-in fixed inset-0 z-50 bg-black/85 backdrop-blur-xl flex items-center justify-center p-4 md:p-6 overflow-y-auto"
      onClick={onClose}
      role="dialog"
      aria-modal="true"
      aria-label="5 picks chosen for you"
    >
      <div
        className="kino-modal-in kino-panel relative w-full max-w-5xl rounded-[20px] bg-[#121317] border border-white/10 overflow-hidden shadow-[0_32px_90px_-12px_rgba(0,0,0,0.95)] my-auto"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Subtle top accent glow */}
        <div
          aria-hidden="true"
          className="absolute inset-x-0 top-0 h-44 pointer-events-none"
          style={{
            background:
              'radial-gradient(ellipse 65% 100% at 50% 0%, rgba(124,92,255,0.22) 0%, transparent 100%)',
          }}
        />

        <div className="relative p-6 md:p-8 space-y-6">
          {/* Header */}
          <div className="flex items-start justify-between gap-4">
            <div className="space-y-1.5">
              <div className="inline-flex items-center gap-1.5 text-[12px] uppercase tracking-[0.14em] text-[#7C5CFF] font-semibold">
                <Sparkles className="w-3.5 h-3.5" aria-hidden="true" />
                <span>Picked for {profileName}</span>
              </div>
              <h2 className="kino-page-title text-[#FFFFFF]">
                5 Quick Picks to Watch Tonight
              </h2>
              <p className="text-[15px] text-[#A7ABBD]">
                Hand-selected from your taste profile so you can press play in seconds.
              </p>
            </div>

            <button
              type="button"
              onClick={onClose}
              aria-label="Close quick picks"
              className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center shrink-0 cursor-pointer active:scale-[0.97] transition-all duration-200"
            >
              <X className="w-5 h-5" aria-hidden="true" />
            </button>
          </div>

          {/* 5 Picks Grid */}
          {picks.length === 0 ? (
            <div className="py-12 px-4 rounded-[20px] bg-[#1C1E26] border border-white/10 text-center text-[15px] text-[#A7ABBD]">
              Not enough titles in the current filter yet. Try switching to All or clearing your genre filter.
            </div>
          ) : (
            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-4">
              {picks.map((item, idx) => {
                const reason = reasonByKey.get(itemKey(item.kind, item.id));
                return (
                  <article
                    key={`quick-pick-${item.kind}-${item.id}`}
                    style={{ animationDelay: `${idx * 55}ms` }}
                    className="kino-animate-in kino-tile group rounded-[12px] overflow-hidden bg-[#1C1E26] border border-white/10 flex flex-col justify-between transition-all duration-200 hover:-translate-y-0.5 active:scale-[0.97]"
                  >
                    <button
                      type="button"
                      onClick={() => {
                        onClose();
                        onSelect(item);
                      }}
                      className="text-left cursor-pointer"
                    >
                      <div className="relative aspect-[2/3] w-full overflow-hidden bg-[#121317]">
                        <MediaImage
                          item={item}
                          variant="poster"
                          className="w-full h-full transition-transform duration-300 group-hover:scale-105"
                        />
                        <div className="absolute top-2.5 left-2.5 w-7 h-7 rounded-full bg-black/75 border border-white/20 backdrop-blur-sm flex items-center justify-center text-[12px] font-bold text-[#FFFFFF]">
                          {idx + 1}
                        </div>
                        {item.rating && (
                          <div className="absolute top-2.5 right-2.5 px-2 py-0.5 rounded-full bg-black/75 border border-white/15 backdrop-blur-sm text-[12px] font-semibold text-amber-200 tabular-nums">
                            {item.rating.toFixed(1)}
                          </div>
                        )}
                      </div>

                      <div className="p-3 space-y-1">
                        <h3 className="text-[15px] font-semibold text-[#FFFFFF] line-clamp-1">
                          {item.title}
                        </h3>
                        <p className="text-[12px] text-[#A7ABBD] truncate">
                          {formatKindLabel(item.kind)}
                          {item.year ? ` · ${item.year}` : ''}
                        </p>
                        <p className="text-[12px] text-[#A7ABBD]/90 line-clamp-2 min-h-[2rem] leading-snug">
                          {reason || item.genres.slice(0, 2).join(' · ') || 'Matches your taste'}
                        </p>
                      </div>
                    </button>

                    <div className="px-3 pb-3 pt-1 flex items-center gap-1.5">
                      <button
                        type="button"
                        onClick={() => {
                          onClose();
                          onPlay(item);
                        }}
                        className="kino-btn-primary min-h-[44px] flex-1 inline-flex items-center justify-center gap-1.5 py-2 rounded-full text-[12px] font-semibold cursor-pointer active:scale-[0.97] transition-all duration-200"
                      >
                        <Play className="w-3.5 h-3.5 fill-current" aria-hidden="true" />
                        <span>Play</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          onClose();
                          onWatchTrailer(item);
                        }}
                        aria-label={`Watch trailer for ${item.title}`}
                        title="Trailer"
                        className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center shrink-0 cursor-pointer active:scale-[0.97] transition-all duration-200"
                      >
                        <Film className="w-4 h-4" aria-hidden="true" />
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          onClose();
                          onSelect(item);
                        }}
                        aria-label={`Details for ${item.title}`}
                        title="Details & random scene"
                        className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center shrink-0 cursor-pointer active:scale-[0.97] transition-all duration-200"
                      >
                        <Info className="w-4 h-4" aria-hidden="true" />
                      </button>
                    </div>
                  </article>
                );
              })}
            </div>
          )}

          {/* Footer actions */}
          <div className="flex flex-wrap items-center justify-between gap-3 pt-3 border-t border-white/10">
            <p className="text-[12px] text-[#A7ABBD]">
              Tip: click any poster or Info to preview a random scene from that title.
            </p>
            <div className="flex items-center gap-2.5">
              <button
                type="button"
                onClick={onClose}
                className="kino-btn-glass min-h-[44px] px-5 py-2.5 rounded-full text-[15px] font-medium cursor-pointer active:scale-[0.97] transition-all duration-200"
              >
                Back to Browse
              </button>
              <button
                type="button"
                onClick={onShuffle}
                className="kino-btn-accent min-h-[44px] inline-flex items-center gap-2 px-5 py-2.5 rounded-full text-[15px] font-semibold cursor-pointer active:scale-[0.97] transition-all duration-200"
              >
                <RefreshCw className="w-4 h-4" aria-hidden="true" />
                <span>Pick 5 New Ones</span>
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
