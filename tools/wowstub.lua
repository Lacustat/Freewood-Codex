-- Testumgebung: simuliert so viel von der WoW-API, dass Freewood-Core laeuft.
-- Laeuft unter texlua (Lua 5.3); der Addon-Code selbst nutzt nur Lua-5.1-Mittel.

local ROOT = (rawget(_G, "FW_BASE") or "/home/claude/Freewood") .. "/Freewood-Core/"
local ADDON = "Freewood-Core"

local failures, passed = 0, 0
local function check(cond, label)
    if cond then
        passed = passed + 1
    else
        failures = failures + 1
        print("FEHLER: " .. label)
    end
end

------------------------------------------------------------------------
-- Attrappen fuer Frames
------------------------------------------------------------------------

local CHILD_KEYS = { Header = 1, Title = 1, Subtitle = 1, TabBar = 1, Content = 1, Footer = 1, Left = 1, Bg = 1, Accent = 1, Line = 1 }
local created = {}
local fontStrings = {}
local timers = {}

local newDummy
local METHODS = {}

function METHODS.SetScript(self, name, fn) self._scripts = self._scripts or {}; self._scripts[name] = fn end
function METHODS.GetScript(self, name) return self._scripts and self._scripts[name] end
function METHODS.HookScript(self, name, fn) self._hooks = self._hooks or {}; self._hooks[name] = fn end
function METHODS.SetText(self, t) self._text = t end
function METHODS.GetText(self) return self._text or "" end
function METHODS.SetFont() return true end
function METHODS.IsEnabled(self) return not self._disabled end
function METHODS.Enable(self) self._disabled = false end
function METHODS.Disable(self) self._disabled = true end
function METHODS.Show(self) self._shown = true; if self._scripts and self._scripts.OnShow then self._scripts.OnShow(self) end end
function METHODS.Hide(self) self._shown = false end
function METHODS.IsShown(self) return self._shown and true or false end
function METHODS.IsVisible(self) return self._shown and true or false end
function METHODS.GetWidth() return 100 end
function METHODS.GetHeight() return 100 end
function METHODS.GetStringWidth() return 80 end
function METHODS.GetVerticalScroll() return 0 end
function METHODS.GetEffectiveScale() return 1 end
function METHODS.GetCenter() return 100, 100 end
function METHODS.GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function METHODS.CreateTexture(self) return newDummy("Texture") end
function METHODS.CreateFontString(self)
    local fs = newDummy("FontString")
    fontStrings[#fontStrings + 1] = fs
    return fs
end

newDummy = function(kind)
    local obj = { _kind = kind }
    return setmetatable(obj, {
        __index = function(t, k)
            if type(k) ~= "string" then return nil end
            if CHILD_KEYS[k] then
                local c = newDummy(k)
                rawset(t, k, c)
                return c
            end
            if METHODS[k] then return METHODS[k] end
            if k:match("^%u") then return function() end end
            return nil
        end,
    })
end

function CreateFrame(kind, name)
    local f = newDummy(kind)
    created[#created + 1] = f
    if name then _G[name] = f end
    return f
end

------------------------------------------------------------------------
-- Globale WoW-Funktionen
------------------------------------------------------------------------

local function boot(opts)
    opts = opts or {}
    created, fontStrings, timers = {}, {}, {}

    UIParent = newDummy("UIParent")
    Minimap = newDummy("Minimap")
    GameTooltip = newDummy("GameTooltip")
    UISpecialFrames = {}
    STANDARD_TEXT_FONT = "Fonts\\ARIALN.TTF"
    SlashCmdList = {}
    FreewoodDB = opts.db
    FreewoodCharDB = opts.chardb
    FreewoodMainFrame = nil

    time = os.time
    unpack = table.unpack
    GetLocale = function() return opts.locale or "deDE" end
    GetBuildInfo = function() return "1.60.1", "70245", "Oct 5 2026", 16001 end
    GetZoneText = function() return "Tausend Nadeln" end
    GetSubZoneText = function() return "Der Steilhang" end
    GetRealmName = function() return "Test Realm" end
    UnitName = function() return "Tester" end
    GetCursorPosition = function() return 100, 100 end
    geterrorhandler = function() return function(e) failures = failures + 1; print("LAUFZEITFEHLER: " .. tostring(e)) end end
    strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    strsplit = function(sep, str)
        local out = {}
        for part in (str .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do out[#out + 1] = part end
        return table.unpack(out)
    end
    C_AddOns = { GetAddOnMetadata = function() return "0.1.0" end }
    C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
    C_Map = {
        GetBestMapForUnit = function() return 1441 end,
        GetPlayerMapPosition = function() return { GetXY = function() return 0.106422, 0.55 end } end,
    }

    -- Fake C_EncodingUtil: Serialisierung ueber Lua-Text, Base64 echt
    local function ser(v)
        if type(v) == "table" then
            local keys = {}
            for k in pairs(v) do keys[#keys + 1] = k end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            local parts = {}
            for _, k in ipairs(keys) do parts[#parts + 1] = "[" .. ser(k) .. "]=" .. ser(v[k]) end
            return "{" .. table.concat(parts, ",") .. "}"
        elseif type(v) == "string" then
            return string.format("%q", v)
        end
        return tostring(v)
    end
    local b64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local function enc64(data)
        return ((data:gsub(".", function(x)
            local r, byte = "", x:byte()
            for i = 8, 1, -1 do r = r .. (byte % 2 ^ i - byte % 2 ^ (i - 1) > 0 and "1" or "0") end
            return r
        end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
            if #x < 6 then return "" end
            local c = 0
            for i = 1, 6 do c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0) end
            return b64:sub(c + 1, c + 1)
        end) .. ({ "", "==", "=" })[#data % 3 + 1])
    end
    local function dec64(data)
        data = data:gsub("[^" .. b64 .. "=]", "")
        return (data:gsub(".", function(x)
            if x == "=" then return "" end
            local r, f = "", (b64:find(x, 1, true) - 1)
            for i = 6, 1, -1 do r = r .. (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and "1" or "0") end
            return r
        end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(x)
            if #x ~= 8 then return "" end
            local c = 0
            for i = 1, 8 do c = c + (x:sub(i, i) == "1" and 2 ^ (8 - i) or 0) end
            return string.char(math.floor(c))
        end))
    end
    C_EncodingUtil = {
        SerializeCBOR = function(v) return ser(v) end,
        DeserializeCBOR = function(s)
            local fn = load("return " .. s, "cbor", "t", {})
            if not fn then error("bad cbor") end
            return fn()
        end,
        CompressString = function(s) return s end,
        DecompressString = function(s) return s end,
        EncodeBase64 = enc64,
        DecodeBase64 = dec64,
    }
    if opts.noEncoding then C_EncodingUtil = nil end

    local FW = {}
    local function load_file(rel)
        local chunk, err = loadfile(ROOT .. rel)
        if not chunk then
            failures = failures + 1
            print("SYNTAXFEHLER in " .. rel .. ": " .. tostring(err))
            return false
        end
        local ok, e = pcall(chunk, ADDON, FW)
        if not ok then
            failures = failures + 1
            print("FEHLER beim Laden von " .. rel .. ": " .. tostring(e))
            return false
        end
        return true
    end

    for _, rel in ipairs({ "Locales.lua", "Core/Init.lua", "Core/Util.lua", "Core/Export.lua", "UI/Kit.lua" }) do
        load_file(rel)
    end
    -- XML-Ersatz: Hauptfenster mit parentKey-Kindern
    FreewoodMainFrame = newDummy("Frame")
    for _, rel in ipairs({ "UI/MainWindow.lua", "UI/Tabs.lua", "UI/Minimap.lua", "Core/Slash.lua" }) do
        load_file(rel)
    end

    -- Seit Core 0.41.x legt Init.lua zuerst einen Ladezeit-Rahmen an; das Ereignis geht an alle frühen Rahmen mit OnEvent
    local early = {}
    for i = 1, math.min(#created, 4) do early[#early + 1] = created[i] end
    local function fire(event, ...)
        for _, f in ipairs(early) do
            local fn = f._scripts and f._scripts.OnEvent
            if fn then pcall(fn, f, event, ...) end
        end
    end
    return FW, fire
end

local function flushTimers()
    local list = timers
    timers = {}
    for _, fn in ipairs(list) do fn() end
end

local function findButton(labelText)
    for _, f in ipairs(created) do
        if f._kind == "Button" and f.label and f.label._text == labelText then return f end
    end
end
local function findStatus(pattern)
    for _, fs in ipairs(fontStrings) do
        if fs._text and fs._text:find(pattern) then return fs._text end
    end
end


return {
    boot = boot, check = check, flush = flushTimers,
    findButton = findButton, findStatus = findStatus,
    created = function() return created end,
    fontStrings = function() return fontStrings end,
    failures = function() return failures end,
    passed = function() return passed end,
    addFailure = function() failures = failures + 1 end,
}
