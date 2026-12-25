import { Check, CheckCheck, Eye, EyeOff, Film, Play, Plus, Shuffle, ThumbsDown, ThumbsUp, UserRound, Volume2, VolumeX, X } from 'lucide-react';
import { useEffect, useState } from 'react';
import { MediaImage } from '@/src/components/MediaImage';
import { BlurVignetteOverlay } from '@/src/components/ui/blur-vignette';
import { fetchTitleDetails, fetchTitleScenes } from '@/src/lib/api';
import { formatEpisodeLabel, formatKindLabel, formatRuntime, formatTimecode } from '@/src/lib/format';
import type { MediaItem, SceneClip, TitleDetails, WatchProgressEntry } from '@/src/types/media';

interface TitleDetailModalProps {
  item: MediaItem | null;
  onClose: () => void;
  onPlay: (item: MediaItem, season?: number, episode?: number, startTime?: number) => void;
  onWatchTrailer: (item: MediaItem) => void;
  onSelectPerson?: (name: string, role: 'Cast' | 'Director') => void;
  onMarkSeasonWatched?: (item: MediaItem, season: number, episodeCount: number, episodeTitles?: string[]) => void;
  isInWatchlist: boolean;
  onToggleWatchlist: (item: MediaItem) => void;
  feedback?: 'like' | 'dislike' | null;
  onSetFeedback?: (item: MediaItem, value: 'like' | 'dislike' | null) => void;
  latestProgress: WatchProgressEntry | null;
  getEpisodeProgress: (
    kind: MediaItem['kind'],
    id: number,
    season: number,
    episode: number,
  ) => WatchProgressEntry | null;
}

export function TitleDetailModal({
  item,
  onClose,
  onPlay,
  onWatchTrailer,
  onSelectPerson,
  onMarkSeasonWatched,
  isInWatchlist,
  onToggleWatchlist,
  feedback = null,
  onSetFeedback,
  latestProgress,
  getEpisodeProgress,
}: TitleDetailModalProps) {
  const [details, setDetails] = useState<TitleDetails | null>(null);
  const [selectedSeason, setSelectedSeason] = useState(1);
  const [loading, setLoading] = useState(false);

  // Random scene preview state
  const [scenes, setScenes] = useState<SceneClip[]>([]);
  const [sceneIndex, setSceneIndex] = useState(0);
  const [sceneStartSec, setSceneStartSec] = useState(0);
  const [sceneMuted, setSceneMuted] = useState(true);
  const [sceneEnabled, setSceneEnabled] = useState(true);
  const [sceneLoaded, setSceneLoaded] = useState(false);

  useEffect(() => {
    if (!item) return;
    setSelectedSeason(latestProgress?.season ?? 1);
  }, [item, latestProgress?.season]);

  // Fetch real scenes/clips for this exact movie/show and pick one at random
  useEffect(() => {
    if (!item) {
      setScenes([]);
      setSceneLoaded(false);
      return;
    }
    let active = true;
    setScenes([]);
    setSceneLoaded(false);
    setSceneEnabled(true);
    setSceneMuted(true);

    fetchTitleScenes(item)
      .then((list) => {
        if (!active || list.length === 0) return;
        const startIdx = Math.floor(Math.random() * list.length);
        const picked = list[startIdx];
        const offset =
          picked.kind === 'clip'
            ? Math.floor(Math.random() * 20) + 5
            : Math.floor(Math.random() * 35) + 18;
        setScenes(list);
        setSceneIndex(startIdx);
        setSceneStartSec(offset);
      })
      .catch(() => {
        // Silently keep static hero image if no scenes are available
      });

    return () => {
      active = false;
    };
  }, [item]);

  const activeScene = scenes[sceneIndex] ?? null;

  const handleNextScene = () => {
    if (scenes.length === 0) return;
    setSceneLoaded(false);
    setSceneEnabled(true);
    if (scenes.length > 1) {
      const nextIdx = (sceneIndex + 1) % scenes.length;
      const next = scenes[nextIdx];
      setSceneIndex(nextIdx);
      setSceneStartSec(
        next.kind === 'clip'
          ? Math.floor(Math.random() * 25) + 5
          : Math.floor(Math.random() * 40) + 15,
      );
    } else {
      // Jump to a fresh random timestamp in the same clip
      const nextStart = ((sceneStartSec + 28) % 90) + 10;
      setSceneStartSec(nextStart);
    }
  };

  useEffect(() => {
    if (!item) {
      setDetails(null);
      return;
    }
    let active = true;
    setLoading(true);
    fetchTitleDetails(item.kind, item.id, item.kind === 'tv' ? selectedSeason : 1)
      .then((res) => {
        if (!active) return;
        if (res) setDetails(res);
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [item, selectedSeason]);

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

  const canResume = Boolean(
    latestProgress && !latestProgress.completed && latestProgress.position >= 10,
  );
  const genres = details?.genres?.length ? details.genres : item.genres;
  const rating = details?.rating ?? item.rating;
  const runtime = formatRuntime(details?.runtime ?? item.runtime);
  const synopsis = details?.overview || item.synopsis;
  const enrichedItem: MediaItem = {
    ...item,
    posterUrl: item.posterUrl ?? details?.posterUrl ?? null,
    backdropUrl: item.backdropUrl ?? details?.backdropUrl ?? null,
  };

  return (
    <div
      className="kino-backdrop-in fixed inset-0 z-50 bg-black/85 backdrop-blur-2xl flex items-center justify-center p-4 md:p-6 overflow-y-auto"
      onClick={onClose}
      role="dialog"
      aria-modal="true"
      aria-label={item.title}
    >
      <div
        className="kino-modal-in kino-panel relative w-full max-w-4xl max-h-[90vh] overflow-y-auto rounded-[20px] shadow-[0_36px_100px_-14px_rgba(0,0,0,0.96)]"
        onClick={(e) => e.stopPropagation()}
      >
        <button
          type="button"
          onClick={onClose}
          aria-label="Close details"
          className="kino-btn-glass absolute top-4 right-4 z-30 w-11 h-11 rounded-full flex items-center justify-center cursor-pointer"
        >
          <X className="w-5 h-5" aria-hidden="true" />
        </button>

        {/* Hero banner with autoplaying random scene preview */}
        <div
          className="relative aspect-[16/9] sm:aspect-[16/8] w-full overflow-hidden bg-[#000000]"
          style={
            {
              '--radius': '0px',
              '--inset': '0px',
              '--transition-length': '56px',
              '--blur': '10px',
            } as React.CSSProperties
          }
        >
          <MediaImage item={enrichedItem} variant="backdrop" className="w-full h-full" />
          <BlurVignetteOverlay className="opacity-45" />

          {activeScene && sceneEnabled && (
            <div
              className={`absolute inset-0 overflow-hidden pointer-events-none transition-opacity duration-300 ${
                sceneLoaded ? 'opacity-100' : 'opacity-0'
              }`}
              aria-hidden="true"
            >
              <iframe
                key={`${activeScene.videoId}-${sceneStartSec}-${sceneMuted ? 'm' : 'u'}`}
                src={`https://www.youtube-nocookie.com/embed/${activeScene.videoId}?autoplay=1&mute=${sceneMuted ? 1 : 0}&controls=0&modestbranding=1&rel=0&playsinline=1&iv_load_policy=3&loop=1&playlist=${activeScene.videoId}&start=${sceneStartSec}`}
                title={`${item.title} — ${activeScene.title}`}
                allow="autoplay; encrypted-media; picture-in-picture"
                referrerPolicy="strict-origin-when-cross-origin"
                onLoad={() => setSceneLoaded(true)}
                className="w-full h-full scale-[1.28] origin-center border-0"
              />
            </div>
          )}

          <div
            aria-hidden="true"
            className="absolute inset-0 bg-gradient-to-t from-[#121317] via-[#121317]/40 to-black/25 pointer-events-none"
          />

          {/* Floating scene preview controls (top-left) */}
          {activeScene && (
            <div className="absolute top-4 left-4 z-30 flex items-center gap-2 max-w-[calc(100%-5rem)]">
              <button
                type="button"
                onClick={handleNextScene}
                title="Play another random scene"
                className="kino-btn-glass min-h-[40px] inline-flex items-center gap-1.5 px-3.5 rounded-full text-[12px] font-medium cursor-pointer shrink-0"
              >
                <Shuffle className="w-3.5 h-3.5 text-[#7C5CFF]" aria-hidden="true" />
                <span>Next Scene</span>
              </button>

              <button
                type="button"
                onClick={() => setSceneMuted((m) => !m)}
                aria-label={sceneMuted ? 'Unmute scene preview' : 'Mute scene preview'}
                title={sceneMuted ? 'Unmute' : 'Mute'}
                className="kino-btn-glass w-10 h-10 rounded-full flex items-center justify-center cursor-pointer shrink-0"
              >
                {sceneMuted ? (
                  <VolumeX className="w-4 h-4" aria-hidden="true" />
                ) : (
                  <Volume2 className="w-4 h-4 text-[#7C5CFF]" aria-hidden="true" />
                )}
              </button>

              <button
                type="button"
                onClick={() => setSceneEnabled((v) => !v)}
                aria-label={sceneEnabled ? 'Show still backdrop' : 'Play scene preview'}
                title={sceneEnabled ? 'Show backdrop' : 'Play scene preview'}
                className="kino-btn-glass w-10 h-10 rounded-full flex items-center justify-center cursor-pointer shrink-0"
              >
                {sceneEnabled ? (
                  <EyeOff className="w-4 h-4" aria-hidden="true" />
                ) : (
                  <Eye className="w-4 h-4 text-[#7C5CFF]" aria-hidden="true" />
                )}
              </button>

              <span className="hidden md:inline-block px-3 py-1.5 rounded-full bg-black/60 border border-white/10 backdrop-blur-md text-[12px] text-[#A7ABBD] truncate">
                {sceneEnabled ? activeScene.title : 'Preview paused'}
              </span>
            </div>
          )}

          <div className="absolute inset-x-4 md:inset-x-6 bottom-5 md:bottom-6 z-20 space-y-3">
            <div className="space-y-1.5">
              <div className="flex flex-wrap items-center gap-2 text-[12px] text-[#A7ABBD] tabular-nums">
                <span>{formatKindLabel(item.kind)}</span>
                {item.year && (
                  <>
                    <span aria-hidden="true">·</span>
                    <span>{item.year}</span>
                  </>
                )}
                {runtime && (
                  <>
                    <span aria-hidden="true">·</span>
                    <span>{runtime}</span>
                  </>
                )}
                {rating && (
                  <>
                    <span aria-hidden="true">·</span>
                    <span>{rating.toFixed(1)} rating</span>
                  </>
                )}
              </div>
              <h2 className="kino-hero-title text-[28px] sm:text-[38px] text-balance">
                {item.title}
              </h2>
            </div>

            <div className="flex flex-wrap items-center gap-2.5">
              <button
                type="button"
                onClick={() => {
                  if (canResume && latestProgress) {
                    onPlay(
                      enrichedItem,
                      latestProgress.season,
                      latestProgress.episode,
                      latestProgress.position,
                    );
                  } else {
                    onPlay(enrichedItem, 1, 1, 0);
                  }
                }}
                className="kino-btn-primary min-h-[44px] flex items-center gap-2 px-6 rounded-full text-[15px] font-semibold whitespace-nowrap shrink-0 cursor-pointer"
              >
                <Play className="w-4 h-4 fill-current" aria-hidden="true" />
                <span>
                  {canResume && latestProgress
                    ? `Resume ${
                        item.kind === 'movie'
                          ? formatTimecode(latestProgress.position)
                          : formatEpisodeLabel(
                              item.kind,
                              latestProgress.season,
                              latestProgress.episode,
                            )
                      }`
                    : 'Watch Now'}
                </span>
              </button>

              <button
                type="button"
                onClick={() => onWatchTrailer(enrichedItem)}
                className="kino-btn-glass min-h-[44px] flex items-center gap-2 px-5 rounded-full text-[15px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
              >
                <Film className="w-4 h-4" aria-hidden="true" />
                <span>Trailer</span>
              </button>

              <button
                type="button"
                onClick={() => onToggleWatchlist(enrichedItem)}
                className="kino-btn-glass min-h-[44px] flex items-center gap-2 px-5 rounded-full text-[15px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
              >
                {isInWatchlist ? (
                  <Check className="w-4 h-4" aria-hidden="true" />
                ) : (
                  <Plus className="w-4 h-4" aria-hidden="true" />
                )}
                <span>{isInWatchlist ? 'In My List' : 'My List'}</span>
              </button>

              {onSetFeedback && (
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => onSetFeedback(enrichedItem, feedback === 'like' ? null : 'like')}
                    aria-label="More like this"
                    title="More like this"
                    className={`w-11 h-11 rounded-full flex items-center justify-center transition-all duration-200 active:scale-[0.97] cursor-pointer ${
                      feedback === 'like'
                        ? 'bg-[#FFFFFF] text-[#000000]'
                        : 'kino-btn-glass text-[#FFFFFF]'
                    }`}
                  >
                    <ThumbsUp className="w-4 h-4" aria-hidden="true" />
                  </button>
                  <button
                    type="button"
                    onClick={() => onSetFeedback(enrichedItem, feedback === 'dislike' ? null : 'dislike')}
                    aria-label="Not for me"
                    title="Not for me"
                    className={`w-11 h-11 rounded-full flex items-center justify-center transition-all duration-200 active:scale-[0.97] cursor-pointer ${
                      feedback === 'dislike'
                        ? 'bg-[#7C5CFF] text-[#FFFFFF]'
                        : 'kino-btn-glass text-[#FFFFFF]'
                    }`}
                  >
                    <ThumbsDown className="w-4 h-4" aria-hidden="true" />
                  </button>
                </div>
              )}
            </div>
          </div>
        </div>

        {/* Body */}
        <div className="p-4 md:p-6 space-y-6">
          <div className="space-y-3">
            <p className="text-[15px] text-[#FFFFFF]/90 leading-relaxed max-w-3xl">
              {synopsis || 'Available to stream instantly.'}
            </p>
            <div className="flex flex-wrap items-center gap-2 text-[12px] text-[#A7ABBD]">
              {genres.length > 0 && <span>{genres.join(' · ')}</span>}
              {genres.length > 0 && <span aria-hidden="true">·</span>}
              <span className="tabular-nums">
                {item.kind === 'anime' ? `AniList ${item.id}` : `TMDB ${item.id}`}
              </span>
            </div>
          </div>

          {/* Clickable Director & Cast */}
          {((details?.directors && details.directors.length > 0) || (details?.cast && details.cast.length > 0)) && (
            <div className="space-y-3 pt-1">
              {details.directors && details.directors.length > 0 && (
                <div className="flex flex-wrap items-center gap-2">
                  <span className="text-[12px] font-medium text-[#A7ABBD] mr-1">
                    {item.kind === 'tv' ? 'Creator:' : 'Director:'}
                  </span>
                  {details.directors.map((name) => (
                    <button
                      key={name}
                      type="button"
                      onClick={() => onSelectPerson?.(name, 'Director')}
                      className="kino-btn-glass min-h-[36px] inline-flex items-center gap-1.5 px-3.5 rounded-full text-[13px] font-medium text-[#FFFFFF] cursor-pointer"
                    >
                      <UserRound className="w-3.5 h-3.5 text-[#A7ABBD]" aria-hidden="true" />
                      <span>{name}</span>
                    </button>
                  ))}
                </div>
              )}

              {details.cast && details.cast.length > 0 && (
                <div className="flex flex-wrap items-center gap-2">
                  <span className="text-[12px] font-medium text-[#A7ABBD] mr-1">Cast:</span>
                  {details.cast.map((name) => (
                    <button
                      key={name}
                      type="button"
                      onClick={() => onSelectPerson?.(name, 'Cast')}
                      className="kino-btn-glass min-h-[36px] px-3.5 rounded-full text-[13px] text-[#A7ABBD] hover:text-[#FFFFFF] cursor-pointer"
                    >
                      {name}
                    </button>
                  ))}
                </div>
              )}
            </div>
          )}

          {item.kind !== 'movie' && (() => {
            const seasonNumber = item.kind === 'tv' ? selectedSeason : 1;
            const episodeList =
              details?.episodes ??
              Array.from({ length: item.episodeCount ?? 10 }, (_, idx) => ({
                number: idx + 1,
                title: `Episode ${idx + 1}`,
                overview: null,
                stillUrl: null,
                runtime: null,
              }));
            const watchedCount = episodeList.filter((ep) =>
              Boolean(getEpisodeProgress(item.kind, item.id, seasonNumber, ep.number)?.completed),
            ).length;
            const seasonRatio = episodeList.length > 0 ? watchedCount / episodeList.length : 0;
            const allWatched = episodeList.length > 0 && watchedCount === episodeList.length;

            return (
            <div className="space-y-4">
              <div className="space-y-3 border-b border-white/10 pb-3.5">
                <div className="flex flex-wrap items-center justify-between gap-3">
                  <div className="flex flex-wrap items-center gap-3">
                    <h3 className="kino-section-title">Episodes</h3>
                    <span className="text-[12px] text-[#A7ABBD] tabular-nums">
                      {watchedCount}/{episodeList.length} watched
                    </span>
                  </div>

                  <div className="flex flex-wrap items-center gap-2">
                    {onMarkSeasonWatched && episodeList.length > 0 && (
                      <button
                        type="button"
                        onClick={() =>
                          onMarkSeasonWatched(
                            enrichedItem,
                            seasonNumber,
                            episodeList.length,
                            episodeList.map((e) => e.title),
                          )
                        }
                        className={`min-h-[38px] inline-flex items-center gap-1.5 px-3.5 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 transition-colors cursor-pointer ${
                          allWatched
                            ? 'bg-[#7C5CFF]/25 text-[#FFFFFF] border border-[#7C5CFF]/50'
                            : 'kino-btn-glass text-[#FFFFFF]'
                        }`}
                      >
                        <CheckCheck className="w-3.5 h-3.5" aria-hidden="true" />
                        <span>{allWatched ? 'Season Watched' : 'Mark Season Watched'}</span>
                      </button>
                    )}

                    {item.kind === 'tv' && details?.seasons && details.seasons.length > 1 && (
                      <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar">
                        {details.seasons.map((s) => (
                          <button
                            key={s.season}
                            type="button"
                            onClick={() => setSelectedSeason(s.season)}
                            className={`min-h-[36px] px-3.5 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 transition-all duration-200 cursor-pointer ${
                              selectedSeason === s.season
                                ? 'bg-[#FFFFFF] text-[#000000] font-semibold'
                                : 'text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10'
                            }`}
                          >
                            Season {s.season}
                          </button>
                        ))}
                      </div>
                    )}
                  </div>
                </div>

                {/* Season Progress Bar */}
                <div className="kino-progress-track">
                  <div
                    className="kino-progress-fill transition-transform duration-300"
                    style={{ transform: `scaleX(${seasonRatio})` }}
                  />
                </div>
              </div>

              {loading && (!details?.episodes || details.episodes.length === 0) ? (
                <div className="space-y-3">
                  {Array.from({ length: 4 }).map((_, i) => (
                    <div key={i} className="h-16 rounded-[12px] kino-shimmer" />
                  ))}
                </div>
              ) : (
                <div className="divide-y divide-white/10 max-h-[380px] overflow-y-auto pr-1">
                  {episodeList.map((ep) => {
                    const epProg = getEpisodeProgress(
                      item.kind,
                      item.id,
                      item.kind === 'tv' ? selectedSeason : 1,
                      ep.number,
                    );
                    const ratio = epProg?.completed
                      ? 1
                      : epProg && epProg.duration > 0
                        ? Math.min(1, epProg.position / epProg.duration)
                        : 0;

                    return (
                      <button
                        key={ep.number}
                        type="button"
                        onClick={() =>
                          onPlay(
                            enrichedItem,
                            item.kind === 'tv' ? selectedSeason : 1,
                            ep.number,
                            epProg && !epProg.completed ? epProg.position : 0,
                          )
                        }
                        className="w-full py-3 px-2 flex items-center justify-between gap-3 md:gap-4 hover:bg-[#1C1E26] rounded-[12px] transition-all duration-200 active:scale-[0.98] text-left cursor-pointer group"
                      >
                        <div className="flex items-center gap-3 min-w-0 flex-1">
                          {ep.stillUrl ? (
                            <div className="relative w-24 sm:w-28 aspect-video rounded-[8px] overflow-hidden bg-[#1C1E26] shrink-0 border border-white/10">
                              <img
                                src={ep.stillUrl}
                                alt={ep.title}
                                loading="lazy"
                                referrerPolicy="no-referrer"
                                className="w-full h-full object-cover"
                              />
                              {ratio > 0 && (
                                <div className="absolute inset-x-0 bottom-0 h-[3px] bg-white/20">
                                  <div
                                    className="h-full w-full bg-[#E50914] origin-left"
                                    style={{ transform: `scaleX(${ratio})` }}
                                  />
                                </div>
                              )}
                            </div>
                          ) : (
                            <span className="text-[13px] font-semibold text-[#A7ABBD] w-7 shrink-0 tabular-nums">
                              {String(ep.number).padStart(2, '0')}
                            </span>
                          )}
                          <div className="min-w-0 flex-1 space-y-1">
                            <p className="text-[15px] font-medium text-[#FFFFFF] truncate">
                              {ep.stillUrl ? `${ep.number}. ${ep.title}` : ep.title}
                            </p>
                            {ep.overview && (
                              <p className="text-[12px] text-[#A7ABBD] line-clamp-1">{ep.overview}</p>
                            )}
                            {!ep.stillUrl && ratio > 0 && (
                              <div className="kino-progress-track max-w-[140px] mt-1">
                                <div
                                  className="kino-progress-fill"
                                  style={{ transform: `scaleX(${ratio})` }}
                                />
                              </div>
                            )}
                          </div>
                        </div>
                        <div className="flex items-center gap-3 shrink-0">
                          {ep.runtime && (
                            <span className="text-[12px] text-[#A7ABBD] tabular-nums">
                              {ep.runtime}m
                            </span>
                          )}
                          <span className="w-10 h-10 rounded-full bg-white/10 group-hover:bg-[#FFFFFF] group-hover:text-[#000000] flex items-center justify-center transition-colors duration-200">
                            <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                          </span>
                        </div>
                      </button>
                    );
                  })}
                </div>
              )}
            </div>
            );
          })()}
        </div>
      </div>
    </div>
  );
}
