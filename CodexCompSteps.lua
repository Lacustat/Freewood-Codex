-- Freewood-Codex: Raid-Zugaenge und Schluessel (eigene Liste, seit 0.58.0)
--
-- Jeder Eintrag nennt nur die Endquest(s); die Schritte davor ergeben sich aus den Vorquest-Ketten (CodexCompData.lua: pfQuest,
-- ForeverData und der Zusammenhang aus QuestieDB). Quest-IDs am 29.11.2026 gegen die Titel in Freewood-CodexData geprueft.
--   key, de, en, art ("raid" | "key"), Instanz-Schluessel, Fraktion ("A" | "H" | nil), Mindeststufe,
--   final = { Quest-IDs, eine reicht }, item = Item, das man danach hat (zaehlt auch als fertig),
--   extra = zusaetzliche Schritte vor der Endquest: { kind = "item"|"kill"|"rep", id, de, en, rep = Stufe }
-- Forever-eigene Schluessel (zum Beispiel Dalaran) fehlen noch: kommen dazu, wenn die Questfolge bekannt ist.

local ADDON, NS = ...

NS.CompSteps = {
    { key = "MC", de = "Geschmolzener Kern", en = "Molten Core", kind = "raid", inst = "MC", lvl = 55,
      final = { 7848 }, item = nil,
      extra = { { kind = "item", id = 18412, de = "Kernfragment (Schwarzfelstiefen, vor dem Portal)", en = "Core Fragment (Blackrock Depths)" } } },
    { key = "ONY_A", de = "Onyxias Hort (Allianz)", en = "Onyxia's Lair (Alliance)", kind = "raid", inst = "ONY", faction = "A", lvl = 50,
      final = { 6502 }, item = 16309 },
    { key = "ONY_H", de = "Onyxias Hort (Horde)", en = "Onyxia's Lair (Horde)", kind = "raid", inst = "ONY", faction = "H", lvl = 55,
      final = { 6602 }, item = 16309 },
    { key = "BWL", de = "Pechschwingenhort", en = "Blackwing Lair", kind = "raid", inst = "BWL", lvl = 58,
      final = { 7761 },
      extra = { { kind = "item", id = 18987, de = "Befehl von Schwarzfaust (Rüstmeister der Schmetterschilde)", en = "Blackhand's Command (Scarshield Quartermaster)" },
                { kind = "kill", id = 10363, de = "General Drakkisath besiegen, dann sein Mal berühren", en = "Defeat General Drakkisath, then touch his brand" } } },
    { key = "AQ", de = "Tore von Ahn'Qiraj (Zepter des Sandes)", en = "Gates of Ahn'Qiraj (Scepter of the Shifting Sands)", kind = "raid", inst = "AQ40", lvl = 60,
      final = { 8743, 8742 }, item = 21175 },
    { key = "NAXX", de = "Naxxramas", en = "Naxxramas", kind = "raid", inst = "NAXX", lvl = 60,
      final = { 9121, 9122, 9123 },
      extra = { { kind = "rep", id = 529, rep = 6, de = "Argentumdämmerung: wohlwollend (oder mehr)", en = "Argent Dawn: honored (or higher)" } } },
    { key = "UBRS", de = "Siegel des Aufstiegs (Obere Schwarzfelsspitze)", en = "Seal of Ascension (Upper Blackrock Spire)", kind = "key", inst = "BRS", lvl = 55,
      final = { 4743 }, item = 12344 },
    { key = "SCHOLO_A", de = "Skelettschlüssel (Scholomance, Allianz)", en = "Skeleton Key (Scholomance, Alliance)", kind = "key", inst = "SCHOLO", faction = "A", lvl = 55,
      final = { 5505 }, item = 13704 },
    { key = "SCHOLO_H", de = "Skelettschlüssel (Scholomance, Horde)", en = "Skeleton Key (Scholomance, Horde)", kind = "key", inst = "SCHOLO", faction = "H", lvl = 55,
      final = { 5511 }, item = 13704 },
    { key = "BRD", de = "Schattenschmiedeschlüssel (Schwarzfelstiefen)", en = "Shadowforge Key (Blackrock Depths)", kind = "key", inst = "BRD", lvl = 50,
      final = { 3802 }, item = 11000 },
}
