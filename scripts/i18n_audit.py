# Lists Arabic UI strings passed to i18n.tr() that are missing from assets/locales/ar.json, and keys some language lacks.
# Run from mihrab-native: python scripts/i18n_audit.py
import re,json,os,glob,collections
L={l:json.load(open(f'assets/locales/{l}.json',encoding='utf8')) for l in ['ar','en','fr','id','tr','bn','ur']}
rev={}
for k,v in L['ar'].items():
    if isinstance(v,str): rev.setdefault(v.strip(),k)
pat=re.compile(r"""\bt[rf]\(\s*'((?:[^'\\]|\\.)*)'""")
missing=collections.defaultdict(set); partial=collections.defaultdict(set); total=0
for f in glob.glob('lib/**/*.dart',recursive=True):
    s=open(f,encoding='utf8').read()
    for m in pat.finditer(s):
        a=m.group(1)
        if '$' in a or not re.search('[\u0600-\u06ff]',a): continue
        total+=1
        k=rev.get(a.strip()) or rev.get(a.strip().replace('…','...')) or rev.get(a.strip().replace('...','…'))
        rel=f.replace('\\','/')[4:]
        if not k: missing[rel].add(a)
        else:
            lack=[l for l in ['fr','id','tr','bn','ur'] if not L[l].get(k)]
            if lack: partial[rel].add((k,','.join(lack)))
nm=sum(len(v) for v in missing.values()); npart=sum(len(v) for v in partial.values())
print('tr calls (static):',total,'| strings missing from ar.json:',nm,'| keys lacking some language:',npart)
for f,v in sorted(missing.items(),key=lambda x:-len(x[1])): print(f'{len(v):4} {f}')
print('--- dynamic (with $) tr calls:',sum(len(re.findall(r"""\btr\(\s*'[^']*\$""",open(f,encoding='utf8').read())) for f in glob.glob('lib/**/*.dart',recursive=True)))
