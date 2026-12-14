// Builds assets/nabra/tajweed-hafs.json (engine concepts + Hafs positions) and test fixtures from the original JS.
const fs=require('fs'),path=require('path');
const root=path.resolve(__dirname,'../../..');
global.window={mihrabQuranReaderData:{}};
const qr=root+'/mihrab-phone/web/assets/quran-reader/';
require(qr+'hafs.js');require(qr+'tajweed-hafs.js');
const E=require(root+'/mihrab-phone/src/ui/tajweed-engine.js');
const d=window.mihrabQuranReaderData;
const out={concepts:E.concepts,surahs:d.hafs.surahs.map(s=>[s.start,s.end]),ruleNames:d.tajweed.rules.map(r=>r[1]),marks:d.tajweed.verses};
fs.writeFileSync(path.join(__dirname,'../../assets/nabra/tajweed-hafs.json'),JSON.stringify(out));
const data={hafs:d.hafs,tajweed:d.tajweed};
const qs=['ما هو الإخفاء','ما حكم المد المتصل','أحكام المد','الإخفاء المعكوس','ما حكم النون في «من بعد»','تجويد 2:255','ما أحكام التجويد في 1:7','حكم «سماوات»','مد يدك','what is iqlab','reverse iqlab','ghunnah','ما حكم الصيام في رمضان','حكم النون في من بعد','القلقلة','كرر كل آية 3 مرات','idgham','ما هو المد الصاعد','احكام الميم الساكنة'];
const cases=[];
for(const q of qs)for(const lang of ['ar','en'])cases.push({q,lang,detect:E.detect(q),answer:E.answer(q,{lang,data})});
fs.writeFileSync(path.join(__dirname,'../../test/nabra/fixtures/tajweed.json'),JSON.stringify(cases,null,1));
console.log('ok',cases.length);
