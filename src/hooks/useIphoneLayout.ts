import { useEffect, useState } from 'react';

export type IphoneSizeClass = 'none' | 'compact' | 'standard' | 'pro' | 'max';

export interface IphoneLayoutInfo {
  isIphone: boolean;
  isExternalTv: boolean;
  sizeClass: IphoneSizeClass;
  modelLabel: string;
  isStandalone: boolean;
}

declare global {
  interface Window {
    __KINO_EXTERNAL_TV__?: boolean;
  }
}

function isExternalTvActive(): boolean {
  if (typeof window === 'undefined') return false;
  if (window.__KINO_EXTERNAL_TV__ === true) return true;
  if (document.documentElement.getAttribute('data-display') === 'tv') return true;
  return false;
}

function detectIphoneLayout(forceExternalTv?: boolean): IphoneLayoutInfo {
  if (typeof window === 'undefined' || typeof navigator === 'undefined') {
    return { isIphone: false, isExternalTv: false, sizeClass: 'none', modelLabel: '', isStandalone: false };
  }

  const externalTv = forceExternalTv ?? isExternalTvActive();
  // When projected onto an external Apple TV / AirPlay display, always switch off
  // the narrow mobile iPhone layout so the TV renders crisp full-width 16:9 UI.
  if (externalTv) {
    return { isIphone: false, isExternalTv: true, sizeClass: 'none', modelLabel: 'Apple TV HD', isStandalone: false };
  }

  const ua = navigator.userAgent || '';
  const isIphoneUA = /iPhone|iPod/i.test(ua);
  if (!isIphoneUA) {
    return { isIphone: false, isExternalTv: false, sizeClass: 'none', modelLabel: '', isStandalone: false };
  }

  // Use portrait logical dimensions so rotation does not misclassify the model.
  const w = Math.min(window.screen.width || window.innerWidth, window.screen.height || window.innerHeight);
  const h = Math.max(window.screen.width || window.innerWidth, window.screen.height || window.innerHeight);
  const dpr = window.devicePixelRatio || 2;
  const isStandalone =
    window.matchMedia?.('(display-mode: standalone)').matches === true ||
    Boolean((navigator as Navigator & { standalone?: boolean }).standalone);

  if (w <= 320) {
    return { isIphone: true, isExternalTv: false, sizeClass: 'compact', modelLabel: 'iPhone SE', isStandalone };
  }
  if (w <= 375 && h <= 667) {
    return { isIphone: true, isExternalTv: false, sizeClass: 'compact', modelLabel: 'iPhone SE / 8', isStandalone };
  }
  if (w <= 375) {
    return { isIphone: true, isExternalTv: false, sizeClass: 'compact', modelLabel: 'iPhone Mini / X', isStandalone };
  }
  if (w <= 390) {
    return { isIphone: true, isExternalTv: false, sizeClass: 'standard', modelLabel: 'iPhone 12–14', isStandalone };
  }
  if (w <= 402) {
    return { isIphone: true, isExternalTv: false, sizeClass: 'pro', modelLabel: w >= 400 ? 'iPhone 16 Pro' : 'iPhone 14–16', isStandalone };
  }
  if (w === 414 && h >= 896 && dpr === 2) {
    return { isIphone: true, isExternalTv: false, sizeClass: 'max', modelLabel: 'iPhone XR / 11', isStandalone };
  }
  if (w === 414 && h >= 896) {
    return { isIphone: true, isExternalTv: false, sizeClass: 'max', modelLabel: 'iPhone 11 Pro Max', isStandalone };
  }
  if (w >= 430) {
    return {
      isIphone: true,
      isExternalTv: false,
      sizeClass: 'max',
      modelLabel: w >= 440 ? 'iPhone 16 Pro Max' : 'iPhone Plus / Max',
      isStandalone,
    };
  }
  return { isIphone: true, isExternalTv: false, sizeClass: 'max', modelLabel: 'iPhone Plus / Max', isStandalone };
}

export function useIphoneLayout(externalDisplayConnected?: boolean): IphoneLayoutInfo {
  const [info, setInfo] = useState<IphoneLayoutInfo>(() => detectIphoneLayout(externalDisplayConnected));

  useEffect(() => {
    const apply = (ev?: Event) => {
      const detail = (ev as CustomEvent<{ connected?: boolean }> | undefined)?.detail;
      const tvActive =
        typeof detail?.connected === 'boolean'
          ? detail.connected
          : Boolean(externalDisplayConnected) || isExternalTvActive();

      const next = detectIphoneLayout(tvActive);
      setInfo(next);
      const root = document.documentElement;
      if (next.isExternalTv) {
        root.setAttribute('data-display', 'tv');
        root.removeAttribute('data-device');
        root.removeAttribute('data-iphone-class');
        root.removeAttribute('data-iphone-model');
      } else if (next.isIphone) {
        root.removeAttribute('data-display');
        root.setAttribute('data-device', 'iphone');
        root.setAttribute('data-iphone-class', next.sizeClass);
        root.setAttribute('data-iphone-model', next.modelLabel);
      } else {
        root.removeAttribute('data-display');
        root.removeAttribute('data-device');
        root.removeAttribute('data-iphone-class');
        root.removeAttribute('data-iphone-model');
      }
    };

    apply();
    window.addEventListener('orientationchange', apply);
    window.addEventListener('resize', apply);
    window.addEventListener('kino-external-display', apply);
    return () => {
      window.removeEventListener('orientationchange', apply);
      window.removeEventListener('resize', apply);
      window.removeEventListener('kino-external-display', apply);
    };
  }, [externalDisplayConnected]);

  return info;
}
