-- Freewood-Codex: Berufs-Levelplan im Handbuch (seit 0.59.0)
--
-- Rechnet den guenstigsten Weg vom aktuellen Skill bis zum Ziel (75 / 150 / 225 / 300 oder frei):
--   * Chance auf einen Punkt (Classic-Regel): Skill < gelb -> 100 %; gelb..grau -> (grau - Skill) / (grau - gelb); ab grau 0.
--     Startdaten: orange (lernbar ab), gelb, grau aus AtlasLoot; gruen liegt in der Mitte.
--   * Kosten je Herstellung = Summe der Materialpreise (abzueglich Verkaufswert, wenn eingestellt).
--     Preis je Material: Auktionshaus (letzter Scan) -> aelterer Scan -> Haendlerpreis (Codex) -> selbst hergestellt
--     (gleicher Beruf, eine Stufe tiefer) -> Schaetzwert (Haendler-Verkaufspreis x 4, markiert).
--   * Einmalig: Rezept lernen (Lehrer: Codex-Lehrerdaten, sonst unbekannt = 0, markiert; Rezept-Item: Preis wie Material)
--     und die Rangstufen (75/150/225: Lehrerdaten, sonst Classic-Werte 5 Silber / 1 Gold / 5 Gold, Stufe 10 / 20 / 35).
--   * Vorhandenes Material (Taschen + Bank, auf Wunsch auch die anderen Charaktere) zaehlt kostenlos; die Einkaufsliste
--     enthaelt nur, was fehlt.
--   * Suche: kuerzester Weg ueber die Skillwerte (Abschnitte s..t mit einem Rezept), O(Ziel x 60 x Rezepte).
-- Inventar der Charaktere: comp.chars[..].inv (Taschen) und .bank (Bank, beim Oeffnen gelesen).
-- UNGEPRUEFT im Spiel.

local ADDON, NS = ...

local FW = _G.Freewood
local Codex = NS and NS.Codex
local Comp = NS and NS.Comp
if not FW or not Codex or not Comp then
    return
end

local G = _G
local Plan = {}
Comp.Plan = Plan

Plan.RANKS = { { cap = 75, next = 150, lvl = 10, cost = 500 }, { cap = 150, next = 225, lvl = 20, cost = 10000 },
    { cap = 225, next = 300, lvl = 35, cost = 50000 } }
Plan.MAX_SKILL = 300
Plan.ESTIMATE_FACTOR = 4

local function Secret(v) return G.issecretvalue and G.issecretvalue(v) or false end

------------------------------------------------------------------------
-- Einstellungen
------------------------------------------------------------------------
Plan.DEFAULTS = { target = 300, sell = "none", own = true, alts = true, buyRecipes = true }
function Plan.Settings()
    local db = Codex.db
    if not db then return Plan.DEFAULTS end
    db.comp = db.comp or {}
    db.comp.plan = db.comp.plan or {}
    local s = db.comp.plan
    for k, v in pairs(Plan.DEFAULTS) do if s[k] == nil then s[k] = v end end
    return s
end

------------------------------------------------------------------------
-- Inventar (Taschen, Bank) des aktuellen Charakters merken
------------------------------------------------------------------------
local function ScanBags(list)
    local C = G.C_Container
    local out = {}
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
    for _, bag in ipairs(list) do
        local okN, n = pcall(C.GetContainerNumSlots, bag)
        if okN and type(n) == "number" then
            for slot = 1, n do
                local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
                if ok and type(info) == "table" then
                    local id, cnt = tonumber(info.itemID), tonumber(info.stackCount) or 1
                    if id and not Secret(id) and not Secret(cnt) then out[id] = (out[id] or 0) + cnt end
                end
            end
        end
    end
    return out
end

local function BagIds()
    local B = G.Enum and G.Enum.BagIndex
    local list = { 0, 1, 2, 3, 4 }
    if B and B.ReagentBag then list[#list + 1] = B.ReagentBag else list[#list + 1] = 5 end
    return list
end

local function BankIds()
    local B = G.Enum and G.Enum.BagIndex
    local list = { (B and B.Bank) or -1 }
    for i = 1, 7 do
        local id = B and B["BankBag_" .. i]
        if id then list[#list + 1] = id end
    end
    if #list == 1 then for i = 6, 12 do list[#list + 1] = i end end
    return list
end

function Plan.SaveInventory(withBank)
    local c = Comp.Char() or (Comp.Save and Comp.Save())
    if not c then return end
    c.inv = ScanBags(BagIds())
    if withBank then c.bank = ScanBags(BankIds()) end
end

-- Vorhandene Menge eines Items: aktueller Charakter (Taschen + Bank) und auf Wunsch die anderen Charaktere
function Plan.Owned(itemID, char, settings)
    settings = settings or Plan.Settings()
    if not settings.own then return 0 end
    local me = Comp.Char()
    local total = 0
    if char and char == me then
        local fn = (G.C_Item and G.C_Item.GetItemCount) or G.GetItemCount
        local ok, n = false, nil
        if type(fn) == "function" then ok, n = pcall(fn, itemID, true, false, true) end
        if ok and type(n) == "number" and not Secret(n) then total = n end
    elseif char then
        total = ((char.inv or {})[itemID] or 0) + ((char.bank or {})[itemID] or 0)
    end
    if settings.alts then
        for _, e in ipairs(Comp.Chars()) do
            if e.rec ~= char then
                total = total + ((e.rec.inv or {})[itemID] or 0) + ((e.rec.bank or {})[itemID] or 0)
            end
        end
    end
    return total
end

------------------------------------------------------------------------
-- Preise
------------------------------------------------------------------------
local vendorIdx, trainerIdx
local function BuildIndexes()
    vendorIdx, trainerIdx = {}, {}
    local V = Codex.V and Codex.V()
    for _, u in pairs(V and V.units or {}) do
        for id, w in pairs(u.wa or {}) do
            if not w.ec then
                local st = math.max(1, tonumber(w.st) or 1)
                for pr in pairs(w.pr or {}) do
                    local each = (tonumber(pr) or 0) / st
                    if each > 0 and (not vendorIdx[id] or each < vendorIdx[id]) then vendorIdx[id] = each end
                end
            end
        end
        for key, t in pairs(u.tr or {}) do
            local cost
            for pr in pairs(t.pr or {}) do pr = tonumber(pr); if pr and (not cost or pr < cost) then cost = pr end end
            local sp = tostring(key):match("^s(%d+)$")
            local entry = { cost = cost or 0, lv = t.lv, sr = t.sr, nm = t.nm, rk = t.rk }
            if sp then trainerIdx[tonumber(sp)] = entry end
            if type(t.nm) == "string" then trainerIdx["n:" .. t.nm:lower() .. "#" .. tostring(t.rk or "")] = entry end
        end
    end
end
function Plan.ResetIndexes() vendorIdx, trainerIdx = nil, nil end

function Plan.VendorPrice(id)
    if not vendorIdx then BuildIndexes() end
    return vendorIdx[id]
end

function Plan.TrainerCost(spell)
    if not trainerIdx then BuildIndexes() end
    local e = trainerIdx[spell]
    return e and e.cost or nil, e
end

local function SellPrice(id)
    local fn = (G.C_Item and G.C_Item.GetItemInfo) or G.GetItemInfo
    if type(fn) ~= "function" then return nil end
    local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(fn, id)
    if ok and type(sell) == "number" and not Secret(sell) and sell > 0 then return sell end
    return nil
end

-- Marktpreis eines Items: Kupfer, Quelle ("ah" | "ahold" | "vendor" | "est" | nil)
function Plan.MarketPrice(id)
    local info = Codex.AuctionInfo and Codex.AuctionInfo(id)
    local ah = Codex.AuctionPrice and Codex.AuctionPrice(id)
    local vend = Plan.VendorPrice(id)
    if ah and ah > 0 then
        local src = (type(info) == "table" and info.stale) and "ahold" or "ah"
        if vend and vend < ah then return vend, "vendor" end
        return ah, src
    end
    if vend then return vend, "vendor" end
    local sell = SellPrice(id)
    if sell then return sell * Plan.ESTIMATE_FACTOR, "est" end
    return nil, nil
end

------------------------------------------------------------------------
-- Rezepte fuer die Rechnung
------------------------------------------------------------------------
local function Colors(r)
    local orange = tonumber(r.skill) or 0
    local yellow = tonumber(r.yellow) or 0
    local grey = tonumber(r.green) or 0     -- Startdaten: drittes Feld = grau
    if yellow <= 0 or grey <= yellow then return nil end
    -- unplausibel niedriger Lernwert (Startdaten nennen bei spaeten Rezepten manchmal 1): hoechstens 60 unter gelb;
    -- Anfangsrezepte (gelb bis 80) duerfen ab 1 lernbar sein
    if yellow > 80 and orange < yellow - 60 then orange = yellow - 60 end
    if orange < 1 then orange = 1 end
    return orange, yellow, grey
end
Plan.Colors = Colors

function Plan.Chance(r, skill)
    local o, y, g = Colors(r)
    if not o then return 0 end
    if skill < o or skill >= g then return 0 end
    if skill < y then return 1 end
    return (g - skill) / (g - y)
end

-- Effektiver Materialpreis je Item (mit selbst herstellen eine Stufe tiefer)
local function MatPrice(id, ctx, depth)
    local cached = ctx.price[id]
    if cached ~= nil then return cached ~= false and cached or nil, ctx.src[id] end
    local p, src = Plan.MarketPrice(id)
    if depth < 2 then
        local r = ctx.byItem[id]
        if r and r.reag and #r.reag > 0 then
            local sum, ok = 0, true
            for _, m in ipairs(r.reag) do
                local mp = MatPrice(m.id, ctx, depth + 1)
                if not mp then ok = false break end
                sum = sum + mp * (m.n or 1)
            end
            if ok and (not p or sum < p) then p, src = sum, "craft" end
        end
    end
    ctx.price[id] = p or false
    ctx.src[id] = src
    return p, src
end

local function SaleValue(r, ctx)
    local mode = ctx.settings.sell
    if mode == "none" or not r.item then return 0 end
    local best = 0
    if mode == "vendor" or mode == "best" then best = math.max(best, SellPrice(r.item) or 0) end
    if mode == "ah" or mode == "best" then
        local info = Codex.AuctionInfo and Codex.AuctionInfo(r.item)
        local net = type(info) == "table" and tonumber(info.net) or nil
        if net then best = math.max(best, net) end
    end
    if mode == "de" or mode == "best" then
        local DE = Codex.Disenchant
        if DE and DE.Predict and DE.Value then
            local ok, pred = pcall(DE.Predict, "item:" .. r.item)
            if ok and pred then
                local ok2, v = pcall(DE.Value, pred)
                if ok2 and type(v) == "number" then best = math.max(best, v) end
            end
        end
    end
    return best
end

-- Einmalkosten, um das Rezept zu bekommen: Kupfer, Art ("known" | "trainer" | "trainer?" | "recipe" | nil = nicht moeglich)
local function LearnCost(r, ctx)
    if ctx.known(r) then return 0, "known" end
    if r.ritem then
        if not ctx.settings.buyRecipes then return nil end
        local p, src = Plan.MarketPrice(r.ritem)
        if p then return p, "recipe", src end
        return nil
    end
    if r.spell then
        local cost = Plan.TrainerCost(r.spell)
        if cost then return cost, "trainer" end
        return 0, "trainer?"
    end
    return nil
end

------------------------------------------------------------------------
-- Rechnung
------------------------------------------------------------------------
-- profId, Charakter (Comp.Char), Ziel. Rueckgabe: plan = { from, to, steps, mats, total, parts, missing, warnings }
function Plan.Compute(profId, char, target, settings)
    settings = settings or Plan.Settings()
    local p = Comp.Prof(profId)
    local from = 1
    local mine = char and char.prof and char.prof[profId]
    if mine and tonumber(mine.s) and mine.s > 0 then from = mine.s end
    target = math.min(math.max(tonumber(target) or settings.target or 300, from), Plan.MAX_SKILL)
    local res = { prof = profId, from = from, to = target, steps = {}, mats = {}, warnings = {}, parts = {} }
    if not p or from >= target then return res end

    local known = mine and mine.k or {}
    local ctx = { settings = settings, price = {}, src = {}, byItem = {} }
    ctx.known = function(r)
        return (r.item and known[r.item]) or (r.spell and known["s" .. r.spell]) or (r.name and known["n:" .. r.name:lower()]) or false
    end
    local recipes = {}
    for _, r in ipairs(Comp.Recipes(profId)) do
        if r.item then ctx.byItem[r.item] = r end
        if Colors(r) and r.reag and #r.reag > 0 then recipes[#recipes + 1] = r end
    end

    -- Kosten je Herstellung, Lernkosten
    local cand = {}
    local stock = {}
    local function Owned(id)
        if stock[id] == nil then stock[id] = Plan.Owned(id, char, settings) end
        return stock[id]
    end
    for _, r in ipairs(recipes) do
        local per, est, miss = 0, false, false
        for _, m in ipairs(r.reag) do
            local mp, src = MatPrice(m.id, ctx, 0)
            if not mp then miss = true break end
            if src == "est" then est = true end
            per = per + mp * (m.n or 1)
        end
        local learn, how = LearnCost(r, ctx)
        if not miss and learn then
            local sale = SaleValue(r, ctx)
            cand[#cand + 1] = { r = r, per = math.max(0, per - sale), gross = per, learn = learn, how = how, est = est }
        end
    end

    -- Abschnitte: best[s] = guenstigste Kosten bis Skill s
    local INF = math.huge
    local best, back = {}, {}
    for s = from, target do best[s] = INF end
    best[from] = 0
    for s = from, target - 1 do
        local base = best[s]
        if base < INF then
            for ci, c in ipairs(cand) do
                local o = Colors(c.r)
                if s >= o and Plan.Chance(c.r, s) > 0 then
                    local cost = base + c.learn
                    local crafts = 0
                    for t = s + 1, target do
                        local ch = Plan.Chance(c.r, t - 1)
                        if ch <= 0 then break end
                        crafts = crafts + 1 / ch
                        local total = cost + crafts * c.per
                        if total < best[t] then best[t] = total; back[t] = { s = s, c = ci, crafts = crafts } end
                    end
                end
            end
        end
    end
    if best[target] == INF then
        -- bis zum hoechsten erreichbaren Wert
        local reach = from
        for s = from, target do if best[s] < INF then reach = s end end
        res.to = reach
        res.warnings[#res.warnings + 1] = { "stuck", reach }
        target = reach
        if reach <= from then return res end
    end
    local seq = {}
    local t = target
    while t > from and back[t] do
        local b = back[t]
        table.insert(seq, 1, { from = b.s, to = t, c = cand[b.c], crafts = b.crafts })
        t = b.s
    end
    -- gleiche Rezepte nacheinander zusammenfassen
    local merged = {}
    for _, st in ipairs(seq) do
        local last = merged[#merged]
        if last and last.c == st.c then
            last.to = st.to
            last.crafts = last.crafts + st.crafts
        else
            merged[#merged + 1] = st
        end
    end
    -- Material, Kosten, Rangstufen
    local matsNeed = {}
    local learned = {}
    local costMats, costLearn, costRanks, sale = 0, 0, 0, 0
    for _, st in ipairs(merged) do
        st.n = math.ceil(st.crafts - 1e-9)
        st.recipe = st.c.r
        st.how = st.c.how
        if not learned[st.c] then
            learned[st.c] = true
            st.learn = st.c.learn
            costLearn = costLearn + st.c.learn
            if st.c.how == "trainer?" then res.warnings[#res.warnings + 1] = { "trainerUnknown", st.c.r } end
        end
        for _, m in ipairs(st.c.r.reag) do
            matsNeed[m.id] = (matsNeed[m.id] or 0) + (m.n or 1) * st.n
        end
        sale = sale + (st.c.gross - st.c.per) * st.n
        if st.c.est then res.est = true end
        res.steps[#res.steps + 1] = st
    end
    for _, rk in ipairs(Plan.RANKS) do
        local haveRank = mine and tonumber(mine.m) and mine.m >= rk.next
        if not haveRank and from < rk.next and target > rk.cap then
            local cost = rk.cost
            costRanks = costRanks + cost
            local lvl = char and char.l or 0
            res.parts[#res.parts + 1] = { kind = "rank", cap = rk.cap, cost = cost, lvl = rk.lvl, ok = lvl >= rk.lvl }
            if lvl < rk.lvl then res.warnings[#res.warnings + 1] = { "level", rk.lvl, rk.cap } end
        end
    end
    -- Einkaufsliste: Bedarf minus Vorrat
    for id, need in pairs(matsNeed) do
        local have = Owned(id)
        local buy = math.max(0, need - have)
        local price, src = MatPrice(id, ctx, 0)
        costMats = costMats + buy * (price or 0)
        res.mats[#res.mats + 1] = { id = id, need = need, have = math.min(have, need), buy = buy, price = price, src = src }
    end
    table.sort(res.mats, function(a, b) return (a.buy * (a.price or 0)) > (b.buy * (b.price or 0)) end)
    res.costMats, res.costLearn, res.costRanks, res.sale = costMats, costLearn, costRanks, sale
    res.total = costMats + costLearn + costRanks - (settings.sell ~= "none" and sale or 0)
    if res.total < 0 then res.total = 0 end
    res.costMatsGross = 0
    for _, m in ipairs(res.mats) do res.costMatsGross = res.costMatsGross + m.need * (m.price or 0) end
    return res
end

------------------------------------------------------------------------
-- Einkaufsliste im Auction-Modul
------------------------------------------------------------------------
function Plan.ToShoppingList(res, listName)
    local A = FW.Auction or (FW.Modules and FW.Modules.Auction)
    local Shop = A and A.Shop
    if not (Shop and Shop.AddItem and Shop.NewList) then return false, "noauction" end
    listName = listName or ("Levelplan " .. (Comp.ProfLabel(Comp.Prof(res.prof)) or ""))
    if not Shop.Find(listName) then Shop.NewList(listName) end
    local added = 0
    for _, m in ipairs(res.mats) do
        if m.buy > 0 then
            local name = Codex.ItemName and Codex:ItemName(m.id)
            if name and not name:find("^#") then
                local ok = Shop.AddItem(listName, { term = name, exact = true, itemID = m.id, qty = m.buy,
                    maxPrice = m.price and math.floor(m.price * 1.25) or nil })
                if ok then added = added + 1 end
            end
        end
    end
    return true, added, listName
end

------------------------------------------------------------------------
-- Ereignisse: Inventar merken
------------------------------------------------------------------------
local bagPending = false
FW:RegisterEvent("BAG_UPDATE_DELAYED", function()
    if bagPending then return end
    bagPending = true
    local function Run() bagPending = false; pcall(Plan.SaveInventory, false) end
    if G.C_Timer and G.C_Timer.After then G.C_Timer.After(5, Run) else Run() end
end)
FW:RegisterEvent("BANKFRAME_OPENED", function()
    local function Run() pcall(Plan.SaveInventory, true) end
    if G.C_Timer and G.C_Timer.After then G.C_Timer.After(1, Run) else Run() end
end)
FW:RegisterEvent("PLAYERBANKSLOTS_CHANGED", function() pcall(Plan.SaveInventory, true) end)
FW:RegisterEvent("MERCHANT_CLOSED", function() Plan.ResetIndexes() end)
FW:RegisterEvent("TRAINER_CLOSED", function() Plan.ResetIndexes() end)
