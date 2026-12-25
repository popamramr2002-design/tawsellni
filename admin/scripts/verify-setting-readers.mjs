#!/usr/bin/env node
/**
 * Every control reads something.
 *
 * A setting the panel lets you edit, that no line of code and no database
 * function ever reads, is worse than a missing setting: it looks real, it saves
 * without an error, and nothing changes. The panel had four of those —
 * `system_state` (the maintenance switch), `launch_phase`, `deposit_pct` and
 * `shipment_auto_assign_deadline_minutes`.
 *
 * The check reads the catalogue and looks for each key in the app's Dart code
 * and in the bodies of the SQL functions, views and policies. A key with no
 * reader must carry a `noReader` reason in the catalogue, which is what the
 * screen shows instead of pretending. Any other unread key fails the build.
 *
 *   node scripts/verify-setting-readers.mjs           # check
 *   node scripts/verify-setting-readers.mjs --write   # rewrite docs/SETTINGS-HOMES.md
 */
import { readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const admin = path.resolve(here, '..');
const repo = path.resolve(admin, '..');
const write = process.argv.includes('--write');

const catalogueSource = readFileSync(path.join(admin, 'lib/settings-catalogue.ts'), 'utf8');
// One entry per key: the key line up to the next key line. Parsed per entry so a
// marker can never be attributed to the entry above it.
const entries = new Map();
{
  const starts = [...catalogueSource.matchAll(/^ {2}([a-z0-9_]+): \{/gm)];
  starts.forEach((match, index) => {
    const end = index + 1 < starts.length ? starts[index + 1].index : catalogueSource.length;
    entries.set(match[1], catalogueSource.slice(match.index, end));
  });
}
const keys = [...entries.keys()];
const marked = new Map();
for (const [key, body] of entries) {
  const marker = body.match(/noReader: '([^']*)'/);
  if (marker) marked.set(key, marker[1]);
}

function files(root, extensions, skip = []) {
  const out = [];
  const walk = (dir) => {
    for (const name of readdirSync(dir)) {
      const full = path.join(dir, name);
      if (skip.some((s) => full.includes(s))) continue;
      const st = statSync(full);
      if (st.isDirectory()) walk(full);
      else if (extensions.some((e) => full.endsWith(e))) out.push(full);
    }
  };
  walk(root);
  return out;
}

// The app: any Dart file that names the key is a reader, because naming it is
// how a row is looked up.
const appFiles = files(path.join(repo, 'lib'), ['.dart']);
const appSource = appFiles.map((f) => [f, readFileSync(f, 'utf8')]);

// The database: only the body of a function, view or policy counts. A seed
// `insert into app_settings` is not a reader — that is the mistake that let
// these four through.
const sqlFiles = files(path.join(repo, 'supabase'), ['.sql']);
const sqlBodies = [];
for (const file of sqlFiles) {
  const source = readFileSync(file, 'utf8');
  for (const match of source.matchAll(/create (?:or replace )?function[\s\S]*?\$\$([\s\S]*?)\$\$/gi)) {
    sqlBodies.push([file, match[1]]);
  }
  for (const match of source.matchAll(/create (?:or replace )?(?:view|policy)[\s\S]*?;/gi)) {
    sqlBodies.push([file, match[0]]);
  }
}

const readers = new Map(keys.map((key) => [key, { app: [], sql: [] }]));
for (const [file, source] of appSource) {
  for (const key of keys) if (source.includes(key)) readers.get(key).app.push(path.relative(repo, file));
}
for (const [file, body] of sqlBodies) {
  for (const key of keys) if (body.includes(key)) readers.get(key).sql.push(path.relative(repo, file));
}

const unread = keys.filter((key) => {
  const r = readers.get(key);
  return r.app.length === 0 && r.sql.length === 0;
});
const unmarked = unread.filter((key) => !marked.has(key));
const staleMarker = [...marked.keys()].filter((key) => !unread.includes(key));

// Keys that the app itself writes, not only reads: the panel is no longer the
// only place the value can change, and the two writers replace the whole row.
const appWriters = appSource
  .filter(([, source]) => /from\('app_settings'\)[\s\S]{0,400}?(upsert|update|insert)\(/.test(source))
  .map(([file, source]) => [path.relative(repo, file), keys.filter((key) => source.includes(key))])
  .filter(([, written]) => written.length > 0);

if (write) {
  const rows = keys.map((key) => {
    const r = readers.get(key);
    const state = r.app.length || r.sql.length ? '' : marked.has(key) ? `لا قارئ — ${marked.get(key)}` : 'لا قارئ';
    const where = [...new Set([...r.app.slice(0, 2), ...r.sql.slice(0, 2)])].join('<br>') || '—';
    return `| \`${key}\` | ${state || 'مقروء'} | ${where} |`;
  });
  writeFileSync(
    path.join(repo, 'docs/SETTINGS-HOMES.md'),
    [
      '# بيوت الإعدادات',
      '',
      'مولّد من `admin/scripts/verify-setting-readers.mjs --write`. متعدّلش بإيدك.',
      '',
      '| المفتاح | الحالة | القارئ |',
      '| --- | --- | --- |',
      ...rows,
      '',
      '## مفاتيح التطبيق نفسه بيكتبها',
      '',
      'اللوحة مش البيت الوحيد للقيمة: الملفات دي بتكتب الصف كله، فآخر واحد بيحفظ بيمسح تعديل التاني.',
      '',
      ...(appWriters.length === 0
        ? ['مفيش.']
        : appWriters.map(([file, written]) => `- \`${file}\` — ${written.map((k) => `\`${k}\``).join('، ')}`)),
      '',
    ].join('\n'),
  );
}

let failed = false;
if (unmarked.length > 0) {
  failed = true;
  console.error('Settings with no reader and no reason in the catalogue:');
  for (const key of unmarked) console.error(`  ${key}`);
  console.error('Either give it a reader, delete the row, or add noReader to its catalogue entry.');
}
if (staleMarker.length > 0) {
  failed = true;
  console.error('Catalogue says these are unread, but something reads them now:');
  for (const key of staleMarker) console.error(`  ${key} — remove noReader`);
}
if (failed) process.exit(1);

console.log(
  `${keys.length} settings: ${keys.length - unread.length} read by code or the database, ${unread.length} marked as reading nothing.`,
);
