import { BarChart3, Check, Cloud, LogOut, X } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { PROFILES } from '@/src/data/profiles';
import type { ProfileDefinition, ProfileId } from '@/src/types/media';

interface ProfileAvatarProps {
  profile: ProfileDefinition;
  className?: string;
  textClassName?: string;
}

export function ProfileAvatar({
  profile,
  className = 'w-8 h-8 rounded-lg',
  textClassName = 'text-sm',
}: ProfileAvatarProps) {
  return (
    <span
      style={{
        background: `linear-gradient(160deg, ${profile.tone[0]} 0%, ${profile.tone[1]} 100%)`,
        boxShadow: 'inset 0 1px 0 rgba(255,255,255,0.34), inset 0 -10px 18px rgba(0,0,0,0.24)',
      }}
      className={`relative flex items-center justify-center overflow-hidden font-display font-extrabold tracking-tight text-white shrink-0 select-none ${textClassName} ${className}`}
    >
      <span
        aria-hidden="true"
        className="pointer-events-none absolute inset-x-0 top-0 h-1/2 bg-gradient-to-b from-white/[0.18] to-transparent"
      />
      <span className="relative z-10 drop-shadow-[0_2px_6px_rgba(0,0,0,0.35)]">
        {profile.initials}
      </span>
    </span>
  );
}

interface ProfileMenuProps {
  activeProfile: ProfileDefinition;
  onSwitchProfile: (id: ProfileId) => void;
  onOpenFullPicker: () => void;
  onOpenTasteStats?: () => void;
  cloudUserEmail?: string | null;
  onSignInCloud?: () => void;
  onSignOutCloud?: () => void;
}

export function ProfileMenu({
  activeProfile,
  onSwitchProfile,
  onOpenFullPicker,
  onOpenTasteStats,
  cloudUserEmail,
  onSignInCloud,
  onSignOutCloud,
}: ProfileMenuProps) {
  const [open, setOpen] = useState(false);
  const containerRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    const onClickOutside = (e: MouseEvent) => {
      if (containerRef.current && !containerRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false);
    };
    window.addEventListener('mousedown', onClickOutside);
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('mousedown', onClickOutside);
      window.removeEventListener('keydown', onKey);
    };
  }, [open]);

  return (
    <div ref={containerRef} className="relative shrink-0">
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        aria-label={`Profile: ${activeProfile.name}. Switch profile`}
        aria-expanded={open}
        style={{
          background: `linear-gradient(145deg, ${activeProfile.tone[0]}, ${activeProfile.tone[1]})`,
        }}
        className="w-8 h-8 rounded-full border border-white/25 hover:border-white/55 flex items-center justify-center overflow-hidden transition-colors cursor-pointer"
      >
        <ProfileAvatar profile={activeProfile} className="w-full h-full rounded-full" />
      </button>

      {open && (
        <div
          role="menu"
          className="absolute right-0 top-12 w-60 rounded-[20px] bg-[#121317]/95 backdrop-blur-xl border border-white/10 shadow-2xl p-2 space-y-1 z-50"
        >
          <p className="px-3 pt-1.5 pb-1 text-[12px] text-[#A7ABBD]">Switch profile</p>
          {PROFILES.map((profile) => {
            const active = profile.id === activeProfile.id;
            return (
              <button
                key={profile.id}
                type="button"
                role="menuitem"
                onClick={() => {
                  onSwitchProfile(profile.id);
                  setOpen(false);
                }}
                className={`w-full min-h-[44px] px-3 py-2 rounded-[12px] flex items-center justify-between gap-3 text-left transition-colors cursor-pointer ${
                  active ? 'bg-[#1C1E26] border border-white/10' : 'hover:bg-white/[0.06]'
                }`}
              >
                <div className="flex items-center gap-2.5 min-w-0">
                  <ProfileAvatar
                    profile={profile}
                    className="w-8 h-8 rounded-[10px] border border-white/20"
                    textClassName="text-[11px]"
                  />
                  <span className="text-[15px] font-medium text-[#FFFFFF] truncate">
                    {profile.name}
                  </span>
                </div>
                {active && <Check className="w-4 h-4 text-[#7C5CFF] shrink-0" aria-hidden="true" />}
              </button>
            );
          })}
          <div className="h-px bg-white/10 my-1" />
          {onOpenTasteStats && (
            <button
              type="button"
              role="menuitem"
              onClick={() => {
                setOpen(false);
                onOpenTasteStats();
              }}
              className="w-full min-h-[44px] px-3 py-2 rounded-[12px] flex items-center gap-2 text-left text-[12px] font-medium text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/[0.06] transition-colors cursor-pointer"
            >
              <BarChart3 className="w-4 h-4 shrink-0" aria-hidden="true" />
              <span>Taste Stats</span>
            </button>
          )}
          <button
            type="button"
            role="menuitem"
            onClick={() => {
              setOpen(false);
              onOpenFullPicker();
            }}
            className="w-full min-h-[44px] px-3 py-2 rounded-[12px] text-left text-[12px] font-medium text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/[0.06] transition-colors cursor-pointer"
          >
            Who&apos;s watching?
          </button>

          {onSignInCloud && !cloudUserEmail && (
            <button
              type="button"
              role="menuitem"
              onClick={() => {
                setOpen(false);
                onSignInCloud();
              }}
              className="w-full min-h-[44px] px-3 py-2 rounded-[12px] flex items-center gap-2 text-left text-[12px] font-semibold text-[#000000] bg-[#FFFFFF] hover:bg-white/90 transition-colors cursor-pointer"
            >
              <Cloud className="w-4 h-4 shrink-0" aria-hidden="true" />
              <span>Sign in to sync devices</span>
            </button>
          )}

          {onSignOutCloud && cloudUserEmail && (
            <button
              type="button"
              role="menuitem"
              onClick={() => {
                setOpen(false);
                onSignOutCloud();
              }}
              className="w-full min-h-[44px] px-3 py-2 rounded-[12px] flex items-center justify-between gap-2 text-left text-[12px] font-medium text-[#A7ABBD] hover:text-[#FFFFFF] hover:bg-white/[0.06] transition-colors cursor-pointer"
            >
              <span className="truncate">{cloudUserEmail}</span>
              <LogOut className="w-4 h-4 shrink-0" aria-hidden="true" />
            </button>
          )}
        </div>
      )}
    </div>
  );
}

interface ProfilePickerModalProps {
  open: boolean;
  activeProfileId: ProfileId;
  subtitle?: string;
  onSelect: (id: ProfileId) => void;
  onClose: () => void;
}

export function ProfilePickerModal({
  open,
  activeProfileId,
  subtitle,
  onSelect,
  onClose,
}: ProfilePickerModalProps) {
  useEffect(() => {
    if (!open) return;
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
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div
      className="kino-backdrop-in fixed inset-0 z-50 bg-[#000000]/96 backdrop-blur-2xl flex items-center justify-center p-4 sm:p-6 overflow-y-auto pt-[calc(24px+env(safe-area-inset-top,0px))] pb-[calc(24px+env(safe-area-inset-bottom,0px))]"
      role="dialog"
      aria-modal="true"
      aria-label="Choose profile"
    >
      <div aria-hidden="true" className="ui-grid-backdrop pointer-events-none absolute inset-0 opacity-50" />
      <div
        aria-hidden="true"
        className="kino-ambient-glow pointer-events-none absolute w-[720px] h-[380px] rounded-full bg-[radial-gradient(ellipse,rgba(124,92,255,0.22),transparent_68%)]"
      />
      <button
        type="button"
        onClick={onClose}
        aria-label="Close profile picker"
        className="kino-btn-glass absolute top-[calc(20px+env(safe-area-inset-top,0px))] right-4 sm:right-6 w-11 h-11 rounded-full flex items-center justify-center cursor-pointer active:scale-[0.97] transition-all duration-200 z-20"
      >
        <X className="w-5 h-5" aria-hidden="true" />
      </button>

      <div className="relative z-10 w-full max-w-4xl space-y-10 text-center my-auto">
        <div className="space-y-2 kino-animate-in">
          <h2 className="kino-hero-title text-[#FFFFFF] text-[36px] sm:text-[46px] text-balance">
            Who&apos;s watching?
          </h2>
          <p className="text-[15px] text-[#A7ABBD] max-w-lg mx-auto">
            {subtitle ??
              'Personal watchlist, watch history, TV reminders & smart picks for Movies & TV Shows.'}
          </p>
        </div>

        <div className="flex flex-wrap justify-center gap-6 sm:gap-8">
          {PROFILES.map((profile, idx) => {
            const active = profile.id === activeProfileId;
            return (
              <button
                key={profile.id}
                type="button"
                onClick={() => {
                  onSelect(profile.id);
                  onClose();
                }}
                style={{ animationDelay: `${60 + idx * 55}ms` }}
                className="kino-animate-in group flex flex-col items-center gap-3.5 cursor-pointer active:scale-[0.97] transition-transform duration-200 focus-visible:outline-none"
              >
                <div
                  style={{
                    boxShadow: active
                      ? `0 0 0 3px #FFFFFF, 0 0 28px ${profile.tone[0]}AA, 0 22px 48px -12px ${profile.tone[0]}88`
                      : `0 18px 34px -16px rgba(0,0,0,0.9)`,
                  }}
                  className={`relative w-28 h-28 sm:w-36 sm:h-36 rounded-[20px] overflow-hidden transition-all duration-200 group-hover:scale-[1.05] group-hover:-translate-y-1 ${
                    active
                      ? 'ring-[3px] ring-[#7C5CFF]/60'
                      : 'ring-1 ring-white/15 group-hover:ring-[3px] group-hover:ring-white/90 group-focus-visible:ring-[3px] group-focus-visible:ring-[#7C5CFF]'
                  }`}
                >
                  <ProfileAvatar
                    profile={profile}
                    className="w-full h-full rounded-none"
                    textClassName="text-5xl sm:text-6xl font-extrabold"
                  />
                </div>
                <div className="space-y-0.5">
                  <p
                    className={`text-[15px] font-semibold transition-colors ${
                      active ? 'text-[#FFFFFF]' : 'text-[#A7ABBD] group-hover:text-[#FFFFFF]'
                    }`}
                  >
                    {profile.name}
                  </p>
                  <p className="text-[12px] text-[#A7ABBD]/80 line-clamp-2 max-w-[148px]">
                    {profile.description}
                  </p>
                </div>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}
