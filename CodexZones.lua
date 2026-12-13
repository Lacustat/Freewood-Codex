-- Freewood-Codex: Gebiete mit Stufenspanne, berechnet aus den gesammelten Kreaturen.
--
-- Jede Kreatur zaehlt mit ihren Sichtungen (Zellen) in den Karten, in denen sie gesehen wurde, Instanzen mit ihrer
-- Instanz-ID (negative Zone). Pro Gebiet:
--   lo, hi  typische Spanne: alle Stufen, die mindestens 5 % des Gewichts normaler Kreaturen haben
--   avg     gewichteter Durchschnitt innerhalb der Spanne
--   out     Ausreisser: normale Kreaturen ausserhalb der Spanne
--   special Elite / Selten / Boss usw. (fliessen nicht in die Spanne ein)
--   few     zu wenig Daten (weniger als MIN_UNITS normale Kreaturen): Spanne nur grob
--   manual  Spanne von Berechtigten von Hand gesetzt (db.ied, siehe Codex.ZoneEdID)
-- Wird mit den geteilten Kreaturdaten berechnet, daher sehen alle dasselbe.

local ADDON, NS = ...

local FW = _G.Freewood
if not FW or not FW:RequireAPI(1, ADDON) then
    return
end

local Codex = NS and NS.Codex
if not Codex then
    return
end

local Zones = {}
Codex.Zones = Zones

local GRID = Codex.GRID or 200
local MIN_UNITS = 3          -- weniger normale Kreaturen: "zu wenig Daten"
local LEVEL_SHARE = 0.05     -- Mindestanteil einer Stufe am Gewicht, damit sie zur typischen Spanne gehoert
local WEIGHT_CAP = 30        -- eine haeufig gesehene Kreatur zaehlt hoechstens so viel
local MAP_SHARE = 0.10       -- Karte zaehlt fuer eine Kreatur erst ab diesem Anteil ihrer Sichtungen
local CACHE_SECS = 5

local cache, cacheAt, dirty = nil, 0, true

function Zones.Invalidate()
    dirty = true
    if Zones.DungeonsDirty then Zones.DungeonsDirty() end
end

FW:On("CODEX_CHANGED", function() dirty = true end, Zones)

local function Now()
    return GetTime and GetTime() or 0
end

-- Gewichte einer Kreatur je Gebiet: { [zoneKey] = Gewicht }
local function Spread(u)
    local out = {}
    if type(u.ez) == "table" and #u.ez > 0 then
        local each = 1 / #u.ez
        local total = 0
        for _, n in pairs(u.cells or {}) do total = total + n end
        total = math.max(1, total)
        for _, m in ipairs(u.ez) do out[m] = total * each end
        return out
    end
    if type(u.iz) == "table" and next(u.iz) and u.dg ~= false then
        for id, n in pairs(u.iz) do out[-id] = n end
        return out
    end
    local per, total = {}, 0
    for key, n in pairs(u.cells or {}) do
        local m = math.floor(key / (GRID * GRID))
        per[m] = (per[m] or 0) + n
        total = total + n
    end
    for m, n in pairs(per) do
        if total > 0 and n / total >= MAP_SHARE then out[m] = n end
    end
    return out
end

local function ManualRange(ied, key)
    local rec = ied and ied[Codex.ZoneEdID(key)]
    if not rec then return nil end
    local l1 = rec.l1 or (rec.ed and rec.ed.l1)
    local l2 = rec.l2 or (rec.ed and rec.ed.l2)
    if l1 then return l1, l2 or l1 end
    return nil
end

local function Compute()
    local V = Codex.V()
    local zones = {}
    local function Zone(key)
        local z = zones[key]
        if not z then
            z = { id = key, normal = {}, special = {}, out = {} }
            zones[key] = z
        end
        return z
    end
    for id, u in pairs(V.units or {}) do
        if u.l1 and u.bad ~= true then
            local special = u.c ~= nil and u.c ~= false
            local l2 = u.l2 or u.l1
            for key, n in pairs(Spread(u)) do
                local w = math.max(1, math.min(WEIGHT_CAP, n))
                local entry = { id = id, l1 = u.l1, l2 = l2, w = w, c = special and u.c or nil, mid = (u.l1 + l2) / 2 }
                local z = Zone(key)
                if special then
                    z.special[#z.special + 1] = entry
                else
                    z.normal[#z.normal + 1] = entry
                end
            end
        end
    end
    for key, z in pairs(zones) do
        local byLevel, total = {}, 0
        local minL, maxL
        for _, e in ipairs(z.normal) do
            -- eine Kreatur mit Spanne (Stufe 3-4) zaehlt je zur Haelfte fuer beide Stufen
            local a, b = e.l1, e.l2
            local half = e.w / ((b > a) and 2 or 1)
            byLevel[a] = (byLevel[a] or 0) + half
            if b > a then byLevel[b] = (byLevel[b] or 0) + half end
            total = total + e.w
            minL = minL and math.min(minL, a) or a
            maxL = maxL and math.max(maxL, b) or b
        end
        z.units = #z.normal
        z.few = z.units < MIN_UNITS
        local lo, hi
        if total > 0 then
            for lv, w in pairs(byLevel) do
                if w / total >= LEVEL_SHARE then
                    lo = lo and math.min(lo, lv) or lv
                    hi = hi and math.max(hi, lv) or lv
                end
            end
            lo, hi = lo or minL, hi or maxL
        elseif #z.special > 0 then
            for _, e in ipairs(z.special) do
                minL = minL and math.min(minL, e.l1) or e.l1
                maxL = maxL and math.max(maxL, e.l2) or e.l2
            end
            lo, hi = minL, maxL
            z.few = true
        end
        local ml, mh = ManualRange(V.ied, key)
        if ml then
            lo, hi = ml, mh
            z.manual = true
            z.few = false
        end
        z.lo, z.hi = lo, hi
        local sum, wsum = 0, 0
        for _, e in ipairs(z.normal) do
            if lo and e.mid >= lo and e.mid <= hi then
                sum, wsum = sum + e.mid * e.w, wsum + e.w
            end
        end
        z.avg = wsum > 0 and sum / wsum or ((lo and hi) and (lo + hi) / 2 or nil)
        for _, e in ipairs(z.normal) do
            if lo and (e.l2 < lo or e.l1 > hi) then z.out[#z.out + 1] = e end
        end
        z.dungeon = key < 0
        z.minL, z.maxL = minL, maxL
    end
    -- von Hand gesetzte Spannen auch fuer Gebiete ohne Kreaturdaten
    for edID, rec in pairs(V.ied or {}) do
        local key = Codex.ZoneFromEdID(edID)
        if key and not zones[key] then
            local l1, l2 = ManualRange(V.ied, key)
            if l1 then
                zones[key] = { id = key, normal = {}, special = {}, out = {}, units = 0, lo = l1, hi = l2, avg = (l1 + l2) / 2,
                    manual = true, dungeon = key < 0 }
            end
        end
    end
    return zones
end

-- Alle Gebiete: { [zoneKey] = Daten }. Kurz zwischengespeichert.
function Zones.All()
    local t = Now()
    if not cache or (dirty and t - cacheAt >= CACHE_SECS) or t < cacheAt then
        local ok, res = pcall(Compute)
        cache = ok and res or cache or {}
        cacheAt, dirty = t, false
    end
    return cache
end

-- Sofort neu berechnen (zum Beispiel nach einer Aenderung im Fenster oder in Tests)
function Zones.Refresh()
    dirty = true
    if Zones.DungeonsDirty then Zones.DungeonsDirty() end
    cacheAt = -1e9
    return Zones.All()
end

function Zones.Get(key)
    return Zones.All()[key]
end

-- Eine Kreatur gehoert zu einem Gebiet: Liste fuer die Detailansicht, nach Stufe sortiert
function Zones.Members(key)
    local z = Zones.Get(key)
    if not z then return {} end
    local list = {}
    local outSet = {}
    for _, e in ipairs(z.out) do outSet[e] = true end
    for _, e in ipairs(z.normal) do
        list[#list + 1] = { id = e.id, l1 = e.l1, l2 = e.l2, w = e.w, out = outSet[e] or nil }
    end
    for _, e in ipairs(z.special) do
        list[#list + 1] = { id = e.id, l1 = e.l1, l2 = e.l2, w = e.w, c = e.c }
    end
    table.sort(list, function(a, b)
        if a.l1 ~= b.l1 then return a.l1 < b.l1 end
        if a.l2 ~= b.l2 then return a.l2 < b.l2 end
        return a.id < b.id
    end)
    return list
end

-- Passt die Stufe zum Gebiet? Rueckgabe: "in" (Stufe liegt in der Spanne), "below" (Spanne ist niedriger),
-- "above" (Spanne ist hoeher), nil (keine Daten). tol = Toleranz in Stufen.
function Zones.Compare(key, level, tol)
    local z = Zones.Get(key)
    if not z or not z.lo or z.few and not z.manual then return nil end
    tol = tol or 0
    if level < z.lo - tol then return "above" end
    if level > z.hi + tol then return "below" end
    return "in"
end

-- Gebiete, deren typische Spanne die Stufe enthaelt (mit Toleranz), mit genug Daten
function Zones.ForLevel(level, tol)
    local out = {}
    for key, z in pairs(Zones.All()) do
        if Zones.Compare(key, level, tol) == "in" then out[#out + 1] = z end
    end
    return out
end

------------------------------------------------------------------------
-- Dungeons und Schlachtzuege (0.62.0): Uebersicht fuer den Datenbank-Reiter "Dungeons".
-- Eine Instanz ist ein Eintrag aus dem Handbuch (Codex.Comp, mit Raid-Kennung, Stufen und allen Instanz-IDs)
-- oder eine nur in den Daten gesehene Instanz-ID ("#ID"). Kreaturen und Objekte gehoeren dazu ueber ihre
-- Instanz-Sichtungen (iz) oder von Hand gesetzte Zonen (ez, negative Werte = Instanz).
------------------------------------------------------------------------
-- Schlachtfelder gehoeren nicht in die Liste (Alteractal, Kriegshymnenschlucht, Arathibecken)
Zones.DG_SKIP = { [30] = true, [489] = true, [529] = true }
local CLASS_RANK = { worldboss = 1, rareelite = 2, elite = 3, rare = 4 }
Zones.CLASS_RANK = CLASS_RANK

local dgCache, dgDirty = nil, true
local dgOwner = {}
FW:On("CODEX_CHANGED", function() dgDirty = true end, dgOwner)

-- Instanz-IDs eines Datensatzes: { [instanzID] = Anzahl }
function Zones.InstancesOf(e)
    local out = {}
    if type(e) ~= "table" then return out end
    if type(e.ez) == "table" and #e.ez > 0 then
        for _, m in ipairs(e.ez) do
            if type(m) == "number" and m < 0 then out[-m] = 1 end
        end
        return out
    end
    if type(e.iz) == "table" and e.dg ~= false then
        for id, n in pairs(e.iz) do
            if type(id) == "number" then out[id] = n end
        end
    end
    return out
end

local function BuildDungeons()
    local Comp = Codex.Comp
    local list, byKey, byId = {}, {}, {}
    local function Get(key, rec)
        local d = byKey[key]
        if not d then
            d = { key = key, rec = rec, raid = rec and rec.raid or false, ids = {}, idset = {}, units = {}, objects = {} }
            byKey[key] = d
            list[#list + 1] = d
        end
        return d
    end
    local function AddId(d, iid)
        if not d.idset[iid] then
            d.idset[iid] = true
            d.ids[#d.ids + 1] = iid
            byId[iid] = d
        end
    end
    for _, rec in ipairs(Comp and Comp.instList or {}) do
        local d = Get(rec.key, rec)
        for _, iid in ipairs(rec.ids or {}) do AddId(d, iid) end
    end
    local V = Codex.V()
    for _, kind in ipairs({ "units", "objects" }) do
        for id, e in pairs(V[kind] or {}) do
            if e.bad ~= true then
                for iid, n in pairs(Zones.InstancesOf(e)) do
                    if not Zones.DG_SKIP[iid] then
                        local d = byId[iid]
                        if not d then
                            local rec = Comp and Comp.InstOfId and Comp.InstOfId(iid)
                            d = Get(rec and rec.key or ("#" .. iid), rec)
                            AddId(d, iid)
                        end
                        local t = d[kind]
                        t[#t + 1] = { id = id, n = n }
                    end
                end
            end
        end
    end
    for _, d in ipairs(list) do
        table.sort(d.ids)
        local rec = d.rec
        d.l1, d.l2 = rec and rec.l1, rec and rec.l2
        if not d.l1 then
            -- ohne Handbuch-Angabe: Spanne aus den Gebietsdaten der Instanz-IDs
            for _, iid in ipairs(d.ids) do
                local z = Zones.Get(-iid)
                if z and z.lo then
                    d.l1 = d.l1 and math.min(d.l1, z.lo) or z.lo
                    d.l2 = d.l2 and math.max(d.l2, z.hi) or z.hi
                end
            end
        end
        if rec and Comp.InstLabel then
            d.name = Comp.InstLabel(rec)
        else
            d.name = Codex.InstanceName(d.ids[1])
        end
    end
    return list, byKey
end

-- Alle Instanzen: Liste { key, name, raid, ids, l1, l2, units = {{id, n}}, objects = {{id, n}} }, Zugriff nach Schluessel
function Zones.Dungeons()
    if dgDirty or not dgCache then
        local ok, list, byKey = pcall(BuildDungeons)
        if ok then dgCache = { list = list, byKey = byKey } elseif not dgCache then dgCache = { list = {}, byKey = {} } end
        dgDirty = false
    end
    return dgCache.list, dgCache.byKey
end

function Zones.Dungeon(key)
    local _, byKey = Zones.Dungeons()
    return byKey[key]
end

function Zones.DungeonsDirty() dgDirty = true end

function Zones.DungeonsRefresh()
    dgDirty = true
    return Zones.Dungeons()
end

-- Quests einer Instanz: Handbuch (Startdaten + gelernt), sonst nur gelernte Zuordnung (db.qinst, beste Instanz)
function Zones.DungeonQuests(d)
    local Comp = Codex.Comp
    if d.rec and Comp and Comp.Quests then return Comp.Quests(d.key) end
    local list = {}
    for qid, insts in pairs(Codex.db and Codex.db.qinst or {}) do
        local best, n = nil, 0
        for inst, cnt in pairs(insts) do if cnt > n then best, n = inst, cnt end end
        if best and d.idset[best] then list[#list + 1] = qid end
    end
    table.sort(list)
    return list
end

-- Bosse und Elite zuerst (Weltboss, seltene Elite, Elite, selten), jeweils hoechste Stufe zuerst; dann die uebrigen nach Stufe
function Zones.DungeonUnits(d)
    local V = Codex.V()
    local special, normal = {}, {}
    for _, m in ipairs(d.units) do
        local u = V.units and V.units[m.id]
        if u then
            local c = u.c
            local e = { id = m.id, n = m.n, l1 = u.l1, l2 = u.l2 or u.l1, c = (c ~= nil and c ~= false) and c or nil }
            if e.c then special[#special + 1] = e else normal[#normal + 1] = e end
        end
    end
    table.sort(special, function(a, b)
        local ra, rb = CLASS_RANK[a.c] or 5, CLASS_RANK[b.c] or 5
        if ra ~= rb then return ra < rb end
        if (a.l2 or 0) ~= (b.l2 or 0) then return (a.l2 or 0) > (b.l2 or 0) end
        return a.id < b.id
    end)
    table.sort(normal, function(a, b)
        if (a.l1 or 0) ~= (b.l1 or 0) then return (a.l1 or 0) < (b.l1 or 0) end
        return a.id < b.id
    end)
    return special, normal
end

-- Bemerkenswerte Beute: Items ab Qualitaet minQ (Standard 3 = selten/blau) aus den Kreaturen und Objekten der Instanz,
-- ohne Questgegenstaende. Je Item die beste Quelle (hoechste Chance). Sortiert nach Qualitaet, dann Chance.
function Zones.DungeonLoot(d, minQ, limit)
    minQ, limit = minQ or 3, limit or 15
    local V = Codex.V()
    local best = {}
    local function Scan(kind, members)
        for _, m in ipairs(members) do
            local e = V[kind] and V[kind][m.id]
            if e and type(e.d) == "table" and (e.k or 0) > 0 then
                for itemID, dd in pairs(e.d) do
                    if not dd.qi and (dd.n or 0) > 0 then
                        local q = Codex.QualityOf(itemID)
                        if q and q >= minQ then
                            local ch = dd.n / e.k
                            local cur = best[itemID]
                            if not cur or ch > cur.chance then
                                best[itemID] = { id = itemID, q = q, chance = ch, n = dd.n, k = e.k, src = m.id, kind = kind }
                            end
                        end
                    end
                end
            end
        end
    end
    Scan("units", d.units)
    Scan("objects", d.objects)
    local list = {}
    for _, e in pairs(best) do list[#list + 1] = e end
    table.sort(list, function(a, b)
        if a.q ~= b.q then return a.q > b.q end
        if a.chance ~= b.chance then return a.chance > b.chance end
        return a.id < b.id
    end)
    local total = #list
    while #list > limit do table.remove(list) end
    return list, total
end
