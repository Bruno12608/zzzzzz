import { useState } from 'react';
import type { LogoPlate } from '@/src/data/tvChannels';

interface ChannelLogoProps {
  logoUrl?: string | null;
  logoPlate?: LogoPlate;
  name: string;
  monogram?: string;
  size?: 'xs' | 'sm' | 'md' | 'lg' | 'tile';
  className?: string;
}

const SIZE_CLASSES: Record<NonNullable<ChannelLogoProps['size']>, { box: string; img: string; text: string }> = {
  xs: {
    box: 'w-9 h-7 rounded-[8px] p-1',
    img: 'max-w-full max-h-full',
    text: 'text-[12px]',
  },
  sm: {
    box: 'w-12 h-9 rounded-[12px] p-1.5',
    img: 'max-w-full max-h-full',
    text: 'text-[12px]',
  },
  md: {
    box: 'w-16 h-11 rounded-[12px] p-2',
    img: 'max-w-full max-h-full',
    text: 'text-[12px]',
  },
  lg: {
    box: 'w-24 h-16 rounded-[20px] p-3',
    img: 'max-w-full max-h-full',
    text: 'text-[15px]',
  },
  tile: {
    box: 'h-16 sm:h-[72px] w-full max-w-[180px] rounded-[12px] px-4 py-2.5',
    img: 'max-w-full max-h-full',
    text: 'text-[18px]',
  },
};

export function ChannelLogo({
  logoUrl,
  logoPlate = 'dark',
  name,
  monogram,
  size = 'sm',
  className = '',
}: ChannelLogoProps) {
  const [errored, setErrored] = useState(false);
  const spec = SIZE_CLASSES[size];
  const isLight = logoPlate === 'light';

  if (!logoUrl || errored) {
    return (
      <div
        className={`${spec.box} flex items-center justify-center bg-[#1C1E26] border border-white/10 font-semibold text-[#FFFFFF] shrink-0 select-none ${spec.text} ${className}`}
      >
        {(monogram || name.slice(0, 2)).toUpperCase()}
      </div>
    );
  }

  return (
    <div
      className={`${spec.box} flex items-center justify-center shrink-0 overflow-hidden transition-transform duration-200 ${
        isLight
          ? 'bg-[#FFFFFF]/[0.96] shadow-[0_4px_18px_rgba(0,0,0,0.35)]'
          : 'bg-[#1C1E26]/80 ring-1 ring-white/10'
      } ${className}`}
    >
      <img
        src={logoUrl}
        alt={name}
        loading="lazy"
        decoding="async"
        referrerPolicy="no-referrer"
        onError={() => setErrored(true)}
        className={`${spec.img} w-auto h-auto object-contain select-none`}
      />
    </div>
  );
}
