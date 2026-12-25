import { useEffect } from 'react';

export type TvRemoteCommand =
  | 'up'
  | 'down'
  | 'left'
  | 'right'
  | 'select'
  | 'back'
  | 'home'
  | 'playPause'
  | 'mute'
  | 'subtitles'
  | 'info';

export type TvNavDirection = 'up' | 'down' | 'left' | 'right';

export interface TvNavEventDetail {
  direction: TvNavDirection;
  element: HTMLElement;
  focusElement: (el: HTMLElement | null) => void;
}

interface UseTvRemoteNavigationOptions {
  onBack?: () => void;
  onHome?: () => void;
}

declare global {
  interface Window {
    __kinoRemoteCommand?: (command: TvRemoteCommand) => boolean;
    __kinoFocusElement?: (el: HTMLElement | null) => void;
    __kinoFocusedLabel?: string;
    __kinoGetRemoteState?: () => { focusedLabel: string; activeSection: string };
  }
}

const FOCUSABLE_SELECTOR = [
  'button:not([disabled]):not([tabindex="-1"])',
  'a[href]:not([tabindex="-1"])',
  '[role="button"]:not([aria-disabled="true"]):not([tabindex="-1"])',
  '[role="tab"]:not([aria-disabled="true"]):not([tabindex="-1"])',
  '[role="menuitemradio"]:not([aria-disabled="true"])',
  'input:not([disabled]):not([type="hidden"])',
  'select:not([disabled])',
  'textarea:not([disabled])',
  '[tabindex="0"]',
].join(',');

// Utility / decorative buttons that should never steal D-pad focus when navigating content.
const SKIP_ARIA_PATTERNS = [
  /^scroll\b/i,
  /^previous featured/i,
  /^next featured/i,
  /^clear search$/i,
  /^pin\b/i,
  /^unpin\b/i,
  /^details and reminder/i,
  /^details for /i,
  /^remove .* from (continue watching|favorites)/i,
  /^add .* to favorites$/i,
  /^watch trailer for /i,
  /^trailer for /i,
  /^play /i,
  /^show /i,
];

function getActiveScope(): ParentNode {
  const dialogs = Array.from(
    document.querySelectorAll<HTMLElement>('[role="dialog"][aria-modal="true"], [aria-modal="true"]'),
  ).filter((el) => {
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  });
  return dialogs[dialogs.length - 1] ?? document;
}

function isElementVisible(el: HTMLElement): boolean {
  if (!el.isConnected) return false;
  if (el.hasAttribute('disabled') || el.getAttribute('aria-disabled') === 'true') return false;
  if (el.closest('[aria-hidden="true"]')) return false;

  const style = getComputedStyle(el);
  if (style.visibility === 'hidden' || style.display === 'none' || style.pointerEvents === 'none') {
    return false;
  }
  const opacity = Number(style.opacity);
  if (!Number.isNaN(opacity) && opacity < 0.08) {
    return false;
  }

  // OffsetParent check fails for fixed elements or inside transforms; allow fixed/sticky.
  if (el.offsetParent === null && style.position !== 'fixed' && style.position !== 'sticky') {
    return false;
  }

  const rect = el.getBoundingClientRect();
  return rect.width >= 16 && rect.height >= 16;
}

function shouldSkipForRemote(el: HTMLElement): boolean {
  if (el.getAttribute('data-tv-skip') === 'true') return true;
  if (el.closest('[data-tv-skip-subtree="true"]')) return true;

  // Never jump onto carousel indicator dots
  if (el.getAttribute('role') === 'tab' && el.closest('[aria-label="Spotlight slides"]')) {
    return true;
  }

  // Allow explicitly marked primary elements even inside compact containers
  if (el.getAttribute('data-tv-primary') === 'true') {
    return false;
  }

  // Skip tiny floating symbols overlaid inside a focusable card/tile (e.g. hover Play/Trailer/X/Info/Star)
  const parentInteractive = el.parentElement?.closest<HTMLElement>(
    '[role="button"][tabindex="0"], [data-tv-card="true"]',
  );
  if (parentInteractive && parentInteractive !== el) {
    return true;
  }

  // Inside the topbar, only focus actual navigation tabs and main action buttons (not tiny logo/toolbar icons)
  const inTopbar = el.closest('#kino-topbar');
  if (inTopbar) {
    const tag = el.tagName.toLowerCase();
    const aria = el.getAttribute('aria-label') || '';
    if (aria === 'IkBetaalJustNiksNET Home') return true;
    if (tag === 'button' && el.getBoundingClientRect().width <= 32 && el.getBoundingClientRect().height <= 32) {
      return true;
    }
  }

  const aria = (el.getAttribute('aria-label') || '').trim();
  if (aria && SKIP_ARIA_PATTERNS.some((re) => re.test(aria))) {
    // Allow explicit "Play" buttons on hero/modals/cards that are wide primary CTAs
    if (/^play /i.test(aria) && el.getBoundingClientRect().width >= 88) {
      return false;
    }
    return true;
  }

  // Skip microscopic icon-only buttons unless inside a modal/menu/player controls
  const rect = el.getBoundingClientRect();
  const isTiny = rect.width <= 30 && rect.height <= 30;
  if (isTiny && !el.closest('[role="dialog"], [role="menu"], [data-tv-allow-compact="true"]')) {
    const text = (el.textContent || '').trim();
    if (text.length === 0) return true;
  }

  return false;
}

function getFocusableElements(includeAll = false): HTMLElement[] {
  const scope = getActiveScope();
  const raw = Array.from(scope.querySelectorAll<HTMLElement>(FOCUSABLE_SELECTOR));
  return raw.filter((el) => isElementVisible(el) && (includeAll || !shouldSkipForRemote(el)));
}

function isTypingTarget(el: Element | null): boolean {
  if (!el || !(el instanceof HTMLElement)) return false;
  const tag = el.tagName.toLowerCase();
  if (tag === 'textarea' || el.isContentEditable) return true;
  if (tag === 'input') {
    const type = ((el as HTMLInputElement).type || 'text').toLowerCase();
    return ['text', 'search', 'email', 'password', 'url', 'tel', 'number'].includes(type);
  }
  return false;
}

function collectRoots(root: Document | ShadowRoot = document, out: Array<Document | ShadowRoot> = []): Array<Document | ShadowRoot> {
  out.push(root);
  try {
    root.querySelectorAll('*').forEach((el) => {
      if (el.shadowRoot) {
        collectRoots(el.shadowRoot, out);
      }
      if (el.tagName === 'IFRAME') {
        try {
          const doc = (el as HTMLIFrameElement).contentDocument;
          if (doc && !out.includes(doc)) {
            collectRoots(doc, out);
          }
        } catch {
          // Cross-origin iframe — ignore
        }
      }
    });
  } catch {
    // Ignore access errors
  }
  return out;
}

function queryAllDeep<T extends Element = Element>(selector: string): T[] {
  const out: T[] = [];
  for (const root of collectRoots(document)) {
    try {
      root.querySelectorAll<T>(selector).forEach((el) => out.push(el));
    } catch {
      // Ignore invalid selector/root
    }
  }
  return out;
}

function findDeepVideos(): HTMLVideoElement[] {
  return queryAllDeep<HTMLVideoElement>('video');
}

function findDeepMedia(): HTMLMediaElement[] {
  return queryAllDeep<HTMLMediaElement>('video, audio');
}

function isClickableVisible(el: HTMLElement): boolean {
  if (!el.isConnected) return false;
  if (el.hasAttribute('disabled') || el.getAttribute('aria-disabled') === 'true') return false;
  const style = el.ownerDocument.defaultView?.getComputedStyle(el);
  if (style && (style.display === 'none' || style.visibility === 'hidden' || Number(style.opacity || '1') < 0.08)) {
    return false;
  }
  const r = el.getBoundingClientRect();
  return r.width >= 16 && r.height >= 16;
}

function pickBestActiveVideo(): HTMLVideoElement | null {
  const videos = findDeepVideos().filter(
    (v) => v.readyState >= 1 || Boolean(v.currentSrc || v.src),
  );
  if (videos.length === 0) return null;
  // Prefer visible video with largest area, breaking ties by most recently mounted
  let best = videos[videos.length - 1];
  let bestScore = -1;
  for (let i = 0; i < videos.length; i += 1) {
    const v = videos[i];
    const r = v.getBoundingClientRect();
    const visible = r.width >= 100 && r.height >= 60 ? 1 : 0;
    const playingBonus = !v.paused ? 500_000 : 0;
    const score = visible * 1_000_000 + playingBonus + r.width * r.height + i;
    if (score >= bestScore) {
      bestScore = score;
      best = v;
    }
  }
  return best;
}

function toggleActiveVideo(): boolean {
  const video = pickBestActiveVideo();
  if (video) {
    if (video.paused) {
      video.play().catch(() => {
        // Fallback: click a visible play button overlay if direct play() was blocked
        const playBtn = queryAllDeep<HTMLElement>(
          '.vjs-big-play-button, .plyr__control--overlaid, button[aria-label="Play" i], button[aria-label*="afspelen" i]',
        ).find(isClickableVisible);
        playBtn?.click();
      });
    } else {
      video.pause();
    }
    return true;
  }

  // Fallback for pages where the stream hasn't mounted a <video> element yet or sits inside a custom player
  const playerBtns = queryAllDeep<HTMLElement>(
    '.vjs-big-play-button, .plyr__control--overlaid, [aria-label="Play" i], [aria-label="Pause" i], [aria-label*="afspelen" i], [aria-label*="pauze" i], button[class*="play" i]',
  ).filter(isClickableVisible);
  if (playerBtns.length > 0) {
    playerBtns[0].click();
    return true;
  }

  // Last resort: trigger primary Watch/Play CTA in active scope (hero spotlight, modal, card)
  const scope = getActiveScope();
  const primaryBtn = scope.querySelector<HTMLElement>('[data-tv-primary="true"]');
  if (primaryBtn && isClickableVisible(primaryBtn)) {
    primaryBtn.click();
    return true;
  }
  const ctaBtns = Array.from(scope.querySelectorAll<HTMLElement>('button, a, [role="button"]')).filter((el) => {
    if (!isClickableVisible(el)) return false;
    const text = (el.textContent || el.getAttribute('aria-label') || '').trim();
    return /^(watch( now)?|play( now| live)?|afspelen|kijk( live| nu)?|start)$/i.test(text);
  });
  if (ctaBtns.length > 0) {
    ctaBtns[0].click();
    return true;
  }

  return false;
}

function toggleMuteActiveVideo(): boolean {
  const ev = new CustomEvent('kino-tv-mute', { bubbles: true, cancelable: true });
  window.dispatchEvent(ev);
  if (ev.defaultPrevented) {
    return true;
  }
  const media = findDeepMedia().filter(
    (m) => m.readyState >= 1 || Boolean(m.currentSrc || m.src),
  );
  if (media.length > 0) {
    const primary = pickBestActiveVideo() ?? media[media.length - 1];
    const nextMuted = !primary.muted;
    for (const m of media) {
      m.muted = nextMuted;
    }
    return true;
  }
  const muteBtn = queryAllDeep<HTMLElement>(
    '[aria-label*="mute" i], [aria-label*="unmute" i], [aria-label*="geluid" i], [aria-label*="dempen" i], .vjs-mute-control, .plyr__control[data-plyr="mute"]',
  ).find(isClickableVisible);
  if (muteBtn) {
    muteBtn.click();
    return true;
  }
  return false;
}

function toggleSubtitlesActiveVideo(): boolean {
  const ev = new CustomEvent('kino-tv-subtitles', { bubbles: true, cancelable: true });
  window.dispatchEvent(ev);
  if (ev.defaultPrevented) {
    return true;
  }
  const video = pickBestActiveVideo();
  if (video && video.textTracks && video.textTracks.length > 0) {
    const tracks = Array.from(video.textTracks);
    const preferred = tracks.filter(
      (t) => t.kind === 'subtitles' || t.kind === 'captions',
    );
    const pool = preferred.length > 0 ? preferred : tracks;
    const anyShowing = pool.some((t) => t.mode === 'showing');
    if (anyShowing) {
      pool.forEach((t) => {
        t.mode = 'disabled';
      });
    } else {
      pool.forEach((t, idx) => {
        t.mode = idx === 0 ? 'showing' : 'disabled';
      });
    }
    return true;
  }
  const ccBtn = queryAllDeep<HTMLElement>(
    '[aria-label*="subtitle" i], [aria-label*="caption" i], [aria-label*="ondertitel" i], [title*="subtitle" i], [title*="caption" i], [title*="ondertitel" i], .vjs-subs-caps-button, .plyr__control[data-plyr="captions"], button[data-testid*="subtitle" i], button[data-testid*="caption" i]',
  ).find(isClickableVisible);
  if (ccBtn) {
    ccBtn.click();
    return true;
  }
  return false;
}

/**
 * Edge-to-edge spatial scoring inspired by Apple's tvOS UIFocusSystem.
 * Avoids diagonal jumps and ignores wide-card center distortion.
 */
function scoreCandidate(
  originRect: DOMRect,
  rect: DOMRect,
  direction: TvNavDirection,
): number {
  const EPS = 4;

  if (direction === 'right') {
    // Must lie to the right (by edge or significant center shift)
    const gapX = rect.left - originRect.right;
    const centerDx = rect.left + rect.width / 2 - (originRect.left + originRect.width / 2);
    if (centerDx <= 12) return Number.POSITIVE_INFINITY;
    if (gapX < -originRect.width * 0.45) return Number.POSITIVE_INFINITY;

    const overlapY = Math.min(originRect.bottom, rect.bottom) - Math.max(originRect.top, rect.top);
    const minH = Math.max(1, Math.min(originRect.height, rect.height));
    const hasRowOverlap = overlapY > minH * 0.25;

    const primary = Math.max(0, gapX);
    const secondary = hasRowOverlap
      ? Math.abs((rect.top + rect.bottom) / 2 - (originRect.top + originRect.bottom) / 2) * 0.6
      : Math.max(
          Math.abs(rect.top - originRect.bottom),
          Math.abs(originRect.top - rect.bottom),
        ) * 6 + 380;
    return primary + secondary;
  }

  if (direction === 'left') {
    const gapX = originRect.left - rect.right;
    const centerDx = originRect.left + originRect.width / 2 - (rect.left + rect.width / 2);
    if (centerDx <= 12) return Number.POSITIVE_INFINITY;
    if (gapX < -originRect.width * 0.45) return Number.POSITIVE_INFINITY;

    const overlapY = Math.min(originRect.bottom, rect.bottom) - Math.max(originRect.top, rect.top);
    const minH = Math.max(1, Math.min(originRect.height, rect.height));
    const hasRowOverlap = overlapY > minH * 0.25;

    const primary = Math.max(0, gapX);
    const secondary = hasRowOverlap
      ? Math.abs((rect.top + rect.bottom) / 2 - (originRect.top + originRect.bottom) / 2) * 0.6
      : Math.max(
          Math.abs(rect.top - originRect.bottom),
          Math.abs(originRect.top - rect.bottom),
        ) * 6 + 380;
    return primary + secondary;
  }

  if (direction === 'down') {
    const gapY = rect.top - originRect.bottom;
    const centerDy = rect.top + rect.height / 2 - (originRect.top + originRect.height / 2);
    if (centerDy <= 12) return Number.POSITIVE_INFINITY;
    if (gapY < -originRect.height * 0.35 && centerDy < 20) return Number.POSITIVE_INFINITY;

    const overlapX = Math.min(originRect.right, rect.right) - Math.max(originRect.left, rect.left);
    const primary = Math.max(0, gapY);
    if (overlapX > EPS) {
      // Directly below in the same column — heavily favored
      const centerAlign = Math.abs(
        rect.left + rect.width / 2 - (originRect.left + originRect.width / 2),
      );
      return primary * 1.1 + centerAlign * 0.35;
    }
    const horizontalGap = Math.min(
      Math.abs(rect.left - originRect.right),
      Math.abs(originRect.left - rect.right),
    );
    return primary * 1.45 + horizontalGap * 2.2 + 180;
  }

  // direction === 'up'
  const gapY = originRect.top - rect.bottom;
  const centerDy = originRect.top + originRect.height / 2 - (rect.top + rect.height / 2);
  if (centerDy <= 12) return Number.POSITIVE_INFINITY;
  if (gapY < -originRect.height * 0.35 && centerDy < 20) return Number.POSITIVE_INFINITY;

  const overlapX = Math.min(originRect.right, rect.right) - Math.max(originRect.left, rect.left);
  const primary = Math.max(0, gapY);
  if (overlapX > EPS) {
    const centerAlign = Math.abs(
      rect.left + rect.width / 2 - (originRect.left + originRect.width / 2),
    );
    return primary * 1.1 + centerAlign * 0.35;
  }
  const horizontalGap = Math.min(
    Math.abs(rect.left - originRect.right),
    Math.abs(originRect.left - rect.right),
  );
  return primary * 1.45 + horizontalGap * 2.2 + 180;
}

/**
 * Smart Apple TV-style D-pad navigation engine for Siri Remote,
 * Bluetooth remotes, keyboard arrows, and the native iOS AirPlay remote overlay.
 */
export function useTvRemoteNavigation({ onBack, onHome }: UseTvRemoteNavigationOptions = {}) {
  useEffect(() => {
    let focusedEl: HTMLElement | null = null;
    let remoteMode = document.documentElement.getAttribute('data-display') === 'tv';
    let lastKeyAt = 0;

    const clearFocusMark = () => {
      if (focusedEl) {
        focusedEl.removeAttribute('data-tv-focused');
      }
      focusedEl = null;
    };

    const setRemoteActive = (active: boolean) => {
      remoteMode = active;
      if (active) {
        document.documentElement.setAttribute('data-tv-remote', 'active');
      } else if (document.documentElement.getAttribute('data-display') !== 'tv') {
        document.documentElement.removeAttribute('data-tv-remote');
        clearFocusMark();
      }
    };

    const scrollTargetIntoView = (el: HTMLElement, fast: boolean) => {
      // Skip window scroll if a specialized container (like TV Gids timeline) handles its own scroll
      if (el.hasAttribute('data-tv-no-autoscroll')) return;
      const rect = el.getBoundingClientRect();
      const topbar = document.getElementById('kino-topbar');
      const safeTop = topbar && !el.closest('#kino-topbar') ? topbar.getBoundingClientRect().height + 16 : 24;
      const inView =
        rect.top >= safeTop &&
        rect.bottom <= window.innerHeight - 24 &&
        rect.left >= 16 &&
        rect.right <= window.innerWidth - 16;
      if (!inView) {
        el.scrollIntoView({
          behavior: fast ? 'auto' : 'smooth',
          block: 'nearest',
          inline: 'nearest',
        });
      }
    };

    const extractFocusedLabel = (el: HTMLElement | null): string => {
      if (!el) return '';
      const aria = (el.getAttribute('aria-label') || '').trim();
      if (aria && !/^open\s/i.test(aria)) {
        return aria.replace(/\s+/g, ' ').slice(0, 44);
      }
      const titleAttr = (el.getAttribute('title') || '').trim();
      if (titleAttr) return titleAttr.replace(/\s+/g, ' ').slice(0, 44);
      const heading = el.querySelector<HTMLElement>('h1, h2, h3, h4, [data-title], strong');
      if (heading?.textContent?.trim()) {
        return heading.textContent.replace(/\s+/g, ' ').trim().slice(0, 44);
      }
      const img = el.querySelector<HTMLImageElement>('img[alt]');
      if (img?.alt?.trim()) {
        return img.alt.replace(/\s+/g, ' ').trim().slice(0, 44);
      }
      const rawText = (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
      if (rawText) return rawText.slice(0, 44);
      return aria.slice(0, 44);
    };

    const detectActiveSection = (): string => {
      const topbar = document.getElementById('kino-topbar');
      if (!topbar) return 'home';
      const activeBtn = Array.from(topbar.querySelectorAll<HTMLElement>('nav button')).find(
        (btn) => btn.getAttribute('aria-current') === 'page' || btn.className.includes('text-[#050609]'),
      );
      const txt = (activeBtn?.textContent || '').trim().toLowerCase();
      if (txt.includes('movies')) return 'movies-tv';
      if (txt.includes('sports')) return 'sports';
      if (txt === 'tv') return 'tv';
      if (txt.includes('list')) return 'mylist';
      return 'home';
    };

    window.__kinoGetRemoteState = () => ({
      focusedLabel: extractFocusedLabel(focusedEl),
      activeSection: detectActiveSection(),
    });

    const applyFocus = (el: HTMLElement | null) => {
      if (!el || !el.isConnected) return;
      const now = performance.now();
      const isRapid =
        now - lastKeyAt < 180 || document.documentElement.getAttribute('data-display') === 'tv';
      lastKeyAt = now;

      if (focusedEl && focusedEl !== el) {
        focusedEl.removeAttribute('data-tv-focused');
      }
      focusedEl = el;
      setRemoteActive(true);
      el.setAttribute('data-tv-focused', 'true');
      const label = extractFocusedLabel(el);
      window.__kinoFocusedLabel = label;
      window.dispatchEvent(new CustomEvent('kino-tv-focus', { detail: { label } }));
      try {
        el.focus({ preventScroll: true });
      } catch {
        // Some non-native focusable elements ignore preventScroll
      }
      scrollTargetIntoView(el, isRapid);
    };

    window.__kinoFocusElement = applyFocus;

    const ensureInitialFocus = (candidates: HTMLElement[]): HTMLElement | null => {
      if (candidates.length === 0) return null;
      const scope = getActiveScope();
      // Prefer explicitly marked initial target inside modal/page
      const explicit = scope.querySelector<HTMLElement>('[data-tv-autofocus="true"]');
      if (explicit && isElementVisible(explicit)) return explicit;

      const inView = candidates.filter((el) => {
        const r = el.getBoundingClientRect();
        return r.bottom > 0 && r.top < window.innerHeight && r.right > 0 && r.left < window.innerWidth;
      });
      const pool = inView.length > 0 ? inView : candidates;
      const mainFirst = pool.filter((el) => !el.closest('#kino-topbar'));
      return (mainFirst.length > 0 ? mainFirst[0] : pool[0]) ?? null;
    };

    const findActiveTopbarTab = (): HTMLElement | null => {
      const topbar = document.getElementById('kino-topbar');
      if (!topbar) return null;
      const navButtons = Array.from(
        topbar.querySelectorAll<HTMLElement>('nav button'),
      ).filter(isElementVisible);
      if (navButtons.length === 0) return null;
      // Prefer the active nav button (has text-[#050609] / motion indicator child)
      const active = navButtons.find(
        (btn) => btn.getAttribute('aria-current') === 'page' || btn.className.includes('text-[#050609]'),
      );
      return active ?? navButtons[0] ?? null;
    };

    const moveFocus = (direction: TvNavDirection): boolean => {
      const candidates = getFocusableElements(false);
      if (candidates.length === 0) return false;

      const current =
        focusedEl && document.contains(focusedEl) && isElementVisible(focusedEl)
          ? focusedEl
          : document.activeElement instanceof HTMLElement &&
              document.activeElement !== document.body &&
              isElementVisible(document.activeElement)
            ? document.activeElement
            : null;

      if (!current) {
        const first = ensureInitialFocus(candidates);
        if (!first) return false;
        applyFocus(first);
        return true;
      }

      // Let specialized 2D widgets (TV Gids, carousels, custom grids) handle exact moves first
      const navEvent = new CustomEvent<TvNavEventDetail>('kino-tv-nav', {
        bubbles: true,
        cancelable: true,
        detail: {
          direction,
          element: current,
          focusElement: applyFocus,
        },
      });
      current.dispatchEvent(navEvent);
      if (navEvent.defaultPrevented) {
        return true;
      }

      const originRect = current.getBoundingClientRect();

      // Strictly lock horizontal left/right movement inside #kino-topbar nav bar
      const currentTopbar = current.closest('#kino-topbar');
      if (currentTopbar && (direction === 'left' || direction === 'right')) {
        const barItems = candidates.filter((el) => el.closest('#kino-topbar'));
        let bestBar: HTMLElement | null = null;
        let bestBarScore = Number.POSITIVE_INFINITY;
        for (const c of barItems) {
          if (c === current) continue;
          const s = scoreCandidate(originRect, c.getBoundingClientRect(), direction);
          if (s < bestBarScore) {
            bestBarScore = s;
            bestBar = c;
          }
        }
        if (bestBar) {
          applyFocus(bestBar);
          return true;
        }
        return false;
      }

      // When pressing Left/Right inside a horizontal scrolling row, prefer items in that same row
      const rowContainer = current.closest<HTMLElement>(
        '[data-tv-row-container="true"], .kino-row-scroll, [role="tablist"]',
      );
      if (rowContainer && (direction === 'left' || direction === 'right')) {
        const rowItems = candidates.filter((el) => el !== current && rowContainer.contains(el));
        let bestInRow: HTMLElement | null = null;
        let bestRowScore = Number.POSITIVE_INFINITY;
        for (const c of rowItems) {
          const s = scoreCandidate(originRect, c.getBoundingClientRect(), direction);
          if (s < bestRowScore) {
            bestRowScore = s;
            bestInRow = c;
          }
        }
        if (bestInRow) {
          applyFocus(bestInRow);
          return true;
        }
        // Stay cleanly on the current edge card rather than jumping diagonally
        return false;
      }

      let best: HTMLElement | null = null;
      let bestScore = Number.POSITIVE_INFINITY;

      for (const candidate of candidates) {
        if (candidate === current) continue;
        // Skip elements inside the topbar during normal content left/right moves
        if (!currentTopbar && (direction === 'left' || direction === 'right') && candidate.closest('#kino-topbar')) {
          continue;
        }
        const rect = candidate.getBoundingClientRect();
        const score = scoreCandidate(originRect, rect, direction);
        if (score < bestScore) {
          bestScore = score;
          best = candidate;
        }
      }

      // When pressing Up with no content item above, jump cleanly to the active nav tab in #kino-topbar
      if (direction === 'up' && !currentTopbar && (!best || best.closest('#kino-topbar'))) {
        const activeTab = findActiveTopbarTab();
        if (activeTab && activeTab !== current) {
          applyFocus(activeTab);
          return true;
        }
      }

      // Prevent diagonal row-hopping on Left/Right when at edge of a section
      if (
        (direction === 'left' || direction === 'right') &&
        best &&
        !best.closest('#kino-topbar') &&
        bestScore > 460
      ) {
        return false;
      }

      if (!best) return false;
      applyFocus(best);
      return true;
    };

    const executeCommand = (command: TvRemoteCommand): boolean => {
      if (command === 'playPause') {
        return toggleActiveVideo();
      }
      if (command === 'mute') {
        return toggleMuteActiveVideo();
      }
      if (command === 'subtitles') {
        return toggleSubtitlesActiveVideo();
      }
      if (command === 'home') {
        clearFocusMark();
        onHome?.();
        return true;
      }
      if (command === 'back') {
        onBack?.();
        return true;
      }
      if (command === 'info') {
        const target =
          (focusedEl && document.contains(focusedEl) ? focusedEl : null) ??
          (document.activeElement instanceof HTMLElement ? document.activeElement : null);
        if (target) {
          const ev = new CustomEvent('kino-tv-info', { bubbles: true, cancelable: true });
          target.dispatchEvent(ev);
          return ev.defaultPrevented;
        }
        return false;
      }
      if (command === 'select') {
        const target =
          (focusedEl && document.contains(focusedEl) ? focusedEl : null) ??
          (document.activeElement instanceof HTMLElement && document.activeElement !== document.body
            ? document.activeElement
            : null);
        if (target) {
          target.click();
          return true;
        }
        const first = ensureInitialFocus(getFocusableElements(false));
        if (first) {
          applyFocus(first);
          return true;
        }
        return false;
      }
      return moveFocus(command);
    };

    window.__kinoRemoteCommand = executeCommand;

    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.metaKey || event.ctrlKey || event.altKey) return;

      const typing = isTypingTarget(document.activeElement);

      if (
        event.key === 'MediaPlayPause' ||
        event.key === 'MediaPlay' ||
        event.key === 'MediaPause'
      ) {
        if (toggleActiveVideo()) {
          event.preventDefault();
        }
        return;
      }

      if (
        event.key === 'Escape' ||
        event.key === 'GoBack' ||
        event.key === 'BrowserBack'
      ) {
        if (onBack) {
          event.preventDefault();
          onBack();
        }
        return;
      }

      if (typing) {
        // Allow ArrowDown to exit a search input smoothly onto results!
        if (event.key === 'ArrowDown' && moveFocus('down')) {
          event.preventDefault();
        }
        return;
      }

      switch (event.key) {
        case 'ArrowUp':
          event.preventDefault();
          moveFocus('up');
          break;
        case 'ArrowDown':
          event.preventDefault();
          moveFocus('down');
          break;
        case 'ArrowLeft':
          event.preventDefault();
          moveFocus('left');
          break;
        case 'ArrowRight':
          event.preventDefault();
          moveFocus('right');
          break;
        case 'Enter': {
          const target =
            (focusedEl && document.contains(focusedEl) ? focusedEl : null) ??
            (document.activeElement instanceof HTMLElement && document.activeElement !== document.body
              ? document.activeElement
              : null);
          if (target) {
            event.preventDefault();
            target.click();
          } else if (remoteMode) {
            const first = ensureInitialFocus(getFocusableElements(false));
            if (first) {
              event.preventDefault();
              applyFocus(first);
            }
          }
          break;
        }
        case ' ':
          if (remoteMode && focusedEl && document.contains(focusedEl)) {
            event.preventDefault();
            focusedEl.click();
          } else if (toggleActiveVideo()) {
            event.preventDefault();
          }
          break;
        case 'm':
        case 'M':
          if (toggleMuteActiveVideo()) {
            event.preventDefault();
          }
          break;
        case 'c':
        case 'C':
          if (toggleSubtitlesActiveVideo()) {
            event.preventDefault();
          }
          break;
        case 'i':
        case 'I':
          if (focusedEl && document.contains(focusedEl)) {
            const ev = new CustomEvent('kino-tv-info', { bubbles: true, cancelable: true });
            focusedEl.dispatchEvent(ev);
            if (ev.defaultPrevented) {
              event.preventDefault();
            }
          }
          break;
        case 'Backspace':
          if (remoteMode && onBack) {
            event.preventDefault();
            onBack();
          }
          break;
        default:
          break;
      }
    };

    const handlePointerActivity = (ev: Event) => {
      if (ev.type === 'pointerdown' && remoteMode && document.documentElement.getAttribute('data-display') !== 'tv') {
        setRemoteActive(false);
      }
    };

    const onExternalDisplay = (ev: Event) => {
      const detail = (ev as CustomEvent<{ connected?: boolean }> | undefined)?.detail;
      if (detail?.connected) {
        setRemoteActive(true);
        window.setTimeout(() => {
          const first = ensureInitialFocus(getFocusableElements(false));
          if (first) applyFocus(first);
        }, 120);
      }
    };

    window.addEventListener('keydown', handleKeyDown);
    window.addEventListener('pointerdown', handlePointerActivity, { passive: true });
    window.addEventListener('kino-external-display', onExternalDisplay);

    return () => {
      window.removeEventListener('keydown', handleKeyDown);
      window.removeEventListener('pointerdown', handlePointerActivity);
      window.removeEventListener('kino-external-display', onExternalDisplay);
      delete window.__kinoRemoteCommand;
      delete window.__kinoFocusElement;
      delete window.__kinoGetRemoteState;
      delete window.__kinoFocusedLabel;
      if (document.documentElement.getAttribute('data-display') !== 'tv') {
        setRemoteActive(false);
      }
    };
  }, [onBack, onHome]);
}
