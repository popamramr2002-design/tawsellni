#!/usr/bin/env node
/**
 * Every setting has one owner, and the screen that owns it is the one that
 * writes it.
 *
 * The panel had grown two or three writers for the same key, so «إظهار الخدمة»
 * could be flipped from three places and the last one to save won. This check
 * names the owner of every key and fails when a screen writes a key it does not
 * own, so the next such screen is a build error instead of a mystery.
 *
 *   node scripts/verify-key-owners.mjs           # check
 *   node scripts/verify-key-owners.mjs --write   # rewrite docs/OWNER_MAP.md
 */
import { existsSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';

/** key → the one screen that edits it. */
const OWNERS = {
  // مركز التحكم: the switches and the platform state.
  // Delivery proof: the admin's two masters. The rider's own choice lives in the
  // app, and the admin's outranks it — see 20270328_delivery_proof_switches.sql.
  '/control': ['general', 'system_state', 'delivery_photo_required', 'delivery_code_required'],
  // التسعير والعمولة: money rules for services, shipping and orders.
  '/pricing': [
    'pricing_rules',
    'shipment_addons',
    'service_fees',
    'commission_rides',
    'insurance',
    'express',
    'proof',
    'cooling',
    'cod',
  ],
  // الإعدادات: appearance, numbers, booking rules, and the grouped app settings.
  '/settings': [
    'theme',
    'number_system',
    'booking_rules',
    'payments',
    'notifications',
    'negotiation_enabled',
    'negotiation_min_percent',
    'negotiation_max_percent',
    'ride_zones',
    'shipment_payment_grace_minutes',
    'shipment_auto_assign_deadline_minutes',
    'shipment_platform_fee_percent',
    'commission',
    'pricing',
    'cancellation',
    'wallet',
    'dispatch',
    'captain',
    'payment',
    'food',
    'tutoring',
    'trip',
    'refund',
  ],
  // الخدمات: a card's picture, a class's picture, and a class's visibility are
  // all edited on the row itself.
  '/services': ['service_art', 'vehicle_options'],
  // مواصفات الفئات: what a class is, and its minimum vehicle age.
  '/vehicles/edit': ['vehicle_min_years', 'vehicle_details'],
  // المناطق: today's row. The move into the real zone tables is deferred and
  // reported; until it happens this screen is the only writer.
  '/market-zones': ['market_zones'],
};

/**
 * Writers that exist today besides the owner, each with the reason it is still
 * there. A key that gains a writer outside this list fails the check, and a
 * line that disappears from here is one merge finished.
 */
const EXTRAS = [
  {
    key: 'service_art',
    file: 'app/vehicles/edit/page.tsx',
    why: 'the class editor still saves the art of its own card; /services now owns the card box and the class row box',
  },
  {
    key: 'vehicle_options',
    file: 'app/vehicles/edit/page.tsx',
    why: 'the class editor writes the class visibility it shows',
  },
  {
    key: 'vehicle_options',
    file: 'app/services/detail/page.tsx',
    why: 'the service detail page writes the visibility of the vehicle it is editing',
  },
  {
    key: 'vehicle_details',
    file: 'app/services/detail/page.tsx',
    why: 'the service detail page edits the specs of the vehicle it opened; the class editor owns the row',
  },
  {
    key: 'vehicle_details',
    file: 'app/vehicles/edit/page.tsx',
    why: 'the app still reads the legacy `${code}:${name}` column; the write stays until it does not',
  },
  {
    key: 'insurance',
    file: 'app/settings/app/page.tsx',
    why: 'the grouped app settings screen exposes the same insurance numbers as /pricing',
  },
  {
    key: 'general',
    file: 'app/settings/app/page.tsx',
    why: 'the grouped app settings screen exposes currency and minimum order',
  },
  {
    key: 'payments',
    file: 'components/settings-advanced.tsx',
    why: 'the advanced block of /settings writes the payment mirrors',
  },
  {
    key: 'theme',
    file: 'components/settings-advanced.tsx',
    why: 'the advanced block of /settings writes the theme mirrors',
  },
];

/** The screens that may edit any key: the raw editor, by design. */
const RAW_EDITORS = ['app/settings/page.tsx', 'app/settings/app/page.tsx', 'lib/settings.ts'];

/** A component that only exists inside /settings belongs to /settings. */
const isSettingsComponent = (file) => /^components\/settings-[a-z-]+\.tsx$/.test(file);

/**
 * The class fare is not an `app_settings` key: `service_vehicle_types` owns it.
 * Three screens write that table today, and a fourth is the thing to catch.
 */
const FARE_TABLE = 'service_vehicle_types';
const FARE_OWNER = '/services';
/**
 * Every screen that sets a class's fare today, and the column it writes. Three
 * is the number the audit found; a fourth is a decision, not an addition.
 */
const FARE_WRITERS = [
  { file: 'app/prices/page.tsx', column: 'service_vehicle_types.base_fare' },
  { file: 'app/services/page.tsx', column: 'service_vehicle_types.base_fare' },
  { file: 'app/vehicles/edit/page.tsx', column: 'vehicle_details[…].base_fare' },
  // The class rows themselves: adding a class and removing one. Screens call
  // `addClassRow`/`removeClassRow` in this module, so /services has one writer
  // for the table instead of a page that inserts into it directly.
  { file: 'lib/catalogue.ts', column: 'service_vehicle_types (class rows)' },
];

const files = [];
const walk = (dir) => {
  for (const entry of readdirSync(dir)) {
    if (entry === 'node_modules' || entry === '.next' || entry === 'out') continue;
    const full = path.join(dir, entry);
    if (statSync(full).isDirectory()) walk(full);
    else if (/\.(ts|tsx)$/.test(entry)) files.push(full.split(path.sep).join('/'));
  }
};
for (const dir of ['app', 'components', 'lib']) if (existsSync(dir)) walk(dir);

// Feature flags live in `lib/constants.ts` and are written by /control's loop.
const constants = readFileSync('lib/constants.ts', 'utf8');
const flagBlock = constants.slice(constants.indexOf('FEATURE_FLAGS'));
const FLAGS = [...flagBlock.matchAll(/key:\s*'([a-z_]+)'/g)].map((m) => m[1]);

const ownerOf = (key) => {
  if (FLAGS.includes(key)) return '/control';
  for (const [route, keys] of Object.entries(OWNERS)) if (keys.includes(key)) return route;
  return null;
};

const SETTING_CALL = /(?:writeSetting|updateSettingsRow)\(\s*'([^']+)'/g;
const KEY_LITERAL = /key:\s*'([a-z_]+)'/g;

const problems = [];
const written = new Map(); // key → Set(file)

for (const file of files) {
  const source = readFileSync(file, 'utf8');
  const keys = new Set();
  for (const match of source.matchAll(SETTING_CALL)) keys.add(match[1]);
  if (source.includes("from('app_settings')")) {
    for (const match of source.matchAll(KEY_LITERAL)) keys.add(match[1]);
  }
  for (const key of keys) {
    if (!written.has(key)) written.set(key, new Set());
    written.get(key).add(file);
    const owner = ownerOf(key);
    if (owner === null) {
      problems.push(`${key} — written by ${file}, and no screen owns it. Name its owner in scripts/verify-key-owners.mjs.`);
      continue;
    }
    if (RAW_EDITORS.includes(file) || isSettingsComponent(file)) continue;
    const ownerFile = owner === '/control' ? 'app/control/page.tsx' : `${owner.replace(/^\//, 'app/')}/page.tsx`;
    if (file === ownerFile) continue;
    if (EXTRAS.some((extra) => extra.key === key && extra.file === file)) continue;
    problems.push(`${key} — ${file} writes it, but ${owner} owns it.`);
  }
}

const fareWriterFiles = FARE_WRITERS.map((writer) => writer.file);
for (const { file, column } of FARE_WRITERS) {
  if (!existsSync(file)) {
    problems.push(`${file} is listed as a fare writer (${column}) and no longer exists. Update the list.`);
    continue;
  }
  const source = readFileSync(file, 'utf8');
  const touches = column.startsWith(FARE_TABLE) ? source.includes(FARE_TABLE) : source.includes('base_fare');
  if (!touches) problems.push(`${file} no longer writes ${column}. Update the list of writers.`);
}
for (const file of files) {
  if (fareWriterFiles.includes(file) || RAW_EDITORS.includes(file) || isSettingsComponent(file)) continue;
  const source = readFileSync(file, 'utf8');
  const writesTable =
    source.includes(FARE_TABLE) && /\.(update|upsert|insert)\(/.test(source) && source.includes(FARE_TABLE);
  // The legacy fare column is the `base_fare` a `VehicleDetail` payload carries;
  // a screen that only writes descriptions never builds one.
  const writesLegacyFare = /VehicleDetail\s*=\s*\{[\s\S]{0,900}?base_fare:/.test(source);
  if (writesTable || writesLegacyFare) {
    problems.push(`${file} sets a class's fare. ${FARE_OWNER} owns it (${FARE_TABLE}); a fourth writer needs a decision.`);
  }
}

const doc = `# خريطة المالكين — مين بيكتب إيه

مولّدة من \`scripts/verify-key-owners.mjs\`. لا تُكتب باليد: عدّل الجدول في السكربت ثم
\`node scripts/verify-key-owners.mjs --write\`.

| الشاشة | المفاتيح اللي بتملكها |
| --- | --- |
${Object.entries(OWNERS)
  .map(([route, keys]) => `| \`${route}\` | ${keys.map((key) => `\`${key}\``).join(' · ')} |`)
  .join('\n')}
| \`/control\` | مفاتيح الميزات من \`FEATURE_FLAGS\` (${FLAGS.length} مفتاح) |

**سعر الفئة ملكه الجدول \`service_vehicle_types\`، والشاشة اللي بتملكه \`${FARE_OWNER}\`، وفيه
${FARE_WRITERS.length} كاتبين النهارده:**

${FARE_WRITERS.map((writer) => `- \`${writer.file}\` — \`${writer.column}\``).join('\n')}

الكاتب الرابع قرار، مش إضافة.

## كاتبين تانيين موجودين دلوقتي، وكل واحد له سبب

| المفتاح | الكاتب | السبب |
| --- | --- | --- |
${EXTRAS.map((extra) => `| \`${extra.key}\` | \`${extra.file}\` | ${extra.why} |`).join('\n')}

## الشاشات اللي ليها حق تعديل أي مفتاح

${RAW_EDITORS.map((file) => `- \`${file}\``).join('\n')}

المحرّر الخام بيعدّل أي مفتاح بالتصميم. الشاشة اللي بتعدّل مفتاح في سياقه هي المالك، وأي
كاتب تالت بيوقف البناء لحد ما يتقرر.
`;

if (process.argv.includes('--write')) {
  writeFileSync(path.join('docs', 'OWNER_MAP.md'), doc);
  console.log(`docs/OWNER_MAP.md written: ${Object.values(OWNERS).flat().length + FLAGS.length} keys, ${FARE_WRITERS.length} fare writers, ${EXTRAS.length} known extras.`);
  process.exit(0);
}

if (problems.length > 0) {
  console.error('A setting is written by a screen that does not own it:\n' + problems.map((p) => `  ${p}`).join('\n'));
  console.error('\nName the owner, or list the extra writer with its reason in scripts/verify-key-owners.mjs.');
  process.exit(1);
}

console.log(
  `Key owners: ${written.size} keys written across ${files.length} files, every one owned. ` +
    `${FARE_WRITERS.length} screens set a class's fare (${FARE_OWNER} owns it).`,
);
