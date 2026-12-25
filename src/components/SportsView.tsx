import {
  ChevronLeft,
  ChevronRight,
  Play,
  Plus,
  RefreshCw,
  Search,
  Trash2,
  Upload,
} from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  FEATURED_SPORT_CHANNELS,
  formatMatchTime,
  getSportChannel,
  mapOffsideSportToChannelId,
  SPORT_CHANNELS,
} from '@/src/data/sports';
import { fetchOffsideMatches, fetchSportsScores } from '@/src/lib/api';
import { isValidStreamUrl, parseM3uPlaylist } from '@/src/lib/m3u';
import type {
  CustomStream,
  OffsideMatch,
  SportsFixture,
  SportsTeamSide,
} from '@/src/types/media';

interface SportsViewProps {
  onWatchMatch: (match: OffsideMatch, allMatches: OffsideMatch[]) => void;
  onWatchCustomStream: (stream: CustomStream, allMatches: OffsideMatch[]) => void;
}

const CUSTOM_STREAMS_KEY = 'kino.custom.streams.v1';

function LogoBadge({ url, name, fallback }: { url: string | null; name: string; fallback: string }) {
  const [failed, setFailed] = useState(false);
  return (
    <div className="w-8 h-8 rounded-[12px] bg-[#1C1E26] border border-white/10 flex items-center justify-center shrink-0 overflow-hidden">
      {url && !failed ? (
        <img
          src={url}
          alt={name}
          loading="lazy"
          referrerPolicy="no-referrer"
          onError={() => setFailed(true)}
          className="w-5 h-5 object-contain"
        />
      ) : (
        <span className="text-[12px] font-semibold text-[#A7ABBD]">
          {fallback.slice(0, 2).toUpperCase()}
        </span>
      )}
    </div>
  );
}

function TeamBadge({ side }: { side: SportsTeamSide }) {
  return <LogoBadge url={side.logoUrl} name={side.name} fallback={side.abbr} />;
}

export function SportsView({ onWatchMatch, onWatchCustomStream }: SportsViewProps) {
  const [heroIndex, setHeroIndex] = useState(0);
  const [heroPaused, setHeroPaused] = useState(false);
  const [matches, setMatches] = useState<OffsideMatch[]>([]);
  const [fixtures, setFixtures] = useState<SportsFixture[]>([]);
  const [loadingMatches, setLoadingMatches] = useState(true);
  const [loadingScores, setLoadingScores] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [matchFilter, setMatchFilter] = useState<string>('streams');
  const [searchQuery, setSearchQuery] = useState('');

  const [customStreams, setCustomStreams] = useState<CustomStream[]>(() => {
    try {
      const raw = window.localStorage.getItem(CUSTOM_STREAMS_KEY);
      if (!raw) return [];
      const parsed = JSON.parse(raw);
      return Array.isArray(parsed) ? (parsed as CustomStream[]) : [];
    } catch {
      return [];
    }
  });

  const [showAddStream, setShowAddStream] = useState(false);
  const [streamName, setStreamName] = useState('');
  const [streamCategory, setStreamCategory] = useState('Football');
  const [streamUrl, setStreamUrl] = useState('');
  const [streamError, setStreamError] = useState<string | null>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const matchesSectionRef = useRef<HTMLElement>(null);

  useEffect(() => {
    try {
      window.localStorage.setItem(CUSTOM_STREAMS_KEY, JSON.stringify(customStreams));
    } catch {
      // Ignore storage error
    }
  }, [customStreams]);

  const loadAll = useCallback(async (isManual = false) => {
    if (isManual) setRefreshing(true);
    try {
      const [matchRes, scoreRes] = await Promise.all([
        fetchOffsideMatches(),
        fetchSportsScores(),
      ]);
      setMatches(matchRes.matches);
      setFixtures(scoreRes.fixtures);
    } finally {
      setLoadingMatches(false);
      setLoadingScores(false);
      setRefreshing(false);
    }
  }, []);

  useEffect(() => {
    loadAll(false);
    const interval = window.setInterval(() => loadAll(false), 60_000);
    return () => window.clearInterval(interval);
  }, [loadAll]);

  const liveStreamMatches = useMemo(
    () => matches.filter((m) => m.status === 'live' && m.has_stream),
    [matches],
  );

  const heroItems = useMemo(() => {
    const featuredLive = liveStreamMatches.slice(0, 4);
    if (featuredLive.length > 0) return featuredLive;
    return matches.filter((m) => m.has_stream).slice(0, 4);
  }, [liveStreamMatches, matches]);

  const heroCount = heroItems.length > 0 ? heroItems.length : FEATURED_SPORT_CHANNELS.length;

  useEffect(() => {
    if (heroPaused || heroCount <= 1) return;
    const timer = window.setInterval(() => {
      setHeroIndex((prev) => (prev + 1) % heroCount);
    }, 8000);
    return () => window.clearInterval(timer);
  }, [heroPaused, heroCount]);

  useEffect(() => {
    if (heroIndex >= heroCount) setHeroIndex(0);
  }, [heroIndex, heroCount]);

  const handleAddStream = (e: React.FormEvent) => {
    e.preventDefault();
    setStreamError(null);
    const trimmedUrl = streamUrl.trim();
    if (!isValidStreamUrl(trimmedUrl)) {
      setStreamError('Enter a valid http:// or https:// stream URL (.m3u8 or .mp4).');
      return;
    }
    const next: CustomStream = {
      id: `custom-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      name: streamName.trim() || 'Live Stream',
      category: streamCategory.trim() || 'Live',
      url: trimmedUrl,
      addedAt: Date.now(),
    };
    setCustomStreams((prev) => [next, ...prev]);
    setStreamName('');
    setStreamUrl('');
    setShowAddStream(false);
    onWatchCustomStream(next, matches);
  };

  const handleImportM3u = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setStreamError(null);
    const reader = new FileReader();
    reader.onload = () => {
      const content = typeof reader.result === 'string' ? reader.result : '';
      const imported = parseM3uPlaylist(content);
      if (imported.length === 0) {
        setStreamError('No valid stream URLs found in that playlist.');
      } else {
        setCustomStreams((prev) => [...imported, ...prev].slice(0, 200));
        setShowAddStream(false);
      }
    };
    reader.readAsText(file);
    e.target.value = '';
  };

  const removeCustomStream = (id: string) => {
    setCustomStreams((prev) => prev.filter((s) => s.id !== id));
  };

  const availableStreamCount = useMemo(
    () => matches.filter((m) => m.has_stream).length,
    [matches],
  );

  const liveMatchCount = useMemo(
    () => matches.filter((m) => m.status === 'live').length,
    [matches],
  );

  const filteredMatches = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return matches
      .filter((m) => {
        if (matchFilter === 'live' && m.status !== 'live') return false;
        if (matchFilter === 'streams' && !m.has_stream) return false;
        if (matchFilter === 'upcoming' && m.status !== 'upcoming') return false;
        if (matchFilter === 'combat' && m.sport !== 'mma' && m.sport !== 'boxing') return false;
        if (
          matchFilter !== 'all' &&
          matchFilter !== 'live' &&
          matchFilter !== 'streams' &&
          matchFilter !== 'upcoming' &&
          matchFilter !== 'combat' &&
          m.sport !== matchFilter
        ) {
          return false;
        }
        if (q) {
          const hay = `${m.title} ${m.league} ${m.sport} ${m.home} ${m.away}`.toLowerCase();
          if (!hay.includes(q)) return false;
        }
        return true;
      })
      .sort((a, b) => {
        if (a.status !== b.status) return a.status === 'live' ? -1 : 1;
        if (a.has_stream !== b.has_stream) return a.has_stream ? -1 : 1;
        return (Date.parse(a.starts_at) || 0) - (Date.parse(b.starts_at) || 0);
      })
      .slice(0, 60);
  }, [matches, matchFilter, searchQuery]);

  const filterTabs = [
    { id: 'streams', label: availableStreamCount > 0 ? `Playable (${availableStreamCount})` : 'Playable' },
    { id: 'live', label: liveMatchCount > 0 ? `Live (${liveMatchCount})` : 'Live' },
    { id: 'football', label: 'Football' },
    { id: 'basketball', label: 'Basketball' },
    { id: 'ice hockey', label: 'Hockey' },
    { id: 'american football', label: 'NFL' },
    { id: 'combat', label: 'MMA & Boxing' },
    { id: 'motorsport', label: 'Motorsport' },
    { id: 'upcoming', label: 'Upcoming' },
    { id: 'all', label: 'All' },
  ];

  const handleSelectSportCard = (streamPath: string) => {
    const firstMatch = matches.find((m) => m.sport === streamPath && m.has_stream);
    if (firstMatch) {
      onWatchMatch(firstMatch, matches);
      return;
    }
    setMatchFilter(streamPath === 'mma' ? 'combat' : streamPath);
    matchesSectionRef.current?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  };

  const activeHeroMatch = heroItems.length > 0 ? heroItems[heroIndex % heroItems.length] : null;
  const activeHeroChannel = activeHeroMatch
    ? getSportChannel(mapOffsideSportToChannelId(activeHeroMatch.sport))
    : FEATURED_SPORT_CHANNELS[heroIndex % FEATURED_SPORT_CHANNELS.length];

  return (
    <div className="pb-[calc(96px+env(safe-area-inset-bottom,0px))] md:pb-20 space-y-12 bg-[#000000]">
      {/* Full-bleed Sports Hero */}
      <section
        className="relative w-full h-[60vh] min-h-[440px] max-h-[660px] flex items-end overflow-hidden bg-[#000000]"
        onMouseEnter={() => setHeroPaused(true)}
        onMouseLeave={() => setHeroPaused(false)}
        aria-label="Featured live match"
      >
        <div
          className="absolute inset-0 transition-opacity duration-300"
          style={{
            background: `linear-gradient(135deg, ${activeHeroChannel.tone[0]}, ${activeHeroChannel.tone[1]})`,
          }}
        >
          {(activeHeroMatch?.poster || activeHeroChannel.backdropUrl) && (
            <img
              src={activeHeroMatch?.poster || activeHeroChannel.backdropUrl || ''}
              alt={activeHeroMatch?.title || activeHeroChannel.name}
              loading="eager"
              referrerPolicy="no-referrer"
              className="w-full h-full object-cover object-center"
            />
          )}
        </div>

        <div
          aria-hidden="true"
          className="absolute inset-0 bg-gradient-to-t from-[#000000] via-[#000000]/55 to-[#000000]/30"
        />

        <div className="relative z-10 w-full max-w-[1440px] mx-auto px-4 md:px-10 pt-24 pb-10 flex flex-col items-center text-center gap-5">
          <div className="max-w-3xl space-y-4 flex flex-col items-center">
            {activeHeroMatch ? (
              <>
                <div className="flex flex-wrap items-center justify-center gap-2 text-[12px] md:text-[15px] text-[#A7ABBD]">
                  {activeHeroMatch.status === 'live' ? (
                    <span className="kino-live-badge">
                      <span className="kino-live-dot" aria-hidden="true" />
                      Live Now
                    </span>
                  ) : (
                    <span>{formatMatchTime(activeHeroMatch.starts_at)}</span>
                  )}
                  <span aria-hidden="true">·</span>
                  <span>{activeHeroMatch.league}</span>
                  <span aria-hidden="true">·</span>
                  <span>
                    {activeHeroMatch.sources.length}{' '}
                    {activeHeroMatch.sources.length === 1 ? 'stream' : 'streams'}
                  </span>
                </div>

                <h1 className="kino-hero-title text-balance">
                  {activeHeroMatch.title}
                </h1>

                <div className="flex flex-wrap items-center justify-center gap-3 pt-1">
                  <button
                    type="button"
                    onClick={() => onWatchMatch(activeHeroMatch, matches)}
                    className="kino-btn-primary min-h-[44px] flex items-center gap-2.5 px-6 py-2.5 text-[15px] font-semibold rounded-full whitespace-nowrap shrink-0 cursor-pointer"
                  >
                    <Play className="w-4 h-4 fill-current" aria-hidden="true" />
                    <span>Watch Live</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => matchesSectionRef.current?.scrollIntoView({ behavior: 'smooth' })}
                    className="kino-btn-glass min-h-[44px] px-5 py-2.5 text-[15px] font-medium rounded-full whitespace-nowrap shrink-0 cursor-pointer"
                  >
                    Browse Matches
                  </button>
                </div>
              </>
            ) : (
              <>
                <div className="flex items-center justify-center gap-2 text-[12px] md:text-[15px] text-[#A7ABBD]">
                  <span>Live Sports</span>
                  <span aria-hidden="true">·</span>
                  <span>{activeHeroChannel.leagues}</span>
                </div>
                <h1 className="kino-hero-title">{activeHeroChannel.name}</h1>
                <p className="text-[15px] text-[#A7ABBD] max-w-xl">
                  {activeHeroChannel.tagline}
                </p>
                <div className="pt-1">
                  <button
                    type="button"
                    onClick={() => matchesSectionRef.current?.scrollIntoView({ behavior: 'smooth' })}
                    className="kino-btn-primary min-h-[44px] px-6 py-2.5 text-[15px] font-semibold rounded-full cursor-pointer"
                  >
                    Browse Matches
                  </button>
                </div>
              </>
            )}
          </div>

          {heroCount > 1 && (
            <div className="flex items-center gap-4">
              <button
                type="button"
                onClick={() => setHeroIndex((prev) => (prev - 1 + heroCount) % heroCount)}
                aria-label="Previous spotlight"
                className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center cursor-pointer"
              >
                <ChevronLeft className="w-4 h-4" aria-hidden="true" />
              </button>
              <div className="flex items-center gap-2" role="tablist" aria-label="Featured matches">
                {Array.from({ length: heroCount }).map((_, i) => {
                  const active = i === heroIndex;
                  return (
                    <button
                      key={i}
                      type="button"
                      role="tab"
                      aria-selected={active}
                      aria-label={`Show spotlight ${i + 1}`}
                      onClick={() => setHeroIndex(i)}
                      className={`h-1.5 rounded-full transition-all duration-200 cursor-pointer ${
                        active ? 'w-7 bg-[#FFFFFF]' : 'w-2 bg-white/30 hover:bg-white/60'
                      }`}
                    />
                  );
                })}
              </div>
              <button
                type="button"
                onClick={() => setHeroIndex((prev) => (prev + 1) % heroCount)}
                aria-label="Next spotlight"
                className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center cursor-pointer"
              >
                <ChevronRight className="w-4 h-4" aria-hidden="true" />
              </button>
            </div>
          )}
        </div>
      </section>

      {/* Live & Ready Matches Directory */}
      <section
        ref={matchesSectionRef}
        id="live-matches"
        className="max-w-[1440px] mx-auto px-4 md:px-10 space-y-6 relative z-10 scroll-mt-24"
      >
        <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4 border-b border-white/10 pb-4">
          <div className="flex items-center gap-3">
            <h2 className="kino-page-title">Live Matches</h2>
            <button
              type="button"
              onClick={() => loadAll(true)}
              aria-label="Refresh matches"
              className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center cursor-pointer"
            >
              <RefreshCw
                className={`w-4 h-4 ${refreshing ? 'animate-spin' : ''}`}
                aria-hidden="true"
              />
            </button>
          </div>

          <div className="relative w-full lg:w-72">
            <Search
              className="w-4 h-4 text-[#A7ABBD] absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
              aria-hidden="true"
            />
            <input
              type="search"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Search team or league..."
              aria-label="Search live matches"
              className="kino-input w-full min-h-[44px] pl-10 pr-4 py-2 rounded-full text-[15px] text-[#FFFFFF] placeholder:text-[#A7ABBD]/70"
            />
          </div>
        </div>

        <div className="kino-segmented flex items-center gap-1 p-1 rounded-full overflow-x-auto no-scrollbar max-w-full">
          {filterTabs.map((tab) => {
            const active = matchFilter === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => setMatchFilter(tab.id)}
                className={`min-h-[40px] px-4 py-1.5 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 transition-all duration-200 cursor-pointer ${
                  active
                    ? 'kino-segment-active text-[#FFFFFF] font-semibold'
                    : 'text-[#A7ABBD] hover:text-[#FFFFFF]'
                }`}
              >
                {tab.label}
              </button>
            );
          })}
        </div>

        {loadingMatches ? (
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
            {Array.from({ length: 6 }).map((_, i) => (
              <div key={i} className="h-44 rounded-[12px] kino-shimmer" />
            ))}
          </div>
        ) : filteredMatches.length === 0 ? (
          <div className="py-14 px-4 rounded-[20px] bg-[#121317] border border-white/10 text-center space-y-2">
            <p className="text-[18px] font-semibold text-[#FFFFFF]">No matching events right now</p>
            <p className="text-[15px] text-[#A7ABBD]">
              Try switching to All or clearing your search filter.
            </p>
          </div>
        ) : (
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
            {filteredMatches.map((m) => {
              const isLive = m.status === 'live';
              const channel = getSportChannel(mapOffsideSportToChannelId(m.sport));
              return (
                <article
                  key={m.slug}
                  onClick={() => onWatchMatch(m, matches)}
                  role="button"
                  tabIndex={0}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' || e.key === ' ') {
                      e.preventDefault();
                      onWatchMatch(m, matches);
                    }
                  }}
                  className="group kino-tile relative rounded-[12px] overflow-hidden bg-[#121317] border border-white/10 hover:bg-[#1C1E26] hover:border-white/20 active:scale-[0.97] transition-all duration-200 cursor-pointer flex flex-col justify-between p-4 gap-4"
                >
                  {m.poster && (
                    <>
                      <img
                        src={m.poster}
                        alt=""
                        aria-hidden="true"
                        loading="lazy"
                        referrerPolicy="no-referrer"
                        className="absolute inset-0 w-full h-full object-cover opacity-20 group-hover:opacity-30 transition-opacity duration-300"
                      />
                      <div
                        aria-hidden="true"
                        className="absolute inset-0 bg-gradient-to-t from-[#121317] via-[#121317]/88 to-[#121317]/70"
                      />
                    </>
                  )}

                  <div className="relative z-10 flex items-center justify-between gap-3 text-[12px] text-[#A7ABBD]">
                    <span className="truncate font-medium">{m.league}</span>
                    {isLive ? (
                      <span className="kino-live-badge">
                        <span className="kino-live-dot" aria-hidden="true" />
                        LIVE
                      </span>
                    ) : (
                      <span className="shrink-0 font-medium text-[#A7ABBD]">
                        {formatMatchTime(m.starts_at)}
                      </span>
                    )}
                  </div>

                  {m.home && m.away ? (
                    <div className="relative z-10 space-y-2.5">
                      <div className="flex items-center gap-2.5 min-w-0">
                        <LogoBadge url={m.home_logo} name={m.home} fallback={m.home} />
                        <span className="text-[15px] font-semibold text-[#FFFFFF] truncate">
                          {m.home}
                        </span>
                      </div>
                      <div className="flex items-center gap-2.5 min-w-0">
                        <LogoBadge url={m.away_logo} name={m.away} fallback={m.away} />
                        <span className="text-[15px] font-semibold text-[#FFFFFF] truncate">
                          {m.away}
                        </span>
                      </div>
                    </div>
                  ) : (
                    <p className="relative z-10 text-[18px] font-semibold text-[#FFFFFF]">
                      {m.title}
                    </p>
                  )}

                  <div className="relative z-10 pt-3 border-t border-white/10 flex items-center justify-between gap-2 text-[12px]">
                    <span className="text-[#A7ABBD] truncate">
                      {m.has_stream
                        ? `${m.sources.length} ${m.sources.length === 1 ? 'source' : 'sources'}`
                        : `Starts soon · ${channel.shortName}`}
                    </span>
                    <span className="flex items-center gap-1.5 font-semibold text-[#FFFFFF] whitespace-nowrap shrink-0">
                      <Play className="w-3.5 h-3.5 fill-current" aria-hidden="true" />
                      {m.has_stream ? 'Watch' : 'Details'}
                    </span>
                  </div>
                </article>
              );
            })}
          </div>
        )}
      </section>

      {/* Sports Categories */}
      <section className="max-w-[1440px] mx-auto px-4 md:px-10 space-y-4">
        <div className="flex items-baseline justify-between gap-4">
          <h2 className="kino-section-title">Browse by Sport</h2>
          <p className="text-[12px] text-[#A7ABBD]">Powered by offside.st API</p>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
          {SPORT_CHANNELS.map((ch) => {
            const count = matches.filter((m) =>
              ch.streamPath === 'mma'
                ? (m.sport === 'mma' || m.sport === 'boxing') && m.has_stream
                : m.sport === ch.streamPath && m.has_stream,
            ).length;

            return (
              <article
                key={ch.id}
                onClick={() => handleSelectSportCard(ch.streamPath)}
                role="button"
                tabIndex={0}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    handleSelectSportCard(ch.streamPath);
                  }
                }}
                className="group kino-tile relative aspect-video rounded-[12px] overflow-hidden border border-white/10 cursor-pointer active:scale-[0.97] transition-transform duration-200 flex flex-col justify-between p-4"
                style={{
                  background: `linear-gradient(145deg, ${ch.tone[0]} 0%, ${ch.tone[1]} 100%)`,
                }}
              >
                {ch.backdropUrl && (
                  <>
                    <img
                      src={ch.backdropUrl}
                      alt={ch.name}
                      loading="lazy"
                      referrerPolicy="no-referrer"
                      className="absolute inset-0 w-full h-full object-cover opacity-55 group-hover:opacity-70 transition-opacity duration-300"
                    />
                    <div
                      aria-hidden="true"
                      className="absolute inset-0 bg-gradient-to-t from-[#000000]/90 via-[#000000]/45 to-[#000000]/20"
                    />
                  </>
                )}

                <div className="relative z-10 text-[12px] font-medium text-[#A7ABBD]">
                  {count > 0 ? `${count} playable` : ch.shortName}
                </div>

                <div className="relative z-10 flex items-end justify-between gap-3">
                  <div className="min-w-0">
                    <h3 className="text-[18px] font-semibold text-[#FFFFFF] truncate">
                      {ch.name}
                    </h3>
                    <p className="text-[12px] text-[#A7ABBD] truncate">{ch.leagues}</p>
                  </div>
                  <span className="kino-btn-primary w-10 h-10 rounded-full flex items-center justify-center shrink-0 transition-transform duration-200 group-hover:scale-105">
                    <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                  </span>
                </div>
              </article>
            );
          })}
        </div>
      </section>

      {/* Native HLS / M3U Direct Streams */}
      <section className="max-w-[1440px] mx-auto px-4 md:px-10 space-y-5">
        <div className="flex flex-wrap items-center justify-between gap-4 border-b border-white/10 pb-4">
          <div className="space-y-0.5">
            <h2 className="kino-section-title">My Direct Streams</h2>
            <p className="text-[12px] text-[#A7ABBD]">
              Play any direct .m3u8 / .mp4 link or M3U playlist natively inside IkBetaalJustNiksNET with zero iframes.
            </p>
          </div>

          <div className="flex items-center gap-2 shrink-0">
            <input
              ref={fileInputRef}
              type="file"
              accept=".m3u,.m3u8,.txt"
              onChange={handleImportM3u}
              className="hidden"
            />
            <button
              type="button"
              onClick={() => fileInputRef.current?.click()}
              className="kino-btn-glass min-h-[44px] inline-flex items-center gap-1.5 px-4 py-2 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
            >
              <Upload className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Import M3U</span>
            </button>
            <button
              type="button"
              onClick={() => setShowAddStream((v) => !v)}
              className="kino-btn-primary min-h-[44px] inline-flex items-center gap-1.5 px-4 py-2 rounded-full text-[12px] font-semibold whitespace-nowrap shrink-0 cursor-pointer"
            >
              <Plus className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Add Stream</span>
            </button>
          </div>
        </div>

        {showAddStream && (
          <form
            onSubmit={handleAddStream}
            className="kino-panel p-5 rounded-[20px] space-y-4"
          >
            <div className="grid grid-cols-1 md:grid-cols-12 gap-3">
              <input
                type="text"
                value={streamName}
                onChange={(e) => setStreamName(e.target.value)}
                placeholder="Channel name (e.g. Match Feed HD)"
                aria-label="Channel name"
                className="kino-input min-h-[44px] md:col-span-3 px-3.5 py-2.5 rounded-[12px] text-[15px] text-[#FFFFFF] placeholder:text-[#A7ABBD]/70"
              />
              <input
                type="text"
                value={streamCategory}
                onChange={(e) => setStreamCategory(e.target.value)}
                placeholder="Sport"
                aria-label="Sport category"
                className="kino-input min-h-[44px] md:col-span-2 px-3.5 py-2.5 rounded-[12px] text-[15px] text-[#FFFFFF] placeholder:text-[#A7ABBD]/70"
              />
              <input
                type="url"
                required
                value={streamUrl}
                onChange={(e) => setStreamUrl(e.target.value)}
                placeholder="https://example.com/live/stream.m3u8"
                aria-label="Direct stream URL"
                className="kino-input min-h-[44px] md:col-span-5 px-3.5 py-2.5 rounded-[12px] text-[15px] font-mono text-[#FFFFFF] placeholder:text-[#A7ABBD]/70"
              />
              <button
                type="submit"
                className="kino-btn-primary min-h-[44px] md:col-span-2 flex items-center justify-center gap-2 px-4 py-2.5 rounded-full text-[15px] font-semibold cursor-pointer"
              >
                <Play className="w-3.5 h-3.5 fill-current" aria-hidden="true" />
                <span>Save &amp; Play</span>
              </button>
            </div>
            {streamError && <p className="text-[12px] text-[#E50914]">{streamError}</p>}
          </form>
        )}

        {customStreams.length > 0 && (
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
            {customStreams.map((stream) => (
              <div
                key={stream.id}
                className="p-4 rounded-[12px] bg-[#121317] border border-white/10 hover:bg-[#1C1E26] transition-colors flex items-center justify-between gap-3 group"
              >
                <button
                  type="button"
                  onClick={() => onWatchCustomStream(stream, matches)}
                  className="flex items-center gap-3 min-w-0 flex-1 text-left cursor-pointer"
                >
                  <span className="kino-btn-glass w-10 h-10 rounded-full flex items-center justify-center shrink-0 group-hover:scale-105 transition-transform">
                    <Play className="w-3.5 h-3.5 fill-current ml-0.5" aria-hidden="true" />
                  </span>
                  <div className="min-w-0">
                    <p className="text-[15px] font-medium text-[#FFFFFF] truncate">{stream.name}</p>
                    <p className="text-[12px] text-[#A7ABBD] truncate">{stream.category}</p>
                  </div>
                </button>
                <button
                  type="button"
                  onClick={() => removeCustomStream(stream.id)}
                  aria-label={`Remove ${stream.name}`}
                  className="w-11 h-11 rounded-full flex items-center justify-center text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10 cursor-pointer shrink-0 transition-colors"
                >
                  <Trash2 className="w-4 h-4" aria-hidden="true" />
                </button>
              </div>
            ))}
          </div>
        )}
      </section>

      {/* Live Scores Strip */}
      {!loadingScores && fixtures.length > 0 && (
        <section className="max-w-[1440px] mx-auto px-4 md:px-10 space-y-5">
          <div className="flex items-baseline justify-between gap-4 border-b border-white/10 pb-4">
            <h2 className="kino-section-title">Live Scores</h2>
            <p className="text-[12px] text-[#A7ABBD]">Updated every minute</p>
          </div>
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
            {fixtures.slice(0, 12).map((fix) => {
              const isLive = fix.statusState === 'in';
              return (
                <div
                  key={fix.id}
                  className="p-4 rounded-[12px] bg-[#121317] border border-white/10 space-y-3"
                >
                  <div className="flex items-center justify-between gap-3 text-[12px] text-[#A7ABBD]">
                    <span className="truncate font-medium">{fix.league}</span>
                    {isLive ? (
                      <span className="kino-live-badge shrink-0">
                        <span className="kino-live-dot" aria-hidden="true" />
                        LIVE · {fix.statusDetail}
                      </span>
                    ) : (
                      <span className="shrink-0 font-medium">{fix.statusDetail}</span>
                    )}
                  </div>
                  {fix.away && fix.home ? (
                    <div className="space-y-2.5">
                      <div className="flex items-center justify-between gap-3">
                        <div className="flex items-center gap-2.5 min-w-0">
                          <TeamBadge side={fix.away} />
                          <span className="text-[15px] font-medium text-[#FFFFFF] truncate">{fix.away.name}</span>
                        </div>
                        <span className="text-[28px] leading-none font-bold tabular-nums text-[#FFFFFF] shrink-0">
                          {fix.away.score ?? '—'}
                        </span>
                      </div>
                      <div className="flex items-center justify-between gap-3">
                        <div className="flex items-center gap-2.5 min-w-0">
                          <TeamBadge side={fix.home} />
                          <span className="text-[15px] font-medium text-[#FFFFFF] truncate">{fix.home.name}</span>
                        </div>
                        <span className="text-[28px] leading-none font-bold tabular-nums text-[#FFFFFF] shrink-0">
                          {fix.home.score ?? '—'}
                        </span>
                      </div>
                    </div>
                  ) : (
                    <p className="text-[15px] font-medium text-[#FFFFFF]">{fix.name}</p>
                  )}
                </div>
              );
            })}
          </div>
        </section>
      )}
    </div>
  );
}
