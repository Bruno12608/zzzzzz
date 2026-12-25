import {
  ArrowLeft,
  BarChart3,
  Check,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Film,
  Info,
  Loader2,
  Play,
  Plus,
  Sparkles,
  Users,
  X,
} from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { MediaImage } from '@/src/components/MediaImage';
import { ProfileAvatar } from '@/src/components/ProfileSwitcher';
import { QuickPickModal } from '@/src/components/QuickPickModal';
import { ContinueWatchingRow, ShelfRow } from '@/src/components/ShelfRow';
import { TopTenRow } from '@/src/components/TopTenRow';
import { AnimatedTabs } from '@/src/components/ui/animated-tabs';
import { BlurVignetteOverlay } from '@/src/components/ui/blur-vignette';
import { ShineButton } from '@/src/components/ui/shine-button';
import { HERO_SPOTLIGHT_ITEMS, itemKey } from '@/src/data/catalog';
import { fetchDiscoverTitles, fetchTopTen, paletteForTitle } from '@/src/lib/api';
import { formatEpisodeLabel, formatKindLabel, formatRuntime, formatTimecode } from '@/src/lib/format';
import { buildTasteSummary, computeRecommendations } from '@/src/lib/recommendations';
import type { MediaItem, ProfileDefinition, TopTenEntry, WatchProgressEntry } from '@/src/types/media';

interface MoviesAndTvViewProps {
  catalogItems: MediaItem[];
  initialKind?: 'all' | 'movie' | 'tv';
  tmdbConfigured: boolean;
  activeProfile: ProfileDefinition;
  watchlist: MediaItem[];
  history: WatchProgressEntry[];
  likedKeys: string[];
  dislikedKeys: string[];
  remoteRecs?: MediaItem[];
  remoteDiscoveryPool?: MediaItem[];
  isInWatchlist: (kind: MediaItem['kind'], id: number) => boolean;
  onToggleWatchlist: (item: MediaItem) => void;
  onResumeEntry: (entry: WatchProgressEntry) => void;
  onRemoveProgress: (key: string) => void;
  getLatestProgress: (kind: MediaItem['kind'], id: number) => WatchProgressEntry | null;
  onSelect: (item: MediaItem) => void;
  onPlay: (item: MediaItem, season?: number, episode?: number, startTime?: number) => void;
  onWatchTrailer: (item: MediaItem) => void;
  onOpenMatchTonight?: () => void;
  onOpenTasteStats?: () => void;
  onOpenProfilePicker?: () => void;
}

type SortMode = 'for-you' | 'popular' | 'top_rated' | 'newest';

const BROWSE_GENRES = [
  'All',
  'Action',
  'Adventure',
  'Animation',
  'Comedy',
  'Crime',
  'Documentary',
  'Drama',
  'Family',
  'Fantasy',
  'History',
  'Horror',
  'Mystery',
  'Romance',
  'Sci-Fi',
  'Thriller',
];

type MoodFilterId =
  | 'all'
  | 'short'
  | 'true-story'
  | 'dark-crime'
  | 'feel-good'
  | 'weekend-binge'
  | 'epic'
  | 'critics';

const MOOD_FILTERS: Array<{
  id: MoodFilterId;
  label: string;
  apiGenre?: string;
  forceKind?: 'movie' | 'tv';
}> = [
  { id: 'short', label: 'Under 100 min', forceKind: 'movie' },
  { id: 'true-story', label: 'True Story', apiGenre: 'Documentary' },
  { id: 'dark-crime', label: 'Dark Crime', apiGenre: 'Crime' },
  { id: 'feel-good', label: 'Feel-Good', apiGenre: 'Comedy' },
  { id: 'weekend-binge', label: 'Weekend Binge', forceKind: 'tv' },
  { id: 'epic', label: 'Epic Adventure', apiGenre: 'Adventure' },
  { id: 'critics', label: 'Top Rated 7.5+' },
];

function normalizeBrowseGenre(raw: string): string | null {
  const lower = raw.trim().toLowerCase();
  if (!lower) return null;
  if (lower.includes('sci-fi') || lower.includes('science fiction')) return 'Sci-Fi';
  if (lower.includes('action')) return 'Action';
  if (lower.includes('adventure')) return 'Adventure';
  if (lower.includes('animation') || lower.includes('anime')) return 'Animation';
  if (lower.includes('comedy')) return 'Comedy';
  if (lower.includes('crime')) return 'Crime';
  if (lower.includes('doc')) return 'Documentary';
  if (lower.includes('drama')) return 'Drama';
  if (lower.includes('family')) return 'Family';
  if (lower.includes('fantasy')) return 'Fantasy';
  if (lower.includes('history')) return 'History';
  if (lower.includes('horror')) return 'Horror';
  if (lower.includes('mystery')) return 'Mystery';
  if (lower.includes('romance')) return 'Romance';
  if (lower.includes('thriller')) return 'Thriller';
  return null;
}

function genreRowHeading(genre: string, kind: 'all' | 'movie' | 'tv'): string {
  if (kind === 'movie') return `${genre} Movies`;
  if (kind === 'tv') return `${genre} TV Shows`;
  return genre;
}

function mapDiscoverResults(
  results: Array<Omit<MediaItem, 'tone'>>,
): MediaItem[] {
  return results.map((r) => ({
    ...r,
    tone: paletteForTitle(r.kind, r.id),
  }));
}

function dedupeItems(items: MediaItem[]): MediaItem[] {
  const seen = new Set<string>();
  const out: MediaItem[] = [];
  for (const item of items) {
    const k = itemKey(item.kind, item.id);
    if (seen.has(k)) continue;
    seen.add(k);
    out.push(item);
  }
  return out;
}

export function MoviesAndTvView({
  catalogItems,
  initialKind = 'all',
  tmdbConfigured,
  activeProfile,
  watchlist,
  history,
  likedKeys,
  dislikedKeys,
  remoteRecs = [],
  remoteDiscoveryPool = [],
  isInWatchlist,
  onToggleWatchlist,
  onResumeEntry,
  onRemoveProgress,
  getLatestProgress,
  onSelect,
  onPlay,
  onWatchTrailer,
  onOpenMatchTonight,
  onOpenTasteStats,
  onOpenProfilePicker,
}: MoviesAndTvViewProps) {
  const [kindFilter, setKindFilter] = useState<'all' | 'movie' | 'tv'>(initialKind);
  const [sortMode, setSortMode] = useState<SortMode>('for-you');
  const [selectedGenre, setSelectedGenre] = useState<string>('All');
  const [moodFilter, setMoodFilter] = useState<MoodFilterId>('all');
  const [heroIndex, setHeroIndex] = useState(0);
  const [heroPaused, setHeroPaused] = useState(false);

  // Filtered grid remote pagination state
  const [gridRemoteItems, setGridRemoteItems] = useState<MediaItem[]>([]);
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(true);
  const [loadingRemote, setLoadingRemote] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const [catalogSource, setCatalogSource] = useState<'tmdb' | 'cinemeta'>(
    tmdbConfigured ? 'tmdb' : 'cinemeta',
  );

  // Netflix browse shelves live state
  const [trendingShelf, setTrendingShelf] = useState<MediaItem[]>([]);
  const [topRatedShelf, setTopRatedShelf] = useState<MediaItem[]>([]);
  const [newestShelf, setNewestShelf] = useState<MediaItem[]>([]);
  const [genreShelves, setGenreShelves] = useState<Record<string, MediaItem[]>>({});
  const [loadingShelves, setLoadingShelves] = useState(false);

  const [quickPickOpen, setQuickPickOpen] = useState(false);
  const [quickPickItems, setQuickPickItems] = useState<MediaItem[]>([]);
  const [topTenEntries, setTopTenEntries] = useState<TopTenEntry[]>([]);
  const [topTenSource, setTopTenSource] = useState<'tmdb-trending-day' | 'cinemeta-top'>('tmdb-trending-day');
  const sentinelRef = useRef<HTMLDivElement>(null);
  const gridRequestIdRef = useRef(0);
  const shelfRequestIdRef = useRef(0);

  // Fetch real live Top 10 rankings for movies/shows
  useEffect(() => {
    let active = true;
    fetchTopTen(kindFilter)
      .then((res) => {
        if (!active) return;
        setTopTenEntries(res.items);
        setTopTenSource(res.source);
      })
      .catch(() => {
        if (active) setTopTenEntries([]);
      });
    return () => {
      active = false;
    };
  }, [kindFilter]);

  useEffect(() => {
    setKindFilter(initialKind);
    setHeroIndex(0);
  }, [initialKind]);

  const isBrowseMode = selectedGenre === 'All' && moodFilter === 'all' && sortMode === 'for-you';
  const discoverSort =
    sortMode === 'top_rated' ? 'top_rated' : sortMode === 'newest' ? 'newest' : 'popular';

  const matchesKind = useCallback(
    (item: { kind: MediaItem['kind'] }) => {
      if (kindFilter === 'all') return item.kind === 'movie' || item.kind === 'tv';
      if (kindFilter === 'movie') return item.kind === 'movie';
      return item.kind === 'tv';
    },
    [kindFilter],
  );

  // Personal taste summary scoped to Movies & TV profile
  const tasteSummary = useMemo(
    () =>
      buildTasteSummary({
        profile: activeProfile,
        watchlist: watchlist.filter((w) => w.kind === 'movie' || w.kind === 'tv'),
        history: history.filter((h) => h.kind === 'movie' || h.kind === 'tv'),
        likedKeys,
        dislikedKeys,
      }),
    [activeProfile, watchlist, history, likedKeys, dislikedKeys],
  );

  // Up to 3 clean browsable genres derived from the user's real taste profile
  const topBrowseGenres = useMemo(() => {
    const out: string[] = [];
    const seen = new Set<string>();
    const add = (raw: string) => {
      const normalized = normalizeBrowseGenre(raw);
      if (normalized && !seen.has(normalized)) {
        seen.add(normalized);
        out.push(normalized);
      }
    };
    tasteSummary.topGenres.forEach(add);
    activeProfile.starterGenres.forEach(add);
    ['Action', 'Drama', 'Sci-Fi', 'Thriller', 'Comedy'].forEach(add);
    return out.slice(0, 3);
  }, [tasteSummary.topGenres, activeProfile.starterGenres]);

  const topGenresKey = topBrowseGenres.join('|');

  // Fetch live curated Netflix shelves whenever Movies/TV tab or top taste genres change
  useEffect(() => {
    const reqId = ++shelfRequestIdRef.current;
    setLoadingShelves(true);

    const genreList = topGenresKey ? topGenresKey.split('|').filter(Boolean) : [];
    Promise.all([
      fetchDiscoverTitles(kindFilter, 'popular', 1, 'All'),
      fetchDiscoverTitles(kindFilter, 'top_rated', 1, 'All'),
      fetchDiscoverTitles(kindFilter, 'newest', 1, 'All'),
      ...genreList.map((g) => fetchDiscoverTitles(kindFilter, 'popular', 1, g)),
    ])
      .then(([popularRes, topRatedRes, newestRes, ...genreResults]) => {
        if (shelfRequestIdRef.current !== reqId) return;
        setTrendingShelf(mapDiscoverResults(popularRes.results));
        setTopRatedShelf(mapDiscoverResults(topRatedRes.results));
        setNewestShelf(mapDiscoverResults(newestRes.results));
        if (popularRes.catalogSource) setCatalogSource(popularRes.catalogSource);

        const nextGenreMap: Record<string, MediaItem[]> = {};
        genreList.forEach((g, idx) => {
          const res = genreResults[idx];
          if (res) nextGenreMap[g] = mapDiscoverResults(res.results);
        });
        setGenreShelves(nextGenreMap);
      })
      .finally(() => {
        if (shelfRequestIdRef.current === reqId) setLoadingShelves(false);
      });
  }, [kindFilter, topGenresKey, tmdbConfigured]);

  // Fetch paginated grid results when in Filtered Grid Mode
  useEffect(() => {
    if (isBrowseMode) return;
    const reqId = ++gridRequestIdRef.current;
    setLoadingRemote(true);
    setPage(1);
    setHasMore(true);

    fetchDiscoverTitles(kindFilter, discoverSort, 1, selectedGenre)
      .then((res) => {
        if (gridRequestIdRef.current !== reqId) return;
        setGridRemoteItems(mapDiscoverResults(res.results));
        setHasMore(res.hasMore);
        if (res.catalogSource) setCatalogSource(res.catalogSource);
      })
      .finally(() => {
        if (gridRequestIdRef.current === reqId) setLoadingRemote(false);
      });
  }, [isBrowseMode, kindFilter, discoverSort, selectedGenre, tmdbConfigured]);

  const handleLoadMore = useCallback(() => {
    if (isBrowseMode || loadingRemote || loadingMore || !hasMore) return;
    const reqId = gridRequestIdRef.current;
    const nextPage = page + 1;
    setLoadingMore(true);
    fetchDiscoverTitles(kindFilter, discoverSort, nextPage, selectedGenre)
      .then((res) => {
        if (gridRequestIdRef.current !== reqId) return;
        const mapped = mapDiscoverResults(res.results);
        setGridRemoteItems((prev) => {
          const seen = new Set(prev.map((x) => itemKey(x.kind, x.id)));
          const added = mapped.filter((x) => !seen.has(itemKey(x.kind, x.id)));
          return [...prev, ...added];
        });
        setPage(nextPage);
        setHasMore(res.hasMore && mapped.length > 0);
      })
      .finally(() => {
        if (gridRequestIdRef.current === reqId) setLoadingMore(false);
      });
  }, [isBrowseMode, loadingRemote, loadingMore, hasMore, page, kindFilter, discoverSort, selectedGenre]);

  useEffect(() => {
    if (isBrowseMode) return;
    const node = sentinelRef.current;
    if (!node || !hasMore || loadingRemote) return;
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) {
          handleLoadMore();
        }
      },
      { rootMargin: '600px 0px' },
    );
    observer.observe(node);
    return () => observer.disconnect();
  }, [isBrowseMode, hasMore, loadingRemote, handleLoadMore]);

  // Combined candidate pool for smart taste recommendations
  const browsePool = useMemo(() => {
    const allGenreItems = Object.values(genreShelves).flat();
    return dedupeItems([
      ...remoteRecs,
      ...remoteDiscoveryPool,
      ...trendingShelf,
      ...allGenreItems,
      ...topRatedShelf,
      ...newestShelf,
      ...catalogItems,
    ]).filter(matchesKind);
  }, [
    remoteRecs,
    remoteDiscoveryPool,
    trendingShelf,
    genreShelves,
    topRatedShelf,
    newestShelf,
    catalogItems,
    matchesKind,
  ]);

  // Grid pool when filtering
  const gridPool = useMemo(() => {
    const sources =
      selectedGenre === 'All' && sortMode === 'for-you'
        ? [...gridRemoteItems, ...catalogItems]
        : [
            ...gridRemoteItems,
            ...(selectedGenre === 'All'
              ? catalogItems
              : catalogItems.filter((i) =>
                  i.genres.some((g) => normalizeBrowseGenre(g) === selectedGenre || g === selectedGenre),
                )),
          ];
    return dedupeItems(sources).filter(matchesKind);
  }, [gridRemoteItems, catalogItems, selectedGenre, sortMode, matchesKind]);

  const signalContext = useMemo(
    () => ({
      profile: activeProfile,
      watchlist,
      history,
      likedKeys,
      dislikedKeys,
    }),
    [activeProfile, watchlist, history, likedKeys, dislikedKeys],
  );

  const recommendedBrowseList = useMemo(
    () => computeRecommendations(browsePool, signalContext, browsePool.length),
    [browsePool, signalContext],
  );

  const recommendedGridList = useMemo(
    () => computeRecommendations(gridPool, signalContext, gridPool.length),
    [gridPool, signalContext],
  );

  const reasonByKey = useMemo(() => {
    const map = new Map<string, string>();
    for (const rec of recommendedBrowseList) {
      map.set(itemKey(rec.item.kind, rec.item.id), rec.reason);
    }
    for (const rec of recommendedGridList) {
      const k = itemKey(rec.item.kind, rec.item.id);
      if (!map.has(k)) map.set(k, rec.reason);
    }
    return map;
  }, [recommendedBrowseList, recommendedGridList]);

  const watchedCompletedSet = useMemo(
    () =>
      new Set(
        history
          .filter((h) => h.completed)
          .map((h) => itemKey(h.kind, h.id)),
      ),
    [history],
  );

  const dislikedSet = useMemo(() => new Set(dislikedKeys), [dislikedKeys]);
  const likedSet = useMemo(() => new Set(likedKeys), [likedKeys]);

  // Continue watching filtered to current tab (keep anime alongside TV shows when on tv/all if user watches it)
  const continueWatchingFiltered = useMemo(
    () =>
      history.filter((entry) => {
        if (entry.completed) return false;
        if (kindFilter === 'movie') return entry.kind === 'movie';
        if (kindFilter === 'tv') return entry.kind === 'tv' || entry.kind === 'anime';
        return entry.kind === 'movie' || entry.kind === 'tv';
      }),
    [history, kindFilter],
  );

  // My List filtered to current tab
  const myListFiltered = useMemo(
    () => watchlist.filter(matchesKind),
    [watchlist, matchesKind],
  );

  // Featured hero slides for the active tab (Movies / TV / All)
  const heroSlides = useMemo(() => {
    const preferred = recommendedBrowseList
      .map((r) => r.item)
      .filter((item) => {
        const k = itemKey(item.kind, item.id);
        return Boolean(item.backdropUrl) && !watchedCompletedSet.has(k);
      });
    const fallback = HERO_SPOTLIGHT_ITEMS.filter(matchesKind);
    const merged = dedupeItems([...preferred.slice(0, 4), ...fallback]);
    return merged.slice(0, 5);
  }, [recommendedBrowseList, watchedCompletedSet, matchesKind]);

  useEffect(() => {
    if (heroIndex >= heroSlides.length) {
      setHeroIndex(0);
    }
  }, [heroIndex, heroSlides.length]);

  useEffect(() => {
    if (!isBrowseMode || heroPaused || heroSlides.length <= 1) return;
    const timer = window.setInterval(() => {
      setHeroIndex((prev) => (prev + 1) % heroSlides.length);
    }, 9000);
    return () => window.clearInterval(timer);
  }, [isBrowseMode, heroPaused, heroSlides.length]);

  // Personalized Netflix shelves with lightweight cross-row deduplication
  const curatedShelves = useMemo(() => {
    const usedKeys = new Set<string>();
    const takeUnique = (items: MediaItem[], limit = 16, markUsed = true): MediaItem[] => {
      const out: MediaItem[] = [];
      for (const item of items) {
        const k = itemKey(item.kind, item.id);
        if (dislikedSet.has(k) || usedKeys.has(k)) continue;
        if (out.some((o) => itemKey(o.kind, o.id) === k)) continue;
        out.push(item);
        if (markUsed) usedKeys.add(k);
        if (out.length >= limit) break;
      }
      return out;
    };

    // 1. We Think You'll Like This (top unseen picks for active profile)
    const unseenRecs = recommendedBrowseList
      .map((r) => r.item)
      .filter((item) => !watchedCompletedSet.has(itemKey(item.kind, item.id)));
    const weThinkYouLike = takeUnique(unseenRecs, 16, true);

    // 2. "Because you watched X" shelves (up to 2 distinct strong seeds)
    const candidateSeeds = history
      .filter((h) => h.kind === 'movie' || h.kind === 'tv')
      .slice()
      .sort((a, b) => {
        const aLiked = likedSet.has(itemKey(a.kind, a.id)) ? 1 : 0;
        const bLiked = likedSet.has(itemKey(b.kind, b.id)) ? 1 : 0;
        if (aLiked !== bLiked) return bLiked - aLiked;
        return b.updatedAt - a.updatedAt;
      });

    const uniqueSeeds: WatchProgressEntry[] = [];
    const seenSeedKeys = new Set<string>();
    for (const seed of candidateSeeds) {
      const sk = itemKey(seed.kind, seed.id);
      if (seenSeedKeys.has(sk) || seed.genres.length === 0) continue;
      seenSeedKeys.add(sk);
      uniqueSeeds.push(seed);
      if (uniqueSeeds.length >= 6) break;
    }

    const becauseRows: Array<{ seed: WatchProgressEntry; items: MediaItem[] }> = [];
    for (const seed of uniqueSeeds) {
      if (becauseRows.length >= 2) break;
      const seedKey = itemKey(seed.kind, seed.id);
      const seedGenreSet = new Set(
        seed.genres.map((g) => normalizeBrowseGenre(g) ?? g),
      );
      const scoredMatches = browsePool
        .map((item) => {
          const k = itemKey(item.kind, item.id);
          if (k === seedKey || watchedCompletedSet.has(k) || dislikedSet.has(k) || usedKeys.has(k)) {
            return null;
          }
          const overlap = item.genres.filter((g) =>
            seedGenreSet.has(normalizeBrowseGenre(g) ?? g),
          ).length;
          if (overlap === 0) return null;
          const sameKindBonus = item.kind === seed.kind ? 0.6 : 0;
          const ratingBonus = (item.rating ?? 6.5) * 0.45;
          return { item, score: overlap * 2.5 + sameKindBonus + ratingBonus };
        })
        .filter((x): x is { item: MediaItem; score: number } => x !== null)
        .sort((a, b) => b.score - a.score)
        .map((x) => x.item);

      if (scoredMatches.length >= 5) {
        const picked = takeUnique(scoredMatches, 14, true);
        if (picked.length >= 5) {
          becauseRows.push({ seed, items: picked });
        }
      }
    }

    // 3. Fresh Discoveries (high-rated unseen titles not already shown above)
    const freshPool = browsePool
      .filter((item) => {
        const k = itemKey(item.kind, item.id);
        return !watchedCompletedSet.has(k) && !dislikedSet.has(k) && (item.rating ?? 0) >= 7.1;
      })
      .sort((a, b) => {
        const aScore = (a.rating ?? 0) + (Number(a.year || 0) >= 2022 ? 0.7 : 0);
        const bScore = (b.rating ?? 0) + (Number(b.year || 0) >= 2022 ? 0.7 : 0);
        return bScore - aScore;
      });
    const freshDiscoveries = takeUnique(freshPool, 14, true);

    // 4. Top Genre shelves (keep live titles distinct per shelf where possible)
    const genreRows = topBrowseGenres
      .map((genre) => {
        const rawItems = genreShelves[genre] ?? [];
        const fallbackLocal = browsePool.filter((i) =>
          i.genres.some((g) => (normalizeBrowseGenre(g) ?? g) === genre),
        );
        const combined = dedupeItems([...rawItems, ...fallbackLocal]);
        const filtered = combined.filter(
          (i) => !dislikedSet.has(itemKey(i.kind, i.id)),
        );
        // Prefer titles not yet shown in personalized rows first, then allow backfill if needed
        const freshFirst = [
          ...filtered.filter((i) => !usedKeys.has(itemKey(i.kind, i.id))),
          ...filtered.filter((i) => usedKeys.has(itemKey(i.kind, i.id))),
        ];
        return { genre, items: freshFirst.slice(0, 16) };
      })
      .filter((row) => row.items.length >= 4);

    // 5. Critics' Picks, Trending, New Releases
    const trending = dedupeItems(trendingShelf).filter((i) => !dislikedSet.has(itemKey(i.kind, i.id))).slice(0, 16);
    const critics = dedupeItems(topRatedShelf).filter((i) => !dislikedSet.has(itemKey(i.kind, i.id))).slice(0, 16);
    const newest = dedupeItems(newestShelf).filter((i) => !dislikedSet.has(itemKey(i.kind, i.id))).slice(0, 16);

    return {
      weThinkYouLike,
      becauseRows,
      freshDiscoveries,
      genreRows,
      trending,
      critics,
      newest,
    };
  }, [
    recommendedBrowseList,
    watchedCompletedSet,
    dislikedSet,
    likedSet,
    history,
    browsePool,
    topBrowseGenres,
    genreShelves,
    trendingShelf,
    topRatedShelf,
    newestShelf,
  ]);

  const matchesMood = useCallback(
    (item: MediaItem): boolean => {
      switch (moodFilter) {
        case 'short':
          return item.kind === 'movie' && (item.runtime ? item.runtime <= 105 : false);
        case 'true-story':
          return item.genres.some((g) => ['Documentary', 'Biography', 'History'].includes(g));
        case 'dark-crime':
          return item.genres.some((g) => ['Crime', 'Thriller', 'Mystery', 'Horror'].includes(g));
        case 'feel-good':
          return item.genres.some((g) => ['Comedy', 'Romance', 'Family', 'Music'].includes(g));
        case 'weekend-binge':
          return (
            item.kind === 'tv' &&
            ((item.seasonsCount != null && item.seasonsCount <= 1) ||
              (item.episodeCount != null && item.episodeCount > 0 && item.episodeCount <= 12) ||
              (item.seasonsCount == null && item.episodeCount == null))
          );
        case 'epic':
          return item.genres.some((g) => ['Action', 'Adventure', 'Sci-Fi', 'Fantasy', 'War'].includes(g));
        case 'critics':
          return (item.rating ?? 0) >= 7.5;
        default:
          return true;
      }
    },
    [moodFilter],
  );

  const displayedGridItems = useMemo(() => {
    const base =
      sortMode === 'for-you'
        ? recommendedGridList.map((r) => r.item)
        : sortMode === 'top_rated'
          ? [...gridPool].sort((a, b) => (b.rating ?? 0) - (a.rating ?? 0))
          : sortMode === 'newest'
            ? [...gridPool].sort((a, b) => Number(b.year || 0) - Number(a.year || 0))
            : gridPool;

    if (moodFilter === 'all') return base;
    const filtered = base.filter(matchesMood);
    if (moodFilter === 'short' && filtered.length === 0) {
      return base.filter((i) => i.kind === 'movie');
    }
    return filtered;
  }, [gridPool, recommendedGridList, sortMode, moodFilter, matchesMood]);

  const handleSelectMood = (id: MoodFilterId) => {
    const next = moodFilter === id ? 'all' : id;
    setMoodFilter(next);
    const meta = MOOD_FILTERS.find((m) => m.id === next);
    if (meta?.apiGenre) {
      setSelectedGenre(meta.apiGenre);
    } else if (next === 'all') {
      setSelectedGenre('All');
    }
    if (meta?.forceKind) {
      setKindFilter(meta.forceKind);
    }
  };

  const handleBackToBrowse = () => {
    setSelectedGenre('All');
    setMoodFilter('all');
    setSortMode('for-you');
    window.scrollTo({ top: 0, behavior: 'smooth' });
  };

  const handleOpenGenre = (genre: string) => {
    setMoodFilter('all');
    setSortMode('popular');
    setSelectedGenre(genre);
    window.scrollTo({ top: 0, behavior: 'smooth' });
  };

  const pickFiveForMe = useCallback(
    (excludeKeys?: Set<string>) => {
      const unwatched = recommendedBrowseList
        .map((r) => r.item)
        .filter((item) => !watchedCompletedSet.has(itemKey(item.kind, item.id)));
      const basePool = unwatched.length >= 5 ? unwatched : recommendedBrowseList.map((r) => r.item);
      if (basePool.length === 0) return [] as MediaItem[];

      const candidatePool = excludeKeys
        ? basePool.filter((i) => !excludeKeys.has(itemKey(i.kind, i.id)))
        : basePool;
      const pool = candidatePool.length >= 5 ? candidatePool.slice(0, 40) : basePool.slice(0, 40);

      // Weighted shuffle favoring top taste matches while staying varied every press
      const scored = pool.map((item, idx) => ({
        item,
        sortVal: idx * 0.45 + Math.random() * 14,
      }));
      scored.sort((a, b) => a.sortVal - b.sortVal);

      const picks: MediaItem[] = [];
      const usedKeys = new Set<string>();
      const primaryGenres = new Map<string, number>();

      // First pass: enforce genre diversity
      for (const { item } of scored) {
        const k = itemKey(item.kind, item.id);
        if (usedKeys.has(k)) continue;
        const g = item.genres[0] || 'Other';
        if ((primaryGenres.get(g) ?? 0) >= 2 && pool.length >= 10) continue;
        picks.push(item);
        usedKeys.add(k);
        primaryGenres.set(g, (primaryGenres.get(g) ?? 0) + 1);
        if (picks.length === 5) break;
      }

      // Fill any remaining slots if the filtered pool was narrow
      if (picks.length < 5) {
        for (const { item } of scored) {
          const k = itemKey(item.kind, item.id);
          if (usedKeys.has(k)) continue;
          picks.push(item);
          usedKeys.add(k);
          if (picks.length === 5) break;
        }
      }
      return picks;
    },
    [recommendedBrowseList, watchedCompletedSet],
  );

  const handleOpenQuickPick = () => {
    const prevKeys = new Set(quickPickItems.map((i) => itemKey(i.kind, i.id)));
    setQuickPickItems(pickFiveForMe(prevKeys.size > 0 ? prevKeys : undefined));
    setQuickPickOpen(true);
  };

  const handleShuffleQuickPick = () => {
    const prevKeys = new Set(quickPickItems.map((i) => itemKey(i.kind, i.id)));
    setQuickPickItems(pickFiveForMe(prevKeys));
  };

  const headingLabel =
    kindFilter === 'movie' ? 'Movies' : kindFilter === 'tv' ? 'TV Shows' : 'Movies & TV Shows';

  const currentHero = heroSlides[heroIndex] ?? heroSlides[0] ?? null;
  const heroProgress = currentHero ? getLatestProgress(currentHero.kind, currentHero.id) : null;
  const heroCanResume = Boolean(
    heroProgress && !heroProgress.completed && heroProgress.position >= 10,
  );
  const heroSaved = currentHero ? isInWatchlist(currentHero.kind, currentHero.id) : false;
  const heroReason = currentHero ? reasonByKey.get(itemKey(currentHero.kind, currentHero.id)) : null;

  const heroMetaParts: string[] = [];
  if (currentHero) {
    heroMetaParts.push(formatKindLabel(currentHero.kind));
    if (currentHero.year) heroMetaParts.push(currentHero.year);
    if (currentHero.kind === 'tv' && currentHero.seasonsCount) {
      heroMetaParts.push(
        `${currentHero.seasonsCount} ${currentHero.seasonsCount === 1 ? 'season' : 'seasons'}`,
      );
    } else if (currentHero.runtime) {
      const rt = formatRuntime(currentHero.runtime);
      if (rt) heroMetaParts.push(rt);
    }
    if (currentHero.genres.length > 0) heroMetaParts.push(currentHero.genres.slice(0, 2).join(', '));
    if (currentHero.rating) heroMetaParts.push(`${currentHero.rating.toFixed(1)}`);
  }

  return (
    <div className="min-h-screen bg-[#000000] pb-[calc(96px+env(safe-area-inset-bottom,0px))] md:pb-20">
      {/* Unified glass section toolbar directly below TopBar */}
      <div className="pt-[var(--kino-topbar-h,56px)] bg-[#000000]/75 backdrop-blur-2xl border-b border-white/10">
        <div className="max-w-[1440px] mx-auto px-4 md:px-10 py-3 flex items-center justify-between gap-3 overflow-x-auto kino-row-scroll">
          <div className="flex items-center gap-3 md:gap-4 shrink-0">
            <h1 className="text-[20px] md:text-[22px] font-bold tracking-tight text-[#FFFFFF] whitespace-nowrap shrink-0">
              {headingLabel}
            </h1>

            {/* All / Movies / TV Shows glass switcher */}
            <AnimatedTabs
              layoutId="movies-tv-kind-tab"
              ariaLabel="Switch between All, Movies, and TV Shows"
              value={kindFilter}
              onChange={(next) => {
                setKindFilter(next);
                setHeroIndex(0);
              }}
              tabs={[
                { id: 'all', label: 'All' },
                { id: 'movie', label: 'Movies' },
                { id: 'tv', label: 'TV Shows' },
              ]}
            />

            {/* Rounded glass genre selector */}
            <div className="relative shrink-0">
              <label htmlFor="movies-tv-genre-select" className="sr-only">
                Filter by genre
              </label>
              <select
                id="movies-tv-genre-select"
                value={selectedGenre}
                onChange={(e) => {
                  const next = e.target.value;
                  setSelectedGenre(next);
                  setMoodFilter('all');
                  if (next === 'All') {
                    setSortMode('for-you');
                  } else {
                    setSortMode('popular');
                  }
                }}
                className="kino-input min-h-[44px] md:min-h-[38px] appearance-none rounded-full pl-4 pr-9 text-[13px] font-medium text-[#FFFFFF] cursor-pointer"
              >
                {BROWSE_GENRES.map((genre) => (
                  <option key={genre} value={genre} className="bg-[#121317] text-[#FFFFFF]">
                    {genre === 'All' ? 'All Genres' : genre}
                  </option>
                ))}
              </select>
              <ChevronDown
                aria-hidden="true"
                className="w-4 h-4 text-[#A7ABBD] pointer-events-none absolute right-3 top-1/2 -translate-y-1/2"
              />
            </div>
          </div>

          {/* Right-side toolbar actions */}
          <div className="flex items-center gap-2 shrink-0">
            <button
              type="button"
              onClick={handleOpenQuickPick}
              className="kino-btn-primary min-h-[44px] md:min-h-[38px] inline-flex items-center gap-1.5 px-4 rounded-full text-[13px] font-semibold whitespace-nowrap shrink-0 cursor-pointer"
            >
              <Sparkles className="w-4 h-4" aria-hidden="true" />
              <span>Surprise Me</span>
            </button>

            {onOpenMatchTonight && (
              <button
                type="button"
                onClick={onOpenMatchTonight}
                className="kino-btn-glass min-h-[44px] md:min-h-[38px] inline-flex items-center gap-1.5 px-4 rounded-full text-[13px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
              >
                <Users className="w-4 h-4" aria-hidden="true" />
                <span>Match</span>
              </button>
            )}

            {onOpenTasteStats && (
              <button
                type="button"
                onClick={onOpenTasteStats}
                aria-label={`Taste stats for ${activeProfile.name}`}
                title={`${activeProfile.name}'s Taste Stats`}
                className="kino-btn-glass min-w-[44px] min-h-[44px] md:min-w-[38px] md:min-h-[38px] rounded-full flex items-center justify-center shrink-0 cursor-pointer"
              >
                <BarChart3 className="w-4 h-4" aria-hidden="true" />
              </button>
            )}

            {onOpenProfilePicker && (
              <button
                type="button"
                onClick={onOpenProfilePicker}
                title={`Switch profile (${activeProfile.name})`}
                aria-label={`Active profile ${activeProfile.name}. Switch profile`}
                className="kino-btn-glass min-h-[44px] md:min-h-[38px] inline-flex items-center gap-2 pl-1.5 pr-3.5 rounded-full text-[13px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
              >
                <ProfileAvatar
                  profile={activeProfile}
                  className="w-6 h-6 rounded-full"
                  textClassName="text-[10px]"
                />
                <span className="max-w-[90px] truncate">{activeProfile.name}</span>
              </button>
            )}
          </div>
        </div>
      </div>

      {isBrowseMode ? (
        <div className="space-y-8 md:space-y-12">
          {/* Full-width ~60% height Hero fading into black with centered Oswald title */}
          {currentHero && (
            <section
              className="relative w-full h-[60vh] min-h-[420px] max-h-[640px] flex items-end overflow-hidden bg-[#000000]"
              onMouseEnter={() => setHeroPaused(true)}
              onMouseLeave={() => setHeroPaused(false)}
              aria-label={`Featured ${headingLabel}`}
            >
              {heroSlides.map((item, i) => {
                const active = i === heroIndex;
                return (
                  <div
                    key={`${item.kind}-${item.id}`}
                    className={`absolute inset-0 bg-[#121317] transition-opacity duration-300 ${
                      active ? 'opacity-100' : 'opacity-0 pointer-events-none'
                    }`}
                  >
                    {item.backdropUrl && (
                      <img
                        src={item.backdropUrl}
                        alt={active ? item.title : ''}
                        loading={i === 0 ? 'eager' : 'lazy'}
                        referrerPolicy="no-referrer"
                        className="w-full h-full object-cover object-top"
                      />
                    )}
                  </div>
                );
              })}

              {/* Seamless fade into #000000 */}
              <div
                aria-hidden="true"
                className="absolute inset-0 bg-gradient-to-b from-black/40 via-black/15 to-[#000000]"
              />
              <div
                aria-hidden="true"
                className="absolute inset-x-0 bottom-0 h-3/5 bg-gradient-to-t from-[#000000] via-[#000000]/75 to-transparent"
              />

              <div className="relative z-20 w-full max-w-[1440px] mx-auto px-4 md:px-10 pt-16 pb-8 md:pb-10 flex flex-col items-center text-center gap-4">
                <div className="max-w-2xl w-full flex flex-col items-center gap-2.5">
                  <h2 className="kino-hero-title text-balance">
                    {currentHero.title}
                  </h2>

                  <div className="flex flex-wrap items-center justify-center gap-x-2 gap-y-1 text-[12px] md:text-[13px] text-[#A7ABBD] tabular-nums">
                    {heroMetaParts.map((part, idx) => (
                      <span key={`${part}-${idx}`} className="flex items-center gap-2">
                        {idx > 0 && (
                          <span aria-hidden="true" className="text-white/25">
                            ·
                          </span>
                        )}
                        <span>{part}</span>
                      </span>
                    ))}
                  </div>

                  {currentHero.synopsis && (
                    <p className="hidden sm:block text-[15px] text-[#A7ABBD] leading-relaxed max-w-xl line-clamp-1">
                      {currentHero.synopsis}
                    </p>
                  )}

                  <div className="flex flex-wrap items-center justify-center gap-2.5 pt-2">
                    <ShineButton
                      variant="light"
                      onClick={() => {
                        if (heroCanResume && heroProgress) {
                          onPlay(
                            currentHero,
                            heroProgress.season,
                            heroProgress.episode,
                            heroProgress.position,
                          );
                        } else {
                          onPlay(currentHero, 1, 1, 0);
                        }
                      }}
                      className="min-h-[44px] px-6 text-[15px] font-semibold"
                    >
                      <Play className="w-4 h-4 fill-current" aria-hidden="true" />
                      <span>
                        {heroCanResume && heroProgress
                          ? `Resume ${
                              currentHero.kind === 'movie'
                                ? formatTimecode(heroProgress.position)
                                : formatEpisodeLabel(
                                    currentHero.kind,
                                    heroProgress.season,
                                    heroProgress.episode,
                                  )
                            }`
                          : 'Play'}
                      </span>
                    </ShineButton>

                    <button
                      type="button"
                      onClick={() => onToggleWatchlist(currentHero)}
                      aria-label={heroSaved ? 'Remove from My List' : 'Add to My List'}
                      title={heroSaved ? 'In My List' : 'Add to My List'}
                      className="kino-btn-glass min-h-[44px] inline-flex items-center gap-2 px-5 rounded-full text-[15px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
                    >
                      {heroSaved ? (
                        <Check className="w-4 h-4" aria-hidden="true" />
                      ) : (
                        <Plus className="w-4 h-4" aria-hidden="true" />
                      )}
                      <span>{heroSaved ? 'In My List' : 'My List'}</span>
                    </button>

                    <button
                      type="button"
                      onClick={() => onWatchTrailer(currentHero)}
                      className="kino-btn-glass min-h-[44px] inline-flex items-center gap-2 px-4 text-[14px] font-medium rounded-full whitespace-nowrap shrink-0 cursor-pointer"
                    >
                      <Film className="w-4 h-4" aria-hidden="true" />
                      <span>Trailer</span>
                    </button>

                    <button
                      type="button"
                      onClick={() => onSelect(currentHero)}
                      aria-label="Details"
                      title="Details"
                      className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center shrink-0 cursor-pointer"
                    >
                      <Info className="w-4 h-4" aria-hidden="true" />
                    </button>
                  </div>
                </div>

                {heroSlides.length > 1 && (
                  <div className="flex items-center justify-center gap-3 pt-1">
                    <button
                      type="button"
                      onClick={() =>
                        setHeroIndex((prev) => (prev - 1 + heroSlides.length) % heroSlides.length)
                      }
                      aria-label="Previous featured title"
                      className="kino-btn-glass hidden sm:flex w-11 h-11 rounded-full items-center justify-center cursor-pointer"
                    >
                      <ChevronLeft className="w-4 h-4" aria-hidden="true" />
                    </button>

                    <div className="flex items-center gap-2" role="tablist" aria-label="Spotlight slides">
                      {heroSlides.map((item, i) => {
                        const active = i === heroIndex;
                        return (
                          <button
                            key={`${item.kind}-${item.id}`}
                            type="button"
                            role="tab"
                            aria-selected={active}
                            aria-label={`Show ${item.title}`}
                            onClick={() => setHeroIndex(i)}
                            className={`h-1.5 rounded-full transition-all duration-200 cursor-pointer ${
                              active ? 'w-8 bg-[#FFFFFF]' : 'w-2 bg-white/25 hover:bg-white/55'
                            }`}
                          />
                        );
                      })}
                    </div>

                    <button
                      type="button"
                      onClick={() => setHeroIndex((prev) => (prev + 1) % heroSlides.length)}
                      aria-label="Next featured title"
                      className="kino-btn-glass hidden sm:flex w-11 h-11 rounded-full items-center justify-center cursor-pointer"
                    >
                      <ChevronRight className="w-4 h-4" aria-hidden="true" />
                    </button>
                  </div>
                )}
              </div>
            </section>
          )}

          {/* Curated Personalized Rows */}
          <div className="space-y-11 md:space-y-12">
            {/* 1. Continue Watching (profile scoped) */}
            <ContinueWatchingRow
              title={`Continue Watching for ${activeProfile.name}`}
              entries={continueWatchingFiltered}
              onResume={onResumeEntry}
              onRemove={onRemoveProgress}
            />

            {/* 2. Real Live Top 10 */}
            <TopTenRow
              title={
                kindFilter === 'movie'
                  ? 'Top 10 Movies Today'
                  : kindFilter === 'tv'
                    ? 'Top 10 Shows Today'
                    : 'Top 10 Movies & Shows Today'
              }
              subtitle={
                topTenSource === 'tmdb-trending-day'
                  ? 'Live daily trending rankings worldwide'
                  : 'Most watched right now from live global charts'
              }
              entries={topTenEntries}
              onSelect={onSelect}
              onPlay={(item) => onPlay(item)}
              onWatchTrailer={onWatchTrailer}
            />

            {/* 2. We think you'll like this */}
            <ShelfRow
              title="We Think You'll Like This"
              subtitle={
                tasteSummary.hasHistory
                  ? `Tailored for ${activeProfile.name} based on ${tasteSummary.topGenres.slice(0, 2).join(' & ')}`
                  : `Starter picks for ${activeProfile.name}`
              }
              items={curatedShelves.weThinkYouLike}
              reasonByKey={reasonByKey}
              onSelect={onSelect}
              onPlay={(item) => onPlay(item)}
              onWatchTrailer={onWatchTrailer}
              onSeeAll={() => {
                setSortMode('for-you');
                setSelectedGenre('All');
                setMoodFilter('critics');
                window.scrollTo({ top: 0, behavior: 'smooth' });
              }}
              seeAllLabel="More Top Picks"
            />

            {/* 3. Because you watched {seed.title} (up to 2 shelves) */}
            {curatedShelves.becauseRows.map(({ seed, items }) => (
              <ShelfRow
                key={`because-${seed.kind}-${seed.id}`}
                title={`Because You Watched ${seed.title}`}
                subtitle={seed.genres.slice(0, 3).join(' · ')}
                items={items}
                onSelect={onSelect}
                onPlay={(item) => onPlay(item)}
                onWatchTrailer={onWatchTrailer}
              />
            ))}

            {/* 4. My List row if profile has saved items */}
            {myListFiltered.length > 0 && (
              <ShelfRow
                title={`${activeProfile.name}'s My List`}
                subtitle={`${myListFiltered.length} saved ${myListFiltered.length === 1 ? 'title' : 'titles'}`}
                items={myListFiltered}
                variant="landscape"
                onSelect={onSelect}
                onPlay={(item) => onPlay(item)}
                onWatchTrailer={onWatchTrailer}
              />
            )}

            {/* 5. Top Taste Genre Rows (live API powered) */}
            {curatedShelves.genreRows.map(({ genre, items }) => (
              <ShelfRow
                key={`genre-${genre}`}
                title={genreRowHeading(genre, kindFilter)}
                subtitle={
                  tasteSummary.topGenres.some((g) => normalizeBrowseGenre(g) === genre)
                    ? `One of ${activeProfile.name}'s top genres`
                    : undefined
                }
                items={items}
                onSelect={onSelect}
                onPlay={(item) => onPlay(item)}
                onWatchTrailer={onWatchTrailer}
                onSeeAll={() => handleOpenGenre(genre)}
              />
            ))}

            {/* 6. Browse by Mood strip */}
            <section className="max-w-[1440px] mx-auto px-4 md:px-10 space-y-3">
              <div className="space-y-0.5">
                <h2 className="kino-section-title">Browse by Mood</h2>
                <p className="kino-caption">Jump straight into a curated filter</p>
              </div>
              <div className="flex items-center gap-2 overflow-x-auto kino-row-scroll pb-2">
                {MOOD_FILTERS.map((mood) => (
                  <button
                    key={mood.id}
                    type="button"
                    onClick={() => handleSelectMood(mood.id)}
                    className="kino-btn-glass min-h-[44px] px-4 rounded-full text-[13px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
                  >
                    {mood.label}
                  </button>
                ))}
              </div>
            </section>

            {/* 7. Fresh Discoveries */}
            <ShelfRow
              title="Fresh Discoveries"
              subtitle="Acclaimed titles you haven't watched yet"
              items={curatedShelves.freshDiscoveries}
              onSelect={onSelect}
              onPlay={(item) => onPlay(item)}
              onWatchTrailer={onWatchTrailer}
            />

            {/* 8. Trending Now */}
            <ShelfRow
              title={kindFilter === 'movie' ? 'Trending Movies' : kindFilter === 'tv' ? 'Trending TV Shows' : 'Trending Now'}
              items={curatedShelves.trending}
              variant="landscape"
              onSelect={onSelect}
              onPlay={(item) => onPlay(item)}
              onWatchTrailer={onWatchTrailer}
              onSeeAll={() => {
                setSortMode('popular');
                window.scrollTo({ top: 0, behavior: 'smooth' });
              }}
            />

            {/* 9. Critics' Picks */}
            <ShelfRow
              title={kindFilter === 'movie' ? 'Top Rated Movies' : kindFilter === 'tv' ? 'Top Rated TV Shows' : "Critics' Picks"}
              subtitle="Highest rated across the catalog"
              items={curatedShelves.critics}
              onSelect={onSelect}
              onPlay={(item) => onPlay(item)}
              onWatchTrailer={onWatchTrailer}
              onSeeAll={() => {
                setSortMode('top_rated');
                window.scrollTo({ top: 0, behavior: 'smooth' });
              }}
            />

            {/* 10. New Releases */}
            <ShelfRow
              title="New Releases"
              items={curatedShelves.newest}
              onSelect={onSelect}
              onPlay={(item) => onPlay(item)}
              onWatchTrailer={onWatchTrailer}
              onSeeAll={() => {
                setSortMode('newest');
                window.scrollTo({ top: 0, behavior: 'smooth' });
              }}
            />

            {/* Shimmer placeholder while live shelves hydrate */}
            {loadingShelves && curatedShelves.trending.length === 0 && (
              <div className="max-w-[1440px] mx-auto px-4 md:px-10 grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-4">
                {Array.from({ length: 6 }).map((_, idx) => (
                  <div key={idx} className="space-y-2">
                    <div className="aspect-[2/3] rounded-[12px] kino-shimmer" />
                    <div className="h-3.5 w-3/4 rounded-full kino-shimmer" />
                  </div>
                ))}
              </div>
            )}

            {/* Explore Full Catalog CTA */}
            <section className="max-w-[1440px] mx-auto px-4 md:px-10 pt-2">
              <div className="kino-panel rounded-[20px] px-5 py-6 md:px-6 md:py-7 flex flex-col sm:flex-row sm:items-center justify-between gap-4">
                <div className="space-y-1">
                  <h3 className="kino-section-title">
                    Want to explore everything?
                  </h3>
                  <p className="text-[13px] text-[#A7ABBD]">
                    Browse thousands of titles from the{' '}
                    {catalogSource === 'tmdb' ? 'live TMDB catalog' : 'live global catalog'} with infinite scroll and filters.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => {
                    setSortMode('popular');
                    window.scrollTo({ top: 0, behavior: 'smooth' });
                  }}
                  className="kino-btn-primary min-h-[44px] inline-flex items-center justify-center gap-2 px-5 rounded-full text-[14px] font-semibold whitespace-nowrap shrink-0 cursor-pointer"
                >
                  <span>Browse Full Catalog</span>
                  <ChevronRight className="w-4 h-4" aria-hidden="true" />
                </button>
              </div>
            </section>
          </div>
        </div>
      ) : (
        /* Filtered Full Catalog Grid Mode */
        <div className="max-w-[1440px] mx-auto px-4 md:px-10 pt-6 md:pt-8 space-y-6">
          <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
            <div className="flex flex-wrap items-center gap-3">
              <button
                type="button"
                onClick={handleBackToBrowse}
                className="min-h-[44px] inline-flex items-center gap-1.5 text-[13px] font-medium text-[#A7ABBD] hover:text-[#FFFFFF] transition-colors cursor-pointer"
              >
                <ArrowLeft className="w-4 h-4" aria-hidden="true" />
                <span>Back to Browse</span>
              </button>
              <span aria-hidden="true" className="text-white/20">
                |
              </span>
              <p className="text-[12px] text-[#A7ABBD] tabular-nums">
                {displayedGridItems.length} titles
                {selectedGenre !== 'All' ? ` · ${selectedGenre}` : ''}
                {moodFilter !== 'all'
                  ? ` · ${MOOD_FILTERS.find((m) => m.id === moodFilter)?.label ?? moodFilter}`
                  : ''}
              </p>
            </div>

            <div className="kino-segmented flex items-center gap-1 p-1 rounded-full self-start md:self-auto overflow-x-auto no-scrollbar max-w-full">
              {(
                [
                  { id: 'for-you', label: `For ${activeProfile.name}` },
                  { id: 'popular', label: 'Popular' },
                  { id: 'top_rated', label: 'Top Rated' },
                  { id: 'newest', label: 'Newest' },
                ] as const
              ).map((s) => {
                const active = sortMode === s.id;
                return (
                  <button
                    key={s.id}
                    type="button"
                    onClick={() => setSortMode(s.id)}
                    className={`min-h-[36px] px-3.5 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 transition-all duration-200 cursor-pointer ${
                      active
                        ? 'kino-segment-active text-[#FFFFFF] font-semibold'
                        : 'text-[#A7ABBD] hover:text-[#FFFFFF]'
                    }`}
                  >
                    {s.label}
                  </button>
                );
              })}
            </div>
          </div>

          {/* Mood quick filter strip inside grid */}
          <div className="flex items-center gap-2 overflow-x-auto kino-row-scroll pb-2" role="group" aria-label="Mood filters">
            <span className="text-[12px] font-medium text-[#A7ABBD] shrink-0 mr-1">
              Mood
            </span>
            {MOOD_FILTERS.map((mood) => {
              const active = moodFilter === mood.id;
              return (
                <button
                  key={mood.id}
                  type="button"
                  onClick={() => handleSelectMood(mood.id)}
                  className={`min-h-[40px] px-4 rounded-full text-[13px] font-medium whitespace-nowrap shrink-0 transition-all duration-200 cursor-pointer ${
                    active
                      ? 'kino-segment-active text-[#FFFFFF] font-semibold'
                      : 'kino-btn-glass text-[#A7ABBD] hover:text-[#FFFFFF]'
                  }`}
                >
                  {mood.label}
                </button>
              );
            })}
          </div>

          {loadingRemote ? (
            <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-x-4 gap-y-6">
              {Array.from({ length: 18 }).map((_, i) => (
                <div key={i} className="space-y-2">
                  <div className="aspect-[2/3] rounded-[12px] kino-shimmer" />
                  <div className="h-3.5 w-3/4 rounded-full kino-shimmer" />
                  <div className="h-3 w-1/2 rounded-full kino-shimmer" />
                </div>
              ))}
            </div>
          ) : displayedGridItems.length === 0 ? (
            <div className="kino-panel rounded-[20px] py-16 px-6 text-center space-y-3">
              <p className="text-[18px] font-semibold text-[#FFFFFF]">No titles loaded for this filter</p>
              <p className="text-[15px] text-[#A7ABBD]">Try another genre or return to personalized browse.</p>
              <button
                type="button"
                onClick={handleBackToBrowse}
                className="kino-btn-primary min-h-[44px] px-6 rounded-full text-[14px] font-semibold cursor-pointer mt-2"
              >
                Back to Browse
              </button>
            </div>
          ) : (
            <>
              <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-x-4 gap-y-6">
                {displayedGridItems.map((item) => {
                  const reason =
                    sortMode === 'for-you' ? reasonByKey.get(itemKey(item.kind, item.id)) : null;
                  return (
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
                        <MediaImage
                          item={item}
                          variant="poster"
                          className="w-full h-full"
                          fetchRemote={!item.posterUrl}
                        />
                        <div
                          aria-hidden="true"
                          className="absolute inset-0 bg-gradient-to-t from-black/80 via-transparent to-transparent opacity-0 group-hover:opacity-100 transition-opacity duration-200"
                        />
                        <div className="absolute inset-x-2.5 bottom-2.5 flex items-center justify-end gap-2 opacity-0 translate-y-1 group-hover:opacity-100 group-hover:translate-y-0 transition-all duration-200">
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              onWatchTrailer(item);
                            }}
                            aria-label={`Watch trailer for ${item.title}`}
                            className="kino-btn-glass w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
                          >
                            <Film className="w-4 h-4" aria-hidden="true" />
                          </button>
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              onPlay(item);
                            }}
                            aria-label={`Play ${item.title}`}
                            className="kino-btn-primary w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
                          >
                            <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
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
                        {reason && (
                          <p className="text-[12px] text-[#A7ABBD]/80 truncate">{reason}</p>
                        )}
                      </button>
                    </article>
                  );
                })}
              </div>

              <div ref={sentinelRef} className="pt-6 flex flex-col items-center justify-center gap-3">
                {hasMore ? (
                  <button
                    type="button"
                    onClick={handleLoadMore}
                    disabled={loadingMore}
                    className="kino-btn-glass min-h-[44px] inline-flex items-center gap-2 px-6 rounded-full text-[13px] font-medium disabled:opacity-45 cursor-pointer"
                  >
                    {loadingMore && <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />}
                    <span>{loadingMore ? 'Loading more titles...' : 'Load More Movies & Shows'}</span>
                  </button>
                ) : (
                  <p className="text-[12px] text-[#A7ABBD]">You reached the end of this list.</p>
                )}
              </div>
            </>
          )}
        </div>
      )}

      <QuickPickModal
        open={quickPickOpen}
        profileName={activeProfile.name}
        picks={quickPickItems}
        reasonByKey={reasonByKey}
        onClose={() => setQuickPickOpen(false)}
        onShuffle={handleShuffleQuickPick}
        onPlay={(item) => onPlay(item)}
        onWatchTrailer={onWatchTrailer}
        onSelect={onSelect}
      />
    </div>
  );
}
