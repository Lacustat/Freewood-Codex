-- Freewood-Codex: Dungeon-Vorbereitung und Gruppen-Abgleich (0.63.0)
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Vorbereitung: Die Quests einer Instanz (Codex.Zones.DungeonQuests) werden fuer den aktuellen Charakter eingeteilt:
--   ready   annehmbar (Stufe, Volk, Klasse und Vorquest passen)
--   active  im Questlog
--   level   Mindeststufe fehlt (detail = Stufe)
--   pre     Vorquest fehlt (detail = Liste der fehlenden Vorquests, start = erste Quest der Kette, die jetzt geht)
--   done    erledigt
--   other   nicht fuer diesen Charakter: andere Fraktion, anderes Volk oder andere Klasse (why = "faction"|"race"|"class")
-- Jede Quest traegt fac ("A"/"H"/nil) und classes (Liste der Klassen-IDs oder nil), damit die Oberflaeche sie auseinanderhaelt.
--
-- Gruppen-Abgleich (nur Freewood-Mitspieler): unsichtbare Fluester-Addon-Nachrichten (der auf Forever bestaetigte Weg) an jedes
-- Gruppenmitglied, Praefix FWDung1:
--   R|<schluessel>                         Bitte um den Stand zu dieser Instanz
--   S|<schluessel>|<teil>/<anzahl>|<daten> Stand; daten = r:<ids>;a:<ids>;d:<ids> (IDs Basis 36, mit "." getrennt)
-- Gespeichert wird nur im Speicher (keine Namen in den SavedVariables). Beim Verlassen der Gruppe wird alles geloescht.

local ADDON, NS = ...

local FW = _G.Freewood
local Codex = NS and NS.Codex
if not FW or not Codex then
    return
end

local G = _G
local P = { peers = {}, asked = {}, sent = {}, queue = {} }
Codex.DgPrep = P
NS.DgPrep = P

local PREFIX = "FWDung1"
P.PREFIX = PREFIX
local MAXLEN = 240
local ASK_AGAIN = 30          -- dieselbe Instanz hoechstens alle 30 s erfragen
local SEND_AGAIN = 10         -- eigenen Stand zu einer Instanz hoechstens alle 10 s senden (je Empfaenger)
local SEND_GAP = 0.25         -- Abstand zwischen zwei Nachrichten
local MAX_MEMBERS = 40

local function Secret(v) return G.issecretvalue and G.issecretvalue(v) or false end
local function Now() return G.GetTime and G.GetTime() or 0 end

-- Volk -> Fraktion (Vanilla-IDs; unbekannte Voelker zaehlen fuer keine Seite)
local RACE_FAC = { [1] = "A", [3] = "A", [4] = "A", [7] = "A", [2] = "H", [5] = "H", [6] = "H", [8] = "H" }
P.RACE_FAC = RACE_FAC
local CLASS_TOKEN = { [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE", [5] = "PRIEST", [6] = "DEATHKNIGHT",
    [7] = "SHAMAN", [8] = "MAGE", [9] = "WARLOCK", [10] = "MONK", [11] = "DRUID", [12] = "DEMONHUNTER", [13] = "EVOKER" }
P.CLASS_TOKEN = CLASS_TOKEN

local function HasBit(mask, index)
    return math.floor(mask / 2 ^ (index - 1)) % 2 == 1
end
P.HasBit = HasBit

------------------------------------------------------------------------
-- Masken lesen
------------------------------------------------------------------------
local function Masks(qid)
    local sq = Codex.Seed and Codex.Seed.Ready and Codex.Seed.Ready() and Codex.Seed.Quest(qid) or nil
    local live = Codex.V().quests[qid]
    local race = (sq and tonumber(sq.race)) or (live and tonumber(live.rc)) or 0
    local class = (sq and tonumber(sq.class)) or (live and tonumber(live.cl)) or 0
    return race, class, sq, live
end

-- Fraktion einer Rassenmaske: "A", "H" oder nil (beide oder unbekannt)
function P.FactionOfMask(mask)
    if not mask or mask <= 0 then return nil end
    local a, h = false, false
    for id, f in pairs(RACE_FAC) do
        if HasBit(mask, id) then
            if f == "A" then a = true else h = true end
        end
    end
    if a and not h then return "A" end
    if h and not a then return "H" end
    return nil
end

-- Klassen einer Klassenmaske: Liste der IDs, nil = alle
function P.ClassesOfMask(mask)
    if not mask or mask <= 0 then return nil end
    local out = {}
    for id = 1, 13 do
        if HasBit(mask, id) then out[#out + 1] = id end
    end
    return #out > 0 and out or nil
end

-- Name einer Klasse in der Spielsprache (Ersatz: Locale-Eintrag, dann Kennung)
function P.ClassName(id)
    local CI = G.C_CreatureInfo
    if CI and CI.GetClassInfo then
        local ok, info = pcall(CI.GetClassInfo, id)
        if ok and type(info) == "table" and type(info.className) == "string" and not Secret(info.className) then return info.className end
    end
    if type(G.GetClassInfo) == "function" then
        local ok, name = pcall(G.GetClassInfo, id)
        if ok and type(name) == "string" and not Secret(name) then return name end
    end
    local tok = CLASS_TOKEN[id]
    local loc = tok and G.LOCALIZED_CLASS_NAMES_MALE and G.LOCALIZED_CLASS_NAMES_MALE[tok]
    return loc or (tok and FW.L["CODEX_CLASS_" .. tok]) or tok or ("#" .. tostring(id))
end

-- Klassenfarbe als |cff-Code
function P.ClassColor(token)
    local c = token and G.RAID_CLASS_COLORS and G.RAID_CLASS_COLORS[token]
    if c and c.r then return string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) end
    return "|cffe0e0e0"
end

------------------------------------------------------------------------
-- Eigener Charakter
------------------------------------------------------------------------
function P.Self()
    local ctx = {}
    local lv = G.UnitLevel and G.UnitLevel("player")
    ctx.level = (type(lv) == "number" and not Secret(lv)) and lv or nil
    if Codex.sim and Codex.sim.level then ctx.level = Codex.sim.level end
    if G.UnitRace then
        local _, _, rid = G.UnitRace("player")
        if type(rid) == "number" and not Secret(rid) then ctx.race = rid end
    end
    if G.UnitClass then
        local _, tok, cid = G.UnitClass("player")
        if type(cid) == "number" and not Secret(cid) then ctx.class = cid end
        if type(tok) == "string" and not Secret(tok) then ctx.token = tok end
    end
    local fac = G.UnitFactionGroup and G.UnitFactionGroup("player")
    if fac == "Alliance" then ctx.fac = "A" elseif fac == "Horde" then ctx.fac = "H" end
    if not ctx.fac and ctx.race then ctx.fac = RACE_FAC[ctx.race] end
    return ctx
end

-- Mindeststufe wie in Codex.QuestAvailable (Vorlage, eigene Angabe, Beobachtung)
local function MinLevel(qid, sq, live)
    local min = (sq and sq.min) or (live and live.mn)
    if (not min or min == 0) and live and Codex.Avail and Codex.Avail.InferredMin then
        local own = Codex.db and Codex.db.quests and Codex.db.quests[qid]
        min = Codex.Avail.InferredMin(live, own ~= nil and own.mi ~= nil) or min
    end
    return tonumber(min)
end

local function PreDone(qid)
    local pre = Codex.QuestPre(qid)
    if #pre == 0 then return true, pre end
    for _, p in ipairs(pre) do
        if Codex.QuestStatus(p) == "done" then return true, pre end
    end
    return false, pre
end

-- Erste Quest der Kette, die jetzt fehlt und deren eigene Vorquest erledigt ist (rueckwaerts gesucht, hoechstens 25 Schritte)
function P.ChainStart(qid)
    local seen = {}
    local cur = qid
    for _ = 1, 25 do
        if seen[cur] then return nil end
        seen[cur] = true
        local ok, pre = PreDone(cur)
        if ok then return cur ~= qid and cur or nil end
        local nextq
        for _, p in ipairs(pre) do
            local st = Codex.QuestStatus(p)
            if st == "active" then return p end
            if st ~= "done" and not seen[p] then nextq = p break end
        end
        if not nextq then return nil end
        cur = nextq
    end
    return nil
end

-- Eine Quest einteilen. ctx = P.Self() (oder ein Testersatz)
function P.Classify(qid, ctx)
    ctx = ctx or P.Self()
    local race, class, sq, live = Masks(qid)
    local e = { id = qid, fac = P.FactionOfMask(race), classes = P.ClassesOfMask(class) }
    local st = Codex.QuestStatus(qid)
    if st == "done" then e.state = "done" return e end
    if st == "active" then e.state = "active" return e end
    if e.fac and ctx.fac and e.fac ~= ctx.fac then e.state, e.why = "other", "faction" return e end
    if race > 0 and ctx.race and RACE_FAC[ctx.race] and not HasBit(race, ctx.race) then e.state, e.why = "other", "race" return e end
    if class > 0 and ctx.class and not HasBit(class, ctx.class) then e.state, e.why = "other", "class" return e end
    local min = MinLevel(qid, sq, live)
    if min and min > 0 and ctx.level and ctx.level < min then e.state, e.detail = "level", min return e end
    local ok, pre = PreDone(qid)
    if not ok then
        e.state, e.detail, e.start = "pre", pre, P.ChainStart(qid)
        return e
    end
    e.state = "ready"
    return e
end

P.ORDER = { "ready", "active", "pre", "level", "done", "other" }

-- Alle Quests einer Instanz (Eintrag aus Zones.Dungeons). Rueckgabe: { ready = {...}, active = ..., ..., all = {...} }
function P.ForDungeon(d, ctx)
    ctx = ctx or P.Self()
    local out = { all = {} }
    for _, s in ipairs(P.ORDER) do out[s] = {} end
    local Z = Codex.Zones
    for _, qid in ipairs(Z and Z.DungeonQuests and Z.DungeonQuests(d) or {}) do
        local ok, e = pcall(P.Classify, qid, ctx)
        if ok and e then
            local t = out[e.state]
            t[#t + 1] = e
            out.all[#out.all + 1] = e
        end
    end
    return out
end

-- Questgeber (erste Fundstelle mit Markierung "give"; Ersatz: irgendeine markierte Stelle)
function P.Giver(qid)
    if not Codex.CollectPoints then return nil end
    local ok, pts = pcall(Codex.CollectPoints, { kind = "quests", id = qid })
    if not ok or type(pts) ~= "table" then return nil end
    local any
    for _, p in ipairs(pts) do
        if p.pin and p.tag == "give" then return p end
        if p.pin and not any and p.tag ~= "turn" then any = p end
    end
    return any
end

-- Wegpunkt des Spiels setzen (C_Map.SetUserWaypoint, wie im Quest-Modul). Rueckgabe: true bei Erfolg
function P.SetWaypoint(p)
    local CM, STP = G.C_Map, G.C_SuperTrack
    if not (p and p.m and p.x and p.y and CM and CM.SetUserWaypoint and G.UiMapPoint and G.UiMapPoint.CreateFromCoordinates) then return false end
    if CM.CanSetUserWaypointOnMap then
        local okC, can = pcall(CM.CanSetUserWaypointOnMap, p.m)
        if okC and not can then return false end
    end
    local ok = pcall(function()
        CM.SetUserWaypoint(G.UiMapPoint.CreateFromCoordinates(p.m, p.x, p.y))
        if STP and STP.SetSuperTrackedUserWaypoint then STP.SetSuperTrackedUserWaypoint(true) end
    end)
    return ok
end

------------------------------------------------------------------------
-- Kodierung
------------------------------------------------------------------------
local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function To36(n)
    n = math.floor(n)
    if n <= 0 then return "0" end
    local s = ""
    while n > 0 do
        local r = n % 36
        s = B36:sub(r + 1, r + 1) .. s
        n = math.floor(n / 36)
    end
    return s
end
local function From36(s)
    if type(s) ~= "string" or s == "" or #s > 7 or s:find("[^0-9a-z]") then return nil end
    local n = 0
    for i = 1, #s do n = n * 36 + (B36:find(s:sub(i, i), 1, true) - 1) end
    return n
end
P.To36, P.From36 = To36, From36

-- Eigener Stand zu einer Instanz als Text "r:..;a:..;d:.."
function P.Encode(groups)
    local parts = {}
    for _, k in ipairs({ { "r", "ready" }, { "a", "active" }, { "d", "done" } }) do
        local ids = {}
        for _, e in ipairs(groups[k[2]] or {}) do ids[#ids + 1] = To36(e.id) end
        parts[#parts + 1] = k[1] .. ":" .. table.concat(ids, ".")
    end
    return table.concat(parts, ";")
end

-- In Stuecke packen, jedes hoechstens room Zeichen lang und fuer sich lesbar ("r:..;a:..;d:..")
function P.Pack(groups, room)
    local parts = {}
    local cur, len = { r = {}, a = {}, d = {} }, 8
    local function Flush()
        parts[#parts + 1] = string.format("r:%s;a:%s;d:%s", table.concat(cur.r, "."), table.concat(cur.a, "."), table.concat(cur.d, "."))
        cur, len = { r = {}, a = {}, d = {} }, 8
    end
    for _, k in ipairs({ { "r", "ready" }, { "a", "active" }, { "d", "done" } }) do
        for _, e in ipairs(groups[k[2]] or {}) do
            local t = To36(e.id)
            if len + #t + 1 > room then Flush() end
            local l = cur[k[1]]
            l[#l + 1] = t
            len = len + #t + 1
        end
    end
    Flush()
    return parts
end

-- Rueckgabe: { ready = set, active = set, done = set } oder nil
function P.Decode(text)
    if type(text) ~= "string" or #text > 4000 then return nil end
    local out = { ready = {}, active = {}, done = {} }
    local map = { r = "ready", a = "active", d = "done" }
    local n = 0
    for k, list in text:gmatch("([rad]):([0-9a-z%.]*)") do
        for s in list:gmatch("[0-9a-z]+") do
            local id = From36(s)
            if id and id > 0 then
                out[map[k]][id] = true
                n = n + 1
                if n > 400 then return out end
            end
        end
    end
    return out
end

-- Schluessel einer Instanz pruefen ("DAL", "#2959")
local function ValidKey(key)
    return type(key) == "string" and #key <= 16 and key:find("^#?[%w_]+$") ~= nil
end
P.ValidKey = ValidKey

------------------------------------------------------------------------
-- Gruppe
------------------------------------------------------------------------
-- Name ohne Realm, ohne Leerzeichen, klein (Forever: Vor- und Nachname)
function P.Core(s)
    if type(s) ~= "string" or Secret(s) then return "" end
    s = s:gsub("\194\160", " "):match("^([^%-]*)") or s
    return (s:gsub("%s", ""):lower())
end

local function SelfCore()
    local W = FW.Whisper
    local n = W and W.SelfName and W.SelfName() or (G.UnitName and G.UnitName("player"))
    return P.Core(n)
end

-- Gruppenmitglieder ausser uns: { { unit, name (voll), core, token } }
function P.Members()
    local out = {}
    local raid = G.IsInRaid and G.IsInRaid()
    local n = G.GetNumGroupMembers and G.GetNumGroupMembers() or 0
    if type(n) ~= "number" or Secret(n) or n <= 1 then return out end
    local me = SelfCore()
    local units = {}
    if raid then
        for i = 1, math.min(n, MAX_MEMBERS) do units[#units + 1] = "raid" .. i end
    else
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    for _, u in ipairs(units) do
        local exists = G.UnitExists and G.UnitExists(u)
        if exists and not Secret(exists) then
            local name = G.GetUnitName and G.GetUnitName(u, true)
            if type(name) == "string" and not Secret(name) and name ~= "" and name ~= (G.UNKNOWNOBJECT or "Unknown") then
                local core = P.Core(name)
                if core ~= "" and core ~= me then
                    local tok
                    if G.UnitClass then tok = select(2, G.UnitClass(u)) end
                    if Secret(tok) then tok = nil end
                    out[#out + 1] = { unit = u, name = name, core = core, token = tok }
                end
            end
        end
    end
    return out
end

local function Raw(target, text)
    local api = G.C_ChatInfo
    local fn = api and api.SendAddonMessage or G.SendAddonMessage
    if type(fn) ~= "function" then return false end
    local ok, res = pcall(fn, PREFIX, text, "WHISPER", target)
    return ok and res ~= false and (type(res) ~= "number" or res == 0)
end
P.Raw = Raw

local pumping = false
local function Pump()
    local item = table.remove(P.queue, 1)
    if not item then pumping = false return end
    Raw(item.to, item.text)
    if G.C_Timer and G.C_Timer.After then G.C_Timer.After(SEND_GAP, Pump) else Pump() end
end
local function Send(to, text)
    if #P.queue > 200 then return end
    P.queue[#P.queue + 1] = { to = to, text = text }
    if not pumping then
        pumping = true
        Pump()
    end
end

-- Eigenen Stand zu einer Instanz in Stuecken senden
function P.SendState(key, to)
    if not ValidKey(key) then return 0 end
    local now = Now()
    local tag = key .. "@" .. P.Core(to)
    if P.sent[tag] and now - P.sent[tag] < SEND_AGAIN then return 0 end
    P.sent[tag] = now
    local d = Codex.Zones and Codex.Zones.Dungeon and Codex.Zones.Dungeon(key)
    local parts = P.Pack(d and P.ForDungeon(d) or {}, MAXLEN - #key - 12)
    for i, p in ipairs(parts) do
        Send(to, string.format("S|%s|%d/%d|%s", key, i, #parts, p))
    end
    return #parts
end

-- Alle Gruppenmitglieder nach ihrem Stand fragen und den eigenen gleich mitschicken
function P.Request(key, force)
    if not ValidKey(key) then return false end
    local now = Now()
    if not force and P.asked[key] and now - P.asked[key] < ASK_AGAIN then return false end
    local members = P.Members()
    if #members == 0 then return false end
    P.asked[key] = now
    for _, m in ipairs(members) do
        Send(m.name, "R|" .. key)
        P.SendState(key, m.name)
    end
    return true
end

-- Empfangene Nachricht verarbeiten
function P.OnAddon(prefix, text, channel, sender)
    if prefix ~= PREFIX or type(text) ~= "string" or Secret(text) or Secret(sender) then return end
    local core = P.Core(sender)
    if core == "" or core == SelfCore() then return end
    -- nur Gruppenmitglieder
    local member
    for _, m in ipairs(P.Members()) do
        if m.core == core then member = m break end
    end
    if not member then return end
    local typ, key, rest = text:match("^([RS])|([^|]+)|?(.*)$")
    if not typ or not ValidKey(key) then return end
    if typ == "R" then
        P.SendState(key, member.name)
        return
    end
    local i, n, data = rest:match("^(%d+)/(%d+)|(.*)$")
    i, n = tonumber(i), tonumber(n)
    if not i or not n or n < 1 or n > 20 or i > n then return end
    local peer = P.peers[core] or { dungeons = {}, buf = {} }
    P.peers[core] = peer
    peer.name, peer.token, peer.t = member.name, member.token, Now()
    local b = peer.buf[key]
    if not b or b.n ~= n or i == 1 then b = { n = n, parts = {}, got = 0 } peer.buf[key] = b end
    if not b.parts[i] then b.parts[i] = data; b.got = b.got + 1 end
    if b.got < n then return end
    peer.buf[key] = nil
    local merged = { ready = {}, active = {}, done = {} }
    for j = 1, n do
        local dec = P.Decode(b.parts[j] or "")
        for _, s in ipairs({ "ready", "active", "done" }) do
            for id in pairs(dec and dec[s] or {}) do merged[s][id] = true end
        end
    end
    merged.t = Now()
    peer.dungeons[key] = merged
    FW:Fire("CODEX_DGPREP_CHANGED", key)
end

-- Stand der Gruppe zu einer Instanz: Liste { name, token, has (Freewood-Daten?), state = { [qid] = "ready"|"active"|"done" } }
function P.GroupState(key)
    local out = {}
    for _, m in ipairs(P.Members()) do
        local peer = P.peers[m.core]
        local dg = peer and peer.dungeons[key]
        local row = { name = m.name, token = m.token or (peer and peer.token), has = dg ~= nil, state = {} }
        if dg then
            for _, s in ipairs({ "done", "ready", "active" }) do
                for id in pairs(dg[s]) do row.state[id] = s end
            end
        end
        out[#out + 1] = row
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Wer aus der Gruppe hat diese Quest im Log / kann sie annehmen / hat sie erledigt
function P.QuestPeers(group, qid)
    local res = { active = {}, ready = {}, done = {} }
    for _, row in ipairs(group) do
        local s = row.state[qid]
        if s then table.insert(res[s], row) end
    end
    return res
end

-- Gruppe verlassen: alles vergessen. Instanz betreten: Stand der Instanz abgleichen
local function OnRoster()
    local members = P.Members()
    if #members == 0 then
        P.peers, P.asked, P.sent = {}, {}, {}
        return
    end
    local keep = {}
    for _, m in ipairs(members) do keep[m.core] = true end
    for core in pairs(P.peers) do if not keep[core] then P.peers[core] = nil end end
    -- in einer Instanz: neue Mitspieler bekommen unseren Stand (gebremst ueber P.Request)
    local key = P.CurrentKey and P.CurrentKey()
    if key and G.C_Timer and G.C_Timer.After then
        G.C_Timer.After(3, function() P.Request(key) end)
    end
end

function P.CurrentKey()
    local iid = Codex.CurrentInstance and Codex.CurrentInstance()
    if not iid then return nil end
    local Z = Codex.Zones
    local Comp = Codex.Comp
    local rec = Comp and Comp.InstOfId and Comp.InstOfId(iid)
    if rec then return rec.key end
    if Z and Z.Dungeon and Z.Dungeon("#" .. iid) then return "#" .. iid end
    return nil
end

local function OnEnter()
    local key = P.CurrentKey()
    if key and G.C_Timer and G.C_Timer.After then
        G.C_Timer.After(5, function() P.Request(key) end)
    end
end

local function Register()
    local api = G.C_ChatInfo
    if api and api.RegisterAddonMessagePrefix then pcall(api.RegisterAddonMessagePrefix, PREFIX)
    elseif G.RegisterAddonMessagePrefix then pcall(G.RegisterAddonMessagePrefix, PREFIX) end
end

if FW.RegisterEvent then
    Register()
    FW:RegisterEvent("PLAYER_LOGIN", Register)
    FW:RegisterEvent("CHAT_MSG_ADDON", P.OnAddon)
    FW:RegisterEvent("GROUP_ROSTER_UPDATE", OnRoster)
    FW:RegisterEvent("PLAYER_ENTERING_WORLD", OnEnter)
end
