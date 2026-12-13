-- Test (Codex 0.61.0): NPC mit Untertitel/Stufe, Einzelabfrage, Hintergrund-Abfrage   texlua tests/catalog_query_test.lua
local timers = {}
C_Timer = { After = function(t, f) timers[#timers + 1] = f end }
local clock = 100
_G.GetTime = function() return clock end
_G.LEVEL = "Stufe"
local fired = {}
FW = { Print = function() end, Fire = function(_, ev) fired[#fired + 1] = ev end, Util = { GetItem = function(id) if id == 7 then return { name = "Bekannt" } end end } }
Freewood = FW
local Codex = { db = { settings = {}, names = {}, cnames = {} } }
Codex.NameOf = function(e) return e.cde or e.cen or e.n end
local view = {
    units = { [250624] = { lt = 50, d = { [5] = 1, [7] = 1 } }, [250626] = { lt = 90, iz = { [2994] = 3, [389] = 1 } }, [11] = { n = "Wolf", lt = 99 } },
    objects = {}, quests = { [9000] = { fixed = { 6 } }, [9001] = { t = "Hat Titel" } },
}
Codex.V = function() return view end
local NS = { Codex = Codex }
C_TooltipInfo = {
    GetHyperlink = function(link)
        local id = tonumber(link:match("Creature%-0%-0%-0%-0%-(%d+)%-"))
        if id == 250624 then return { lines = { { leftText = "Struppiger Ghul" }, { leftText = "<Diener des Lichkönigs>" }, { leftText = "Stufe 37 Untoter (Elite)" } } } end
        if id == 250626 then return { lines = { { leftText = "Kreischende Banshee" }, { leftText = "Stufe 38 Untoter" } } } end
        return nil
    end,
}
C_QuestLog = { RequestLoadQuestByID = function() end, GetTitleForQuestID = function(id) return id == 9000 and "Die Ruinen" or nil end }
GetItemInfo = function(id) if id == 5 then return "Knochenstaub", nil, 1, 30, 0, nil, nil, nil, nil, nil, 3 end end
GetRealZoneText = function(id) if id == 2994 then return "Burg Alcaz" end return "" end
Codex.INSTANCES = { [389] = { "Flammenschlund", "Ragefire Chasm" } }
SlashCmdList = {}
assert(loadfile("CodexCatalog.lua"))("Freewood-Codex", NS)
local Cat = NS.Catalog
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1 print("FEHLER " .. m, tostring(a), tostring(b)) end end
local function Run() local g = 0 while #timers > 0 and g < 1000 do table.remove(timers, 1)() g = g + 1 end end

-- 1) Einzelabfrage einer Kreatur: Name, Untertitel, Stufe/Art
local got
eq(Cat.QueryOne("units", 250624, function(e) got = e end), true, "Abfrage gestartet")
Run()
eq(got, "Struppiger Ghul|<Diener des Lichkönigs>|Stufe 37 Untoter (Elite)", "Rohantwort")
eq(Cat.GetNpc(250624), "Struppiger Ghul", "nur Name")
local n, sub, info = Cat.GetNpcInfo(250624)
eq(sub, "<Diener des Lichkönigs>", "Untertitel")
eq(info, "Stufe 37 Untoter (Elite)", "Stufe/Art")
eq(fired[#fired], "CODEX_CHANGED", "Anzeige wird erneuert")

-- alte Eintraege nur mit Name bleiben lesbar
Codex.db.cat.n[1] = "Alter Name"
eq(Cat.GetNpc(1), "Alter Name", "altes Format")
eq(select(2, Cat.GetNpcInfo(1)), nil, "ohne Untertitel")

-- 2) Hintergrund: aus -> nichts
local Auto = Cat.Auto
eq(Auto.Step(), false, "aus: kein Schritt")
Codex.db.settings.autoQuery = true
Codex.db.settings.autoQueryEvery = 30
eq(Auto.Interval(), 30, "Intervall eingestellt")
Codex.db.settings.autoQueryEvery = 1
eq(Auto.Interval(), 5, "mindestens 5 s")

-- 2b) Zonen eines Eintrags: nur unbekannte Instanzen (389 ist eingebaut)
local ids = Cat.UnknownInstances(view.units[250626])
eq(#ids, 1, "eine unbekannte Instanz")
eq(ids[1], 2994, "Instanz 2994")
local zfound
eq(Cat.QueryZones("units", 250626, function(f) zfound = f end), 1, "eine Anfrage")
Run()
eq(zfound and zfound[1], "#2994 Burg Alcaz", "Zonenname gefunden")
eq(Cat.GetInstance(2994), "Burg Alcaz", "im Katalog")
eq(#Cat.UnknownInstances(view.units[250626]), 0, "jetzt bekannt")
Codex.db.cat.d[2994] = nil   -- fuer die Hintergrund-Liste wieder offen

-- 3) Liste: Kreatur 250624 hat schon einen Katalognamen, 250626 nicht; Wolf hat einen Namen
Auto.Build()
eq(Auto.open.n, 1, "eine Kreatur offen")
eq(Auto.queue[1].k, "d", "Instanzen zuerst")
eq(Auto.queue[1].id, 2994, "offene Instanz")
eq(Auto.open.d, 1, "eine Instanz offen")
eq(Auto.queue[2].k, "n", "dann Kreaturen")
eq(Auto.queue[2].id, 250626, "die offene Kreatur")
eq(Auto.open.i, 2, "Items 5 und 6 offen (7 hat einen Namen)")
eq(Auto.open.q, 1, "Quest 9000 ohne Titel")

-- 4) Schritte: Kreatur, Item, Quest werden gefunden
for _ = 1, 5 do Auto.Step() Run() end
eq(Cat.GetInstance(2994), "Burg Alcaz", "Instanz im Hintergrund gefunden")
eq(Cat.GetNpc(250626), "Kreischende Banshee", "Banshee gefunden")
eq(Codex.db.cat.i[5] ~= nil, true, "Item 5 gefunden")
eq(Cat.Get(9000), "Die Ruinen", "Quest gefunden")
eq(Auto.found >= 3, true, "gezaehlt: " .. Auto.found)

-- 5) im Kampf und waehrend eines Katalog-Laufs nicht
_G.InCombatLockdown = function() return true end
eq(Auto.Step(), false, "nicht im Kampf")
_G.InCombatLockdown = nil
Cat.job = { kind = "n" }
eq(Auto.Step(), false, "Pause waehrend Katalog-Lauf")
Cat.job = nil

-- 6) Nicht mehr als zweimal je ID
Auto.queue = {}
Auto.tried = { ["i6"] = 2 }
Auto.builtAt = -1000
Auto.Build()
local has6 = false
for _, e in ipairs(Auto.queue) do if e.k == "i" and e.id == 6 then has6 = true end end
eq(has6, false, "Item 6 nach zwei Versuchen nicht mehr in der Liste")

if fails > 0 then error(fails .. " Fehler") end
print("catalog_query_test OK")
