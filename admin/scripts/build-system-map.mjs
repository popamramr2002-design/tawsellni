#!/usr/bin/env node
// Builds admin/lib/system-map.generated.json: what the app is made of.
//
// The map is generated, never typed. Three sources, all read fresh on every run:
//
//   1. lib/**.dart          — every `.from('table')` and `.rpc('function')` call.
//   2. lib/**.dart imports  — the import graph, so a table read in a repository
//                             is attributed to the screens that actually reach it.
//   3. supabase/migrations  — every `create table public.x` / `create view`, in
//                             statement order, so a table no screen reads still
//                             appears (as a gap) and a dropped one disappears.
//
// A hand-maintained map drifts the moment somebody adds a query, and a drifted
// map is worse than none: it answers "where does this number come from" with the
// wrong file. `npm run verify:system-map` regenerates and fails on a difference,
// which is what keeps this file honest.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const adminDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const repoDir = path.resolve(adminDir, '..');
const libDir = path.join(repoDir, 'lib');
const migrationsDir = path.join(repoDir, 'supabase', 'migrations');
const outFile = path.join(adminDir, 'lib', 'system-map.generated.json');

const walk = (dir, out = []) => {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(full, out);
    else out.push(full);
  }
  return out;
};

const rel = (p) => path.relative(repoDir, p).split(path.sep).join('/');

// Settings keys as the migrations see them, split by what the SQL does with
// the key rather than by the fact that it appears at all. A row seeded by
// `insert into app_settings ... values ('commission_food', ...)` is a key
// somebody intended; `setting_number('commission_rides', 10)` is a key
// something actually reads. The panel must not confuse the two: telling the
// owner a setting is live when it charges nothing is the decoration this page
// exists to remove.
const sqlLiterals = new Set(); // mentioned anywhere
const sqlReads = new Map(); // key -> files that read it
const READ_CONTEXT = /(setting_[a-z_]+\s*\(\s*|key\s*=\s*|key\s+in\s*\(\s*[^)]*|#>>\s*'\{\s*|->>\s*)$/;
(() => {
  const dir = migrationsDir;
  if (!fs.existsSync(dir)) return;
  for (const name of fs.readdirSync(dir)) {
    if (!name.endsWith('.sql')) continue;
    const sql = fs.readFileSync(path.join(dir, name), 'utf8');
    for (const m of sql.matchAll(/'([a-z][a-z0-9_]{2,40})'/g)) {
      const key = m[1];
      sqlLiterals.add(key);
      const before = sql.slice(Math.max(0, m.index - 90), m.index);
      if (READ_CONTEXT.test(before)) {
        if (!sqlReads.has(key)) sqlReads.set(key, new Set());
        sqlReads.get(key).add(name);
      }
    }
  }
})();


// --- 1. what the app reads -------------------------------------------------
const FROM_RE = /\.from\(\s*['"]([a-z0-9_]+)['"]\s*\)/g;
const RPC_RE = /\.rpc\(\s*['"]([a-z0-9_]+)['"]/g;
const IMPORT_RE = /^\s*(?:import|export)\s+['"]([^'"]+)['"]/gm;
const DYNAMIC_FROM_RE = /\.from\(\s*([a-zA-Z_][a-zA-Z0-9_.]*)\s*[,)]/g;
// `client.from('trips').select('id, status, captain_id')` — the column list the
// app actually asks for. A column that does not exist is a 42703 at runtime and
// was invisible until a customer hit the screen.
const SELECT_RE =
  /\.from\(\s*['"]([a-z0-9_]+)['"]\s*\)[\s\S]{0,160}?\.select\(\s*['"]([^'"]+)['"]/g;
const SETTINGS_KEY_RE = /rowKey\s*=\s*'([a-z0-9_]+)'/g;
// The app's settings object names each key once, through a small typed helper:
// `commissionFood: n('commission_food', 15)`. Scanning only `rowKey = '...'`
// missed every one of those and made live settings look dead.
const SETTINGS_DECL_RE = /\b[a-zA-Z_]\w*:\s*[nistb]\(\s*'([a-z][a-z0-9_]{2,40})'/g;
// The other way the app names a key: a named constant, `static const String
// rideBookingEnabledKey = 'ride_booking_enabled';`. Missing this form made 24
// live feature switches look like decoration.
const SETTINGS_CONST_RE = /\b\w*[Kk]ey\s*=\s*'([a-z][a-z0-9_]{2,40})'/g;
// And the third form: a key filter written inline,
// `.inFilter('key', <String>['vehicle_min_years', 'vehicle_details'])`.
const SETTINGS_FILTER_RE = /\.(?:eq|inFilter|neq)\(\s*'key'\s*,\s*[^)]*/g;
const QUOTED_RE = /'([a-z][a-z0-9_]{2,40})'/g;

/** `lib/features/rides/presentation/ride_tracking_screen.dart` -> `rides`. */
const featureOf = (file) => {
  const parts = file.split('/');
  const at = parts.indexOf('features');
  if (at >= 0 && parts[at + 1]) return parts[at + 1];
  if (parts[1] === 'core') return 'core';
  if (parts[1] === 'l10n') return 'l10n';
  return 'app';
};

/** A screen is a file the user can be looking at. */
const isScreen = (file) => /(_screen|_page)\.dart$/.test(file);

const dartFiles = fs.existsSync(libDir) ? walk(libDir).filter((f) => f.endsWith('.dart')) : [];
const fileSet = new Set(dartFiles.map(rel));

/** Resolve one import target to a repo-relative path, or null for a package we don't own. */
const resolveImport = (fromFile, target) => {
  if (target.startsWith('package:tawsellni/')) return `lib/${target.slice('package:tawsellni/'.length)}`;
  if (target.startsWith('dart:') || target.startsWith('package:')) return null;
  const dir = path.posix.dirname(fromFile);
  return path.posix.normalize(path.posix.join(dir, target));
};

const reads = new Map(); // file -> { tables:Set, rpcs:Set }
const selects = []; // { table, columns, file } — what the app asks for, column by column
const settingsKeys = new Map(); // app_settings key the app reads -> files
const imports = new Map(); // file -> Set(file)

for (const full of dartFiles) {
  const file = rel(full);
  const text = fs.readFileSync(full, 'utf8');
  const entry = { tables: new Set(), rpcs: new Set(), dynamic: [] };
  for (const m of text.matchAll(FROM_RE)) {
    const before = text.slice(Math.max(0, m.index - 24), m.index);
    // `storage.from('bucket')` is a bucket, not a table.
    if (/storage\s*\.?\s*$/.test(before)) continue;
    entry.tables.add(m[1]);
  }
  for (const m of text.matchAll(RPC_RE)) entry.rpcs.add(m[1]);
  for (const m of text.matchAll(SELECT_RE)) {
    const columns = m[2].trim();
    // A Dart interpolation (`'$_requestColumns, id'`) is not a column list: the
    // real list is built at runtime, so probing it would report a column that
    // does not exist and cry wolf on a working screen.
    if (columns === '*' || columns.includes('*') || columns.includes('$')) continue;
    selects.push({ table: m[1], columns, file });
  }
  // A `*Key = '...'` constant only names a settings key in a file that reads
  // `app_settings`; elsewhere it is a SharedPreferences or cache key, and
  // counting those invented 18 settings that do not exist.
  const constMatches = /app_settings/.test(text) ? [...text.matchAll(SETTINGS_CONST_RE)] : [];
  const filterMatches = [];
  for (const m of text.matchAll(SETTINGS_FILTER_RE)) {
    for (const q of m[0].matchAll(QUOTED_RE)) {
      if (q[1] !== 'key') filterMatches.push([q[0], q[1]]);
    }
  }
  for (const m of [
    ...text.matchAll(SETTINGS_KEY_RE),
    ...text.matchAll(SETTINGS_DECL_RE),
    ...constMatches,
    ...filterMatches,
  ]) {
    if (!settingsKeys.has(m[1])) settingsKeys.set(m[1], new Set());
    settingsKeys.get(m[1]).add(file);
  }
  for (const m of text.matchAll(DYNAMIC_FROM_RE)) {
    const before = text.slice(Math.max(0, m.index - 24), m.index);
    if (/storage\s*\.?\s*$/.test(before)) continue;
    // `.from(Map)` / `.from(json)` constructors are Dart, not queries.
    if (/^(Map|Set|List|Future|Stream|Iterable|DateTime|Duration)$/.test(m[1])) continue;
    entry.dynamic.push(m[1]);
  }
  reads.set(file, entry);

  const edges = new Set();
  for (const m of text.matchAll(IMPORT_RE)) {
    const target = resolveImport(file, m[1]);
    if (target && fileSet.has(target) && target !== file) edges.add(target);
  }
  imports.set(file, edges);
}

// --- 2. which screens reach which file -------------------------------------
const screens = [...fileSet].filter(isScreen).sort();
const reachCache = new Map(); // file -> Set(screen)
for (const file of fileSet) reachCache.set(file, new Set());
for (const screen of screens) {
  const seen = new Set();
  const queue = [screen];
  while (queue.length) {
    const current = queue.pop();
    if (seen.has(current)) continue;
    seen.add(current);
    reachCache.get(current)?.add(screen);
    for (const next of imports.get(current) ?? []) if (!seen.has(next)) queue.push(next);
  }
}

// --- 3. what the database should contain -----------------------------------
const schema = new Map(); // name -> {kind, migration}
const migrationFiles = fs.existsSync(migrationsDir)
  ? fs.readdirSync(migrationsDir).filter((f) => f.endsWith('.sql')).sort()
  : [];
for (const migration of migrationFiles) {
  const sql = fs.readFileSync(path.join(migrationsDir, migration), 'utf8');
  // Statement order matters: a file that drops and re-creates the same table must
  // end with it present, and a later file that drops it must end with it gone.
  const stmt = /(create\s+(?:or\s+replace\s+)?(table|view)\s+(?:if\s+not\s+exists\s+)?(?:public\.)?([a-z0-9_]+))|(drop\s+(?:table|view)\s+(?:if\s+exists\s+)?(?:public\.)?([a-z0-9_]+))/gi;
  for (const m of sql.matchAll(stmt)) {
    if (m[3]) schema.set(m[3], { kind: m[2].toLowerCase() === 'view' ? 'view' : 'table', migration });
    else if (m[4]) schema.delete(m[4]);
  }
}

// --- 4. the file the page renders -----------------------------------------
const tableRows = [];
for (const [name, meta] of schema) {
  const readers = [];
  for (const [file, entry] of reads) {
    if (!entry.tables.has(name)) continue;
    readers.push({
      file,
      feature: featureOf(file),
      screen: isScreen(file),
      screens: [...(reachCache.get(file) ?? [])].sort(),
      dynamic: entry.dynamic,
    });
  }
  readers.sort((a, b) => a.file.localeCompare(b.file));
  const screensReading = new Set();
  for (const r of readers) {
    if (r.screen) screensReading.add(r.file);
    for (const s of r.screens) screensReading.add(s);
  }
  tableRows.push({
    name,
    kind: meta.kind,
    migration: meta.migration,
    readers,
    screenCount: screensReading.size,
    directScreenCount: readers.filter((r) => r.screen).length,
    screensReading: [...screensReading].sort(),
  });
}
tableRows.sort((a, b) => a.name.localeCompare(b.name));

// Tables the code asks for that no migration creates: a query that can only 404.
const missingFromSchema = [...reads.entries()]
  .flatMap(([, entry]) => [...entry.tables])
  .filter((t) => !schema.has(t))
  .filter((t, i, all) => all.indexOf(t) === i)
  .sort();

const screenRows = screens
  .map((file) => {
    const tables = new Set();
    const rpcs = new Set();
    const seen = new Set();
    const queue = [file];
    while (queue.length) {
      const current = queue.pop();
      if (seen.has(current)) continue;
      seen.add(current);
      const entry = reads.get(current);
      if (entry) {
        for (const t of entry.tables) tables.add(t);
        for (const r of entry.rpcs) rpcs.add(r);
      }
      for (const next of imports.get(current) ?? []) if (!seen.has(next)) queue.push(next);
    }
    return {
      file,
      feature: featureOf(file),
      name: file.split('/').pop(),
      tables: [...tables].sort(),
      rpcs: [...rpcs].sort(),
      files: seen.size,
    };
  })
  .sort((a, b) => a.file.localeCompare(b.file));

const rpcRows = [...new Set([...reads.values()].flatMap((e) => [...e.rpcs]))]
  .sort()
  .map((name) => ({
    name,
    callers: [...reads.entries()]
      .filter(([, entry]) => entry.rpcs.has(name))
      .map(([file]) => file)
      .sort(),
  }));

const payload = {
  generatedAt: new Date().toISOString(),
  sources: { dartFiles: dartFiles.length, migrations: migrationFiles.length },
  totals: {
    tables: tableRows.filter((t) => t.kind === 'table').length,
    views: tableRows.filter((t) => t.kind === 'view').length,
    readByNoScreen: tableRows.filter((t) => t.screenCount === 0).length,
    missingFromSchema: missingFromSchema.length,
    screens: screenRows.length,
    rpcs: rpcRows.length,
  },
  tables: tableRows,
  screens: screenRows,
  rpcs: rpcRows,
  missingFromSchema,
  // Every column list the app asks for, so the panel can check it against the
  // live schema instead of waiting for a customer to hit the missing column.
  selects,
  // The `app_settings` keys the app reads. A key here with no row in the table
  // is a setting nobody can change from the panel.
  settingsKeys: [...settingsKeys.entries()]
    .map(([key, files]) => ({ key, files: [...files].sort() }))
    .sort((a, b) => a.key.localeCompare(b.key)),
  // Every `'key'` literal that appears in the migrations. A setting can be read
  // by a database function without the app ever naming it (`commission_rides`
  // is read by company_commission_rate), so the app scan alone would call a
  // live setting dead. A key absent from both lists is a setting nobody reads.
  sqlLiterals: [...sqlLiterals].sort(),
  // The subset a query actually looks up, so «الداتا بتقراها» is a claim about
  // a read and not about a mention.
  sqlReads: [...sqlReads.entries()]
    .map(([key, files]) => ({ key, files: [...files].sort() }))
    .sort((a, b) => a.key.localeCompare(b.key)),

  // A query whose table name is a variable cannot be resolved statically. Listed
  // so the gap is visible instead of the table silently reading as unused.
  dynamicReads: [...reads.entries()]
    .filter(([, entry]) => entry.dynamic.length > 0)
    .map(([file, entry]) => ({ file, variables: [...new Set(entry.dynamic)].sort() }))
    .sort((a, b) => a.file.localeCompare(b.file)),
};

const check = process.argv.includes('--check');
if (check) {
  // The point of committing the map is that it cannot drift from the code. This
  // mode is the guard: regenerate, compare everything except the timestamp, and
  // fail the build when the committed file is stale.
  const previous = fs.existsSync(outFile) ? JSON.parse(fs.readFileSync(outFile, 'utf8')) : null;
  const strip = (value) => (value ? { ...value, generatedAt: undefined } : value);
  const same = JSON.stringify(strip(previous)) === JSON.stringify(strip(payload));
  if (!same) {
    console.error(
      'system map is out of date: run `npm run system-map` and commit lib/system-map.generated.json',
    );
    process.exit(1);
  }
  console.log('system map is up to date');
  process.exit(0);
}

fs.writeFileSync(outFile, `${JSON.stringify(payload, null, 2)}\n`, 'utf8');
console.log(
  `system map: ${payload.totals.tables} tables, ${payload.totals.views} views, ` +
    `${payload.totals.screens} screens, ${payload.totals.rpcs} functions, ` +
    `${payload.totals.readByNoScreen} tables no screen reads, ` +
    `${payload.totals.missingFromSchema} queried but missing from the schema -> ${rel(outFile)}`,
);
