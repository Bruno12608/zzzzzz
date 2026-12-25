import { type ButtonHTMLAttributes, type ReactNode } from 'react';
import { cn } from '@/src/lib/utils';

interface ShineButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  children: ReactNode;
  variant?: 'accent' | 'light' | 'ring';
}

/**
 * Primary white/black, accent #7C5CFF, and translucent glass pill buttons.
 */
export function ShineButton({
  children,
  className,
  variant = 'accent',
  type = 'button',
  ...props
}: ShineButtonProps) {
  if (variant === 'ring') {
    return (
      <button
        type={type}
        className={cn(
          'kino-btn-glass relative inline-flex min-h-[44px] items-center justify-center gap-2 rounded-full px-4 text-[13px] font-medium text-[#FFFFFF] cursor-pointer transition-all duration-200 active:scale-[0.97] whitespace-nowrap shrink-0',
          className,
        )}
        {...props}
      >
        {children}
      </button>
    );
  }

  if (variant === 'light') {
    return (
      <button
        type={type}
        className={cn(
          'kino-btn-primary relative inline-flex min-h-[44px] items-center justify-center gap-2 rounded-full px-6 text-[15px] font-semibold text-[#000000] cursor-pointer whitespace-nowrap shrink-0',
          className,
        )}
        {...props}
      >
        {children}
      </button>
    );
  }

  return (
    <button
      type={type}
      className={cn(
        'kino-btn-accent relative inline-flex min-h-[44px] items-center justify-center gap-2 rounded-full px-5 text-[15px] font-semibold text-[#FFFFFF] cursor-pointer whitespace-nowrap shrink-0',
        className,
      )}
      {...props}
    >
      {children}
    </button>
  );
}
