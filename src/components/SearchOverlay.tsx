import { Play, Search, X } from 'lucide-react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { MediaImage } from '@/src/components/MediaImage';
import { AnimatedTabs } from '@/src/components/ui/animated-tabs';
import { ALL_CATALOG_ITEMS } from '@/src/data/catalog';
import { fetchTitleDetails, paletteForTitle, searchRemoteTitles } from '@/src/lib/api';
import { formatKindLabel } from '@/src/lib/format';
import type { MediaItem, MediaKind } from '@/src/types/media';

interface SearchOverlayProps {
  open: boolean;
  tmdbConfigured: boolean;
  onClose: () => void;
  onSelect: (item: MediaItem) => void;
  onPlay: (item: MediaItem, season?: number, episode?: number, startTime?: number) => void;
}

export function SearchOverlay({
  open,
  tmdbConfigured,
  onClose,
  onSelect,
  onPlay,
}: SearchOverlayProps) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [query, setQuery] = useState('');
  const [filterKind, setFilterKind] = useState<'all' | MediaKind>('all');
  const [remoteResults, setRemoteResults] = useState<MediaItem[]>([]);
  const [searching, setSearching] = useState(false);

  // Direct ID launcher state
  const [showIdLauncher, setShowIdLauncher] = useState(false);
  const [idKind, setIdKind] = useState<MediaKind>('movie');
  const [idValue, setIdValue] = useState('');
  const [seasonValue, setSeasonValue] = useState('1');
  const [episodeValue, setEpisodeValue] = useState('1');
  const [idError, setIdError] = useState<string | null>(null);
  const [idLoading, setIdLoading] = useState(false);

  useEffect(() => {
    if (!open) return;
    const prevOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    window.setTimeout(() => inputRef.current?.focus(), 40);
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => {
      document.body.style.overflow = prevOverflow;
      window.removeEventListener('keydown', onKey);
    };
  }, [open, onClose]);

  const localMatches = useMemo(() => {
    const q = query.trim().toLowerCase();
    return ALL_CATALOG_ITEMS.filter((item) => {
      if (filterKind !== 'all' && item.kind !== filterKind) return false;
      if (!q) return true;
      return (
        item.title.toLowerCase().includes(q) ||
        item.genres.some((g) => g.toLowerCase().includes(q)) ||
        item.year.includes(q) ||
        String(item.id) === q
      );
    }).slice(0, q ? 20 : 18);
  }, [query, filterKind]);

  useEffect(() => {
    const q = query.trim();
    if (!open || q.length < 2) {
      setRemoteResults([]);
      setSearching(false);
      return;
    }

    const controller = new AbortController();
    const timer = window.setTimeout(async () => {
      setSearching(true);
      try {
        const res = await searchRemoteTitles(q, filterKind, controller.signal);
        if (controller.signal.aborted) return;
        const mapped: MediaItem[] = res.results.map((r) => ({
          ...r,
          tone: paletteForTitle(r.kind, r.id),
        }));
        setRemoteResults(mapped);
      } catch {
        if (!controller.signal.aborted) setRemoteResults([]);
      } finally {
        if (!controller.signal.aborted) setSearching(false);
      }
    }, 280);

    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [open, query, filterKind]);

  const combinedResults = useMemo(() => {
    const seen = new Set<string>();
    const merged: MediaItem[] = [];
    for (const item of [...localMatches, ...remoteResults]) {
      const k = `${item.kind}:${item.id}`;
      if (seen.has(k)) continue;
      seen.add(k);
      merged.push(item);
    }
    return merged.slice(0, 60);
  }, [localMatches, remoteResults]);

  const handleLaunchById = async (e: React.FormEvent) => {
    e.preventDefault();
    setIdError(null);
    const parsedId = Number.parseInt(idValue.trim(), 10);
    if (!Number.isInteger(parsedId) || parsedId < 1) {
      setIdError(`Enter a valid ${idKind === 'anime' ? 'AniList' : 'TMDB'} ID.`);
      return;
    }
    const parsedSeason = Math.max(1, Number.parseInt(seasonValue.trim(), 10) || 1);
    const parsedEpisode = Math.max(1, Number.parseInt(episodeValue.trim(), 10) || 1);

    setIdLoading(true);
    try {
      const details = await fetchTitleDetails(idKind, parsedId, idKind === 'tv' ? parsedSeason : 1);
      const item: MediaItem = {
        kind: idKind,
        id: parsedId,
        title: details?.title ?? `${formatKindLabel(idKind)} #${parsedId}`,
        year: details?.year ?? '',
        genres: details?.genres?.length ? details.genres : [formatKindLabel(idKind)],
        synopsis: details?.overview ?? '',
        rating: details?.rating ?? null,
        posterUrl: details?.posterUrl ?? null,
        backdropUrl: details?.backdropUrl ?? null,
        episodeCount: details?.episodeCount ?? null,
        seasonsCount: details?.seasons?.length ?? null,
        tone: paletteForTitle(idKind, parsedId),
      };
      onPlay(item, idKind === 'tv' ? parsedSeason : 1, idKind === 'movie' ? 1 : parsedEpisode, 0);
      onClose();
    } catch {
      setIdError('Unable to reach metadata right now.');
    } finally {
      setIdLoading(false);
    }
  };

  if (!open) return null;

  return (
    <div
      className="kino-backdrop-in fixed inset-0 z-50 bg-[#000000]/92 backdrop-blur-2xl overflow-y-auto pt-[env(safe-area-inset-top,0px)] pb-[calc(32px+env(safe-area-inset-bottom,0px))]"
      onClick={onClose}
      role="dialog"
      aria-modal="true"
      aria-label="Search movies, shows, and anime"
    >
      <div
        className="kino-modal-in max-w-5xl mx-auto px-4 md:px-8 py-8 md:py-12 space-y-8"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Search bar */}
        <div className="space-y-4">
          <div className="flex items-center gap-3">
            <div className="kino-input flex-1 flex items-center gap-3 min-h-[52px] px-4 rounded-full bg-[#1C1E26]/90 border border-white/10 focus-within:border-[#7C5CFF] transition-colors">
              <Search className="w-5 h-5 text-[#A7ABBD] shrink-0" aria-hidden="true" />
              <input
                ref={inputRef}
                type="text"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search any movie, TV show, or anime..."
                className="flex-1 bg-transparent text-[15px] md:text-[18px] font-medium text-[#FFFFFF] placeholder:text-[#A7ABBD]/70 border-0 focus:outline-none"
              />
            </div>
            <button
              type="button"
              onClick={onClose}
              aria-label="Close search"
              className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center shrink-0 cursor-pointer active:scale-[0.97] transition-all duration-200"
            >
              <X className="w-5 h-5" aria-hidden="true" />
            </button>
          </div>

          <div className="flex flex-wrap items-center justify-between gap-3">
            <AnimatedTabs
              layoutId="search-filter-tab"
              ariaLabel="Filter search results"
              value={filterKind}
              onChange={setFilterKind}
              tabs={[
                { id: 'all', label: 'All' },
                { id: 'movie', label: 'Movies' },
                { id: 'tv', label: 'Shows' },
                { id: 'anime', label: 'Anime' },
              ]}
            />

            <button
              type="button"
              onClick={() => setShowIdLauncher((v) => !v)}
              className="min-h-[44px] px-2 text-[12px] font-medium text-[#A7ABBD] hover:text-[#FFFFFF] underline underline-offset-4 transition-colors whitespace-nowrap shrink-0 cursor-pointer"
            >
              {showIdLauncher ? 'Hide ID launcher' : 'Play by TMDB / AniList ID'}
            </button>
          </div>
        </div>

        {/* Direct ID launcher for instant access to any movie, show, or anime */}
        {showIdLauncher && (
          <form
            onSubmit={handleLaunchById}
            className="p-5 rounded-[20px] bg-[#121317] border border-white/10 space-y-4"
          >
            <div className="flex flex-wrap items-center justify-between gap-2">
              <p className="text-[15px] font-semibold text-[#FFFFFF]">Open any title by ID</p>
              <span className="text-[12px] text-[#A7ABBD]">
                {idKind === 'anime' ? 'AniList ID' : 'TMDB ID'}
              </span>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-12 gap-3">
              <select
                value={idKind}
                onChange={(e) => setIdKind(e.target.value as MediaKind)}
                aria-label="Title type"
                className="kino-input sm:col-span-3 min-h-[44px] px-3.5 py-2.5 rounded-[12px] text-[15px] text-[#FFFFFF]"
              >
                <option value="movie">Movie</option>
                <option value="tv">TV Show</option>
                <option value="anime">Anime</option>
              </select>

              <input
                type="number"
                min={1}
                value={idValue}
                onChange={(e) => setIdValue(e.target.value)}
                placeholder={idKind === 'anime' ? 'e.g. 16498' : idKind === 'tv' ? 'e.g. 100088' : 'e.g. 693134'}
                aria-label="Title ID"
                className="kino-input sm:col-span-3 min-h-[44px] px-3.5 py-2.5 rounded-[12px] text-[15px] font-mono text-[#FFFFFF] placeholder:text-[#A7ABBD]/70"
              />

              {idKind === 'tv' && (
                <input
                  type="number"
                  min={1}
                  max={200}
                  value={seasonValue}
                  onChange={(e) => setSeasonValue(e.target.value)}
                  placeholder="Season"
                  aria-label="Season number"
                  className="kino-input sm:col-span-2 min-h-[44px] px-3.5 py-2.5 rounded-[12px] text-[15px] font-mono text-[#FFFFFF]"
                />
              )}

              {idKind !== 'movie' && (
                <input
                  type="number"
                  min={1}
                  max={9999}
                  value={episodeValue}
                  onChange={(e) => setEpisodeValue(e.target.value)}
                  placeholder="Episode"
                  aria-label="Episode number"
                  className={`kino-input ${idKind === 'tv' ? 'sm:col-span-2' : 'sm:col-span-3'} min-h-[44px] px-3.5 py-2.5 rounded-[12px] text-[15px] font-mono text-[#FFFFFF]`}
                />
              )}

              <button
                type="submit"
                disabled={idLoading}
                className={`kino-btn-primary ${
                  idKind === 'movie' ? 'sm:col-span-6' : idKind === 'tv' ? 'sm:col-span-2' : 'sm:col-span-3'
                } min-h-[44px] flex items-center justify-center gap-2 px-4 py-2.5 rounded-full text-[15px] font-semibold transition-all duration-200 disabled:opacity-40 cursor-pointer active:scale-[0.97]`}
              >
                <Play className="w-4 h-4 fill-current" aria-hidden="true" />
                <span>{idLoading ? 'Opening...' : 'Play'}</span>
              </button>
            </div>

            {idError && <p className="text-[12px] text-red-300">{idError}</p>}
          </form>
        )}

        {/* Search results */}
        <div className="space-y-4">
          <div className="flex items-center justify-between gap-2 text-[12px] text-[#A7ABBD]">
            <span>
              {searching
                ? 'Searching...'
                : `${combinedResults.length} ${combinedResults.length === 1 ? 'result' : 'results'}`}
            </span>
            <span>
              {tmdbConfigured ? 'Live TMDB + AniList search' : 'Live catalog + AniList search'}
            </span>
          </div>

          {searching && combinedResults.length === 0 ? (
            <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-4">
              {Array.from({ length: 6 }).map((_, i) => (
                <div key={i} className="space-y-2">
                  <div className="kino-shimmer aspect-[2/3] rounded-[12px]" />
                  <div className="kino-shimmer h-3.5 w-3/4 rounded-full" />
                  <div className="kino-shimmer h-3 w-1/2 rounded-full" />
                </div>
              ))}
            </div>
          ) : combinedResults.length === 0 && !searching ? (
            <div className="py-16 px-4 rounded-[20px] bg-[#121317] border border-white/10 text-center space-y-2">
              <p className="text-[18px] font-semibold text-[#FFFFFF]">No matching titles found</p>
              <p className="text-[15px] text-[#A7ABBD]">
                Try a different keyword, or use Play by TMDB / AniList ID above.
              </p>
            </div>
          ) : (
            <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-4">
              {combinedResults.map((item) => (
                <button
                  key={`${item.kind}-${item.id}`}
                  type="button"
                  onClick={() => {
                    onSelect(item);
                    onClose();
                  }}
                  className="text-left group cursor-pointer space-y-2 active:scale-[0.97] transition-transform duration-200"
                >
                  <div className="aspect-[2/3] rounded-[12px] overflow-hidden bg-[#121317] border border-white/10 transition-transform duration-200 group-hover:scale-[1.02]">
                    <MediaImage
                      item={item}
                      variant="poster"
                      className="w-full h-full"
                      fetchRemote={!item.posterUrl}
                    />
                  </div>
                  <div className="space-y-0.5">
                    <p className="text-[15px] font-medium text-[#FFFFFF] truncate">{item.title}</p>
                    <p className="text-[12px] text-[#A7ABBD] truncate">
                      {formatKindLabel(item.kind)} · {item.year || '—'}
                    </p>
                  </div>
                </button>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
