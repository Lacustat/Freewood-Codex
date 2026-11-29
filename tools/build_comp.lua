-- Freewood-Codex: erzeugt CodexCompData.lua (Berufe, Instanzen, Dungeon-Quests) fuer den Reiter "Handbuch" (Codex 0.58.0)
--
-- Aufruf (texlua, Lua 5.3):
--   texlua tools/build_comp.lua <CodexData-Ordner> <ForeverData-Ordner> <al_data.lua> <questie_chains.lua> <Ausgabe.lua> <Bericht.txt>
--
-- Quellen:
--   * Berufe: AtlasLoot Classic (Forever), GPL-2.0-or-later, Profession.lua/Recipe.lua (vorher mit atlasloot_extract.py gelesen).
--   * Quest-Zuordnung zu Instanzen: NUR eigene Daten. Freewood-ForeverData (Ziele und Quest-Items -> Kreaturen, die in einer Instanz
--     gesehen wurden, Feld iz) und Freewood-CodexData (pfQuest, MIT: Ziele -> Kreaturen/Objekte/Items mit Fundorten in Dungeon-Gebieten).
--   * Gelernte Zuordnung (ForeverData extra.qinst, aus dem Handbuch der Spieler) hat Vorrang vor allem anderen.
--   * Ketten: pfQuest und ForeverData (Vorquests); aus QuestieDB (Forever) der Zusammenhang "ist Vorquest von"
--     (preQuestSingle/preQuestGroup) und seit 29.11.2026 (Entscheidung Lacustat) die Zone (zoneOrSort) fuer Quests,
--     die mit eigenen Daten keine Instanz bekommen. Keine Texte, keine sonstigen Daten.
-- Attune und ForeverDungeonJournal werden hier NICHT gelesen (nur im getrennten Abgleich-Bericht, compare_refs.lua).

local CD, FD, ALF, QCF, OUT, REP = arg[1], arg[2], arg[3], arg[4], arg[5], arg[6]
assert(CD and FD and ALF and QCF and OUT and REP, "Aufruf: build_comp.lua <CodexData> <ForeverData> <al_data> <questie_chains> <Ausgabe> <Bericht>")

------------------------------------------------------------------------
-- Instanzen (eigene Liste): Schluessel, Deutsch, Englisch, Art, Stufen, Instanz-IDs (GetInstanceInfo), Gebiets-IDs (pfQuest)
------------------------------------------------------------------------
local INST = {
    { "RFC", "Flammenschlund", "Ragefire Chasm", "d", 13, 18, { 389 }, { 2437 } },
    { "WC", "Die Höhlen des Wehklagens", "Wailing Caverns", "d", 15, 25, { 43 }, { 718 } },
    { "DM", "Die Todesminen", "The Deadmines", "d", 17, 26, { 36 }, { 1581 } },
    { "HOT", "Halle der Thane", "Hall of Thanes", "d", 13, 20, { 3065 }, {} },
    { "ROL", "Ruinen von Lordaeron", "Ruins of Lordaeron", "d", 15, 22, { 2999 }, {} },
    { "SFK", "Burg Schattenfang", "Shadowfang Keep", "d", 20, 30, { 33 }, { 209 } },
    { "BFD", "Die Tiefschwarze Grotte", "Blackfathom Deeps", "d", 24, 32, { 48 }, { 719 } },
    { "STOCK", "Das Verlies", "The Stockade", "d", 24, 32, { 34 }, { 717 } },
    { "EXW", "Ausgrabungsstätte: Sumpfland", "Excavation Site: Wetlands", "d", 26, 33, { 2998 }, {} },
    { "DAL", "Stadt Dalaran", "City of Dalaran", "d", 28, 35, { 2959 }, {} },
    { "GNOM", "Gnomeregan", "Gnomeregan", "d", 29, 38, { 90 }, { 721 } },
    { "RFK", "Kral der Klingenhauer", "Razorfen Kraul", "d", 29, 38, { 47 }, { 491 } },
    { "SM", "Das Scharlachrote Kloster", "Scarlet Monastery", "d", 30, 44, { 189 }, { 796 } },
    { "DRC", "Die versunkene Stadt", "The Drowned City", "d", 35, 42, { 2970 }, {} },
    { "RFD", "Hügel der Klingenhauer", "Razorfen Downs", "d", 37, 46, { 129 }, { 722 } },
    { "KRO", "Krol'dok-Festung", "Krol'dok Stronghold", "d", 40, 47, { 3039 }, {} },
    { "ULD", "Uldaman", "Uldaman", "d", 41, 51, { 70 }, { 1337 } },
    { "ZF", "Zul'Farrak", "Zul'Farrak", "d", 44, 54, { 209 }, { 1176 } },
    { "MARA", "Maraudon", "Maraudon", "d", 46, 55, { 349 }, { 2100 } },
    { "ALC", "Alcaz-Gefängnis", "Alcaz Island Prison", "d", 48, 55, {}, {} },
    { "ST", "Der Tempel von Atal'Hakkar", "The Temple of Atal'Hakkar", "d", 50, 60, { 109 }, { 1477 } },
    { "BRD", "Die Schwarzfels-Tiefen", "Blackrock Depths", "d", 52, 60, { 230 }, { 1584 } },
    { "BRS", "Schwarzfelsspitze", "Blackrock Spire", "d", 55, 60, { 229 }, { 1583 } },
    { "BMH", "Schwarzmaulfeste", "Blackmaw Hold", "d", 55, 60, {}, {} },
    { "DME", "Düsterbruch", "Dire Maul", "d", 55, 60, { 429 }, { 2557 } },
    { "SCHOLO", "Scholomance", "Scholomance", "d", 58, 60, { 289 }, { 2057 } },
    { "SHT", "Terrasse des Formers", "Shaper's Terrace", "d", 58, 60, {}, {} },
    { "STRAT", "Stratholme", "Stratholme", "d", 58, 60, { 329 }, { 2017 } },
    { "ZG", "Zul'Gurub", "Zul'Gurub", "r", 60, 60, { 309 }, { 1977 } },
    { "ONY", "Onyxias Hort", "Onyxia's Lair", "r", 60, 60, { 249 }, { 2159 } },
    { "MC", "Geschmolzener Kern", "Molten Core", "r", 60, 60, { 409 }, { 2717 } },
    { "BWL", "Pechschwingenhort", "Blackwing Lair", "r", 60, 60, { 469 }, { 2677 } },
    { "AQ20", "Ruinen von Ahn'Qiraj", "Ruins of Ahn'Qiraj", "r", 60, 60, { 509 }, { 3429 } },
    { "AQ40", "Tempel von Ahn'Qiraj", "Temple of Ahn'Qiraj", "r", 60, 60, { 531 }, { 3428 } },
    { "NAXX", "Naxxramas", "Naxxramas", "r", 60, 60, { 533 }, { 3456 } },
}
-- Woerter im Questtext, die eindeutig auf eine Instanz zeigen (Deutsch und Englisch)
local TEXT = {
    RFC = { "Flammenschlund", "Ragefire Chasm" }, WC = { "Höhlen des Wehklagens", "Wailing Caverns" },
    DM = { "Todesminen", "Deadmines" }, SFK = { "Burg Schattenfang", "Shadowfang Keep" },
    BFD = { "Tiefschwarze Grotte", "Tiefschwarzen Grotte", "Blackfathom Deeps" }, STOCK = { "im Verlies", "Stockade" },
    GNOM = { "Gnomeregan" }, RFK = { "Kral der Klingenhauer", "Razorfen Kraul" }, RFD = { "Hügel der Klingenhauer", "Razorfen Downs" },
    SM = { "Scharlachrote Kloster", "Scharlachroten Kloster", "Scarlet Monastery" }, ULD = { "Uldaman" }, ZF = { "Zul'Farrak" },
    MARA = { "Maraudon" }, ST = { "Tempel von Atal'Hakkar", "Temple of Atal'Hakkar", "Versunkenen Tempel", "Sunken Temple" },
    BRD = { "Schwarzfelstiefen", "Schwarzfels-Tiefen", "Blackrock Depths" }, BRS = { "Schwarzfelsspitze", "Blackrock Spire" },
    DME = { "Düsterbruch", "Dire Maul" }, SCHOLO = { "Scholomance" }, STRAT = { "Stratholme" },
    HOT = { "Halle der Thane", "Hall of Thanes" }, ROL = { "Ruinen von Lordaeron", "Ruins of Lordaeron" },
    EXW = { "Ausgrabungsstätte", "Excavation Site" }, DRC = { "versunkene Stadt", "versunkenen Stadt", "Drowned City" },
    KRO = { "Krol'dok" }, ALC = { "Alcaz" }, BMH = { "Schwarzmaul", "Blackmaw" }, SHT = { "Terrasse des Formers", "Shaper's Terrace" },
}

local byInst, byArea, byKey = {}, {}, {}
for _, e in ipairs(INST) do
    byKey[e[1]] = e
    for _, id in ipairs(e[7]) do byInst[id] = e[1] end
    for _, a in ipairs(e[8]) do byArea[a] = e[1] end
end

------------------------------------------------------------------------
-- Daten laden
------------------------------------------------------------------------
FreewoodCodexSeed = {}
for _, f in ipairs({ "Meta", "Quests", "QuestNames", "Units", "UnitsNames", "Objects", "Items" }) do dofile(CD .. "/" .. f .. ".lua") end
local S = FreewoodCodexSeed

FreewoodForeverData = nil
for line in io.lines(FD .. "/Freewood-ForeverData.toc") do
    local fn = line:match("^([%w_]+%.lua)%s*$")
    if fn then dofile(FD .. "/" .. fn) end
end
local F = FreewoodForeverData
dofile(ALF)
dofile(QCF)

-- Bosslisten aus Freewood-Guild (eigene Liste, Inst.LIST: Schluessel, EN, DE, Bosse EN; Inst.ALIAS: DE -> EN)
local GUILD_KEY = { DM = "DM", STOCK = "STOCK", LBRS = "BRS", UBRS = "BRS", DME = "DME", SCHOLO = "SCHOLO", STRAT = "STRAT", SM = "SM",
    GNOM = "GNOM", ULD = "ULD", MARA = "MARA", AQ20 = "AQ20", AQ40 = "AQ40", NAXX = "NAXX", EXW = "EXW", ALC = "ALC" }
local bossInst = {}
do
    local GI = arg[7]
    if GI then
        local Share = { handlers = {}, startHooks = {}, requestHooks = {}, sendAllHooks = {} }
        _G.Freewood = setmetatable({ L = setmetatable({}, { __index = function(_, k) return k end }) }, { __index = function() return function() end end })
        local NS = { Guild = setmetatable({ Share = Share }, { __index = function() return function() end end }) }
        local chunk = assert(loadfile(GI))
        pcall(chunk, "Freewood-Guild", NS)
        local Inst = rawget(NS.Guild, "Inst")
        for _, e in ipairs(Inst and Inst.LIST or {}) do
            local key = byKey[e[1]] and e[1] or GUILD_KEY[e[1]]
            if key and byKey[key] then
                for _, b in ipairs(e[4] or {}) do bossInst[b:lower()] = key end
            end
        end
        for de, en in pairs(Inst and Inst.ALIAS or {}) do
            local k = bossInst[en:lower()]
            if k then bossInst[de:lower()] = k end
        end
    end
end
local function BossInst(name)
    if type(name) ~= "string" then return nil end
    return bossInst[name:lower()]
end

local fq, fu = {}, {}
for _, r in ipairs(F.list) do
    if r.y == "q" then fq[tonumber(r.id)] = r elseif r.y == "u" then fu[tonumber(r.id)] = r end
end
local fqd = F.extra and F.extra.cat and F.extra.cat.qd or {}
local fqt = F.extra and F.extra.cat and F.extra.cat.q or {}

local function Fields(s, n)
    local out, pos = {}, 1
    for i = 1, n do
        local e = s:find("|", pos, true)
        if e then out[i] = s:sub(pos, e - 1); pos = e + 1 else out[i] = s:sub(pos); pos = #s + 2 end
    end
    return out
end

-- Instanzen einer Kreatur / eines Objekts aus pfQuest-Fundorten
local function SeedInst(kind, id)
    local s = (kind == "u" and S.u or S.o)[id]
    if not s then return {} end
    local out = {}
    for area in (Fields(s, 4)[4] or ""):gmatch("(%d+):") do
        local k = byArea[tonumber(area)]
        if k then out[k] = true end
    end
    return out
end
-- Instanzen einer Kreatur aus ForeverData (gesehen in Instanz)
local function OwnInst(id)
    local u = fu[id]
    local out = {}
    for inst in pairs(u and u.iz or {}) do
        local k = byInst[tonumber(inst)]
        if k then out[k] = true end
    end
    return out
end
local function UnitInst(id)
    local own = OwnInst(id)
    if next(own) then return own, "own" end
    local set = SeedInst("u", id)
    if next(set) then return set, "seed" end
    -- Boss nach Namen (eigene Bossliste des Guild-Moduls)
    local u = fu[id]
    local k = BossInst(S.ue and S.ue[id]) or BossInst(S.ud and S.ud[id]) or (u and (BossInst(u.n) or BossInst(u.cen) or BossInst(u.cde)))
    if k then return { [k] = true }, "boss" end
    return {}, nil
end
-- Ein Item zeigt auf eine Instanz, wenn mindestens die Haelfte seiner Quellen (nach Chance) dort liegt
local function ItemInst(id)
    local s = S.i[id]
    local votes, total = {}, 0
    if s then
        for part in s:gmatch("[^;]+") do
            local tag, body = part:sub(1, 1), part:sub(2)
            if tag == "u" or tag == "o" then
                for k, v in body:gmatch("(%d+)=([%d%.]+)") do
                    local w = tonumber(v) or 1
                    total = total + w
                    local set = tag == "u" and UnitInst(tonumber(k)) or SeedInst("o", tonumber(k))
                    for key in pairs(set) do votes[key] = (votes[key] or 0) + w end
                end
            end
        end
    end
    local out = {}
    for key, w in pairs(votes) do if total > 0 and w / total >= 0.5 then out[key] = true end end
    return out
end

------------------------------------------------------------------------
-- Quests zuordnen
------------------------------------------------------------------------
local assign, why = {}, {}
local function Vote(votes, set) for k in pairs(set) do votes[k] = (votes[k] or 0) + 1 end end

local function Decide(qid, votes, n, src)
    local best, bestN, second = nil, 0, 0
    for k, v in pairs(votes) do
        if v > bestN then second = bestN; best, bestN = k, v elseif v > second then second = v end
    end
    if best and bestN > second and bestN * 2 >= n then
        assign[qid] = best
        why[qid] = src
        return true
    end
    return false
end

-- 0) gelernt im Spiel (ForeverData extra.qinst); unbekannte Instanz-IDs ueber gelernte Namen (extra.inames)
local fqi = F.extra and F.extra.qinst or {}
local fin = F.extra and F.extra.inames or {}
for id, name in pairs(fin) do
    if not byInst[id] then
        local n = tostring(name):lower()
        for _, e in ipairs(INST) do
            if e[2]:lower() == n or e[3]:lower() == n then byInst[id] = e[1]; table.insert(e[7], id) end
        end
    end
end
for qid, insts in pairs(fqi) do
    local best, bn = nil, 0
    for inst, cnt in pairs(insts) do if byInst[inst] and cnt > bn then best, bn = inst, cnt end end
    if best then assign[qid] = byInst[best]; why[qid] = "im Spiel gelernt" end
end

-- 1) eigene Daten (ForeverData)
for qid, q in pairs(fq) do
    if assign[qid] then goto continue end
    local votes, n = {}, 0
    for _, o in ipairs(q.obj or {}) do
        for npc in pairs(o.ids or {}) do n = n + 1; Vote(votes, UnitInst(tonumber(npc))) end
        if o.item then n = n + 1; Vote(votes, ItemInst(tonumber(o.item))) end
    end
    for item, src in pairs(q.qi or {}) do
        for ref in pairs(src) do
            local kind, id = tostring(ref):match("^(%a)(%d+)$")
            if kind == "u" then n = n + 1; Vote(votes, UnitInst(tonumber(id))) end
        end
    end
    if q.give and tonumber(q.give.m) and q.give.m < 0 and byInst[-q.give.m] then n = n + 1; Vote(votes, { [byInst[-q.give.m]] = true }) end
    if n > 0 then Decide(qid, votes, n, "eigene Ziele") end
    ::continue::
end
-- 2) pfQuest (nur Quests, die noch keine Zuordnung haben)
for qid, s in pairs(S.q) do
    if not assign[qid] then
        local f = Fields(s, 9)
        local votes, n = {}, 0
        for k, id in (f[9] or ""):gmatch("(%a)(%d+)") do
            id = tonumber(id)
            n = n + 1
            if k == "U" then Vote(votes, (UnitInst(id))) elseif k == "O" then Vote(votes, SeedInst("o", id)) elseif k == "I" then Vote(votes, ItemInst(id)) end
        end
        -- Geber in der Instanz
        for k, id in (f[7] or ""):gmatch("(%a)(%d+)") do
            if k == "U" then local set = UnitInst(tonumber(id)) if next(set) then n = n + 1; Vote(votes, set) end end
        end
        if n > 0 then Decide(qid, votes, n, "Ziele (pfQuest)") end
    end
end
-- 3) Questtext nennt die Instanz (eigene Texte und pfQuest-Titel)
local function TextOf(qid)
    local t = {}
    local q = fq[qid]
    if q then
        t[#t + 1] = q.t or ""
        for _, o in ipairs(q.obj or {}) do t[#t + 1] = o.txt or o.name or "" end
    end
    local d = fqd[qid]
    if type(d) == "table" then
        for _, v in pairs(d) do if type(v) == "string" then t[#t + 1] = v end end
    elseif type(d) == "string" then t[#t + 1] = d end
    return table.concat(t, " ")
end
for qid in pairs(fq) do
    if not assign[qid] then
        local text, hit, n = TextOf(qid), nil, 0
        for key, words in pairs(TEXT) do
            for _, w in ipairs(words) do
                if text:find(w, 1, true) then
                    if hit ~= key then n = n + 1; hit = key end
                    break
                end
            end
        end
        if n == 1 then assign[qid] = hit; why[qid] = "Questtext" end
    end
end

-- 4) QuestieDB-Zone (zoneOrSort) fuer die uebrigen Quests. Gebiets-IDs: unsere Liste (pfQuest-Gebiete), die Forever-Gebiete
--    und Gebiete, die sich aus eigenen Zuordnungen ergeben (mindestens 2 eigene Quests in derselben Zone, alle in derselben Instanz).
local zoneKey = {}
for a, k in pairs(byArea) do zoneKey[a] = k end
for a, k in pairs({ [16544] = "DAL", [16611] = "ROL", [16732] = "EXW", [16919] = "HOT" }) do zoneKey[a] = zoneKey[a] or k end
do
    local seen = {}
    for qid, key in pairs(assign) do
        local z = QC[qid] and QC[qid].z
        if z and z > 0 and not zoneKey[z] then
            seen[z] = seen[z] or {}
            seen[z][key] = (seen[z][key] or 0) + 1
        end
    end
    for z, keys in pairs(seen) do
        local only, cnt, nkeys = nil, 0, 0
        for k, c in pairs(keys) do nkeys = nkeys + 1; only, cnt = k, c end
        -- Forever-Gebiete (ID > 16000) sind eng umrissen: dort reicht eine eigene Quest
        if nkeys == 1 and (cnt >= 2 or (z > 16000 and cnt >= 1)) then zoneKey[z] = only end
    end
end
local questieAssigned = 0
for qid, e in pairs(QC) do
    if not assign[qid] and e.z and zoneKey[e.z] then
        assign[qid] = zoneKey[e.z]
        why[qid] = "QuestieDB-Zone"
        questieAssigned = questieAssigned + 1
    end
end

------------------------------------------------------------------------
-- Ketten (Vorquests): pfQuest, ForeverData, Zusammenhang aus QuestieDB
------------------------------------------------------------------------
local pre = {}
local function AddPre(qid, p)
    if not qid or not p or qid == p then return end
    pre[qid] = pre[qid] or {}
    for _, x in ipairs(pre[qid]) do if x == p then return end end
    if #pre[qid] < 8 then table.insert(pre[qid], p) end
end
for qid, s in pairs(S.q) do for p in (Fields(s, 6)[6] or ""):gmatch("%d+") do AddPre(qid, tonumber(p)) end end
for qid, q in pairs(fq) do for _, p in ipairs(q.pre or {}) do AddPre(qid, tonumber(p)) end end
local questieLinks = 0
for qid, e in pairs(QC) do
    for _, p in ipairs(e.ps or {}) do if not (pre[qid]) or #pre[qid] == 0 then AddPre(qid, p); questieLinks = questieLinks + 1 end end
    for _, p in ipairs(e.pg or {}) do if not (pre[qid]) or #pre[qid] == 0 then AddPre(qid, p); questieLinks = questieLinks + 1 end end
end

-- Alle Vorquests einer Quest (rekursiv, hoechstens 30)
local function Chain(qid)
    local out, seen = {}, {}
    local function Walk(id, depth)
        if depth > 30 or seen[id] then return end
        seen[id] = true
        for _, p in ipairs(pre[id] or {}) do Walk(p, depth + 1); if not out[p] then out[#out + 1] = p; out[p] = true end end
    end
    Walk(qid, 0)
    local list = {}
    for _, p in ipairs(out) do list[#list + 1] = p end
    return list
end

------------------------------------------------------------------------
-- Ausgabe
------------------------------------------------------------------------
local o = {}
local function W(s) o[#o + 1] = s end
W("-- Freewood-Codex: Startdaten fuer den Reiter \"Handbuch\" (automatisch erzeugt mit tools/build_comp.lua, nicht von Hand aendern)")
W("-- Berufe: AtlasLoot Classic (Forever), GPL-2.0-or-later, https://github.com/Hoizame/AtlasLootClassic (Rezepte, Material, Skill).")
W("-- Instanz-Quests: im Spiel gelernt, eigene Daten (Freewood-ForeverData), pfQuest (MIT) und die Zone aus QuestieDB (Forever, GPLv3-Bedingungen des Questie-Teams); Ketten zusaetzlich: Vorquest-Zusammenhang aus QuestieDB.")
W("local ADDON, NS = ...")
W("NS.CompData = {")
W(string.format("rev = %d,", os.time()))
W("inst = {")
for _, e in ipairs(INST) do
    local ids = {}
    for _, id in ipairs(e[7]) do ids[#ids + 1] = tostring(id) end
    W(string.format("{ %q, %q, %q, %q, %d, %d, { %s } },", e[1], e[2], e[3], e[4], e[5], e[6], table.concat(ids, ", ")))
end
W("},")
-- Quests je Instanz
local per, count = {}, 0
for qid, key in pairs(assign) do per[key] = per[key] or {}; table.insert(per[key], qid); count = count + 1 end
W("iq = {")
for _, e in ipairs(INST) do
    local list = per[e[1]] or {}
    table.sort(list)
    local s = {}
    for _, q in ipairs(list) do s[#s + 1] = tostring(q) end
    W(string.format("%s = { %s },", e[1], table.concat(s, ",")))
end
W("},")
-- Ketten fuer alle zugeordneten Quests (und die Vorquests der Raid-Zugaenge, siehe CodexCompSteps.lua)
local need = {}
for qid in pairs(assign) do need[qid] = true end
for _, t in ipairs({ 7848, 6502, 6602, 7761, 9121, 9122, 9123, 8742, 8743, 4743, 3802, 5505, 5511 }) do need[t] = true end
local chains = {}
for qid in pairs(need) do
    local c = Chain(qid)
    if #c > 0 then chains[#chains + 1] = { qid, c } end
end
table.sort(chains, function(a, b) return a[1] < b[1] end)
W("pre = {")
for _, c in ipairs(chains) do
    local ps = {}
    for _, p in ipairs(pre[c[1]] or {}) do ps[#ps + 1] = tostring(p) end
    W(string.format("[%d] = { %s },", c[1], table.concat(ps, ",")))
    for _, p in ipairs(c[2]) do
        if not need[p] and pre[p] then
            need[p] = true
            local pp = {}
            for _, x in ipairs(pre[p]) do pp[#pp + 1] = tostring(x) end
            W(string.format("[%d] = { %s },", p, table.concat(pp, ",")))
        end
    end
end
W("},")
-- Berufe: [spellID] = "item|beruf|s1|s2|s3|r:c,r:c|forever"
local PROF = { [1] = "Erste Hilfe", [2] = "Schmiedekunst", [3] = "Lederverarbeitung", [4] = "Alchimie", [5] = "Kräuterkunde",
    [6] = "Kochkunst", [7] = "Bergbau", [8] = "Schneiderei", [9] = "Ingenieurskunst", [10] = "Verzauberkunst", [11] = "Angeln",
    [12] = "Kürschnerei", [13] = "Gifte" }
local spells = {}
for sp in pairs(AL_PROF) do spells[#spells + 1] = sp end
table.sort(spells)
W("prof = {")
local profN = {}
for _, sp in ipairs(spells) do
    local p = AL_PROF[sp]
    local rg = {}
    for _, r in ipairs(p[6]) do rg[#rg + 1] = r[1] .. ":" .. r[2] end
    W(string.format("[%d] = %q,", sp, string.format("%d|%d|%d|%d|%d|%s|%s", p[1], p[2], p[3], p[4], p[5], table.concat(rg, ","), p[7] and "1" or "")))
    profN[p[2]] = (profN[p[2]] or 0) + 1
end
W("},")
-- Rezept-Items: [itemID] = spellID (lehrt das Rezept)
local ritems = {}
for it, r in pairs(AL_RECIPE) do ritems[#ritems + 1] = it end
table.sort(ritems)
W("ritem = {")
for _, it in ipairs(ritems) do W(string.format("[%d] = %d,", it, AL_RECIPE[it][3])) end
W("},")
W("profName = {")
for id, n in pairs(PROF) do W(string.format("[%d] = %q,", id, n)) end
W("},")
W("}")
local f = assert(io.open(OUT, "w"))
f:write(table.concat(o, "\n"), "\n")
f:close()

-- Bericht
local r = {}
r[#r + 1] = string.format("Zugeordnete Quests: %d (Ketten-Eintraege: %d, Zusammenhaenge aus QuestieDB: %d, ueber QuestieDB-Zone: %d)", count, #chains, questieLinks, questieAssigned)
local src = {}
for _, w in pairs(why) do src[w] = (src[w] or 0) + 1 end
for w, n in pairs(src) do r[#r + 1] = "  " .. w .. ": " .. n end
for _, e in ipairs(INST) do r[#r + 1] = string.format("  %-7s %3d  %s", e[1], #(per[e[1]] or {}), e[2]) end
r[#r + 1] = string.format("Rezepte: %d, Rezept-Items: %d", #spells, #ritems)
for id, n in pairs(profN) do r[#r + 1] = string.format("  %-18s %d", PROF[id] or tostring(id), n) end
local rf = assert(io.open(REP, "w"))
rf:write(table.concat(r, "\n"), "\n")
rf:close()
print(table.concat(r, "\n"))
