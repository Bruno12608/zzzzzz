import { ChevronLeft, ChevronRight, Film, Play } from 'lucide-react';
import { useRef } from 'react';
import { MediaImage } from '@/src/components/MediaImage';
import { SectionReveal } from '@/src/components/ui/section-reveal';
import { paletteForTitle } from '@/src/lib/api';
import type { MediaItem, TopTenEntry } from '@/src/types/media';

interface TopTenRowProps {
  title: string;
  subtitle?: string;
  entries: TopTenEntry[];
  onSelect: (item: MediaItem) => void;
  onPlay: (item: MediaItem) => void;
  onWatchTrailer: (item: MediaItem) => void;
}

export function TopTenRow({
  title,
  subtitle,
  entries,
  onSelect,
  onPlay,
  onWatchTrailer,
}: TopTenRowProps) {
  const scrollerRef = useRef<HTMLDivElement>(null);

  if (entries.length === 0) return null;

  const scrollByAmount = (direction: -1 | 1) => {
    const node = scrollerRef.current;
    if (!node) return;
    node.scrollBy({ left: direction * node.clientWidth * 0.78, behavior: 'smooth' });
  };

  return (
    <SectionReveal className="space-y-3">
      <div className="flex items-end justify-between gap-4 px-4 md:px-10 max-w-[1440px] mx-auto">
        <div className="space-y-0.5">
          <div className="flex items-baseline gap-2">
            <h2 className="kino-section-title">{title}</h2>
            <span className="text-[12px] font-semibold text-[#7C5CFF] tabular-nums">
              Top 10
            </span>
          </div>
          {subtitle && (
            <p className="kino-caption">{subtitle}</p>
          )}
        </div>

        <div className="hidden sm:flex items-center gap-2">
          <button
            type="button"
            data-tv-skip="true"
            tabIndex={-1}
            onClick={() => scrollByAmount(-1)}
            aria-label={`Scroll ${title} left`}
            className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center cursor-pointer"
          >
            <ChevronLeft className="w-4 h-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            data-tv-skip="true"
            tabIndex={-1}
            onClick={() => scrollByAmount(1)}
            aria-label={`Scroll ${title} right`}
            className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center cursor-pointer"
          >
            <ChevronRight className="w-4 h-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      <div className="max-w-[1440px] mx-auto">
        <div
          ref={scrollerRef}
          data-tv-row-container="true"
          className="flex gap-3 md:gap-4 overflow-x-auto kino-row-scroll px-4 md:px-10 pb-3 pt-1 snap-x snap-mandatory scroll-pl-4 md:scroll-pl-10"
        >
          {entries.slice(0, 10).map(({ rank, item: rawItem }) => {
            const item: MediaItem = {
              ...rawItem,
              tone: paletteForTitle(rawItem.kind, rawItem.id),
            };
            return (
              <article
                key={`top10-${rank}-${item.kind}-${item.id}`}
                className="group relative snap-start shrink-0 flex items-end pl-12 sm:pl-14 md:pl-16 w-[54vw] max-w-[236px] sm:w-[228px] md:w-[248px] cursor-pointer active:scale-[0.97] transition-transform duration-200"
                onClick={() => onSelect(item)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    onSelect(item);
                  }
                }}
                tabIndex={0}
                role="button"
                aria-label={`Number ${rank}: ${item.title}`}
              >
                {/* Large outlined Oswald numeral beside poster */}
                <span
                  aria-hidden="true"
                  className="kino-rank-number select-none pointer-events-none absolute left-0 bottom-[-6px] z-0 leading-none"
                  style={{
                    fontSize: rank === 10 ? 'clamp(5.4rem, 9vw, 7.6rem)' : 'clamp(6.4rem, 10.5vw, 9rem)',
                    letterSpacing: rank === 10 ? '-0.08em' : '-0.03em',
                  }}
                >
                  {rank}
                </span>

                {/* 2:3 Poster card */}
                <div className="kino-tile relative z-10 w-full aspect-[2/3] rounded-[12px] overflow-hidden bg-[#121317]">
                  <MediaImage
                    item={item}
                    variant="poster"
                    className="w-full h-full transition-transform duration-300 ease-out group-hover:scale-[1.03]"
                  />

                  {rank <= 3 && (
                    <div
                      aria-hidden="true"
                      className="absolute top-0 inset-x-0 h-[3px] bg-[#E50914]"
                    />
                  )}

                  <div className="absolute inset-0 bg-gradient-to-t from-black/90 via-black/25 to-transparent opacity-0 group-hover:opacity-100 group-focus-visible:opacity-100 transition-opacity duration-200 flex flex-col justify-end p-3 gap-2">
                    <div className="space-y-0.5">
                      <p className="text-[13px] font-semibold text-[#FFFFFF] line-clamp-1">{item.title}</p>
                      <p className="text-[12px] text-[#A7ABBD] tabular-nums">
                        {item.kind === 'tv' ? 'Series' : 'Movie'}
                        {item.year ? ` · ${item.year}` : ''}
                        {item.rating ? ` · ${item.rating.toFixed(1)}` : ''}
                      </p>
                    </div>
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        data-tv-skip="true"
                        tabIndex={-1}
                        onClick={(e) => {
                          e.stopPropagation();
                          onPlay(item);
                        }}
                        className="kino-btn-primary flex-1 min-h-[36px] inline-flex items-center justify-center gap-1 rounded-full text-[12px] font-semibold cursor-pointer"
                      >
                        <Play className="w-3.5 h-3.5 fill-current" aria-hidden="true" />
                        <span>Play</span>
                      </button>
                      <button
                        type="button"
                        data-tv-skip="true"
                        tabIndex={-1}
                        onClick={(e) => {
                          e.stopPropagation();
                          onWatchTrailer(item);
                        }}
                        aria-label={`Trailer for ${item.title}`}
                        className="kino-btn-glass w-9 h-9 rounded-full flex items-center justify-center shrink-0 cursor-pointer"
                      >
                        <Film className="w-3.5 h-3.5" aria-hidden="true" />
                      </button>
                    </div>
                  </div>
                </div>
              </article>
            );
          })}
        </div>
      </div>
    </SectionReveal>
  );
}
