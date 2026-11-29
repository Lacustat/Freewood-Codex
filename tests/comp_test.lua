-- Test 0.58.0: Handbuch (Berufe, Dungeon-Quests, Raid-Zugaenge) mit den echten Startdaten
-- texlua tests/comp_test.lua
local fails, n = 0, 0
local function eq(a, b, m) n = n + 1; if a ~= b then fails = fails + 1; print("FEHLER: " .. m .. " (" .. tostring(a) .. " ~= " .. tostring(b) .. ")") end end
local function ok(v, m) eq(v and true or false, true, m) end

local itemLines, options, events, handlers = {}, {}, {}, {}
local tips = { tipCraftedBy = true }
local FW = { L = setmetatable({}, { __index = function(_, k) return k end }), Tooltips = {
    Get = function(k) return tips[k] end,
    AddItemLine = function(fn) itemLines[#itemLines + 1] = fn end,
    RegisterOption = function(k, _, def) options[k] = def end } }
function FW:RegisterEvent(ev, fn) events[ev] = fn end
function FW:On(ev, fn) handlers[ev] = fn end
local fired = {}
function FW:Fire(ev) fired[ev] = (fired[ev] or 0) + 1 end
_G.Freewood = FW
_G.time = function() return 1800000000 end
_G.UnitName = function() return "Pinky" end
_G.UnitClass = function() return "Jäger", "HUNTER" end
_G.UnitFactionGroup = function() return "Alliance" end
local level = 60
_G.UnitLevel = function() return level end
local bag = {}
_G.C_Item = { GetItemCount = function(id) return bag[id] or 0 end }
local rep = { [529] = 5 }
_G.C_Reputation = { GetFactionDataByID = function(id) return { reaction = rep[id] } end }
_G.C_Spell = { GetSpellName = function(id) return "Zauber " .. id end }
local completed = {}
local inInstance = nil
local Codex = { db = { recipes = { Alchimie = { ["Eigener Trank"] = { it = 299001, rg = { [765] = 2 }, ob = {} } } }, inames = {} },
    Lang = function() return "de" end }
Codex.V = function() return { quests = { [4182] = { t = "Drachkin-Bedrohung", lvl = 54, give = { n = "Helendis Riverhorn" } } } } end
Codex.QuestTitle = function(q, id) return q and q.t or ("Quest " .. id) end
Codex.Seed = { Ready = function() return true end, Quest = function(id)
    if id == 4182 then return { lvl = 54, min = 50, race = 77, pre = {} } end
    if id == 4903 then return { lvl = 60, min = 55, race = 178, pre = {} } end
    return nil end }
Codex.Trust = { SelfKey = function() return "Pinky Freewood-Forever" end }
Codex.Avail = { Completed = function() return completed end }
Codex.CurrentInstance = function() return inInstance end
function Codex:ItemName(id) return "Item " .. id end
Codex.Recipes = { Get = function(name) return Codex.db.recipes[name] end, ReqOf = function() return 120 end }
_G.FW_WHISPER = nil
FW.Whisper = { SelfName = function() return "Pinky Freewood" end }
local NS = { Codex = Codex }
for _, f in ipairs({ "CodexCompData.lua", "CodexCompSteps.lua", "CodexComp.lua" }) do assert(loadfile(f))("Freewood-Codex", NS) end
local C = NS.Comp
ok(C and #itemLines == 1 and options.tipCraftedBy, "geladen, Tooltip-Option")

-- Instanzen und Quests
ok(#C.instList >= 30, "Instanzliste")
eq(C.Inst("DAL").de, "Stadt Dalaran", "Forever-Dungeon")
eq(C.InstOfId(2959).key, "DAL", "Instanz-ID")
Codex.db.inames[2994] = "Alcaz-Gefängnis"
eq(C.InstOfId(2994).key, "ALC", "unbekannte ID ueber gelernten Namen")
ok(#C.Quests("BRD") > 5, "Quests der Schwarzfelstiefen")
ok(#C.Quests("BRS") > 5, "Quests der Schwarzfelsspitze")

-- Fraktion, Angaben
eq(C.QuestFaction(4182), "A", "Allianz-Quest")
eq(C.QuestFaction(4903), "H", "Horde-Quest")
eq(C.QuestGiver(4182), "Helendis Riverhorn", "Geber aus eigenen Daten")
eq(C.QuestMin(4182), 50, "Mindeststufe aus der Vorlage")

-- Ketten: Onyxia (Allianz) beginnt mit Drachkin-Bedrohung
local chain = C.Chain(6502)
ok(#chain >= 14, "Onyxia-Kette lang genug (" .. #chain .. ")")
eq(chain[1], 4182, "Kette beginnt mit 4182")
eq(chain[#chain], 6501, "letzte Vorquest 6501")

-- Raid-Zugaenge
local defs = C.StepDefs("A")
local hasH = false
for _, d in ipairs(defs) do if d.faction == "H" then hasH = true end end
eq(hasH, false, "Allianz sieht keine Horde-Zugaenge")
C.Save()
local me = C.Char()
eq(me.n, "Pinky Freewood", "voller Name")
eq(me.f, "A", "Fraktion")
local ony
for _, d in ipairs(defs) do if d.key == "ONY_A" then ony = d end end
local done, total, fin = C.StepProgress(ony, me)
eq(fin, false, "noch nicht fertig")
eq(done, 1, "nur die Stufe")
completed[4182], completed[4183] = true, true
C.Save()
done = C.StepProgress(ony, C.Char())
eq(done, 3, "zwei Quests erledigt")
bag[16309] = 1
local _, _, fin2 = C.StepProgress(ony, C.Char())
eq(fin2, true, "Amulett im Gepaeck = fertig")
-- Naxx: Ruf wohlwollend fehlt
local naxx
for _, d in ipairs(defs) do if d.key == "NAXX" then naxx = d end end
local steps = C.Steps(naxx, C.Char())
local repStep
for _, s in ipairs(steps) do if s.kind == "rep" then repStep = s end end
eq(repStep.done, false, "Ruf freundlich reicht nicht")
rep[529] = 6
steps = C.Steps(naxx, C.Char())
for _, s in ipairs(steps) do if s.kind == "rep" then repStep = s end end
eq(repStep.done, true, "wohlwollend reicht")

-- Zusammenfassung fuer die Gilde
local sum = C.StepSummary()
ok(sum:find("ONY_A:%d+/%d+!"), "Onyxia fertig in der Zusammenfassung: " .. sum)
local parsed = C.ParseSummary(sum)
eq(parsed.ONY_A.finished, true, "Zusammenfassung lesen")
eq(parsed.ONY_H, nil, "Horde-Eintrag nicht gesendet")

-- anderer Charakter im Account
Codex.db.comp.chars["Aroki Freewood-Forever"] = { n = "Aroki Freewood", f = "H", l = 58, done = { [4903] = true } }
eq(#C.Chars(), 2, "zwei Charaktere")
local ah
for _, d in ipairs(C.StepDefs("H")) do if d.key == "ONY_H" then ah = d end end
local d2 = C.StepProgress(ah, C.Char("Aroki Freewood-Forever"))
eq(d2, 2, "anderer Charakter: Stufe erreicht und 4903 erledigt")

-- Berufe
local alch = C.Recipes(4)
ok(#alch > 150, "Alchimie aus AtlasLoot (" .. #alch .. ")")
local own
for _, r in ipairs(alch) do if r.item == 299001 then own = r end end
ok(own and own.own and own.name == "Eigener Trank", "eigenes Rezept ergaenzt")
eq(own.forever, true, "hohe ID = Forever")
eq(C.RecipeName(own), "Item 299001", "Name ueber den Codex")
ok(#C.Recipes(8) > 300, "Schneiderei")
ok(#C.Recipes(10) > 150, "Verzauberkunst")
-- Rezept-Item
local withRitem = 0
for _, r in ipairs(alch) do if r.ritem then withRitem = withRitem + 1 end end
ok(withRitem > 30, "Rezept-Items zugeordnet (" .. withRitem .. ")")
-- eigene Charaktere kennen: Berufsfenster gelesen
Codex.Recipes.last = { profession = "Alchimie", skill = 150, max = 225, list = { { name = "Eigener Trank", item = 299001, learned = true } } }
handlers.CODEX_RECIPES_CHANGED()
eq(C.Char().prof[4].s, 150, "Skill gemerkt")
eq(#C.KnownByChars(own), 1, "eigener Charakter kennt das Rezept")
-- Gilde kennt (Zauber-ID)
local r1 = alch[1]
FW.Guild = { DB = function() return { members = { ["bob"] = { recipes = { [171] = { r1.spell } } } } } end, rowByKey = { bob = { name = "Bob Test" } }, SelfKey = function() return "pinky" end }
eq(C.KnownByGuild(r1)[1], "Bob Test", "Gildenmitglied kennt das Rezept")
-- Tooltip
local lines = {}
local tt = { AddLine = function(_, t) lines[#lines + 1] = t end }
local craftItem = alch[1].item
itemLines[1](tt, "item:" .. craftItem)
ok(lines[1] and lines[1]:find("COMP_TIP_CRAFTED Alchimie", 1, true), "Tooltip: " .. tostring(lines[1]))
tips.tipCraftedBy = false
lines = {}
itemLines[1](tt, "item:" .. craftItem)
eq(#lines, 0, "abgeschaltet")

-- Lernen: Fortschritt in einer Instanz
local objs = { numFulfilled = 0 }
_G.C_QuestLog = { GetNumQuestLogEntries = function() return 1 end,
    GetInfo = function() return { questID = 99999 } end,
    GetQuestObjectives = function() return { objs } end }
inInstance = 2959
C.ScanLog()
objs.numFulfilled = 2
C.ScanLog()
eq(Codex.db.qinst[99999][2959], 1, "Quest in Dalaran gelernt")
C.ClearCache()
local found = false
for _, q in ipairs(C.Quests("DAL")) do if q == 99999 then found = true end end
eq(found, true, "gelernte Quest erscheint bei der Instanz")
inInstance = nil
objs.numFulfilled = 5
C.ScanLog()
eq(Codex.db.qinst[99999][2959], 1, "ausserhalb nichts")

print(string.format("comp_test: %d Pruefungen, %d Fehler", n, fails))
os.exit(fails == 0 and 0 or 1)
