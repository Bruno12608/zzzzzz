import {
  Bell,
  BellOff,
  Calendar,
  ChevronLeft,
  ChevronRight,
  Clock,
  Info,
  Monitor,
  Pin,
  Play,
  RotateCcw,
  Search,
  Tv,
  X,
} from 'lucide-react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { ChannelLogo } from '@/src/components/ChannelLogo';
import { resolveTvLogo } from '@/src/data/tvChannels';
import { fetchTvGuide } from '@/src/lib/api';
import type { TvGuideChannel, TvGuideProgram, TvReminder } from '@/src/types/media';

interface TvGidsProps {
  onOpenChannel: (channel: { name: string; url: string; autoSelect?: string }) => void;
  reminders: TvReminder[];
  onToggleReminder: (reminder: TvReminder) => void;
  hasDesktopBridge: boolean;
  activeProfileName?: string;
  tasteGenres?: string[];
}

const FAV_CHANNELS_KEY = 'kino.tv.favoriteChannels.v1';

const GENRE_KEYWORDS: Record<string, string[]> = {
  Crime: ['crime', 'misdaad', 'detective', 'murder', 'moord', 'police', 'politie', 'thriller', 'krimi'],
  Drama: ['drama', 'serie', 'series', 'fiction', 'fictie'],
  Comedy: ['comedy', 'komedie', 'humor', 'sitcom'],
  Documentary: ['docu', 'documentary', 'documentaire', 'history', 'geschiedenis', 'nature', 'natuur'],
  Action: ['action', 'actie', 'adventure', 'avontuur', 'sci-fi'],
  Thriller: ['thriller', 'suspense', 'mystery', 'mysterie'],
  Mystery: ['mystery', 'mysterie', 'detective', 'crime'],
  Romance: ['romance', 'romantiek', 'love', 'liefde'],
  Sport: ['sport', 'football', 'voetbal', 'cycling', 'wielrennen', 'formula', 'f1'],
  Biography: ['bio', 'documentaire', 'docu', 'history'],
  History: ['history', 'geschiedenis', 'war', 'oorlog', 'docu'],
  Fantasy: ['fantasy', 'fantasie', 'sci-fi'],
};

const NETWORK_ACCENT: Record<TvGuideChannel['network'], { dot: string; glow: string }> = {
  'VRT MAX': { dot: '#38BDF8', glow: 'rgba(56,189,248,0.18)' },
  'VTM GO': { dot: '#FB7185', glow: 'rgba(251,113,133,0.18)' },
  Play: { dot: '#C084FC', glow: 'rgba(192,132,252,0.18)' },
  NPO: { dot: '#FB923C', glow: 'rgba(251,146,60,0.18)' },
};

function categoryAccent(categories: string[], title: string): { color: string; label: string | null } {
  const hay = `${categories.join(' ')} ${title}`.toLowerCase();
  if (/(sport|voetbal|football|wielren|cycling|tennis|f1|formula|match|koers|athlet)/i.test(hay)) {
    return { color: '#34D399', label: 'Sport' };
  }
  if (/(film|movie|cinema|bioscoop)/i.test(hay)) {
    return { color: '#F59E0B', label: 'Film' };
  }
  if (/(nieuws|news|journaal|actua|debat|weer)/i.test(hay)) {
    return { color: '#60A5FA', label: 'News' };
  }
  if (/(docu|geschiedenis|history|natuur|nature|wetenschap|science)/i.test(hay)) {
    return { color: '#2DD4BF', label: 'Docu' };
  }
  if (/(kids|kind|jeugd|animat|ketnet)/i.test(hay)) {
    return { color: '#F472B6', label: 'Kids' };
  }
  if (/(muziek|music|concert|radio)/i.test(hay)) {
    return { color: '#A78BFA', label: 'Music' };
  }
  if (/(serie|drama|thriller|misdaad|crime|fictie|fiction)/i.test(hay)) {
    return { color: '#FBBF24', label: 'Series' };
  }
  return { color: '#94A3B8', label: categories[0] ?? null };
}

const HOUR_WIDTH_PX = 280; // crisp spacious timeline (~4.67px/min)
const DAY_HOURS = Array.from({ length: 24 }, (_, i) => i);
const TOTAL_TIMELINE_WIDTH = HOUR_WIDTH_PX * 24;

function getBrusselsDayBounds(dateKey: string): { startMs: number; endMs: number } {
  const [y, m, d] = dateKey.split('-').map(Number);
  const approxUtc = Date.UTC(y, m - 1, d, 0, 0, 0);
  try {
    const formatter = new Intl.DateTimeFormat('en-US', {
      timeZone: 'Europe/Brussels',
      timeZoneName: 'shortOffset',
    });
    const parts = formatter.formatToParts(new Date(approxUtc + 12 * 3600 * 1000));
    const offsetStr = parts.find((p) => p.type === 'timeZoneName')?.value || 'GMT+1';
    const match = offsetStr.match(/GMT([+-])(\d{1,2})(?::(\d{2}))?/);
    if (match) {
      const sign = match[1] === '+' ? 1 : -1;
      const hrs = Number(match[2] || 0);
      const mins = Number(match[3] || 0);
      const offsetMs = sign * (hrs * 60 + mins) * 60 * 1000;
      const startMs = approxUtc - offsetMs;
      return { startMs, endMs: startMs + 24 * 60 * 60 * 1000 };
    }
  } catch {
    // Fallback CET (+1)
  }
  const startMs = approxUtc - 3600 * 1000;
  return { startMs, endMs: startMs + 24 * 60 * 60 * 1000 };
}

function getTodayBrusselsKey(nowMs: number): string {
  try {
    return new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Europe/Brussels',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).format(new Date(nowMs));
  } catch {
    return new Date(nowMs).toISOString().slice(0, 10);
  }
}

function formatDayChip(dateKey: string, todayKey: string): { top: string; bottom: string } {
  const [y, m, d] = dateKey.split('-').map(Number);
  const dateObj = new Date(Date.UTC(y, m - 1, d, 12, 0, 0));
  const [ty, tm, td] = todayKey.split('-').map(Number);
  const todayObj = new Date(Date.UTC(ty, tm - 1, td, 12, 0, 0));
  const diffDays = Math.round((dateObj.getTime() - todayObj.getTime()) / (24 * 3600 * 1000));
  const weekday = new Intl.DateTimeFormat('en-GB', { weekday: 'short', timeZone: 'UTC' }).format(dateObj);
  const dateShort = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', timeZone: 'UTC' }).format(dateObj);
  if (diffDays === -1) return { top: 'Yesterday', bottom: dateShort };
  if (diffDays === 0) return { top: 'Today', bottom: dateShort };
  if (diffDays === 1) return { top: 'Tomorrow', bottom: dateShort };
  return { top: weekday, bottom: dateShort };
}

function formatTime(ms: number): string {
  try {
    return new Intl.DateTimeFormat('nl-BE', {
      hour: '2-digit',
      minute: '2-digit',
      timeZone: 'Europe/Brussels',
    }).format(new Date(ms));
  } catch {
    return new Date(ms).toISOString().slice(11, 16);
  }
}

function formatDurationMinutes(startMs: number, stopMs: number): string {
  const mins = Math.max(1, Math.round((stopMs - startMs) / 60000));
  if (mins >= 60) {
    const h = Math.floor(mins / 60);
    const r = mins % 60;
    return r > 0 ? `${h}h ${r}m` : `${h}h`;
  }
  return `${mins}m`;
}

function formatRemainingMinutes(nowMs: number, stopMs: number): string {
  const mins = Math.max(1, Math.ceil((stopMs - nowMs) / 60000));
  if (mins >= 60) {
    const h = Math.floor(mins / 60);
    const r = mins % 60;
    return r > 0 ? `${h}h ${r}m left` : `${h}h left`;
  }
  return `${mins}m left`;
}

function liveProgress(nowMs: number, startMs: number, stopMs: number): number {
  if (stopMs <= startMs) return 0;
  return Math.min(1, Math.max(0.02, (nowMs - startMs) / (stopMs - startMs)));
}

export function TvGids({
  onOpenChannel,
  reminders,
  onToggleReminder,
  hasDesktopBridge,
  activeProfileName,
  tasteGenres = [],
}: TvGidsProps) {
  const [nowMs, setNowMs] = useState(() => Date.now());
  const todayKey = useMemo(() => getTodayBrusselsKey(nowMs), [nowMs]);
  const [selectedDate, setSelectedDate] = useState<string>(todayKey);
  const [availableDates, setAvailableDates] = useState<string[]>([]);
  const [channels, setChannels] = useState<TvGuideChannel[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [query, setQuery] = useState('');
  const [networkFilter, setNetworkFilter] = useState<'All' | TvGuideChannel['network']>('All');
  const [onlyTasteMatches, setOnlyTasteMatches] = useState(false);
  const [favChannelIds, setFavChannelIds] = useState<string[]>(() => {
    try {
      const raw = window.localStorage.getItem(FAV_CHANNELS_KEY);
      const parsed = raw ? JSON.parse(raw) : [];
      return Array.isArray(parsed) ? (parsed as string[]) : [];
    } catch {
      return [];
    }
  });
  const [selectedProgram, setSelectedProgram] = useState<{
    channel: TvGuideChannel;
    program: TvGuideProgram;
  } | null>(null);
  const timelineRef = useRef<HTMLDivElement>(null);
  const onAirRef = useRef<HTMLDivElement>(null);
  const epgGridRef = useRef<HTMLDivElement>(null);
  const didAutoScrollRef = useRef<string | null>(null);
  const timeCursorMsRef = useRef<number | null>(null);

  useEffect(() => {
    const id = window.setInterval(() => setNowMs(Date.now()), 30000);
    return () => window.clearInterval(id);
  }, []);

  useEffect(() => {
    let active = true;
    setLoading(true);
    setError(null);
    fetchTvGuide(selectedDate)
      .then((res) => {
        if (!active) return;
        if (!res || res.channels.length === 0) {
          setError('Unable to load the Belgian TV schedule right now.');
          return;
        }
        setAvailableDates(res.availableDates);
        setSelectedDate(res.selectedDate);
        setChannels(res.channels);
      })
      .catch(() => {
        if (active) setError('Unable to load the Belgian TV schedule right now.');
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [selectedDate]);

  const dayBounds = useMemo(() => getBrusselsDayBounds(selectedDate), [selectedDate]);
  const isToday = selectedDate === todayKey;

  const nowOffsetPx = useMemo(() => {
    if (nowMs < dayBounds.startMs || nowMs > dayBounds.endMs) return null;
    return ((nowMs - dayBounds.startMs) / 3600000) * HOUR_WIDTH_PX;
  }, [nowMs, dayBounds]);

  useEffect(() => {
    if (loading || !timelineRef.current || didAutoScrollRef.current === selectedDate) return;
    const el = timelineRef.current;
    const targetPx = isToday && nowOffsetPx !== null ? Math.max(0, nowOffsetPx - 260) : 19 * HOUR_WIDTH_PX;
    el.scrollLeft = targetPx;
    timeCursorMsRef.current = isToday ? nowMs : dayBounds.startMs + 20 * 3600 * 1000;
    didAutoScrollRef.current = selectedDate;
  }, [loading, selectedDate, isToday, nowOffsetPx, nowMs, dayBounds.startMs]);

  useEffect(() => {
    if (!selectedProgram) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setSelectedProgram(null);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [selectedProgram]);

  const jumpHours = (deltaHours: number) => {
    timelineRef.current?.scrollBy({ left: deltaHours * HOUR_WIDTH_PX, behavior: 'smooth' });
  };

  const jumpToNow = () => {
    if (!isToday) {
      didAutoScrollRef.current = null;
      setSelectedDate(todayKey);
      return;
    }
    if (timelineRef.current && nowOffsetPx !== null) {
      timelineRef.current.scrollTo({ left: Math.max(0, nowOffsetPx - 260), behavior: 'smooth' });
    }
  };

  const jumpToHour = (hour: number) => {
    timelineRef.current?.scrollTo({ left: Math.max(0, hour * HOUR_WIDTH_PX - 120), behavior: 'smooth' });
  };

  useEffect(() => {
    try {
      window.localStorage.setItem(FAV_CHANNELS_KEY, JSON.stringify(favChannelIds));
    } catch {
      // Ignore storage error
    }
  }, [favChannelIds]);

  const toggleFavoriteChannel = (channelId: string) => {
    setFavChannelIds((prev) =>
      prev.includes(channelId) ? prev.filter((id) => id !== channelId) : [channelId, ...prev],
    );
  };

  const tasteKeywords = useMemo(() => {
    const out = new Set<string>();
    for (const genre of tasteGenres.slice(0, 4)) {
      out.add(genre.toLowerCase());
      for (const kw of GENRE_KEYWORDS[genre] ?? []) {
        out.add(kw);
      }
    }
    return [...out];
  }, [tasteGenres]);

  const isProgramTasteMatch = (prog: TvGuideProgram): boolean => {
    if (tasteKeywords.length === 0) return false;
    const haystack = `${prog.title} ${prog.categories.join(' ')} ${prog.description}`.toLowerCase();
    return tasteKeywords.some((kw) => haystack.includes(kw));
  };

  const filteredChannels = useMemo(() => {
    const q = query.trim().toLowerCase();
    const list = channels.filter((ch) => {
      if (networkFilter !== 'All' && ch.network !== networkFilter) return false;
      if (onlyTasteMatches && !ch.programs.some(isProgramTasteMatch)) return false;
      if (!q) return true;
      if (ch.name.toLowerCase().includes(q)) return true;
      return ch.programs.some(
        (p) =>
          p.title.toLowerCase().includes(q) ||
          p.description.toLowerCase().includes(q) ||
          p.categories.some((c) => c.toLowerCase().includes(q)),
      );
    });
    const favSet = new Set(favChannelIds);
    return [...list].sort((a, b) => {
      const aFav = favSet.has(a.id) ? 0 : 1;
      const bFav = favSet.has(b.id) ? 0 : 1;
      return aFav - bFav;
    });
  }, [channels, networkFilter, query, favChannelIds, onlyTasteMatches, tasteKeywords]);

  // "On Air Now" highlight cards across filtered channels
  const onAirNow = useMemo(() => {
    if (!isToday) return [];
    const items: Array<{ channel: TvGuideChannel; program: TvGuideProgram; next: TvGuideProgram | null }> = [];
    for (const ch of filteredChannels) {
      const liveIdx = ch.programs.findIndex((p) => nowMs >= p.startMs && nowMs < p.stopMs);
      if (liveIdx >= 0) {
        items.push({
          channel: ch,
          program: ch.programs[liveIdx],
          next: ch.programs[liveIdx + 1] ?? null,
        });
      }
    }
    return items.slice(0, 12);
  }, [filteredChannels, isToday, nowMs]);

  const isReminderSet = (programId: string) => reminders.some((r) => r.id === programId);

  // Surgical 2D Apple TV Remote / D-pad navigation for the TV Gids grid:
  // Left/Right strictly step along the SAME channel row (channel <-> prev/next show).
  // Up/Down strictly step to adjacent row preserving the active broadcast time slot.
  useEffect(() => {
    const gridEl = epgGridRef.current;
    if (!gridEl) return;

    const scrollProgramIntoView = (target: HTMLElement) => {
      const timeline = timelineRef.current;
      const isTv = document.documentElement.getAttribute('data-display') === 'tv';
      const behavior: ScrollBehavior = isTv ? 'auto' : 'smooth';

      if (timeline && timeline.contains(target)) {
        const leftPx = parseFloat(target.style.left || '0');
        const widthPx = parseFloat(target.style.width || String(target.offsetWidth || 160));
        const viewLeft = timeline.scrollLeft;
        const viewRight = viewLeft + timeline.clientWidth;
        const pad = 48;
        if (leftPx < viewLeft + pad || leftPx + widthPx > viewRight - pad) {
          const desired = Math.max(0, leftPx - Math.max(pad, (timeline.clientWidth - widthPx) * 0.25));
          timeline.scrollTo({ left: desired, behavior });
        }
      }

      const rect = target.getBoundingClientRect();
      const topbar = document.getElementById('kino-topbar');
      const safeTop = (topbar?.getBoundingClientRect().height ?? 64) + 20;
      const safeBottom = window.innerHeight - 36;
      if (rect.top < safeTop) {
        window.scrollBy({ top: rect.top - safeTop, behavior });
      } else if (rect.bottom > safeBottom) {
        window.scrollBy({ top: rect.bottom - safeBottom, behavior });
      }
    };

    const getProgramsInRow = (rowIdx: number): HTMLElement[] => {
      return Array.from(
        gridEl.querySelectorAll<HTMLElement>(
          `[data-tv-gids-row="${rowIdx}"][data-tv-gids-col="program"]`,
        ),
      ).sort((a, b) => Number(a.dataset.tvStart || 0) - Number(b.dataset.tvStart || 0));
    };

    const getChannelInRow = (rowIdx: number): HTMLElement | null => {
      return gridEl.querySelector<HTMLElement>(
        `[data-tv-gids-row="${rowIdx}"][data-tv-gids-col="channel"]`,
      );
    };

    const pickProgramAtTime = (rowIdx: number, targetMs: number): HTMLElement | null => {
      const progs = getProgramsInRow(rowIdx);
      if (progs.length === 0) return null;
      // 1. Exact overlap with targetMs
      const covering = progs.find((p) => {
        const s = Number(p.dataset.tvStart || 0);
        const e = Number(p.dataset.tvStop || 0);
        return targetMs >= s && targetMs < e;
      });
      if (covering) return covering;
      // 2. Nearest program by start/end distance
      let best = progs[0];
      let bestDist = Number.POSITIVE_INFINITY;
      for (const p of progs) {
        const s = Number(p.dataset.tvStart || 0);
        const e = Number(p.dataset.tvStop || 0);
        const dist = Math.min(Math.abs(targetMs - s), Math.abs(targetMs - e));
        if (dist < bestDist) {
          bestDist = dist;
          best = p;
        }
      }
      return best;
    };

    const handleTvNav = (ev: Event) => {
      const customEv = ev as CustomEvent<{
        direction: 'up' | 'down' | 'left' | 'right';
        element: HTMLElement;
        focusElement: (el: HTMLElement | null) => void;
      }>;
      const { direction, element, focusElement } = customEv.detail;
      const rowAttr = element.getAttribute('data-tv-gids-row');
      const colAttr = element.getAttribute('data-tv-gids-col');
      if (rowAttr === null || !colAttr) return;

      const rowIdx = Number(rowAttr);
      const totalRows = filteredChannels.length;
      if (!Number.isFinite(rowIdx) || totalRows === 0) return;

      const fallbackTime = isToday ? nowMs : dayBounds.startMs + 20 * 3600 * 1000;
      const cursorMs = timeCursorMsRef.current ?? fallbackTime;

      const focusGridEl = (target: HTMLElement | null, updateCursor = true) => {
        if (!target) return false;
        if (updateCursor && target.dataset.tvGidsCol === 'program') {
          const s = Number(target.dataset.tvStart || 0);
          const e = Number(target.dataset.tvStop || 0);
          if (e > s) {
            // Keep time cursor anchored cleanly inside the newly focused program
            timeCursorMsRef.current =
              cursorMs >= s && cursorMs < e ? cursorMs : s + Math.min((e - s) * 0.25, 15 * 60 * 1000);
          }
        }
        scrollProgramIntoView(target);
        focusElement(target);
        return true;
      };

      if (colAttr === 'channel') {
        if (direction === 'right') {
          ev.preventDefault();
          const target = pickProgramAtTime(rowIdx, cursorMs);
          focusGridEl(target, true);
          return;
        }
        if (direction === 'down') {
          ev.preventDefault();
          if (rowIdx + 1 < totalRows) {
            focusGridEl(getChannelInRow(rowIdx + 1), false);
          }
          return;
        }
        if (direction === 'up') {
          if (rowIdx > 0) {
            ev.preventDefault();
            focusGridEl(getChannelInRow(rowIdx - 1), false);
          }
          // row 0: allow normal focus engine to step cleanly up into the filter/date bar
          return;
        }
        if (direction === 'left') {
          ev.preventDefault();
          return;
        }
      }

      if (colAttr === 'program') {
        const progs = getProgramsInRow(rowIdx);
        const idx = progs.indexOf(element);

        if (direction === 'right') {
          ev.preventDefault();
          if (idx >= 0 && idx + 1 < progs.length) {
            const next = progs[idx + 1];
            const ns = Number(next.dataset.tvStart || 0);
            const ne = Number(next.dataset.tvStop || 0);
            if (ne > ns) timeCursorMsRef.current = ns + Math.min((ne - ns) * 0.25, 15 * 60 * 1000);
            focusGridEl(next, false);
          }
          return;
        }
        if (direction === 'left') {
          ev.preventDefault();
          if (idx > 0) {
            const prev = progs[idx - 1];
            const ps = Number(prev.dataset.tvStart || 0);
            const pe = Number(prev.dataset.tvStop || 0);
            if (pe > ps) timeCursorMsRef.current = ps + Math.min((pe - ps) * 0.25, 15 * 60 * 1000);
            focusGridEl(prev, false);
          } else {
            focusGridEl(getChannelInRow(rowIdx), false);
          }
          return;
        }
        if (direction === 'down') {
          ev.preventDefault();
          if (rowIdx + 1 < totalRows) {
            focusGridEl(pickProgramAtTime(rowIdx + 1, cursorMs) ?? getChannelInRow(rowIdx + 1), false);
          }
          return;
        }
        if (direction === 'up') {
          if (rowIdx > 0) {
            ev.preventDefault();
            focusGridEl(pickProgramAtTime(rowIdx - 1, cursorMs) ?? getChannelInRow(rowIdx - 1), false);
          }
          // row 0: allow normal focus engine to step cleanly up into the filter/date bar
          return;
        }
      }
    };

    const handleTvInfo = (ev: Event) => {
      const target = ev.target as HTMLElement | null;
      if (!target) return;
      const chId = target.dataset.tvChannelId;
      const progId = target.dataset.tvProgramId;
      if (!chId || !progId) return;
      const ch = filteredChannels.find((c) => c.id === chId);
      const prog = ch?.programs.find((p) => p.id === progId);
      if (ch && prog) {
        ev.preventDefault();
        setSelectedProgram({ channel: ch, program: prog });
      }
    };

    gridEl.addEventListener('kino-tv-nav', handleTvNav);
    gridEl.addEventListener('kino-tv-info', handleTvInfo);
    return () => {
      gridEl.removeEventListener('kino-tv-nav', handleTvNav);
      gridEl.removeEventListener('kino-tv-info', handleTvInfo);
    };
  }, [filteredChannels, isToday, nowMs, dayBounds.startMs]);

  const nowTimeLabel = formatTime(nowMs);
  const primeStartPx = 20 * HOUR_WIDTH_PX;
  const primeWidthPx = 3 * HOUR_WIDTH_PX;

  return (
    <div className="space-y-6">
      {/* Live "On Air Now" Broadcast Strip */}
      {isToday && !loading && !error && onAirNow.length > 0 && (
        <div className="space-y-3">
          <div className="flex items-center justify-between gap-4">
            <div className="flex items-center gap-2.5 min-w-0">
              <span className="kino-live-dot shrink-0" aria-hidden="true" />
              <h3 className="kino-section-title">On Air Right Now</h3>
              <span className="text-[12px] text-[#A7ABBD] tabular-nums">
                {nowTimeLabel} CET · {onAirNow.length} broadcasts
              </span>
            </div>
            <div className="hidden sm:flex items-center gap-1.5">
              <button
                type="button"
                data-tv-skip="true"
                onClick={() => onAirRef.current?.scrollBy({ left: -560, behavior: 'smooth' })}
                aria-label="Scroll live broadcasts left"
                className="kino-btn-glass w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
              >
                <ChevronLeft className="w-4 h-4" aria-hidden="true" />
              </button>
              <button
                type="button"
                data-tv-skip="true"
                onClick={() => onAirRef.current?.scrollBy({ left: 560, behavior: 'smooth' })}
                aria-label="Scroll live broadcasts right"
                className="kino-btn-glass w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
              >
                <ChevronRight className="w-4 h-4" aria-hidden="true" />
              </button>
            </div>
          </div>

          <div
            ref={onAirRef}
            data-tv-row-container="true"
            className="flex gap-3 overflow-x-auto no-scrollbar pb-1 snap-x snap-mandatory"
          >
            {onAirNow.map(({ channel, program, next }) => {
              const logo = resolveTvLogo(channel.name, channel.id);
              const cat = categoryAccent(program.categories, program.title);
              const pct = liveProgress(nowMs, program.startMs, program.stopMs);
              return (
                <article
                  key={`${channel.id}-${program.id}`}
                  role="button"
                  tabIndex={0}
                  onClick={() =>
                    onOpenChannel({
                      name: channel.name,
                      url: channel.liveUrl,
                      autoSelect: channel.autoSelect,
                    })
                  }
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' || e.key === ' ') {
                      e.preventDefault();
                      onOpenChannel({
                        name: channel.name,
                        url: channel.liveUrl,
                        autoSelect: channel.autoSelect,
                      });
                    }
                  }}
                  className="kino-tile group snap-start shrink-0 w-[280px] sm:w-[304px] rounded-[12px] bg-[#121317] border border-white/10 hover:bg-[#1C1E26] hover:border-white/20 active:scale-[0.97] p-4 flex flex-col justify-between gap-3 cursor-pointer transition-all duration-200"
                >
                  <div className="flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2.5 min-w-0">
                      <ChannelLogo
                        logoUrl={logo?.logoUrl}
                        logoPlate={logo?.logoPlate}
                        name={channel.name}
                        monogram={channel.monogram}
                        size="xs"
                      />
                      <div className="min-w-0">
                        <p className="text-[12px] font-semibold text-[#FFFFFF] truncate">{channel.name}</p>
                        <p className="text-[12px] text-[#A7ABBD] truncate">
                          {channel.network}
                          {cat.label ? ` · ${cat.label}` : ''}
                        </p>
                      </div>
                    </div>
                    <div className="flex items-center gap-1.5 shrink-0">
                      <span className="kino-live-badge tabular-nums">
                        {formatRemainingMinutes(nowMs, program.stopMs)}
                      </span>
                      <button
                        type="button"
                        data-tv-skip="true"
                        onClick={(e) => {
                          e.stopPropagation();
                          setSelectedProgram({ channel, program });
                        }}
                        aria-label={`Details for ${program.title}`}
                        title="Program details"
                        className="w-8 h-8 rounded-full bg-white/10 hover:bg-white/20 text-[#A7ABBD] hover:text-[#FFFFFF] flex items-center justify-center transition-colors cursor-pointer"
                      >
                        <Info className="w-3.5 h-3.5" aria-hidden="true" />
                      </button>
                    </div>
                  </div>

                  <div className="space-y-1">
                    <h4 className="text-[15px] font-semibold text-[#FFFFFF] leading-snug line-clamp-1">
                      {program.title}
                    </h4>
                    <p className="text-[12px] text-[#A7ABBD] tabular-nums truncate">
                      {formatTime(program.startMs)} – {formatTime(program.stopMs)}
                      {next ? ` · Next: ${next.title}` : ''}
                    </p>
                  </div>

                  <div className="kino-progress-track">
                    <div
                      className="kino-progress-fill"
                      style={{ width: `${Math.round(pct * 100)}%` }}
                    />
                  </div>
                </article>
              );
            })}
          </div>
        </div>
      )}

      {/* Command Deck Controls */}
      <div className="kino-panel rounded-[20px] p-4 md:p-5 space-y-4">
        <div className="flex flex-col xl:flex-row xl:items-center justify-between gap-4">
          {/* Date switcher strip */}
          <div className="flex items-center gap-2 overflow-x-auto no-scrollbar pb-0.5">
            <span className="w-10 h-10 rounded-[12px] bg-[#1C1E26] border border-white/10 flex items-center justify-center text-[#A7ABBD] shrink-0">
              <Calendar className="w-4 h-4" aria-hidden="true" />
            </span>
            <div className="flex items-center gap-1 p-1 rounded-full kino-segmented">
              {(availableDates.length > 0 ? availableDates : [selectedDate]).map((d) => {
                const active = d === selectedDate;
                const chip = formatDayChip(d, todayKey);
                return (
                  <button
                    key={d}
                    type="button"
                    onClick={() => {
                      didAutoScrollRef.current = null;
                      setSelectedDate(d);
                    }}
                    className={`min-h-[44px] px-4 py-1.5 rounded-full text-left transition-all whitespace-nowrap shrink-0 cursor-pointer flex flex-col items-center justify-center leading-tight ${
                      active
                        ? 'kino-segment-active text-[#FFFFFF]'
                        : 'text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10'
                    }`}
                  >
                    <span className={`text-[12px] font-semibold ${active ? 'text-[#FFFFFF]' : 'text-[#FFFFFF]'}`}>
                      {chip.top}
                    </span>
                    <span className={`text-[12px] tabular-nums ${active ? 'text-[#FFFFFF]/80' : 'text-[#A7ABBD]'}`}>
                      {chip.bottom}
                    </span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Time Jump Cluster */}
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => jumpHours(-3)}
              className="kino-btn-glass min-h-[44px] inline-flex items-center gap-1 px-3.5 py-2 rounded-full text-[12px] font-medium cursor-pointer"
              aria-label="Go back 3 hours"
            >
              <ChevronLeft className="w-3.5 h-3.5" aria-hidden="true" />
              <span>−3h</span>
            </button>
            <button
              type="button"
              onClick={jumpToNow}
              className="kino-btn-primary min-h-[44px] inline-flex items-center gap-1.5 px-4 py-2 rounded-full text-[12px] font-semibold cursor-pointer"
            >
              <span className="w-1.5 h-1.5 rounded-full bg-[#E50914]" aria-hidden="true" />
              <span>Now · {nowTimeLabel}</span>
            </button>
            <button
              type="button"
              onClick={() => jumpToHour(20)}
              className="kino-btn-glass min-h-[44px] inline-flex items-center gap-1.5 px-4 py-2 rounded-full text-[12px] font-medium cursor-pointer"
            >
              <Clock className="w-3.5 h-3.5 text-[#7C5CFF]" aria-hidden="true" />
              <span>Prime 20:00</span>
            </button>
            <button
              type="button"
              onClick={() => jumpHours(3)}
              className="kino-btn-glass min-h-[44px] inline-flex items-center gap-1 px-3.5 py-2 rounded-full text-[12px] font-medium cursor-pointer"
              aria-label="Go forward 3 hours"
            >
              <span>+3h</span>
              <ChevronRight className="w-3.5 h-3.5" aria-hidden="true" />
            </button>
          </div>
        </div>

        <div className="h-px bg-white/10" />

        <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3">
          {/* Network switcher */}
          <div className="flex items-center gap-1 p-1 rounded-full kino-segmented overflow-x-auto no-scrollbar max-w-full">
            {(['All', 'VRT MAX', 'VTM GO', 'Play', 'NPO'] as const).map((net) => {
              const active = networkFilter === net;
              const accent = net !== 'All' ? NETWORK_ACCENT[net] : null;
              return (
                <button
                  key={net}
                  type="button"
                  onClick={() => setNetworkFilter(net)}
                  className={`min-h-[40px] inline-flex items-center gap-2 px-4 py-1.5 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 transition-all cursor-pointer ${
                    active ? 'kino-segment-active text-[#FFFFFF] font-semibold' : 'text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/10'
                  }`}
                >
                  {accent && (
                    <span
                      aria-hidden="true"
                      className="w-1.5 h-1.5 rounded-full shrink-0"
                      style={{ backgroundColor: active ? '#FFFFFF' : accent.dot }}
                    />
                  )}
                  <span>{net}</span>
                </button>
              );
            })}
          </div>

          <div className="flex flex-wrap items-center gap-2.5">
            {tasteGenres.length > 0 && (
              <button
                type="button"
                onClick={() => setOnlyTasteMatches((v) => !v)}
                className={`min-h-[44px] inline-flex items-center gap-1.5 px-4 py-2 rounded-full text-[12px] font-medium whitespace-nowrap shrink-0 border transition-all cursor-pointer ${
                  onlyTasteMatches
                    ? 'bg-[#7C5CFF]/25 text-[#FFFFFF] border-[#7C5CFF]/60'
                    : 'kino-btn-glass border-white/10'
                }`}
              >
                <span>{activeProfileName ? `Picks for ${activeProfileName}` : 'Taste Picks'}</span>
              </button>
            )}

            <div className="relative w-full sm:w-72">
              <Search className="w-4 h-4 text-[#A7ABBD] absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" aria-hidden="true" />
              <input
                type="text"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search shows, films, channels..."
                aria-label="Search TV Gids"
                className="kino-input w-full min-h-[44px] pl-10 pr-9 py-2 rounded-full text-[15px] text-[#FFFFFF] placeholder:text-[#A7ABBD]/70"
              />
              {query && (
                <button
                  type="button"
                  data-tv-skip="true"
                  onClick={() => setQuery('')}
                  aria-label="Clear search"
                  className="absolute right-2.5 top-1/2 -translate-y-1/2 w-7 h-7 rounded-full flex items-center justify-center text-[#A7ABBD] hover:text-[#FFFFFF] cursor-pointer"
                >
                  <X className="w-3.5 h-3.5" aria-hidden="true" />
                </button>
              )}
            </div>
          </div>
        </div>

        {/* Category micro-legend */}
        <div className="flex flex-wrap items-center justify-between gap-2 text-[12px] text-[#A7ABBD]">
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
            {[
              { color: '#60A5FA', label: 'News' },
              { color: '#FBBF24', label: 'Series & Drama' },
              { color: '#F59E0B', label: 'Film' },
              { color: '#34D399', label: 'Sport' },
              { color: '#2DD4BF', label: 'Docu' },
              { color: '#F472B6', label: 'Kids' },
            ].map((item) => (
              <span key={item.label} className="inline-flex items-center gap-1.5">
                <span className="w-1.5 h-1.5 rounded-full" style={{ backgroundColor: item.color }} aria-hidden="true" />
                <span>{item.label}</span>
              </span>
            ))}
          </div>
          <span className="tabular-nums text-[#A7ABBD]">
            {filteredChannels.length} {filteredChannels.length === 1 ? 'channel' : 'channels'}
            {reminders.length > 0 ? ` · ${reminders.length} reminder${reminders.length === 1 ? '' : 's'}` : ''}
          </span>
        </div>
      </div>

      {/* EPG Timeline Grid */}
      {loading ? (
        <div className="kino-panel h-[500px] rounded-[20px] p-4 space-y-3 overflow-hidden">
          {Array.from({ length: 5 }).map((_, i) => (
            <div key={i} className="h-20 rounded-[12px] kino-shimmer" />
          ))}
        </div>
      ) : error ? (
        <div className="kino-panel p-12 rounded-[20px] text-center space-y-2">
          <p className="text-[18px] font-semibold text-[#FFFFFF]">{error}</p>
          <p className="text-[15px] text-[#A7ABBD]">Check your connection and try refreshing the schedule.</p>
        </div>
      ) : filteredChannels.length === 0 ? (
        <div className="kino-panel p-12 rounded-[20px] text-center space-y-3">
          <p className="text-[18px] font-semibold text-[#FFFFFF]">No broadcasts match your filter</p>
          <button
            type="button"
            onClick={() => {
              setQuery('');
              setNetworkFilter('All');
              setOnlyTasteMatches(false);
            }}
            className="kino-btn-glass min-h-[44px] px-5 py-2 rounded-full text-[15px] font-medium cursor-pointer"
          >
            Reset filters
          </button>
        </div>
      ) : (
        <div ref={epgGridRef} data-tv-gids-grid="true" className="kino-panel rounded-[20px] overflow-hidden">
          <div className="flex">
            {/* Sticky Left Channel Rail */}
            <div className="w-36 sm:w-56 shrink-0 bg-[#121317] border-r border-white/10 z-10">
              <div className="h-12 px-3.5 flex items-center justify-between border-b border-white/10 bg-[#1C1E26]">
                <span className="text-[12px] font-medium uppercase tracking-wider text-[#A7ABBD]">
                  Channel
                </span>
                <span className="text-[12px] tabular-nums text-[#FFFFFF]">
                  {nowTimeLabel}
                </span>
              </div>

              {filteredChannels.map((ch, rowIdx) => {
                const pinned = favChannelIds.includes(ch.id);
                const resolvedLogo = resolveTvLogo(ch.name, ch.id);
                const accent = NETWORK_ACCENT[ch.network];
                const currentProg = isToday
                  ? ch.programs.find((p) => nowMs >= p.startMs && nowMs < p.stopMs)
                  : null;
                return (
                  <div
                    key={ch.id}
                    className="relative w-full h-[96px] px-3 border-b border-white/[0.06] flex items-center gap-2 hover:bg-white/[0.045] transition-colors group"
                  >
                    <span
                      aria-hidden="true"
                      className="w-1 h-8 rounded-full shrink-0 opacity-75"
                      style={{ backgroundColor: accent.dot }}
                    />
                    <button
                      type="button"
                      data-tv-gids-row={rowIdx}
                      data-tv-gids-col="channel"
                      data-tv-no-autoscroll="true"
                      data-tv-primary="true"
                      onClick={() => onOpenChannel({ name: ch.name, url: ch.liveUrl, autoSelect: ch.autoSelect })}
                      className="flex items-center gap-2.5 min-w-0 flex-1 text-left cursor-pointer rounded-xl py-1"
                    >
                      <ChannelLogo
                        logoUrl={resolvedLogo?.logoUrl}
                        logoPlate={resolvedLogo?.logoPlate}
                        name={ch.name}
                        monogram={ch.monogram}
                        size="xs"
                      />
                      <div className="min-w-0 flex-1 space-y-0.5">
                        <p className="text-xs sm:text-[13px] font-semibold text-[#FFFFFF] truncate group-hover:text-white">
                          {ch.name}
                        </p>
                        <p className="text-[11px] text-[#A7ABBD] truncate">
                          {currentProg ? currentProg.title : ch.network}
                        </p>
                      </div>
                    </button>
                    <button
                      type="button"
                      data-tv-skip="true"
                      onClick={() => toggleFavoriteChannel(ch.id)}
                      aria-label={pinned ? `Unpin ${ch.name}` : `Pin ${ch.name} to top`}
                      title={pinned ? 'Pinned favorite' : 'Pin channel to top'}
                      className={`w-7 h-7 rounded-full flex items-center justify-center transition-all cursor-pointer shrink-0 ${
                        pinned
                          ? 'bg-amber-400/15 text-amber-300'
                          : 'text-[#5E6676] opacity-60 group-hover:opacity-100 hover:bg-white/[0.08] hover:text-amber-200'
                      }`}
                    >
                      <Pin className={`w-3.5 h-3.5 ${pinned ? 'fill-current' : ''}`} aria-hidden="true" />
                    </button>
                  </div>
                );
              })}
            </div>

            {/* Scrollable Multi-Tick Timeline */}
            <div ref={timelineRef} className="flex-1 overflow-x-auto kino-scrollbar relative bg-[#000000]">
              <div style={{ width: `${TOTAL_TIMELINE_WIDTH}px` }} className="relative">
                {/* Soft Prime-Time Highlight Band (20:00 – 23:00) */}
                <div
                  aria-hidden="true"
                  style={{ left: `${primeStartPx}px`, width: `${primeWidthPx}px` }}
                  className="absolute top-0 bottom-0 bg-[#7C5CFF]/[0.05] border-x border-[#7C5CFF]/15 pointer-events-none z-0"
                />

                {/* Hour & 15-Minute Ruler Header */}
                <div className="h-12 flex border-b border-white/10 bg-[#1C1E26] relative z-10">
                  {DAY_HOURS.map((hour) => {
                    const isPrime = hour >= 20 && hour < 23;
                    return (
                      <div
                        key={hour}
                        style={{ width: `${HOUR_WIDTH_PX}px` }}
                        className={`shrink-0 px-3 flex flex-col justify-end pb-1.5 border-r border-white/10 relative ${
                          isPrime ? 'bg-[#7C5CFF]/[0.08]' : ''
                        }`}
                      >
                        <div className="flex items-center justify-between text-[12px] tabular-nums">
                          <span className={`font-semibold ${isPrime ? 'text-[#FFFFFF]' : 'text-[#FFFFFF]'}`}>
                            {String(hour).padStart(2, '0')}:00
                          </span>
                          {hour === 20 && (
                            <span className="text-[10px] font-semibold uppercase tracking-wider text-[#7C5CFF]">
                              Prime Time
                            </span>
                          )}
                          <span className="text-[12px] text-[#A7ABBD]">{String(hour).padStart(2, '0')}:30</span>
                        </div>
                        {/* 15-minute ruler tick marks */}
                        <div className="absolute bottom-0 inset-x-0 flex items-end justify-between pointer-events-none px-0" aria-hidden="true">
                          <span className="w-px h-2 bg-white/30" />
                          <span className="w-px h-1 bg-white/10" />
                          <span className="w-px h-1.5 bg-white/20" />
                          <span className="w-px h-1 bg-white/10" />
                          <span className="w-px h-0" />
                        </div>
                      </div>
                    );
                  })}
                </div>

                {/* Live Playhead */}
                {nowOffsetPx !== null && (
                  <div
                    aria-hidden="true"
                    style={{ left: `${nowOffsetPx}px` }}
                    className="absolute top-0 bottom-0 w-[2px] bg-[#E50914] z-20 pointer-events-none"
                  >
                    <span className="inline-flex items-center gap-1 -translate-x-1/2 mt-1.5 px-2 py-0.5 rounded-full bg-[#E50914] text-[10px] font-semibold text-[#FFFFFF] whitespace-nowrap">
                      {nowTimeLabel}
                    </span>
                  </div>
                )}

                {/* Channel Rows */}
                {filteredChannels.map((ch, rowIdx) => {
                  const netAccent = NETWORK_ACCENT[ch.network];
                  return (
                    <div
                      key={ch.id}
                      className="h-[96px] relative border-b border-white/[0.06]"
                    >
                      {/* Half-hour vertical guides */}
                      <div className="absolute inset-0 flex pointer-events-none" aria-hidden="true">
                        {DAY_HOURS.map((hour) => (
                          <div
                            key={hour}
                            style={{ width: `${HOUR_WIDTH_PX}px` }}
                            className="shrink-0 flex border-r border-white/[0.055]"
                          >
                            <div className="w-1/2 border-r border-white/[0.025]" />
                          </div>
                        ))}
                      </div>

                      {ch.programs.map((prog) => {
                        const clampedStart = Math.max(prog.startMs, dayBounds.startMs);
                        const clampedEnd = Math.min(prog.stopMs, dayBounds.endMs);
                        if (clampedEnd <= clampedStart) return null;

                        const leftPx = ((clampedStart - dayBounds.startMs) / 3600000) * HOUR_WIDTH_PX;
                        const widthPx = Math.max(46, ((clampedEnd - clampedStart) / 3600000) * HOUR_WIDTH_PX - 4);
                        const isLive = nowMs >= prog.startMs && nowMs < prog.stopMs;
                        const isPast = nowMs >= prog.stopMs;
                        const reminded = isReminderSet(prog.id);
                        const matchesSearch =
                          query.trim().length > 0 &&
                          (prog.title.toLowerCase().includes(query.trim().toLowerCase()) ||
                            prog.description.toLowerCase().includes(query.trim().toLowerCase()));
                        const matchesTaste = !isPast && isProgramTasteMatch(prog);
                        const cat = categoryAccent(prog.categories, prog.title);
                        const progPct = isLive ? liveProgress(nowMs, prog.startMs, prog.stopMs) : 0;

                        const watchChannelNow = () =>
                          onOpenChannel({
                            name: ch.name,
                            url: ch.liveUrl,
                            autoSelect: ch.autoSelect,
                          });

                        const handleProgramActivate = () => {
                          // Future/past slots open details & reminder controls on remote click so users
                          // can set reminders without hunting for a tiny info icon; live slots tune in immediately.
                          if (isLive) {
                            watchChannelNow();
                          } else {
                            setSelectedProgram({ channel: ch, program: prog });
                          }
                        };

                        return (
                          <div
                            key={prog.id}
                            role="button"
                            tabIndex={0}
                            data-tv-gids-row={rowIdx}
                            data-tv-gids-col="program"
                            data-tv-start={clampedStart}
                            data-tv-stop={clampedEnd}
                            data-tv-channel-id={ch.id}
                            data-tv-program-id={prog.id}
                            data-tv-no-autoscroll="true"
                            data-tv-primary="true"
                            onFocus={() => {
                              timeCursorMsRef.current =
                                clampedStart + Math.min((clampedEnd - clampedStart) * 0.25, 15 * 60 * 1000);
                            }}
                            onClick={handleProgramActivate}
                            onKeyDown={(e) => {
                              if (e.key === 'Enter' || e.key === ' ') {
                                e.preventDefault();
                                handleProgramActivate();
                              }
                            }}
                            title={isLive ? `Watch ${ch.name} — ${prog.title}` : `${prog.title} — Details & reminders`}
                            style={{
                              left: `${leftPx}px`,
                              width: `${widthPx}px`,
                            }}
                            className={`absolute top-1.5 bottom-1.5 rounded-[12px] px-3.5 py-2.5 text-left overflow-hidden transition-all duration-200 cursor-pointer flex flex-col justify-between group/prog ${
                              isLive
                                ? 'bg-[#1C1E26] border border-[#E50914]/60 z-10 hover:border-[#E50914]'
                                : matchesSearch
                                  ? 'bg-[#1C1E26] border border-[#7C5CFF]/60 hover:border-[#7C5CFF]'
                                  : matchesTaste
                                    ? 'bg-[#1C1E26] border border-[#7C5CFF]/40 hover:border-[#7C5CFF]/70'
                                    : isPast
                                      ? 'bg-[#121317]/60 border border-white/10 opacity-50 hover:opacity-90'
                                      : 'bg-[#121317] border border-white/10 hover:bg-[#1C1E26] hover:border-white/20'
                            }`}
                          >
                            <div className="flex items-start justify-between gap-2 min-w-0">
                              <div className="flex items-center gap-2 min-w-0">
                                <span
                                  aria-hidden="true"
                                  className="w-2 h-2 rounded-full shrink-0"
                                  style={{ backgroundColor: isLive ? '#E50914' : cat.color }}
                                />
                                <span className={`text-[15px] font-semibold tracking-tight leading-tight truncate ${isLive ? 'text-[#FFFFFF]' : 'text-[#FFFFFF]'}`}>
                                  {prog.title}
                                </span>
                              </div>
                              <div className="flex items-center gap-1 shrink-0 pt-0.5">
                                {reminded && (
                                  <Bell className="w-3.5 h-3.5 text-[#7C5CFF]" aria-label="Reminder set" />
                                )}
                                {widthPx > 92 && (
                                  <button
                                    type="button"
                                    data-tv-skip="true"
                                    tabIndex={-1}
                                    onClick={(e) => {
                                      e.stopPropagation();
                                      setSelectedProgram({ channel: ch, program: prog });
                                    }}
                                    aria-label={`Details and reminder for ${prog.title}`}
                                    title="Details & reminders"
                                    className="w-7 h-7 rounded-full bg-white/10 hover:bg-white/20 text-[#A7ABBD] hover:text-[#FFFFFF] flex items-center justify-center opacity-0 group-hover/prog:opacity-100 focus-visible:opacity-100 transition-opacity cursor-pointer"
                                  >
                                    <Info className="w-3.5 h-3.5" aria-hidden="true" />
                                  </button>
                                )}
                              </div>
                            </div>

                            <div className="flex items-center justify-between gap-2 text-[12px] tabular-nums text-[#A7ABBD] truncate">
                              <div className="flex items-center gap-1.5 truncate">
                                {isLive && (
                                  <span className="inline-flex items-center gap-1 text-[#E50914] font-semibold">
                                    <Play className="w-2.5 h-2.5 fill-current" aria-hidden="true" />
                                    <span>LIVE</span>
                                  </span>
                                )}
                                <span>{formatTime(prog.startMs)}–{formatTime(prog.stopMs)}</span>
                                {prog.episodeNum && widthPx > 165 && (
                                  <span className="text-[#A7ABBD] truncate">· {prog.episodeNum}</span>
                                )}
                              </div>
                              {widthPx > 110 && (
                                <span className="text-[#A7ABBD] shrink-0">
                                  {formatDurationMinutes(prog.startMs, prog.stopMs)}
                                </span>
                              )}
                            </div>

                            {/* Real-time bottom progress rail for currently airing shows */}
                            {isLive && (
                              <div className="absolute inset-x-0 bottom-0 h-[3px] bg-white/10">
                                <div
                                  className="h-full w-full origin-left bg-[#E50914]"
                                  style={{ transform: `scaleX(${progPct})` }}
                                />
                              </div>
                            )}
                          </div>
                        );
                      })}
                    </div>
                  );
                })}
              </div>
            </div>
          </div>
        </div>
      )}

      {/* Cinematic Program Detail Dialog */}
      {selectedProgram && (() => {
        const { channel, program } = selectedProgram;
        const isLive = nowMs >= program.startMs && nowMs < program.stopMs;
        const isPast = nowMs >= program.stopMs;
        const reminded = isReminderSet(program.id);
        const accent = NETWORK_ACCENT[channel.network];
        const cat = categoryAccent(program.categories, program.title);
        const chLogo = resolveTvLogo(channel.name, channel.id);

        return (
          <div
            className="kino-backdrop-in fixed inset-0 z-50 bg-black/80 backdrop-blur-lg flex items-center justify-center p-4"
            onClick={() => setSelectedProgram(null)}
            role="dialog"
            aria-modal="true"
            aria-label={program.title}
          >
            <div
              className="kino-modal-in kino-panel w-full max-w-xl rounded-[20px] overflow-hidden shadow-[0_32px_90px_-12px_rgba(0,0,0,0.95)]"
              onClick={(e) => e.stopPropagation()}
            >
              <div
                className="relative h-48 w-full overflow-hidden flex items-center justify-center"
                style={{
                  background: `radial-gradient(ellipse 95% 95% at 50% 35%, ${accent.glow} 0%, ${channel.tone[0]} 45%, #121317 100%)`,
                }}
              >
                {program.iconUrl ? (
                  <img
                    src={program.iconUrl}
                    alt={program.title}
                    referrerPolicy="no-referrer"
                    className="w-full h-full object-cover"
                    onError={(e) => {
                      e.currentTarget.style.display = 'none';
                    }}
                  />
                ) : (
                  <ChannelLogo
                    logoUrl={chLogo?.logoUrl}
                    logoPlate={chLogo?.logoPlate}
                    name={channel.name}
                    monogram={channel.monogram}
                    size="lg"
                  />
                )}
                <div className="absolute inset-0 bg-gradient-to-t from-[#121317] via-[#121317]/45 to-transparent" />
                <button
                  type="button"
                  onClick={() => setSelectedProgram(null)}
                  aria-label="Close program details"
                  className="kino-btn-glass absolute top-4 right-4 w-11 h-11 rounded-full flex items-center justify-center cursor-pointer"
                >
                  <X className="w-4 h-4" aria-hidden="true" />
                </button>
                {isLive && (
                  <div className="absolute inset-x-0 bottom-0 h-[3px] bg-white/10">
                    <div
                      className="h-full w-full origin-left bg-[#E50914]"
                      style={{
                        transform: `scaleX(${liveProgress(nowMs, program.startMs, program.stopMs)})`,
                      }}
                    />
                  </div>
                )}
              </div>

              <div className="p-6 space-y-5 -mt-4 relative">
                <div className="space-y-2">
                  <div className="flex flex-wrap items-center gap-2 text-[12px] text-[#A7ABBD] tabular-nums">
                    <ChannelLogo
                      logoUrl={chLogo?.logoUrl}
                      logoPlate={chLogo?.logoPlate}
                      name={channel.name}
                      monogram={channel.monogram}
                      size="xs"
                      className="!w-7 !h-5 !rounded !p-0.5"
                    />
                    <span className="text-[#FFFFFF] font-semibold">{channel.name}</span>
                    <span aria-hidden="true">·</span>
                    <span>{formatTime(program.startMs)} – {formatTime(program.stopMs)}</span>
                    <span aria-hidden="true">·</span>
                    <span>{formatDurationMinutes(program.startMs, program.stopMs)}</span>
                    {isLive && (
                      <>
                        <span aria-hidden="true">·</span>
                        <span className="kino-live-badge">
                          <span className="kino-live-dot" aria-hidden="true" />
                          <span>LIVE · {formatRemainingMinutes(nowMs, program.stopMs)}</span>
                        </span>
                      </>
                    )}
                    {isPast && (
                      <>
                        <span aria-hidden="true">·</span>
                        <span>Aired</span>
                      </>
                    )}
                  </div>
                  <h3 className="kino-page-title text-balance leading-tight">
                    {program.title}
                  </h3>
                  {(program.episodeNum || program.categories.length > 0 || program.year) && (
                    <div className="flex flex-wrap items-center gap-2 text-[12px] text-[#A7ABBD]">
                      <span
                        className="w-2 h-2 rounded-full"
                        style={{ backgroundColor: cat.color }}
                        aria-hidden="true"
                      />
                      <span>
                        {[program.episodeNum, program.year, ...program.categories].filter(Boolean).join(' · ')}
                      </span>
                    </div>
                  )}
                </div>

                <p className="text-[15px] text-[#A7ABBD] leading-relaxed">
                  {program.description || 'Broadcast details are unavailable for this slot.'}
                </p>

                <div className="flex flex-wrap items-center gap-2.5 pt-1">
                  <button
                    type="button"
                    onClick={() => {
                      onOpenChannel({
                        name: channel.name,
                        url: channel.liveUrl,
                        autoSelect: channel.autoSelect,
                      });
                      setSelectedProgram(null);
                    }}
                    className="kino-btn-primary min-h-[44px] inline-flex items-center gap-2 px-5 py-2.5 rounded-full text-[15px] font-semibold cursor-pointer"
                  >
                    {isPast ? (
                      <RotateCcw className="w-4 h-4" aria-hidden="true" />
                    ) : (
                      <Play className="w-4 h-4 fill-current" aria-hidden="true" />
                    )}
                    <span>
                      {isLive ? `Watch ${channel.name} Live` : isPast ? `Open ${channel.name} Catch-Up` : `Open ${channel.name}`}
                    </span>
                  </button>

                  {!isPast && !isLive && (() => {
                    const existingReminder = reminders.find((r) => r.id === program.id);
                    const autoSwitchOn = Boolean(existingReminder?.autoSwitch);
                    return (
                      <>
                        <button
                          type="button"
                          onClick={() =>
                            onToggleReminder({
                              id: program.id,
                              channelId: channel.id,
                              channelName: channel.name,
                              liveUrl: channel.liveUrl,
                              autoSelect: channel.autoSelect,
                              programTitle: program.title,
                              startIso: program.startIso,
                              startMs: program.startMs,
                              autoSwitch: existingReminder ? existingReminder.autoSwitch : false,
                            })
                          }
                          className="kino-btn-glass inline-flex items-center gap-2 px-4 py-2.5 rounded-full text-sm font-medium cursor-pointer"
                        >
                          {reminded ? (
                            <BellOff className="w-4 h-4" aria-hidden="true" />
                          ) : (
                            <Bell className="w-4 h-4" aria-hidden="true" />
                          )}
                          <span>{reminded ? 'Remove Reminder' : 'Remind Me'}</span>
                        </button>

                        <button
                          type="button"
                          onClick={() => {
                            if (reminded) {
                              onToggleReminder(existingReminder!);
                            }
                            onToggleReminder({
                              id: program.id,
                              channelId: channel.id,
                              channelName: channel.name,
                              liveUrl: channel.liveUrl,
                              autoSelect: channel.autoSelect,
                              programTitle: program.title,
                              startIso: program.startIso,
                              startMs: program.startMs,
                              autoSwitch: !autoSwitchOn,
                            });
                          }}
                          className={`inline-flex items-center gap-2 px-4 py-2.5 rounded-full text-sm font-medium transition-all cursor-pointer ${
                            autoSwitchOn
                              ? 'bg-emerald-500/20 text-emerald-200 border border-emerald-400/45 shadow-[0_0_20px_-6px_rgba(52,211,153,0.45)]'
                              : 'kino-btn-glass'
                          }`}
                        >
                          <Clock className="w-4 h-4" aria-hidden="true" />
                          <span>{autoSwitchOn ? 'Auto-Switch On' : 'Auto-Switch at Start'}</span>
                        </button>
                      </>
                    );
                  })()}
                </div>
              </div>
            </div>
          </div>
        );
      })()}
    </div>
  );
}
