// Copies the shared world geography (countries.json and one file per country) into the Flutter assets.
// The source of truth stays mihrab-desktop/data/geography.   node tools/export-geography-assets.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const source = path.resolve(here, '../../mihrab-desktop/data/geography');
const target = path.resolve(here, '../assets/geography');
fs.mkdirSync(target, { recursive: true });
let count = 0;
for (const name of fs.readdirSync(source)) {
  if (!name.endsWith('.json')) continue;
  fs.copyFileSync(path.join(source, name), path.join(target, name));
  count++;
}
console.log('geography files', count, '->', target);
