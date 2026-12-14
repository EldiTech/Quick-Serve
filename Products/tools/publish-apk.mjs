// Puts the latest built app on the download page.
//   flutter build apk --release
//   node tools/publish-apk.mjs   (from the Products folder)
// Copies build/app/outputs/flutter-apk/app-release.apk to downloads/QuickServe.apk and
// writes downloads/app.json (version, size, date, checksum) for the page to show.
import { copyFile, mkdir, readFile, stat, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const here = (p) => fileURLToPath(new URL(p, import.meta.url));
const built = here('../../build/app/outputs/flutter-apk/app-release.apk');
const target = here('../downloads/QuickServe.apk');

const pubspec = await readFile(here('../../pubspec.yaml'), 'utf8');
const version = /^version:\s*([\d.]+)/m.exec(pubspec)?.[1];
if (!version) throw new Error('No version: line in pubspec.yaml');

let info;
try {
  info = await stat(built);
} catch {
  throw new Error(`No release build at ${built}. Run: flutter build apk --release`);
}

await mkdir(here('../downloads'), { recursive: true });
await copyFile(built, target);
const sha256 = createHash('sha256').update(await readFile(target)).digest('hex');
await writeFile(here('../downloads/app.json'), JSON.stringify({
  file: 'QuickServe.apk',
  version,
  sizeBytes: info.size,
  builtAt: info.mtime.toISOString(),
  minAndroid: '7.0',
  sha256,
}, null, 2) + '\n');
console.log(`Published QuickServe ${version}: ${(info.size / 1048576).toFixed(1)} MB\nSHA-256 ${sha256}`);
