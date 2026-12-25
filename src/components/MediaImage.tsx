import { useEffect, useState } from 'react';
import { fetchTitleDetails } from '@/src/lib/api';
import { formatKindLabel } from '@/src/lib/format';
import type { MediaItem } from '@/src/types/media';

interface MediaImageProps {
  item: MediaItem;
  variant: 'poster' | 'backdrop';
  className?: string;
  priority?: boolean;
  /** Disable remote metadata lookup when rendering dense grids or local-only hero shots */
  fetchRemote?: boolean;
}

export function MediaImage({
  item,
  variant,
  className = '',
  priority = false,
  fetchRemote = true,
}: MediaImageProps) {
  const initialSrc =
    variant === 'backdrop'
      ? (item.backdropUrl ?? item.posterUrl ?? null)
      : (item.posterUrl ?? item.backdropUrl ?? null);

  const [resolvedSrc, setResolvedSrc] = useState<string | null>(initialSrc);
  const [loaded, setLoaded] = useState(false);
  const [errored, setErrored] = useState(false);

  useEffect(() => {
    setResolvedSrc(initialSrc);
    setErrored(false);
    setLoaded(false);
  }, [initialSrc, item.kind, item.id]);

  useEffect(() => {
    if (!fetchRemote || initialSrc) return;
    let active = true;
    fetchTitleDetails(item.kind, item.id, 1).then((details) => {
      if (!active || !details) return;
      const nextUrl =
        variant === 'backdrop'
          ? (details.backdropUrl ?? details.posterUrl)
          : (details.posterUrl ?? details.backdropUrl);
      if (nextUrl) {
        setResolvedSrc(nextUrl);
      }
    });
    return () => {
      active = false;
    };
  }, [fetchRemote, initialSrc, item.kind, item.id, variant]);

  const showFallback = !resolvedSrc || errored;
  const isLoading = Boolean(resolvedSrc && !errored && !loaded);

  return (
    <div className={`relative overflow-hidden bg-[#121317] ${className}`}>
      {/* Shimmer placeholder while artwork loads */}
      {isLoading && (
        <div
          aria-hidden="true"
          className="kino-shimmer absolute inset-0"
        />
      )}

      {/* Calm fallback surface when no image is available or loading fails */}
      {showFallback && (
        <div className="absolute inset-0 flex flex-col justify-between p-3 bg-gradient-to-br from-[#1C1E26] to-[#121317]">
          <div className="flex items-center justify-between text-[12px] text-[#A7ABBD]">
            <span>{formatKindLabel(item.kind)}</span>
            <span>{item.year}</span>
          </div>

          <div className="space-y-1">
            <div className="h-px w-8 bg-white/10" aria-hidden="true" />
            <p
              className={`font-semibold text-[#FFFFFF] leading-tight text-balance ${
                variant === 'poster' ? 'text-[15px]' : 'text-[16px]'
              }`}
            >
              {item.title}
            </p>
            {item.genres[0] && (
              <p className="text-[12px] text-[#A7ABBD]">{item.genres.slice(0, 2).join(' · ')}</p>
            )}
          </div>
        </div>
      )}

      {resolvedSrc && !errored && (
        <img
          src={resolvedSrc}
          alt={item.title}
          loading={priority ? 'eager' : 'lazy'}
          decoding="async"
          referrerPolicy="no-referrer"
          onLoad={() => setLoaded(true)}
          onError={() => setErrored(true)}
          className={`absolute inset-0 w-full h-full object-cover transition-opacity duration-300 ${
            loaded ? 'opacity-100' : 'opacity-0'
          }`}
        />
      )}
    </div>
  );
}
