-- Test (Codex 0.62.0): Abschnitte des Reiters "Dungeons" aus CodexUI.lua (Listeneintraege und Detailansicht)
-- texlua tests/dungeons_ui_test.lua
local src = assert(io.open("CodexUI.lua")):read("*a")
local function Cut(from, to)
    local a = assert(src:find(from, 1, true), from)
    local b = assert(src:find(to, a + 1, true), to)
    return src:sub(a, b - 1)
end

local L = setmetatable({}, { __index = function(_, k) return k end })
local ICON = { dungeons = "D", raid = "R", zones = "Z", quests = "Q", objects = "O" }
local function RangeText(lo, hi) if not lo then return nil end return lo .. "-" .. (hi or lo) end
local function Match(t, s) return s and s:lower():find(t, 1, true) ~= nil end
local recDAL = { key = "DAL", de = "Stadt Dalaran", en = "Dalaran City" }
local dal = { key = "DAL", name = "Stadt Dalaran", rec = recDAL, raid = false, ids = { 2959 }, idset = { [2959] = true }, l1 = 28, l2 = 32,
    units = { { id = 1, n = 3 }, { id = 3, n = 9 } }, objects = { { id = 100, n = 2 } } }
local mc = { key = "MC", name = "Geschmolzener Kern", rec = { key = "MC", de = "Geschmolzener Kern", en = "Molten Core" }, raid = true,
    ids = { 409 }, idset = { [409] = true }, l1 = 60, l2 = 60, units = {}, objects = {} }
local Zones = {
    Dungeons = function() return { dal, mc } end,
    Dungeon = function(k) return k == "DAL" and dal or nil end,
    DungeonQuests = function(d) return d == dal and { 11 } or {} end,
    DungeonUnits = function() return { { id = 1, l1 = 30, l2 = 30, c = "worldboss" } }, { { id = 3, l1 = 27, l2 = 27 } } end,
    DungeonLoot = function() return { { id = 5001, q = 3, chance = 0.25, n = 5, k = 20, src = 1, kind = "units" } }, 1 end,
    Get = function(k) return k == -2959 and {} or nil end,
}
local V = { units = { [1] = { n = "Boss" }, [3] = { n = "Wache" } }, objects = { [100] = { n = "Truhe" } } }
local Codex = { Zones = Zones, V = function() return V end, MapName = function(k) return "Karte " .. k end,
    Comp = { SelfKey = function() return "Ich" end, QuestLevel = function() return 30 end, QuestGiver = function() return "Geber" end,
        QuestFaction = function() return "A" end, IsDone = function() return true end, QuestTitle = function() return "Questtitel" end } }

-- Listeneintraege (Zweig aus BuildEntries)
local branch = Cut('    elseif kind == "dungeons" then', '    elseif kind == "learn" then')
local build = assert(load("local Codex, L, ICON, RangeText, Match, kind, text, opts, list = ...\nif false then\n" .. branch .. "end\nreturn list"))
local function Entries(text, sel)
    return build(Codex, L, ICON, RangeText, Match, "dungeons", text, { dgSel = sel }, {})
end
local all = Entries("", nil)
assert(#all == 2, "zwei Eintraege")
assert(all[1].id == "DAL" and all[1].qcnt == 1 and all[1].cnt == 2 and all[1].icon == "D", "Dalaran")
assert(all[2].icon == "R" and all[2].sub:find("CODEX_DG_RAID", 1, true), "Raid")
assert(#Entries("", "raid") == 1 and Entries("", "raid")[1].id == "MC", "Filter Schlachtzuege")
assert(#Entries("", "dungeon") == 1 and Entries("", "dungeon")[1].id == "DAL", "Filter Dungeons")
assert(#Entries("", "data") == 1, "Filter mit Daten")
assert(#Entries("dalaran", nil) == 1, "Suche Name")
assert(#Entries("molten", nil) == 1, "Suche englischer Name")
assert(#Entries("2959", nil) == 1, "Suche Instanz-ID")
assert(#Entries("dal", nil) == 1, "Suche Kurzname")

-- Detailansicht
local rows, went = {}, nil
local D = { y = 0, Add = function(self, o) rows[#rows + 1] = o; return o end }
local items = {}
local show = assert(load("local Codex, L, ICON, D, RangeText, UnitTitle, UnitIcon, ShowPortrait, Go, FormatChance, ItemRow = ...\n"
    .. Cut("    local function ShowDungeonQuests(d, Prep)", "    local function ShowLearn(lv)") .. "\nreturn ShowDungeon"))(
    Codex, L, ICON, D, RangeText,
    function(e, id) return e and e.n or ("#" .. id) end,
    function() return "U" end,
    function() end,
    function(k, id) went = k .. ":" .. tostring(id) end,
    function(c) return (c * 100) .. "%" end,
    function(id, right) items[#items + 1] = { id = id, right = right } end)
show("DAL")
local texts = {}
for _, r in ipairs(rows) do texts[#texts + 1] = tostring(r.text) end
local all_ = table.concat(texts, "\n")
assert(rows[1].style == "title" and rows[1].text == "Stadt Dalaran", "Titel")
assert(all_:find("CODEX_SEC_DG_BOSSES", 1, true) and all_:find("CODEX_SEC_DG_UNITS", 1, true), "Abschnitte Kreaturen")
assert(all_:find("CODEX_SEC_DG_QUESTS", 1, true) and all_:find("Questtitel", 1, true), "Quests")
assert(all_:find("CODEX_SEC_DG_OBJECTS", 1, true) and all_:find("Truhe", 1, true), "Objekte")
assert(all_:find("CODEX_SEC_DG_LOOT", 1, true) and #items == 1 and items[1].id == 5001, "Beute")
assert(items[1].right:find("Boss", 1, true), "Quelle in der Beutezeile")
local clicked = 0
for _, r in ipairs(rows) do if r.onClick then r.onClick(); clicked = clicked + 1 end end
assert(clicked >= 5 and went, "Verweise anklickbar")
rows = {}
show("XX")
assert(#rows == 0, "unbekannter Schluessel zeigt nichts")
-- mit Vorbereitung und Gruppe (Codex.DgPrep)
local requested
Codex.QuestStatus = function(id) return id == 18 and nil or nil end
Codex.Map = { Show = function(_, pts, label) went = "map:" .. #pts end }
Codex.DgPrep = {
    ORDER = { "ready", "active", "pre", "level", "done", "other" },
    CLASS_TOKEN = { [1] = "WARRIOR" },
    ClassName = function() return "Krieger" end,
    ClassColor = function() return "|cffffffff" end,
    ForDungeon = function()
        local g = { ready = { { id = 11, fac = "A", state = "ready" } }, active = { { id = 12, state = "active" } }, pre = { { id = 17, detail = { 18 }, start = 18, state = "pre" } },
            level = { { id = 16, detail = 40, state = "level" } }, done = {}, other = { { id = 14, why = "class", classes = { 1 }, state = "other" } } }
        g.all = { g.ready[1], g.active[1], g.pre[1], g.level[1], g.other[1] }
        return g
    end,
    GroupState = function() return { { name = "Pinky Freewood", token = "PRIEST", has = true, state = { [11] = "done", [12] = "ready" } },
        { name = "Ohne Addon", has = false, state = {} } } end,
    Request = function(key) requested = key end,
    Giver = function(qid) if qid == 11 or qid == 18 then return { m = 125, x = 0.5, y = 0.5, name = "Geber: Rhonin" } end end,
    SetWaypoint = function() return true end,
    QuestPeers = function(group, qid)
        local res = { active = {}, ready = {}, done = {} }
        for _, r in ipairs(group) do local s = r.state[qid] if s then table.insert(res[s], r) end end
        return res
    end,
}
rows, items = {}, {}
show("DAL")
texts = {}
for _, r in ipairs(rows) do texts[#texts + 1] = tostring(r.text) .. " || " .. tostring(r.right) end
all_ = table.concat(texts, "\n")
assert(requested == "DAL", "Gruppe gefragt")
for _, k in ipairs({ "CODEX_DGQ_READY", "CODEX_DGQ_ACTIVE", "CODEX_DGQ_PRE", "CODEX_DGQ_LEVEL", "CODEX_DGQ_OTHER",
    "CODEX_DG_GIVERS_MAP", "CODEX_DG_GIVER", "CODEX_DG_NEEDS", "CODEX_DG_CHAIN_START", "CODEX_DG_FROM_LEVEL",
    "CODEX_DG_WHY_CLASS", "CODEX_SEC_DG_GROUP", "CODEX_DG_GROUP_NONE", "CODEX_DG_SHARE", "CODEX_DG_ALLY", "Krieger" }) do
    assert(all_:find(k, 1, true), "fehlt: " .. k)
end
clicked = 0
for _, r in ipairs(rows) do if r.onClick then r.onClick(); clicked = clicked + 1 end end
assert(clicked >= 8, "Verweise: " .. clicked)
print("dungeons_ui_test OK")
