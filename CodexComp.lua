-- Freewood-Codex: Handbuch (seit 0.58.0) - Berufe mit Rezepten, Dungeon-Quests, Raid-Zugaenge und Schluessel
--
-- Daten:
--   NS.CompData  (CodexCompData.lua, erzeugt mit tools/build_comp.lua): Instanzen, Quests je Instanz, Vorquests, Berufsrezepte
--                (AtlasLoot Classic Forever, GPL-2.0-or-later), Rezept-Items.
--   NS.CompSteps (CodexCompSteps.lua, eigene Liste): Raid-Zugaenge und Schluessel.
--   Eigene Beobachtungen haben Vorrang: gelernte Rezepte (db.recipes), eigene Quest-Daten, gelernte Zuordnung Quest -> Instanz.
--
-- Gespeichert (Account-weit, Codex.db):
--   comp.chars[Charakter] = { n = Name, c = Klasse, f = "A"|"H", l = Stufe, t = Stand, done = { [questID] = true },
--                             items = { [itemID] = Anzahl }, rep = { [Fraktion] = Stufe },
--                             prof = { [Beruf-ID] = { s = Skill, m = Max, k = { [itemID | "n:<name>"] = true } } } }
--   qinst[questID] = { [instanzID] = Anzahl }   gelernt: Ziel-Fortschritt oder Annahme INNERHALB einer Instanz (nur lokal)
-- Nur fuer die beobachteten Quests (Instanzen, Zugaenge, Ketten) wird "erledigt" gespeichert, nicht alle.
-- UNGEPRUEFT im Spiel.

local ADDON, NS = ...

local FW = _G.Freewood
local Codex = NS and NS.Codex
if not FW or not Codex then
    return
end

local G = _G
local Comp = {}
NS.Comp = Comp
Codex.Comp = Comp

local D = NS.CompData or { inst = {}, iq = {}, pre = {}, prof = {}, ritem = {}, profName = {} }
local STEPS = NS.CompSteps or {}
Comp.data, Comp.steps = D, STEPS

local function Secret(v) return G.issecretvalue and G.issecretvalue(v) or false end
local function Now() return G.time and G.time() or 0 end
local function L() return FW.L end
local function EN() return Codex.Lang and Codex.Lang() == "en" end

------------------------------------------------------------------------
-- Berufe: AtlasLoot-Nummer -> Namen, Fertigkeitslinie (wie im Guild-Modul)
------------------------------------------------------------------------
Comp.PROFS = {
    { id = 4, de = "Alchimie", en = "Alchemy", line = 171 },
    { id = 2, de = "Schmiedekunst", en = "Blacksmithing", line = 164 },
    { id = 10, de = "Verzauberkunst", en = "Enchanting", line = 333 },
    { id = 9, de = "Ingenieurskunst", en = "Engineering", line = 202 },
    { id = 3, de = "Lederverarbeitung", en = "Leatherworking", line = 165 },
    { id = 8, de = "Schneiderei", en = "Tailoring", line = 197 },
    { id = 7, de = "Bergbau", en = "Mining", line = 186 },
    { id = 6, de = "Kochkunst", en = "Cooking", line = 185, alias = { "Kochen" } },
    { id = 1, de = "Erste Hilfe", en = "First Aid", line = 129 },
    { id = 13, de = "Gifte", en = "Poisons", line = 40 },
    { id = 5, de = "Kräuterkunde", en = "Herbalism", line = 182 },
    { id = 12, de = "Kürschnerei", en = "Skinning", line = 393 },
    { id = 11, de = "Angeln", en = "Fishing", line = 356 },
}
local profById, profByName = {}, {}
for _, p in ipairs(Comp.PROFS) do
    profById[p.id] = p
    profByName[p.de:lower()] = p
    profByName[p.en:lower()] = p
    for _, a in ipairs(p.alias or {}) do profByName[a:lower()] = p end
end
function Comp.Prof(id) return profById[id] end
function Comp.ProfByName(name)
    if type(name) ~= "string" or Secret(name) then return nil end
    return profByName[name:lower()]
end
function Comp.ProfLabel(p) return p and (EN() and p.en or p.de) or "?" end

------------------------------------------------------------------------
-- Instanzen
------------------------------------------------------------------------
local instList, instByKey, instById = {}, {}, {}
for _, e in ipairs(D.inst or {}) do
    local rec = { key = e[1], de = e[2], en = e[3], raid = e[4] == "r", l1 = e[5], l2 = e[6], ids = e[7] or {} }
    instList[#instList + 1] = rec
    instByKey[rec.key] = rec
    for _, id in ipairs(rec.ids) do instById[id] = rec end
end
Comp.instList = instList

function Comp.Inst(key) return instByKey[key] end
function Comp.InstLabel(rec) return rec and (EN() and rec.en or rec.de) or "?" end

-- Instanz-ID -> Eintrag; unbekannte IDs ueber den vom Spiel gelernten Namen (Codex.db.inames)
function Comp.InstOfId(id)
    id = tonumber(id)
    if not id then return nil end
    if instById[id] then return instById[id] end
    local name = Codex.db and Codex.db.inames and Codex.db.inames[id]
    if type(name) == "string" then
        local n = name:lower()
        for _, rec in ipairs(instList) do
            if rec.de:lower() == n or rec.en:lower() == n then
                instById[id] = rec
                return rec
            end
        end
    end
    return nil
end

-- Quests einer Instanz: Startdaten + gelernte Zuordnung. Rueckgabe: Liste der IDs (sortiert nach Stufe)
local questsCache = {}
function Comp.Quests(key)
    local c = questsCache[key]
    if c then return c end
    local set, list = {}, {}
    for _, q in ipairs(D.iq and D.iq[key] or {}) do
        if not set[q] then set[q] = true; list[#list + 1] = q end
    end
    for qid, insts in pairs(Codex.db and Codex.db.qinst or {}) do
        local best, n = nil, 0
        for inst, cnt in pairs(insts) do if cnt > n then best, n = inst, cnt end end
        local rec = best and Comp.InstOfId(best)
        if rec and rec.key == key and not set[qid] then set[qid] = true; list[#list + 1] = qid end
    end
    table.sort(list, function(a, b)
        local la, lb = Comp.QuestLevel(a) or 99, Comp.QuestLevel(b) or 99
        if la ~= lb then return la < lb end
        return a < b
    end)
    questsCache[key] = list
    return list
end
function Comp.ClearCache() questsCache = {}; Comp.recCache = {}; Comp.tracked = nil; Comp.craftIndex = nil end

------------------------------------------------------------------------
-- Quest-Angaben
------------------------------------------------------------------------
local function OwnQuest(qid)
    local V = Codex.V and Codex.V()
    return V and V.quests and V.quests[qid] or nil
end
local function SeedQuest(qid)
    local S = Codex.Seed
    if S and S.Ready and S.Ready() and S.Quest then return S.Quest(qid) end
    return nil
end

function Comp.QuestTitle(qid)
    return Codex.QuestTitle and Codex.QuestTitle(OwnQuest(qid), qid) or ("Quest #" .. tostring(qid))
end

function Comp.QuestLevel(qid)
    local q = OwnQuest(qid)
    if q and tonumber(q.lvl) then return tonumber(q.lvl) end
    local s = SeedQuest(qid)
    return s and s.lvl or nil
end

function Comp.QuestMin(qid)
    local q = OwnQuest(qid)
    if q and tonumber(q.pl) then return tonumber(q.pl) end
    local s = SeedQuest(qid)
    return s and s.min or nil
end

-- Fraktion aus der Rassenmaske (Vanilla-Bits): "A", "H" oder nil (beide / unbekannt)
local ALLY, HORDE = 1 + 4 + 8 + 64, 2 + 16 + 32 + 128
local function Band(a, b)
    local r, bit = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + bit end
        a, b, bit = math.floor(a / 2), math.floor(b / 2), bit * 2
    end
    return r
end
function Comp.QuestFaction(qid)
    local s = SeedQuest(qid)
    local mask = s and tonumber(s.race)
    if not mask or mask == 0 then return nil end
    local a, h = Band(mask, ALLY) > 0, Band(mask, HORDE) > 0
    if a and not h then return "A" end
    if h and not a then return "H" end
    return nil
end

function Comp.QuestGiver(qid)
    local q = OwnQuest(qid)
    local g = q and q.give
    if type(g) == "table" and type(g.n) == "string" then return g.n end
    return nil
end

-- Direkte Vorquests: Startdaten, eigene Daten, Vorlage
function Comp.Pre(qid)
    local out, seen = {}, {}
    local function Add(p)
        p = tonumber(p)
        if p and p ~= qid and not seen[p] then seen[p] = true; out[#out + 1] = p end
    end
    for _, p in ipairs(D.pre and D.pre[qid] or {}) do Add(p) end
    local q = OwnQuest(qid)
    for _, p in ipairs(q and q.pre or {}) do Add(p) end
    local s = SeedQuest(qid)
    for _, p in ipairs(s and s.pre or {}) do Add(p) end
    return out
end

-- Ganze Kette vor einer Quest, aelteste zuerst (hoechstens 40 Schritte)
function Comp.Chain(qid)
    local order, seen = {}, {}
    local function Walk(id, depth)
        if depth > 40 or seen[id] then return end
        seen[id] = true
        for _, p in ipairs(Comp.Pre(id)) do
            Walk(p, depth + 1)
            if not order[p] and #order < 40 then order[p] = true; order[#order + 1] = p end
        end
    end
    Walk(qid, 0)
    local list = {}
    for _, p in ipairs(order) do list[#list + 1] = p end
    return list
end

------------------------------------------------------------------------
-- Charaktere und Fortschritt
------------------------------------------------------------------------
local function Store()
    local db = Codex.db
    if not db then return nil end
    db.comp = db.comp or {}
    db.comp.chars = db.comp.chars or {}
    return db.comp
end

function Comp.SelfKey()
    return Codex.Trust and Codex.Trust.SelfKey and Codex.Trust.SelfKey() or nil
end

local function SelfName()
    local W = FW.Whisper
    local n = W and W.SelfName and W.SelfName() or (G.UnitName and G.UnitName("player"))
    if type(n) ~= "string" or Secret(n) then return "?" end
    return n
end

-- Alle beobachteten Quests (Instanzen, Zugaenge, deren Ketten)
function Comp.Tracked()
    if Comp.tracked then return Comp.tracked end
    local set = {}
    for _, rec in ipairs(instList) do
        for _, q in ipairs(Comp.Quests(rec.key)) do
            set[q] = true
            for _, p in ipairs(Comp.Chain(q)) do set[p] = true end
        end
    end
    for _, def in ipairs(STEPS) do
        for _, q in ipairs(def.final or {}) do
            set[q] = true
            for _, p in ipairs(Comp.Chain(q)) do set[p] = true end
        end
    end
    Comp.tracked = set
    return set
end

local function TrackedItems()
    local items, reps = {}, {}
    for _, def in ipairs(STEPS) do
        if def.item then items[def.item] = true end
        for _, x in ipairs(def.extra or {}) do
            if x.kind == "item" then items[x.id] = true elseif x.kind == "rep" then reps[x.id] = true end
        end
    end
    return items, reps
end

local function ItemCount(id)
    local fn = (G.C_Item and G.C_Item.GetItemCount) or G.GetItemCount
    if type(fn) ~= "function" then return 0 end
    local ok, n = pcall(fn, id, true)
    if ok and type(n) == "number" and not Secret(n) then return n end
    return 0
end

local function RepStanding(factionID)
    local R = G.C_Reputation
    if R and R.GetFactionDataByID then
        local ok, d = pcall(R.GetFactionDataByID, factionID)
        if ok and type(d) == "table" and tonumber(d.reaction) then return tonumber(d.reaction) end
    end
    if type(G.GetFactionInfoByID) == "function" then
        local ok, _, _, standing = pcall(G.GetFactionInfoByID, factionID)
        if ok and tonumber(standing) then return tonumber(standing) end
    end
    return nil
end

-- Eigenen Stand speichern
function Comp.Save()
    local st = Store()
    local key = Comp.SelfKey()
    if not st or not key then return nil end
    local c = st.chars[key] or {}
    st.chars[key] = c
    c.n = SelfName()
    local _, cls = G.UnitClass and G.UnitClass("player")
    if type(cls) == "string" and not Secret(cls) then c.c = cls end
    local fac = G.UnitFactionGroup and G.UnitFactionGroup("player")
    if fac == "Alliance" then c.f = "A" elseif fac == "Horde" then c.f = "H" end
    local lv = G.UnitLevel and G.UnitLevel("player")
    if type(lv) == "number" and not Secret(lv) then c.l = lv end
    c.t = Now()
    local done = {}
    local Avail = Codex.Avail
    local set = Avail and Avail.Completed and Avail.Completed() or {}
    for q in pairs(Comp.Tracked()) do if set[q] then done[q] = true end end
    c.done = done
    local items, reps = TrackedItems()
    c.items = {}
    for id in pairs(items) do local n = ItemCount(id) if n > 0 then c.items[id] = n end end
    c.rep = c.rep or {}
    for id in pairs(reps) do local s = RepStanding(id) if s then c.rep[id] = s end end
    c.prof = c.prof or {}
    FW:Fire("CODEX_COMP_CHANGED")
    return c
end

function Comp.Chars()
    local st = Store()
    local out = {}
    for key, c in pairs(st and st.chars or {}) do out[#out + 1] = { key = key, rec = c } end
    table.sort(out, function(a, b) return (a.rec.n or a.key) < (b.rec.n or b.key) end)
    return out
end

function Comp.Char(key)
    local st = Store()
    key = key or Comp.SelfKey()
    return st and key and st.chars[key] or nil
end

function Comp.IsDone(char, qid)
    return char ~= nil and char.done ~= nil and char.done[qid] == true
end

------------------------------------------------------------------------
-- Raid-Zugaenge und Schluessel
------------------------------------------------------------------------
function Comp.StepDefs(faction)
    local out = {}
    for _, def in ipairs(STEPS) do
        if not def.faction or not faction or def.faction == faction then out[#out + 1] = def end
    end
    return out
end

function Comp.StepLabel(def) return EN() and def.en or def.de end

-- Schritte einer Zugangs-Liste fuer einen Charakter: { kind, id, text, done }
function Comp.Steps(def, char)
    local list = {}
    local isSelf = char and char == Comp.Char()
    local lvl = char and char.l or 0
    list[#list + 1] = { kind = "level", id = def.lvl, text = string.format(L().COMP_STEP_LEVEL, def.lvl), done = lvl >= (def.lvl or 0) }
    local final = def.final or {}
    local seen = {}
    local chain = Comp.Chain(final[1] or 0)
    for _, q in ipairs(chain) do
        if not seen[q] then
            seen[q] = true
            list[#list + 1] = { kind = "quest", id = q, text = Comp.QuestTitle(q), done = Comp.IsDone(char, q) }
        end
    end
    for _, x in ipairs(def.extra or {}) do
        local done = false
        if x.kind == "item" then
            done = (isSelf and ItemCount(x.id) > 0) or (char and char.items and (char.items[x.id] or 0) > 0) or false
        elseif x.kind == "rep" then
            local s = isSelf and RepStanding(x.id) or (char and char.rep and char.rep[x.id])
            done = (tonumber(s) or 0) >= (x.rep or 99)
        end
        list[#list + 1] = { kind = x.kind, id = x.id, text = EN() and x.en or x.de, done = done }
    end
    -- Endquest(s): eine reicht
    local anyFinal = false
    for _, q in ipairs(final) do if Comp.IsDone(char, q) then anyFinal = true end end
    if #final == 1 then
        list[#list + 1] = { kind = "quest", id = final[1], text = Comp.QuestTitle(final[1]), done = anyFinal, final = true }
    elseif #final > 1 then
        list[#list + 1] = { kind = "quest", id = final[1], text = Comp.QuestTitle(final[1]) .. " " .. L().COMP_STEP_ANY, done = anyFinal, final = true }
    end
    -- Wer das Ergebnis-Item hat, ist fertig (auch wenn alte Quests nicht als erledigt gemeldet werden)
    local hasItem = def.item and ((isSelf and ItemCount(def.item) > 0) or (char and char.items and (char.items[def.item] or 0) > 0))
    if anyFinal or hasItem then
        for _, s in ipairs(list) do s.done = true end
    end
    return list, anyFinal or hasItem or false
end

-- Kurzfassung: erledigt, gesamt, fertig
function Comp.StepProgress(def, char)
    local list, finished = Comp.Steps(def, char)
    local n = 0
    for _, s in ipairs(list) do if s.done then n = n + 1 end end
    return n, #list, finished
end

-- Fuer das Guild-Modul: "MC:3/4,ONY_A:16/16!" (nur eigene Fraktion)
function Comp.StepSummary()
    local char = Comp.Char()
    if not char then return "" end
    local parts = {}
    for _, def in ipairs(Comp.StepDefs(char.f)) do
        local n, total, finished = Comp.StepProgress(def, char)
        parts[#parts + 1] = string.format("%s:%d/%d%s", def.key, n, total, finished and "!" or "")
    end
    return table.concat(parts, ",")
end

function Comp.ParseSummary(text)
    local out = {}
    if type(text) ~= "string" then return out end
    for key, n, total, fin in text:gmatch("([%w_]+):(%d+)/(%d+)(!?)") do
        out[key] = { n = tonumber(n), total = tonumber(total), finished = fin == "!" }
    end
    return out
end

-- Gildenmitglieder mit Stand (vom Guild-Modul gemeldet): { { name, n, total, finished } }
function Comp.GuildProgress(defKey)
    local GD = FW.Guild
    if not (GD and GD.DB) then return nil end
    local ok, db = pcall(GD.DB)
    if not ok or type(db) ~= "table" then return nil end
    local out = {}
    for key, rec in pairs(db.members or {}) do
        local a = rec.attune and rec.attune[defKey]
        if a then
            local row = GD.rowByKey and GD.rowByKey[key]
            out[#out + 1] = { name = row and row.name or key, n = a.n, total = a.total, finished = a.finished, online = row and row.online }
        end
    end
    table.sort(out, function(a, b)
        if a.finished ~= b.finished then return not a.finished end
        return (a.name or "") < (b.name or "")
    end)
    return out
end

------------------------------------------------------------------------
-- Berufe und Rezepte
------------------------------------------------------------------------
Comp.recCache = {}

local function ParseRecipe(spell, s)
    local it, pr, s1, s2, s3, rg, fv = s:match("^(%d+)|(%d+)|(%d+)|(%d+)|(%d+)|([^|]*)|(%d?)$")
    if not it then return nil end
    local reag = {}
    for id, n in rg:gmatch("(%d+):(%d+)") do reag[#reag + 1] = { id = tonumber(id), n = tonumber(n) } end
    return { spell = spell, item = tonumber(it) ~= 0 and tonumber(it) or nil, prof = tonumber(pr), skill = tonumber(s1),
        yellow = tonumber(s2), green = tonumber(s3), reag = reag, forever = fv == "1" }
end

-- Rezept-Item je Zauber (umgekehrt aus D.ritem)
local ritemBySpell
local function RecipeItemOf(spell)
    if not ritemBySpell then
        ritemBySpell = {}
        for item, sp in pairs(D.ritem or {}) do ritemBySpell[sp] = item end
    end
    return ritemBySpell[spell]
end
Comp.RecipeItemOf = RecipeItemOf

-- Spielname eines Zaubers (Rezeptname), sonst nil
local function SpellName(id)
    local S = G.C_Spell
    if S and S.GetSpellName then
        local ok, n = pcall(S.GetSpellName, id)
        if ok and type(n) == "string" and not Secret(n) then return n end
    end
    if type(G.GetSpellInfo) == "function" then
        local ok, n = pcall(G.GetSpellInfo, id)
        if ok and type(n) == "string" and not Secret(n) then return n end
    end
    return nil
end
Comp.SpellName = SpellName

-- Alle Rezepte eines Berufs: Startdaten + eigene gelernte (eigene ergaenzen Material und fehlende Rezepte)
function Comp.Recipes(profId)
    local c = Comp.recCache[profId]
    if c then return c end
    local list, byItem = {}, {}
    for spell, s in pairs(D.prof or {}) do
        local r = ParseRecipe(spell, s)
        if r and r.prof == profId then
            r.ritem = RecipeItemOf(spell)
            list[#list + 1] = r
            if r.item then byItem[r.item] = r end
        end
    end
    local p = profById[profId]
    local own = {}
    if p and Codex.Recipes and Codex.Recipes.Get then
        for _, name in ipairs({ p.de, p.en, p.alias and p.alias[1] or nil }) do
            for rname, rec in pairs(Codex.Recipes.Get(name) or {}) do own[rname] = rec end
        end
    end
    for rname, rec in pairs(own) do
        local it = tonumber(rec.it)
        local r = it and byItem[it]
        if r then
            r.name = r.name or rname
            r.own = true
        else
            local reag = {}
            for id, n in pairs(rec.rg or {}) do reag[#reag + 1] = { id = tonumber(id), n = tonumber(n) } end
            table.sort(reag, function(a, b) return a.id < b.id end)
            local sk = Codex.Recipes.ReqOf and select(2, pcall(Codex.Recipes.ReqOf, name, rname)) or nil
            local entry = { item = it, prof = profId, name = rname, reag = reag, own = true, skill = tonumber(sk) or 0, forever = (it or 0) > 200000 }
            list[#list + 1] = entry
            if it then byItem[it] = entry end
        end
    end
    table.sort(list, function(a, b)
        if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) < (b.skill or 0) end
        return (a.spell or a.item or 0) < (b.spell or b.item or 0)
    end)
    Comp.recCache[profId] = list
    return list
end

function Comp.RecipeName(r)
    if r.item then
        local n = Codex.ItemName and Codex:ItemName(r.item)
        if type(n) == "string" and n ~= "" and not n:find("^#") then return n end
    end
    if r.spell then
        local n = SpellName(r.spell)
        if n then return n end
    end
    return r.name or (r.item and ("#" .. r.item)) or ("#" .. tostring(r.spell))
end

-- Eigene Charaktere, die das Rezept kennen: Liste von Namen
function Comp.KnownByChars(r)
    local out = {}
    local p = profById[r.prof]
    if not p then return out end
    local nameKey = r.name and ("n:" .. r.name:lower()) or nil
    for _, e in ipairs(Comp.Chars()) do
        local pr = e.rec.prof and e.rec.prof[p.id]
        if pr and pr.k and ((r.item and pr.k[r.item]) or (r.spell and pr.k["s" .. r.spell]) or (nameKey and pr.k[nameKey])) then
            out[#out + 1] = e.rec.n or e.key
        end
    end
    return out
end

-- Gildenmitglieder (Guild-Modul), die das Rezept kennen: Liste von Namen
function Comp.KnownByGuild(r)
    local out = {}
    local GD = FW.Guild
    local p = profById[r.prof]
    if not (GD and GD.DB and p and r.spell) then return out end
    local ok, db = pcall(GD.DB)
    if not ok or type(db) ~= "table" then return out end
    local me = Comp.SelfKey and FW.Guild.SelfKey and FW.Guild.SelfKey() or nil
    for key, rec in pairs(db.members or {}) do
        local ids = rec.recipes and rec.recipes[p.line]
        if ids and key ~= me then
            for _, id in ipairs(ids) do
                if id == r.spell then
                    local row = GD.rowByKey and GD.rowByKey[key]
                    out[#out + 1] = row and row.name or key
                    break
                end
            end
        end
    end
    table.sort(out)
    return out
end

-- Eigenes Berufsfenster gelesen: bekannte Rezepte des Charakters merken
function Comp.OnRecipes()
    local R = Codex.Recipes
    local snap = R and R.last
    if not snap then return end
    local p = Comp.ProfByName(snap.profession)
    local c = Comp.Char() or Comp.Save()
    if not (p and c) then return end
    c.prof = c.prof or {}
    local k = {}
    for _, r in ipairs(snap.list or {}) do
        if r.learned then
            if r.item then k[r.item] = true end
            if type(r.name) == "string" then k["n:" .. r.name:lower()] = true end
            if r.recipeID then k["s" .. r.recipeID] = true end
        end
    end
    c.prof[p.id] = { s = snap.skill, m = snap.max, k = k, t = Now() }
    Comp.recCache[p.id] = nil
    FW:Fire("CODEX_COMP_CHANGED")
end

-- Wo wird ein Item hergestellt? itemID -> { { prof, skill } }
function Comp.CraftedBy(itemID)
    if not Comp.craftIndex then
        local idx = {}
        for spell, s in pairs(D.prof or {}) do
            local r = ParseRecipe(spell, s)
            if r and r.item then
                idx[r.item] = idx[r.item] or {}
                table.insert(idx[r.item], { prof = r.prof, skill = r.skill })
            end
        end
        Comp.craftIndex = idx
    end
    return Comp.craftIndex[itemID]
end

------------------------------------------------------------------------
-- Lernen: Quest -> Instanz (Fortschritt oder Annahme innerhalb einer Instanz)
------------------------------------------------------------------------
local objSnap = {}
local function NoteInst(qid)
    local inst = Codex.CurrentInstance and Codex.CurrentInstance()
    if not inst or not Codex.db then return end
    local db = Codex.db
    db.qinst = db.qinst or {}
    local t = db.qinst[qid] or {}
    db.qinst[qid] = t
    t[inst] = math.min((t[inst] or 0) + 1, 99)
    questsCache = {}
end
Comp.NoteInst = NoteInst

function Comp.ScanLog()
    if G.InCombatLockdown and G.InCombatLockdown() then return end
    local QL = G.C_QuestLog
    if not (QL and QL.GetNumQuestLogEntries and QL.GetInfo and QL.GetQuestObjectives) then return end
    local inst = Codex.CurrentInstance and Codex.CurrentInstance()
    local ok, n = pcall(QL.GetNumQuestLogEntries)
    if not ok or type(n) ~= "number" then return end
    for i = 1, math.min(n, 60) do
        local okI, info = pcall(QL.GetInfo, i)
        local qid = okI and type(info) == "table" and not info.isHeader and tonumber(info.questID) or nil
        if qid and not Secret(qid) then
            local okO, objs = pcall(QL.GetQuestObjectives, qid)
            local sum = 0
            if okO and type(objs) == "table" then
                for _, o in ipairs(objs) do
                    local f = tonumber(o.numFulfilled)
                    if f and not Secret(f) then sum = sum + f end
                end
            end
            local before = objSnap[qid]
            if inst and before and sum > before then NoteInst(qid) end
            objSnap[qid] = sum
        end
    end
end

------------------------------------------------------------------------
-- Tooltip: "Hergestellt mit: Schmiedekunst (215)"
------------------------------------------------------------------------
local T = FW.Tooltips
function Comp.AddTooltipLines(tt, link)
    if not (T and T.Get and T.Get("tipCraftedBy")) then return 0 end
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or tonumber(link)
    local list = id and Comp.CraftedBy(id)
    if not list then return 0 end
    local parts = {}
    for _, e in ipairs(list) do
        local p = profById[e.prof]
        if p then parts[#parts + 1] = string.format("%s (%d)", Comp.ProfLabel(p), e.skill or 0) end
        if #parts >= 3 then break end
    end
    if #parts == 0 then return 0 end
    tt:AddLine(L().COMP_TIP_CRAFTED .. " " .. table.concat(parts, ", "), 0.55, 0.8, 1)
    return #parts
end
if T and T.AddItemLine then T.AddItemLine(function(tt, link) Comp.AddTooltipLines(tt, link) end) end
if T and T.RegisterOption then T.RegisterOption("tipCraftedBy", "CODEX_OPT_TIPCRAFTED", { order = 94, default = true }) end

------------------------------------------------------------------------
-- Ereignisse
------------------------------------------------------------------------
local pending = false
local function SaveSoon(delay)
    if pending then return end
    pending = true
    local function Run()
        pending = false
        if Codex.db then pcall(Comp.Save) end
    end
    if G.C_Timer and G.C_Timer.After then G.C_Timer.After(delay or 3, Run) else Run() end
end
Comp.SaveSoon = SaveSoon

FW:RegisterEvent("PLAYER_LOGIN", function() SaveSoon(20) end)
FW:RegisterEvent("QUEST_TURNED_IN", function() SaveSoon(3) end)
FW:RegisterEvent("PLAYER_LEVEL_UP", function() SaveSoon(3) end)
FW:RegisterEvent("QUEST_ACCEPTED", function(a, b)
    local qid = tonumber(b) or tonumber(a)
    if qid and not Secret(qid) then pcall(NoteInst, qid) end
end)
local logPending = false
FW:RegisterEvent("QUEST_LOG_UPDATE", function()
    if logPending then return end
    logPending = true
    local function Run() logPending = false; pcall(Comp.ScanLog) end
    if G.C_Timer and G.C_Timer.After then G.C_Timer.After(1, Run) else Run() end
end)
FW:On("CODEX_RECIPES_CHANGED", function() pcall(Comp.OnRecipes) end, Comp)
