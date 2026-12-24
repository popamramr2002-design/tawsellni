#!/usr/bin/env node
/**
 * A design system is only real if a screen cannot quietly opt out of it.
 *
 * The panel has one spacing scale, one type scale and one set of primitives in
 * components/kit.tsx — and 433 `style={{ … }}` attributes across app/ and
 * components/, each one a place where a page picked its own margin, gap or
 * colour instead of using the system. That is why a system that exists on paper
 * does not show up on screen.
 *
 * This check freezes the count where it is and lets it only go down:
 *
 *   node scripts/verify-inline-styles.mjs            # fail if a file grew
 *   node scripts/verify-inline-styles.mjs --update   # accept today's count
 *
 * Per file, not just in total: a page that removes two inline styles while
 * another adds three is not progress, and a single number would hide it.
 *
 * Two things are not counted, because the system itself needs them: a value
 * that is genuinely data (a bar width, a computed coordinate) should be passed
 * through a primitive's prop instead, and a `style` on an element the kit does
 * not cover yet is how you find the next primitive to write. So the fix when
 * this fails is either "use the primitive" or "add the primitive", never
 * "raise the baseline".
 */
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const DIRS = ['app', 'components', 'lib'];
const BASELINE_FILE = path.join('scripts', 'inline-styles.baseline.json');
const PATTERN = /style=\{\{/g;

const walk = (dir, out = []) => {
  for (const entry of readdirSync(dir)) {
    const full = path.join(dir, entry);
    if (statSync(full).isDirectory()) {
      if (entry === 'node_modules' || entry === '.next' || entry === 'out') continue;
      walk(full, out);
    } else if (/\.(ts|tsx)$/.test(entry)) {
      out.push(full);
    }
  }
  return out;
};

const counts = {};
for (const dir of DIRS) {
  if (!existsSync(dir)) continue;
  for (const file of walk(dir)) {
    const hits = readFileSync(file, 'utf8').match(PATTERN);
    if (hits) counts[file] = hits.length;
  }
}

const total = Object.values(counts).reduce((sum, n) => sum + n, 0);

if (process.argv.includes('--update')) {
  const sorted = Object.fromEntries(Object.entries(counts).sort(([a], [b]) => a.localeCompare(b)));
  writeFileSync(BASELINE_FILE, JSON.stringify({ total, files: sorted }, null, 2) + '\n');
  console.log(`Baseline written: ${total} inline styles across ${Object.keys(sorted).length} files.`);
  process.exit(0);
}

if (!existsSync(BASELINE_FILE)) {
  console.error(`No baseline at ${BASELINE_FILE}. Run: node scripts/verify-inline-styles.mjs --update`);
  process.exit(1);
}

const baseline = JSON.parse(readFileSync(BASELINE_FILE, 'utf8'));
const grew = [];
for (const [file, now] of Object.entries(counts)) {
  const before = baseline.files?.[file] ?? 0;
  if (now > before) grew.push(`${file}: ${before} → ${now}`);
}

if (grew.length) {
  console.error('Inline styles added to a screen:\n' + grew.map((line) => '  ' + line).join('\n'));
  console.error(
    '\nUse the primitive instead: KpiTile, ListRow, KvRow, SectionHead from components/kit.tsx,' +
      '\nor a class from the composition layer in app/globals.css.' +
      '\nIf nothing fits, add the primitive — do not raise the baseline.',
  );
  process.exit(1);
}

const removed = baseline.total - total;
const top = Object.entries(counts)
  .sort(([, a], [, b]) => b - a)
  .slice(0, 5)
  .map(([file, n]) => `  ${n}  ${file}`)
  .join('\n');

console.log(`Inline styles: ${total} (baseline ${baseline.total}${removed > 0 ? `, down ${removed}` : ''}).`);
if (removed > 0) {
  console.log('Lower the baseline when this batch is done: node scripts/verify-inline-styles.mjs --update');
}
console.log('Worst files:\n' + top);
