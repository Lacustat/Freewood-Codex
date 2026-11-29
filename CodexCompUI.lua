-- Freewood-Codex: Hauptreiter "Handbuch" (seit 0.58.0)
--   Unterseiten: Berufe | Dungeons | Raids & Schluessel
--   Oben rechts: Charakter-Auswahl (Standard: der aktuelle Charakter; andere Charaktere des Accounts zum Nachsehen).
--   Raids & Schluessel zeigt unten den Stand der Gildenmitglieder (mit Freewood-Guild).
-- UNGEPRUEFT im Spiel.

local ADDON, NS = ...

local FW = _G.Freewood
local Codex = NS and NS.Codex
local Comp = NS and NS.Comp
local UI = FW and FW.UI
if not FW or not Codex or not Comp or not UI or not UI.RegisterTab then
    return
end

local G = _G
local CU = {}
Comp.UI = CU

local ROW_H = 20
local LEFT_W = 250

local function Vis(f, on) if on then f:Show() else f:Hide() end end
local function L() return FW.L end

local function Hex(q)
    if UI.RarityHex and q then return UI.RarityHex(q) end
    return "ffffff"
end

-- Zeile: Symbol, Text links, Text rechts, Klick
local function MakeRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(ROW_H)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints(r)
    r.hl:SetColorTexture(1, 1, 1, 0.06)
    r.sel = r:CreateTexture(nil, "BACKGROUND")
    r.sel:SetAllPoints(r)
    r.sel:SetColorTexture(0.9, 0.72, 0.3, 0.14)
    r.sel:Hide()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ROW_H - 4, ROW_H - 4)
    r.icon:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.text = UI.CreateLabel(r, "", { size = 12 })
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.text:SetWordWrap(false)
    r.right = UI.CreateLabel(r, "", { size = 11, color = "textDim", justify = "RIGHT" })
    r.right:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.right:SetWordWrap(false)
    r.text:SetPoint("RIGHT", r.right, "LEFT", -8, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button) if self.onClick then self.onClick(button) end end)
    r:SetScript("OnEnter", function(self)
        if not self.tip then return end
        G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.tipLink then
            pcall(G.GameTooltip.SetHyperlink, G.GameTooltip, self.tipLink)
        else
            G.GameTooltip:AddLine(self.tip[1] or "", 1, 0.82, 0)
        end
        for i = 2, #self.tip do G.GameTooltip:AddLine(self.tip[i], 0.9, 0.9, 0.9, true) end
        G.GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() G.GameTooltip:Hide() end)
    return r
end

-- Liste in einer Bildlaufflaeche mit wiederverwendeten Zeilen
local function MakeList(parent)
    local sc = UI.CreateScrollFrame(parent)
    local list = { scroll = sc, rows = {}, n = 0 }
    function list:Begin() self.n = 0 end
    function list:Add(setup)
        self.n = self.n + 1
        local r = self.rows[self.n]
        if not r then
            r = MakeRow(sc.child)
            self.rows[self.n] = r
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", sc.child, "TOPLEFT", 0, -(self.n - 1) * ROW_H)
        r:SetPoint("RIGHT", sc.child, "RIGHT", 0, 0)
        r.onClick, r.tip, r.tipLink = nil, nil, nil
        r.icon:SetTexture(nil)
        r.icon:SetVertexColor(1, 1, 1)
        r.sel:Hide()
        r.right:SetText("")
        r:Show()
        setup(r)
        return r
    end
    function list:End()
        for i = self.n + 1, #self.rows do self.rows[i]:Hide() end
        local w = sc.scroll:GetWidth()
        if w and w > 10 then sc.child:SetWidth(w) end
        sc:SetContentHeight(self.n * ROW_H + 4)
    end
    return list
end

------------------------------------------------------------------------
-- Aufbau
------------------------------------------------------------------------
local function Build(content)
    local f = CreateFrame("Frame", nil, content)
    f:SetAllPoints(content)
    f.page = "dungeons"
    f.charKey = nil       -- nil = aktueller Charakter
    f.sel = { prof = 4, inst = nil, steps = nil }
    f.filter = { prof = "all", hideDone = false, search = "" }

    -- Kopfzeile: Unterseiten
    f.tabs = {}
    local PAGES = { { "profs", "COMP_PAGE_PROFS" }, { "dungeons", "COMP_PAGE_DUNGEONS" }, { "raids", "COMP_PAGE_RAIDS" } }
    local x = 0
    for _, pg in ipairs(PAGES) do
        local b = UI.CreateTabButton(f, L()[pg[2]])
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, 0)
        b:SetScript("OnClick", function() f.page = pg[1]; f.Refresh() end)
        f.tabs[pg[1]] = b
        x = x + (b:GetWidth() or 120) + 6
    end
    -- Charakter-Auswahl
    f.charDD = UI.CreateDropdown(f, 220, 24, {
        prefix = L().COMP_CHAR,
        getOptions = function()
            local out = { { value = "", text = L().COMP_CHAR_SELF } }
            local me = Comp.SelfKey()
            for _, e in ipairs(Comp.Chars()) do
                if e.key ~= me then
                    out[#out + 1] = { value = e.key, text = (e.rec.n or e.key) .. (e.rec.l and (" (" .. e.rec.l .. ")") or "") }
                end
            end
            return out
        end,
        textOf = function(v)
            if not v or v == "" then return L().COMP_CHAR_SELF end
            local c = Comp.Char(v)
            return c and c.n or v
        end,
        onChange = function(v) f.charKey = (v ~= "" and v) or nil; f.Refresh() end,
    })
    f.charDD:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    f.charDD:SetValue("")

    -- Links: Auswahl (Berufe / Instanzen / Zugaenge)
    f.leftBox = CreateFrame("Frame", nil, f)
    f.leftBox:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -34)
    f.leftBox:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    f.leftBox:SetWidth(LEFT_W)
    f.left = MakeList(f.leftBox)
    f.left.scroll:SetAllPoints(f.leftBox)

    -- Rechts: Kopf mit Titel, Filter; darunter die Liste
    f.head = UI.CreateLabel(f, "", { font = "heading", size = 15, color = "goldLight" })
    f.head:SetPoint("TOPLEFT", f.leftBox, "TOPRIGHT", 14, 0)
    f.head:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    f.head:SetWordWrap(false)
    f.sub = UI.CreateLabel(f, "", { size = 11, color = "textDim" })
    f.sub:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", 0, -4)
    f.sub:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    f.sub:SetWordWrap(false)

    f.searchBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.searchBox:SetSize(200, 22)
    f.searchBox:SetAutoFocus(false)
    f.searchBox:SetPoint("TOPLEFT", f.sub, "BOTTOMLEFT", 6, -8)
    f.searchBox:SetScript("OnTextChanged", function(self) f.filter.search = (self:GetText() or ""):lower(); f.Refresh() end)
    f.searchBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    f.searchHint = UI.CreateLabel(f, L().COMP_SEARCH, { size = 11, color = "textDim" })
    f.searchHint:SetPoint("LEFT", f.searchBox, "RIGHT", 8, 0)

    f.profFilter = UI.CreateDropdown(f, 200, 22, {
        getOptions = function()
            return { { value = "all", text = L().COMP_F_ALL }, { value = "known", text = L().COMP_F_KNOWN },
                { value = "missing", text = L().COMP_F_MISSING }, { value = "forever", text = L().COMP_F_FOREVER } }
        end,
        textOf = function(v) return L()["COMP_F_" .. string.upper(v or "all")] or v end,
        onChange = function(v) f.filter.prof = v or "all"; f.Refresh() end,
    })
    f.profFilter:SetPoint("LEFT", f.searchHint, "RIGHT", 14, 0)
    f.profFilter:SetValue("all")

    f.hideDone = UI.CreateCheckbox(f, L().COMP_HIDE_DONE, function() return f.filter.hideDone end,
        function(v) f.filter.hideDone = v and true or false; f.Refresh() end)
    f.hideDone:SetPoint("LEFT", f.searchHint, "RIGHT", 14, 0)

    f.rightBox = CreateFrame("Frame", nil, f)
    f.rightBox:SetPoint("TOPLEFT", f.leftBox, "TOPRIGHT", 14, -64)
    f.rightBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    f.right = MakeList(f.rightBox)
    f.right.scroll:SetAllPoints(f.rightBox)

    f.empty = UI.CreateLabel(f.rightBox, "", { size = 12, color = "textDim", justifyV = "TOP" })
    f.empty:SetPoint("TOPLEFT", f.rightBox, "TOPLEFT", 4, -6)
    f.empty:SetPoint("RIGHT", f.rightBox, "RIGHT", -10, 0)
    f.empty:SetWordWrap(true)

    function f.Char() return Comp.Char(f.charKey) end

    --------------------------------------------------------------------
    -- Berufe
    --------------------------------------------------------------------
    local function MatsText(r)
        local parts = {}
        for _, m in ipairs(r.reag or {}) do
            local n = Codex.ItemName and Codex:ItemName(m.id) or ("#" .. m.id)
            parts[#parts + 1] = string.format("%dx %s", m.n or 1, n)
        end
        return table.concat(parts, ", ")
    end

    local function FillProfs()
        local char = f.Char()
        f.left:Begin()
        for _, p in ipairs(Comp.PROFS) do
            local list = Comp.Recipes(p.id)
            if #list > 0 then
                local mine = char and char.prof and char.prof[p.id]
                f.left:Add(function(r)
                    r.text:SetText(Comp.ProfLabel(p))
                    r.right:SetText(mine and string.format("%d  ·  %d", mine.s or 0, #list) or tostring(#list))
                    if f.sel.prof == p.id then r.sel:Show() end
                    r.onClick = function() f.sel.prof = p.id; f.Refresh() end
                end)
            end
        end
        f.left:End()
        local p = Comp.Prof(f.sel.prof) or Comp.PROFS[1]
        local list = Comp.Recipes(p.id)
        local mine = char and char.prof and char.prof[p.id]
        f.head:SetText(Comp.ProfLabel(p))
        f.sub:SetText(mine and string.format(L().COMP_PROF_SUB_SKILL, mine.s or 0, mine.m or 0, #list) or string.format(L().COMP_PROF_SUB, #list))
        f.right:Begin()
        local shown = 0
        for _, rec in ipairs(list) do
            local name = Comp.RecipeName(rec)
            local known = Comp.KnownByChars(rec)
            local ownKnown = false
            if char and char.prof and char.prof[p.id] then
                local k = char.prof[p.id].k or {}
                ownKnown = (rec.item and k[rec.item]) or (rec.spell and k["s" .. rec.spell]) or (rec.name and k["n:" .. rec.name:lower()]) or false
            end
            local ok = true
            local fl = f.filter.prof
            if fl == "known" then ok = ownKnown elseif fl == "missing" then ok = not ownKnown elseif fl == "forever" then ok = rec.forever end
            if ok and f.filter.search ~= "" then
                ok = name:lower():find(f.filter.search, 1, true) ~= nil
            end
            if ok then
                shown = shown + 1
                f.right:Add(function(r)
                    local q = rec.item and Codex.QualityOf and Codex.QualityOf(rec.item)
                    r.text:SetText(string.format("|cff%s%s|r%s", Hex(q), name, rec.forever and ("  |cff9d9d9d" .. L().COMP_FOREVER .. "|r") or ""))
                    local icon = rec.item and Codex.IconOf and Codex.IconOf(rec.item)
                    r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                    local who = {}
                    if ownKnown then who[#who + 1] = "|cff40c040" .. L().COMP_KNOWN .. "|r" end
                    r.right:SetText(string.format("%s%s", rec.skill and rec.skill > 0 and tostring(rec.skill) or "", #who > 0 and ("  " .. who[1]) or ""))
                    local tip = { name }
                    if rec.skill and rec.skill > 0 then
                        tip[#tip + 1] = string.format(L().COMP_TIP_SKILL, rec.skill, rec.yellow or 0, rec.green or 0)
                    end
                    local mats = MatsText(rec)
                    if mats ~= "" then tip[#tip + 1] = L().COMP_TIP_MATS .. " " .. mats end
                    if rec.ritem then
                        tip[#tip + 1] = L().COMP_TIP_RITEM .. " " .. (Codex:ItemName(rec.ritem) or ("#" .. rec.ritem))
                    elseif rec.spell then
                        tip[#tip + 1] = L().COMP_TIP_TRAINER
                    end
                    if #known > 0 then tip[#tip + 1] = L().COMP_TIP_CHARS .. " " .. table.concat(known, ", ") end
                    local gk = Comp.KnownByGuild(rec)
                    if #gk > 0 then
                        local more = #gk > 8 and (" +" .. (#gk - 8)) or ""
                        local cut = {}
                        for i = 1, math.min(8, #gk) do cut[i] = gk[i] end
                        tip[#tip + 1] = L().COMP_TIP_GUILD .. " " .. table.concat(cut, ", ") .. more
                    end
                    r.tip = tip
                    r.onClick = function()
                        if rec.item and Codex.ShowEntry then Codex.ShowEntry("items", rec.item) end
                    end
                end)
            end
        end
        f.right:End()
        f.empty:SetText(shown == 0 and L().COMP_EMPTY or "")
    end

    --------------------------------------------------------------------
    -- Dungeons
    --------------------------------------------------------------------
    local function FactionOK(qid, char)
        local fa = Comp.QuestFaction(qid)
        return not fa or not char or not char.f or fa == char.f
    end

    local function FillDungeons()
        local char = f.Char()
        f.left:Begin()
        local first
        for _, rec in ipairs(Comp.instList) do
            if not rec.raid or #Comp.Quests(rec.key) > 0 then
                local qs = Comp.Quests(rec.key)
                local n, total = 0, 0
                for _, q in ipairs(qs) do
                    if FactionOK(q, char) then
                        total = total + 1
                        if Comp.IsDone(char, q) then n = n + 1 end
                    end
                end
                first = first or rec.key
                f.left:Add(function(r)
                    r.text:SetText(string.format("%s |cff9d9d9d%d-%d|r", Comp.InstLabel(rec), rec.l1 or 0, rec.l2 or 0))
                    r.right:SetText(total > 0 and string.format("%d/%d", n, total) or "-")
                    if n == total and total > 0 then r.right:SetText("|cff40c040" .. n .. "/" .. total .. "|r") end
                    if f.sel.inst == rec.key then r.sel:Show() end
                    r.onClick = function() f.sel.inst = rec.key; f.Refresh() end
                end)
            end
        end
        f.left:End()
        f.sel.inst = f.sel.inst or first
        local rec = Comp.Inst(f.sel.inst)
        f.right:Begin()
        if not rec then f.right:End() return end
        local qs = Comp.Quests(rec.key)
        f.head:SetText(Comp.InstLabel(rec))
        f.sub:SetText(string.format(L().COMP_INST_SUB, rec.l1 or 0, rec.l2 or 0, #qs))
        local shown = 0
        for _, q in ipairs(qs) do
            local done = Comp.IsDone(char, q)
            local title = Comp.QuestTitle(q)
            local ok = FactionOK(q, char) and not (f.filter.hideDone and done)
            if ok and f.filter.search ~= "" then ok = title:lower():find(f.filter.search, 1, true) ~= nil end
            if ok then
                shown = shown + 1
                local chain = Comp.Chain(q)
                f.right:Add(function(r)
                    local lv = Comp.QuestLevel(q)
                    local fa = Comp.QuestFaction(q)
                    r.icon:SetTexture(done and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\GossipFrame\\AvailableQuestIcon")
                    r.text:SetText(string.format("%s%s%s", done and "|cff7f7f7f" or "", title, done and "|r" or ""))
                    local parts = {}
                    if lv then parts[#parts + 1] = "[" .. lv .. "]" end
                    if fa then parts[#parts + 1] = fa == "A" and L().COMP_ALLY or L().COMP_HORDE end
                    if #chain > 0 then
                        local d = 0
                        for _, p in ipairs(chain) do if Comp.IsDone(char, p) then d = d + 1 end end
                        parts[#parts + 1] = string.format(L().COMP_CHAIN_SHORT, d, #chain)
                    end
                    r.right:SetText(table.concat(parts, "  "))
                    local tip = { title }
                    local giver = Comp.QuestGiver(q)
                    if giver then tip[#tip + 1] = L().COMP_TIP_GIVER .. " " .. giver end
                    local mn = Comp.QuestMin(q)
                    if mn then tip[#tip + 1] = string.format(L().COMP_TIP_MIN, mn) end
                    if #chain > 0 then
                        tip[#tip + 1] = L().COMP_TIP_CHAIN
                        for _, p in ipairs(chain) do
                            tip[#tip + 1] = (Comp.IsDone(char, p) and "|cff40c040+|r " or "|cffc04040-|r ") .. Comp.QuestTitle(p)
                        end
                    end
                    r.tip = tip
                    r.onClick = function() if Codex.ShowEntry then Codex.ShowEntry("quests", q) end end
                end)
            end
        end
        f.right:End()
        f.empty:SetText(shown == 0 and (#qs == 0 and L().COMP_INST_NONE or L().COMP_EMPTY) or "")
    end

    --------------------------------------------------------------------
    -- Raids & Schluessel
    --------------------------------------------------------------------
    local function FillRaids()
        local char = f.Char()
        local defs = Comp.StepDefs(char and char.f)
        f.left:Begin()
        local lastKind
        for _, def in ipairs(defs) do
            if def.kind ~= lastKind then
                lastKind = def.kind
                f.left:Add(function(r)
                    r.text:SetText("|cffe0b84d" .. (def.kind == "raid" and L().COMP_GROUP_RAIDS or L().COMP_GROUP_KEYS) .. "|r")
                end)
            end
            local n, total, finished = Comp.StepProgress(def, char)
            f.left:Add(function(r)
                r.text:SetText(Comp.StepLabel(def))
                r.right:SetText(finished and ("|cff40c040" .. L().COMP_FINISHED .. "|r") or string.format("%d/%d", n, total))
                if f.sel.steps == def.key then r.sel:Show() end
                r.onClick = function() f.sel.steps = def.key; f.Refresh() end
            end)
        end
        f.left:End()
        local def
        for _, d in ipairs(defs) do if d.key == f.sel.steps then def = d end end
        def = def or defs[1]
        f.right:Begin()
        if not def then f.right:End() return end
        f.sel.steps = def.key
        local steps, finished = Comp.Steps(def, char)
        local n = 0
        for _, s in ipairs(steps) do if s.done then n = n + 1 end end
        f.head:SetText(Comp.StepLabel(def))
        f.sub:SetText(finished and L().COMP_STEPS_DONE or string.format(L().COMP_STEPS_SUB, n, #steps))
        for i, s in ipairs(steps) do
            f.right:Add(function(r)
                r.icon:SetTexture(s.done and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
                local kindText = L()["COMP_KIND_" .. string.upper(s.kind)] or ""
                r.text:SetText(string.format("%d. %s%s", i, s.text, s.final and ("  |cffe0b84d" .. L().COMP_FINAL .. "|r") or ""))
                r.right:SetText(kindText)
                if s.kind == "quest" then
                    r.onClick = function() if Codex.ShowEntry then Codex.ShowEntry("quests", s.id) end end
                    local lv = Comp.QuestLevel(s.id)
                    r.tip = { s.text, lv and string.format(L().COMP_TIP_LEVEL, lv) or nil }
                elseif s.kind == "item" then
                    r.tipLink = "item:" .. s.id
                    r.tip = { s.text }
                    r.onClick = function() if Codex.ShowEntry then Codex.ShowEntry("items", s.id) end end
                end
            end)
        end
        -- Gilde
        local guild = Comp.GuildProgress(def.key)
        if guild and #guild > 0 then
            f.right:Add(function(r) r.text:SetText("") end)
            f.right:Add(function(r) r.text:SetText("|cffe0b84d" .. L().COMP_GUILD_HEAD .. "|r") end)
            for _, g in ipairs(guild) do
                f.right:Add(function(r)
                    r.icon:SetTexture(g.finished and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-Waiting")
                    r.text:SetText((g.online and "" or "|cff9d9d9d") .. (g.name or "?") .. (g.online and "" or "|r"))
                    r.right:SetText(g.finished and ("|cff40c040" .. L().COMP_FINISHED .. "|r") or string.format("%d/%d", g.n or 0, g.total or 0))
                end)
            end
        elseif FW.Guild then
            f.right:Add(function(r) r.text:SetText("") end)
            f.right:Add(function(r) r.text:SetText("|cff9d9d9d" .. L().COMP_GUILD_NONE .. "|r") end)
        end
        f.right:End()
        f.empty:SetText("")
    end

    --------------------------------------------------------------------
    function f.Refresh()
        if not f:IsVisible() then return end
        for id, b in pairs(f.tabs) do if b.SetActive then b:SetActive(id == f.page) end end
        f.charDD:Refresh()
        Vis(f.profFilter, f.page == "profs")
        Vis(f.hideDone, f.page == "dungeons")
        Vis(f.searchBox, f.page ~= "raids"); Vis(f.searchHint, f.page ~= "raids")
        if not f.Char() and f.charKey == nil then Comp.Save() end
        if f.page == "profs" then FillProfs()
        elseif f.page == "raids" then FillRaids()
        else FillDungeons() end
    end

    local later = false
    local function Later()
        if later or not f:IsVisible() then return end
        later = true
        if G.C_Timer and G.C_Timer.After then
            G.C_Timer.After(0.3, function() later = false; f.Refresh() end)
        else
            later = false; f.Refresh()
        end
    end
    FW:On("CODEX_COMP_CHANGED", Later, f)
    FW:On("GUILD_MODULE_ROSTER", Later, f)
    FW:On("GUILD_ATTUNE_CHANGED", Later, f)
    CU.frame = f
    return f
end

UI:RegisterTab("handbook", {
    label = function() return FW.L.COMP_TAB end,
    order = 61,
    build = function(content) return Build(content) end,
    onShow = function(f) f.Refresh() end,
})

-- /fwhandbuch: Reiter oeffnen
G.SLASH_FREEWOODHANDBOOK1 = "/fwhandbuch"
G.SLASH_FREEWOODHANDBOOK2 = "/fwhandbook"
G.SlashCmdList = G.SlashCmdList or {}
G.SlashCmdList.FREEWOODHANDBOOK = function()
    if UI.Show then UI:Show("handbook") end
end
