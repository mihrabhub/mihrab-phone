"""Builds assets/data/books-extra.json: curated classical texts from OpenITI and tafsirs from Quranpedia.

Usage: python tools/build_books_extra.py <openiti_metadata.tsv> <quranpedia_tafsir_rows.json>

- OpenITI: primary Arabic versions by a whitelist of approved classical authors; tafsir titles are
  skipped (tafsir comes from Quranpedia). License CC BY-NC-SA 4.0.
- Quranpedia: only the "golden" and language/tools tafsirs agreed by the project. Muyassar (2012) and Mukhtasar (2003) wait for
  publisher permission.
"""
import csv, json, re, sys

# author URI -> (Arabic display name, default field)
OI_AUTHORS = {
    '0179MalikIbnAnas': ('الإمام مالك بن أنس', 'hadith'),
    '0204Shafici': ('الإمام الشافعي', 'fiqh'),
    '0211CabdRazzaqSancani': ('عبد الرزاق الصنعاني', 'hadith'),
    '0241IbnHanbal': ('الإمام أحمد بن حنبل', 'hadith'),
    '0255CabdAllahDarimi': ('الدارمي', 'hadith'),
    '0256Bukhari': ('الإمام البخاري', 'hadith'),
    '0261Muslim': ('الإمام مسلم', 'hadith'),
    '0273IbnMaja': ('ابن ماجه', 'hadith'),
    '0275AbuDawudSijistani': ('أبو داود السجستاني', 'hadith'),
    '0279Tirmidhi': ('الترمذي', 'hadith'),
    '0280CuthmanIbnSacidDarimi': ('عثمان بن سعيد الدارمي', 'aqeedah'),
    '0290IbnAhmadIbnHanbal': ('عبد الله بن أحمد بن حنبل', 'aqeedah'),
    '0303Nasai': ('النسائي', 'hadith'),
    '0311IbnKhuzaymaNaysaburi': ('ابن خزيمة', 'hadith'),
    '0321Tahawi': ('الطحاوي', 'hadith'),
    '0354IbnHibbanBusti': ('ابن حبان', 'hadith'),
    '0360AbuBakrAjurri': ('الآجري', 'aqeedah'),
    '0385Daraqutni': ('الدارقطني', 'hadith'),
    '0387IbnBattaCukbari': ('ابن بطة العكبري', 'aqeedah'),
    '0458Bayhaqi': ('البيهقي', 'hadith'),
    '0463IbnCabdBarr': ('ابن عبد البر', 'hadith'),
    '0516IbnMascudBaghawi': ('البغوي', 'hadith'),
    '0510IbnMascudBaghawi': ('البغوي', 'hadith'),
    '0620IbnQudamaMaqdisi': ('ابن قدامة المقدسي', 'fiqh'),
    '0656IbnCabdQawiMundhiri': ('المنذري', 'hadith'),
    '0676Nawawi': ('النووي', 'hadith'),
    '0728IbnTaymiyya': ('شيخ الإسلام ابن تيمية', 'aqeedah'),
    '0748Dhahabi': ('الذهبي', 'general'),
    '0751IbnQayyimJawziyya': ('ابن قيم الجوزية', 'general'),
    '0774IbnKathir': ('ابن كثير', 'general'),
    '0792SadrDinIbnAbiCizzAdhraci': ('ابن أبي العز الحنفي', 'aqeedah'),
    '0795IbnRajabHanbali': ('ابن رجب الحنبلي', 'hadith'),
    '0852IbnHajarCasqalani': ('ابن حجر العسقلاني', 'hadith'),
    '0968IbnAhmadAbuNajaHajjawi': ('الحجاوي', 'fiqh'),
    '1051IbnYunusBuhutiHanbali': ('البهوتي', 'fiqh'),
    '1182IbnIsmacilSancani': ('الصنعاني', 'hadith'),
    '1188ShamsDinSaffarini': ('السفاريني', 'aqeedah'),
    '1206IbnCabdWahhab': ('محمد بن عبد الوهاب', 'aqeedah'),
    '1233SulaymanSibtIbnCabdWahhab': ('سليمان بن عبد الله آل الشيخ', 'aqeedah'),
    '1255Shawkani': ('الشوكاني', 'fiqh'),
    '1376CabdRahmanSacdi': ('عبد الرحمن السعدي', 'aqeedah'),
}

FIELD_WORDS = [
    ('aqeedah', r'عقيد|اعتقاد|توحيد|السنة|سنة|الإيمان|ايمان|الجهمية|الرد على|الصفات|التوحيد|الشرك|القدر|الرؤية|العرش|العلو'),
    ('fiqh', r'فقه|المغني|الكافي|المقنع|العمدة|عمدة|الأم|الطهارة|الصلاة|الزكاة|الصيام|الحج|البيوع|النكاح|الفرائض|المناسك|الفتاوى|فتاوى|أحكام|الإقناع|زاد المستقنع|الروض|منار|كشاف'),
    ('seerah', r'سيرة|السيرة|المغازي|الشمائل|زاد المعاد|البداية والنهاية|تاريخ|التاريخ|طبقات|سير أعلام'),
    ('hadith', r'صحيح|سنن|مسند|موطأ|الموطأ|الأربعين|أربعين|رياض الصالحين|بلوغ المرام|فتح الباري|شرح مسلم|جامع العلوم|علل|العلل|الرجال|الضعفاء|الثقات|مصطلح|نخبة|التقريب'),
]

CITIES = {'بيروت', 'دمشق', 'القاهرة', 'الرياض', 'مصر', 'الكويت', 'مكة', 'المدينة المنورة', 'جدة', 'عمان', 'بغداد', 'حلب', 'الدمام', 'لبنان', 'السعودية', 'القاهره', 'حيدر آباد'}
GENERIC_TITLES = {'صحيح', 'مسند', 'سنن', 'السنن', 'موطأ', 'الموطأ', 'المسند', 'الصحيح', 'جامع', 'الجامع'}

def clean_title(t):
    t = (t or '').split('::')[0]
    t = re.sub(r'\s+', ' ', t).strip(' -–')
    return t

def guess_field(title, default):
    for f, pat in FIELD_WORDS:
        if re.search(pat, title):
            return f
    return default

def build_oi(path):
    csv.field_size_limit(10**9)
    out, seen = [], set()
    for x in csv.DictReader(open(path, encoding='utf-8'), delimiter='\t'):
        if x['status'] != 'pri' or x['language'] != 'ara':
            continue
        author_uri = x['versionUri'].split('.')[0]
        if author_uri not in OI_AUTHORS:
            continue
        title = clean_title(x['title_ar'])
        if len(title) < 3 or 'تفسير' in title:
            continue
        tok = int(x['tok_length'] or 0)
        if tok < 800:  # fragments and stubs
            continue
        if title in GENERIC_TITLES:
            title = f'{title} {OI_AUTHORS[author_uri][0].replace("الإمام ", "")}'
        key = (author_uri, title)
        if key in seen:
            continue
        seen.add(key)
        name, default = OI_AUTHORS[author_uri]
        ed = [s.strip(' ¶\n\t') for s in (x['ed_info'] or '').split('::')]
        ed = [s for s in ed if s and 'http' not in s and not re.fullmatch(r'[\d\s\-–هـم/]+', s)]
        # The first part is the editor only when it is not a city or a publisher.
        if ed and (ed[0] in CITIES or ed[0].startswith(('دار ', 'مكتبة', 'مؤسسة', 'المكتب'))):
            ed.insert(0, '')
        out.append({
            'id': 'oi_' + x['versionUri'],
            'src': 'openiti',
            'title': title,
            'author': name,
            'field': guess_field(title, default),
            'editor': ed[0] if ed else '',
            'edition': ' • '.join(e for e in ed[1:4] if e),
            'url': x['url'],
            'words': tok,
        })
    return out

QP_GOLDEN = [2012, 2003, 3, 27804, 308, 27797, 201, 2013, 305, 1575, 4, 136, 2, 149, 295, 134, 27758, 269,
             27759, 27767, 27765, 27770, 332, 343, 400, 183, 557, 169, 520, 409]
QP_TOOLS = [348, 341, 27760, 546, 351, 27771, 27784, 64, 162, 367]
QP_NEEDS_PERMISSION = {2012, 2003}

def build_qp(path):
    rows = {r[0]: r for r in json.load(open(path, encoding='utf-8'))}
    out = []
    for tier, ids in (('golden', QP_GOLDEN), ('tools', QP_TOOLS)):
        for i in ids:
            if i in QP_NEEDS_PERMISSION or i not in rows:
                continue
            _, name, author, _, mohaqeq, nasher, year, parts = rows[i]
            out.append({
                'id': f'qp_{i}',
                'src': 'quranpedia',
                'qpId': i,
                'tier': tier,
                'title': name,
                'author': author,
                'field': 'quran',
                'editor': mohaqeq or '',
                'edition': ' • '.join(s for s in (nasher, str(year or '').strip()) if s),
            })
    return out

if __name__ == '__main__':
    oi = build_oi(sys.argv[1])
    qp = build_qp(sys.argv[2])
    json.dump({'version': 1, 'openiti': oi, 'quranpedia': qp},
              open('assets/data/books-extra.json', 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
    from collections import Counter
    print('openiti', len(oi), Counter(b['field'] for b in oi))
    print('quranpedia', len(qp))
