-- Test (Codex 0.62.0): Datenbank-Reiter "Dungeons" (Zones.Dungeons, DungeonUnits, DungeonQuests, DungeonLoot)
-- texlua tests/dungeons_test.lua
local fails, n = 0, 0
local function eq(a, b, m) n = n + 1; if a ~= b then fails = fails + 1; print("FEHLER: " .. m .. " (" .. tostring(a) .. " ~= " .. tostring(b) .. ")") end end
local function ok(v, m) eq(v and true or false, true, m) end

_G.GetTime = function() return 100 end
local FW = { L = setmetatable({}, { __index = function(_, k) return k end }) }
function FW:RequireAPI() return true end
function FW:On() end
function FW:RegisterEvent() end
function FW:Fire() end
_G.Freewood = FW

local quality = { [5001] = 3, [5002] = 4, [5003] = 2, [5004] = 3, [5005] = 3 }
local Codex = { db = { qinst = { [9001] = { [3001] = 2 }, [9002] = { [3001] = 1, [3002] = 5 } } }, GRID = 200 }
Codex.Lang = function() return "de" end
Codex.ZoneEdID = function(k) return k end
Codex.ZoneFromEdID = function() return nil end
Codex.QualityOf = function(id) return quality[id] end
Codex.InstanceName = function(id) return "Instanz " .. id end
local data = {
    units = {
        -- Boss der Stadt Dalaran (Handbuch-ID 2959), selten-Elite und normale Kreaturen
        [1] = { n = "Boss", l1 = 30, l2 = 30, c = "worldboss", iz = { [2959] = 4 }, k = 20,
            d = { [5001] = { n = 5, q = 5 }, [5002] = { n = 1, q = 1 }, [5003] = { n = 10, q = 10 } } },
        [2] = { n = "Elite", l1 = 28, l2 = 29, c = "elite", iz = { [2959] = 9 }, k = 40,
            d = { [5001] = { n = 20, q = 20 }, [5004] = { n = 4, q = 4, qi = true } } },
        [3] = { n = "Wache", l1 = 27, iz = { [2959] = 30 } },
        [4] = { n = "Rare", l1 = 31, c = "rareelite", iz = { [2959] = 1 } },
        -- unbekannte Instanz 3001 (kein Handbuch)
        [5] = { n = "Fremd", l1 = 40, l2 = 41, iz = { [3001] = 3 }, k = 2, d = { [5005] = { n = 1, q = 1 } } },
        -- Schlachtfeld: nicht in der Liste
        [6] = { n = "Wache BG", l1 = 60, iz = { [489] = 3 } },
        -- von Hand auf die offene Welt gesetzt (ez ohne negative Werte): gehoert zu keiner Instanz
        [7] = { n = "Umgesetzt", l1 = 20, iz = { [2959] = 3 }, ez = { 1429 } },
        -- von Hand einer Instanz zugeordnet
        [8] = { n = "Hand", l1 = 33, ez = { -3001 } },
        -- dg = false: kein Dungeon
        [9] = { n = "Keiner", l1 = 10, iz = { [3001] = 1 }, dg = false },
        [10] = { n = "Schlecht", l1 = 10, iz = { [3001] = 1 }, bad = true },
    },
    objects = {
        [100] = { n = "Truhe", iz = { [2959] = 2 }, k = 4, d = { [5002] = { n = 2, q = 2 } } },
    },
}
Codex.V = function() return data end
local NS = { Codex = Codex }
assert(loadfile("CodexZones.lua"))("Freewood-Codex", NS)
local Z = Codex.Zones
ok(Z and Z.Dungeons, "geladen")

-- Handbuch-Ersatz
local recDAL = { key = "DAL", de = "Stadt Dalaran", en = "Dalaran City", raid = false, l1 = 28, l2 = 32, ids = { 2959 } }
local recMC = { key = "MC", de = "Geschmolzener Kern", en = "Molten Core", raid = true, l1 = 60, l2 = 60, ids = { 409 } }
Codex.Comp = {
    instList = { recDAL, recMC },
    InstOfId = function(id) if id == 2959 then return recDAL end if id == 409 then return recMC end return nil end,
    InstLabel = function(r) return r.de end,
    Quests = function(key) if key == "DAL" then return { 11, 12 } end return {} end,
}

local list, byKey = Z.DungeonsRefresh()
local keys = {}
for _, d in ipairs(list) do keys[d.key] = d end
ok(keys.DAL and keys.MC and keys["#3001"], "Handbuch und unbekannte Instanz")
eq(keys["#489"], nil, "Schlachtfeld fehlt")
eq(#list, 3, "drei Eintraege")
eq(byKey.MC.raid, true, "Schlachtzug-Kennung")
eq(byKey.MC.name, "Geschmolzener Kern", "Name aus dem Handbuch")
eq(#byKey.MC.units, 0, "Raid ohne Daten bleibt in der Liste")
eq(byKey["#3001"].name, "Instanz 3001", "Name ueber Codex.InstanceName")
eq(byKey["#3001"].raid, false, "unbekannt = Dungeon")

local dal = byKey.DAL
eq(#dal.units, 4, "Dalaran: 4 Kreaturen (ohne die umgesetzte)")
eq(#dal.objects, 1, "Dalaran: 1 Objekt")
eq(dal.l1, 28, "Stufe aus dem Handbuch")
local un = byKey["#3001"]
eq(#un.units, 2, "3001: Kreatur ueber iz und von Hand (ez), ohne dg=false und bad")

-- Bosse und Elite zuerst
local special, normal = Z.DungeonUnits(dal)
eq(#special, 3, "drei besondere")
eq(special[1].id, 1, "Weltboss zuerst")
eq(special[2].id, 4, "dann seltene Elite")
eq(special[3].id, 2, "dann Elite")
eq(#normal, 1, "eine normale")
eq(normal[1].l2, 27, "l2 = l1 wenn leer")

-- Quests
local q = Z.DungeonQuests(dal)
eq(#q, 2, "Handbuch-Quests")
local uq = Z.DungeonQuests(un)
eq(#uq, 1, "gelernte Quest mit bester Instanz 3001")
eq(uq[1], 9001, "Quest 9001 (9002 liegt hauptsaechlich in 3002)")

-- Bemerkenswerte Beute
local loot, total = Z.DungeonLoot(dal, 3, 15)
eq(total, 2, "zwei Items ab blau (5001, 5002), ohne grau/gruen und Questgegenstand")
eq(loot[1].id, 5002, "lila zuerst")
eq(loot[1].kind, "objects", "beste Quelle fuer 5002: Truhe (50 %) statt Boss (5 %)")
eq(loot[1].chance, 0.5, "Chance der Truhe")
eq(loot[2].id, 5001, "dann blau")
eq(loot[2].src, 2, "beste Quelle fuer 5001: Elite (50 %) statt Boss (25 %)")
local short, all = Z.DungeonLoot(dal, 3, 1)
eq(#short, 1, "Begrenzung")
eq(all, 2, "Gesamtzahl bleibt")

-- InstancesOf
local io = Z.InstancesOf({ ez = { -5, 1429, -6 } })
ok(io[5] and io[6] and not io[1429], "ez: nur negative Werte")
eq(next(Z.InstancesOf(nil)), nil, "nil")

-- Cache: Aenderung erst nach DungeonsDirty sichtbar
data.units[11] = { n = "Neu", l1 = 60, iz = { [409] = 1 } }
eq(#Z.Dungeon("MC").units, 0, "zwischengespeichert")
Z.DungeonsDirty()
eq(#Z.Dungeon("MC").units, 1, "nach Aenderung neu")

print(string.format("dungeons_test: %d Pruefungen, %d Fehler", n, fails))
if fails > 0 then os.exit(1) end
