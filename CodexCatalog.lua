-- Freewood-Codex: Quest-Katalog (Titel und Stufe aller Quest-IDs, die der Server kennt)
--
-- Der Server liefert zu jeder Quest-ID auf Anfrage (C_QuestLog.RequestLoadQuestByID) den Titel und die Stufe
-- (GetTitleForQuestID, GetQuestDifficultyLevel), auch fuer Quests, die man nie gesehen hat. Der Katalog fragt die IDs
-- gedrosselt ab und merkt sich nur "ID gibt es" mit Titel und Stufe. Geber, Ort, Ziele und Vorquests liefert er nicht;
-- die lernt der Codex weiter beim Spielen.
--
--   /fwquestkatalog              setzt den Lauf dort fort, wo er aufgehoert hat (Quest-IDs 1 bis 120000)
--   /fwquestkatalog <von> <bis>  nur diesen Bereich
--   /fwquestkatalog stop|status|neu
--   /fwkatalog <q|i|n|s|o|z|a|d> [von bis | stop | status | neu | test <id>]   dasselbe fuer Quests (q), Items (i), NPCs (n),
--     Zauber (s), Objekte (o), Karten/Zonen (z), Teilgebiete (a) und Instanzen (d). Seit 0.60.0 alle Arten bis ID 1 000 000.
-- Instanzen (d, seit 0.60.1): GetRealZoneText(Instanz-ID) = Name zur ID aus GetInstanceInfo (8. Rueckgabe), aus den Spieldaten.
--
-- Karten (z): C_Map.GetMapInfo (Name, Art, uebergeordnete Karte), Teilgebiete (a): C_Map.GetAreaInfo (Name). Beides liegt im
-- Spiel selbst (keine Serveranfrage), darum sehr schnell. Objekte (o): Versuch ueber einen Objekt-Link im Tooltip wie bei
-- NPCs; ob Forever das aufloest, ist ungeprueft (zuerst /fwkatalog test o <id>).
--
-- Zauber: C_Spell.GetSpellInfo (Name, Symbol) und C_Spell.GetSpellSubtext (Rang), ohne Beschreibung. Der Katalog sagt nur,
-- welche Zauber-IDs es gibt; wer sie wirkt, lernt der Codex beim Kaempfen (Codex.Abilities).
--
-- Items: C_Item.RequestLoadItemDataByID, danach GetItemInfo (Qualitaet, Stufe, Mindeststufe, Verkaufspreis, Name).
-- NPCs: es gibt keine Abfrage nur mit ID; der Name kommt aus dem Tooltip eines Kreatur-Links (C_TooltipInfo.GetHyperlink).
--
-- Ablage: db.cat = { loc = Sprache, pos/posi/posn/poss/poso/posz/posa = naechste ID, q = { [id] = "Stufe|Titel" }, i = { [id] = "Qualitaet|Stufe|Mindeststufe|Preis|Name" }, n = { [id] = "Name" }, s = { [id] = "Symbol|Rang|Name" },
--   o = { [id] = "Name" }, z = { [id] = "Art|Uebergeordnet|Name" }, a = { [id] = "Name" } }. Die Startdaten (Freewood-ForeverData)
-- bringen einen fertigen Katalog mit (extra.cat); der eigene geht vor.

local ADDON, NS = ...

local FW = _G.Freewood
local Codex = NS and NS.Codex
if not FW or not Codex then
    return
end

local Cat = { rev = 0 }
Codex.Catalog = Cat
NS.Catalog = Cat

local MAX_ID = 1000000  -- alle Arten (Standard, wenn kein Bereich angegeben ist), seit 0.60.0
local BATCH = 20        -- Anfragen je Schub
local PAUSE = 0.5       -- Sekunden zwischen den Schueben
local HARVEST = 4       -- Sekunden bis zum Einsammeln der Antworten eines Schubs

local function Now() return _G.GetTime and _G.GetTime() or 0 end

local function Store()
    local db = Codex.db
    if not db then return nil end
    db.cat = db.cat or {}
    local c = db.cat
    c.q = c.q or {}
    c.i = c.i or {}
    c.n = c.n or {}
    c.s = c.s or {}
    c.o = c.o or {}
    c.z = c.z or {}
    c.a = c.a or {}
    c.d = c.d or {}
    if not c.loc then c.loc = _G.GetLocale and _G.GetLocale() or nil end
    return c
end

local function Parse(s)
    if type(s) ~= "string" then return nil end
    local lv, t = s:match("^(%d+)|(.+)$")
    if not t then return nil end
    lv = tonumber(lv)
    return t, (lv and lv > 0) and lv or nil
end

-- Mitgelieferter Katalog (Startdaten)
local function Builtin()
    local f = Codex.Forever
    if f and f.Disabled and f.Disabled() then return nil end
    local g = _G.FreewoodForeverData
    local ex = g and g.ready and type(g.extra) == "table" and g.extra.cat
    if type(ex) == "table" and type(ex.q) == "table" then return ex end
    return nil
end

-- Titel, Stufe der Quest aus dem Katalog (eigener zuerst, dann die Startdaten)
function Cat.Get(id)
    if type(id) ~= "number" then return nil end
    local db = Codex.db
    local own = db and db.cat and db.cat.q and db.cat.q[id]
    local t, lv = Parse(own)
    if t then return t, lv end
    local b = Builtin()
    if b then
        t, lv = Parse(b.q[id])
        if t then return t, lv end
    end
    return nil
end

-- Stand des Katalogs (aendert sich mit neuen eigenen Titeln und mit dem Laden oder Abschalten der Startdaten)
function Cat.Rev()
    local b = Builtin()
    return Cat.rev .. ":" .. (b and tostring(b) or "-")
end

-- Alle IDs des Katalogs (eigene und mitgelieferte), sortiert
local idCache, idRev
function Cat.IDs()
    local rev = Cat.Rev()
    if idCache and idRev == rev then return idCache end
    local seen, out = {}, {}
    local db = Codex.db
    for id in pairs(db and db.cat and db.cat.q or {}) do
        if type(id) == "number" then seen[id] = true out[#out + 1] = id end
    end
    local b = Builtin()
    if b then
        for id in pairs(b.q) do
            if type(id) == "number" and not seen[id] then seen[id] = true out[#out + 1] = id end
        end
    end
    table.sort(out)
    idCache, idRev = out, rev
    return out
end

function Cat.Count()
    local db = Codex.db
    local own = 0
    for _ in pairs(db and db.cat and db.cat.q or {}) do own = own + 1 end
    return own, #Cat.IDs()
end

------------------------------------------------------------------------
-- Arten: q = Quests, i = Items, n = NPCs
------------------------------------------------------------------------

local function CleanName(t)
    t = tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "/")
    return t
end

local function ReqQuest(id)
    local QL = _G.C_QuestLog
    pcall(QL.RequestLoadQuestByID, id)
end

local function ReadQuest(id)
    local QL = _G.C_QuestLog
    local ok, t = pcall(QL.GetTitleForQuestID, id)
    if not (ok and type(t) == "string" and t ~= "") then return nil end
    local lv = 0
    if QL.GetQuestDifficultyLevel then
        local ok2, v = pcall(QL.GetQuestDifficultyLevel, id)
        if ok2 and type(v) == "number" and v > 0 and v < 200 then lv = math.floor(v) end
    end
    return lv .. "|" .. CleanName(t)
end

local function ItemInfo(id)
    local CI = _G.C_Item
    local get = (CI and CI.GetItemInfo) or _G.GetItemInfo
    if not get then return nil end
    return get(id)
end

local function ReqItem(id)
    local CI = _G.C_Item
    if CI and CI.RequestLoadItemDataByID then pcall(CI.RequestLoadItemDataByID, id)
    else pcall(ItemInfo, id) end
end

local function ReadItem(id)
    local ok, name, _, quality, ilvl, minLvl, _, _, _, _, _, sell = pcall(ItemInfo, id)
    if not (ok and type(name) == "string" and name ~= "") then return nil end
    local function N(v) return math.floor(tonumber(v) or 0) end
    return string.format("%d|%d|%d|%d|%s", N(quality), N(ilvl), N(minLvl), N(sell), CleanName(name))
end

-- Zauber: C_Spell.GetSpellInfo liefert Name und Symbol, GetSpellSubtext den Rang (beides oft schon ohne Anfrage)
local function ReqSpell(id)
    local CS = _G.C_Spell
    if CS and CS.RequestLoadSpellData then pcall(CS.RequestLoadSpellData, id) end
end

local function ReadSpell(id)
    local CS = _G.C_Spell
    local ok, info = pcall(CS.GetSpellInfo, id)
    if not (ok and type(info) == "table") then return nil end
    local name = info.name
    if type(name) ~= "string" or name == "" then return nil end
    local icon = tonumber(info.iconID or info.originalIconID) or 0
    local rank = ""
    if CS.GetSpellSubtext then
        local ok2, r = pcall(CS.GetSpellSubtext, id)
        if ok2 and type(r) == "string" then rank = CleanName(r) end
    end
    return string.format("%d|%s|%s", math.floor(icon), rank, CleanName(name))
end

-- Zauber aus dem Katalog: Name, Rang, Symbol-ID
function Cat.GetSpell(id)
    local db = Codex.db
    local v = db and db.cat and db.cat.s and db.cat.s[id]
    if type(v) ~= "string" then return nil end
    local icon, rank, name = v:match("^(%d+)|([^|]*)|(.+)$")
    if not name then return nil end
    return name, (rank ~= "" and rank or nil), tonumber(icon)
end

local function UnitLink(id)
    return "unit:Creature-0-0-0-0-" .. id .. "-0000000000"
end

local function NpcData(id)
    local TI = _G.C_TooltipInfo
    if not (TI and TI.GetHyperlink) then return nil end
    local ok, data = pcall(TI.GetHyperlink, UnitLink(id))
    if ok and type(data) == "table" then return data end
    return nil
end

local function ReqNpc(id) NpcData(id) end

-- Stufen-Zeile im Tooltip erkennen ("Stufe 37 Untoter (Elite)", "Level ?? Undead")
local function IsLevelLine(t)
    if type(t) ~= "string" then return false end
    local word = _G.LEVEL
    if type(word) == "string" and word ~= "" and t:find(word, 1, true) then return true end
    return t:find("^Stufe") ~= nil or t:find("^Level") ~= nil
end

-- "Name" oder "Name|Untertitel|Stufe/Art" (seit 0.61.0; Untertitel/Stufe nur, wenn der Tooltip sie liefert)
local function ReadNpc(id)
    local data = NpcData(id)
    local lines = data and data.lines
    local line = lines and lines[1]
    local name = line and line.leftText
    if type(name) ~= "string" or name == "" then return nil end
    name = CleanName(name)
    local sub, info
    for i = 2, math.min(#lines, 5) do
        local t = lines[i] and lines[i].leftText
        if type(t) == "string" and t ~= "" then
            t = CleanName(t)
            if IsLevelLine(t) then info = t break end
            if not sub then sub = t end
        end
    end
    if sub or info then return name .. "|" .. (sub or "") .. "|" .. (info or "") end
    return name
end

-- Objekte (o): wie NPCs, aber mit Objekt-Link (ungeprueft, ob Forever das aufloest)
local function ObjectLink(id)
    return "unit:GameObject-0-0-0-0-" .. id .. "-0000000000"
end

local function ObjData(id)
    local TI = _G.C_TooltipInfo
    if not (TI and TI.GetHyperlink) then return nil end
    local ok, data = pcall(TI.GetHyperlink, ObjectLink(id))
    if ok and type(data) == "table" then return data end
    return nil
end

local function ReqObject(id) ObjData(id) end

local function ReadObject(id)
    local data = ObjData(id)
    local line = data and data.lines and data.lines[1]
    local name = line and line.leftText
    if type(name) ~= "string" or name == "" then return nil end
    return CleanName(name)
end

-- Karten/Zonen (z): C_Map.GetMapInfo -> "Art|Uebergeordnet|Name" (Daten im Spiel, keine Anfrage noetig)
local function ReadMap(id)
    local CM = _G.C_Map
    local ok, info = pcall(CM.GetMapInfo, id)
    if not (ok and type(info) == "table") then return nil end
    local name = info.name
    if type(name) ~= "string" or name == "" then return nil end
    return string.format("%d|%d|%s", math.floor(tonumber(info.mapType) or 0), math.floor(tonumber(info.parentMapID) or 0), CleanName(name))
end

-- Teilgebiete (a): C_Map.GetAreaInfo -> "Name"
local function ReadArea(id)
    local CM = _G.C_Map
    local ok, name = pcall(CM.GetAreaInfo, id)
    if not (ok and type(name) == "string" and name ~= "") then return nil end
    return CleanName(name)
end

-- Instanzen (d): GetRealZoneText(Instanz-ID) -> "Name". Liefert das Spiel fuer unbekannte IDs statt "" einen festen Text
-- (z. B. die aktuelle Zone), wird dieser beim Start gemerkt und nie gespeichert.
local instNoise
local function InstanceText(id)
    local f = _G.GetRealZoneText
    if not f then return nil end
    local ok, name = pcall(f, id)
    if ok and type(name) == "string" and name ~= "" then return name end
    return nil
end

local function ReadInstance(id)
    local name = InstanceText(id)
    if not name or name == instNoise then return nil end
    return CleanName(name)
end

local function NoReq() end

local KINDS = {
    q = { store = "q", pos = "pos", max = MAX_ID, req = ReqQuest, read = ReadQuest, label = "Quests",
        ready = function() local QL = _G.C_QuestLog return QL and QL.RequestLoadQuestByID and QL.GetTitleForQuestID end },
    i = { store = "i", pos = "posi", max = MAX_ID, req = ReqItem, read = ReadItem, label = "Items",
        ready = function() return (_G.C_Item and (_G.C_Item.GetItemInfo or _G.C_Item.RequestLoadItemDataByID)) or _G.GetItemInfo end },
    n = { store = "n", pos = "posn", max = MAX_ID, req = ReqNpc, read = ReadNpc, label = "NPCs",
        ready = function() return _G.C_TooltipInfo and _G.C_TooltipInfo.GetHyperlink end },
    s = { store = "s", pos = "poss", max = MAX_ID, req = ReqSpell, read = ReadSpell, label = "Zauber", batch = 100, harvest = 1.5, pause = 0.25,
        ready = function() local CS = _G.C_Spell return CS and CS.GetSpellInfo end },
    o = { store = "o", pos = "poso", max = MAX_ID, req = ReqObject, read = ReadObject, label = "Objekte",
        ready = function() return _G.C_TooltipInfo and _G.C_TooltipInfo.GetHyperlink end },
    z = { store = "z", pos = "posz", max = MAX_ID, req = NoReq, read = ReadMap, label = "Zonen", batch = 1000, harvest = 0.05, pause = 0.05,
        ready = function() local CM = _G.C_Map return CM and CM.GetMapInfo end },
    a = { store = "a", pos = "posa", max = MAX_ID, req = NoReq, read = ReadArea, label = "Teilgebiete", batch = 1000, harvest = 0.05, pause = 0.05,
        ready = function() local CM = _G.C_Map return CM and CM.GetAreaInfo end },
    d = { store = "d", pos = "posd", max = MAX_ID, req = NoReq, read = ReadInstance, label = "Instanzen", batch = 1000, harvest = 0.05, pause = 0.05,
        ready = function() instNoise = InstanceText(99999999) return _G.GetRealZoneText end },
}
Cat.KINDS = KINDS

-- Item aus dem Katalog: Qualitaet, Stufe, Mindeststufe, Verkaufspreis, Name
function Cat.GetItem(id)
    local function P(s)
        if type(s) ~= "string" then return nil end
        local q, il, ml, sp, nm = s:match("^(%d+)|(%d+)|(%d+)|(%d+)|(.+)$")
        if not nm then return nil end
        return nm, tonumber(q), tonumber(il), tonumber(ml), tonumber(sp)
    end
    local db = Codex.db
    local r = { P(db and db.cat and db.cat.i and db.cat.i[id]) }
    if r[1] then return unpack(r) end
    local b = Builtin()
    return P(b and b.i and b.i[id])
end

-- Objekt-Name, Karte (Name, Art, uebergeordnet) und Teilgebiet aus dem Katalog (0.60.0)
local function Own(kind, id)
    local db = Codex.db
    local v = db and db.cat and db.cat[kind] and db.cat[kind][id]
    if type(v) == "string" then return v end
    local b = Builtin()
    v = b and b[kind] and b[kind][id]
    return type(v) == "string" and v or nil
end

function Cat.GetObject(id) return Own("o", id) end
function Cat.GetArea(id) return Own("a", id) end
function Cat.GetInstance(id) return Own("d", id) end
function Cat.GetMap(id)
    local v = Own("z", id)
    if not v then return nil end
    local mt, parent, name = v:match("^(%d+)|(%d+)|(.+)$")
    if not name then return nil end
    return name, tonumber(mt), tonumber(parent)
end

-- Sprache des eigenen Katalogs ("de" / "en" / nil)
function Cat.Lang()
    local c = Codex.db and Codex.db.cat
    local loc = c and c.loc
    if type(loc) ~= "string" then return nil end
    return loc:sub(1, 2) == "de" and "de" or "en"
end

-- NPC-Name aus dem Katalog
local function NpcRaw(id)
    local db = Codex.db
    local own = db and db.cat and db.cat.n and db.cat.n[id]
    if type(own) == "string" then return own end
    local b = Builtin()
    local v = b and b.n and b.n[id]
    return type(v) == "string" and v or nil
end

function Cat.GetNpc(id)
    local v = NpcRaw(id)
    if not v then return nil end
    return (v:match("^([^|]+)")) or v
end

-- Name, Untertitel, Stufe/Art (die letzten beiden nil, wenn unbekannt)
function Cat.GetNpcInfo(id)
    local v = NpcRaw(id)
    if not v then return nil end
    local name, sub, info = v:match("^([^|]*)|([^|]*)|(.*)$")
    if not name then return v end
    return name, (sub ~= "" and sub or nil), (info ~= "" and info or nil)
end

------------------------------------------------------------------------
-- Lauf
------------------------------------------------------------------------

local function Say(text) FW:Print("Katalog: " .. text) end

local function CountOf(kind)
    local c = Codex.db and Codex.db.cat
    local n = 0
    for _ in pairs(c and c[KINDS[kind].store] or {}) do n = n + 1 end
    return n
end

local function Harvest(job, a, b)
    local K = KINDS[job.kind]
    local c = Store()
    if c then
        local tbl = c[K.store]
        for id = a, b do
            local entry = K.read(id)
            if entry and tbl[id] ~= entry then
                if not tbl[id] then job.found = job.found + 1 end
                tbl[id] = entry
                Cat.rev = Cat.rev + 1
            end
        end
    end
    job.pending = job.pending - 1
    if job.nextID > job.hi and job.pending <= 0 and Cat.job == job then
        Cat.job = nil
        Say(string.format("%s fertig mit %d-%d: %d neue Eintraege, insgesamt %d eigene (%d Sekunden).", K.label, job.lo, job.hi, job.found, CountOf(job.kind), math.floor(Now() - job.t0)))
        FW:Fire("CODEX_CHANGED", "catalog")
    end
end

local function Step(job)
    if Cat.job ~= job then return end
    if job.stop then
        if job.pending <= 0 then Cat.job = nil end
        return
    end
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        C_Timer.After(2, function() Step(job) end)
        return
    end
    local K = KINDS[job.kind]
    local a = job.nextID
    local b = math.min(a + (K.batch or BATCH) - 1, job.hi)
    for id = a, b do K.req(id) end
    job.nextID = b + 1
    job.pending = job.pending + 1
    local c = Store()
    if job.resume and c then c[K.pos] = job.nextID end
    C_Timer.After(K.harvest or HARVEST, function() Harvest(job, a, b) end)
    -- Fortschritt alle 10000 IDs (schnelle Arten wie Zonen: alle 100000)
    local every = (K.batch or BATCH) >= 1000 and 100000 or 10000
    if math.floor(a / every) ~= math.floor(b / every) then
        Say(string.format("%s: ID %d von %d ...", K.label, b, job.hi))
    end
    if job.nextID <= job.hi then
        C_Timer.After(K.pause or PAUSE, function() Step(job) end)
    end
end

-- Rueckgabe: true oder false, Grund ("api", "busy", "range")
function Cat.Start(lo, hi, resume, kind)
    kind = kind or "q"
    local K = KINDS[kind]
    if not K then return false, "kind" end
    if not K.ready() then return false, "api" end
    if Cat.job then return false, "busy" end
    if not Store() then return false, "db" end
    lo = math.max(1, math.floor(tonumber(lo) or 1))
    hi = math.min(K.max, math.floor(tonumber(hi) or K.max))
    if hi < lo then return false, "range" end
    local job = { kind = kind, lo = lo, hi = hi, nextID = lo, found = 0, pending = 0, t0 = Now(), resume = resume }
    Cat.job = job
    Step(job)
    return true, lo, hi
end

function Cat.Stop()
    if Cat.job then Cat.job.stop = true end
end

-- Lauf dort fortsetzen, wo er aufgehoert hat (fuer Befehl und Dev-Knopf). Rueckgabe wie Start; "done", wenn alles durch ist
function Cat.Resume(restart, kind)
    kind = kind or "q"
    local K = KINDS[kind]
    local c = Store()
    if restart and c then c[K.pos] = 1 end
    local pos = c and c[K.pos] or 1
    if pos > K.max then return false, "done" end
    return Cat.Start(pos, K.max, true, kind)
end

-- Stand fuer die Anzeige: laeuft, naechste ID, letzte ID, eigene Eintraege, gesamt (nur Quests mit Startdaten)
function Cat.Progress(kind)
    kind = kind or "q"
    local K = KINDS[kind]
    local c = Codex.db and Codex.db.cat
    local own, all = CountOf(kind), CountOf(kind)
    if kind == "q" then own, all = Cat.Count() end
    local running = Cat.job ~= nil and not Cat.job.stop and Cat.job.kind == kind
    return running, (Cat.job and Cat.job.kind == kind and Cat.job.nextID) or (c and c[K.pos]) or 1, K.max, own, all
end

local function Status(kind)
    local K = KINDS[kind]
    local c = Codex.db and Codex.db.cat
    local pos = c and c[K.pos] or 1
    local own, all = CountOf(kind), nil
    if kind == "q" then own, all = Cat.Count() end
    local line = string.format("%s: %d eigene Eintraege%s. Lauf bis ID %d von %d.", K.label, own, all and (", " .. all .. " im Katalog (mit Startdaten)") or "", math.min(pos, K.max), K.max)
    if Cat.job then line = line .. " Laeuft: " .. KINDS[Cat.job.kind].label .. " (ID " .. Cat.job.nextID .. ")." end
    Say(line)
end

-- Einzelne ID pruefen (zeigt die Rohantwort, speichert nichts)
local function Test(kind, id)
    local K = KINDS[kind]
    if not K.ready() then Say(K.label .. ": diese Abfrage bietet das Spiel nicht an.") return end
    K.req(id)
    C_Timer.After(2, function()
        local entry = K.read(id)
        Say(string.format("%s-Test ID %d: %s", K.label, id, entry or "keine Antwort (unbekannt oder noch nicht geladen)"))
    end)
    Say(string.format("%s-Test ID %d: Antwort in 2 Sekunden ...", K.label, id))
end

local function Handle(kind, msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local K = KINDS[kind]
    if msg == "stop" then
        if Cat.job then Cat.Stop() Say("wird angehalten (der Stand bleibt erhalten).") else Say("es laeuft nichts.") end
        return
    elseif msg == "status" then
        Status(kind)
        return
    end
    local tid = msg:match("^test%s+(%d+)$")
    if tid then Test(kind, tonumber(tid)) return end
    local lo, hi = msg:match("^(%d+)%D+(%d+)$")
    local ok, a, b
    if lo then
        ok, a, b = Cat.Start(tonumber(lo), tonumber(hi), false, kind)
    else
        ok, a, b = Cat.Resume(msg == "neu", kind)
        if a == "done" then
            Say(K.label .. ": bis ID " .. K.max .. " durchgelaufen. Mit neu beginnt ein neuer Lauf von vorn (vorhandene Eintraege bleiben).")
            return
        end
    end
    if ok then
        Say(string.format("%s: Lauf %d-%d gestartet (gedrosselt, ca. %d Anfragen pro Sekunde). Anhalten: stop. Du kannst weiterspielen.",
            K.label, a, b, math.floor((K.batch or BATCH) / (K.pause or PAUSE))))
    elseif a == "busy" then
        Say("es laeuft schon ein Lauf (stop zum Anhalten).")
    elseif a == "api" then
        Say(K.label .. ": diese Abfrage bietet diese Version von Forever nicht an.")
    else
        Say("Bereich nicht moeglich.")
    end
end

SLASH_FREEWOODQUESTCAT1 = "/fwquestkatalog"
SlashCmdList["FREEWOODQUESTCAT"] = function(msg) Handle("q", msg) end

SLASH_FREEWOODCAT1 = "/fwkatalog"
SlashCmdList["FREEWOODCAT"] = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", "")
    -- auch "test <art> <id>" (umgekehrte Reihenfolge, 0.60.2)
    local tk, tid = msg:match("^test%s+(%a)%s+(%d+)$")
    if tk and KINDS[tk] then Handle(tk, "test " .. tid) return end
    local k, rest = msg:match("^(%a)%s*(.*)$")
    if k and KINDS[k] then Handle(k, rest) return end
    Say("benutze /fwkatalog q|i|n|s|o|z|a|d [von bis | stop | status | neu | test <id>]  (q = Quests, i = Items, n = NPCs, s = Zauber, o = Objekte, z = Zonen/Karten, a = Teilgebiete, d = Instanzen)")
end

------------------------------------------------------------------------
-- Einzelabfrage (Knopf "Beim Server abfragen" in der Datenbank) und Hintergrund-Abfrage (seit 0.61.0)
------------------------------------------------------------------------
-- Datenbank-Art -> Katalog-Art
Cat.FROM_KIND = { units = "n", objects = "o", items = "i", quests = "q" }

-- Eine ID beim Server/Spiel abfragen und im Katalog ablegen. cb(entry oder nil, kind, id). Rueckgabe: false, wenn nicht moeglich
function Cat.QueryOne(kind, id, cb)
    kind = Cat.FROM_KIND[kind] or kind
    local K = KINDS[kind]
    id = tonumber(id)
    if not (K and id) or not K.ready() then return false end
    K.req(id)
    C_Timer.After(K.harvest and math.max(K.harvest, 1) or 2, function()
        local entry = K.read(id)
        local c = Store()
        if entry and c then
            local tbl = c[K.store]
            if tbl[id] ~= entry then
                tbl[id] = entry
                Cat.rev = Cat.rev + 1
                FW:Fire("CODEX_CHANGED", "catalog")
            end
        end
        if cb then pcall(cb, entry, kind, id) end
    end)
    return true
end

-- Instanz-ID ohne Namen? (eingebaut, im Spiel gelernt oder im Katalog = bekannt)
function Cat.InstanceKnown(iid)
    if Codex.INSTANCES and Codex.INSTANCES[iid] then return true end
    local db = Codex.db
    if db and db.inames and db.inames[iid] then return true end
    local c = db and db.cat
    return c and c.d and c.d[iid] ~= nil or false
end

-- Instanz-IDs eines Datensatzes (Sichtungen iz, eingetragene Zonen ez mit negativer ID), die noch keinen Namen haben
function Cat.UnknownInstances(ent)
    local out, seen = {}, {}
    if type(ent) ~= "table" then return out end
    local function Add(iid)
        iid = tonumber(iid)
        if iid and iid > 0 and not seen[iid] and not Cat.InstanceKnown(iid) then seen[iid] = true out[#out + 1] = iid end
    end
    if type(ent.iz) == "table" then for iid in pairs(ent.iz) do Add(iid) end end
    if type(ent.ez) == "table" then for _, m in ipairs(ent.ez) do if type(m) == "number" and m < 0 then Add(-m) end end end
    local ed = ent.ed
    if type(ed) == "table" and type(ed.z) == "table" then for _, m in ipairs(ed.z) do if type(m) == "number" and m < 0 then Add(-m) end end end
    table.sort(out)
    return out
end

-- Zonen (Instanz-Namen) eines Eintrags abfragen. cb(gefundene Namen als Liste). Rueckgabe: Anzahl gestellter Anfragen
function Cat.QueryZones(kind, id, cb)
    local V = Codex.V and Codex.V() or Codex.db or {}
    local ent = kind == "units" and V.units and V.units[id] or kind == "objects" and V.objects and V.objects[id] or nil
    local ids = Cat.UnknownInstances(ent)
    if #ids == 0 then if cb then pcall(cb, {}) end return 0 end
    local left, found = #ids, {}
    for _, iid in ipairs(ids) do
        local ok = Cat.QueryOne("d", iid, function(entry)
            if entry then found[#found + 1] = string.format("#%d %s", iid, entry) end
            left = left - 1
            if left == 0 and cb then pcall(cb, found) end
        end)
        if not ok then left = left - 1 end
    end
    if left == 0 and cb then pcall(cb, found) end
    return #ids
end

-- Hintergrund: alle X Sekunden eine ID ohne Namen abfragen (Einstellung, Standard aus)
local Auto = { queue = {}, tried = {}, found = 0, asked = 0, builtAt = -1000, open = {} }
Cat.Auto = Auto
Auto.INTERVALS = { 5, 10, 30, 60, 120 }
Auto.REBUILD = 300          -- Sekunden: Liste der offenen IDs neu aufbauen
Auto.MAX_TRIES = 2          -- je ID und Sitzung
Auto.MAX_QUEUE = 3000

local function Settings()
    local db = Codex.db
    if not db then return {} end
    db.settings = db.settings or {}
    return db.settings
end

function Auto.Enabled() return Settings().autoQuery == true end
function Auto.Interval()
    local v = tonumber(Settings().autoQueryEvery) or 10
    if v < 5 then v = 5 end
    return v
end

local function HasCat(kind, id)
    local c = Codex.db and Codex.db.cat
    return c and c[kind] and c[kind][id] ~= nil
end

-- Offene IDs sammeln: Kreaturen (zuletzt gesehen zuerst), Objekte, Quests, Items ohne Namen
function Auto.Build()
    local V = Codex.V and Codex.V() or Codex.db or {}
    local lists = { d = {}, n = {}, o = {}, q = {}, i = {} }
    local dseen = {}
    for _, tbl in ipairs({ V.units or {}, V.objects or {} }) do
        for _, e in pairs(tbl) do
            for _, iid in ipairs(Cat.UnknownInstances(e)) do
                if not dseen[iid] then dseen[iid] = true lists.d[#lists.d + 1] = iid end
            end
        end
    end
    local units = {}
    for id, u in pairs(V.units or {}) do
        if type(id) == "number" and not (Codex.NameOf and Codex.NameOf(u)) and not HasCat("n", id) then
            units[#units + 1] = { id = id, t = tonumber(u.lt) or 0 }
        end
    end
    table.sort(units, function(a, b) return a.t > b.t end)
    for _, e in ipairs(units) do lists.n[#lists.n + 1] = e.id end
    for id, o in pairs(V.objects or {}) do
        if type(id) == "number" and not (Codex.NameOf and Codex.NameOf(o)) and not HasCat("o", id) then lists.o[#lists.o + 1] = id end
    end
    for id, q in pairs(V.quests or {}) do
        if type(id) == "number" and type(q) == "table" and not (q.t or q.cde or q.cen) and not HasCat("q", id) then lists.q[#lists.q + 1] = id end
    end
    -- Items: aus Beute der Kreaturen und Quest-Belohnungen, ohne Namen im Spiel, im Codex oder im Katalog
    local seen, names, cn = {}, Codex.db and Codex.db.names or {}, Codex.db and Codex.db.cnames or {}
    local Util = FW.Util
    local function Item(id)
        id = tonumber(id)
        if not id or seen[id] or #lists.i >= Auto.MAX_QUEUE then return end
        seen[id] = true
        if names[id] or cn[id] or HasCat("i", id) then return end
        local info = Util and Util.GetItem and Util.GetItem(id)
        if info and info.name then return end
        lists.i[#lists.i + 1] = id
    end
    for _, u in pairs(V.units or {}) do
        if type(u) == "table" and type(u.d) == "table" then for iid in pairs(u.d) do Item(iid) end end
    end
    for _, q in pairs(V.quests or {}) do
        if type(q) == "table" then
            for _, key in ipairs({ "fixed", "choice", "qi" }) do
                local t = q[key]
                if type(t) == "table" then
                    for k, v in pairs(t) do Item(type(v) == "table" and (v.id or v[1]) or (type(k) == "number" and k or v)) end
                end
            end
        end
    end
    -- reihum mischen: n, i, q, o
    local queue, order, idx = {}, { "n", "i", "q", "o" }, { n = 1, i = 1, q = 1, o = 1 }
    -- Instanz-Namen zuerst (wenige, sofort aus den Spieldaten)
    if KINDS.d and KINDS.d.ready() then
        for _, iid in ipairs(lists.d) do
            if (Auto.tried["d" .. iid] or 0) < Auto.MAX_TRIES then queue[#queue + 1] = { k = "d", id = iid } end
        end
    end
    if not (KINDS.o and KINDS.o.ready()) then lists.o = {} end
    local more = true
    while more and #queue < Auto.MAX_QUEUE do
        more = false
        for _, k in ipairs(order) do
            local id = lists[k][idx[k]]
            if id then
                idx[k] = idx[k] + 1
                more = true
                if (Auto.tried[k .. id] or 0) < Auto.MAX_TRIES then queue[#queue + 1] = { k = k, id = id } end
            end
        end
    end
    Auto.queue = queue
    Auto.open = { n = #lists.n, i = #lists.i, q = #lists.q, o = #lists.o, d = #lists.d }
    Auto.builtAt = Now()
    return queue
end

-- Ein Schritt: naechste offene ID abfragen
function Auto.Step()
    if not Auto.Enabled() then return false end
    if _G.InCombatLockdown and _G.InCombatLockdown() then return false end
    if Cat.job then return false end   -- ein Katalog-Lauf hat Vorrang
    if Now() - Auto.builtAt >= Auto.REBUILD or #Auto.queue == 0 and Now() - Auto.builtAt >= 30 then Auto.Build() end
    local e = table.remove(Auto.queue, 1)
    if not e then return false end
    local key = e.k .. e.id
    Auto.tried[key] = (Auto.tried[key] or 0) + 1
    Auto.asked = Auto.asked + 1
    return Cat.QueryOne(e.k, e.id, function(entry)
        if entry then
            Auto.found = Auto.found + 1
            if Auto.open[e.k] and Auto.open[e.k] > 0 then Auto.open[e.k] = Auto.open[e.k] - 1 end
        end
    end)
end

local function Tick()
    pcall(Auto.Step)
    C_Timer.After(Auto.Interval(), Tick)
end
Auto.Tick = Tick

if FW.RegisterEvent then
    FW:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        if Auto.started then return end
        Auto.started = true
        C_Timer.After(20, Tick)
    end)
end

-- Einstellungen: Modul Codex, Bereich Datenbank
local UI = FW.UI
if UI and UI.RegisterSettingsSection then
    UI:RegisterSettingsSection("codex-autoquery", {
        module = "codex",
        category = "database",
        order = 108,
        height = 190,
        build = function(parent)
            local L = FW.L
            local f, stack = UI.CreateSection(parent, L.CODEX_AUTOQ_HEADER)
            if f.AddInfo then f:AddInfo(L.CODEX_AUTOQ_NOTE) end
            stack:Add(UI.CreateCheckbox(f, L.CODEX_AUTOQ_SWITCH,
                function() return Auto.Enabled() end,
                function(v) Settings().autoQuery = v and true or false if v then Auto.builtAt = -1000 end end), { fit = true, gap = 6 })
            stack:Add(UI.CreateLabel(f, L.CODEX_AUTOQ_EVERY, { size = 12 }), { height = 16, gap = 8 })
            local dd = UI.CreateDropdown(f, 200, 22, {
                getOptions = function()
                    local o = {}
                    for _, v in ipairs(Auto.INTERVALS) do o[#o + 1] = { value = v, text = string.format(L.CODEX_AUTOQ_SECS, v) } end
                    return o
                end,
                onChange = function(v) if v then Settings().autoQueryEvery = tonumber(v) end end,
            })
            stack:Add(dd, { height = 26, gap = 2 })
            local state = UI.CreateLabel(f, "", { size = 11, color = "textDim" })
            stack:Add(state, { fit = true, gap = 8 })
            local function Show()
                dd:SetValue(Auto.Interval())
                local o = Auto.open
                state:SetText(string.format(L.CODEX_AUTOQ_STATE, o.n or 0, o.i or 0, o.q or 0, o.o or 0, o.d or 0, Auto.asked, Auto.found))
            end
            f.fwRefresh = Show
            Show()
            return f
        end,
        refresh = function(frame) if frame and frame.fwRefresh then frame.fwRefresh() end end,
    })
end
