import { ChevronLeft, ChevronRight, Play, X } from 'lucide-react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { useEffect, useMemo, useState } from 'react';
import { ChannelLogo } from '@/src/components/ChannelLogo';
import { IphoneAirPlayButton } from '@/src/components/IphoneAirPlayButton';
import { MediaImage } from '@/src/components/MediaImage';
import { BlurVignette, BlurVignetteOverlay } from '@/src/components/ui/blur-vignette';
import { SectionReveal } from '@/src/components/ui/section-reveal';
import { ShineButton } from '@/src/components/ui/shine-button';
import { SpotlightCard } from '@/src/components/ui/spotlight';
import { formatMatchTime } from '@/src/data/sports';
import {
  DESKTOP_TV_SERVICES,
  HERO_FEATURED_TV_LOGOS,
  LIVE_TV_CHANNELS,
  resolveTvLogo,
} from '@/src/data/tvChannels';
import { useIphoneLayout } from '@/src/hooks/useIphoneLayout';
import type { EveryoneWatchingEntry } from '@/src/hooks/useLibrary';
import { fetchSportsDirectory } from '@/src/lib/api';
import { getKinoDesktop } from '@/src/lib/desktop';
import { formatEpisodeLabel, formatKindLabel, formatTimecode, formatTimeLeft } from '@/src/lib/format';
import type {
  MediaItem,
  NavSection,
  ProfileId,
  RecentSportsEntry,
  RecentTvEntry,
  SportsDirectoryItem,
  WatchProgressEntry,
} from '@/src/types/media';

interface HomeHubViewProps {
  activeProfileName: string;
  continueWatching: WatchProgressEntry[];
  everyoneWatching?: EveryoneWatchingEntry[];
  watchlist: MediaItem[];
  recentSports: RecentSportsEntry[];
  recentTv: RecentTvEntry[];
  onNavigate: (section: NavSection, initialKind?: 'all' | 'movie' | 'tv') => void;
  onResumeEntry: (entry: WatchProgressEntry) => void;
  onRemoveProgress: (key: string) => void;
  onRemoveProfileProgress?: (profileId: ProfileId, key: string) => void;
  onPlayMedia: (item: MediaItem) => void;
  onSelectMedia: (item: MediaItem) => void;
  onOpenRecentSports: (entry: RecentSportsEntry) => void;
  onRemoveRecentSports: (key: string) => void;
  onWatchLiveSport: (item: SportsDirectoryItem, allItems: SportsDirectoryItem[]) => void;
  onOpenTvEntry: (entry: Omit<RecentTvEntry, 'watchedAt'>) => void;
  onRemoveRecentTv: (key: string) => void;
  externalDisplayConnected?: boolean;
  externalDisplayResolution?: string | null;
}

function progressRatio(entry: WatchProgressEntry): number {
  if (entry.completed) return 1;
  if (entry.duration > 0) return Math.min(1, Math.max(0.04, entry.position / entry.duration));
  return 0.08;
}

function entryToMediaItem(entry: WatchProgressEntry): MediaItem {
  return {
    kind: entry.kind,
    id: entry.id,
    title: entry.title,
    year: entry.year,
    genres: entry.genres,
    synopsis: entry.synopsis,
    tone: entry.tone,
    posterUrl: entry.posterUrl,
    backdropUrl: entry.backdropUrl,
  };
}

function formatRelativeTime(timestamp: number): string {
  const diffSec = Math.max(0, Math.floor((Date.now() - timestamp) / 1000));
  if (diffSec < 60) return 'Just now';
  const diffMin = Math.floor(diffSec / 60);
  if (diffMin < 60) return `${diffMin}m ago`;
  const diffHr = Math.floor(diffMin / 60);
  if (diffHr < 24) return `${diffHr}h ago`;
  const diffDays = Math.floor(diffHr / 24);
  if (diffDays === 1) return 'Yesterday';
  return `${diffDays}d ago`;
}

function SafeBackdropImg({ src, alt }: { src: string; alt: string }) {
  const [failed, setFailed] = useState(false);
  if (!src || failed) return null;
  return (
    <img
      src={src}
      alt={alt}
      loading="lazy"
      referrerPolicy="no-referrer"
      onError={() => setFailed(true)}
      className="absolute inset-0 w-full h-full object-cover object-center opacity-65 group-hover/feat:opacity-80 group-hover/feat:scale-[1.03] transition-all duration-300"
    />
  );
}

function SportMiniThumb({ entry }: { entry: RecentSportsEntry }) {
  const [posterFailed, setPosterFailed] = useState(false);
  const hasPoster = Boolean(entry.posterUrl && !posterFailed);
  const hasCrests = Boolean(entry.homeLogo || entry.awayLogo);

  return (
    <div
      className="relative w-14 h-9 rounded-md overflow-hidden shrink-0 ring-1 ring-white/[0.08] flex items-center justify-center"
      style={{
        background: `linear-gradient(145deg, ${entry.tone[0]} 0%, ${entry.tone[1]} 100%)`,
      }}
    >
      {hasPoster ? (
        <img
          src={entry.posterUrl || ''}
          alt=""
          aria-hidden="true"
          loading="lazy"
          referrerPolicy="no-referrer"
          onError={() => setPosterFailed(true)}
          className="w-full h-full object-cover object-center"
        />
      ) : hasCrests ? (
        <div className="flex items-center gap-1 px-1">
          {entry.homeLogo && (
            <img
              src={entry.homeLogo}
              alt=""
              aria-hidden="true"
              loading="lazy"
              referrerPolicy="no-referrer"
              className="w-5 h-5 object-contain"
            />
          )}
          {entry.awayLogo && (
            <img
              src={entry.awayLogo}
              alt=""
              aria-hidden="true"
              loading="lazy"
              referrerPolicy="no-referrer"
              className="w-5 h-5 object-contain"
            />
          )}
        </div>
      ) : (
        <span className="font-display text-[10px] font-semibold tracking-wider text-white/75 uppercase">
          {(entry.league || entry.providerLabel || 'SP').slice(0, 2)}
        </span>
      )}
    </div>
  );
}

export function HomeHubView({
  activeProfileName,
  continueWatching,
  everyoneWatching,
  watchlist,
  recentSports,
  recentTv,
  onNavigate,
  onResumeEntry,
  onRemoveProgress,
  onRemoveProfileProgress,
  onPlayMedia,
  onSelectMedia,
  onOpenRecentSports,
  onRemoveRecentSports,
  onWatchLiveSport,
  onOpenTvEntry,
  onRemoveRecentTv,
  externalDisplayConnected = false,
  externalDisplayResolution = null,
}: HomeHubViewProps) {
  const [now, setNow] = useState(() => new Date());
  const [liveSports, setLiveSports] = useState<SportsDirectoryItem[]>([]);
  const [sportsLoaded, setSportsLoaded] = useState(false);
  const [mediaSlideIdx, setMediaSlideIdx] = useState(0);
  const [mediaDirection, setMediaDirection] = useState<1 | -1>(1);
  const [mediaPaused, setMediaPaused] = useState(false);
  const prefersReducedMotion = useReducedMotion();
  const desktopBridge = getKinoDesktop();
  const iphone = useIphoneLayout(externalDisplayConnected);

  useEffect(() => {
    const timer = window.setInterval(() => setNow(new Date()), 30_000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    let active = true;
    fetchSportsDirectory()
      .then((res) => {
        if (!active) return;
        const prioritized = [...res.items].sort((a, b) => {
          const score = (s: SportsDirectoryItem['status']) =>
            s === 'live' ? 0 : s === '24/7' ? 1 : 2;
          return score(a.status) - score(b.status);
        });
        setLiveSports(prioritized);
      })
      .catch(() => {
        // Leave empty if directory is unreachable
      })
      .finally(() => {
        if (active) setSportsLoaded(true);
      });
    return () => {
      active = false;
    };
  }, []);

  const showEntries = useMemo(
    () => continueWatching.filter((e) => e.kind === 'tv' || e.kind === 'anime'),
    [continueWatching],
  );
  const movieEntries = useMemo(
    () => continueWatching.filter((e) => e.kind === 'movie'),
    [continueWatching],
  );

  const savedShows = useMemo(
    () =>
      watchlist.filter(
        (w) =>
          (w.kind === 'tv' || w.kind === 'anime') &&
          !showEntries.some((e) => e.kind === w.kind && e.id === w.id),
      ),
    [watchlist, showEntries],
  );
  const savedMovies = useMemo(
    () =>
      watchlist.filter(
        (w) =>
          w.kind === 'movie' &&
          !movieEntries.some((e) => e.kind === w.kind && e.id === w.id),
      ),
    [watchlist, movieEntries],
  );

  const liveNowSports = useMemo(
    () => liveSports.filter((s) => s.status === 'live'),
    [liveSports],
  );

  const quickTuneChannels = useMemo<Array<Omit<RecentTvEntry, 'watchedAt'>>>(() => {
    if (desktopBridge) {
      return DESKTOP_TV_SERVICES.slice(0, 3).map((s) => ({
        key: `desktop:${s.id}`,
        name: s.name,
        subtitle: `${s.network} · Live TV`,
        sourceType: 'desktop',
        serviceUrl: s.url,
        autoSelect: s.autoSelect,
        autoPlay: s.autoPlay,
        monogram: s.monogram,
        logoUrl: s.logoUrl,
        logoPlate: s.logoPlate,
        tone: s.tone,
      }));
    }
    return [LIVE_TV_CHANNELS[0], LIVE_TV_CHANNELS[4], LIVE_TV_CHANNELS[7]]
      .filter(Boolean)
      .map((ch) => ({
        key: `tv:${ch.id}`,
        name: ch.name,
        subtitle: `${ch.group} · ${ch.category}`,
        sourceType: 'hls',
        streamUrl: ch.streamUrl,
        monogram: ch.monogram,
        logoUrl: ch.logoUrl,
        logoPlate: ch.logoPlate,
        tone: ch.tone,
      }));
  }, [desktopBridge]);

  const latestOverall = useMemo(() => {
    const candidates: Array<{ ts: number; label: string; action: () => void }> = [];
    if (recentSports[0]) {
      const top = recentSports[0];
      candidates.push({
        ts: top.watchedAt,
        label: `Resume ${top.title}`,
        action: () => onOpenRecentSports(top),
      });
    }
    if (showEntries[0]) {
      const top = showEntries[0];
      candidates.push({
        ts: top.updatedAt,
        label: `Resume ${top.title}`,
        action: () => onResumeEntry(top),
      });
    }
    if (movieEntries[0]) {
      const top = movieEntries[0];
      candidates.push({
        ts: top.updatedAt,
        label: `Resume ${top.title}`,
        action: () => onResumeEntry(top),
      });
    }
    if (recentTv[0]) {
      const top = recentTv[0];
      candidates.push({
        ts: top.watchedAt,
        label: `Tune ${top.name}`,
        action: () => onOpenTvEntry(top),
      });
    }
    if (candidates.length === 0) return null;
    candidates.sort((a, b) => b.ts - a.ts);
    return candidates[0];
  }, [recentSports, showEntries, movieEntries, recentTv, onOpenRecentSports, onResumeEntry, onOpenTvEntry]);

  const summaryParts = useMemo(() => {
    const parts: string[] = [];
    const mediaCount = showEntries.length + movieEntries.length;
    if (mediaCount > 0) {
      parts.push(`${mediaCount} movies & shows`);
    }
    if (recentSports.length > 0) parts.push(`${recentSports.length} sports`);
    if (recentTv.length > 0) {
      parts.push(`${recentTv.length} ${recentTv.length === 1 ? 'channel' : 'channels'}`);
    }
    return parts;
  }, [recentSports.length, showEntries.length, movieEntries.length, recentTv.length]);

  const timeString = now.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  const dateString = now.toLocaleDateString([], { weekday: 'short', month: 'short', day: 'numeric' });

  const featuredSport = recentSports[0] ?? null;
  const secondarySports = recentSports.slice(1, 4);
  const fallbackLiveSports = !featuredSport ? liveSports.slice(0, 3) : [];

  const mediaEntries = useMemo<EveryoneWatchingEntry[]>(() => {
    if (everyoneWatching && everyoneWatching.length > 0) {
      return everyoneWatching;
    }
    return [...showEntries, ...movieEntries]
      .sort((a, b) => b.updatedAt - a.updatedAt)
      .map((entry) => ({
        ...entry,
        profileId: 'bruno',
        profileName: activeProfileName,
        profileInitials: activeProfileName.slice(0, 1).toUpperCase() || '?',
        profileTone: ['#EF4444', '#991B1B'] as [string, string],
      }));
  }, [everyoneWatching, showEntries, movieEntries, activeProfileName]);

  const savedMedia = useMemo(
    () => [...savedShows, ...savedMovies],
    [savedShows, savedMovies],
  );

  // Auto-swipe everyone watching every 4.8s unless hovered/focused or reduced motion is requested
  useEffect(() => {
    if (mediaEntries.length <= 1 || mediaPaused || prefersReducedMotion) return;
    const id = window.setInterval(() => {
      setMediaDirection(1);
      setMediaSlideIdx((prev) => (prev + 1) % mediaEntries.length);
    }, 4800);
    return () => window.clearInterval(id);
  }, [mediaEntries.length, mediaPaused, prefersReducedMotion]);

  const safeSlideIdx = mediaEntries.length > 0 ? mediaSlideIdx % mediaEntries.length : 0;
  const featuredMedia = mediaEntries[safeSlideIdx] ?? null;

  const secondaryMedia = useMemo(() => {
    if (mediaEntries.length <= 1) return [];
    const rotated: EveryoneWatchingEntry[] = [];
    for (let offset = 1; offset < mediaEntries.length && rotated.length < 4; offset += 1) {
      rotated.push(mediaEntries[(safeSlideIdx + offset) % mediaEntries.length]);
    }
    return rotated;
  }, [mediaEntries, safeSlideIdx]);

  const activeWatcherCount = useMemo(() => {
    const names = new Set(mediaEntries.map((e) => e.profileName));
    return names.size;
  }, [mediaEntries]);

  const handleStepSlide = (delta: 1 | -1) => {
    if (mediaEntries.length <= 1) return;
    setMediaDirection(delta);
    setMediaSlideIdx((prev) => (prev + delta + mediaEntries.length) % mediaEntries.length);
  };

  const handleRemoveEntry = (entry: EveryoneWatchingEntry) => {
    if (onRemoveProfileProgress) {
      onRemoveProfileProgress(entry.profileId, entry.key);
    } else {
      onRemoveProgress(entry.key);
    }
  };

  const extraSavedMedia = featuredMedia ? [] : savedMedia.slice(0, 5);

  const featuredTv = recentTv[0] ?? null;
  const secondaryTv = recentTv.slice(1, 4);

  return (
    <div className="kino-iphone-home max-w-[1440px] mx-auto px-4 md:px-10 pt-[calc(var(--kino-topbar-h,56px)+16px)] md:pt-[calc(var(--kino-topbar-h,64px)+32px)] pb-[calc(96px+env(safe-area-inset-bottom,0px))] md:pb-16 space-y-6 md:space-y-8">
      {/* Big animated AirPlay shortcut — shown exclusively on iPhone */}
      {iphone.isIphone && (
        <SectionReveal immediate>
          <IphoneAirPlayButton
            modelLabel={iphone.modelLabel}
            externalDisplayConnected={externalDisplayConnected}
            externalDisplayResolution={externalDisplayResolution}
            onOpenLiveTv={() => onNavigate('tv')}
          />
        </SectionReveal>
      )}

      {/* Clean editorial header */}
      <SectionReveal immediate>
        <header className="flex flex-col sm:flex-row sm:items-end justify-between gap-4 border-b border-white/10 pb-6">
          <div className="space-y-1 min-w-0">
            <h1 className="kino-page-title text-balance">
              Home
            </h1>
            <p className="text-[12px] text-[#A7ABBD] tabular-nums">
              {summaryParts.length > 0
                ? summaryParts.join(' · ')
                : 'Movies & TV Shows · Sports · Live TV'}
            </p>
          </div>

          <div className="flex items-center gap-4 shrink-0">
            {latestOverall && (
              <ShineButton
                variant="light"
                onClick={latestOverall.action}
                className="min-h-[44px] px-5 text-[14px] font-semibold max-w-[260px]"
              >
                <Play className="w-4 h-4 fill-current shrink-0" aria-hidden="true" />
                <span className="truncate">{latestOverall.label}</span>
              </ShineButton>
            )}
            <div className="text-right leading-tight pl-4 border-l border-white/10">
              <div className="text-[15px] font-semibold text-[#FFFFFF] tabular-nums">
                {timeString}
              </div>
              <div className="text-[12px] text-[#A7ABBD] mt-0.5">{dateString}</div>
            </div>
          </div>
        </header>
      </SectionReveal>

      {/* 3-pillar summary grid: Movies & TV Shows across top, Sports + TV below */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6 items-stretch">
        {/* 1. MOVIES & TV SHOWS (Combined) */}
        <SectionReveal immediate delay={0.05} className="lg:col-span-2">
          <SpotlightCard
            aria-labelledby="hub-media-title"
            spotlightColor="rgba(124, 92, 255, 0.08)"
            borderGlowColor="rgba(255, 255, 255, 0.16)"
            spotlightSize={560}
            className="kino-panel rounded-[20px] p-4 md:p-6 flex flex-col gap-4"
          >
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="flex items-baseline gap-2.5 min-w-0">
                <h2
                  id="hub-media-title"
                  className="kino-section-title"
                >
                  Movies &amp; TV Shows
                </h2>
                <span className="text-[12px] text-[#A7ABBD] truncate tabular-nums">
                  {mediaEntries.length > 0
                    ? `${activeWatcherCount > 1 ? 'Everyone' : activeProfileName} · ${mediaEntries.length} watching`
                    : extraSavedMedia.length > 0
                      ? `${savedMedia.length} saved`
                      : 'None in progress'}
                </span>
              </div>

            <div className="flex items-center gap-2 shrink-0">
              <div className="kino-segmented flex items-center gap-0.5 p-1 rounded-full">
                <button
                  type="button"
                  onClick={() => onNavigate('movies-tv', 'movie')}
                  className="min-h-[36px] px-3.5 rounded-full text-[12px] font-medium text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10 transition-colors duration-200 whitespace-nowrap cursor-pointer"
                >
                  Movies
                </button>
                <button
                  type="button"
                  onClick={() => onNavigate('movies-tv', 'tv')}
                  className="min-h-[36px] px-3.5 rounded-full text-[12px] font-medium text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10 transition-colors duration-200 whitespace-nowrap cursor-pointer"
                >
                  TV Shows
                </button>
              </div>
              <button
                type="button"
                onClick={() => onNavigate('movies-tv', 'all')}
                className="group/link kino-btn-glass min-h-[44px] inline-flex items-center gap-1 px-4 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
              >
                <span>Open All</span>
                <ChevronRight className="w-3.5 h-3.5 transition-transform duration-200 group-hover/link:translate-x-0.5" aria-hidden="true" />
              </button>
            </div>
          </div>

          {featuredMedia ? (
            <div
              className="grid grid-cols-1 lg:grid-cols-12 gap-4 items-stretch"
              onMouseEnter={() => setMediaPaused(true)}
              onMouseLeave={() => setMediaPaused(false)}
              onFocusCapture={() => setMediaPaused(true)}
              onBlurCapture={() => setMediaPaused(false)}
            >
              <div
                className={`relative aspect-video lg:aspect-auto lg:min-h-[268px] rounded-[12px] overflow-hidden bg-[#1C1E26] ${
                  secondaryMedia.length > 0 ? 'lg:col-span-7' : 'lg:col-span-12'
                }`}
              >
                <AnimatePresence mode="wait" initial={false} custom={mediaDirection}>
                  <motion.article
                    key={`${featuredMedia.profileId}-${featuredMedia.key}`}
                    custom={mediaDirection}
                    role="button"
                    tabIndex={0}
                    onClick={() => onResumeEntry(featuredMedia)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' || e.key === ' ') {
                        e.preventDefault();
                        onResumeEntry(featuredMedia);
                      } else if (e.key === 'ArrowRight') {
                        e.preventDefault();
                        handleStepSlide(1);
                      } else if (e.key === 'ArrowLeft') {
                        e.preventDefault();
                        handleStepSlide(-1);
                      }
                    }}
                    initial={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, x: mediaDirection * 32 }}
                    animate={{ opacity: 1, x: 0 }}
                    exit={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, x: mediaDirection * -32 }}
                    transition={{ duration: 0.34, ease: [0.22, 1, 0.36, 1] }}
                    className="group/feat kino-tile absolute inset-0 cursor-pointer"
                  >
                    <BlurVignette radius="12px" inset="8px" transitionLength="36px" blur="6px" className="w-full h-full">
                      <MediaImage
                        item={entryToMediaItem(featuredMedia)}
                        variant="backdrop"
                        className="w-full h-full"
                      />
                      <BlurVignetteOverlay />
                    </BlurVignette>
                    <div
                      aria-hidden="true"
                      className="absolute inset-0 bg-gradient-to-t from-[#050608]/92 via-[#050608]/22 to-transparent"
                    />
                    <div className="absolute inset-x-4 top-4 flex items-center justify-between gap-2 text-xs z-10">
                      <div className="flex items-center gap-2 min-w-0 drop-shadow-[0_1px_6px_rgba(0,0,0,0.85)]">
                        <span className="inline-flex items-center gap-1.5 pl-1 pr-2.5 py-0.5 rounded-full bg-black/60 backdrop-blur-md border border-white/[0.14] text-white font-medium shrink-0">
                          <span
                            className="w-5 h-5 rounded-full flex items-center justify-center text-[10px] font-bold text-white overflow-hidden shrink-0"
                            style={{
                              background: `linear-gradient(145deg, ${featuredMedia.profileTone[0]} 0%, ${featuredMedia.profileTone[1]} 100%)`,
                            }}
                          >
                            {featuredMedia.profileAvatarUrl ? (
                              <img
                                src={featuredMedia.profileAvatarUrl}
                                alt=""
                                className="w-full h-full object-cover"
                              />
                            ) : (
                              featuredMedia.profileInitials
                            )}
                          </span>
                          <span className="truncate max-w-[110px]">{featuredMedia.profileName}</span>
                        </span>
                        <span className="text-white/80 font-medium truncate">
                          {featuredMedia.kind === 'movie'
                            ? `Film · ${featuredMedia.year}`
                            : `${formatKindLabel(featuredMedia.kind)} · ${formatEpisodeLabel(featuredMedia.kind, featuredMedia.season, featuredMedia.episode)}`}
                        </span>
                      </div>
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          handleRemoveEntry(featuredMedia);
                        }}
                        aria-label={`Remove ${featuredMedia.title} from ${featuredMedia.profileName}`}
                        className="w-7 h-7 rounded-full bg-black/55 hover:bg-black/85 text-white/75 hover:text-white flex items-center justify-center transition-colors cursor-pointer shrink-0"
                      >
                        <X className="w-3.5 h-3.5" aria-hidden="true" />
                      </button>
                    </div>

                    <div className="absolute inset-x-4 bottom-4 space-y-2.5 z-10">
                      <div className="flex items-end justify-between gap-4">
                        <div className="min-w-0 space-y-0.5">
                          <h3 className="text-[18px] md:text-[22px] font-bold text-[#FFFFFF] leading-snug truncate">
                            {featuredMedia.title}
                          </h3>
                          <p className="text-[12px] text-[#A7ABBD] truncate tabular-nums">
                            {featuredMedia.completed
                              ? featuredMedia.kind === 'movie'
                                ? 'Finished'
                                : 'Finished episode'
                              : (formatTimeLeft(featuredMedia.position, featuredMedia.duration) ?? `Paused at ${formatTimecode(featuredMedia.position)}`)}
                            {featuredMedia.episodeTitle ? ` · ${featuredMedia.episodeTitle}` : ''}
                          </p>
                        </div>
                        <span className="kino-btn-primary w-11 h-11 rounded-full flex items-center justify-center shrink-0">
                          <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                        </span>
                      </div>
                      <div className="kino-progress-track">
                        <div
                          className="kino-progress-fill"
                          style={{ transform: `scaleX(${progressRatio(featuredMedia)})` }}
                        />
                      </div>

                      {mediaEntries.length > 1 && (
                        <div className="flex items-center justify-between gap-3 pt-0.5">
                          <div className="flex items-center gap-1.5 overflow-hidden">
                            {mediaEntries.slice(0, 10).map((item, idx) => {
                              const active = idx === safeSlideIdx;
                              return (
                                <button
                                  key={`${item.profileId}-${item.key}`}
                                  type="button"
                                  aria-label={`Show ${item.profileName}'s ${item.title}`}
                                  aria-current={active ? 'true' : undefined}
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    setMediaDirection(idx >= safeSlideIdx ? 1 : -1);
                                    setMediaSlideIdx(idx);
                                  }}
                                  className={`h-1.5 rounded-full transition-all duration-300 cursor-pointer ${
                                    active ? 'w-6 bg-white' : 'w-1.5 bg-white/35 hover:bg-white/65'
                                  }`}
                                />
                              );
                            })}
                          </div>
                          <div className="flex items-center gap-1 shrink-0">
                            <button
                              type="button"
                              aria-label="Previous household watch item"
                              onClick={(e) => {
                                e.stopPropagation();
                                handleStepSlide(-1);
                              }}
                              className="w-6 h-6 rounded-full bg-black/55 hover:bg-black/85 border border-white/15 text-white/85 hover:text-white flex items-center justify-center transition-colors cursor-pointer"
                            >
                              <ChevronLeft className="w-3.5 h-3.5" aria-hidden="true" />
                            </button>
                            <button
                              type="button"
                              aria-label="Next household watch item"
                              onClick={(e) => {
                                e.stopPropagation();
                                handleStepSlide(1);
                              }}
                              className="w-6 h-6 rounded-full bg-black/55 hover:bg-black/85 border border-white/15 text-white/85 hover:text-white flex items-center justify-center transition-colors cursor-pointer"
                            >
                              <ChevronRight className="w-3.5 h-3.5" aria-hidden="true" />
                            </button>
                          </div>
                        </div>
                      )}
                    </div>
                  </motion.article>
                </AnimatePresence>
              </div>

              {secondaryMedia.length > 0 && (
                <ul className="lg:col-span-5 divide-y divide-white/10 flex flex-col justify-center">
                  {secondaryMedia.map((entry) => (
                    <li
                      key={`${entry.profileId}-${entry.key}`}
                      className="flex items-center justify-between gap-3 px-2 py-2.5 rounded-[12px] hover:bg-[#1C1E26] transition-colors duration-200 group/row"
                    >
                      <button
                        type="button"
                        onClick={() => onResumeEntry(entry)}
                        className="flex items-center gap-3 min-w-0 flex-1 text-left cursor-pointer active:scale-[0.98] transition-transform duration-200"
                      >
                        <div className="relative w-16 aspect-video rounded-[8px] overflow-hidden shrink-0 border border-white/10 bg-[#1C1E26]">
                          <MediaImage
                            item={entryToMediaItem(entry)}
                            variant="backdrop"
                            className="w-full h-full"
                            fetchRemote={false}
                          />
                          <div className="absolute inset-x-0 bottom-0 h-[2px] bg-white/20">
                            <div
                              className="h-full w-full bg-[#E50914] origin-left"
                              style={{ transform: `scaleX(${progressRatio(entry)})` }}
                            />
                          </div>
                          <span
                            className="absolute top-1 left-1 w-4 h-4 rounded-full flex items-center justify-center text-[8px] font-bold text-white ring-1 ring-black/60 overflow-hidden"
                            style={{
                              background: `linear-gradient(145deg, ${entry.profileTone[0]} 0%, ${entry.profileTone[1]} 100%)`,
                            }}
                            title={entry.profileName}
                          >
                            {entry.profileAvatarUrl ? (
                              <img src={entry.profileAvatarUrl} alt="" className="w-full h-full object-cover" />
                            ) : (
                              entry.profileInitials
                            )}
                          </span>
                        </div>
                        <div className="min-w-0">
                          <div className="text-[15px] font-medium text-[#FFFFFF] truncate">
                            {entry.title}
                          </div>
                          <div className="text-[12px] text-[#A7ABBD] truncate tabular-nums">
                            <span className="text-[#FFFFFF]/85 font-medium">{entry.profileName}</span> ·{' '}
                            {entry.kind === 'movie'
                              ? 'Film'
                              : formatEpisodeLabel(entry.kind, entry.season, entry.episode)}{' '}
                            · {entry.completed ? 'Watched' : (formatTimeLeft(entry.position, entry.duration) ?? formatTimecode(entry.position))}
                          </div>
                        </div>
                      </button>
                      <button
                        type="button"
                        onClick={() => handleRemoveEntry(entry)}
                        aria-label={`Remove ${entry.title} from ${entry.profileName}`}
                        className="w-9 h-9 rounded-full text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10 flex items-center justify-center opacity-0 group-hover/row:opacity-100 focus-visible:opacity-100 transition-opacity duration-200 shrink-0 cursor-pointer"
                      >
                        <X className="w-4 h-4" aria-hidden="true" />
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          ) : extraSavedMedia.length > 0 ? (
            <div className="grid grid-cols-1 lg:grid-cols-12 gap-4 items-stretch">
              <article
                role="button"
                tabIndex={0}
                onClick={() => onSelectMedia(extraSavedMedia[0])}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    onSelectMedia(extraSavedMedia[0]);
                  }
                }}
                className={`group/feat kino-tile relative min-h-[220px] sm:min-h-[250px] rounded-[12px] overflow-hidden bg-[#1C1E26] cursor-pointer ${
                  extraSavedMedia.length > 1 ? 'lg:col-span-7' : 'lg:col-span-12'
                }`}
              >
                <MediaImage item={extraSavedMedia[0]} variant="backdrop" className="w-full h-full" />
                <div
                  aria-hidden="true"
                  className="absolute inset-0 bg-gradient-to-t from-black/95 via-black/40 to-transparent"
                />
                <div className="absolute inset-x-4 top-4 text-[12px] text-[#A7ABBD]">
                  Saved in My List
                </div>
                <div className="absolute inset-x-4 bottom-4 flex items-end justify-between gap-4">
                  <div className="min-w-0 space-y-0.5">
                    <h3 className="text-[18px] font-semibold text-[#FFFFFF] truncate">
                      {extraSavedMedia[0].title}
                    </h3>
                    <p className="text-[12px] text-[#A7ABBD]">
                      {formatKindLabel(extraSavedMedia[0].kind)} · {extraSavedMedia[0].year}
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      onPlayMedia(extraSavedMedia[0]);
                    }}
                    aria-label={`Play ${extraSavedMedia[0].title}`}
                    className="kino-btn-primary w-11 h-11 rounded-full flex items-center justify-center shrink-0 cursor-pointer"
                  >
                    <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                  </button>
                </div>
              </article>

              {extraSavedMedia.length > 1 && (
                <ul className="lg:col-span-5 divide-y divide-white/10 flex flex-col justify-center">
                  {extraSavedMedia.slice(1).map((item) => (
                    <li key={`${item.kind}-${item.id}`}>
                      <button
                        type="button"
                        onClick={() => onPlayMedia(item)}
                        className="w-full min-h-[48px] flex items-center justify-between gap-3 px-3 py-2.5 rounded-[12px] hover:bg-[#1C1E26] transition-colors duration-200 text-left cursor-pointer"
                      >
                        <div className="min-w-0">
                          <div className="text-[15px] font-medium text-[#FFFFFF] truncate">
                            {item.title}
                          </div>
                          <div className="text-[12px] text-[#A7ABBD]">
                            Saved · {formatKindLabel(item.kind)} · {item.year}
                          </div>
                        </div>
                        <Play className="w-4 h-4 text-[#A7ABBD] shrink-0" aria-hidden="true" />
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          ) : (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div
                role="button"
                tabIndex={0}
                onClick={() => onNavigate('movies-tv', 'movie')}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    onNavigate('movies-tv', 'movie');
                  }
                }}
                className="group/feat kino-tile relative min-h-[200px] rounded-[12px] overflow-hidden bg-[#1C1E26] cursor-pointer flex flex-col justify-end p-4 md:p-5"
              >
                <SafeBackdropImg
                  src="/src/assets/images/hero_dune_1797887213477.jpg"
                  alt="Movies"
                />
                <div
                  aria-hidden="true"
                  className="absolute inset-0 bg-gradient-to-t from-black/95 via-black/55 to-black/30"
                />
                <div className="relative z-10 flex items-end justify-between gap-4">
                  <div className="space-y-0.5">
                    <h3 className="text-[18px] font-semibold text-[#FFFFFF]">Movies</h3>
                    <p className="text-[12px] text-[#A7ABBD]">Start a film and resume right here.</p>
                  </div>
                  <span className="kino-btn-primary min-h-[36px] inline-flex items-center px-4 rounded-full text-[13px] font-semibold whitespace-nowrap shrink-0">
                    Browse
                  </span>
                </div>
              </div>

              <div
                role="button"
                tabIndex={0}
                onClick={() => onNavigate('movies-tv', 'tv')}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    onNavigate('movies-tv', 'tv');
                  }
                }}
                className="group/feat kino-tile relative min-h-[200px] rounded-[12px] overflow-hidden bg-[#1C1E26] cursor-pointer flex flex-col justify-end p-4 md:p-5"
              >
                <SafeBackdropImg
                  src="/src/assets/images/hero_last_of_us_1797887213242.jpg"
                  alt="TV Shows"
                />
                <div
                  aria-hidden="true"
                  className="absolute inset-0 bg-gradient-to-t from-black/95 via-black/55 to-black/30"
                />
                <div className="relative z-10 flex items-end justify-between gap-4">
                  <div className="space-y-0.5">
                    <h3 className="text-[18px] font-semibold text-[#FFFFFF]">TV Shows</h3>
                    <p className="text-[12px] text-[#A7ABBD]">Track episodes and binge lists.</p>
                  </div>
                  <span className="kino-btn-primary min-h-[36px] inline-flex items-center px-4 rounded-full text-[13px] font-semibold whitespace-nowrap shrink-0">
                    Browse
                  </span>
                </div>
              </div>
            </div>
          )}
        </SpotlightCard>
        </SectionReveal>

        {/* 2. SPORTS */}
        <SectionReveal immediate delay={0.1} className="flex flex-col">
        <SpotlightCard
          aria-labelledby="hub-sports-title"
          spotlightColor="rgba(124, 92, 255, 0.08)"
          borderGlowColor="rgba(255, 255, 255, 0.16)"
          className="kino-panel rounded-[20px] p-4 md:p-6 flex flex-col gap-4 flex-1"
        >
          <div className="flex items-center justify-between gap-4">
            <div className="flex items-baseline gap-2.5 min-w-0">
              <h2
                id="hub-sports-title"
                className="kino-section-title"
              >
                Sports
              </h2>
              <span className="text-[12px] text-[#A7ABBD] truncate tabular-nums">
                {recentSports.length > 0
                  ? `${recentSports.length} recent`
                  : liveNowSports.length > 0
                    ? `${liveNowSports.length} live now`
                    : sportsLoaded
                      ? 'Nothing watched yet'
                      : 'Loading schedule'}
              </span>
            </div>
            <button
              type="button"
              onClick={() => onNavigate('sports')}
              className="group/link kino-btn-glass min-h-[44px] inline-flex items-center gap-1 px-4 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
            >
              <span>Open Sports</span>
              <ChevronRight className="w-3.5 h-3.5 transition-transform duration-200 group-hover/link:translate-x-0.5" aria-hidden="true" />
            </button>
          </div>

          {featuredSport ? (
            <>
              <article
                role="button"
                tabIndex={0}
                onClick={() => onOpenRecentSports(featuredSport)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    onOpenRecentSports(featuredSport);
                  }
                }}
                style={{
                  background: `linear-gradient(145deg, ${featuredSport.tone[0]} 0%, ${featuredSport.tone[1]} 100%)`,
                }}
                className="group/feat kino-tile relative h-[200px] sm:h-[220px] rounded-[12px] overflow-hidden cursor-pointer flex flex-col justify-between p-4"
              >
                {featuredSport.posterUrl && (
                  <SafeBackdropImg src={featuredSport.posterUrl} alt={featuredSport.title} />
                )}
                <div
                  aria-hidden="true"
                  className="absolute inset-0 bg-gradient-to-t from-black/95 via-black/40 to-black/50"
                />
                <div className="relative z-10 flex items-center justify-between gap-2 text-[12px]">
                  <span className="inline-flex items-center gap-2 text-[#FFFFFF] font-medium">
                    {featuredSport.status === 'live' ? (
                      <span className="kino-live-badge">
                        <span className="w-1.5 h-1.5 rounded-full bg-white" aria-hidden="true" />
                        LIVE
                      </span>
                    ) : (
                      <span>{featuredSport.status === '24/7' ? '24/7' : 'Recent'}</span>
                    )}
                    <span aria-hidden="true" className="text-white/40">
                      ·
                    </span>
                    <span className="text-[#A7ABBD] font-normal">
                      {formatRelativeTime(featuredSport.watchedAt)}
                    </span>
                  </span>
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      onRemoveRecentSports(featuredSport.key);
                    }}
                    aria-label={`Remove ${featuredSport.title} from Sports summary`}
                    className="w-9 h-9 rounded-full bg-black/55 hover:bg-black/85 text-white/80 hover:text-white flex items-center justify-center transition-colors duration-200 cursor-pointer"
                  >
                    <X className="w-4 h-4" aria-hidden="true" />
                  </button>
                </div>

                <div className="relative z-10 flex items-end justify-between gap-4">
                  <div className="min-w-0 space-y-1">
                    <h3 className="text-[18px] font-semibold text-[#FFFFFF] leading-snug line-clamp-2">
                      {featuredSport.title}
                    </h3>
                    <p className="text-[12px] text-[#A7ABBD] truncate">
                      {featuredSport.league} · {featuredSport.providerLabel}
                    </p>
                  </div>
                  <span className="kino-btn-primary w-11 h-11 rounded-full flex items-center justify-center shrink-0">
                    <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                  </span>
                </div>
              </article>

              {secondarySports.length > 0 && (
                <ul className="divide-y divide-white/10 -mx-2">
                  {secondarySports.map((entry) => (
                    <li
                      key={entry.key}
                      className="flex items-center justify-between gap-3 px-2 py-2.5 rounded-[12px] hover:bg-[#1C1E26] transition-colors duration-200 group/row"
                    >
                      <button
                        type="button"
                        onClick={() => onOpenRecentSports(entry)}
                        className="flex items-center gap-3 min-w-0 flex-1 text-left cursor-pointer"
                      >
                        <SportMiniThumb entry={entry} />
                        <div className="min-w-0">
                          <div className="text-[15px] font-medium text-[#FFFFFF] truncate">
                            {entry.title}
                          </div>
                          <div className="text-[12px] text-[#A7ABBD] truncate">
                            {entry.league} · {formatRelativeTime(entry.watchedAt)}
                          </div>
                        </div>
                      </button>
                      <button
                        type="button"
                        onClick={() => onRemoveRecentSports(entry.key)}
                        aria-label={`Remove ${entry.title}`}
                        className="w-9 h-9 rounded-full text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10 flex items-center justify-center opacity-0 group-hover/row:opacity-100 focus-visible:opacity-100 transition-opacity duration-200 shrink-0 cursor-pointer"
                      >
                        <X className="w-4 h-4" aria-hidden="true" />
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            </>
          ) : (
            <div className="flex flex-col gap-4 flex-1">
              <div
                role="button"
                tabIndex={0}
                onClick={() =>
                  fallbackLiveSports[0]
                    ? onWatchLiveSport(fallbackLiveSports[0], liveSports)
                    : onNavigate('sports')
                }
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    if (fallbackLiveSports[0]) {
                      onWatchLiveSport(fallbackLiveSports[0], liveSports);
                    } else {
                      onNavigate('sports');
                    }
                  }
                }}
                className="group/feat kino-tile relative h-[200px] sm:h-[220px] rounded-[12px] overflow-hidden bg-[#1C1E26] cursor-pointer flex flex-col justify-between p-4"
              >
                <SafeBackdropImg
                  src={
                    fallbackLiveSports[0]?.posterUrl ||
                    '/src/assets/images/sports_hero_stadium_1797888534025.jpg'
                  }
                  alt={fallbackLiveSports[0]?.title || 'Live Sports'}
                />
                <div
                  aria-hidden="true"
                  className="absolute inset-0 bg-gradient-to-t from-black/95 via-black/50 to-black/45"
                />
                <div className="relative z-10 text-[12px] text-[#FFFFFF] flex items-center gap-2">
                  {fallbackLiveSports[0]?.status === 'live' ? (
                    <span className="kino-live-badge">
                      <span className="w-1.5 h-1.5 rounded-full bg-white" aria-hidden="true" />
                      LIVE
                    </span>
                  ) : (
                    <span className="text-[#A7ABBD]">
                      {fallbackLiveSports[0]
                        ? fallbackLiveSports[0].status === '24/7'
                          ? '24/7 channel'
                          : formatMatchTime(fallbackLiveSports[0].startsAt)
                        : 'Sports hub'}
                    </span>
                  )}
                </div>
                <div className="relative z-10 flex items-end justify-between gap-4">
                  <div className="min-w-0 space-y-1">
                    <h3 className="text-[18px] font-semibold text-[#FFFFFF] leading-snug line-clamp-2">
                      {fallbackLiveSports[0]
                        ? fallbackLiveSports[0].title
                        : 'No sports watched yet'}
                    </h3>
                    <p className="text-[12px] text-[#A7ABBD] truncate">
                      {fallbackLiveSports[0]
                        ? `${fallbackLiveSports[0].league} · ${fallbackLiveSports[0].providerLabel}`
                        : 'Open Sports to tune into live games and channels'}
                    </p>
                  </div>
                  <span className="kino-btn-primary w-11 h-11 rounded-full flex items-center justify-center shrink-0">
                    <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                  </span>
                </div>
              </div>

              {fallbackLiveSports.length > 1 && (
                <ul className="divide-y divide-white/10 -mx-2">
                  {fallbackLiveSports.slice(1, 3).map((item) => (
                    <li key={item.id}>
                      <button
                        type="button"
                        onClick={() => onWatchLiveSport(item, liveSports)}
                        className="w-full min-h-[48px] flex items-center justify-between gap-3 px-3 py-2.5 rounded-[12px] hover:bg-[#1C1E26] transition-colors duration-200 text-left cursor-pointer"
                      >
                        <div className="min-w-0">
                          <div className="text-[15px] font-medium text-[#FFFFFF] truncate">
                            {item.title}
                          </div>
                          <div className="text-[12px] text-[#A7ABBD] truncate flex items-center gap-1.5">
                            {item.status === 'live' ? (
                              <span className="text-[#E50914] font-semibold uppercase">Live</span>
                            ) : item.status === '24/7' ? (
                              '24/7'
                            ) : (
                              formatMatchTime(item.startsAt)
                            )}
                            <span>· {item.league}</span>
                          </div>
                        </div>
                        <Play className="w-4 h-4 text-[#A7ABBD] shrink-0" aria-hidden="true" />
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
        </SpotlightCard>
        </SectionReveal>

        {/* 3. LIVE TV */}
        <SectionReveal immediate delay={0.14} className="flex flex-col">
        <SpotlightCard
          aria-labelledby="hub-tv-title"
          spotlightColor="rgba(124, 92, 255, 0.08)"
          borderGlowColor="rgba(255, 255, 255, 0.16)"
          className="kino-panel rounded-[20px] p-4 md:p-6 flex flex-col gap-4 flex-1"
        >
          <div className="flex items-center justify-between gap-4">
            <div className="flex items-baseline gap-2.5 min-w-0">
              <h2
                id="hub-tv-title"
                className="kino-section-title"
              >
                TV
              </h2>
              <span className="text-[12px] text-[#A7ABBD] truncate tabular-nums">
                {recentTv.length > 0 ? `${recentTv.length} recent` : 'Quick tune'}
              </span>
            </div>
            <button
              type="button"
              onClick={() => onNavigate('tv')}
              className="group/link kino-btn-glass min-h-[44px] inline-flex items-center gap-1 px-4 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
            >
              <span>Open TV</span>
              <ChevronRight className="w-3.5 h-3.5 transition-transform duration-200 group-hover/link:translate-x-0.5" aria-hidden="true" />
            </button>
          </div>

          {featuredTv ? (
            (() => {
              const featuredLogo = featuredTv.logoUrl
                ? { logoUrl: featuredTv.logoUrl, logoPlate: featuredTv.logoPlate ?? 'dark' }
                : resolveTvLogo(featuredTv.name, featuredTv.key);
              return (
                <>
                  <article
                    role="button"
                    tabIndex={0}
                    onClick={() => onOpenTvEntry(featuredTv)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' || e.key === ' ') {
                        e.preventDefault();
                        onOpenTvEntry(featuredTv);
                      }
                    }}
                    style={{
                      background: `radial-gradient(ellipse 80% 70% at 50% 35%, ${featuredTv.tone[0]} 0%, #121317 100%)`,
                    }}
                    className="group/feat kino-tile relative h-[200px] sm:h-[220px] rounded-[12px] overflow-hidden cursor-pointer flex flex-col justify-between p-4"
                  >
                    <div className="relative z-10 flex items-center justify-between gap-2 text-[12px]">
                      <span className="text-[#A7ABBD]">
                        Last tuned · {formatRelativeTime(featuredTv.watchedAt)}
                      </span>
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          onRemoveRecentTv(featuredTv.key);
                        }}
                        aria-label={`Remove ${featuredTv.name} from TV summary`}
                        className="w-9 h-9 rounded-full bg-black/55 hover:bg-black/85 text-white/80 hover:text-white flex items-center justify-center transition-colors duration-200 cursor-pointer"
                      >
                        <X className="w-4 h-4" aria-hidden="true" />
                      </button>
                    </div>

                    <div className="relative z-10 flex items-center justify-center flex-1 py-2">
                      <ChannelLogo
                        logoUrl={featuredLogo?.logoUrl}
                        logoPlate={featuredLogo?.logoPlate}
                        name={featuredTv.name}
                        monogram={featuredTv.monogram}
                        size="lg"
                        className="group-hover/feat:scale-[1.03] transition-transform duration-200"
                      />
                    </div>

                    <div className="relative z-10 flex items-end justify-between gap-4">
                      <div className="min-w-0 space-y-0.5">
                        <h3 className="text-[18px] font-semibold text-[#FFFFFF] leading-snug truncate">
                          {featuredTv.name}
                        </h3>
                        <p className="text-[12px] text-[#A7ABBD] truncate">{featuredTv.subtitle}</p>
                      </div>
                      <span className="kino-btn-primary w-11 h-11 rounded-full flex items-center justify-center shrink-0">
                        <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                      </span>
                    </div>
                  </article>

                  {secondaryTv.length > 0 && (
                    <ul className="divide-y divide-white/10 -mx-2">
                      {secondaryTv.map((entry) => {
                        const resolved = entry.logoUrl
                          ? { logoUrl: entry.logoUrl, logoPlate: entry.logoPlate ?? 'dark' }
                          : resolveTvLogo(entry.name, entry.key);
                        return (
                          <li
                            key={entry.key}
                            className="flex items-center justify-between gap-3 px-2 py-2.5 rounded-[12px] hover:bg-[#1C1E26] transition-colors duration-200 group/row"
                          >
                            <button
                              type="button"
                              onClick={() => onOpenTvEntry(entry)}
                              className="flex items-center gap-3 min-w-0 flex-1 text-left cursor-pointer"
                            >
                              <ChannelLogo
                                logoUrl={resolved?.logoUrl}
                                logoPlate={resolved?.logoPlate}
                                name={entry.name}
                                monogram={entry.monogram}
                                size="xs"
                              />
                              <div className="min-w-0">
                                <div className="text-[15px] font-medium text-[#FFFFFF] truncate">
                                  {entry.name}
                                </div>
                                <div className="text-[12px] text-[#A7ABBD] truncate">
                                  {entry.subtitle} · {formatRelativeTime(entry.watchedAt)}
                                </div>
                              </div>
                            </button>
                            <button
                              type="button"
                              onClick={() => onRemoveRecentTv(entry.key)}
                              aria-label={`Remove ${entry.name}`}
                              className="w-9 h-9 rounded-full text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10 flex items-center justify-center opacity-0 group-hover/row:opacity-100 focus-visible:opacity-100 transition-opacity duration-200 shrink-0 cursor-pointer"
                            >
                              <X className="w-4 h-4" aria-hidden="true" />
                            </button>
                          </li>
                        );
                      })}
                    </ul>
                  )}
                </>
              );
            })()
          ) : (
            <div className="flex flex-col gap-4 flex-1">
              <div
                role="button"
                tabIndex={0}
                onClick={() => onNavigate('tv')}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    onNavigate('tv');
                  }
                }}
                className="group/feat kino-tile relative h-[200px] sm:h-[220px] rounded-[12px] overflow-hidden bg-[#1C1E26] cursor-pointer flex flex-col justify-between p-4"
              >
                <div className="grid grid-cols-3 gap-2">
                  {HERO_FEATURED_TV_LOGOS.slice(0, 6).map((brand) => (
                    <div
                      key={brand.id}
                      className={`h-11 rounded-[8px] flex items-center justify-center px-3 py-2 transition-transform duration-200 group-hover/feat:scale-[1.02] ${
                        brand.logoPlate === 'light'
                          ? 'bg-[#FFFFFF]'
                          : 'bg-[#121317] border border-white/10'
                      }`}
                    >
                      <img
                        src={brand.logoUrl}
                        alt={brand.name}
                        loading="lazy"
                        decoding="async"
                        referrerPolicy="no-referrer"
                        className="max-h-full max-w-full w-auto h-auto object-contain select-none"
                      />
                    </div>
                  ))}
                </div>
                <div className="flex items-end justify-between gap-4 pt-3">
                  <div className="space-y-0.5 min-w-0">
                    <h3 className="text-[18px] font-semibold text-[#FFFFFF]">
                      Live channels ready
                    </h3>
                    <p className="text-[12px] text-[#A7ABBD] truncate">
                      Jump into Belgian, Dutch, or custom live TV feeds.
                    </p>
                  </div>
                  <span className="kino-btn-primary min-h-[36px] inline-flex items-center px-4 rounded-full text-[13px] font-semibold whitespace-nowrap shrink-0">
                    Open TV
                  </span>
                </div>
              </div>

              <ul className="divide-y divide-white/10 -mx-2">
                {quickTuneChannels.map((ch) => {
                  const resolved = ch.logoUrl
                    ? { logoUrl: ch.logoUrl, logoPlate: ch.logoPlate ?? 'dark' }
                    : resolveTvLogo(ch.name, ch.key);
                  return (
                    <li key={ch.key}>
                      <button
                        type="button"
                        onClick={() => onOpenTvEntry(ch)}
                        className="w-full min-h-[48px] flex items-center justify-between gap-3 px-3 py-2.5 rounded-[12px] hover:bg-[#1C1E26] transition-colors duration-200 text-left cursor-pointer"
                      >
                        <div className="flex items-center gap-3 min-w-0">
                          <ChannelLogo
                            logoUrl={resolved?.logoUrl}
                            logoPlate={resolved?.logoPlate}
                            name={ch.name}
                            monogram={ch.monogram}
                            size="xs"
                          />
                          <div className="min-w-0">
                            <div className="text-[15px] font-medium text-[#FFFFFF] truncate">
                              {ch.name}
                            </div>
                            <div className="text-[12px] text-[#A7ABBD] truncate">{ch.subtitle}</div>
                          </div>
                        </div>
                        <Play className="w-4 h-4 text-[#A7ABBD] shrink-0" aria-hidden="true" />
                      </button>
                    </li>
                  );
                })}
              </ul>
            </div>
          )}
        </SpotlightCard>
        </SectionReveal>
      </div>
    </div>
  );
}
