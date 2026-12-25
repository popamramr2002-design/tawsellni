#!/usr/bin/env node
/**
 * The panel has one type scale and one radius scale, and this is what keeps it
 * that way.
 *
 * Tailwind is configured (tailwind.config.ts) so `text-sm`, `text-md`,
 * `rounded-md` … resolve to the panel's own steps. That alone does not stop a
 * page from writing `text-[12.5px]` — which is exactly how the panel ended up
 * with nine hand-picked sizes and an inverted hierarchy on the document dialog.
 *
 * So: fail the build when an arbitrary size appears in the source, and — with
 * `--built <dir>` — when the compiled CSS contains a font size that is not one
 * of the scale's steps. The second check is the honest one: it counts what the
 * browser will actually receive.
 *
 *   node scripts/verify-type-scale.mjs            # source only
 *   node scripts/verify-type-scale.mjs --built out
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';

const SCALE = new Set([11, 12, 13, 14, 16, 18, 24, 30]);
const SOURCE_DIRS = ['app', 'components', 'lib'];
const ARBITRARY_TYPE = /text-\[[^\]]*(?:px|rem|em)\]/g;
const ARBITRARY_RADIUS = /rounded-\[[^\]]*\]/g;
const INLINE_FONT = /fontSize:\s*['"]?\d/g;

const walk = (dir, out = []) => {
  for (const entry of readdirSync(dir)) {
    const full = path.join(dir, entry);
    if (statSync(full).isDirectory()) {
      if (entry === 'node_modules' || entry === '.next') continue;
      walk(full, out);
    } else if (/\.(ts|tsx)$/.test(entry)) {
      out.push(full);
    }
  }
  return out;
};

const problems = [];

for (const dir of SOURCE_DIRS) {
  let files = [];
  try {
    files = walk(dir);
  } catch {
    continue;
  }
  for (const file of files) {
    const text = readFileSync(file, 'utf8');
    for (const [label, pattern] of [
      ['arbitrary type size', ARBITRARY_TYPE],
      ['arbitrary radius', ARBITRARY_RADIUS],
      ['inline numeric font size', INLINE_FONT],
    ]) {
      const hits = text.match(pattern);
      if (hits) problems.push(`${file}: ${label} — ${[...new Set(hits)].join(', ')}`);
    }
  }
}

const builtIndex = process.argv.indexOf('--built');
if (builtIndex !== -1) {
  const dir = process.argv[builtIndex + 1];
  const cssFiles = [];
  const collect = (current) => {
    for (const entry of readdirSync(current)) {
      const full = path.join(current, entry);
      if (statSync(full).isDirectory()) collect(full);
      else if (entry.endsWith('.css')) cssFiles.push(full);
    }
  };
  try {
    collect(dir);
  } catch {
    problems.push(`--built ${dir}: no build output to check (run npm run build first)`);
  }
  for (const file of cssFiles) {
    const css = readFileSync(file, 'utf8');
    for (const match of css.matchAll(/font-size:\s*([0-9.]+)px/g)) {
      const size = Number(match[1]);
      if (!SCALE.has(size)) {
        // Name the rule that emits it, not only the number: the value alone
        // sent someone hunting through every screen for an hour. The selector
        // is the text between the previous `}` (or `{`) and the size.
        const before = css.slice(0, match.index);
        const open = before.lastIndexOf('{');
        const prevClose = before.lastIndexOf('}');
        const selector =
          open > -1
            ? before
                .slice(Math.max(prevClose + 1, before.lastIndexOf('}', open - 1) + 1), open)
                .replace(/\s+/g, ' ')
                .trim()
                .slice(-120)
            : '';
        problems.push(
          `${file}: font-size ${size}px is not a step in the scale (${[...SCALE].join(' / ')}px)` +
            (selector ? ` — emitted by «${selector}»` : ''),
        );
      }
    }
  }
}

if (problems.length) {
  console.error('Type/radius scale violations:\n' + problems.map((p) => '  ' + p).join('\n'));
  console.error(
    '\nUse the scale: text-2xs (11) text-xs (12) text-sm (13) text-base (14) text-md (16) text-lg (18) text-xl (24) text-2xl (30),' +
      ' and rounded-xs (10) rounded-sm (14) rounded-md (20) rounded-lg (26) rounded-xl (30).',
  );
  process.exit(1);
}

console.log('Type and radius scales are clean.');
