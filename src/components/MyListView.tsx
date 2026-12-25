import { BarChart3, Check, Cloud, Copy, Download, ExternalLink, LogOut, Play, Trash2 } from 'lucide-react';
import { useEffect, useState } from 'react';
import { EpisodeCalendarSection } from '@/src/components/EpisodeCalendarSection';
import { MediaImage } from '@/src/components/MediaImage';
import { AnimatedTabs } from '@/src/components/ui/animated-tabs';
import { SectionReveal } from '@/src/components/ui/section-reveal';
import { ANTHRA_ACCENTS, normalizeHexColor } from '@/src/lib/anthra';
import { formatEpisodeLabel, formatKindLabel, formatTimecode } from '@/src/lib/format';
import type {
  MediaItem,
  MediaKind,
  PlayerPreferences,
  ProfileId,
  WatchProgressEntry,
} from '@/src/types/media';

interface MyListViewProps {
  watchlist: MediaItem[];
  continueWatching: WatchProgressEntry[];
  preferences: PlayerPreferences;
  onUpdatePreferences: (patch: Partial<PlayerPreferences>) => void;
  onSelect: (item: MediaItem) => void;
  onPlay: (item: MediaItem, season?: number, episode?: number, startTime?: number) => void;
  onToggleWatchlist: (item: MediaItem) => void;
  onRemoveProgress: (key: string) => void;
  onClearAllProgress: () => void;
  cloudUserEmail?: string | null;
  cloudUserName?: string | null;
  syncError?: string | null;
  onSignInCloud?: () => void;
  onSignOutCloud?: () => void;
  getProfileStats?: (profileId: ProfileId) => { historyCount: number; likedCount: number; watchlistCount: number };
  onOpenTasteStats?: () => void;
}

const UBLOCK_FILTERS_KEY = 'kino.ublock.filters.v1';
const DEFAULT_UBLOCK_FILTERS = `! IkBetaalJustNiksNET custom uBlock Origin rules (Firefox 128+)
! Paste into uBlock Origin -> Dashboard -> My filters
||urlmidi.com$domain=urlmidi.com,doc,replace=/<iframe .*src="(.+?)".*<\\/iframe>/<meta http-equiv="refresh" content="0; url=\\$1">/`;

export function MyListView({
  watchlist,
  continueWatching,
  preferences,
  onUpdatePreferences,
  onSelect,
  onPlay,
  onToggleWatchlist,
  onRemoveProgress,
  onClearAllProgress,
  cloudUserEmail,
  cloudUserName,
  syncError,
  onSignInCloud,
  onSignOutCloud,
  getProfileStats: _getProfileStats,
  onOpenTasteStats,
}: MyListViewProps) {
  const [filter, setFilter] = useState<'all' | MediaKind>('all');
  const [hexDraft, setHexDraft] = useState(preferences.accentHex);
  const [ublockText, setUblockText] = useState<string>(() => {
    try {
      const saved = window.localStorage.getItem(UBLOCK_FILTERS_KEY);
      return saved !== null ? saved : DEFAULT_UBLOCK_FILTERS;
    } catch {
      return DEFAULT_UBLOCK_FILTERS;
    }
  });
  const [copiedFilters, setCopiedFilters] = useState(false);

  useEffect(() => {
    try {
      window.localStorage.setItem(UBLOCK_FILTERS_KEY, ublockText);
    } catch {
      // Ignore storage errors
    }
  }, [ublockText]);

  const handleCopyFilters = async () => {
    try {
      await navigator.clipboard.writeText(ublockText);
      setCopiedFilters(true);
      window.setTimeout(() => setCopiedFilters(false), 1800);
    } catch {
      // Clipboard unavailable in restricted contexts
    }
  };

  const handleDownloadFilters = () => {
    const blob = new Blob([ublockText], { type: 'text/plain;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'kino-ublock-filters.txt';
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  };

  const filteredList = watchlist.filter(
    (item) => filter === 'all' || item.kind === filter,
  );

  return (
    <div className="max-w-[1440px] mx-auto px-4 md:px-10 pt-[calc(var(--kino-topbar-h,64px)+env(safe-area-inset-top,0px)+1.5rem)] pb-[calc(96px+env(safe-area-inset-bottom,0px))] md:pb-20 space-y-12">
      {/* Header */}
      <SectionReveal immediate>
      <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-4 border-b border-white/10 pb-6">
        <div className="space-y-1">
          <h1 className="kino-page-title text-[#FFFFFF]">
            My List
          </h1>
          <p className="kino-body text-[#A7ABBD] tabular-nums">
            {watchlist.length} saved · {continueWatching.length} in watch history
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-3 self-start sm:self-end">
          {onOpenTasteStats && (
            <button
              type="button"
              onClick={onOpenTasteStats}
              className="kino-btn-glass min-h-[44px] inline-flex items-center gap-2 px-4 py-2 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 cursor-pointer active:scale-[0.97] transition-all duration-200"
            >
              <BarChart3 className="w-4 h-4" aria-hidden="true" />
              <span>Taste Stats</span>
            </button>
          )}
          <AnimatedTabs
            layoutId="mylist-kind-tab"
            ariaLabel="Filter saved titles"
            value={filter}
            onChange={setFilter}
            tabs={[
              { id: 'all', label: 'All' },
              { id: 'movie', label: 'Movies' },
              { id: 'tv', label: 'Shows' },
              { id: 'anime', label: 'Anime' },
            ]}
          />
        </div>
      </div>
      </SectionReveal>

      {/* Saved titles grid */}
      <section className="space-y-5">
        {filteredList.length === 0 ? (
          <div className="kino-panel py-16 px-4 rounded-[20px] bg-[#121317] border border-white/10 text-center space-y-2">
            <p className="text-[18px] font-semibold text-[#FFFFFF]">Nothing saved yet</p>
            <p className="text-[15px] text-[#A7ABBD]">
              Add movies, shows, or anime to keep them ready right here.
            </p>
          </div>
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-4 md:gap-5">
            {filteredList.map((item) => (
              <article key={`${item.kind}-${item.id}`} className="group space-y-2.5">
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
                  className="kino-tile relative aspect-[2/3] rounded-[12px] overflow-hidden bg-[#121317] border border-white/10 cursor-pointer transition-all duration-200 group-hover:scale-[1.02] active:scale-[0.97]"
                >
                  <MediaImage item={item} variant="poster" className="w-full h-full" />
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      onPlay(item, 1, 1, 0);
                    }}
                    aria-label={`Play ${item.title}`}
                    className="absolute right-3 bottom-3 w-11 h-11 rounded-full bg-[#FFFFFF] text-[#000000] flex items-center justify-center opacity-0 group-hover:opacity-100 transition-all duration-200 active:scale-[0.97] cursor-pointer shadow-lg"
                  >
                    <Play className="w-4 h-4 fill-current ml-0.5" aria-hidden="true" />
                  </button>
                </div>

                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <h3 className="text-[15px] font-medium text-[#FFFFFF] truncate">{item.title}</h3>
                    <p className="text-[12px] text-[#A7ABBD]">
                      {formatKindLabel(item.kind)} · {item.year}
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={() => onToggleWatchlist(item)}
                    aria-label={`Remove ${item.title} from My List`}
                    className="w-9 h-9 -mr-1.5 -mt-1 rounded-full flex items-center justify-center text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/[0.08] transition-colors shrink-0 cursor-pointer"
                  >
                    <Trash2 className="w-4 h-4" aria-hidden="true" />
                  </button>
                </div>
              </article>
            ))}
          </div>
        )}
      </section>

      {/* Upcoming Episode Air-Date Calendar */}
      <EpisodeCalendarSection
        watchlist={watchlist}
        continueWatching={continueWatching}
        onPlay={onPlay}
      />

      {/* Watch history */}
      {continueWatching.length > 0 && (
        <section className="space-y-5">
          <div className="flex items-center justify-between gap-4">
            <h2 className="kino-section-title text-[#FFFFFF]">
              Watch History
            </h2>
            <button
              type="button"
              onClick={onClearAllProgress}
              className="min-h-[44px] px-3 text-[12px] font-medium text-[#A7ABBD] hover:text-[#FFFFFF] transition-colors cursor-pointer"
            >
              Clear History
            </button>
          </div>

          <div className="divide-y divide-white/10 border-y border-white/10">
            {continueWatching.map((entry) => {
              const item: MediaItem = {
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
              const pct =
                entry.completed
                  ? 100
                  : entry.duration > 0
                    ? Math.min(100, Math.max(4, Math.round((entry.position / entry.duration) * 100)))
                    : 0;
              return (
                <div
                  key={entry.key}
                  className="py-4 flex items-center justify-between gap-4"
                >
                  <button
                    type="button"
                    onClick={() =>
                      onPlay(
                        item,
                        entry.season,
                        entry.episode,
                        entry.completed ? 0 : entry.position,
                      )
                    }
                    className="flex items-center gap-4 min-w-0 flex-1 text-left cursor-pointer group active:scale-[0.99] transition-transform duration-200"
                  >
                    <div className="relative w-28 aspect-video rounded-[12px] overflow-hidden bg-[#121317] border border-white/10 shrink-0">
                      <MediaImage item={item} variant="backdrop" className="w-full h-full" />
                      {pct > 0 && (
                        <div className="kino-progress-track absolute bottom-0 inset-x-0">
                          <div className="kino-progress-fill" style={{ width: `${pct}%` }} />
                        </div>
                      )}
                    </div>
                    <div className="min-w-0 space-y-0.5">
                      <p className="text-[15px] font-medium text-[#FFFFFF] truncate group-hover:underline">
                        {entry.title}
                      </p>
                      <p className="text-[12px] text-[#A7ABBD] truncate">
                        {formatKindLabel(entry.kind)} ·{' '}
                        {formatEpisodeLabel(entry.kind, entry.season, entry.episode)} ·{' '}
                        {entry.completed ? 'Completed' : formatTimecode(entry.position)}
                      </p>
                    </div>
                  </button>

                  <div className="flex items-center gap-2 shrink-0">
                    <button
                      type="button"
                      onClick={() =>
                        onPlay(
                          item,
                          entry.season,
                          entry.episode,
                          entry.completed ? 0 : entry.position,
                        )
                      }
                      className="kino-btn-glass min-h-[44px] px-4 py-1.5 rounded-full text-[12px] font-medium text-[#FFFFFF] cursor-pointer active:scale-[0.97] transition-all duration-200"
                    >
                      {entry.completed ? 'Replay' : 'Resume'}
                    </button>
                    <button
                      type="button"
                      onClick={() => onRemoveProgress(entry.key)}
                      aria-label={`Remove ${entry.title} from history`}
                      className="w-11 h-11 rounded-full flex items-center justify-center text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/[0.08] transition-colors cursor-pointer"
                    >
                      <Trash2 className="w-4 h-4" aria-hidden="true" />
                    </button>
                  </div>
                </div>
              );
            })}
          </div>
        </section>
      )}

      {/* Cloud Sync across devices */}
      {(onSignInCloud || onSignOutCloud) && (
        <section className="space-y-4 max-w-2xl">
          <div className="space-y-1">
            <h2 className="kino-section-title text-[#FFFFFF]">
              Cross-Device Sync
            </h2>
            <p className="text-[15px] text-[#A7ABBD]">
              Keep all five household profiles, watchlists, watch history, reminders, and likes synced between web and Mac Electron.
            </p>
          </div>
          <div className="p-5 rounded-[20px] bg-[#121317] border border-white/10 flex flex-col sm:flex-row sm:items-center justify-between gap-4">
            <div className="flex items-center gap-3 min-w-0">
              <div className="w-11 h-11 rounded-full bg-[#1C1E26] border border-white/10 flex items-center justify-center shrink-0 text-[#FFFFFF]">
                <Cloud className="w-5 h-5" aria-hidden="true" />
              </div>
              <div className="min-w-0">
                <p className="text-[15px] font-medium text-[#FFFFFF] truncate">
                  {cloudUserEmail ? (cloudUserName || cloudUserEmail) : 'Local only on this device'}
                </p>
                <p className="text-[12px] text-[#A7ABBD] truncate">
                  {cloudUserEmail
                    ? `Signed in as ${cloudUserEmail} · Syncing automatically`
                    : 'Sign in with Google to back up and sync all profiles'}
                </p>
                {syncError && (
                  <p className="text-[12px] text-red-300 mt-1">{syncError}</p>
                )}
              </div>
            </div>
            {cloudUserEmail ? (
              <button
                type="button"
                onClick={onSignOutCloud}
                className="kino-btn-glass min-h-[44px] inline-flex items-center gap-2 px-5 py-2 rounded-full text-[12px] font-medium text-[#FFFFFF] whitespace-nowrap shrink-0 cursor-pointer self-start sm:self-center active:scale-[0.97] transition-all duration-200"
              >
                <LogOut className="w-4 h-4" aria-hidden="true" />
                <span>Sign Out</span>
              </button>
            ) : (
              <button
                type="button"
                onClick={onSignInCloud}
                className="kino-btn-primary min-h-[44px] inline-flex items-center gap-2 px-5 py-2 rounded-full text-[12px] font-semibold whitespace-nowrap shrink-0 cursor-pointer self-start sm:self-center active:scale-[0.97] transition-all duration-200"
              >
                <Cloud className="w-4 h-4" aria-hidden="true" />
                <span>Sign in with Google</span>
              </button>
            )}
          </div>
        </section>
      )}

      {/* Player preferences */}
      <section className="space-y-4 max-w-2xl">
        <div className="space-y-1">
          <h2 className="kino-section-title text-[#FFFFFF]">
            Playback Preferences
          </h2>
          <p className="text-[15px] text-[#A7ABBD]">
            Applied automatically whenever you open a title in the player.
          </p>
        </div>

        <div className="p-6 rounded-[20px] bg-[#121317] border border-white/10 space-y-6">
          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
            <div>
              <p className="text-[15px] font-medium text-[#FFFFFF]">Progress bar color</p>
              <p className="text-[12px] text-[#A7ABBD]">Matches the Anthra player accent.</p>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              {ANTHRA_ACCENTS.map((preset) => {
                const active = preferences.accentHex === preset.hex;
                return (
                  <button
                    key={preset.hex}
                    type="button"
                    title={preset.name}
                    aria-label={preset.name}
                    onClick={() => {
                      setHexDraft(preset.hex);
                      onUpdatePreferences({ accentHex: preset.hex });
                    }}
                    className={`w-7 h-7 rounded-full cursor-pointer transition-transform duration-200 ${
                      active ? 'ring-2 ring-white ring-offset-2 ring-offset-[#121317] scale-110' : 'opacity-80 hover:opacity-100'
                    }`}
                    style={{ backgroundColor: `#${preset.hex}` }}
                  />
                );
              })}
              <input
                type="text"
                value={hexDraft}
                onChange={(e) => {
                  setHexDraft(e.target.value);
                  const valid = normalizeHexColor(e.target.value);
                  if (valid) onUpdatePreferences({ accentHex: valid });
                }}
                aria-label="Custom hex color"
                className="kino-input w-24 ml-1 min-h-[40px] px-3 py-1 rounded-[12px] text-[12px] font-mono text-[#FFFFFF]"
              />
            </div>
          </div>

          <div className="h-px bg-white/10" aria-hidden="true" />

          <label className="flex items-center justify-between gap-4 cursor-pointer min-h-[44px]">
            <div>
              <p className="text-[15px] font-medium text-[#FFFFFF]">Autoplay on launch</p>
              <p className="text-[12px] text-[#A7ABBD]">
                Starts playback immediately when opening a film or episode.
              </p>
            </div>
            <input
              type="checkbox"
              checked={preferences.autoplay}
              onChange={(e) => onUpdatePreferences({ autoplay: e.target.checked })}
              className="w-5 h-5 accent-[#7C5CFF] cursor-pointer shrink-0"
            />
          </label>

          <div className="h-px bg-white/10" aria-hidden="true" />

          <label className="flex items-center justify-between gap-4 cursor-pointer min-h-[44px]">
            <div>
              <p className="text-[15px] font-medium text-[#FFFFFF]">Resume where you left off</p>
              <p className="text-[12px] text-[#A7ABBD]">
                Restores your last saved timestamp automatically.
              </p>
            </div>
            <input
              type="checkbox"
              checked={preferences.resumeFromSaved}
              onChange={(e) => onUpdatePreferences({ resumeFromSaved: e.target.checked })}
              className="w-5 h-5 accent-[#7C5CFF] cursor-pointer shrink-0"
            />
          </label>

          <div className="h-px bg-white/10" aria-hidden="true" />

          <label className="flex items-center justify-between gap-4 cursor-pointer min-h-[44px]">
            <div>
              <p className="text-[15px] font-medium text-[#FFFFFF]">Auto-switch TV reminders</p>
              <p className="text-[12px] text-[#A7ABBD]">
                Automatically switches to the live channel after a 10-second countdown when a TV Gids reminder starts.
              </p>
            </div>
            <input
              type="checkbox"
              checked={preferences.autoSwitchReminders}
              onChange={(e) => onUpdatePreferences({ autoSwitchReminders: e.target.checked })}
              className="w-5 h-5 accent-[#7C5CFF] cursor-pointer shrink-0"
            />
          </label>
        </div>
      </section>

      {/* Ad & Popup Protection */}
      <section className="space-y-4 max-w-2xl">
        <div className="space-y-1">
          <h2 className="kino-section-title text-[#FFFFFF]">
            Ad &amp; Popup Protection
          </h2>
          <p className="text-[15px] text-[#A7ABBD]">
            IkBetaalJustNiksNET itself contains zero ads or trackers. For full network-level ad blocking inside third-party video players, install uBlock Origin directly in your browser.
          </p>
        </div>

        <div className="p-6 rounded-[20px] bg-[#121317] border border-white/10 space-y-6">
          <div className="flex items-start justify-between gap-4">
            <div className="space-y-1">
              <p className="text-[15px] font-medium text-[#FFFFFF]">Ad-tab &amp; popup blocking</p>
              <p className="text-[12px] text-[#A7ABBD] leading-relaxed">
                Inside the Kino iOS &amp; Desktop apps, players load unsandboxed so anti-sandbox checks never block playback, while external ad popups are silently dropped in the background. In regular browsers, use the player&apos;s <strong className="text-[#FFFFFF]">No sandbox / Sandbox ON</strong> toggle or a content blocker like AdGuard / uBlock Origin.
              </p>
            </div>
            <span className="inline-flex items-center px-3 py-1 rounded-full bg-emerald-500/15 border border-emerald-400/35 text-emerald-200 text-[12px] font-semibold whitespace-nowrap shrink-0 mt-0.5">
              Smart shield
            </span>
          </div>

          <div className="h-px bg-white/10" aria-hidden="true" />

          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
            <div className="space-y-1">
              <p className="text-[15px] font-medium text-[#FFFFFF]">uBlock Origin 1.78.0</p>
              <p className="text-[12px] text-[#A7ABBD] leading-relaxed">
                Websites cannot bundle browser extensions or inspect cross-origin player traffic. Install v1.78.0 in Firefox 128+ or Chromium 119+ to filter ads inside the stream player itself.
              </p>
            </div>
            <a
              href="https://github.com/gorhill/uBlock/releases/tag/1.78.0"
              target="_blank"
              rel="noreferrer"
              className="kino-btn-primary min-h-[44px] inline-flex items-center gap-2 px-5 py-2 rounded-full text-[12px] font-semibold whitespace-nowrap shrink-0 self-start sm:self-center active:scale-[0.97] transition-all duration-200"
            >
              <span>Get uBlock 1.78.0</span>
              <ExternalLink className="w-3.5 h-3.5" aria-hidden="true" />
            </a>
          </div>

          <div className="h-px bg-white/10" aria-hidden="true" />

          <div className="space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div>
                <p className="text-[15px] font-medium text-[#FFFFFF]">Saved uBlock filter list</p>
                <p className="text-[12px] text-[#A7ABBD]">
                  Saved locally for quick import into uBlock Origin’s <span className="text-[#FFFFFF]">My filters</span> tab in Firefox.
                </p>
              </div>
              <div className="flex items-center gap-2 shrink-0">
                <button
                  type="button"
                  onClick={handleCopyFilters}
                  className="kino-btn-glass min-h-[44px] inline-flex items-center gap-1.5 px-4 py-1.5 rounded-full text-[12px] font-medium text-[#FFFFFF] whitespace-nowrap shrink-0 cursor-pointer active:scale-[0.97] transition-all duration-200"
                >
                  {copiedFilters ? (
                    <>
                      <Check className="w-3.5 h-3.5" aria-hidden="true" />
                      <span>Copied</span>
                    </>
                  ) : (
                    <>
                      <Copy className="w-3.5 h-3.5" aria-hidden="true" />
                      <span>Copy rules</span>
                    </>
                  )}
                </button>
                <button
                  type="button"
                  onClick={handleDownloadFilters}
                  className="kino-btn-glass min-h-[44px] inline-flex items-center gap-1.5 px-4 py-1.5 rounded-full text-[12px] font-medium text-[#FFFFFF] whitespace-nowrap shrink-0 cursor-pointer active:scale-[0.97] transition-all duration-200"
                >
                  <Download className="w-3.5 h-3.5" aria-hidden="true" />
                  <span>Export .txt</span>
                </button>
              </div>
            </div>

            <textarea
              value={ublockText}
              onChange={(e) => setUblockText(e.target.value)}
              rows={4}
              spellCheck={false}
              aria-label="Saved uBlock Origin filter rules"
              className="kino-input w-full p-4 rounded-[12px] font-mono text-[12px] text-[#FFFFFF] leading-relaxed resize-y"
            />
          </div>
        </div>
      </section>
    </div>
  );
}
