import {
  ArrowLeft,
  ArrowRight,
  Bookmark,
  Clapperboard,
  ExternalLink,
  Home,
  Mail,
  Maximize,
  Maximize2,
  Minimize,
  Minimize2,
  RotateCw,
  Search,
  Shield,
  ShieldOff,
  Trophy,
  Tv,
  Volume2,
  VolumeX,
  X,
} from 'lucide-react';
import { motion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import { BrandLogo } from '@/src/components/BrandLogo';
import type { DesktopTvState } from '@/src/lib/desktop';
import type { NavSection } from '@/src/types/media';

interface TopBarProps {
  activeSection: NavSection;
  onSelectSection: (section: NavSection) => void;
  onOpenSearch: () => void;
  onOpenGmail?: () => void;
  solid?: boolean;
  desktopTvState?: DesktopTvState;
  onDesktopTvAction?: (
    action: 'back' | 'forward' | 'reload' | 'theater' | 'mute' | 'adblock' | 'fullscreen' | 'open-app' | 'close',
  ) => void;
}

const NAV_ITEMS: Array<{
  id: NavSection;
  label: string;
  mobileLabel?: string;
  icon: typeof Home;
}> = [
  { id: 'home', label: 'Home', icon: Home },
  { id: 'movies-tv', label: 'Movies & TV Shows', mobileLabel: 'Browse', icon: Clapperboard },
  { id: 'sports', label: 'Sports', icon: Trophy },
  { id: 'tv', label: 'TV', icon: Tv },
  { id: 'mylist', label: 'My List', icon: Bookmark },
];

export function TopBar({
  activeSection,
  onSelectSection,
  onOpenSearch,
  onOpenGmail,
  solid = false,
  desktopTvState,
  onDesktopTvAction,
}: TopBarProps) {
  const [scrolled, setScrolled] = useState(false);
  const headerRef = useRef<HTMLElement>(null);

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 20);
    onScroll();
    window.addEventListener('scroll', onScroll, { passive: true });
    return () => window.removeEventListener('scroll', onScroll);
  }, []);

  useEffect(() => {
    const el = headerRef.current;
    if (!el) return;
    const syncHeight = () => {
      const h = Math.ceil(el.getBoundingClientRect().height);
      if (h > 0) {
        document.documentElement.style.setProperty('--kino-topbar-h', `${h}px`);
      }
    };
    syncHeight();
    const ro = typeof ResizeObserver !== 'undefined' ? new ResizeObserver(syncHeight) : null;
    ro?.observe(el);
    window.addEventListener('resize', syncHeight);
    window.addEventListener('orientationchange', syncHeight);
    return () => {
      ro?.disconnect();
      window.removeEventListener('resize', syncHeight);
      window.removeEventListener('orientationchange', syncHeight);
    };
  }, []);

  return (
    <>
      {/* Top Bar: transparent over artwork, turns to blurred glass on scroll */}
      <header
        id="kino-topbar"
        ref={headerRef}
        className={`fixed top-0 inset-x-0 z-40 pt-[env(safe-area-inset-top,0px)] [transform:translateZ(0)] transition-all duration-300 ${
          solid || scrolled
            ? 'kino-glass-bar'
            : 'bg-gradient-to-b from-black/75 via-black/35 to-transparent border-b border-transparent'
        }`}
      >
        <div className="max-w-[1440px] mx-auto px-4 md:px-10 h-14 md:h-16 flex items-center justify-between gap-3">
          <button
            type="button"
            data-tv-skip="true"
            onClick={() => onSelectSection('home')}
            aria-label="IkBetaalJustNiksNET Home"
            className="group inline-flex min-h-[44px] items-center whitespace-nowrap shrink-0 cursor-pointer transition-transform duration-200 active:scale-[0.97]"
          >
            <BrandLogo />
          </button>

          {/* Desktop floating glass navigation capsule */}
          <nav
            className="hidden md:flex items-center gap-1 p-1 rounded-full kino-bottom-capsule"
            aria-label="Primary navigation"
          >
            {NAV_ITEMS.map((item) => {
              const isActive = activeSection === item.id;
              return (
                <button
                  key={item.id}
                  type="button"
                  aria-current={isActive ? 'page' : undefined}
                  onClick={() => onSelectSection(item.id)}
                  className={`relative min-h-[36px] px-4 rounded-full text-[14px] font-medium transition-colors duration-200 whitespace-nowrap shrink-0 cursor-pointer active:scale-[0.97] ${
                    isActive
                      ? 'text-[#FFFFFF]'
                      : 'text-[#A7ABBD] hover:text-[#FFFFFF]'
                  }`}
                >
                  {isActive && (
                    <motion.span
                      layoutId="topbar-nav-indicator"
                      aria-hidden="true"
                      transition={{ duration: 0.24, ease: [0.22, 1, 0.36, 1] }}
                      className="absolute inset-0 rounded-full kino-segment-active"
                    />
                  )}
                  <span className="relative z-10">{item.label}</span>
                </button>
              );
            })}
          </nav>

          <div className="flex items-center gap-2 shrink-0">
            {desktopTvState?.open && onDesktopTvAction && (
              <div className="hidden md:flex items-center gap-1 p-1 rounded-full kino-segmented mr-1">
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('back')}
                  disabled={!desktopTvState.canGoBack}
                  aria-label="Back"
                  className="w-8 h-8 rounded-full hover:bg-white/10 disabled:opacity-35 flex items-center justify-center text-[#FFFFFF] transition-colors duration-200 cursor-pointer"
                >
                  <ArrowLeft className="w-4 h-4" aria-hidden="true" />
                </button>
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('forward')}
                  disabled={!desktopTvState.canGoForward}
                  aria-label="Forward"
                  className="w-8 h-8 rounded-full hover:bg-white/10 disabled:opacity-35 flex items-center justify-center text-[#FFFFFF] transition-colors duration-200 cursor-pointer"
                >
                  <ArrowRight className="w-4 h-4" aria-hidden="true" />
                </button>
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('reload')}
                  aria-label="Reload view"
                  className="w-8 h-8 rounded-full hover:bg-white/10 flex items-center justify-center text-[#FFFFFF] transition-colors duration-200 cursor-pointer"
                >
                  <RotateCw className="w-4 h-4" aria-hidden="true" />
                </button>
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('mute')}
                  aria-label={desktopTvState.muted ? 'Unmute TV view' : 'Mute TV view'}
                  title={desktopTvState.muted ? 'Unmute' : 'Mute'}
                  className="w-8 h-8 rounded-full hover:bg-white/10 flex items-center justify-center text-[#FFFFFF] transition-colors duration-200 cursor-pointer"
                >
                  {desktopTvState.muted ? (
                    <VolumeX className="w-4 h-4 text-[#E50914]" aria-hidden="true" />
                  ) : (
                    <Volume2 className="w-4 h-4" aria-hidden="true" />
                  )}
                </button>
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('adblock')}
                  aria-label={desktopTvState.adBlockEnabled === false ? 'Enable ad & popup blocker' : 'Disable ad & popup blocker'}
                  aria-pressed={desktopTvState.adBlockEnabled !== false}
                  title={
                    desktopTvState.adBlockEnabled === false
                      ? 'Ad & popup blocker off'
                      : 'Ad, popunder & redirect blocker active'
                  }
                  className={`w-8 h-8 rounded-full flex items-center justify-center transition-colors duration-200 cursor-pointer ${
                    desktopTvState.adBlockEnabled === false
                      ? 'hover:bg-white/10 text-[#A7ABBD]'
                      : 'bg-[#7C5CFF]/25 text-[#FFFFFF] hover:bg-[#7C5CFF]/35'
                  }`}
                >
                  {desktopTvState.adBlockEnabled === false ? (
                    <ShieldOff className="w-4 h-4" aria-hidden="true" />
                  ) : (
                    <Shield className="w-4 h-4" aria-hidden="true" />
                  )}
                </button>
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('fullscreen')}
                  aria-label={desktopTvState.isFullscreen ? 'Exit fullscreen' : 'Enter fullscreen'}
                  title={desktopTvState.isFullscreen ? 'Exit fullscreen' : 'Fullscreen'}
                  className="w-8 h-8 rounded-full hover:bg-white/10 flex items-center justify-center text-[#FFFFFF] transition-colors duration-200 cursor-pointer"
                >
                  {desktopTvState.isFullscreen ? (
                    <Minimize className="w-4 h-4" aria-hidden="true" />
                  ) : (
                    <Maximize className="w-4 h-4" aria-hidden="true" />
                  )}
                </button>
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('theater')}
                  aria-label={desktopTvState.theaterMode === false ? 'Focus stream only' : 'Show full page'}
                  className="px-3 h-8 rounded-full hover:bg-white/10 flex items-center gap-1.5 text-[12px] font-medium text-[#FFFFFF] transition-colors duration-200 cursor-pointer whitespace-nowrap"
                >
                  {desktopTvState.theaterMode === false ? (
                    <>
                      <Maximize2 className="w-3.5 h-3.5" aria-hidden="true" />
                      <span>Stream Only</span>
                    </>
                  ) : (
                    <>
                      <Minimize2 className="w-3.5 h-3.5" aria-hidden="true" />
                      <span>Full Page</span>
                    </>
                  )}
                </button>
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('open-app')}
                  aria-label="Open in Chrome app window (Widevine DRM)"
                  title="If you see DRM error 1002.6001/6007, open in frameless Chrome/Brave/Edge app window (keeps your login)"
                  className="w-8 h-8 rounded-full hover:bg-white/10 flex items-center justify-center text-[#FFFFFF] transition-colors duration-200 cursor-pointer"
                >
                  <ExternalLink className="w-4 h-4" aria-hidden="true" />
                </button>
                <button
                  type="button"
                  onClick={() => onDesktopTvAction('close')}
                  aria-label="Close TV view"
                  className="px-3 h-8 rounded-full bg-white/15 hover:bg-white/25 flex items-center gap-1 text-[12px] font-medium text-[#FFFFFF] transition-colors duration-200 cursor-pointer"
                >
                  <X className="w-3.5 h-3.5" aria-hidden="true" />
                  <span>Close TV</span>
                </button>
              </div>
            )}

            {onOpenGmail && (
              <button
                type="button"
                onClick={onOpenGmail}
                aria-label="Open Gmail codes and confirmations"
                title="Gmail verification codes & sign-up links"
                className="kino-btn-glass min-w-[44px] min-h-[44px] sm:min-w-0 sm:px-4 rounded-full inline-flex items-center justify-center gap-2 text-[13px] font-medium whitespace-nowrap shrink-0 cursor-pointer"
              >
                <Mail className="w-4 h-4 text-[#FFFFFF]" aria-hidden="true" />
                <span className="hidden sm:inline">Mail</span>
              </button>
            )}

            <button
              type="button"
              onClick={onOpenSearch}
              aria-label="Search library"
              className="kino-btn-glass min-w-[44px] min-h-[44px] sm:min-w-0 sm:px-4 rounded-full inline-flex items-center justify-center gap-2 text-[13px] font-medium text-[#FFFFFF] whitespace-nowrap shrink-0 cursor-pointer"
            >
              <Search className="w-4 h-4 text-[#FFFFFF]" aria-hidden="true" />
              <span className="hidden sm:inline">Search</span>
              <kbd className="hidden sm:inline-flex items-center px-1.5 py-0.5 rounded text-[11px] font-medium bg-white/10 border border-white/10 text-[#A7ABBD] leading-none">
                ⌘K
              </kbd>
            </button>
          </div>
        </div>
      </header>

      {/* Mobile Floating Glass Capsule Bottom Bar */}
      <nav
        aria-label="Mobile navigation"
        className="md:hidden fixed inset-x-0 bottom-0 z-40 px-4 pb-[max(12px,env(safe-area-inset-bottom,0px))] pointer-events-none"
      >
        <div className="kino-bottom-capsule pointer-events-auto mx-auto max-w-[440px] px-1.5 py-1.5 flex items-center justify-between gap-1">
          {NAV_ITEMS.map((item) => {
            const isActive = activeSection === item.id;
            const Icon = item.icon;
            return (
              <button
                key={item.id}
                type="button"
                aria-current={isActive ? 'page' : undefined}
                onClick={() => onSelectSection(item.id)}
                className={`relative flex-1 min-w-0 min-h-[48px] px-2 py-1.5 rounded-full flex flex-col items-center justify-center gap-0.5 transition-all duration-200 active:scale-[0.97] cursor-pointer ${
                  isActive ? 'text-[#FFFFFF]' : 'text-[#A7ABBD] hover:text-[#FFFFFF]'
                }`}
              >
                {isActive && (
                  <motion.span
                    layoutId="bottom-capsule-indicator"
                    aria-hidden="true"
                    transition={{ duration: 0.24, ease: [0.22, 1, 0.36, 1] }}
                    className="absolute inset-0 rounded-full kino-segment-active"
                  />
                )}
                <Icon className="relative z-10 w-[18px] h-[18px] shrink-0" aria-hidden="true" />
                <span className="relative z-10 text-[11px] font-medium leading-none truncate max-w-full">
                  {item.mobileLabel ?? item.label}
                </span>
              </button>
            );
          })}
        </div>
      </nav>
    </>
  );
}
