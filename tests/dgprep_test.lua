-- Test (Codex 0.63.0): Dungeon-Vorbereitung (Einteilung der Quests) und Gruppen-Abgleich (zwei simulierte Spieler)
-- texlua tests/dgprep_test.lua
local fails, n = 0, 0
local function eq(a, b, m) n = n + 1; if a ~= b then fails = fails + 1; print("FEHLER: " .. m .. " (" .. tostring(a) .. " ~= " .. tostring(b) .. ")") end end

-- gemeinsame Welt: Nachrichten zwischen zwei Spielern
local bus = {}
local timers = {}
_G.C_Timer = { After = function(_, f) timers[#timers + 1] = f end }
local function RunTimers() local g = 0 while #timers > 0 and g < 10000 do table.remove(timers, 1)() g = g + 1 end end
_G.GetTime = function() return 100 end

-- Quests der Instanz "DAL":
-- 11 annehmbar, 12 im Log, 13 erledigt, 14 Horde (Rassenmaske 2+16+32+128 = 178), 15 nur Krieger (Klassenmaske 1),
-- 16 Stufe 40, 17 Vorquest 18 fehlt (18 braucht 19, 19 ist erledigt -> Kette beginnt bei 18), 20 nur Zwerge (Maske 4) fuer einen Menschen
local seed = {
    [11] = { min = 20 }, [12] = {}, [13] = {}, [14] = { race = 178 }, [15] = { class = 1 }, [16] = { min = 40 },
    [17] = { pre = { 18 } }, [18] = { pre = { 19 } }, [19] = {}, [20] = { race = 4 },
}
local function MakeWorld(me)
    local status = me.status
    local Codex = { db = { quests = {} }, sim = nil }
    Codex.V = function() return { quests = {} } end
    Codex.Seed = { Ready = function() return true end, Quest = function(id) return seed[id] end }
    Codex.QuestStatus = function(id) return status[id] end
    Codex.QuestPre = function(id) local s = seed[id] return s and s.pre or {} end
    Codex.Zones = {
        DungeonQuests = function() return { 11, 12, 13, 14, 15, 16, 17, 20 } end,
        Dungeon = function(k) if k == "DAL" then return { key = "DAL" } end end,
    }
    Codex.CollectPoints = function(spec)
        if spec.id == 11 then return { { m = 125, x = 0.5, y = 0.4, pin = true, tag = "give", name = "Geber: Rhonin" } } end
        if spec.id == 18 then return { { m = 125, x = 0.1, y = 0.2, pin = true, tag = "turn" }, { m = 1, x = 0.3, y = 0.3, pin = true, tag = "obj" } } end
        return {}
    end
    Codex.CurrentInstance = function() return nil end
    local events = {}
    local FW = { L = setmetatable({}, { __index = function(_, k) return k end }), Whisper = { SelfName = function() return me.name end } }
    function FW:RegisterEvent(ev, fn) events[ev] = events[ev] or {}; table.insert(events[ev], fn) end
    function FW:Fire(ev, ...) me.fired = (me.fired or 0) + 1 end
    return Codex, FW, events
end

local function Env(me)
    -- globale Spielfunktionen fuer den gerade aktiven Spieler
    _G.UnitLevel = function() return me.level end
    _G.UnitRace = function() return "Mensch", "Human", me.race end
    _G.UnitClass = function(u)
        if u == "player" then return "Krieger", me.token, me.class end
        return "x", me.partyTokens[u]
    end
    _G.UnitFactionGroup = function() return me.fac end
    _G.GetNumGroupMembers = function() return #me.party + 1 end
    _G.IsInRaid = function() return false end
    _G.UnitExists = function(u) return me.partyNames[u] ~= nil end
    _G.GetUnitName = function(u) return me.partyNames[u] end
    _G.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() end,
        SendAddonMessage = function(prefix, text, dist, target)
            bus[#bus + 1] = { prefix = prefix, text = text, dist = dist, to = target, from = me.name .. "-Forever" }
            return 0
        end,
    }
end

local A = { name = "Dr Freewood", level = 25, race = 1, class = 1, token = "WARRIOR", fac = "Alliance",
    status = { [12] = "active", [13] = "done", [19] = "done" },
    party = { "Pinky Freewood" }, partyNames = { party1 = "Pinky Freewood" }, partyTokens = { party1 = "PRIEST" } }
local B = { name = "Pinky Freewood", level = 30, race = 3, class = 5, token = "PRIEST", fac = "Alliance",
    status = { [13] = "done", [11] = "done" },
    party = { "Dr Freewood" }, partyNames = { party1 = "Dr Freewood" }, partyTokens = { party1 = "WARRIOR" } }

local players = {}
for _, me in ipairs({ A, B }) do
    Env(me)
    local Codex, FW, events = MakeWorld(me)
    _G.Freewood = FW
    local NS = { Codex = Codex }
    assert(loadfile("CodexDungeonPrep.lua"))("Freewood-Codex", NS)
    me.P, me.events, me.Codex = NS.DgPrep, events, Codex
    players[me.name] = me
end

-- Zustellen: Nachrichten an den Empfaenger, der dann mit seiner Umgebung antwortet
local function Deliver()
    local guard = 0
    while (#bus > 0 or #timers > 0) and guard < 500 do
        guard = guard + 1
        RunTimers()
        local m = table.remove(bus, 1)
        if m then
            local to = players[m.to]
            if to then
                Env(to)
                for _, fn in ipairs(to.events.CHAT_MSG_ADDON or {}) do fn(m.prefix, m.text, m.dist, m.from) end
            end
        end
    end
end

-- Einteilung fuer A (Mensch, Krieger, Stufe 25, Allianz)
Env(A)
local P = A.P
local g = P.ForDungeon({ key = "DAL" })
local st = {}
for _, e in ipairs(g.all) do st[e.id] = e end
eq(st[11].state, "ready", "11 annehmbar")
eq(st[12].state, "active", "12 im Log")
eq(st[13].state, "done", "13 erledigt")
eq(st[14].state, "other", "14 Horde")
eq(st[14].why, "faction", "14 Grund Fraktion")
eq(st[14].fac, "H", "14 Fraktionskennung")
eq(st[15].state, "ready", "15 Krieger-Quest fuer Krieger")
eq(st[15].classes and st[15].classes[1], 1, "15 Klassenkennung")
eq(st[16].state, "level", "16 Stufe")
eq(st[16].detail, 40, "16 ab Stufe 40")
eq(st[17].state, "pre", "17 Vorquest fehlt")
eq(st[17].start, 18, "17 Kette beginnt mit 18")
eq(st[20].state, "other", "20 Zwergen-Quest")
eq(st[20].why, "race", "20 Grund Volk")
eq(#g.ready, 2, "zwei annehmbar")

-- Priester B: Krieger-Quest ist nicht fuer ihn
Env(B)
local gb = B.P.ForDungeon({ key = "DAL" })
local sb = {}
for _, e in ipairs(gb.all) do sb[e.id] = e end
eq(sb[15].state, "other", "B: Krieger-Quest")
eq(sb[15].why, "class", "B: Grund Klasse")
eq(sb[11].state, "done", "B: 11 erledigt")
eq(sb[20].state, "ready", "B: Zwerg darf 20")

-- Masken und Hilfen
eq(P.FactionOfMask(1 + 4), "A", "Allianz-Maske")
eq(P.FactionOfMask(255), nil, "beide Seiten")
eq(P.FactionOfMask(0), nil, "keine Maske")
eq(P.Giver(11).x, 0.5, "Geber")
eq(P.Giver(18).tag, "obj", "Ersatz-Stelle ohne Abgabe")
eq(P.Giver(99), nil, "kein Geber")
eq(P.Core("Dr Freewood-Forever"), "drfreewood", "Name ohne Realm und Leerzeichen")

-- Kodierung und Stuecke
local big = { ready = {}, active = {}, done = {} }
for i = 1, 120 do table.insert(big.done, { id = 20000 + i * 7 }) end
table.insert(big.ready, { id = 11 }); table.insert(big.active, { id = 12 })
local parts = P.Pack(big, 100)
eq(#parts > 1, true, "mehrere Stuecke")
local ok = true
for _, p in ipairs(parts) do if #p > 100 then ok = false end end
eq(ok, true, "Stuecke kurz genug")
local merged = { ready = {}, active = {}, done = {} }
for _, p in ipairs(parts) do
    local d = P.Decode(p)
    for _, s in ipairs({ "ready", "active", "done" }) do for id in pairs(d[s]) do merged[s][id] = true end end
end
local cnt = 0
for _ in pairs(merged.done) do cnt = cnt + 1 end
eq(cnt, 120, "alle erledigten zurueck")
eq(merged.ready[11] and merged.active[12], true, "annehmbar und Log zurueck")
eq(next(P.Decode("x").ready), nil, "kaputter Text ergibt leere Mengen")
eq(P.ValidKey("#2959"), true, "Schluessel mit #")
eq(P.ValidKey("a|b"), false, "Schluessel mit Strich")

-- Gruppen-Abgleich: A fragt, B antwortet; A sendet seinen Stand gleich mit
Env(A)
eq(A.P.Request("DAL"), true, "Anfrage gesendet")
eq(A.P.Request("DAL"), false, "gebremst")
Deliver()
Env(A)
local grp = A.P.GroupState("DAL")
eq(#grp, 1, "ein Mitspieler")
eq(grp[1].has, true, "Daten von Pinky")
eq(grp[1].token, "PRIEST", "Klasse")
eq(grp[1].state[11], "done", "Pinky hat 11 erledigt")
eq(grp[1].state[20], "ready", "Pinky kann 20 annehmen")
Env(B)
local grpB = B.P.GroupState("DAL")
eq(grpB[1].state[12], "active", "B sieht: A hat 12 im Log")
local who = B.P.QuestPeers(grpB, 11)
eq(#who.ready, 1, "B sieht: A kann 11 annehmen")

-- Fremde (nicht in der Gruppe) werden ignoriert
Env(A)
local before = A.P.peers["fremder"]
for _, fn in ipairs(A.events.CHAT_MSG_ADDON) do fn("FWDung1", "S|DAL|1/1|r:b", "WHISPER", "Fremder Spieler") end
eq(A.P.peers["fremderspieler"], nil, "Fremde ignoriert")
eq(before, nil, "nichts angelegt")

-- Gruppe verlassen: alles weg
A.partyNames = {}; A.party = {}
Env(A)
for _, fn in ipairs(A.events.GROUP_ROSTER_UPDATE) do fn() end
eq(next(A.P.peers), nil, "nach dem Verlassen geloescht")

print(string.format("dgprep_test: %d Pruefungen, %d Fehler", n, fails))
if fails > 0 then os.exit(1) end
