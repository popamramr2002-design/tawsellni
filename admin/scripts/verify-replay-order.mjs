#!/usr/bin/env node
/**
 * A migration that is not in `supabase/replay_order.txt` is a change that exists
 * in the repo and nowhere else: the replay reports the file as UNNAMED and the
 * job fails, so its effect never reaches a fresh database.
 *
 * This fails at the moment the file is added, not when the replay runs later.
 */
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';

const DIR = path.join('..', 'supabase', 'migrations');
const ORDER = path.join('..', 'supabase', 'replay_order.txt');

const migrations = readdirSync(DIR).filter((name) => name.endsWith('.sql')).sort();
const order = readFileSync(ORDER, 'utf8')
  .split('\n')
  .map((line) => line.replace(/#.*$/, '').trim())
  .filter(Boolean)
  // `skip <file>` is how the replay is told a file is deliberately not applied;
  // it is still a listed migration, not a missing one.
  .map((line) => line.replace(/^skip\s+/, ''));

const listed = new Set(order);
const missing = migrations.filter((name) => !listed.has(name));
const unknown = order.filter((name) => !migrations.includes(name));

if (missing.length || unknown.length) {
  if (missing.length) {
    console.error('Migrations with no line in supabase/replay_order.txt:\n' + missing.map((n) => '  ' + n).join('\n'));
  }
  if (unknown.length) {
    console.error('Lines in replay_order.txt with no migration file:\n' + unknown.map((n) => '  ' + n).join('\n'));
  }
  console.error('\nAdd the file to supabase/replay_order.txt in the same commit that adds the migration.');
  process.exit(1);
}
console.log(`Replay order: ${migrations.length} migrations, every one listed, in order.`);
