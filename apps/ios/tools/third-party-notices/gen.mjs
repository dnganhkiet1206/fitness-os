#!/usr/bin/env node
/**
 * Third-party notices shown in the app (Settings › Legal › Open-source licences).
 *
 * Every library linked into the app ships its licence text verbatim, as MIT, BSD and Apache-2.0
 * require. The texts are copied from the libraries' own LICENSE / NOTICE files, never retyped:
 * run this after `swift package resolve` so the checkouts exist, then commit the JSON.
 *
 *   node apps/ios/tools/third-party-notices/gen.mjs <checkouts dir> [<checkouts dir> …]   # rewrite
 *   node apps/ios/tools/third-party-notices/gen.mjs --check                              # coverage only
 *
 * `--check` needs no checkouts: it fails when a package the app links (project.yml, minus
 * test-only packages, plus every pin in the packages' Package.resolved) has no entry, or an
 * entry has no licence text. The gate (`native/tools/check.mjs`) runs it.
 *
 * Tiếng Việt: danh sách thư viện vào bản app kèm nguyên văn giấy phép. Thêm package mới mà
 * chưa chạy lại công cụ này thì `--check` đỏ.
 */
import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const ROOT = new URL('../../../../', import.meta.url);
const IOS = new URL('apps/ios/', ROOT);
const OUT = new URL('ASCND/Resources/third-party-notices.json', IOS);

/** Packages that only test targets use; they never ship. */
const TEST_ONLY = new Set(['swift-snapshot-testing']);

/** id = SwiftPM identity (lowercased repo name). Order = order shown in the app. */
const LIBRARIES = [
  { id: 'supabase-swift', name: 'Supabase Swift', url: 'https://github.com/supabase/supabase-swift', license: 'MIT', files: ['LICENSE'] },
  { id: 'grdb.swift', name: 'GRDB', url: 'https://github.com/groue/GRDB.swift', license: 'MIT', files: ['LICENSE'] },
  { id: 'sentry-cocoa', name: 'Sentry Cocoa', url: 'https://github.com/getsentry/sentry-cocoa', license: 'MIT', files: ['LICENSE.md'] },
  { id: 'posthog-ios', name: 'PostHog iOS', url: 'https://github.com/PostHog/posthog-ios', license: 'MIT', files: ['LICENSE'] },
  { id: 'posthog-ios/plcrashreporter', name: 'PLCrashReporter (in PostHog iOS)', url: 'https://github.com/microsoft/plcrashreporter', license: 'MIT, Apache-2.0 (protobuf-c)', from: 'posthog-ios', files: ['vendor/PHPLCrashReporter/LICENSE'] },
  { id: 'posthog-ios/libwebp', name: 'libwebp (in PostHog iOS)', url: 'https://github.com/webmproject/libwebp', license: 'BSD-3-Clause', from: 'posthog-ios', files: ['vendor/libwebp/COPYING', 'vendor/libwebp/PATENTS'] },
  { id: 'swift-crypto', name: 'Swift Crypto', url: 'https://github.com/apple/swift-crypto', license: 'Apache-2.0', files: ['NOTICE.txt', 'LICENSE.txt'] },
  { id: 'swift-asn1', name: 'Swift ASN.1', url: 'https://github.com/apple/swift-asn1', license: 'Apache-2.0', files: ['NOTICE.txt', 'LICENSE.txt'] },
  { id: 'swift-http-types', name: 'Swift HTTP Types', url: 'https://github.com/apple/swift-http-types', license: 'Apache-2.0', files: ['NOTICE.txt', 'LICENSE.txt'] },
  { id: 'swift-clocks', name: 'Swift Clocks', url: 'https://github.com/pointfreeco/swift-clocks', license: 'MIT', files: ['LICENSE'] },
  { id: 'swift-concurrency-extras', name: 'Swift Concurrency Extras', url: 'https://github.com/pointfreeco/swift-concurrency-extras', license: 'MIT', files: ['LICENSE'] },
  { id: 'xctest-dynamic-overlay', name: 'Issue Reporting (xctest-dynamic-overlay)', url: 'https://github.com/pointfreeco/xctest-dynamic-overlay', license: 'MIT', files: ['LICENSE'] },
];

/** Code or data copied into the app's own sources: the notice lives in that source file. */
const COPIED = [
  { id: 'react-body-highlighter', name: 'react-body-highlighter 2.0.5 (muscle outlines)', url: 'https://github.com/GV79/react-body-highlighter', license: 'MIT', source: 'ASCND/Features/Workout/MuscleMapIcon.swift' },
];

/**
 * Assets and data with no licence text to reproduce. `usage` is a Localizable.xcstrings key.
 * CC0 / public domain need no credit; it is given anyway. YMove and CC BY need credit.
 */
const CREDITS = [
  { id: 'usda', name: 'USDA FoodData Central', url: 'https://fdc.nal.usda.gov', license: 'CC0 1.0', usage: 'licenses.credit.usda' },
  { id: 'kenney', name: 'Kenney — Interface Sounds, UI Audio', url: 'https://kenney.nl', license: 'CC0 1.0', usage: 'licenses.credit.kenney' },
  { id: 'makehuman', name: 'MakeHuman / MPFB', url: 'https://static.makehumancommunity.org', license: 'CC0 1.0', usage: 'licenses.credit.makehuman' },
  { id: 'ymove', name: 'Exercise video by Your Move', url: 'https://ymove.app', license: 'YMove', usage: 'licenses.credit.ymove' },
  { id: 'fitnessscape', name: 'FitnessScape — Bench press exercise demonstration video (Wikimedia Commons)', url: 'https://commons.wikimedia.org/wiki/File:Bench_press_-_exercise_demonstration_video.webm', license: 'CC BY 3.0', usage: 'licenses.credit.fitnessscape' },
];

/** SwiftPM identities the app links: project.yml packages (minus test-only) and every resolved pin. */
function linkedPackages() {
  const ids = new Set();
  const yml = readFileSync(new URL('project.yml', IOS), 'utf8');
  for (const m of yml.matchAll(/^\s+url:\s*https:\/\/github\.com\/[^/\s]+\/([^\s/]+?)(?:\.git)?\s*$/gm)) ids.add(m[1].toLowerCase());
  for (const pkg of ['ASCNDBackend', 'ASCNDStore', 'ASCNDKit']) {
    const p = new URL(`Packages/${pkg}/Package.resolved`, IOS);
    if (!existsSync(p)) continue;
    for (const pin of JSON.parse(readFileSync(p, 'utf8')).pins ?? []) ids.add(pin.identity.toLowerCase());
  }
  for (const t of TEST_ONLY) ids.delete(t);
  return [...ids].sort();
}

function check() {
  const doc = JSON.parse(readFileSync(OUT, 'utf8'));
  const listed = new Set(doc.libraries.map((l) => l.id));
  const errors = [];
  for (const id of linkedPackages()) if (!listed.has(id)) errors.push(`package "${id}" is linked into the app but has no licence entry`);
  for (const l of doc.libraries) if (!l.text || l.text.trim().length < 200) errors.push(`"${l.id}" has no licence text`);
  for (const c of doc.copied) if (!readFileSync(new URL(c.source, IOS), 'utf8').includes('Permission is hereby granted')) errors.push(`"${c.id}": licence notice missing from ${c.source}`);
  const xc = JSON.parse(readFileSync(new URL('ASCND/Resources/Localizable.xcstrings', IOS), 'utf8')).strings;
  for (const c of doc.credits) if (!xc[c.usage]) errors.push(`credit "${c.id}": string "${c.usage}" missing from Localizable.xcstrings`);
  if (errors.length) {
    console.error('third-party notices:\n  ' + errors.join('\n  ') + '\nRun swift package resolve, then node apps/ios/tools/third-party-notices/gen.mjs <checkouts dirs>.');
    process.exit(1);
  }
  console.log(`third-party notices: ${doc.libraries.length} libraries, ${doc.copied.length} copied, ${doc.credits.length} credits — every linked package covered`);
}

function generate(dirs) {
  // Checkout folders keep the repo's case ("GRDB.swift"); SwiftPM identities are lowercased.
  const checkout = (lib) => {
    const want = lib.from ?? lib.id;
    for (const d of dirs) {
      const hit = readdirSync(d).find((n) => n.toLowerCase() === want);
      if (hit) return join(d, hit);
    }
    throw new Error(`no checkout for ${lib.id} in ${dirs.join(', ')}`);
  };
  const libraries = LIBRARIES.map((lib) => {
    const dir = checkout(lib);
    const text = lib.files.map((f) => readFileSync(join(dir, f), 'utf8').replace(/\r\n/g, '\n').trim()).join('\n\n');
    const { files, from, ...rest } = lib;
    return { ...rest, text };
  });
  // The copied data's notice is the comment block in its Swift file, from "MIT License" to "SOFTWARE.".
  const copied = COPIED.map((c) => {
    const lines = readFileSync(new URL(c.source, IOS), 'utf8').split('\n');
    const start = lines.findIndex((l) => l.trim() === '// MIT License');
    const end = lines.findIndex((l, i) => i > start && l.trim() === '// SOFTWARE.');
    if (start < 0 || end < 0) throw new Error(`no MIT notice block in ${c.source}`);
    const text = lines.slice(start, end + 1).map((l) => l.replace(/^\s*\/\/ ?/, '')).join('\n');
    return { ...c, text };
  });
  const doc = {
    source: 'apps/ios/tools/third-party-notices/gen.mjs — texts copied from each library\'s own LICENSE / NOTICE files; do not edit by hand',
    libraries,
    copied,
    credits: CREDITS,
  };
  writeFileSync(OUT, JSON.stringify(doc, null, 1) + '\n');
  console.log(`wrote ${OUT.pathname}: ${libraries.length} libraries`);
}

const args = process.argv.slice(2);
if (args.includes('--check')) check();
else if (args.length) generate(args);
else {
  console.error('usage: gen.mjs <checkouts dir>… | --check');
  process.exit(2);
}
