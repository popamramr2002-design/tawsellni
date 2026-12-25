#!/usr/bin/env node
/**
 * A link to a screen that no longer exists is the defect this panel keeps
 * repeating: the row leaves the sidebar, the route leaves the app, and a link
 * to it stays on another page and 404s in front of a customer.
 *
 * This walks every internal route literal in app/ and components/ and checks
 * there is a page that answers it. It also prints the sidebar's size, so the
 * number is read from the file instead of counted by hand.
 */
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';

const files = [];
const walk = (dir) => {
  for (const entry of readdirSync(dir)) {
    if (entry === 'node_modules' || entry === '.next' || entry === 'out') continue;
    const full = path.join(dir, entry);
    if (statSync(full).isDirectory()) walk(full);
    else if (/\.(ts|tsx)$/.test(entry)) files.push(full.split(path.sep).join('/'));
  }
};
for (const dir of ['app', 'components']) if (existsSync(dir)) walk(dir);

const pageFor = (route) => {
  const clean = route.split('?')[0].replace(/\/$/, '');
  if (clean === '') return existsSync('app/page.tsx');
  return existsSync(path.join('app', clean.replace(/^\//, ''), 'page.tsx'));
};

const problems = [];
const seen = new Set();
for (const file of files) {
  const source = readFileSync(file, 'utf8');
  for (const match of source.matchAll(/(?:href|<Link\s+href)=["'](\/[^"'`$\s]*)["']/g)) {
    const route = match[1];
    if (route.startsWith('//')) continue;
    const key = `${file}:${route}`;
    if (seen.has(key)) continue;
    seen.add(key);
    if (!pageFor(route)) problems.push(`${file} links to ${route}, and no page answers it.`);
  }
}

// The sidebar's size, read from the tree itself.
const nav = readFileSync('lib/nav.ts', 'utf8');
const navBody = nav.slice(nav.indexOf('export const NAV'), nav.indexOf('export const ALL_NAV_ITEMS'));
const flat = (navBody.match(/href:\s*'/g) ?? []).length;

if (problems.length > 0) {
  console.error('Links with no screen behind them:\n' + problems.map((p) => `  ${p}`).join('\n'));
  process.exit(1);
}
console.log(`Routes: ${seen.size} internal links, every one has a page. Sidebar: ${flat} entries.`);
