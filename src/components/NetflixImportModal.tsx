import { Check, CheckCircle2, FileText, Heart, Loader2, Sparkles, Upload, X } from 'lucide-react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { MediaImage } from '@/src/components/MediaImage';
import { itemKey } from '@/src/data/catalog';
import { PROFILES, getProfileById } from '@/src/data/profiles';
import { buildProgressKey } from '@/src/hooks/useLibrary';
import { paletteForTitle } from '@/src/lib/api';
import {
  parseNetflixHistoryInput,
  resolveNetflixEntriesInBatches,
  type ParsedNetflixExport,
  type ResolvedNetflixMatch,
} from '@/src/lib/netflixImport';
import type { MediaItem, ProfileId, WatchProgressEntry } from '@/src/types/media';

interface NetflixImportModalProps {
  open: boolean;
  initialProfileId: ProfileId;
  getProfileStats: (profileId: ProfileId) => {
    historyCount: number;
    likedCount: number;
    watchlistCount: number;
  };
  onImport: (
    profileId: ProfileId,
    entries: WatchProgressEntry[],
    autoLikedKeys: string[],
  ) => Promise<{ added: number; total: number }>;
  onClose: () => void;
}

type Stage = 'input' | 'matching' | 'review' | 'saving' | 'done';

export function NetflixImportModal({
  open,
  initialProfileId,
  getProfileStats,
  onImport,
  onClose,
}: NetflixImportModalProps) {
  const [targetProfileId, setTargetProfileId] = useState<ProfileId>(initialProfileId);
  const [stage, setStage] = useState<Stage>('input');
  const [inputMode, setInputMode] = useState<'file' | 'paste'>('file');
  const [fileName, setFileName] = useState<string | null>(null);
  const [rawText, setRawText] = useState('');
  const [maxTitles, setMaxTitles] = useState<40 | 80 | 120>(80);
  const [autoLikeBinge, setAutoLikeBinge] = useState(true);
  const [dragOver, setDragOver] = useState(false);
  const [parseError, setParseError] = useState<string | null>(null);

  const [matchProgress, setMatchProgress] = useState({ done: 0, total: 0, matched: 0 });
  const [matchedResults, setMatchedResults] = useState<ResolvedNetflixMatch[]>([]);
  const [unmatchedTitles, setUnmatchedTitles] = useState<string[]>([]);
  const [showUnmatched, setShowUnmatched] = useState(false);
  const [importSummary, setImportSummary] = useState<{ added: number; total: number; likedCount: number } | null>(null);

  const fileInputRef = useRef<HTMLInputElement>(null);
  const abortRef = useRef<AbortController | null>(null);

  useEffect(() => {
    if (open) {
      setTargetProfileId(initialProfileId);
    } else {
      abortRef.current?.abort();
    }
  }, [open, initialProfileId]);

  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        abortRef.current?.abort();
        onClose();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  const parsed: ParsedNetflixExport | null = useMemo(() => {
    if (!rawText.trim()) return null;
    return parseNetflixHistoryInput(rawText);
  }, [rawText]);

  const targetProfile = getProfileById(targetProfileId);

  const topDetectedGenres = useMemo(() => {
    const counts = new Map<string, number>();
    for (const m of matchedResults) {
      const weight = m.episodesWatched >= 5 ? 2.5 : m.episodesWatched >= 2 ? 1.6 : 1;
      for (const g of m.item.genres) {
        counts.set(g, (counts.get(g) ?? 0) + weight);
      }
    }
    return Array.from(counts.entries())
      .sort((a, b) => b[1] - a[1])
      .map(([g]) => g)
      .slice(0, 4);
  }, [matchedResults]);

  const resetForNextProfile = (nextId?: ProfileId) => {
    abortRef.current?.abort();
    setStage('input');
    setRawText('');
    setFileName(null);
    setParseError(null);
    setMatchedResults([]);
    setUnmatchedTitles([]);
    setShowUnmatched(false);
    setImportSummary(null);
    if (fileInputRef.current) fileInputRef.current.value = '';
    if (nextId) {
      setTargetProfileId(nextId);
    } else {
      const emptyProfile = PROFILES.find(
        (p) => p.id !== targetProfileId && getProfileStats(p.id).historyCount === 0,
      );
      if (emptyProfile) setTargetProfileId(emptyProfile.id);
    }
  };

  const handleReadFile = async (file: File | undefined) => {
    if (!file) return;
    setParseError(null);
    if (file.size > 8 * 1024 * 1024) {
      setParseError('File is too large. Please upload a Netflix Viewing History CSV under 8 MB.');
      return;
    }
    try {
      const text = await file.text();
      setFileName(file.name);
      setRawText(text);
    } catch {
      setParseError('Could not read that file. Try selecting the CSV again.');
    }
  };

  const handleStartMatching = async () => {
    if (!parsed || parsed.uniqueTitles.length === 0) {
      setParseError('Upload a Netflix CSV file or paste at least one title first.');
      return;
    }
    setParseError(null);
    const toResolve = parsed.uniqueTitles.slice(0, maxTitles);
    setStage('matching');
    setMatchProgress({ done: 0, total: toResolve.length, matched: 0 });
    setMatchedResults([]);
    setUnmatchedTitles([]);

    const controller = new AbortController();
    abortRef.current = controller;

    try {
      const res = await resolveNetflixEntriesInBatches(
        toResolve,
        (done, total, matched) => setMatchProgress({ done, total, matched }),
        controller.signal,
      );
      if (controller.signal.aborted) return;
      setMatchedResults(res.matched);
      setUnmatchedTitles(res.unmatched);
      setStage('review');
    } catch {
      if (controller.signal.aborted) return;
      setParseError('Matching was interrupted. Please try again.');
      setStage('input');
    }
  };

  const handleSaveToProfile = async () => {
    if (matchedResults.length === 0) return;
    setStage('saving');

    const entries: WatchProgressEntry[] = matchedResults.map((m) => {
      const kind = m.item.kind;
      const key = buildProgressKey(kind, m.item.id, 1, 1);
      return {
        key,
        kind,
        id: m.item.id,
        title: m.item.title,
        year: m.item.year,
        genres: m.item.genres.slice(0, 6),
        synopsis: (m.item.synopsis || '').slice(0, 600),
        tone: paletteForTitle(kind, m.item.id),
        posterUrl: m.item.posterUrl ?? null,
        backdropUrl: m.item.backdropUrl ?? null,
        season: 1,
        episode: 1,
        episodeTitle: kind === 'movie' ? null : `${m.episodesWatched} ep watched on Netflix`,
        position: 0,
        duration: 0,
        completed: true,
        updatedAt: Math.max(1, Math.floor(m.lastWatchedMs || Date.now())),
      };
    });

    const autoLikedKeys = autoLikeBinge
      ? matchedResults
          .filter((m) => m.item.kind !== 'movie' && m.episodesWatched >= 5)
          .map((m) => itemKey(m.item.kind, m.item.id))
      : [];

    const summary = await onImport(targetProfileId, entries, autoLikedKeys);
    setImportSummary({ ...summary, likedCount: autoLikedKeys.length });
    setStage('done');
  };

  if (!open) return null;

  const progressPct =
    matchProgress.total > 0 ? Math.round((matchProgress.done / matchProgress.total) * 100) : 0;

  return (
    <div
      className="fixed inset-0 z-50 bg-black/85 backdrop-blur-xl overflow-y-auto p-4 md:p-8 flex items-start justify-center"
      onClick={() => {
        abortRef.current?.abort();
        onClose();
      }}
      role="dialog"
      aria-modal="true"
      aria-label="Import Netflix Watch History"
    >
      <div
        className="w-full max-w-3xl rounded-[20px] bg-[#121317] border border-white/10 overflow-hidden shadow-2xl my-auto"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="p-6 md:p-7 border-b border-white/10 flex items-start justify-between gap-4">
          <div className="space-y-1.5">
            <div className="flex items-center gap-2 text-[12px] text-[#A7ABBD]">
              <Sparkles className="w-3.5 h-3.5 text-[#7C5CFF]" aria-hidden="true" />
              <span>Smart Taste Setup</span>
            </div>
            <h2 className="kino-page-title text-[#FFFFFF]">
              Import Netflix History
            </h2>
            <p className="text-[15px] text-[#A7ABBD]">
              Seed each person&apos;s profile so recommendations, Match Tonight, and episode calendars learn their taste immediately.
            </p>
          </div>
          <button
            type="button"
            onClick={() => {
              abortRef.current?.abort();
              onClose();
            }}
            aria-label="Close import modal"
            className="kino-btn-glass w-11 h-11 rounded-full flex items-center justify-center text-[#FFFFFF] shrink-0 cursor-pointer active:scale-[0.97] transition-all duration-200"
          >
            <X className="w-5 h-5" aria-hidden="true" />
          </button>
        </div>

        <div className="p-6 md:p-7 space-y-6">
          {/* Profile Selector */}
          <div className="space-y-2.5">
            <p className="text-[12px] font-medium text-[#A7ABBD]">
              1. Choose household profile
            </p>
            <div className="flex flex-wrap gap-2">
              {PROFILES.map((profile) => {
                const active = profile.id === targetProfileId;
                const stats = getProfileStats(profile.id);
                const disabled = stage === 'matching' || stage === 'saving';
                return (
                  <button
                    key={profile.id}
                    type="button"
                    disabled={disabled}
                    onClick={() => setTargetProfileId(profile.id)}
                    aria-pressed={active}
                    className={`min-h-[44px] inline-flex items-center gap-2 pl-2 pr-3.5 py-1.5 rounded-full text-[12px] font-medium transition-all duration-200 border cursor-pointer disabled:opacity-40 active:scale-[0.97] ${
                      active
                        ? 'bg-[#FFFFFF] text-[#000000] border-white font-semibold'
                        : 'bg-[#1C1E26] text-[#FFFFFF] border-white/10 hover:bg-white/[0.12]'
                    }`}
                  >
                    <span
                      className="w-7 h-7 rounded-full flex items-center justify-center text-[10px] font-bold text-white shrink-0"
                      style={{
                        background: `linear-gradient(135deg, ${profile.tone[0]}, ${profile.tone[1]})`,
                      }}
                    >
                      {profile.initials}
                    </span>
                    <span>{profile.name}</span>
                    <span
                      className={`text-[11px] font-mono ${
                        active ? 'text-[#000000]/70' : 'text-[#A7ABBD]'
                      }`}
                    >
                      {stats.historyCount}
                    </span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Stage: Input */}
          {stage === 'input' && (
            <div className="space-y-5">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <p className="text-[12px] font-medium text-[#A7ABBD]">
                  2. Add {targetProfile.name}&apos;s viewing history
                </p>
                <div className="kino-segmented flex items-center gap-1 p-1 rounded-full">
                  <button
                    type="button"
                    onClick={() => setInputMode('file')}
                    className={`min-h-[40px] px-4 py-1 rounded-full text-[12px] font-medium cursor-pointer transition-all duration-200 ${
                      inputMode === 'file' ? 'kino-segment-active text-[#FFFFFF] font-semibold' : 'text-[#A7ABBD] hover:text-[#FFFFFF]'
                    }`}
                  >
                    CSV File
                  </button>
                  <button
                    type="button"
                    onClick={() => setInputMode('paste')}
                    className={`min-h-[40px] px-4 py-1 rounded-full text-[12px] font-medium cursor-pointer transition-all duration-200 ${
                      inputMode === 'paste' ? 'kino-segment-active text-[#FFFFFF] font-semibold' : 'text-[#A7ABBD] hover:text-[#FFFFFF]'
                    }`}
                  >
                    Paste List
                  </button>
                </div>
              </div>

              {inputMode === 'file' ? (
                <div
                  onDragOver={(e) => {
                    e.preventDefault();
                    setDragOver(true);
                  }}
                  onDragLeave={() => setDragOver(false)}
                  onDrop={(e) => {
                    e.preventDefault();
                    setDragOver(false);
                    const file = e.dataTransfer.files?.[0];
                    void handleReadFile(file);
                  }}
                  onClick={() => fileInputRef.current?.click()}
                  role="button"
                  tabIndex={0}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' || e.key === ' ') {
                      e.preventDefault();
                      fileInputRef.current?.click();
                    }
                  }}
                  className={`rounded-[20px] border border-dashed p-8 text-center cursor-pointer transition-all duration-200 space-y-2.5 active:scale-[0.99] ${
                    dragOver
                      ? 'border-[#7C5CFF] bg-[#7C5CFF]/15'
                      : 'border-white/20 bg-[#1C1E26] hover:bg-white/[0.08]'
                  }`}
                >
                  <input
                    ref={fileInputRef}
                    type="file"
                    accept=".csv,.txt,text/csv,text/plain"
                    className="hidden"
                    onChange={(e) => void handleReadFile(e.target.files?.[0])}
                  />
                  <div className="w-12 h-12 rounded-full bg-white/[0.08] flex items-center justify-center mx-auto text-[#FFFFFF]">
                    {fileName ? <FileText className="w-5 h-5" aria-hidden="true" /> : <Upload className="w-5 h-5" aria-hidden="true" />}
                  </div>
                  <p className="text-[15px] font-medium text-[#FFFFFF]">
                    {fileName ? fileName : 'Drop NetflixViewingHistory.csv here or click to browse'}
                  </p>
                  <p className="text-[12px] text-[#A7ABBD] max-w-md mx-auto leading-relaxed">
                    On Netflix.com: <span className="text-[#FFFFFF]">Account → Profiles → {targetProfile.name} → Viewing Activity → Download all</span>
                  </p>
                </div>
              ) : (
                <div className="space-y-2">
                  <textarea
                    value={rawText}
                    onChange={(e) => {
                      setFileName(null);
                      setRawText(e.target.value);
                    }}
                    rows={6}
                    placeholder={'One title per line (or paste CSV rows):\nDark: Season 3: The Paradise\nSeverance\nInception\nStranger Things: Season 4: Chapter Nine'}
                    className="kino-input w-full p-4 rounded-[12px] text-[12px] font-mono text-[#FFFFFF] placeholder:text-[#A7ABBD]/60 resize-y"
                  />
                  <p className="text-[12px] text-[#A7ABBD]">
                    Supports exported CSV rows or plain movie/show titles (one per line).
                  </p>
                </div>
              )}

              {parseError && (
                <p className="text-[12px] text-red-300">{parseError}</p>
              )}

              {/* Parsed Preview & Options */}
              {parsed && parsed.uniqueTitles.length > 0 && (
                <div className="p-4 rounded-[20px] bg-[#1C1E26] border border-white/10 space-y-4">
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div>
                      <p className="text-[15px] font-semibold text-[#FFFFFF]">
                        {parsed.totalRows} entries → {parsed.uniqueTitles.length} unique titles detected
                      </p>
                      <p className="text-[12px] text-[#A7ABBD]">
                        Episodes grouped automatically. Most recent &amp; binged titles prioritized first.
                      </p>
                    </div>
                    <div className="kino-segmented flex items-center gap-1 p-1 rounded-full">
                      {([40, 80, 120] as const).map((cap) => (
                        <button
                          key={cap}
                          type="button"
                          onClick={() => setMaxTitles(cap)}
                          className={`min-h-[36px] px-3 py-1 rounded-full text-[12px] font-mono cursor-pointer transition-colors ${
                            maxTitles === cap ? 'bg-[#FFFFFF] text-[#000000] font-semibold' : 'text-[#A7ABBD] hover:text-[#FFFFFF]'
                          }`}
                        >
                          {cap}
                        </button>
                      ))}
                    </div>
                  </div>

                  <label className="flex items-center gap-2.5 text-[12px] text-[#A7ABBD] cursor-pointer min-h-[36px]">
                    <input
                      type="checkbox"
                      checked={autoLikeBinge}
                      onChange={(e) => setAutoLikeBinge(e.target.checked)}
                      className="w-4 h-4 accent-[#7C5CFF] cursor-pointer"
                    />
                    <span>Auto-like binged series (5+ episodes watched) for stronger recommendations</span>
                  </label>

                  <div className="flex flex-wrap gap-1.5 max-h-24 overflow-y-auto">
                    {parsed.uniqueTitles.slice(0, 18).map((u) => (
                      <span
                        key={`${u.title}-${u.lastWatchedMs}`}
                        className="text-[12px] px-3 py-1 rounded-full bg-[#121317] border border-white/10 text-[#FFFFFF]"
                      >
                        {u.title}
                        {u.episodesWatched > 1 ? ` (${u.episodesWatched} ep)` : ''}
                      </span>
                    ))}
                    {parsed.uniqueTitles.length > 18 && (
                      <span className="text-[12px] px-2.5 py-1 text-[#A7ABBD]">
                        +{parsed.uniqueTitles.length - 18} more
                      </span>
                    )}
                  </div>
                </div>
              )}

              <div className="flex items-center justify-end gap-3 pt-1">
                <button
                  type="button"
                  onClick={onClose}
                  className="kino-btn-glass min-h-[44px] px-5 py-2 rounded-full text-[15px] font-medium cursor-pointer active:scale-[0.97] transition-all duration-200"
                >
                  Cancel
                </button>
                <button
                  type="button"
                  disabled={!parsed || parsed.uniqueTitles.length === 0}
                  onClick={() => void handleStartMatching()}
                  className="kino-btn-primary min-h-[44px] inline-flex items-center gap-2 px-6 py-2.5 rounded-full text-[15px] font-semibold disabled:opacity-40 disabled:cursor-not-allowed cursor-pointer active:scale-[0.97] transition-all duration-200"
                >
                  <Sparkles className="w-4 h-4" aria-hidden="true" />
                  <span>
                    Match {parsed ? Math.min(maxTitles, parsed.uniqueTitles.length) : 0} Titles
                  </span>
                </button>
              </div>
            </div>
          )}

          {/* Stage: Matching */}
          {stage === 'matching' && (
            <div className="py-10 space-y-5 text-center">
              <Loader2 className="w-8 h-8 animate-spin text-[#7C5CFF] mx-auto" aria-hidden="true" />
              <div className="space-y-1">
                <p className="text-[18px] font-semibold text-[#FFFFFF]">
                  Matching {targetProfile.name}&apos;s titles with IkBetaalJustNiksNET catalog...
                </p>
                <p className="text-[12px] text-[#A7ABBD]">
                  {matchProgress.done} of {matchProgress.total} checked · {matchProgress.matched} matched with posters &amp; genres
                </p>
              </div>
              <div className="max-w-sm mx-auto h-1.5 rounded-full bg-white/10 overflow-hidden">
                <div
                  className="h-full bg-[#7C5CFF] transition-all duration-300"
                  style={{ width: `${progressPct}%` }}
                />
              </div>
              <button
                type="button"
                onClick={() => {
                  abortRef.current?.abort();
                  setStage('input');
                }}
                className="min-h-[44px] px-4 text-[12px] text-[#A7ABBD] hover:text-[#FFFFFF] cursor-pointer"
              >
                Cancel
              </button>
            </div>
          )}

          {/* Stage: Review */}
          {stage === 'review' && (
            <div className="space-y-5">
              <div className="p-4 rounded-[20px] bg-[#1C1E26] border border-white/10 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                <div className="space-y-1">
                  <p className="text-[15px] font-semibold text-[#FFFFFF]">
                    Matched {matchedResults.length} titles for {targetProfile.name}
                  </p>
                  <p className="text-[12px] text-[#A7ABBD]">
                    {topDetectedGenres.length > 0
                      ? `Top tastes detected: ${topDetectedGenres.join(' · ')}`
                      : 'Ready to power smart recommendations & Match Tonight'}
                  </p>
                </div>
                {unmatchedTitles.length > 0 && (
                  <button
                    type="button"
                    onClick={() => setShowUnmatched((v) => !v)}
                    className="min-h-[40px] text-[12px] text-[#A7ABBD] hover:text-[#FFFFFF] underline cursor-pointer self-start sm:self-center"
                  >
                    {unmatchedTitles.length} skipped
                  </button>
                )}
              </div>

              {showUnmatched && unmatchedTitles.length > 0 && (
                <div className="p-3 rounded-[12px] bg-[#1C1E26] border border-white/10 text-[12px] text-[#A7ABBD] max-h-24 overflow-y-auto">
                  Skipped (no exact catalog match): {unmatchedTitles.join(', ')}
                </div>
              )}

              {matchedResults.length > 0 ? (
                <div className="grid grid-cols-3 sm:grid-cols-5 md:grid-cols-6 gap-3 max-h-[300px] overflow-y-auto pr-1">
                  {matchedResults.map((m) => {
                    const cardItem: MediaItem = {
                      ...m.item,
                      tone: paletteForTitle(m.item.kind, m.item.id),
                    };
                    const binged = m.item.kind !== 'movie' && m.episodesWatched >= 5 && autoLikeBinge;
                    return (
                      <div key={`${m.item.kind}-${m.item.id}`} className="space-y-1">
                        <div className="relative aspect-[2/3] rounded-[12px] overflow-hidden bg-[#1C1E26] border border-white/10">
                          <MediaImage item={cardItem} variant="poster" className="w-full h-full" />
                          {binged && (
                            <span
                              title="Auto-liked (5+ episodes)"
                              className="absolute top-1.5 right-1.5 w-6 h-6 rounded-full bg-black/80 flex items-center justify-center text-[#E50914]"
                            >
                              <Heart className="w-3 h-3 fill-current" aria-hidden="true" />
                            </span>
                          )}
                        </div>
                        <p className="text-[12px] font-medium text-[#FFFFFF] truncate">{m.item.title}</p>
                      </div>
                    );
                  })}
                </div>
              ) : (
                <p className="text-[15px] text-[#A7ABBD] text-center py-6">
                  No exact catalog matches found for this batch. Try uploading a standard Netflix CSV export or pasting titles.
                </p>
              )}

              <div className="flex items-center justify-between gap-3 pt-1">
                <button
                  type="button"
                  onClick={() => setStage('input')}
                  className="kino-btn-glass min-h-[44px] px-5 py-2 rounded-full text-[15px] font-medium cursor-pointer active:scale-[0.97] transition-all duration-200"
                >
                  Back
                </button>
                <button
                  type="button"
                  disabled={matchedResults.length === 0}
                  onClick={() => void handleSaveToProfile()}
                  className="kino-btn-primary min-h-[44px] inline-flex items-center gap-2 px-6 py-2.5 rounded-full text-[15px] font-semibold disabled:opacity-40 cursor-pointer active:scale-[0.97] transition-all duration-200"
                >
                  <Check className="w-4 h-4" aria-hidden="true" />
                  <span>Import {matchedResults.length} Titles to {targetProfile.name}</span>
                </button>
              </div>
            </div>
          )}

          {/* Stage: Saving */}
          {stage === 'saving' && (
            <div className="py-10 space-y-4 text-center">
              <Loader2 className="w-8 h-8 animate-spin text-[#7C5CFF] mx-auto" aria-hidden="true" />
              <p className="text-[15px] font-medium text-[#FFFFFF]">
                Saving watch history &amp; syncing {targetProfile.name}&apos;s profile...
              </p>
            </div>
          )}

          {/* Stage: Done */}
          {stage === 'done' && importSummary && (
            <div className="py-8 space-y-5 text-center">
              <CheckCircle2 className="w-11 h-11 text-emerald-400 mx-auto" aria-hidden="true" />
              <div className="space-y-1.5">
                <h3 className="kino-section-title text-[#FFFFFF]">
                  {targetProfile.name}&apos;s taste profile is ready
                </h3>
                <p className="text-[15px] text-[#A7ABBD]">
                  Added {importSummary.added} new titles ({importSummary.total} total in history
                  {importSummary.likedCount > 0 ? ` · ${importSummary.likedCount} binged shows liked` : ''}).
                </p>
                <p className="text-[12px] text-[#A7ABBD]">
                  Home recommendations, Match Tonight, and the Episode Calendar updated immediately.
                </p>
              </div>
              <div className="flex flex-wrap items-center justify-center gap-3 pt-2">
                <button
                  type="button"
                  onClick={() => resetForNextProfile()}
                  className="kino-btn-glass min-h-[44px] px-5 py-2 rounded-full text-[15px] font-medium cursor-pointer active:scale-[0.97] transition-all duration-200"
                >
                  Import Another Profile
                </button>
                <button
                  type="button"
                  onClick={onClose}
                  className="kino-btn-primary min-h-[44px] px-6 py-2 rounded-full text-[15px] font-semibold cursor-pointer active:scale-[0.97] transition-all duration-200"
                >
                  Done
                </button>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
