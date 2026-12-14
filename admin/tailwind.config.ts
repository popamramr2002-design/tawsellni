import type { Config } from 'tailwindcss';

/**
 * Utility classes for the Step 11 dashboard pages.
 *
 * `preflight` stays off on purpose: the dashboard shipped in Steps 1–10 as plain
 * CSS (`app/globals.css`) and resetting every element would restyle those pages
 * without anyone asking. Utilities still work, the old classes still work.
 */
const config: Config = {
  content: ['./app/**/*.{ts,tsx}', './components/**/*.{ts,tsx}'],
  corePlugins: { preflight: false },
  theme: {
    extend: {
      colors: {
        // Darb: terracotta primary, teal accent.
        brand: '#C2410C',
        brandDark: '#9B2F00',
        navy: '#261814',
        page: 'var(--bg)',
        surface: 'var(--surface)',
        surface2: 'var(--surface-2)',
        line: 'var(--border)',
        ink: 'var(--text)',
        muted: 'var(--muted)',
        ok: '#006A63',
        warn: '#B45309',
        danger: 'var(--danger)',
      },
      borderRadius: { xl2: '18px' },
      boxShadow: { card: '0 10px 30px rgba(0, 0, 0, 0.35)' },
    },
  },
  plugins: [],
};

export default config;
