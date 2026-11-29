-- Test 0.58.0: Reiter "Handbuch" baut ohne Fehler, alle drei Unterseiten fuellen sich (texlua tests/comp_ui_test.lua)
local function Proxy()
    return setmetatable({}, { __index = function(_, k)
        if k == "child" or k == "scroll" or k == "label" then return Proxy() end
        return function(self, ...)
            if k == "GetWidth" or k == "GetHeight" or k == "GetStringHeight" then return 300 end
            if k == "IsVisible" or k == "IsShown" then return true end
            if k == "GetText" then return "" end
            return Proxy()
        end
    end })
end
local fails, n = 0, 0
local function eq(a, b, m) n = n + 1; if a ~= b then fails = fails + 1; print("FEHLER: " .. m .. " (" .. tostring(a) .. " ~= " .. tostring(b) .. ")") end end
_G.CreateFrame = function() return Proxy() end
_G.UIParent = Proxy()
_G.GameTooltip = Proxy()
_G.time = function() return 1 end
_G.UnitName = function() return "Pinky" end
_G.UnitFactionGroup = function() return "Horde" end
_G.UnitLevel = function() return 40 end
local tabs, dds = {}, {}
local UI = setmetatable({
    RegisterTab = function(_, id, def) tabs[id] = def end,
    CreateDropdown = function(_, _, _, opts) local d = Proxy(); dds[#dds + 1] = opts; return d end,
    CreateScrollFrame = function() local s = Proxy(); local c = Proxy(); rawset(s, "child", c); rawset(s, "scroll", Proxy()); return s end,
    RarityHex = function() return "ffffff" end,
}, { __index = function() return function() return Proxy() end end })
local FW = { L = setmetatable({}, { __index = function(_, k) return k end }), UI = UI, Tooltips = nil }
function FW:RegisterEvent() end
function FW:On() end
function FW:Fire() end
_G.Freewood = FW
local Codex = { db = { recipes = {}, inames = {} }, Lang = function() return "de" end }
Codex.V = function() return { quests = {} } end
Codex.QuestTitle = function(_, id) return "Quest " .. id end
Codex.Trust = { SelfKey = function() return "me" end }
Codex.Avail = { Completed = function() return {} end }
function Codex:ItemName(id) return "Item " .. id end
Codex.IconOf = function() return nil end
Codex.QualityOf = function() return 2 end
local NS = { Codex = Codex }
for _, f in ipairs({ "CodexCompData.lua", "CodexCompSteps.lua", "CodexComp.lua", "CodexCompPlan.lua", "CodexCompUI.lua" }) do assert(loadfile(f))("Freewood-Codex", NS) end
local def = tabs.handbook
eq(def ~= nil and def.order, 61, "Reiter angemeldet")
local f = def.build(Proxy())
for _, page in ipairs({ "profs", "dungeons", "raids" }) do
    f.page = page
    local ok, err = pcall(f.Refresh)
    eq(ok, true, "Seite " .. page .. " " .. tostring(err))
end
-- Levelplan
f.page = "profs"
f.planMode = true
local okPlan, errPlan = pcall(f.Refresh)
eq(okPlan, true, "Levelplan " .. tostring(errPlan))
f.planMode = false
-- Charakterauswahl liefert mindestens den eigenen
local opts = dds[1].getOptions()
eq(opts[1].value, "", "eigener Charakter zuerst")
f.charKey = "unbekannt"
eq(pcall(f.Refresh), true, "unbekannter Charakter: kein Fehler")
print(string.format("comp_ui_test: %d Pruefungen, %d Fehler", n, fails))
os.exit(fails == 0 and 0 or 1)
