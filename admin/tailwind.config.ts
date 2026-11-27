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
        brand: '#FF6B35',
        brandDark: '#E85A28',
        navy: '#1B3A5C',
        page: 'var(--bg)',
        surface: 'var(--surface)',
        surface2: '#1B2742',
        line: 'var(--border)',
        ink: 'var(--text)',
        muted: 'var(--muted)',
        ok: '#20C08B',
        warn: '#F5A524',
        danger: '#FF5C63',
      },
      borderRadius: { xl2: '18px' },
      boxShadow: { card: '0 10px 30px rgba(0, 0, 0, 0.35)' },
    },
  },
  plugins: [],
};

export default config;
