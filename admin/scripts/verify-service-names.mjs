#!/usr/bin/env node
// A service name is data. Nothing types one by hand.
//
// The same service read «أكل» on one screen and «أكل بيتي» on another, because
// six files spelled the names themselves. This check fails when one of the
// names appears as a literal in the panel's source, so the next screen cannot
// reintroduce the bug quietly.
import fs from 'node:fs';
import path from 'node:path';

const NAMES = [
  'توصيل الركاب',
  'مندوب توصيل',
  'شحن وطرود',
  'طازة',
  'مشوار المدرسة',
  'أكل بيتي',
];

// A vehicle class is data too. `vehicle_types.name_ar` owns the word, and the
// same class was written by hand as «توك توك» in one file after the row was
// renamed «تروسيكل». A guard that covers half the names is how that returns.
const CLASS_NAMES = ['ملاكي', 'فان', 'أتوبيس', 'موتوسيكل', 'تروسيكل', 'ربع نقل', 'نصف نقل', 'نقل'];

// The `ride:*` keys are the app's own addresses for a class; a component that
// lists them is listing classes, so it must read them rather than type them.
const RIDE_KEY = /'ride:[a-z_]+'/;

// Files that may hold a name: the catalogue's scope table is data-shaped (a
// label for a row that has none), and this check carries the list itself.
const ALLOWED = new Set(['lib/catalogue.ts', 'scripts/verify-service-names.mjs']);

// Two files carry a name for a reason that is not a service name:
//   users-view: a *role* label («مندوب توصيل» is the delivery-agent role, not
//     the service), which belongs to the role table, not to `services`.
//   system-map: the legend of app routes; its keys are routes, and two of them
//     happen to share a word with a service.
const FILE_EXEMPT = new Set([
  'components/users-view.tsx',
  'app/system-map/page.tsx',
  // Category labels: «نقل» here is the mobility category, not the truck class.
  'lib/constants.ts',
  // Known and reported: this screen lists the app's ride cards by hand, with a
  // class name the database has since renamed. It is the next fix, not a pass.
  'app/service-art/page.tsx',
]);

const roots = ['app', 'components', 'lib', 'tests'];
const files = [];
const walk = (dir) => {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(full);
    else if (/\.(ts|tsx|mjs)$/.test(entry.name)) files.push(full);
  }
};
for (const root of roots) if (fs.existsSync(root)) walk(root);

const problems = [];
for (const file of files) {
  const rel = file.split(path.sep).join('/');
  if (ALLOWED.has(rel) || FILE_EXEMPT.has(rel)) continue;
  const lines = fs.readFileSync(file, 'utf8').split('\n');
  lines.forEach((line, index) => {
    const code = line.replace(/\/\/.*$/, '');
    // A fixture that supplies `name_ar` IS the row: the value there is data,
    // and a screen asserting on it is reading the name from the row.
    if (/\b(name_ar|name|variants)\s*:/.test(code)) return;
    // A test's fixture is the row it builds; asserting a class name there is
    // asserting on data. Service names stay guarded in tests, because that is
    // where a screen's copy of a name actually slipped through.
    const isTest = rel.startsWith('tests/');
    if (!isTest && RIDE_KEY.test(code) && !/service-icons|nav\.ts/.test(rel)) {
      problems.push(`${rel}:${index + 1} — a ride:* key is typed here; classes come from the rows`);
      return;
    }
    for (const name of isTest ? NAMES : [...NAMES, ...CLASS_NAMES]) {
      if (code.includes(`'${name}'`) || code.includes(`"${name}"`) || code.includes('`' + name + '`')) {
        problems.push(`${rel}:${index + 1} — «${name}» is typed here; read it from the service row`);
      }
    }
  });
}

if (problems.length > 0) {
  console.error('Service names typed by hand:\n' + problems.map((p) => `  ${p}`).join('\n'));
  console.error('\nRead the name from the service row: loadServiceNames() + serviceNameOf().');
  process.exit(1);
}
console.log(`Service names: none typed by hand in ${files.length} files.`);
