import json, pathlib

# Run from the project root: python tool/l10n/keys.py && python tool/l10n/gen.py
# Edit translations in tool/l10n/tr_data.tsv (English<TAB>Marathi<TAB>Hindi).
D = pathlib.Path('tool/l10n')
rows = [l.split('\t') for l in (D / 'tr_data.tsv').read_text(encoding='utf-8').splitlines() if l.strip()]
bad = [r for r in rows if len(r) != 3]
assert not bad, bad[:3]

keys = set(json.loads((D / 'keys.json').read_text(encoding='utf-8')))
have = {r[0] for r in rows}
print('missing translations:', sorted(keys - have))
print('unused translations:', sorted(have - keys - {'Language'}))


def lit(s):
    # TSV holds Dart-escaped text (\n); only quotes need escaping.
    return "'" + s.replace("'", "\\'") + "'"


for col, name, var, lang in [(1, 'strings_mr.dart', 'stringsMr', 'Marathi'), (2, 'strings_hi.dart', 'stringsHi', 'Hindi')]:
    out = ['// $lang translations. Keys are the English text used in tr().'.replace('$lang', lang),
           '// Generated list - edit wording freely, keep {placeholders}.',
           '', 'const Map<String, String> %s = {' % var]
    for r in rows:
        if r[0] == r[col]:
            continue
        out.append('  %s:\n      %s,' % (lit(r[0]), lit(r[col])))
    out.append('};\n')
    pathlib.Path('lib/core/l10n/' + name).write_text('\n'.join(out), encoding='utf-8')
print('rows', len(rows))
