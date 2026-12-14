// Exports the Mushaf data the Electron/phone reader already ships (Hafs text, KFGQPC page layout, font)
// into plain JSON assets for the Flutter app. Source of truth stays mihrab-desktop/src/ui/assets/quran-reader.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..');
const source = path.resolve(root, '..', 'mihrab-desktop', 'src', 'ui', 'assets', 'quran-reader');
const out = path.join(root, 'assets', 'quran');
fs.mkdirSync(out, { recursive: true });

function loadGlobal(file) {
  const window = { mihrabQuranReaderData: {} };
  new Function('window', fs.readFileSync(path.join(source, file), 'utf8'))(window);
  return window.mihrabQuranReaderData;
}

const hafs = loadGlobal('hafs.js').hafs;
const layout = loadGlobal('hafs-layout.js')['hafs-layout'];
if (!Array.isArray(hafs?.verses) || hafs.verses.length !== 6236) throw new Error('Unexpected Hafs verse count');
if (!Array.isArray(layout)) throw new Error('Unexpected Hafs layout');

fs.writeFileSync(path.join(out, 'hafs-verses.json'), JSON.stringify(hafs.verses));
fs.writeFileSync(path.join(out, 'hafs-layout.json'), JSON.stringify(layout));
fs.writeFileSync(path.join(out, 'hafs-surahs.json'), JSON.stringify(hafs.surahs.map(({ number, name, basmala, start, end }) => ({ number, name, basmala, start, end }))));
fs.copyFileSync(path.join(source, 'hafs.ttf'), path.join(out, 'hafs.ttf'));
fs.copyFileSync(path.join(source, 'tajweed-LICENSE.txt'), path.join(out, 'LICENSE-tajweed.txt'));
console.log('verses', hafs.verses.length, 'pages', layout.length, '->', out);
