import { Calendar, Play } from 'lucide-react';
import { useEffect, useMemo, useState } from 'react';
import { fetchEpisodeCalendar, paletteForTitle } from '@/src/lib/api';
import type { CalendarEpisode, MediaItem, WatchProgressEntry } from '@/src/types/media';

interface EpisodeCalendarSectionProps {
  watchlist: MediaItem[];
  continueWatching: WatchProgressEntry[];
  onPlay: (item: MediaItem, season: number, episode: number, startTime: number) => void;
}

function formatRelativeAirDate(airMs: number, airDate: string): string {
  const now = new Date();
  const todayUtc = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate());
  const ep = new Date(airMs);
  const epUtc = Date.UTC(ep.getUTCFullYear(), ep.getUTCMonth(), ep.getUTCDate());
  const diffDays = Math.round((epUtc - todayUtc) / (24 * 60 * 60 * 1000));

  if (diffDays === 0) return 'Today';
  if (diffDays === 1) return 'Tomorrow';
  if (diffDays === -1) return 'Yesterday';
  if (diffDays > 1 && diffDays <= 14) return `In ${diffDays} days`;
  if (diffDays < -1 && diffDays >= -14) return `${Math.abs(diffDays)}d ago`;

  try {
    return new Intl.DateTimeFormat('en-GB', {
      day: 'numeric',
      month: 'short',
      year: 'numeric',
      timeZone: 'UTC',
    }).format(new Date(`${airDate}T12:00:00Z`));
  } catch {
    return airDate;
  }
}

export function EpisodeCalendarSection({
  watchlist,
  continueWatching,
  onPlay,
}: EpisodeCalendarSectionProps) {
  const [episodes, setEpisodes] = useState<CalendarEpisode[]>([]);
  const [loading, setLoading] = useState(false);

  const trackedShows = useMemo(() => {
    const seen = new Set<number>();
    const out: Array<{ id: number; title: string; posterUrl?: string | null }> = [];
    for (const item of watchlist) {
      if (item.kind !== 'tv' || seen.has(item.id)) continue;
      seen.add(item.id);
      out.push({ id: item.id, title: item.title, posterUrl: item.posterUrl });
    }
    for (const entry of continueWatching) {
      if (entry.kind !== 'tv' || seen.has(entry.id)) continue;
      seen.add(entry.id);
      out.push({ id: entry.id, title: entry.title, posterUrl: entry.posterUrl });
    }
    return out.slice(0, 20);
  }, [watchlist, continueWatching]);

  const trackedKey = trackedShows.map((s) => s.id).join(',');

  useEffect(() => {
    if (trackedShows.length === 0) {
      setEpisodes([]);
      return;
    }
    let active = true;
    setLoading(true);
    fetchEpisodeCalendar(trackedShows)
      .then((eps) => {
        if (active) setEpisodes(eps);
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [trackedKey]);

  const upcomingCount = useMemo(
    () => episodes.filter((ep) => ep.isUpcoming).length,
    [episodes],
  );

  return (
    <section className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="space-y-1">
          <div className="flex flex-wrap items-center gap-2.5 text-[#A7ABBD]">
            <Calendar className="w-4 h-4 text-[#7C5CFF]" aria-hidden="true" />
            <h2 className="kino-section-title">Episode Calendar</h2>
            {upcomingCount > 0 && (
              <span className="inline-flex items-center px-2.5 py-0.5 rounded-full bg-[#7C5CFF]/20 border border-[#7C5CFF]/40 text-[12px] font-medium text-[#FFFFFF]">
                New Seasons Out · {upcomingCount} upcoming
              </span>
            )}
          </div>
          <p className="text-[12px] text-[#A7ABBD]">
            Upcoming and recent air dates for TV shows in your watchlist and watch history.
          </p>
        </div>
      </div>

      {trackedShows.length === 0 ? (
        <div className="kino-panel rounded-[20px] py-10 px-6 text-center text-[15px] text-[#A7ABBD]">
          Save or start watching any TV show to track upcoming episode air dates right here.
        </div>
      ) : loading ? (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
          {Array.from({ length: 4 }).map((_, i) => (
            <div key={i} className="h-24 rounded-[12px] kino-shimmer" />
          ))}
        </div>
      ) : episodes.length === 0 ? (
        <div className="kino-panel rounded-[20px] py-10 px-6 text-center text-[15px] text-[#A7ABBD]">
          No upcoming or recent episodes found for your {trackedShows.length} tracked {trackedShows.length === 1 ? 'show' : 'shows'} in the next 6 months.
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
          {episodes.map((ep) => {
            const mediaItem: MediaItem = {
              kind: 'tv',
              id: ep.showId,
              title: ep.showTitle,
              year: ep.airDate.slice(0, 4),
              genres: ['Series'],
              synopsis: ep.overview || '',
              posterUrl: ep.posterUrl,
              backdropUrl: ep.stillUrl ?? ep.posterUrl,
              tone: paletteForTitle('tv', ep.showId),
            };
            const rel = formatRelativeAirDate(ep.airMs, ep.airDate);
            return (
              <div
                key={`${ep.showId}-s${ep.season}e${ep.episode}`}
                className="flex items-center gap-4 p-3 rounded-[12px] bg-[#121317] border border-white/10 hover:bg-[#1C1E26] transition-colors duration-200"
              >
                <div className="w-14 aspect-[2/3] rounded-[8px] overflow-hidden bg-[#1C1E26] shrink-0">
                  {ep.posterUrl && (
                    <img
                      src={ep.posterUrl}
                      alt={ep.showTitle}
                      referrerPolicy="no-referrer"
                      className="w-full h-full object-cover"
                    />
                  )}
                </div>
                <div className="min-w-0 flex-1 space-y-0.5">
                  <p className={`text-[12px] tabular-nums ${ep.isUpcoming ? 'text-[#7C5CFF] font-medium' : 'text-[#A7ABBD]'}`}>
                    {rel} · {ep.airDate} · S{ep.season} E{ep.episode}
                  </p>
                  <p className="text-[15px] font-semibold text-[#FFFFFF] truncate">{ep.showTitle}</p>
                  <p className="text-[12px] text-[#A7ABBD] truncate">{ep.episodeTitle}</p>
                </div>
                {!ep.isUpcoming && (
                  <button
                    type="button"
                    onClick={() => onPlay(mediaItem, ep.season, ep.episode, 0)}
                    aria-label={`Play ${ep.showTitle} S${ep.season} E${ep.episode}`}
                    className="kino-btn-primary w-10 h-10 rounded-full flex items-center justify-center shrink-0 cursor-pointer"
                  >
                    <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                  </button>
                )}
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}
