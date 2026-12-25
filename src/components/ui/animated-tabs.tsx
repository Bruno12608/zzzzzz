import { motion } from 'motion/react';
import { type ReactNode } from 'react';
import { cn } from '@/src/lib/utils';

export interface AnimatedTabOption<T extends string> {
  id: T;
  label: string;
  icon?: ReactNode;
  badge?: string | number;
}

interface AnimatedTabsProps<T extends string> {
  tabs: ReadonlyArray<AnimatedTabOption<T>>;
  value: T;
  onChange: (value: T) => void;
  layoutId: string;
  ariaLabel?: string;
  size?: 'sm' | 'md';
  variant?: 'pill' | 'segmented';
  className?: string;
}

/**
 * Rounded glass segmented control with soft active pill indicator.
 */
export function AnimatedTabs<T extends string>({
  tabs,
  value,
  onChange,
  layoutId,
  ariaLabel,
  size = 'sm',
  variant = 'segmented',
  className,
}: AnimatedTabsProps<T>) {
  const isPill = variant === 'pill';

  return (
    <div
      role="tablist"
      aria-label={ariaLabel}
      className={cn(
        'kino-segmented inline-flex items-center gap-0.5 p-1 overflow-x-auto no-scrollbar max-w-full rounded-full',
        className,
      )}
    >
      {tabs.map((tab) => {
        const active = tab.id === value;
        return (
          <button
            key={tab.id}
            type="button"
            role="tab"
            aria-selected={active}
            onClick={() => onChange(tab.id)}
            className={cn(
              'relative inline-flex items-center justify-center gap-1.5 font-medium whitespace-nowrap shrink-0 cursor-pointer rounded-full transition-colors duration-200 active:scale-[0.97]',
              size === 'sm' ? 'min-h-[36px] px-3.5 text-[13px]' : 'min-h-[44px] px-4 text-[14px]',
              active
                ? 'text-[#FFFFFF] font-semibold'
                : 'text-[#A7ABBD] hover:text-[#FFFFFF]',
            )}
          >
            {active && (
              <motion.span
                layoutId={layoutId}
                aria-hidden="true"
                transition={{
                  duration: 0.24,
                  ease: [0.22, 1, 0.36, 1],
                }}
                className={cn(
                  'absolute inset-0 z-0 kino-segment-active rounded-full',
                  isPill ? 'rounded-full' : 'rounded-full',
                )}
              />
            )}
            <span className="relative z-10 inline-flex items-center gap-1.5">
              {tab.icon}
              <span>{tab.label}</span>
              {tab.badge !== undefined && (
                <span
                  className={cn(
                    'text-[12px] tabular-nums',
                    active ? 'text-[#FFFFFF]/80' : 'text-[#A7ABBD]/80',
                  )}
                >
                  {tab.badge}
                </span>
              )}
            </span>
          </button>
        );
      })}
    </div>
  );
}
