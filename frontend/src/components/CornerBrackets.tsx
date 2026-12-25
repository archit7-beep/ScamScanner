import React from 'react';

interface CornerBracketsProps {
  children: React.ReactNode;
  className?: string;
  size?: 'sm' | 'md';
}

export function CornerBrackets({
  children,
  className = '',
  size = 'md',
}: CornerBracketsProps) {
  const dim = size === 'sm' ? 'h-2.5 w-2.5' : 'h-3.5 w-3.5';
  return (
    <div className={`relative ${className}`}>
      <span
        aria-hidden="true"
        className={`pointer-events-none absolute left-0 top-0 border-l border-t border-[#0A0A0A] ${dim}`}
      />
      <span
        aria-hidden="true"
        className={`pointer-events-none absolute right-0 top-0 border-r border-t border-[#0A0A0A] ${dim}`}
      />
      <span
        aria-hidden="true"
        className={`pointer-events-none absolute bottom-0 left-0 border-b border-l border-[#0A0A0A] ${dim}`}
      />
      <span
        aria-hidden="true"
        className={`pointer-events-none absolute bottom-0 right-0 border-b border-r border-[#0A0A0A] ${dim}`}
      />
      {children}
    </div>
  );
}
