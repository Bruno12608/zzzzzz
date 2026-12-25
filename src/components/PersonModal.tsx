import { Film, Loader2, Play, UserRound, X } from 'lucide-react';
import { useEffect, useState } from 'react';
import { MediaImage } from '@/src/components/MediaImage';
import { fetchPersonFilmography, paletteForTitle } from '@/src/lib/api';
import { formatKindLabel } from '@/src/lib/format';
import type { MediaItem } from '@/src/types/media';

interface PersonModalProps {
  personName: string | null;
  roleLabel?: 'Cast' | 'Director';
  onClose: () => void;
  onSelect: (item: MediaItem) => void;
  onPlay: (item: MediaItem) => void;
  onWatchTrailer: (item: MediaItem) => void;
}

export function PersonModal({
  personName,
  roleLabel,
  onClose,
  onSelect,
  onPlay,
  onWatchTrailer,
}: PersonModalProps) {
  const [loading, setLoading] = useState(false);
  const [items, setItems] = useState<MediaItem[]>([]);
  const [displayName, setDisplayName] = useState('');

  useEffect(() => {
    if (!personName) {
      setItems([]);
      setDisplayName('');
      return;
    }
    let active = true;
    setLoading(true);
    setDisplayName(personName);
    fetchPersonFilmography(personName)
      .then((res) => {
        if (!active) return;
        if (res) {
          setDisplayName(res.name || personName);
          setItems(
            res.items.map((it) => ({
              ...it,
              tone: paletteForTitle(it.kind, it.id),
            })),
          );
        } else {
          setItems([]);
        }
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [personName]);

  useEffect(() => {
    if (!personName) return;
    const prevOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => {
      document.body.style.overflow = prevOverflow;
      window.removeEventListener('keydown', onKey);
    };
  }, [personName, onClose]);

  if (!personName) return null;

  return (
    <div
      className="kino-backdrop-in fixed inset-0 z-[55] bg-black/85 backdrop-blur-2xl flex items-center justify-center p-4 md:p-6 overflow-y-auto"
      onClick={onClose}
      role="dialog"
      aria-modal="true"
      aria-label={`Filmography for ${displayName || personName}`}
    >
      <div
        className="kino-modal-in kino-panel relative w-full max-w-5xl max-h-[88vh] flex flex-col rounded-[20px] shadow-2xl overflow-hidden"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="shrink-0 px-4 md:px-6 py-4 border-b border-white/10 flex items-center justify-between gap-4">
          <div className="flex items-center gap-3.5 min-w-0">
            <div className="w-11 h-11 rounded-full bg-[#1C1E26] border border-white/10 flex items-center justify-center shrink-0">
              <UserRound className="w-5 h-5 text-[#FFFFFF]" aria-hidden="true" />
            </div>
            <div className="min-w-0">
              <p className="text-[12px] text-[#A7ABBD]">
                {roleLabel ? `${roleLabel} Filmography` : 'Filmography'}
              </p>
              <h2 className="text-[20px] md:text-[24px] font-bold text-[#FFFFFF] truncate">
                {displayName || personName}
              </h2>
            </div>
          </div>

          <button
            type="button"
            onClick={onClose}
            aria-label="Close filmography"
            className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center cursor-pointer shrink-0"
          >
            <X className="w-5 h-5" aria-hidden="true" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto p-4 md:p-6">
          {loading ? (
            <div className="py-20 flex flex-col items-center justify-center gap-3 text-[#A7ABBD]">
              <Loader2 className="w-6 h-6 animate-spin text-[#7C5CFF]" aria-hidden="true" />
              <p className="text-[15px]">Finding movies &amp; shows featuring {personName}...</p>
            </div>
          ) : items.length === 0 ? (
            <div className="py-20 text-center space-y-2">
              <p className="text-[18px] font-semibold text-[#FFFFFF]">No titles found for {personName}</p>
              <p className="text-[15px] text-[#A7ABBD]">Try selecting another cast member or director.</p>
            </div>
          ) : (
            <div className="space-y-4">
              <p className="text-[12px] text-[#A7ABBD] tabular-nums">
                {items.length} movie{items.length === 1 ? '' : 's'} &amp; series
              </p>
              <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5 gap-x-4 gap-y-6">
                {items.map((item) => (
                  <article key={`${item.kind}-${item.id}`} className="group flex flex-col">
                    <div
                      role="button"
                      tabIndex={0}
                      onClick={() => onSelect(item)}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter' || e.key === ' ') {
                          e.preventDefault();
                          onSelect(item);
                        }
                      }}
                      className="kino-tile relative aspect-[2/3] rounded-[12px] overflow-hidden bg-[#121317] cursor-pointer active:scale-[0.97]"
                    >
                      <MediaImage item={item} variant="poster" className="w-full h-full" />
                      <div
                        aria-hidden="true"
                        className="absolute inset-0 bg-gradient-to-t from-black/75 via-transparent to-transparent opacity-0 group-hover:opacity-100 transition-opacity duration-200"
                      />
                      <div className="absolute inset-x-2 bottom-2 flex items-center justify-end gap-1.5 opacity-0 translate-y-1 group-hover:opacity-100 group-hover:translate-y-0 transition-all duration-200">
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            onWatchTrailer(item);
                          }}
                          aria-label={`Watch trailer for ${item.title}`}
                          className="kino-btn-glass w-9 h-9 rounded-full flex items-center justify-center cursor-pointer"
                        >
                          <Film className="w-3.5 h-3.5" aria-hidden="true" />
                        </button>
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            onPlay(item);
                          }}
                          aria-label={`Play ${item.title}`}
                          className="kino-btn-primary w-9 h-9 rounded-full flex items-center justify-center cursor-pointer"
                        >
                          <Play className="w-3.5 h-3.5 fill-current ml-0.5" aria-hidden="true" />
                        </button>
                      </div>
                    </div>

                    <button
                      type="button"
                      onClick={() => onSelect(item)}
                      className="mt-2 text-left space-y-0.5 cursor-pointer"
                    >
                      <h3 className="text-[15px] font-medium text-[#FFFFFF] truncate">{item.title}</h3>
                      <p className="text-[12px] text-[#A7ABBD] truncate tabular-nums">
                        {formatKindLabel(item.kind)} · {item.year || '—'}
                        {item.rating ? ` · ${item.rating.toFixed(1)}` : ''}
                      </p>
                    </button>
                  </article>
                ))}
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
