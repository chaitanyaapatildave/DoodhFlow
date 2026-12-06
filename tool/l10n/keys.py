import re, pathlib, json

# Literal-only tr('...') keys (adjacent literals joined); skips interpolated.
call = re.compile(r"tr\(\s*((?:'(?:[^'\\]|\\.)*'\s*)+)[,)]")
lit = re.compile(r"'((?:[^'\\]|\\.)*)'")

keys = {}
for p in sorted(pathlib.Path('lib').rglob('*.dart')):
    if 'l10n' in p.parts:
        continue
    s = p.read_bytes().decode('utf-8')
    for m in call.finditer(s):
        text = ''.join(lit.findall(m.group(1)))
        if '$' in text:
            continue
        text = text.replace("\\'", "'")
        keys.setdefault(text, str(p))

pathlib.Path('tool/l10n/keys.json').write_text(
    json.dumps(sorted(keys), ensure_ascii=False, indent=0), encoding='utf-8')
print(len(keys))
