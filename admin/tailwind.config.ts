import type { Config } from 'tailwindcss';

/**
 * Utilities for the pages that use them.
 *
 * Every colour is a CSS variable, so the palette in app/theme.css is the single
 * source of truth for both the hand-written CSS and the utilities: a new
 * direction changes theme.css and nothing else.
 *
 * `preflight` stays off on purpose: the panel shipped with plain CSS in
 * app/globals.css and resetting every element would restyle those pages
 * without anyone asking.
 */
const config: Config = {
  content: ['./app/**/*.{ts,tsx}', './components/**/*.{ts,tsx}'],
  corePlugins: { preflight: false },
  theme: {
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
      borderRadius: {
        xl2: 'var(--r-lg)',
      },
      boxShadow: {
        card: 'var(--elev-1)',
        lift: 'var(--elev-2)',
      },
    },
  },
  plugins: [],
};

export default config;
