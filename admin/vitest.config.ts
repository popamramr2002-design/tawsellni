import { defineConfig } from 'vitest/config';
import react from '@vitejs/plugin-react';
import { fileURLToPath } from 'node:url';

const resolvePath = (path: string) => fileURLToPath(new URL(path, import.meta.url));

export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: [
      { find: /^next\/link$/, replacement: resolvePath('./tests/mocks/next-link.tsx') },
      { find: /^next\/image$/, replacement: resolvePath('./tests/mocks/next-image.tsx') },
      { find: /^@\//, replacement: `${resolvePath('./')}/` },
    ],
  },
  test: {
    environment: 'jsdom',
    globals: true,
    setupFiles: ['./tests/setup.ts'],
    include: ['tests/**/*.test.{ts,tsx}'],
    css: false,
    restoreMocks: true,
    // These page tests render long Arabic tables and type with userEvent; on a
    // slow machine one test can take more than the 5s default.
    testTimeout: 30000,
    hookTimeout: 30000,
  },
});
