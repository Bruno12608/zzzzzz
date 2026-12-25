import { Check, ChevronLeft, ChevronRight, Film, Info, Play, Plus } from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import { useEffect, useState } from 'react';
import { formatEpisodeLabel, formatKindLabel, formatRuntime, formatTimecode } from '@/src/lib/format';
import type { MediaItem, WatchProgressEntry } from '@/src/types/media';

interface HeroSpotlightProps {
  items: MediaItem[];
  onPlay: (item: MediaItem, season?: number, episode?: number, startTime?: number) => void;
  onInspect: (item: MediaItem) => void;
  onWatchTrailer: (item: MediaItem) => void;
  isInWatchlist: (kind: MediaItem['kind'], id: number) => boolean;
  onToggleWatchlist: (item: MediaItem) => void;
  getLatestProgress: (kind: MediaItem['kind'], id: number) => WatchProgressEntry | null;
}

const SLIDE_DURATION_MS = 8000;

export function HeroSpotlight({
  items,
  onPlay,
  onInspect,
  onWatchTrailer,
  isInWatchlist,
  onToggleWatchlist,
  getLatestProgress,
}: HeroSpotlightProps) {
  const [index, setIndex] = useState(0);
  const [isPaused, setIsPaused] = useState(false);

  useEffect(() => {
    if (isPaused || items.length <= 1) return;
    const timer = window.setInterval(() => {
      setIndex((prev) => (prev + 1) % items.length);
    }, SLIDE_DURATION_MS);
    return () => window.clearInterval(timer);
  }, [isPaused, items.length, index]);

  const current = items[index] ?? items[0];
  if (!current) return null;

  const progress = getLatestProgress(current.kind, current.id);
  const canResume = Boolean(progress && !progress.completed && progress.position >= 10);
  const saved = isInWatchlist(current.kind, current.id);

  const metaParts: string[] = [formatKindLabel(current.kind)];
  if (current.year) metaParts.push(current.year);
  if (current.kind === 'tv' && current.seasonsCount) {
    metaParts.push(`${current.seasonsCount} ${current.seasonsCount === 1 ? 'season' : 'seasons'}`);
  } else if (current.kind === 'anime' && current.episodeCount) {
    metaParts.push(`${current.episodeCount} episodes`);
  } else if (current.runtime) {
    const rt = formatRuntime(current.runtime);
    if (rt) metaParts.push(rt);
  }
  if (current.genres.length > 0) metaParts.push(current.genres.slice(0, 2).join(', '));
  if (current.rating) metaParts.push(`${current.rating.toFixed(1)} rating`);

  const handlePrev = () => setIndex((prev) => (prev - 1 + items.length) % items.length);
  const handleNext = () => setIndex((prev) => (prev + 1) % items.length);

  return (
    <section
      className="relative w-full h-[60vh] min-h-[440px] max-h-[660px] flex items-end overflow-hidden bg-[#000000]"
      onMouseEnter={() => setIsPaused(true)}
      onMouseLeave={() => setIsPaused(false)}
      aria-label="Featured titles"
    >
      {/* Cross-fading full-bleed widescreen artwork */}
      <AnimatePresence mode="sync">
        <motion.div
          key={`${current.kind}-${current.id}`}
          initial={{ opacity: 0, scale: 1.03 }}
          animate={{ opacity: 1, scale: 1 }}
          exit={{ opacity: 0 }}
          transition={{ duration: 0.3, ease: [0.22, 1, 0.36, 1] }}
          className="absolute inset-0 bg-[#121317]"
        >
          {current.backdropUrl && (
            <img
              src={current.backdropUrl}
              alt={current.title}
              loading="eager"
              referrerPolicy="no-referrer"
              className="w-full h-full object-cover object-center"
            />
          )}
        </motion.div>
      </AnimatePresence>

      {/* Seamless fade into #000000 canvas */}
      <div
        aria-hidden="true"
        className="absolute inset-0 bg-gradient-to-b from-black/45 via-black/20 to-[#000000]"
      />
      <div
        aria-hidden="true"
        className="absolute inset-x-0 bottom-0 h-3/5 bg-gradient-to-t from-[#000000] via-[#000000]/75 to-transparent"
      />

      {/* Centered Hero Content */}
      <div className="relative z-20 w-full max-w-[1440px] mx-auto px-4 md:px-10 pt-20 pb-8 md:pb-12 flex flex-col items-center text-center gap-4">
        <AnimatePresence mode="wait">
          <motion.div
            key={`content-${current.kind}-${current.id}`}
            initial={{ opacity: 0, y: 12 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, y: -8 }}
            transition={{ duration: 0.26, ease: [0.22, 1, 0.36, 1] }}
            className="max-w-2xl w-full flex flex-col items-center gap-3"
          >
            <h1 className="kino-hero-title text-balance">
              {current.title}
            </h1>

            <div className="flex flex-wrap items-center justify-center gap-x-2 gap-y-1 text-[12px] md:text-[13px] text-[#A7ABBD] tabular-nums">
              {metaParts.map((part, i) => (
                <span key={`${part}-${i}`} className="flex items-center gap-2">
                  {i > 0 && (
                    <span aria-hidden="true" className="text-white/25">
                      ·
                    </span>
                  )}
                  <span>{part}</span>
                </span>
              ))}
            </div>

            <p className="hidden sm:block text-[15px] text-[#A7ABBD] leading-relaxed max-w-xl line-clamp-2">
              {current.synopsis}
            </p>

            {/* Primary white Play + secondary translucent glass buttons */}
            <div className="flex flex-wrap items-center justify-center gap-3 pt-2">
              <button
                type="button"
                onClick={() => {
                  if (canResume && progress) {
                    onPlay(current, progress.season, progress.episode, progress.position);
                  } else {
                    onPlay(current, 1, 1, 0);
                  }
                }}
                className="kino-btn-primary inline-flex min-h-[44px] items-center justify-center gap-2 px-6 rounded-full text-[15px] font-semibold whitespace-nowrap shrink-0 cursor-pointer"
              >
                <Play className="w-4 h-4 fill-current" aria-hidden="true" />
                <span>
                  {canResume && progress
                    ? `Resume ${
                        current.kind === 'movie'
                          ? formatTimecode(progress.position)
                          : formatEpisodeLabel(current.kind, progress.season, progress.episode)
                      }`
                    : 'Watch Now'}
                </span>
              </button>

              <button
                type="button"
                onClick={() => onToggleWatchlist(current)}
                className="kino-btn-glass inline-flex min-h-[44px] items-center justify-center gap-2 px-5 rounded-full text-[15px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
                aria-label={saved ? 'Remove from My List' : 'Add to My List'}
              >
                {saved ? (
                  <Check className="w-4 h-4 text-[#FFFFFF]" aria-hidden="true" />
                ) : (
                  <Plus className="w-4 h-4" aria-hidden="true" />
                )}
                <span>{saved ? 'In My List' : 'My List'}</span>
              </button>

              <button
                type="button"
                onClick={() => onWatchTrailer(current)}
                className="kino-btn-glass inline-flex min-h-[44px] items-center justify-center gap-2 px-4 rounded-full text-[14px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
              >
                <Film className="w-4 h-4" aria-hidden="true" />
                <span>Trailer</span>
              </button>

              <button
                type="button"
                onClick={() => onInspect(current)}
                className="kino-btn-glass inline-flex min-h-[44px] items-center justify-center gap-2 px-4 rounded-full text-[14px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
              >
                <Info className="w-4 h-4" aria-hidden="true" />
                <span>Details</span>
              </button>
            </div>
          </motion.div>
        </AnimatePresence>

        {/* Subtle centered progress dots + prev/next */}
        <div className="flex items-center justify-center gap-3 pt-1" data-tv-skip-subtree="true">
          <button
            type="button"
            onClick={handlePrev}
            aria-label="Previous featured title"
            className="kino-btn-glass hidden sm:flex w-11 h-11 rounded-full items-center justify-center cursor-pointer"
          >
            <ChevronLeft className="w-4 h-4" aria-hidden="true" />
          </button>

          <div className="flex items-center gap-2" role="tablist" aria-label="Spotlight slides">
            {items.map((item, i) => {
              const active = i === index;
              return (
                <button
                  key={`${item.kind}-${item.id}`}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  aria-label={`Show ${item.title}`}
                  onClick={() => setIndex(i)}
                  className={`relative h-1.5 rounded-full overflow-hidden transition-all duration-200 cursor-pointer ${
                    active ? 'w-10 bg-white/25' : 'w-2 bg-white/25 hover:bg-white/50'
                  }`}
                >
                  {active && (
                    <motion.span
                      key={`bar-${index}-${isPaused ? 'p' : 'r'}`}
                      initial={{ scaleX: 0 }}
                      animate={{ scaleX: isPaused ? 0.35 : 1 }}
                      transition={{
                        duration: isPaused ? 0.2 : SLIDE_DURATION_MS / 1000,
                        ease: 'linear',
                      }}
                      className="absolute inset-0 origin-left bg-[#FFFFFF] rounded-full"
                    />
                  )}
                </button>
              );
            })}
          </div>

          <button
            type="button"
            onClick={handleNext}
            aria-label="Next featured title"
            className="kino-btn-glass hidden sm:flex w-11 h-11 rounded-full items-center justify-center cursor-pointer"
          >
            <ChevronRight className="w-4 h-4" aria-hidden="true" />
          </button>
        </div>
      </div>
    </section>
  );
}
