#!/usr/bin/env node
// Writes public/manifest.webmanifest for the base path this build serves from.
//
// The panel is served from two places with different base paths:
//   * Freebuff Sites — https://tawsellni-admin-shzdd6.freebuff.site (base path '')
//   * GitHub Pages    — https://popamramr2002-design.github.io/tawsellni ('/tawsellni')
//
// `start_url`, `scope` and every icon URL are absolute paths, so they have to be
// written for the path the build will actually live under. npm runs this from
// `prebuild` and `predev`, so the manifest can never disagree with next.config.mjs.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const adminDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

// Keep in step with next.config.mjs (`basePath: isExport ? '/tawsellni' : ''`).
const basePath = process.env.GITHUB_PAGES === 'true' ? '/tawsellni' : '';
const scope = `${basePath}/`;
const icon = (name) => `${basePath}/icons/${name}`;

const manifest = {
  // `id` pins the installed app to the scope, so a later change to start_url
  // updates the existing home-screen icon instead of creating a second one.
  id: scope,
  name: 'عمهم — لوحة التحكم',
  short_name: 'عمهم',
  description: 'إدارة عمهم: الخدمات، التسعير، المركبات، المناطق، المدارس، المستخدمون والطلبات',
  lang: 'ar',
  dir: 'rtl',
  start_url: scope,
  scope,
  display: 'standalone',
  // Splash + status bar in the panel's own colours: light page background
  // (--bg #FFF8F6, the theme the dashboard opens in) and the terracotta brand.
  background_color: '#FFF8F6',
  theme_color: '#C2410C',
  categories: ['business', 'productivity'],
  prefer_related_applications: false,
  icons: [
    { src: icon('icon-192.png'), sizes: '192x192', type: 'image/png', purpose: 'any' },
    { src: icon('icon-512.png'), sizes: '512x512', type: 'image/png', purpose: 'any' },
    { src: icon('icon-maskable-192.png'), sizes: '192x192', type: 'image/png', purpose: 'maskable' },
    { src: icon('icon-maskable-512.png'), sizes: '512x512', type: 'image/png', purpose: 'maskable' },
  ],
};

const target = path.join(adminDir, 'public', 'manifest.webmanifest');
fs.mkdirSync(path.dirname(target), { recursive: true });
fs.writeFileSync(target, `${JSON.stringify(manifest, null, 2)}\n`, 'utf8');
console.log(`pwa: wrote public/manifest.webmanifest (scope ${scope})`);
