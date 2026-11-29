-- Test 0.59.0: Berufs-Levelplan (Chance, guenstigster Weg, Vorrat, Verkauf, Rezeptkauf, Raenge, Einkaufsliste)
-- texlua tests/compplan_test.lua
local fails, n = 0, 0
local function eq(a, b, m) n = n + 1; if a ~= b then fails = fails + 1; print("FEHLER: " .. m .. " (" .. tostring(a) .. " ~= " .. tostring(b) .. ")") end end
local function ok(v, m) eq(v and true or false, true, m) end

local events, handlers = {}, {}
local FW = { L = setmetatable({}, { __index = function(_, k) return k end }) }
function FW:RegisterEvent(ev, fn) events[ev] = fn end
function FW:On(ev, fn) handlers[ev] = fn end
function FW:Fire() end
_G.Freewood = FW
_G.time = function() return 1 end
_G.UnitLevel = function() return 30 end
_G.UnitFactionGroup = function() return "Alliance" end
-- Beruf 99 (Test) mit eigenen Rezepten: Startdaten werden ersetzt
local bagCount = {}
_G.C_Item = { GetItemCount = function(id) return bagCount[id] or 0 end,
    GetItemInfo = function(id) return "n", "l", 1, 1, 1, "t", "s", 20, "e", "i", 3 end }
local Codex = { db = { recipes = {}, inames = {} }, Lang = function() return "de" end }
Codex.V = function() return { quests = {}, units = {
    [1] = { wa = { [100] = { pr = { [10] = 1 } }, [300] = { pr = { [50] = 1 }, st = 5 } },
            tr = { s9002 = { nm = "Gutes Rezept", pr = { [2000] = 1 } } } } } } end
Codex.Trust = { SelfKey = function() return "me" end }
Codex.Avail = { Completed = function() return {} end }
function Codex:ItemName(id) return "Item" .. id end
local ah = { [200] = 30, [500] = 5000, [700] = 400 }
Codex.AuctionPrice = function(id) return ah[id] end
Codex.AuctionInfo = function(id) if ah[id] then return { net = math.floor(ah[id] * 0.95), stale = false } end end
local NS = { Codex = Codex }
NS.CompData = { inst = {}, iq = {}, pre = {}, ritem = { [500] = 9003 }, profName = {}, prof = {
    -- spell = "item|beruf|orange|gelb|grau|reagenzien|forever"
    [9001] = "601|4|1|30|60|100:2|",          -- billig, 1-60, Material 100 beim Haendler 10c -> 20c
    [9002] = "602|4|40|70|100|200:1|",        -- Lehrer 20s, Material 30c im AH
    [9003] = "603|4|90|120|150|300:1|",       -- Rezept-Item 500 (AH 50s), Material 300 beim Haendler 50/5 = 10c
    [9004] = "604|4|1|100|150|700:1|",        -- teuer (4s) ueber den ganzen Bereich
} }
NS.CompSteps = {}
for _, f in ipairs({ "CodexComp.lua", "CodexCompPlan.lua" }) do assert(loadfile(f))("Freewood-Codex", NS) end
local C, P = NS.Comp, NS.Comp.Plan
C.Save()
local me = C.Char()
me.prof = { [4] = { s = 1, m = 75, k = { [601] = true, [604] = true } } }

-- Chance
local r1 = C.Recipes(4)[1]
for _, r in ipairs(C.Recipes(4)) do if r.spell == 9001 then r1 = r end end
eq(P.Chance(r1, 10), 1, "orange 100 %")
eq(P.Chance(r1, 45), 0.5, "Mitte gelb-grau 50 %")
eq(P.Chance(r1, 60), 0, "grau 0 %")

-- Preise
eq(P.MarketPrice(100), 10, "Haendlerpreis")
eq(P.MarketPrice(300), 10, "Haendlerpreis je Stueck (Stapel 5)")
local pr, src = P.MarketPrice(999)
eq(src, "est", "Schaetzwert ohne Auktionspreis")
eq(pr, 12, "Verkaufspreis 3 x 4")
eq(P.TrainerCost(9002), 2000, "Lehrerpreis")

-- Plan 1 -> 150
local st = { target = 150, sell = "none", own = false, alts = false, buyRecipes = true }
local res = P.Compute(4, me, 150, st)
eq(res.from, 1, "Start")
eq(res.to, 150, "Ziel erreicht")
ok(#res.steps >= 3, "mehrere Abschnitte (" .. #res.steps .. ")")
eq(res.steps[1].recipe.spell, 9001, "zuerst das billige Rezept")
local used = {}
for _, s in ipairs(res.steps) do used[s.recipe.spell] = true end
eq(used[9004], nil, "teures Rezept nicht genommen")
ok(used[9003], "Rezept-Item gekauft und genutzt")
eq(res.costLearn, 2000 + 5000, "Lehrer + Rezept-Item")
ok(res.costMats > 0, "Materialkosten")
eq(#res.parts, 1, "ein Rang (75 -> 150)")
eq(res.parts[1].cost, 500, "Classic-Preis Geselle")
-- lueckenlos
local last = 1
for _, s in ipairs(res.steps) do eq(s.from, last, "Abschnitt schliesst an"); last = s.to end
eq(last, 150, "bis zum Ziel")
-- ohne Rezeptkauf: ueber 120 nur das teure Rezept
st.buyRecipes = false
local res2 = P.Compute(4, me, 150, st)
local u2 = {}
for _, s in ipairs(res2.steps) do u2[s.recipe.spell] = true end
eq(u2[9003], nil, "Rezeptkauf aus")
ok(u2[9004], "dann das teure Rezept")
ok(res2.total > res.total, "teurer ohne Rezeptkauf")
st.buyRecipes = true

-- Vorrat zaehlt kostenlos
bagCount[100] = 1000
st.own = true
local res3 = P.Compute(4, me, 150, st)
local m100
for _, m in ipairs(res3.mats) do if m.id == 100 then m100 = m end end
eq(m100.buy, 0, "genug im Vorrat")
ok(res3.costMats < res.costMats, "billiger mit Vorrat")
-- anderer Charakter
bagCount[100] = 0
st.alts = true
C.Char("me") -- vorhanden
Codex.db.comp.chars.alt = { n = "Alt", inv = { [200] = 5 }, bank = { [200] = 5 } }
P.ResetIndexes()
local res4 = P.Compute(4, me, 150, st)
for _, m in ipairs(res4.mats) do if m.id == 200 then eq(m.have, math.min(10, m.need), "Taschen und Bank des anderen Charakters") end end

-- Verkauf senkt die Kosten
st.sell = "vendor"
local res5 = P.Compute(4, me, 150, st)
ok(res5.sale > 0 and res5.total < res4.total, "Verkauf beim Haendler angerechnet")

-- Rang schon gelernt
me.prof[4].m = 225
local res6 = P.Compute(4, me, 150, st)
eq(#res6.parts, 0, "Rang vorhanden: keine Kosten")
-- Stufe fehlt
me.prof[4].m = 75
me.l = 5
local res7 = P.Compute(4, me, 150, st)
local lv = false
for _, w in ipairs(res7.warnings) do if w[1] == "level" then lv = true end end
eq(lv, true, "Warnung: Stufe fehlt fuer den Rang")
-- Ziel ueber erreichbar: haengt fest
local res8 = P.Compute(4, me, 300, st)
eq(res8.to, 150, "nur bis 150 moeglich")
eq(res8.warnings[#res8.warnings][1] == "stuck" or res8.warnings[1][1] == "stuck", true, "Warnung: kein Weg weiter")

-- Einkaufsliste
local list = {}
FW.Auction = { Shop = { Find = function(nm) return list[nm] end, NewList = function(nm) list[nm] = { items = {} } return list[nm] end,
    AddItem = function(nm, e) table.insert(list[nm].items, e) return true end } }
local okShop, added, name = P.ToShoppingList(res)
eq(okShop, true, "uebernommen")
ok(added > 0 and list[name] and list[name].items[1].qty, "mit Menge")

-- Inventar merken
_G.C_Container = { GetContainerNumSlots = function(b) return (b == 0 or b == -1) and 1 or 0 end,
    GetContainerItemInfo = function(b) return { itemID = b == 0 and 11 or 22, stackCount = 3 } end }
P.SaveInventory(true)
eq(C.Char().inv[11], 3, "Taschen gemerkt")
eq(C.Char().bank[22], 3, "Bank gemerkt")

print(string.format("compplan_test: %d Pruefungen, %d Fehler", n, fails))
os.exit(fails == 0 and 0 or 1)
