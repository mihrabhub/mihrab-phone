// Copies the shared data the hadith and wird engines need into the Flutter assets.
// The source of truth stays mihrab-phone/data.   node tools/export-data-assets.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const source = path.resolve(here, '../../mihrab-phone/data');
const target = path.resolve(here, '../assets/data');
fs.mkdirSync(target, { recursive: true });
for (const name of ['seed-hadiths.json', 'local-hadith-sharh.json', 'quran-meta-hafs.json', 'quran-meta-warsh.json']) {
  fs.copyFileSync(path.join(source, name), path.join(target, name));
  console.log('copied', name);
}

// Adhkar: the apps keep them as a script (window.mihrabAdhkar = {...}); Flutter gets the JSON object.
const adhkarScript = fs.readFileSync(path.resolve(here, '../../mihrab-phone/src/ui/adhkar-data.js'), 'utf8');
const adhkarJson = adhkarScript.slice(adhkarScript.indexOf('{'), adhkarScript.lastIndexOf('}') + 1);
JSON.parse(adhkarJson);
fs.writeFileSync(path.join(target, 'adhkar.json'), adhkarJson);
console.log('wrote adhkar.json');

// YouTube lesson contexts (classification keywords) for the lessons engine.
fs.copyFileSync(path.join(source, 'youtube-contexts.json'), path.join(target, 'youtube-contexts.json'));
console.log('copied youtube-contexts.json');
