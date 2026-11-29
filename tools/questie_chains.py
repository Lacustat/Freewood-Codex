# Liest aus QuestieDB (Forever, gebacken in der .toc) NUR die Ketten-Zusammenhaenge:
# preQuestGroup (12), preQuestSingle (13), nextQuestInChain (22), zoneOrSort (17, nur zum Abgleich der Dungeon-Zuordnung).
import base64, json, struct, sys, re
def cbor(b, i=0):
    ib = b[i]; mt = ib >> 5; ai = ib & 31; i += 1
    def arg(ai, i):
        if ai < 24: return ai, i
        n = {24: 1, 25: 2, 26: 4, 27: 8}[ai]
        return int.from_bytes(b[i:i+n], 'big'), i + n
    if mt == 7:
        if ai == 20: return False, i
        if ai == 21: return True, i
        if ai == 22 or ai == 23: return None, i
        if ai == 25:
            h = int.from_bytes(b[i:i+2], 'big'); return float(h), i+2
        if ai == 26: return struct.unpack('>f', b[i:i+4])[0], i+4
        if ai == 27: return struct.unpack('>d', b[i:i+8])[0], i+8
        return None, i
    v, i = arg(ai, i)
    if mt == 0: return v, i
    if mt == 1: return -1 - v, i
    if mt == 2: return b[i:i+v], i + v
    if mt == 3: return b[i:i+v].decode('utf-8', 'replace'), i + v
    if mt == 4:
        out = []
        for _ in range(v):
            x, i = cbor(b, i); out.append(x)
        return out, i
    if mt == 5:
        out = {}
        for _ in range(v):
            k, i = cbor(b, i); x, i = cbor(b, i); out[k] = x
        return out, i
    if mt == 6:
        return cbor(b, i)
    return None, i
toc = sys.argv[1]
vals = {}
for line in open(toc, encoding='utf-8', errors='replace'):
    m = re.match(r'## X-Quest-(\d+)-(12|13|S)(?:-(\d+))?: (.*)$', line.rstrip('\n'))
    if m:
        qid, f, part, val = m.groups()
        vals.setdefault((int(qid), f), {})[int(part) if part else 0] = val
out = {}
for (qid, f), parts in vals.items():
    if 0 in parts and parts[0].startswith('~'):
        s = ''.join(parts[k] for k in sorted(parts) if k > 0)
    else:
        s = parts.get(0, '')
    try:
        v, _ = cbor(base64.b64decode(s))
    except Exception as e:
        continue
    e = out.setdefault(qid, {})
    if f == '12': e['pg'] = v
    elif f == '13': e['ps'] = v
    else:
        # Skalarzeile: Map Feldnummer -> Wert (nur 17 und 22)
        if isinstance(v, dict):
            if 17 in v: e['z'] = v[17]
            if 22 in v: e['nx'] = v[22]
            if 1 in v and isinstance(v[1], str): e['n'] = v[1]
        elif isinstance(v, list):
            e['raw'] = 'list'
json.dump(out, open(sys.argv[2], 'w'))
print(len(out), 'Quests;', sum(1 for e in out.values() if 'pg' in e or 'ps' in e), 'mit Vorquest;', sum(1 for e in out.values() if e.get('nx')), 'mit Folgequest')
ex = out.get(7848) or out.get(96393)
print('Beispiel', ex)
