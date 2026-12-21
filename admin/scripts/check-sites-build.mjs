#!/usr/bin/env node
// Fails when the staged Freebuff Sites admin build is older than the current
// Next.js build. Run this BEFORE every admin deployment (npm run verify:sites).
//
// Why: `sites deploy` uploads `freebuff-sites-build/`, which is only refreshed
// by the Freebuff Sites `prepare_next` step. Running `npm run build` alone
// updates `.next/` and `.open-next/` but leaves the old staged worker/assets
// in place, so the live dashboard would keep serving the previous UI.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const adminDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const stagedDir = path.join(adminDir, 'freebuff-sites-build');
const errors = [];

function readBuildId(dir, label) {
  const file = path.join(dir, 'BUILD_ID');
  if (!fs.existsSync(file)) {
    errors.push(`${label}: BUILD_ID not found (${path.relative(adminDir, file)})`);
    return null;
  }
  return fs.readFileSync(file, 'utf8').trim();
}

const nextId = readBuildId(path.join(adminDir, '.next'), 'next build');
const openNextId = readBuildId(path.join(adminDir, '.open-next', 'assets'), 'open-next build');
const stagedId = readBuildId(path.join(stagedDir, 'assets'), 'staged sites build');

if (nextId && openNextId && nextId !== openNextId) {
  errors.push(`OpenNext build is stale: .next=${nextId}, .open-next=${openNextId}`);
}
if (nextId && stagedId && nextId !== stagedId) {
  errors.push(`Staged sites build is stale: .next=${nextId}, freebuff-sites-build=${stagedId}`);
}

const manifestFile = path.join(stagedDir, 'manifest.json');
if (!fs.existsSync(manifestFile)) {
  errors.push('freebuff-sites-build/manifest.json is missing');
} else {
  let manifest = null;
  try {
    manifest = JSON.parse(fs.readFileSync(manifestFile, 'utf8'));
  } catch (error) {
    errors.push(`manifest.json is not valid JSON: ${error.message}`);
  }
  if (manifest) {
    for (const mod of manifest.modules ?? []) {
      const modPath = path.join(stagedDir, mod.path ?? '');
      if (!mod.path || !fs.existsSync(modPath)) {
        errors.push(`manifest module missing: ${mod.path}`);
      }
    }
    const assetsDir = path.join(stagedDir, manifest.assetsDirectory ?? 'assets');
    if (!fs.existsSync(assetsDir)) {
      errors.push(`manifest assets directory missing: ${manifest.assetsDirectory}`);
    }
    const cacheEntries = manifest.cache ?? [];
    const wrongCache = cacheEntries.filter(
      (entry) => nextId && !String(entry.key ?? '').includes(`incremental-cache/${nextId}/`),
    );
    if (wrongCache.length > 0) {
      errors.push(
        `manifest cache has ${wrongCache.length} entries from another build (expected BUILD_ID ${nextId})`,
      );
    }
  }
}

for (const required of ['entry.js', 'deploy-entry.js', 'deploy.wrangler.json', 'assets/BUILD_ID']) {
  if (!fs.existsSync(path.join(stagedDir, required))) {
    errors.push(`missing staged file: freebuff-sites-build/${required}`);
  }
}

// The staged entry wrapper lists every client chunk it must serve. Make sure
// the chunk names belong to the current build, not a previous one.
const entryFile = path.join(stagedDir, 'entry.js');
if (nextId && fs.existsSync(entryFile)) {
  const entry = fs.readFileSync(entryFile, 'utf8');
  const listed = [...entry.matchAll(/"(\/_next\/static\/[^"]+)"/g)].map((m) => m[1]);
  const missing = listed.filter((asset) => !fs.existsSync(path.join(stagedDir, 'assets', asset)));
  if (missing.length > 0) {
    errors.push(`entry.js references ${missing.length} assets missing from the staged build`);
  }
  const buildManifestFile = path.join(adminDir, '.next', 'app-build-manifest.json');
  if (fs.existsSync(buildManifestFile)) {
    const buildManifest = JSON.parse(fs.readFileSync(buildManifestFile, 'utf8'));
    const currentChunks = new Set();
    for (const files of Object.values(buildManifest.pages ?? {})) {
      for (const f of files) currentChunks.add(`/_next/${String(f).replace(/^\/?_next\//, '')}`);
    }
    const loginChunk = (buildManifest.pages?.['/login/page'] ?? []).find((f) => f.includes('page-'));
    if (loginChunk) {
      const expected = `/_next/${String(loginChunk).replace(/^\/?_next\//, '')}`;
      if (!entry.includes(expected)) {
        errors.push(`entry.js does not contain the current /login chunk (${expected})`);
      }
    }
    if (currentChunks.size === 0) errors.push('.next/app-build-manifest.json has no pages');
  }
}

if (errors.length > 0) {
  console.error('❌ Admin sites build is NOT fresh — deployment blocked.');
  for (const error of errors) console.error(`  - ${error}`);
  console.error('\nFix: run the Freebuff Sites prepare_next step for repo/admin, then run `npm run verify:sites` again.');
  process.exit(1);
}
console.log(`✅ Admin sites build is fresh (BUILD_ID ${stagedId}). Safe to deploy freebuff-sites-build/manifest.json.`);
