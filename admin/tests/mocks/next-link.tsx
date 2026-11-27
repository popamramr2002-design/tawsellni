import type { AnchorHTMLAttributes, ReactNode } from 'react';

type Props = Omit<AnchorHTMLAttributes<HTMLAnchorElement>, 'href'> & {
  href: string | { pathname?: string };
  children: ReactNode;
  prefetch?: boolean;
  replace?: boolean;
  scroll?: boolean;
};

/** Minimal stand-in for next/link so pages render outside the Next runtime. */
export default function Link({ href, children, prefetch, replace, scroll, ...rest }: Props) {
  void prefetch;
  void replace;
  void scroll;
  const to = typeof href === 'string' ? href : href?.pathname ?? '#';
  return (
    <a href={to} {...rest}>
      {children}
    </a>
  );
}
