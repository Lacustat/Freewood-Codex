-- Test (Codex 0.60.0): Katalog bis 1 000 000, neue Arten Zonen (z), Teilgebiete (a), Objekte (o)
-- texlua tests/catalog_zone_test.lua
local timers = {}
C_Timer = { After = function(t, f) timers[#timers + 1] = f end }
_G.GetTime = function() return 0 end
local printed = {}
FW = { Print = function(_, m) printed[#printed + 1] = m end, Fire = function() end }
Freewood = FW
local Codex = { db = {} }
local NS = { Codex = Codex }
C_Map = {
    GetMapInfo = function(id)
        if id == 1429 then return { name = "Wald von Elwynn", mapType = 3, parentMapID = 1415 } end
        if id == 1415 then return { name = "Östliche Königreiche", mapType = 2, parentMapID = 947 } end
    end,
    GetAreaInfo = function(id) if id == 87 then return "Goldhain" end if id == 88 then return "" end end,
}
C_TooltipInfo = {
    GetHyperlink = function(link)
        if link == "unit:GameObject-0-0-0-0-1617-0000000000" then return { lines = { { leftText = "Silberblatt" } } } end
        return nil
    end,
}
GetRealZoneText = function(id) if id == 2999 then return "Scholomance" end if id == 30 then return "Alteractal" end return "Sumpfland" end
SlashCmdList = {}
assert(loadfile("CodexCatalog.lua"))("Freewood-Codex", NS)
local Cat = NS.Catalog
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1 print("FEHLER " .. m, tostring(a), tostring(b)) end end
local function Run() local g = 0 while #timers > 0 and g < 100000 do table.remove(timers, 1)() g = g + 1 end end

for _, k in ipairs({ "q", "i", "n", "s", "o", "z", "a" }) do eq(Cat.KINDS[k].max, 1000000, "bis 1 Million: " .. k) end

assert(Cat.Start(1, 3000, false, "z")) Run()
local name, mt, parent = Cat.GetMap(1429)
eq(name, "Wald von Elwynn", "Kartenname")
eq(mt, 3, "Kartenart")
eq(parent, 1415, "uebergeordnet")
eq(Cat.GetMap(5), nil, "unbekannte Karte")

assert(Cat.Start(1, 2000, false, "a")) Run()
eq(Cat.GetArea(87), "Goldhain", "Teilgebiet")
eq(Cat.GetArea(88), nil, "leerer Name zaehlt nicht")

assert(Cat.Start(1600, 1700, false, "o")) Run()
eq(Cat.GetObject(1617), "Silberblatt", "Objekt ueber Tooltip-Link")
eq(Cat.GetObject(1618), nil, "unbekanntes Objekt")

-- Instanzen: GetRealZoneText; der feste Text fuer unbekannte IDs ("Sumpfland") wird nicht gespeichert
eq(Cat.KINDS.d.max, 1000000, "Instanzen bis 1 Million")
assert(Cat.Start(1, 3500, false, "d")) Run()
eq(Cat.GetInstance(2999), "Scholomance", "Instanz-Name")
eq(Cat.GetInstance(31), nil, "unbekannte ID nicht als 'Sumpfland' gemerkt")
Codex.db.cat.loc = "deDE"
eq(Cat.Lang(), "de", "Katalogsprache")

-- Befehl kennt die neuen Arten
SlashCmdList.FREEWOODCAT("z status")
eq(printed[#printed]:find("Zonen") ~= nil, true, "Status Zonen")

-- Test-Befehl in beiden Reihenfolgen
local before = #printed
SlashCmdList.FREEWOODCAT("test d 2999")
eq(printed[before + 1] and printed[before + 1]:find("Instanzen%-Test ID 2999") ~= nil, true, "test d 2999")
SlashCmdList.FREEWOODCAT("d test 2999")
eq(printed[before + 2] and printed[before + 2]:find("Instanzen%-Test ID 2999") ~= nil, true, "d test 2999")

-- Fortsetzen nach Ende
Cat.KINDS.a.max = 2000
Codex.db.cat.posa = 2001
local ok, why = Cat.Resume(false, "a")
eq(why, "done", "durchgelaufen")

if fails > 0 then error(fails .. " Fehler") end
print("catalog_zone_test OK")
