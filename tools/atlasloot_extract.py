# AtlasLoot Classic (Forever), GPL-2.0-or-later: Berufsrezepte (Profession.lua, Block CLASSIC) und Rezept-Items (Recipe.lua, Block CLASSIC)
import re, sys
d = sys.argv[1]; out = sys.argv[2]
prof = open(d + '/Profession.lua', encoding='utf-8').read().split('\n')
start = next(i for i, l in enumerate(prof) if l.startswith('PROFESSION_DATA.CLASSIC'))
end = next(i for i in range(start + 1, len(prof)) if prof[i].startswith('}'))
P = []
for l in prof[start:end]:
    m = re.match(r'\s*\[(\d+)\] = \{ (nil|\d+), (\d+), (\d+), (\d+), (\d+), \{([^}]*)\}, \{([^}]*)\}', l)
    if not m: continue
    sp, it, pr, s1, s2, s3, rg, rc = m.groups()
    rg = [x.strip() for x in rg.split(',') if x.strip()]
    rc = [x.strip() for x in rc.split(',') if x.strip()]
    forever = int(sp) > 1000000
    P.append((int(sp), 0 if it == 'nil' else int(it), int(pr), int(s1), int(s2), int(s3), list(zip(rg, rc)), forever))
rec = open(d + '/Recipe.lua', encoding='utf-8').read().split('\n')
start = next(i for i, l in enumerate(rec) if l.startswith('RECIPE_DATA.CLASSIC'))
end = next(i for i in range(start + 1, len(rec)) if rec[i].startswith('}'))
R = []
for l in rec[start:end]:
    m = re.match(r'\s*\[(\d+)\] = \{ (\d+), (\d+), (\d+) \}', l)
    if m: R.append(tuple(int(x) for x in m.groups()))
with open(out, 'w', encoding='utf-8') as f:
    f.write('AL_PROF = {\n')
    for sp, it, pr, s1, s2, s3, rgs, fv in P:
        f.write('[%d]={%d,%d,%d,%d,%d,{%s},%s},\n' % (sp, it, pr, s1, s2, s3, ','.join('{%s,%s}' % (a, b) for a, b in rgs), 'true' if fv else 'false'))
    f.write('}\nAL_RECIPE = {\n')
    for it, pr, rank, sp in R:
        f.write('[%d]={%d,%d,%d},\n' % (it, pr, rank, sp))
    f.write('}\n')
print(len(P), 'Rezepte,', sum(1 for p in P if p[7]), 'davon Forever;', len(R), 'Rezept-Items')
