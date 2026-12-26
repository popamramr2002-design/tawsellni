#!/usr/bin/env node
/**
 * Every setting has one tab, and no setting is in two.
 *
 * He asked for the settings to be gathered into tabs. The risk in a tabbed screen
 * is not the tabs — it is a setting that lands in none of them and disappears, or
 * one that lands in two and gets edited from both. This check makes both a build
 * error.
 *
 *   node scripts/verify-settings-tabs.mjs
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const admin = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const catalogue = readFileSync(path.join(admin, 'lib/settings-catalogue.ts'), 'utf8');
const tabsSource = readFileSync(path.join(admin, 'lib/settings-tabs.ts'), 'utf8');

const keys = [...catalogue.matchAll(/^ {2}([a-z0-9_]+): \{\n {4}label:/gm)].map((m) => m[1]);
const tabs = [...tabsSource.matchAll(/id: '([a-z]+)',\n {4}label: '([^']*)',\n {4}keys: \[([\s\S]*?)\n {4}\],/g)].map(
  (m) => ({ id: m[1], label: m[2], keys: [...m[3].matchAll(/'([a-z0-9_]+)'/g)].map((k) => k[1]) }),
);

const seen = new Map();
const twice = [];
for (const tab of tabs) {
  for (const key of tab.keys) {
    if (seen.has(key)) twice.push(`${key} — في «${seen.get(key)}» و«${tab.label}»`);
    else seen.set(key, tab.label);
  }
}
const missing = keys.filter((key) => !seen.has(key));
const unknown = [...seen.keys()].filter((key) => !keys.includes(key));

let failed = false;
if (twice.length > 0) {
  failed = true;
  console.error('Settings in more than one tab:');
  for (const line of twice) console.error(`  ${line}`);
}
if (missing.length > 0) {
  failed = true;
  console.error('Settings in no tab — they would disappear from the screen:');
  for (const key of missing) console.error(`  ${key}`);
}
if (unknown.length > 0) {
  failed = true;
  console.error('Keys in a tab that the catalogue does not have:');
  for (const key of unknown) console.error(`  ${key}`);
}
if (failed) process.exit(1);

console.log(`${keys.length} settings in ${tabs.length} tabs, each in exactly one.`);
