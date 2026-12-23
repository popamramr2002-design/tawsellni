import type { Config } from 'tailwindcss';

/**
 * Utilities for the pages that use them.
 *
 * Every colour is a CSS variable, so the palette in app/theme.css is the single
 * source of truth for both the hand-written CSS and the utilities: a new
 * direction changes theme.css and nothing else.
 *
 * Type and radius are *replaced*, not extended. `text-sm`, `text-md`,
 * `rounded-md` … now resolve to the panel's own scale in app/globals.css, so a
 * page that writes a utility cannot pick a size the panel does not have. An
 * arbitrary value (`text-[11.5px]`) is refused by `npm run verify:type-scale`,
 * which CI runs before it builds.
 *
 * `preflight` stays off on purpose: the panel shipped with plain CSS in
 * app/globals.css and resetting every element would restyle those pages
 * without anyone asking.
 */
const config: Config = {
  content: ['./app/**/*.{ts,tsx}', './components/**/*.{ts,tsx}'],
  corePlugins: { preflight: false },
  theme: {
    // Replaces Tailwind's default type scale: one step per job, no in-between.
    fontSize: {
      '2xs': ['var(--fs-2xs)', { lineHeight: 'var(--lh-snug)' }],
      xs: ['var(--fs-xs)', { lineHeight: 'var(--lh-snug)' }],
      sm: ['var(--fs-sm)', { lineHeight: 'var(--lh-snug)' }],
      base: ['var(--fs-base)', { lineHeight: 'var(--lh-base)' }],
      md: ['var(--fs-md)', { lineHeight: 'var(--lh-tight)' }],
      lg: ['var(--fs-lg)', { lineHeight: 'var(--lh-tight)' }],
      xl: ['var(--fs-xl)', { lineHeight: 'var(--lh-tight)' }],
      '2xl': ['var(--fs-2xl)', { lineHeight: 'var(--lh-tight)' }],
    },
    // The app's radius scale: 10 / 14 / 20 / 26 / 30.
    borderRadius: {
      none: '0',
      xs: 'var(--r-xs)',
      sm: 'var(--r-sm)',
      md: 'var(--r-md)',
      lg: 'var(--r-lg)',
      xl: 'var(--r-xl)',
      pill: 'var(--r-pill)',
      full: '999px',
    },
    boxShadow: {
      none: 'none',
      card: 'var(--elev-1)',
      lift: 'var(--elev-2)',
      float: 'var(--elev-3)',
    },
    extend: {
      colors: {
        brand: 'var(--brand)',
        brandDark: 'var(--primary-dark)',
        navy: 'var(--navy)',
        page: 'var(--bg)',
        surface: 'var(--surface)',
        surface2: 'var(--surface-2)',
        line: 'var(--border)',
        ink: 'var(--text)',
        muted: 'var(--muted)',
        ok: 'var(--accent)',
        warn: 'var(--warning)',
        danger: 'var(--danger)',
      },
      spacing: {
        'sp-1': 'var(--sp-1)',
        'sp-2': 'var(--sp-2)',
        'sp-3': 'var(--sp-3)',
        'sp-4': 'var(--sp-4)',
        'sp-5': 'var(--sp-5)',
        'sp-6': 'var(--sp-6)',
        'sp-7': 'var(--sp-7)',
        'sp-8': 'var(--sp-8)',
      },
    },
  },
  plugins: [],
};

export default config;
