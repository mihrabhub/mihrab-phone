# Rewrites i18n.tr('…$x…', '…$x…') calls into i18n.tf('…{x}…', '…{x}…', {'x': x}) so the catalogs hold fixed
# templates the translation bot can translate. Calls whose interpolations contain Arabic (inline plurals) are
# listed, not rewritten: they need splitting by hand. Run from mihrab-native: python scripts/i18n_templates.py [--dry]
import glob, re, sys

AR = re.compile('[؀-ۿ]')


def read_string(s, i):
    """Parses a single-quoted Dart literal at s[i]; returns (parts, end) where parts are ('t', text) / ('e', expr)."""
    assert s[i] == "'"
    i += 1
    parts, buf = [], ''
    while True:
        c = s[i]
        if c == '\\':
            buf += s[i:i + 2]; i += 2; continue
        if c == "'":
            if buf: parts.append(('t', buf))
            return parts, i + 1
        if c == '$':
            if buf: parts.append(('t', buf)); buf = ''
            if s[i + 1] == '{':
                j, depth = i + 2, 1
                while depth:
                    if s[j] == "'":
                        _, j = read_string(s, j); continue
                    depth += {'{': 1, '}': -1}.get(s[j], 0)
                    j += 1
                parts.append(('e', s[i + 2:j - 1])); i = j; continue
            m = re.match(r'[A-Za-z_]\w*', s[i + 1:])
            parts.append(('e', m.group(0))); i += 1 + len(m.group(0)); continue
        buf += c; i += 1


def skip_ws(s, i):
    while s[i] in ' \n\r\t': i += 1
    return i


def slot(expr, used):
    m = re.fullmatch(r'(?:[\w.!?]*\.)?([A-Za-z_]\w*)!?', expr.strip())
    base = m.group(1) if m else 'n'
    base = re.sub(r'^_', '', base) or 'n'
    name, k = base, 2
    while name in used and used[name] != expr: name, k = f'{base}{k}', k + 1
    used[name] = expr
    return name


def render(parts, names):
    return "'" + ''.join(t if kind == 't' else '{' + names[t] + '}' for kind, t in parts) + "'"


def main():
    dry = '--dry' in sys.argv
    manual, done = [], 0
    for f in sorted(glob.glob('lib/**/*.dart', recursive=True)):
        s = open(f, encoding='utf8').read()
        out, i, changed = [], 0, False
        for m in re.finditer(r'\btr\(\s*', s):
            if m.start() < i: continue
            a = m.end()
            if s[a] != "'": continue
            arp, e1 = read_string(s, a)
            if not any(k == 'e' for k, _ in arp): continue
            j = skip_ws(s, e1)
            if s[j] != ',': continue
            j = skip_ws(s, j + 1)
            if s[j] != "'": continue
            enp, e2 = read_string(s, j)
            line = s.count('\n', 0, m.start()) + 1
            exprs = [t for k, t in arp + enp if k == 'e']
            if any(AR.search(x) for x in exprs):
                manual.append(f'{f}:{line}'); continue
            used, names = {}, {}
            for x in exprs:
                if x not in names: names[x] = slot(x, used)
            args = ', '.join(f"'{names[x]}': {x}" for x in dict.fromkeys(exprs))
            new = 'tf(' + render(arp, names) + ', ' + render(enp, names) + ', {' + args + '}'
            out.append(s[i:m.start()] + new); i = e2; changed = True; done += 1
        if changed:
            out.append(s[i:])
            if not dry: open(f, 'w', encoding='utf8').write(''.join(out))
    print('rewritten', done)
    print('by hand (Arabic inside a value):', *manual, sep='\n  ')


main()
