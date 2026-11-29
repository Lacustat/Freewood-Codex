-- sv2forever.lua: baut aus einer SavedVariables-Datei (Freewood-Core.lua) das Startdaten-Addon Freewood-ForeverData.
--
--   texlua tools/sv2forever.lua <Freewood-Core.lua> [Basisordner]
--
-- Der Basisordner (Standard: Ordner ueber tools/) enthaelt die Addon-Ordner Freewood-Core, Freewood-Codex,
-- Freewood-CodexData und Freewood-ForeverData. Es laeuft der echte Codex-Code in einer simulierten Umgebung
-- (tools/wowstub.lua): die Datensaetze gehen durch dieselbe Pruefung (Share.Sanitize) wie beim Teilen. Persoenliches
-- (Abgabe-Zaehler, Zeitstempel, Rechte, Einstellungen, Favoriten) landet nicht in den Startdaten.
-- Aus der Classic-Vorlage kommen Vorquests, Mindeststufe, Volks- und Klassenmaske in die Quest-Datensaetze.

local SV = arg[1]
if not SV then
    print("Aufruf: texlua tools/sv2forever.lua <Freewood-Core.lua> [Basisordner]")
    os.exit(1)
end
local script = arg[0] or "tools/sv2forever.lua"
local BASE = arg[2] or (script:match("^(.*)/tools/[^/]*$") or ".")
FW_BASE = BASE
local OUT = BASE .. "/Freewood-ForeverData/"
local REV = os.time()
local VERSION = os.date("%Y.%m.%d")

local H = dofile(BASE .. "/tools/wowstub.lua")

------------------------------------------------------------------------
-- Umgebung
------------------------------------------------------------------------
local FW, fire = H.boot()
date = os.date
GetTime = function() return 1000 end
UnitLevel = function() return 1 end
UnitExists = function() return false end
UnitGUID = function() return nil end
UnitName = function() return "Tester" end
GetItemInfo = function() return nil end
C_Map.GetMapInfo = function(m) return { name = "Gebiet" .. m } end
C_QuestLog = { GetQuestObjectives = function() return {} end, GetLogIndexForQuestID = function() return nil end,
    GetInfo = function() return nil end, GetNumQuestLogEntries = function() return 0 end, IsQuestFlaggedCompleted = function() return false end }
hooksecurefunc = function() end
GetNormalizedRealmName = function() return "Everlook" end
UnitFullName = function() return "Tester", "Everlook" end
fire("ADDON_LOADED", "Freewood-Core")

local NS = {}
local files = {}
for line in io.lines(BASE .. "/Freewood-Codex/Freewood-Codex.toc") do
    local f = line:match("^([%w_]+%.lua)%s*$")
    if f then files[#files + 1] = f end
end
local skipUI = { ["CodexUI.lua"] = 1, ["CodexMap.lua"] = 1, ["CodexHints.lua"] = 1, ["CodexFavUI.lua"] = 1,
    ["CodexNameUI.lua"] = 1, ["CodexShareUI.lua"] = 1, ["CodexPathMap.lua"] = 1, ["CodexSync.lua"] = 1 }
for _, rel in ipairs(files) do
    if not skipUI[rel] then
        local chunk, err = loadfile(BASE .. "/Freewood-Codex/" .. rel)
        assert(chunk, err)
        assert(pcall(chunk, "Freewood-Codex", NS))
    end
end
local Codex = NS.Codex
fire("PLAYER_LOGIN")
H.flush()

-- Classic-Vorlage (fuer Vorquests, Mindeststufe, Volk, Klasse)
local Seed = Codex.Seed
LoadAddOn = function(name)
    if name ~= "Freewood-CodexData" then return end
    for _, f in ipairs({ "Seed", "Quests", "QuestNames", "Units", "UnitsNames", "Objects", "ObjectsNames", "Items", "ItemNames", "Meta", "Ready" }) do
        dofile(BASE .. "/Freewood-CodexData/" .. f .. ".lua")
    end
end
Seed.Reset()
assert(Seed.Load(), "Classic-Vorlage (Freewood-CodexData) nicht ladbar")

------------------------------------------------------------------------
-- SavedVariables einlesen
------------------------------------------------------------------------
FreewoodDB = nil
assert(loadfile(SV))()
local real = FreewoodDB and FreewoodDB.modules and FreewoodDB.modules.Codex
assert(real, "keine Codex-Daten in " .. SV)
local db = Codex.db
local PERSONAL = { settings = 1, trust = 1, sync = 1, fav = 1, qtimer = 1, remote = 1 }
for k, v in pairs(real) do
    if type(v) == "table" and not PERSONAL[k] then db[k] = v end
end
db.remote = real.remote or {}
db.settings = db.settings or {}
db.settings.noSeed = nil
Codex.Trust.CanEdit = function() return true end   -- Namen und Markierungen mitnehmen
Codex.Share.InvalidateScan()

local Share = Codex.Share
local view = Share.View()
local list, count = {}, { u = 0, o = 0, q = 0, p = 0, z = 0, g = 0, h = 0, x = 0, t = 0, i = 0 }

local function Add(rec)
    if rec then
        list[#list + 1] = rec
        count[rec.y] = (count[rec.y] or 0) + 1
    end
end

-- Kreaturen, Objekte, Quests (eigene und empfangene Daten zusammengerechnet)
for letter, field in pairs({ u = "units", o = "objects", q = "quests" }) do
    for id, e in pairs(view[field]) do
        if type(id) == "number" and Share.IsShareable(letter, e) then
            local raw = e
            if letter ~= "q" then
                local nm = {}
                for _, bucket in ipairs({ e, e.alt or {} }) do
                    for itemID in pairs(bucket.d or {}) do
                        local name = db.names[itemID]
                        if name then nm[itemID] = name end
                    end
                end
                raw = setmetatable({ nm = nm }, { __index = e })
            end
            local rec = Share.Sanitize(letter .. id, raw, REV)
            if rec then
                if letter == "q" then
                    local sq = Seed.Ready() and Seed.Quest(id) or nil
                    if sq then
                        local pre = {}
                        for _, p in ipairs(sq.pre or {}) do
                            if p ~= id and #pre < 8 then pre[#pre + 1] = p end
                        end
                        if #pre > 0 then
                            -- gelernte und Vorlagen-Vorquests vereinen
                            local have = {}
                            for _, p in ipairs(rec.pre or {}) do have[p] = true end
                            rec.pre = rec.pre or {}
                            for _, p in ipairs(pre) do
                                if not have[p] and #rec.pre < 8 then rec.pre[#rec.pre + 1] = p end
                            end
                        end
                        if sq.min and sq.min > 0 then rec.mn = rec.mn or sq.min end
                        if sq.race and sq.race > 0 then rec.rc = rec.rc or sq.race end
                        if sq.class and sq.class > 0 then rec.cl = rec.cl or sq.class end
                    end
                end
                Add(rec)
            end
        end
    end
end

-- Wegenetz, Gebietsverbindungen
for _, e in ipairs(Share.Scan(true)) do
    local letter = e.key:sub(1, 1)
    if letter == "p" or letter == "z" then
        local rec = Share.OwnRecord(e.key)
        if rec then Add(rec) end
    end
end

-- Verkehrsverbindungen und Ortspunkte (eigene und empfangene)
local have = {}
for _, tbl in ipairs({ { "g", db.transport or {} }, { "h", db.spots or {} } }) do
    for id, r in pairs(tbl[2]) do
        if type(id) == "number" and type(r) == "table" and r.upd and not r.del then
            local rec = Share.Sanitize(tbl[1] .. id, r, REV)
            if rec then Add(rec) have[tbl[1] .. id] = true end
        end
    end
end
for _, s in pairs(db.remote) do
    for key, r in pairs(s.rec or {}) do
        if (r.y == "g" or r.y == "h") and not have[key] and not r.del then
            local rec = Share.Sanitize(key, r, REV)
            if rec then Add(rec) have[key] = true end
        end
    end
end

-- Erfahrung und Kampfdauer
Add(Share.Sanitize("x0", { xp = view.xp }, REV))
Add(Share.Sanitize("t0", { tk = view.ttk }, REV))


-- Zusammenfuehren: bisherige Startdaten behalten, was die neuen nicht enthalten
local OLD_DIR = "/home/claude/freewood-forever-foreverdata/"
local oldDB
do
    local saveF = FreewoodForeverData
    FreewoodForeverData = nil
    dofile(OLD_DIR .. "Data.lua")
    for i = 1, 40 do
        local f = io.open(OLD_DIR .. "Data" .. i .. ".lua")
        if f then f:close() dofile(OLD_DIR .. "Data" .. i .. ".lua") end
    end
    dofile(OLD_DIR .. "Extra.lua")
    oldDB = FreewoodForeverData
    FreewoodForeverData = saveF
end
do
    local have = {}
    for _, r in ipairs(list) do have[r.y .. r.id] = true end
    local kept = 0
    for _, r in ipairs(oldDB.list) do
        if not have[r.y .. r.id] then Add(r) kept = kept + 1 end
    end
    print("aus den bisherigen Startdaten behalten: " .. kept)
end

table.sort(list, function(a, b)
    if a.y ~= b.y then return a.y < b.y end
    return a.id < b.id
end)

------------------------------------------------------------------------
-- Ausgabe
------------------------------------------------------------------------
local function Ser(v)
    local t = type(v)
    if t == "table" then
        local keys, isArr = {}, true
        local n = 0
        for k in pairs(v) do
            n = n + 1
            keys[#keys + 1] = k
            if type(k) ~= "number" or k ~= math.floor(k) or k < 1 then isArr = false end
        end
        if isArr and n ~= #v then isArr = false end
        table.sort(keys, function(a, b)
            if type(a) == type(b) then return a < b end
            return type(a) == "number"
        end)
        local parts = {}
        if isArr then
            for i = 1, #v do parts[i] = Ser(v[i]) end
        else
            for _, k in ipairs(keys) do
                local ks
                if type(k) == "string" and k:match("^[%a_][%w_]*$") then ks = k else ks = "[" .. Ser(k) .. "]" end
                parts[#parts + 1] = ks .. "=" .. Ser(v[k])
            end
        end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif t == "string" then
        return (string.format("%q", v):gsub("\\\n", "\\n"))
    elseif t == "number" then
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
        return string.format("%.14g", v)
    end
    return tostring(v)
end

os.execute('mkdir -p "' .. OUT .. '"')
local function Write(name, text)
    local f = assert(io.open(OUT .. name, "wb"))
    f:write(text)
    f:close()
end

-- alte Teile loeschen
for i = 1, 400 do os.remove(OUT .. "Data" .. i .. ".lua") end

local parts, buf, size = {}, {}, 0
local function Flush()
    if #buf == 0 then return end
    parts[#parts + 1] = "local L = FreewoodForeverData.list\n" .. table.concat(buf, "\n") .. "\n"
    buf, size = {}, 0
end
for _, rec in ipairs(list) do
    local line = "L[#L+1]=" .. Ser(rec)
    buf[#buf + 1] = line
    size = size + #line
    if size > 180000 then Flush() end
end
Flush()
local toc = {}
for i, text in ipairs(parts) do
    Write("Data" .. i .. ".lua", "-- erzeugt von tools/sv2forever.lua\n" .. text)
    toc[#toc + 1] = "Data" .. i .. ".lua"
end

-- Zusatztabellen
local extra = {}
for _, name in ipairs({ "iq", "istats", "disp", "vfac", "wrq", "names", "recipes" }) do
    if type(db[name]) == "table" then extra[name] = db[name] end
end
-- Quest -> Instanz (gelernt im Handbuch, Codex 0.58.0) und vom Spiel gelernte Instanznamen: nur Zahlen bzw. kurze Namen
do
    local qi, n = {}, 0
    for qid, insts in pairs(type(db.qinst) == "table" and db.qinst or {}) do
        if type(qid) == "number" and qid >= 1 and qid < 1e7 and type(insts) == "table" then
            for inst, cnt in pairs(insts) do
                if type(inst) == "number" and inst >= 1 and inst < 1e6 and type(cnt) == "number" and cnt >= 1 then
                    qi[qid] = qi[qid] or {}
                    qi[qid][inst] = math.min(math.floor(cnt), 99)
                end
            end
            if qi[qid] then n = n + 1 end
        end
    end
    if n > 0 then extra.qinst = qi end
    local nm, k = {}, 0
    for id, name in pairs(type(db.inames) == "table" and db.inames or {}) do
        if type(id) == "number" and id >= 1 and id < 1e6 and type(name) == "string" and #name > 0 and #name <= 60 and not name:find("[|%c]") then
            nm[id] = name
            k = k + 1
        end
    end
    if k > 0 then extra.inames = nm end
    print(string.format("Handbuch: %d Quests mit gelernter Instanz, %d Instanznamen", n, k))
end
-- Quest-Katalog (Titel und Stufe je Quest-ID, aus /fwquestkatalog)
do
    local cq, n = {}, 0
    for id, v in pairs(type(db.cat) == "table" and db.cat.q or {}) do
        if type(id) == "number" and id >= 1 and id < 1e9 and type(v) == "string" and #v <= 120 and v:match("^%d+|.+$") then
            cq[id] = v
            n = n + 1
        end
    end
    -- Items ("Qualitaet|Stufe|Mindeststufe|Preis|Name") und NPCs (Name)
    local ci, ni, cn, nn = {}, 0, {}, 0
    for id, v in pairs(type(db.cat) == "table" and type(db.cat.i) == "table" and db.cat.i or {}) do
        if type(id) == "number" and id >= 1 and id < 1e9 and type(v) == "string" and #v <= 160 and v:match("^%d+|%d+|%d+|%d+|.+$") then
            ci[id] = v
            ni = ni + 1
        end
    end
    for id, v in pairs(type(db.cat) == "table" and type(db.cat.n) == "table" and db.cat.n or {}) do
        if type(id) == "number" and id >= 1 and id < 1e9 and type(v) == "string" and #v <= 100 and #v > 0 then
            cn[id] = v
            nn = nn + 1
        end
    end
    if n > 0 or ni > 0 or nn > 0 then
        extra.cat = { loc = type(db.cat.loc) == "string" and db.cat.loc:sub(1, 8) or nil, q = cq, i = ni > 0 and ci or nil, n = nn > 0 and cn or nil }
    end
    print(string.format("Katalog: %d Quest-Titel, %d Items, %d NPCs", n, ni, nn))
end

local function Union(dst, src)
    for k, v in pairs(src or {}) do
        if dst[k] == nil then dst[k] = v
        elseif type(dst[k]) == "table" and type(v) == "table" then Union(dst[k], v) end
    end
end
Union(extra, oldDB.extra)
Write("Extra.lua", "-- erzeugt von tools/sv2forever.lua\nFreewoodForeverData.extra = " .. Ser(extra) .. "\n")

local counts = {}
for k, n in pairs(count) do if n > 0 then counts[#counts + 1] = k .. "=" .. n end end
table.sort(counts)
Write("Data.lua", string.format('-- Freewood-ForeverData: Startdaten fuer den Freewood-Codex (erzeugt von tools/sv2forever.lua).\n' ..
    '-- Enthaelt nur Weltwissen (Quests, Kreaturen, Objekte, Beute, Wegenetz, Verkehr, Ortspunkte), nichts Persoenliches.\n' ..
    'FreewoodForeverData = { version = %q, rev = %d, ready = false, list = {}, extra = {}, counts = %q }\n', VERSION, REV, table.concat(counts, " ")))
Write("Ready.lua", "FreewoodForeverData.ready = true\n")

-- TOC
local lines = {}
for line in io.lines(OUT .. "Freewood-ForeverData.toc") do
    if not line:match("%.lua%s*$") then lines[#lines + 1] = line end
end
while lines[#lines] == "" do lines[#lines] = nil end
lines[#lines + 1] = ""
lines[#lines + 1] = "Data.lua"
lines[#lines + 1] = "Extra.lua"
for _, f in ipairs(toc) do lines[#lines + 1] = f end
lines[#lines + 1] = "Ready.lua"
Write("Freewood-ForeverData.toc", table.concat(lines, "\n") .. "\n")

print(string.format("Startdaten: %d Datensaetze (%s), %d Dateien", #list, table.concat(counts, " "), #toc))
