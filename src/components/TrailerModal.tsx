import { ExternalLink, PictureInPicture2, X } from 'lucide-react';
import { useEffect, useState } from 'react';
import { fetchTrailer } from '@/src/lib/api';
import type { MediaItem, TrailerResult } from '@/src/types/media';

interface TrailerModalProps {
  item: MediaItem | null;
  onClose: () => void;
  onMinimize?: (payload: { item: MediaItem; videoId: string; title: string }) => void;
}

export function TrailerModal({ item, onClose, onMinimize }: TrailerModalProps) {
  const [loading, setLoading] = useState(false);
  const [trailer, setTrailer] = useState<TrailerResult | null>(null);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    if (!item) {
      setTrailer(null);
      setFailed(false);
      return;
    }
    let active = true;
    setLoading(true);
    setFailed(false);
    setTrailer(null);

    fetchTrailer(item)
      .then((res) => {
        if (!active) return;
        if (res && /^[A-Za-z0-9_-]{11}$/.test(res.videoId)) {
          setTrailer(res);
        } else {
          setFailed(true);
        }
      })
      .catch(() => {
        if (active) setFailed(true);
      })
      .finally(() => {
        if (active) setLoading(false);
      });

    return () => {
      active = false;
    };
  }, [item]);

  useEffect(() => {
    if (!item) return;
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
  }, [item, onClose]);

  if (!item) return null;

  const ytSearchUrl = `https://www.youtube.com/results?search_query=${encodeURIComponent(
    `${item.title} ${item.year || ''} official trailer`.trim(),
  )}`;

  return (
    <div
      className="kino-backdrop-in fixed inset-0 z-[60] bg-black/90 backdrop-blur-2xl flex items-center justify-center p-4 md:p-8"
      onClick={onClose}
      role="dialog"
      aria-modal="true"
      aria-label={`${item.title} Trailer`}
    >
      <div
        className="kino-modal-in kino-panel w-full max-w-5xl rounded-[20px] overflow-hidden shadow-2xl"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="px-4 md:px-5 py-3 flex items-center justify-between gap-4 border-b border-white/10">
          <div className="min-w-0">
            <h2 className="text-[15px] md:text-[16px] font-semibold text-[#FFFFFF] truncate">
              {item.title} — Trailer
            </h2>
            <p className="text-[12px] text-[#A7ABBD] truncate">
              {trailer?.title || `${item.year || ''} ${item.kind === 'movie' ? 'Film' : item.kind === 'tv' ? 'Series' : 'Anime'}`.trim()}
            </p>
          </div>
          <div className="flex items-center gap-2 shrink-0">
            {onMinimize && trailer && (
              <button
                type="button"
                onClick={() => onMinimize({ item, videoId: trailer.videoId, title: item.title })}
                aria-label="Play trailer in mini-player"
                title="Play in mini-player"
                className="kino-btn-glass hidden sm:inline-flex min-h-[38px] items-center gap-1.5 px-3.5 rounded-full text-[12px] font-medium whitespace-nowrap cursor-pointer"
              >
                <PictureInPicture2 className="w-3.5 h-3.5" aria-hidden="true" />
                <span>Mini-Player</span>
              </button>
            )}
            <a
              href={trailer ? `https://www.youtube.com/watch?v=${trailer.videoId}` : ytSearchUrl}
              target="_blank"
              rel="noreferrer"
              className="kino-btn-glass hidden sm:inline-flex min-h-[38px] items-center gap-1.5 px-3.5 rounded-full text-[12px] font-medium whitespace-nowrap"
            >
              <span>YouTube</span>
              <ExternalLink className="w-3.5 h-3.5" aria-hidden="true" />
            </a>
            <button
              type="button"
              onClick={onClose}
              aria-label="Close trailer"
              className="kino-btn-glass w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
            >
              <X className="w-4 h-4" aria-hidden="true" />
            </button>
          </div>
        </div>

        <div className="relative aspect-video w-full bg-[#000000] flex items-center justify-center">
          {loading && (
            <div className="w-full h-full kino-shimmer flex items-center justify-center">
              <p className="text-[15px] text-[#A7ABBD]">Finding official trailer...</p>
            </div>
          )}

          {!loading && trailer && (
            <iframe
              key={trailer.videoId}
              src={`https://www.youtube-nocookie.com/embed/${trailer.videoId}?autoplay=1&rel=0&modestbranding=1`}
              title={`${item.title} Trailer`}
              allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
              allowFullScreen
              className="w-full h-full border-0"
            />
          )}

          {!loading && failed && (
            <div className="text-center space-y-4 px-6">
              <p className="text-[18px] font-semibold text-[#FFFFFF]">
                Trailer embed unavailable for this title
              </p>
              <a
                href={ytSearchUrl}
                target="_blank"
                rel="noreferrer"
                className="kino-btn-primary inline-flex min-h-[44px] items-center gap-2 px-6 rounded-full text-[14px] font-semibold"
              >
                <span>Search Trailer on YouTube</span>
                <ExternalLink className="w-4 h-4" aria-hidden="true" />
              </a>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
