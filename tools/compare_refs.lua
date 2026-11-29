-- Abgleich (nur Bericht): eigene Zuordnung gegen ForeverDungeonJournal, Attune und QuestieDB-Zone
local REF = "/home/claude/ref"
local NAME2KEY = {
 ["Ragefire Chasm"]="RFC", ["Wailing Caverns"]="WC", ["The Deadmines"]="DM", ["Hall of Thanes"]="HOT", ["The Hall of Thanes"]="HOT",
 ["Ruins of Lordaeron"]="ROL", ["Shadowfang Keep"]="SFK", ["Blackfathom Deeps"]="BFD", ["The Stockade"]="STOCK",
 ["Excavation Site: Wetlands"]="EXW", ["Excavation Site"]="EXW", ["City of Dalaran"]="DAL", ["Gnomeregan"]="GNOM",
 ["Razorfen Kraul"]="RFK", ["Scarlet Monastery"]="SM", ["Scarlet Monastery: Armory"]="SM", ["Scarlet Monastery: Cathedral"]="SM",
 ["Scarlet Monastery: Graveyard"]="SM", ["Scarlet Monastery: Library"]="SM", ["The Drowned City"]="DRC", ["Razorfen Downs"]="RFD",
 ["Krol'dok Stronghold"]="KRO", ["Uldaman"]="ULD", ["Zul'Farrak"]="ZF", ["Maraudon"]="MARA", ["Alcaz Prison"]="ALC",
 ["Sunken Temple"]="ST", ["The Temple of Atal'Hakkar"]="ST", ["Blackrock Depths"]="BRD", ["Lower Blackrock Spire"]="BRS",
 ["Upper Blackrock Spire"]="BRS", ["Blackmaw Hold"]="BMH", ["Dire Maul"]="DME", ["Dire Maul: East"]="DME", ["Dire Maul: North"]="DME",
 ["Dire Maul: West"]="DME", ["Scholomance"]="SCHOLO", ["Shaper's Terrace"]="SHT", ["The Shapers Terrace"]="SHT",
 ["Stratholme"]="STRAT", ["Stratholme: Living"]="STRAT", ["Stratholme: Undead"]="STRAT",
}
local ZONE2KEY = { [2437]="RFC",[718]="WC",[1581]="DM",[209]="SFK",[719]="BFD",[717]="STOCK",[721]="GNOM",[491]="RFK",[796]="SM",[722]="RFD",
 [1337]="ULD",[1176]="ZF",[2100]="MARA",[1477]="ST",[1584]="BRD",[1583]="BRS",[2557]="DME",[2057]="SCHOLO",[2017]="STRAT",[1977]="ZG",
 [2159]="ONY",[2717]="MC",[2677]="BWL",[3429]="AQ20",[3428]="AQ40",[3456]="NAXX",[16544]="DAL",[16611]="ROL",[16732]="EXW",[16919]="HOT" }
local ref = {}
AttuneLang = setmetatable({}, { __index = function(_, k) return k end })
Attune_Data = {}
dofile(REF .. "/attune/Attune/AttuneData.lua")
local att = {}
for _, a in ipairs(Attune_Data.attunes) do att[a.ID] = a end
for _, s in ipairs(Attune_Data.steps) do
  local a = att[s.ID_ATTUNE]
  local q = tonumber(s.ID_WOWHEAD)
  if a and q and (s.TYPE == "Quest" or s.TYPE == "Pick Up" or s.TYPE == "Turn In") and NAME2KEY[a.NAME] and a.GROUP == "DUNGEONS" then
    ref[q] = ref[q] or {}; ref[q].att = NAME2KEY[a.NAME]
  end
end
local FDJ = { Constants = setmetatable({}, { __index = function() return "" end }) }
_G.ForeverDungeonJournal_NS = FDJ
assert(loadfile(REF .. "/fdj/Data/Dungeons.lua"))("FDJ", FDJ)
for name, d in pairs(FDJ.DB) do
  for _, q in ipairs(d.quests or {}) do if q.id and NAME2KEY[name] then ref[q.id] = ref[q.id] or {}; ref[q.id].fdj = NAME2KEY[name] end end
end
NS = {}
local chunk = assert(loadfile(arg[1])); chunk("Freewood-Codex", NS)
local D = NS.CompData
local ours = {}
for key, list in pairs(D.iq) do for _, q in ipairs(list) do ours[q] = key end end
dofile(arg[2])
local stat = { agree = 0, differ = 0, missing = 0, extra = 0, qz = 0, qzAgree = 0 }
local differ, missingBy = {}, {}
for q, r in pairs(ref) do
  local k = r.fdj or r.att
  local z = QC[q] and QC[q].z and ZONE2KEY[QC[q].z]
  if z then stat.qz = stat.qz + 1; if z == k then stat.qzAgree = stat.qzAgree + 1 end end
  if ours[q] then
    if ours[q] == k then stat.agree = stat.agree + 1 else stat.differ = stat.differ + 1; differ[#differ+1] = q .. " ours=" .. ours[q] .. " ref=" .. k end
  else stat.missing = stat.missing + 1; missingBy[k] = (missingBy[k] or 0) + 1 end
end
for q in pairs(ours) do if not ref[q] then stat.extra = stat.extra + 1 end end
local n = 0 for _ in pairs(ref) do n = n + 1 end
print("Referenz-Quests (FDJ+Attune Dungeons):", n)
for k, v in pairs(stat) do print(" ", k, v) end
print("abweichend:", table.concat(differ, "; "))
local s = {} for k, v in pairs(missingBy) do s[#s+1] = k .. "=" .. v end table.sort(s) print("fehlen je Instanz:", table.concat(s, " "))
