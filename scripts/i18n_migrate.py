# Moves Arabic UI strings passed to i18n.tr('ar', 'en') into assets/locales/ar.json and en.json,
# so the translation bot sees them. Keys: <file stem>.<slug of the English>. Prints the keys it added.
# Run from mihrab-native: python scripts/i18n_migrate.py [--dry]
import re, json, glob, sys, collections

def unesc(s):
    return re.sub(r"\\(.)", lambda m: {'n': '\n', 't': '\t'}.get(m.group(1), m.group(1)), s)

LIT = r"'((?:[^'\\]|\\.)*)'"
PAT = re.compile(r"\bt[rf]\(\s*" + LIT + r"(?:\s*,\s*" + LIT + r")?")
ar = json.load(open('assets/locales/ar.json', encoding='utf8'))
en = json.load(open('assets/locales/en.json', encoding='utf8'))
have = {v.strip() for v in ar.values() if isinstance(v, str)}
added, noen = collections.OrderedDict(), []
for f in sorted(glob.glob('lib/**/*.dart', recursive=True)):
    src = open(f, encoding='utf8').read()
    stem = f.replace('\\', '/').split('/')[-1][:-5]
    for m in PAT.finditer(src):
        a = m.group(1)
        if '$' in a or not re.search('[\u0600-\u06ff]', a):
            continue
        a = unesc(a)
        if a.strip() in have or a.strip().replace('…', '...') in have or a.strip().replace('...', '…') in have:
            continue
        e = unesc(m.group(2)) if m.group(2) and '$' not in m.group(2) else ''
        slug = re.sub(r'[^a-z0-9]+', '_', e.lower()).strip('_')[:40] or 'text'
        key, n = f'{stem}.{slug}', 2
        while key in ar or key in added:
            key, n = f'{stem}.{slug}_{n}', n + 1
        added[key] = (a, e)
        have.add(a.strip())
        if not e:
            noen.append(key)
print('added', len(added), 'without English', len(noen))
if '--dry' not in sys.argv:
    for k, (a, e) in added.items():
        ar[k] = a
        if e:
            en[k] = e
    for name, d in (('ar', ar), ('en', en)):
        with open(f'assets/locales/{name}.json', 'w', encoding='utf8', newline='\n') as fh:
            json.dump(d, fh, ensure_ascii=False, indent=2)
            fh.write('\n')
    open('build/i18n-added-keys.txt', 'w', encoding='utf8').write('\n'.join(added) + '\n')
    open('build/i18n-no-english.txt', 'w', encoding='utf8').write('\n'.join(f'{k}\t{added[k][0]}' for k in noen) + '\n')
