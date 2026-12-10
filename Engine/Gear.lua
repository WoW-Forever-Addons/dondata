local _, ns = ...

---------------------------------------------------------------------------
-- (31.10.2026, Daniel: "a common database under DonData" for judging gear; offen/sonstiges.md "Gemeinsame
-- Ausrüstungsbewertung") One value of an item for the player's class and talent tree, so Geardon's arrow and Questdon's
-- reward glow judge alike (DonDataAPI 3: GearValue, GearCompare, GearWeights).
--
-- Daniel's choices 31.10.2026: stats, armor and weapon DPS in one number; wands by DPS first (stats only when the DPS
-- differs by less than 5 %); ranged weapons of classes other than hunters by their stats (DPS only breaks a tie);
-- the item level only as the last tie-break.
--
-- Sources (checked 31.10.2026, DATENQUELLEN.md):
--   Stat weights: the common ground of levelling and Forever guides (store/analysis/stat_weights.py, 13.10.2026), the
--     same numbers Questdon's Rewards.lua and Geardon's Upgrade.lua carry.
--   Warcraft Tavern, WoW Forever "Stats & Attributes Guide" (warcrafttavern.com/forever/guides/stats/): 14 attack power
--     = 1 weapon DPS; 2 attack power per Strength for warriors, paladins, shamans and druids, 1 for the others; 2 ranged
--     attack power per Agility for hunters; 10 health per Stamina; 2 armor per Agility. (06.12.2026) Since the hotfix
--     of 01.12.2026 15 health per Stamina above 20 Stamina (Blizzard's hotfix list as Icy Veins quotes it, the WT guide
--     now; Daniel's character frame: Stamina 292 "Increases Health by 4100" = (292 - 20) x 15 + 20).
--   warcraft.wiki.gg "Attack power": weapon damage = (weapon DPS + AP / 14) x speed (before 6.0.2).
--   warcraft.wiki.gg "Armor" / "Damage reduction": reduction = A / (A + 400 + 85 L) against attackers of level L up to
--     59, A / (A + 400 + 85 (L + 4.5 (L - 59))) from 60.
--
-- The value, in points of the class's stat weights:
--   stats   Strength, Agility, Stamina, Intellect, Spirit times the weights
--   AP      attack power on the item: one point of AP is worth the Strength weight / AP per Strength (hunters: the
--           Agility weight / 2, their AP is ranged AP); a class whose Strength weight is 0 gets nothing from melee AP
--   DPS     a melee weapon: 14 x the value of one AP (so casters and hunters, Strength weight 0, judge it by stats as
--           before); a hunter's bow, gun or crossbow: 14 x the value of one ranged AP; other ranged weapons and wands
--           count no DPS in the value (wands: see GearCompare)
--   armor   valued as the Stamina it would equal in effective health against a mob of your level: one point of armor
--           raises effective health by H / K, one Stamina by 15 (A + K) / K, so one armor = H / (15 (A + K)) Stamina
--           (H your health, A your armor, K = 400 + 85 L; 15 health per Stamina since 01.12.2026, was 10); times the
--           Stamina weight, times 15 / (the row's hps or 10): (06.12.2026, Daniel: "beim Leveln soll sich nichts
--           verschieben") a set without hps (every non-tank set, the old class weights) counts its Stamina weight per
--           10 health as before, so its armor keeps its old points (H / (15 (A + K)) x 15 / 10 = H / (10 (A + K)));
--           the tank sets (hps = 15) count Stamina as today's 15 health and take armor as it is
---------------------------------------------------------------------------

-- strength, agility, stamina, intellect, spirit by class ID (1 warrior ... 11 druid)
local WEIGHTS = {
  [1] = { 2, 1.5, 1.25, 0, 0.5 }, [2] = { 2, 1.25, 0.5, 0.75, 0.5 }, [3] = { 0, 2, 0.5, 1, 1.25 },
  [4] = { 1.5, 2, 0.75, 0, 0.75 }, [5] = { 0, 0, 1, 1.75, 1.5 }, [7] = { 2, 1.5, 0.5, 1, 0.25 },
  [8] = { 0, 0, 1, 2, 1.5 }, [9] = { 0, 0, 1.5, 1.75, 1.25 }, [11] = { 1.75, 1.75, 0.75, 0.25, 0.5 },
}
-- shamans and druids with most talent points in a caster tree (Elemental, Balance, Restoration)
local CASTER_TREES = { [7] = { [1] = true, [3] = true }, [11] = { [1] = true, [3] = true } }
local CASTER_WEIGHTS = { 0, 0, 0.5, 1.75, 1.25 }
local AP_PER_STR = { [1] = 2, [2] = 2, [7] = 2, [11] = 2 } -- others 1
local HUNTER, WAND_DPS_SHARE = 3, 0.05
-- (06.12.2026) health per Stamina since the hotfix of 01.12.2026 (above 20 Stamina), and what a row of weights without
-- hps counts in (the levelling weights, every non-tank set): see "armor" in the head of the file
local HEALTH_PER_STA, OLD_HEALTH_PER_STA = 15, 10
ns.GEAR_WEIGHTS, ns.GEAR_CASTER_WEIGHTS = WEIGHTS, CASTER_WEIGHTS -- (tests: equal to Questdon's and Geardon's)

---------------------------------------------------------------------------
-- (26.11.2026, Daniel: "den perfekten vergleich meiner upgrade moeglichkeiten", "stat weight in punkten wie bisher")
-- Weights per class AND talent tree, primary and secondary stats, from the current Forever stat priorities of Icy
-- Veins and Warcraft Tavern (store/analysis/stat_weights_forever.py, sources and method there). The secondary stats of
-- an item (hit, crit, spell damage, healing, mp5, defense ...) come from DonData/Data/Gear_Equip.lua (equip spells,
-- language free). Hit and crit are worth a share of your damage (critk, hitk), taken at runtime; hit only up to the
-- cap (8 % melee and ranged, 17 % spells from level 50, 6 % both below; Daniel 26.11. "nach Spielmechanik"). The old class weights above
-- stay as Questdon's and Geardon's own fallback (without DonData) and for the tests.
---------------------------------------------------------------------------
-- AUTO-GENERATED by store/analysis/stat_weights_forever.py (06.12.2026); points per point of a stat, the
-- spec's best primary stat = 2. [class][tree]; tree 0 = no talents yet (the levelling spec). cur: the currency
-- of critk/hitk (1 AP, 2 ranged AP, 3 spell power, 4 healing, 0 fixed hit/crit); agic: Agility per 1 % crit.
-- hps: the health per Stamina a tank row counts in (15 since the hotfix of 01.12.; rows without it 10, their
-- armor keeps its old points). Tree 4: a set chosen by hand only (druid: Bear).
local SPEC_WEIGHTS = {
  [1] = { -- Arms, Fury, Protection
    [0] = { 2, 0, 1.25, 0, 0.25, ap = 1, critk = 1.5, hitk = 1.6, wsk = 0.4, cur = 1, agic = 20 },
    [1] = { 2, 0, 1.25, 0, 0.25, ap = 1, critk = 1.5, hitk = 1.6, wsk = 0.4, cur = 1, agic = 20 },
    [2] = { 2, 0, 1.25, 0, 0.25, ap = 1, critk = 1.5, hitk = 1.6, wsk = 0.4, cur = 1, agic = 20 },
    [3] = { 1, 1.25, 2, 0, 0.25, ap = 0.467, hp5 = 2, def = 2.187, dodge = 16, parry = 16, block = 6.667, bv = 0.4, hit = 13.333, crit = 6.667, hps = 15 },
  },
  [2] = { -- Holy, Protection, Retribution
    [0] = { 2, 0, 0.5, 0.5, 0.25, ap = 1, sd = 2, sd_holy = 2, mp5 = 1, critk = 1.1, hitk = 1.2, wsk = 0.4, ssh = 0.44, cur = 1, agic = 20 },
    [1] = { 0, 0, 0.5, 2, 1, heal = 2.222, mp5 = 3.111, critk = 0.8, cur = 4 },
    [2] = { 0.5, 0.75, 2, 0.5, 0.25, sd = 1.6, sd_holy = 1.6, mp5 = 0.8, hp5 = 2, def = 2.827, dodge = 16, parry = 16, block = 6.667, bv = 0.4, hit = 10.667, shit = 5.333, hps = 15 },
    [3] = { 2, 0, 0.5, 0.5, 0.25, ap = 1, sd = 2, sd_holy = 2, mp5 = 1, critk = 1.1, hitk = 1.2, wsk = 0.4, ssh = 0.44, cur = 1, agic = 20 },
  },
  [3] = { -- Beast Mastery, Marksmanship, Survival
    [0] = { 0, 1.75, 0.5, 1, 0.25, rap = 0.912, mp5 = 1.095, critk = 1.2, hitk = 1.3, cur = 2, agic = 53 },
    [1] = { 0, 1.75, 0.5, 1, 0.25, rap = 0.912, mp5 = 1.095, critk = 1.2, hitk = 1.3, cur = 2, agic = 53 },
    [2] = { 0, 1.75, 0.5, 1, 0.25, rap = 0.912, mp5 = 1.095, critk = 1.2, hitk = 1.3, cur = 2, agic = 53 },
    [3] = { 0, 1.75, 0.5, 1, 0.5, rap = 0.912, mp5 = 1.095, critk = 1.2, hitk = 1.3, cur = 2, agic = 53 },
  },
  [4] = { -- Assassination, Combat, Subtlety
    [0] = { 1.5, 1.5, 0.75, 0, 0.5, ap = 1.559, critk = 1, hitk = 1.3, wsk = 0.4, cur = 1, agic = 29 },
    [1] = { 1.5, 1.5, 0.75, 0, 0.5, ap = 1.559, critk = 1, hitk = 1.3, wsk = 0.4, cur = 1, agic = 29 },
    [2] = { 1.5, 1.5, 0.75, 0, 0.5, ap = 1.559, critk = 1, hitk = 1.3, wsk = 0.4, cur = 1, agic = 29 },
    [3] = { 1.5, 1.5, 0.75, 0, 0.5, ap = 1.559, critk = 1, hitk = 1.3, wsk = 0.6, cur = 1, agic = 29 },
  },
  [5] = { -- Discipline, Holy, Shadow
    [0] = { 0, 0, 1, 2, 1.75, sd = 5, sd_shadow = 5, mp5 = 4, pen = 3, critk = 0.5, hitk = 1, cur = 3 },
    [1] = { 0, 0, 1, 2, 1.75, heal = 2.857, mp5 = 4.571, critk = 0.4, cur = 4 },
    [2] = { 0, 0, 1, 2, 2, heal = 3.077, mp5 = 4.615, critk = 0.5, cur = 4 },
    [3] = { 0, 0, 1, 2, 1.75, sd = 5, sd_shadow = 5, mp5 = 4, pen = 3, critk = 0.5, hitk = 1, cur = 3 },
  },
  [7] = { -- Elemental, Enhancement, Restoration
    [0] = { 2, 0, 0.5, 1.5, 0.25, ap = 1, sd = 0.3, sd_nature = 0.3, mp5 = 1, critk = 1.1, hitk = 1.2, wsk = 0.4, cur = 1, agic = 20 },
    [1] = { 0, 0, 0.5, 2, 0.75, sd = 4.444, sd_nature = 4.444, mp5 = 3.556, critk = 1, hitk = 1, cur = 3 },
    [2] = { 2, 0, 0.5, 1.5, 0.25, ap = 1, sd = 0.3, sd_nature = 0.3, mp5 = 1, critk = 1.1, hitk = 1.2, wsk = 0.4, cur = 1, agic = 20 },
    [3] = { 0, 0, 0.5, 2, 1.75, heal = 3.333, mp5 = 4.333, critk = 0.8, cur = 4 },
  },
  [8] = { -- Arcane, Fire, Frost
    [0] = { 0, 0, 1, 2, 1.25, sd = 4.444, sd_frost = 4.444, mp5 = 4.444, critk = 0.9, hitk = 1, cur = 3 },
    [1] = { 0, 0, 1, 2, 1.5, sd = 3.333, sd_arcane = 3.333, mp5 = 3, critk = 0.5, hitk = 1, cur = 3 },
    [2] = { 0, 0, 1, 2, 1.75, sd = 4.444, sd_fire = 4.444, mp5 = 4, critk = 0.9, hitk = 1, cur = 3 },
    [3] = { 0, 0, 1, 2, 1.25, sd = 4.444, sd_frost = 4.444, mp5 = 4.444, critk = 0.9, hitk = 1, cur = 3 },
  },
  [9] = { -- Affliction, Demonology, Destruction
    [0] = { 0, 0, 1.5, 2, 1.25, sd = 6.667, sd_shadow = 6.667, mp5 = 4, pen = 2, critk = 0.5, hitk = 1, cur = 3 },
    [1] = { 0, 0, 1.5, 2, 1.25, sd = 6.667, sd_shadow = 6.667, mp5 = 4, pen = 2, critk = 0.5, hitk = 1, cur = 3 },
    [2] = { 0, 0, 1.5, 2, 1.25, sd = 6.667, sd_shadow = 6.667, mp5 = 4, pen = 2, critk = 0.5, hitk = 1, cur = 3 },
    [3] = { 0, 0, 1.5, 2, 1.25, sd = 6.667, sd_fire = 4.467, sd_shadow = 2.2, mp5 = 4, pen = 10.667, critk = 0.9, hitk = 1, cur = 3 },
  },
  [11] = { -- Balance, Feral, Restoration, Bear
    [0] = { 2, 1, 0.75, 0.25, 0.25, ap = 1, def = 0.3, dodge = 4, critk = 1.1, hitk = 1.3, wsk = 0.4, cur = 1, agic = 20 },
    [1] = { 0, 0, 0.75, 2, 1, sd = 4.444, sd_nature = 2.667, sd_arcane = 1.778, mp5 = 3.556, critk = 1, hitk = 1, cur = 3 },
    [2] = { 2, 1, 0.75, 0.25, 0.25, ap = 1, def = 0.3, dodge = 4, critk = 1.1, hitk = 1.3, wsk = 0.4, cur = 1, agic = 20 },
    [3] = { 0, 0, 0.75, 2, 2, heal = 3.333, mp5 = 4.333, critk = 0.3, cur = 4 },
    [4] = { 1, 1.25, 2, 0, 0.25, ap = 0.467, hp5 = 2, def = 2.2, dodge = 16, hit = 13.333, crit = 6.667, hps = 15 },
  },
}
ns.GEAR_SPEC_WEIGHTS = SPEC_WEIGHTS -- (tests)
-- hit caps (26.11.2026, Daniel chose "nach Spielmechanik"): from level 50 against bosses (+3 levels) 8 % melee and
-- ranged, 17 % spells; below 50 against mobs up to 2 levels above you 6 % both (Icy Veins: spells miss 4 % at equal
-- level, 5 % +1, 6 % +2, 17 % +3; melee 5 %, about 6 % at +2, 8 % at +3; Method.gg the same)
local HIT_CAP, SPELL_HIT_CAP, LOW_LEVEL, LOW_HIT_CAP, LOW_SPELL_HIT_CAP = 8, 17, 50, 6, 6

local STAT_KEYS = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT",
  "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT" }
-- (28.11.2026, Daniel with "Deep Ritual Girdle", item 274653: its +6 spell damage did not count) Forever's new items
-- (about 6000 pieces of gear, IDs from 202254) are not in the client's static tables at all (ItemSparse, ItemXItemEffect
-- of build 1.60.1.71139 do not list them; the server sends them), so Data/Gear_Equip.lua cannot know their equip
-- effects. The game names them as item stats instead (Blizzard's own comparison shows "+16 Spell Healing, +6 Spell
-- Damage"): these keys of GetItemStats fill what the table does not have, per key the larger of both (the same bonus,
-- whichever names it). Key names checked against the client's GlobalStrings (wago.tools, same build). Only stats in
-- plain points, and as ratings hit, crit, defense, dodge, parry and block (LIVE_PER_PERCENT below).
local LIVE_KEYS = {
  heal = { "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "ITEM_MOD_SPELL_POWER_SHORT" },
  sd = { "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", "ITEM_MOD_SPELL_POWER_SHORT" },
  sd_holy = { "ITEM_MOD_HOLY_DAMAGE_DONE_SHORT" }, sd_fire = { "ITEM_MOD_FIRE_DAMAGE_DONE_SHORT" },
  sd_nature = { "ITEM_MOD_NATURE_DAMAGE_DONE_SHORT" }, sd_frost = { "ITEM_MOD_FROST_DAMAGE_DONE_SHORT" },
  sd_shadow = { "ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT" }, sd_arcane = { "ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT" },
  mp5 = { "ITEM_MOD_POWER_REGEN0_SHORT", "ITEM_MOD_MANA_REGENERATION_SHORT" },
  hp5 = { "ITEM_MOD_HEALTH_REGEN_SHORT", "ITEM_MOD_HEALTH_REGENERATION_SHORT" },
  bv = { "ITEM_MOD_BLOCK_VALUE_SHORT" }, pen = { "ITEM_MOD_SPELL_PENETRATION_SHORT" },
  hit = { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_RANGED_RATING_SHORT" },
  shit = { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_SPELL_RATING_SHORT" },
  crit = { "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_RANGED_RATING_SHORT" },
  scrit = { "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_SPELL_RATING_SHORT" },
  def = { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" }, dodge = { "ITEM_MOD_DODGE_RATING_SHORT" },
  parry = { "ITEM_MOD_PARRY_RATING_SHORT" }, block = { "ITEM_MOD_BLOCK_RATING_SHORT" },
}
-- (28.11.2026, Daniel with the rewards of "A Bit of Wet Work": Naga Scale Spaulders and Theramore Defender's Gauntlets
-- 279825 shown as worse, their hit and crit did not count) Hit and crit of the new items come as a rating; the table
-- and the weights count percent. Daniel's dump of GetItemStats: ITEM_MOD_HIT_RATING_SHORT 8 on "Improves your chance to
-- hit by 0.8%", ITEM_MOD_CRIT_RATING_SHORT 7 on "... critical strike by 0.5%": 10 rating per 1 % hit, 14 per 1 % crit.
-- The plain rating counts for melee, ranged and spells (Forever joins them, docs/STATS_FOREVER.md); the keys for one
-- kind only are taken at the same rate (not seen on an item yet).
-- (28.11.2026 later, Daniel: "prüf das doch") The rates are the client's own game table gametables/combatratings.txt
-- (file 1391669 of build 1.60.1.71139, via wago.tools): rating per 1 %, the same on every level from 1 to 60 (no
-- scaling by level; combatratingsmultbyilvl.txt is 1 for every item level up to 120): hit 10 (melee, ranged, spell),
-- crit 14 (all three), dodge 12, parry 15, block 5; defense 1 rating = 1 point of defense skill, which is what the
-- table and the weights count already. The dump confirms hit and crit; that the game names defense, dodge, parry and
-- block of a new item under these keys is not seen in a dump yet (key names from GlobalStrings).
local LIVE_PER_PERCENT = { hit = 10, shit = 10, crit = 14, scrit = 14, dodge = 12, parry = 15, block = 5 }
local WEAPON, WAND = 2, 19
local RANGED_SUB = { [2] = true, [3] = true, [16] = true, [18] = true } -- bow, gun, thrown, crossbow

local function ClassID()
  local ok, _, _, id = pcall(UnitClass, "player")
  return ok and ns.Num(id) or nil
end
-- (06.12.2026, Daniel switched his second talent set to Protection: "müsste jetzt nicht andere werte wie def etc
-- wichtiger sein?"; his /run in the game: GetTalentTabInfo and GetActiveTalentGroup are nil on Forever,
-- C_SpecializationInfo.GetSpecialization() gives 1 with IsSpecSelectionEnabled false) the points of each tree from
-- C_SpecializationInfo.GetSpecializationInfo (7th value pointsSpent, of the active talent set); a spec the game lets
-- you choose only where it does; GetTalentTabInfo for older clients.
-- (06.12.2026, Daniel's /run on Forever: C_ClassTalents.GetActiveConfigID() gives a config "Paladin" with ONE trait tree
-- (1100, 51 points spent), no subTreeID; the classic three trees stand side by side in it: his points in two bands of
-- posX, 5020 to 6820 and 9080 to 10880) the three trees are the columns between the two widest gaps of posX over all
-- nodes of the tree, left to right tree 1 to 3 (the game's order); the tree with the most purchased ranks wins.
local function TraitTree()
  local ct, tr = rawget(_G, "C_ClassTalents"), rawget(_G, "C_Traits")
  if type(ct) ~= "table" or type(tr) ~= "table" or type(ct.GetActiveConfigID) ~= "function"
    or type(tr.GetConfigInfo) ~= "function" or type(tr.GetTreeNodes) ~= "function" or type(tr.GetNodeInfo) ~= "function" then
    return nil
  end
  local ok, cfg = pcall(ct.GetActiveConfigID)
  if not ok or cfg == nil then return nil end
  local ok2, info = pcall(tr.GetConfigInfo, cfg)
  local trees = ok2 and type(info) == "table" and info.treeIDs or nil
  if type(trees) ~= "table" or #trees ~= 1 then return nil end
  local ok3, nodes = pcall(tr.GetTreeNodes, trees[1])
  if not ok3 or type(nodes) ~= "table" then return nil end
  local xs, got = {}, {}
  for _, n in ipairs(nodes) do
    local okN, ni = pcall(tr.GetNodeInfo, cfg, n)
    local x = okN and type(ni) == "table" and ns.Num(ni.posX) or nil
    if x then
      xs[#xs + 1] = x
      local r = ns.Num(ni.ranksPurchased) or 0
      if r > 0 then got[#got + 1] = { x, r } end
    end
  end
  if #got == 0 or #xs < 3 then return nil end
  table.sort(xs)
  local g1, g2 -- the indexes after the widest and the second widest gap
  for i = 2, #xs do
    local g = xs[i] - xs[i - 1]
    if not g1 or g > xs[g1] - xs[g1 - 1] then g2, g1 = g1, i
    elseif not g2 or g > xs[g2] - xs[g2 - 1] then g2 = i end
  end
  if not (g1 and g2) or xs[g2] - xs[g2 - 1] <= 0 then return nil end
  local cut1, cut2 = xs[math.min(g1, g2)], xs[math.max(g1, g2)] -- the first x of tree 2 and of tree 3
  local sum = { 0, 0, 0 }
  for _, p in ipairs(got) do
    local t = (p[1] < cut1 and 1) or (p[1] < cut2 and 2) or 3
    sum[t] = sum[t] + p[2]
  end
  local best, bestN = nil, 0
  for i = 1, 3 do if sum[i] > bestN then best, bestN = i, sum[i] end end
  return best
end
ns.GearTraitTree = TraitTree
local function SpecTree(classID)
  local si = rawget(_G, "C_SpecializationInfo")
  if type(si) ~= "table" then return TraitTree() end
  if type(si.IsSpecSelectionEnabled) == "function" and type(si.GetSpecialization) == "function" and classID then
    local ok, on = pcall(si.IsSpecSelectionEnabled, classID)
    if ok and on == true then
      local ok2, s = pcall(si.GetSpecialization)
      s = ok2 and ns.Num(s) or nil
      if s and s >= 1 and s <= 3 then return s end
    end
  end
  local trait = TraitTree()
  if trait then return trait end
  if type(si.GetSpecializationInfo) ~= "function" then return nil end
  local best, bestN = nil, 0
  for i = 1, 3 do
    local ok, _, _, _, _, _, _, pts = pcall(si.GetSpecializationInfo, i)
    local n = ok and ns.Num(pts) or nil
    if n and n > bestN then best, bestN = i, n end
  end
  return best
end
ns.GearSpecTree = SpecTree
-- (06.12.2026, Daniel: "es sollte auch möglich sein, dass ich meinen aktiven stat weight z.b. mit einem klick auf holy
-- ändern kann") the tree chosen by hand (Geardon, DonDataAPI 6 SetGearTree), ahead of the detection; nil = by talents
local chosen
local function AutoTree()
  local spec = SpecTree(ClassID())
  if spec then return spec end
  local fn = rawget(_G, "GetTalentTabInfo")
  if type(fn) ~= "function" then return 0 end
  local best, bestN = 0, 0
  for i = 1, 3 do
    local ok, _, _, a, _, b = pcall(fn, i)
    local n = ok and (ns.Num(a) or ns.Num(b)) or nil
    if n and n > bestN then best, bestN = i, n end
  end
  return best
end
local function Tree() return chosen or AutoTree() end
ns.GearAutoTree = AutoTree

-- The weights for a class and tree (default: the player's), and the class ID.
-- (Kritikrunde) the player's are kept until level, talents, health, armor or gear change (Geardon asks for every bag item)
local mine = {}
local function Forget() mine.w, mine.class, mine.armorSta, mine.dmg, mine.hit, mine.worn = nil, nil, nil, nil, nil, nil end
if ns.On then
  local function OnEvent(_, unit) if unit == nil or unit == "player" then Forget() end end
  for _, e in ipairs({ "PLAYER_LEVEL_UP", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "PLAYER_EQUIPMENT_CHANGED",
      "PLAYER_ENTERING_WORLD" }) do
    ns.On(e, OnEvent)
  end
  -- (06.12.2026) the other talent set (ACTIVE_TALENT_GROUP_CHANGED hands over numbers, not a unit)
  for _, e in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_UPDATED",
      "ACTIVE_COMBAT_CONFIG_CHANGED", "TRAIT_TREE_CURRENCY_INFO_UPDATED" }) do
    ns.On(e, function() Forget() end)
  end
  -- (21.11.2026, Ruckler) health and resistances of the player only (ns.OnPlayerUnit, Core.lua), not of every unit
  for _, e in ipairs({ "UNIT_MAXHEALTH", "UNIT_RESISTANCES" }) do
    if ns.OnPlayerUnit then ns.OnPlayerUnit(e, OnEvent) else ns.On(e, OnEvent) end
  end
end
-- (26.11.2026) the weights of the class and talent tree (SPEC_WEIGHTS; tree 0, no talents yet: the levelling spec)
-- (26.11.2026, Daniel: "Die stateweight sollten auch in den optionen einstellbar sein ähnlich wie bei pawn") your own
-- weights for the spec you play, set by Geardon's options (DonDataAPI 5 SetGearOverrides): { class, tree, values }.
-- Values in points as the options show them: str agi sta int spi (agi: the whole worth of a point, its crit included),
-- hit crit shit scrit (per 1 %: fixed instead of the share of your damage), dps (per 1 weapon DPS), and the other keys
-- of SPEC_WEIGHTS. Only for the player's own class and tree; not kept here (Geardon keeps them).
-- (06.12.2026) one set per class and tree ("<class>:<tree>"), so a second set (Geardon's tooltip) has its own numbers too
local overrides = {}
local function OverrideKey(class, tree) return tostring(tonumber(class)) .. ":" .. tostring(tonumber(tree) or 0) end
local PRIMARY_INDEX = { str = 1, agi = 2, sta = 3, int = 4, spi = 5 }
local FIX = { hit = "hitFix", crit = "critFix", shit = "shitFix", scrit = "scritFix", dps = "dpsFix" }
local function Merge(w, o)
  local c = {}
  for k, v in pairs(w) do c[k] = v end
  for k, v in pairs(o) do
    v = tonumber(v)
    if v then
      if PRIMARY_INDEX[k] then
        c[PRIMARY_INDEX[k]] = v
        if k == "agi" then c.agic = 0 end -- the whole worth: no crit added at runtime
      elseif FIX[k] then
        c[FIX[k]] = v
      else
        c[k] = v
      end
    end
  end
  return c
end
function ns.GearSetOverrides(class, tree, values)
  local key = OverrideKey(class, tree)
  if type(values) == "table" and next(values) ~= nil then overrides[key] = values else overrides[key] = nil end
  Forget()
end
-- (06.12.2026) the manual tree: 0 to 3, or nil for the detection; (06.12.2026, Daniel: a bear set) 4 where the class has
-- a set 4 (druid: Bear), which the talents never give
function ns.GearSetTree(tree)
  tree = tonumber(tree)
  if tree and (tree < 0 or tree > 4 or tree ~= math.floor(tree)) then tree = nil end
  if tree == 4 then
    local spec = SPEC_WEIGHTS[ClassID() or -1]
    if not (spec and spec[4]) then tree = nil end
  end
  chosen = tree
  Forget()
end
function ns.GearChosenTree() return chosen end

function ns.GearWeights(class, tree)
  if class == nil and tree == nil and mine.w then return mine.w, mine.class end
  local c = class or ClassID()
  if not c then return nil end
  local t = tree or Tree()
  local spec = SPEC_WEIGHTS[c]
  local w = spec and (spec[t] or spec[0]) or WEIGHTS[c]
  local own = class == nil and tree == nil and overrides[OverrideKey(c, t)]
  if own then w = Merge(w, own) end
  -- events reach the engine only after login: the tree is kept only once the game names one (or before level 10)
  if class == nil and tree == nil and (t ~= 0 or (ns.Num(ns.Value(UnitLevel, "player")) or 1) < 10) then
    mine.w, mine.class = w, c
  end
  return w, c
end
-- the player's class and talent tree as the weights take them
function ns.GearSpec() return ClassID(), Tree() end
-- (06.12.2026) the weights of one tree of the player's class, with your own numbers for that tree (a second set)
function ns.GearWeightsFor(tree)
  local c = ClassID()
  tree = tonumber(tree)
  if not c or not tree then return nil end
  if tree == Tree() then return ns.GearWeights() end
  local w = ns.GearWeights(c, tree)
  local own = w and overrides[OverrideKey(c, tree)]
  if own then w = Merge(w, own) end
  return w, c
end

---------------------------------------------------------------------------
-- What an item carries, read once per link (item stats do not change): a flat table of numbers, kept up to 400 links.
---------------------------------------------------------------------------
local cache, cacheN = {}, 0
local NOEQ = {}
local ARMOR_PAT, DPS_PAT
local function Pattern(t) return "^" .. t:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%[sd]", "([%%d%%.,]+)") .. "$" end
local function TipNumbers(link)
  local tip = C_TooltipInfo and C_TooltipInfo.GetHyperlink
  if type(tip) ~= "function" then return nil, nil end
  ARMOR_PAT = ARMOR_PAT or Pattern(type(ARMOR_TEMPLATE) == "string" and ARMOR_TEMPLATE or "%s Armor")
  DPS_PAT = DPS_PAT or Pattern(type(DPS_TEMPLATE) == "string" and DPS_TEMPLATE or "(%s damage per second)")
  local ok, data = pcall(tip, link)
  local armor, dps
  for _, line in ipairs(ok and type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
    local txt = type(line) == "table" and line.leftText
    if type(txt) == "string" then
      local a = txt:match(ARMOR_PAT)
      if a then armor = ns.Num(tonumber((a:gsub("[,%.]", "")))) end
      local d = txt:match(DPS_PAT)
      if d then dps = ns.Num(tonumber((d:gsub(",", ".")))) end
    end
  end
  return armor, dps
end

local function Read(link)
  local c = cache[link]
  if c then return c end
  local fn = (C_Item and C_Item.GetItemStats) or rawget(_G, "GetItemStats")
  local ok, st = false, nil
  if type(fn) == "function" then ok, st = pcall(fn, link) end
  if not ok or type(st) ~= "table" then return nil end -- not loaded yet: unknown, not cached
  local instant = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  local iok, _, _, _, equipLoc, _, classID, sub
  if type(instant) == "function" then iok, _, _, _, equipLoc, _, classID, sub = pcall(instant, link) end
  if not iok then equipLoc, classID, sub = nil, nil, nil end
  local info = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo") or function() end
  local lok, name, _, _, ilvl = pcall(info, link)
  c = {}
  for i, key in ipairs(STAT_KEYS) do c[i] = ns.Num(st[key]) or 0 end
  c.ap = ns.Num(st.ITEM_MOD_ATTACK_POWER_SHORT) or 0
  c.rap = ns.Num(st.ITEM_MOD_RANGED_ATTACK_POWER_SHORT) or 0
  c.armor = ns.Num(st.RESISTANCE0_NAME) or 0
  c.dps = ns.Num(st.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) or 0
  classID, sub = ns.Num(classID), ns.Num(sub)
  c.weapon = classID == WEAPON
  c.wand = c.weapon and sub == WAND
  c.ranged = c.weapon and (RANGED_SUB[sub or -1] or equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_RANGEDRIGHT"
    or equipLoc == "INVTYPE_THROWN") and not c.wand or false
  if (c.armor == 0 and not c.weapon) or (c.weapon and c.dps == 0) then
    local a, d = TipNumbers(link)
    if c.armor == 0 and a then c.armor = a end
    if c.weapon and c.dps == 0 and d then c.dps = d end
  end
  c.thrown = c.weapon and (sub == 16 or equipLoc == "INVTYPE_THROWN")
  -- (26.11.2026) the equip effects (Data/Gear_Equip.lua); attack power the larger of the game's and the table's (the
  -- same bonus, whichever names it)
  local id = tonumber(link:match("item:(%d+)"))
  local eq = id and ns.GEAR_EQUIP and ns.GEAR_EQUIP[id] or NOEQ
  -- (28.11.2026) what the game names as item stats and the table does not have (LIVE_KEYS); the table's row is copied
  local live
  for key, names in pairs(LIVE_KEYS) do
    local v = 0
    for _, n in ipairs(names) do v = math.max(v, ns.Num(st[n]) or 0) end
    v = v / (LIVE_PER_PERCENT[key] or 1)
    if v > (eq[key] or 0) then
      if not live then
        live = {}
        for k, x in pairs(eq) do live[k] = x end
      end
      live[key] = v
    end
  end
  eq = live or eq
  c.eq = eq
  c.ap = math.max(c.ap, eq.ap or 0)
  c.rap = math.max(c.rap, eq.rap or 0)
  c.ilvl = lok and ns.Num(ilvl) or 0
  -- (Kritikrunde) unknown until the client knows the item: stats read before that may still be empty
  if not (lok and type(name) == "string") then return nil end
  if cacheN >= 400 then cache, cacheN = {}, 0 end
  cache[link], cacheN = c, cacheN + 1
  return c
end
function ns.GearClearCache() cache, cacheN = {}, 0 Forget() end -- (tests)

-- What one point of armor is worth in Stamina for the player now (see the head of the file).
function ns.GearArmorStamina(level, health, armor)
  if level == nil and health == nil and armor == nil and mine.armorSta then return mine.armorSta end
  local own = level == nil and health == nil and armor == nil
  level = level or ns.Num(ns.Value(UnitLevel, "player")) or 1
  health = health or ns.Num(ns.Value(UnitHealthMax, "player"))
  if armor == nil then
    local ok, _, eff = pcall(UnitArmor or function() end, "player")
    armor = ok and ns.Num(eff) or 0
  end
  local L = level < 60 and level or level + 4.5 * (level - 59)
  local K = 400 + 85 * L
  local known = health and health > 0
  if not known then health = 20 * level + 40 end -- the client did not say: about a levelling character
  local v = health / (HEALTH_PER_STA * (armor + K))
  if own and known then mine.armorSta = v end
  return v
end

---------------------------------------------------------------------------
-- (26.11.2026) What hit and crit are worth to the player now, and how much hit they have. Kept like the weights (Forget).
---------------------------------------------------------------------------
local SCHOOLS = { 2, 3, 4, 5, 6, 7 } -- holy, fire, nature, frost, shadow, arcane (GetSpellBonusDamage)
local function Call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c
end
local function Level() return ns.Num(ns.Value(UnitLevel, "player")) or 1 end
-- the DPS of the weapon worn in an inventory slot (16 main hand, 18 ranged), 0 without
local function WornDPS(slot)
  local link = Call(GetInventoryItemLink, "player", slot)
  if type(link) ~= "string" then return 0 end
  local c = Read(link)
  return c and c.dps or 0
end
-- your damage in the spec's currency (cur 1 AP, 2 ranged AP, 3 spell power, 4 healing), see the head of the file
-- (10.12.2026, Daniel with Blackstone Ring: the second line "Retribution +28 %" while Protection was in use, -7 % with
-- Retribution in use) kept per currency: before, the active tree's damage was kept and handed to every tree, so a tree
-- whose hit and crit go by damage (Retribution) got the 1 of a tree with fixed numbers (Protection), and crit and hit
-- counted almost nothing in the second line
function ns.GearDamage(cur, level)
  local w = ns.GearWeights()
  cur = cur or (w and w.cur) or 0
  if level == nil and mine.dmg and mine.dmg[cur] then return mine.dmg[cur] end
  level = level or Level()
  local d = 0
  if cur == 1 then
    local base, pos, neg = Call(UnitAttackPower, "player")
    d = 14 * WornDPS(16) + (ns.Num(base) or 0) + (ns.Num(pos) or 0) + (ns.Num(neg) or 0)
  elseif cur == 2 then
    local base, pos, neg = Call(UnitRangedAttackPower, "player")
    d = 14 * WornDPS(18) + (ns.Num(base) or 0) + (ns.Num(pos) or 0) + (ns.Num(neg) or 0)
  elseif cur == 3 then
    local sp = 0
    for _, school in ipairs(SCHOOLS) do sp = math.max(sp, ns.Num(Call(rawget(_G, "GetSpellBonusDamage"), school)) or 0) end
    d = 8 * level + sp
  elseif cur == 4 then
    d = 10 * level + (ns.Num(Call(rawget(_G, "GetSpellBonusHealing"))) or 0)
  end
  d = math.max(d, 1)
  if level == Level() then
    mine.dmg = mine.dmg or {}
    mine.dmg[cur] = d
  end
  return d
end
-- (26.11.2026) talents with spell hit for one school only: the game's spell hit (GetSpellHitModifier) leaves them out,
-- they are "spell modifiers" (aura 107, misc 16, SpellEffect of the client build 71037). Hit talents for all attacks or
-- all spells are plain hit auras (54, 55: Precision, Suppression, Tidal Focus, Surefooted, Nature's Reach, Nature's
-- Guidance, the dwarves' Artisan's Precision) and in the game's numbers already. The value is the talent's whole worth;
-- with fewer ranks learned it counts by rank (talent found by its icon), else in full while the spell is known.
local SCHOOL_HIT_TALENTS = {
  shadow = { { 15260, 5 } },           -- Shadow Focus (priest, Shadow)
  arcane = { { 11222, 2 } },           -- Arcane Focus (mage, Arcane)
  holy = { { 1309957, 18 }, { 1310904, 8 } }, -- Holy Precision (priest), Divine Precision (paladin)
}
local function TalentShare(spellID)
  local tex = Call(rawget(_G, "GetSpellTexture"), spellID)
  if not tex and C_Spell and C_Spell.GetSpellTexture then tex = Call(C_Spell.GetSpellTexture, spellID) end
  local info, tabs = rawget(_G, "GetTalentInfo"), ns.Num(Call(rawget(_G, "GetNumTalentTabs"))) or 0
  if tex and type(info) == "function" then
    for tab = 1, tabs do
      for i = 1, ns.Num(Call(rawget(_G, "GetNumTalents"), tab)) or 0 do
        local ok, _, icon, _, _, rank, maxRank = pcall(info, tab, i)
        if ok and icon == tex and ns.Num(maxRank) and maxRank > 0 then return (ns.Num(rank) or 0) / maxRank end
      end
    end
  end
  local known = Call(rawget(_G, "IsPlayerSpell"), spellID)
  return known and 1 or 0
end
-- the school a caster's weights favour (sd_<school> highest), nil for none
local function MainSchool(w)
  local best, bestV
  for _, school in ipairs({ "holy", "fire", "nature", "frost", "shadow", "arcane" }) do
    local v = w and w["sd_" .. school] or 0
    if v > 0 and (not bestV or v > bestV) then best, bestV = school, v end
  end
  return best
end
function ns.GearSchoolTalentHit(school)
  local h = 0
  for _, t in ipairs(SCHOOL_HIT_TALENTS[school or ""] or {}) do h = h + t[2] * TalentShare(t[1]) end
  return h
end

-- the hit you have now in percent, as Forever's character frame counts it (PaperDollFrame_SetHitChance: the rating's
-- bonus plus GetHitModifier, GetRangedHitModifier, GetSpellHitModifier): melee, spells, ranged
local function PlayerHit()
  if mine.hit then return mine.hit[1], mine.hit[2], mine.hit[3] end
  local melee = ns.Num(Call(rawget(_G, "GetHitModifier"))) or 0
  local spell = ns.Num(Call(rawget(_G, "GetSpellHitModifier"))) or 0
  local ranged = ns.Num(Call(rawget(_G, "GetRangedHitModifier"))) or melee
  local bonus = rawget(_G, "GetCombatRatingBonus")
  if type(bonus) == "function" then
    melee = melee + (ns.Num(Call(bonus, rawget(_G, "CR_HIT_MELEE") or 6)) or 0)
    ranged = ranged + (ns.Num(Call(bonus, rawget(_G, "CR_HIT_RANGED") or 7)) or 0)
    spell = spell + (ns.Num(Call(bonus, rawget(_G, "CR_HIT_SPELL") or 8)) or 0)
  end
  -- spell hit of the school talents for your spec's main school
  local w = ns.GearWeights()
  if w and (w.cur == 3) then spell = spell + ns.GearSchoolTalentHit(MainSchool(w)) end
  mine.hit = { melee, spell, ranged }
  return melee, spell, ranged
end
-- your hit of the kind the weights count (spells for casters and healers, ranged for hunters)
local function HitOfKind(w)
  local melee, spell, ranged = PlayerHit()
  if w.cur == 3 or w.cur == 4 then return spell end
  if w.cur == 2 then return ranged end
  return melee
end
ns.GearPlayerHit = PlayerHit
-- the caps for your level (see HIT_CAP): melee and spells, then how far hit above them still counts a little (soft)
-- (26.11.2026, Daniel: "wäre bei zaubern nicht mehr als 6% sinnvoll? wenn sie nachher 17 brauchen?", gewählt "Teilweise
-- bis 17 %") below level 50 hit counts in full up to 6 %, then a third (SOFT_SHARE) up to the level 50 caps (8 %, 17 %):
-- it does nothing against mobs now, but bosses from level 50 need it
local SOFT_SHARE = 1 / 3
function ns.GearHitCaps(level)
  if (level or Level()) < LOW_LEVEL then return LOW_HIT_CAP, LOW_SPELL_HIT_CAP, HIT_CAP, SPELL_HIT_CAP end
  return HIT_CAP, SPELL_HIT_CAP, HIT_CAP, SPELL_HIT_CAP
end
-- percent of hit that counts: in full up to cap, SOFT_SHARE between cap and soft, nothing above (have: your hit without it)
local function HitCounted(hit, have, cap, soft)
  if hit <= 0 then return 0 end
  local full = math.max(0, math.min(hit, cap - have))
  local from = math.max(have, cap)
  local part = math.max(0, math.min(have + hit, soft) - from)
  return full + part * SOFT_SHARE
end
ns.GearHitCounted = HitCounted
-- links you wear (to know whether an item's hit is part of PlayerHit already)
local function Worn()
  if mine.worn then return mine.worn end
  local t = {}
  for slot = 1, 19 do
    local link = Call(GetInventoryItemLink, "player", slot)
    if type(link) == "string" then t[link] = true end
  end
  mine.worn = t
  return t
end
-- the points of 1 % hit and 1 % crit for the weights w (spell or physical by the spec), and whether spells count
-- (26.11.) your own fixed numbers from the options win (hitFix ... from ns.GearSetOverrides)
local function HitCrit(w, dmgCur)
  if (w.cur or 0) == 0 then return w.hitFix or w.hit or 0, w.critFix or w.crit or 0, w.shitFix or w.shit or 0 end
  local per = w.cur == 1 and w.ap or w.cur == 2 and w.rap or w.cur == 3 and w.sd or w.heal or 0
  local d = (dmgCur or ns.GearDamage(w.cur)) / 100 * per
  local hitP, critP = (w.hitk or 0) * d, (w.critk or 0) * d
  if w.cur == 3 or w.cur == 4 then
    return w.shitFix or hitP, w.scritFix or critP, 0
  end
  return w.hitFix or hitP, w.critFix or critP, 0
end

-- (26.11.2026) the weights of your spec in points as Geardon's options show them: the five primary stats (Agility with
-- its crit), hit and crit per 1 % (worth now, from your damage), dps per 1 weapon DPS, and the other keys. Without your
-- own numbers (the defaults of the spec), and with them. nil while the class is unknown.
local SHOWN = { "ap", "rap", "sd", "sd_holy", "sd_fire", "sd_nature", "sd_frost", "sd_shadow", "sd_arcane", "heal", "mp5",
  "hp5", "def", "dodge", "parry", "block", "bv", "wskill", "pen" }
function ns.GearShownWeights(own, tree)
  local c, t = ClassID(), tonumber(tree) or Tree()
  if not c then return nil end
  local spec = SPEC_WEIGHTS[c]
  local base = spec and (spec[t] or spec[0]) or WEIGHTS[c]
  local w = own and ns.GearWeightsFor(t) or base
  if not w then return nil end
  local out = { str = w[1] or 0, agi = w[2] or 0, sta = w[3] or 0, int = w[4] or 0, spi = w[5] or 0 }
  local hitP, critP, fixedSpellHit = HitCrit(w)
  local spell = w.cur == 3 or w.cur == 4
  out.hit, out.crit = spell and 0 or hitP, spell and 0 or critP
  out.shit, out.scrit = spell and hitP or fixedSpellHit, spell and critP or 0
  if (w.agic or 0) > 0 and not spell then out.agi = out.agi + critP / w.agic end
  local hunter = c == HUNTER
  out.dps = w.dpsFix or 14 * ((hunter and w.rap) or w.ap or 0)
  for _, k in ipairs(SHOWN) do out[k] = w[k] or 0 end
  -- weapon skill: per point a share of 1 % hit
  if (w.wsk or 0) > 0 and not w.wskill then out.wskill = w.wsk * hitP end
  return out, c, t
end

-- (06.12.2026, Daniel: "ausklappbar alle stat weight vorkonfiguration die wir gemacht haben sortiert nach klasse und
-- specc") every set of a class: { tree, primary { str agi sta int spi }, fixed points of the other keys, hitk/critk
-- (hit and crit as a share of your damage) }; tree 0 = the levelling spec. Class IDs with sets: GEAR_SPEC_CLASSES.
ns.GEAR_SPEC_CLASSES = { 1, 2, 3, 4, 5, 7, 8, 9, 11 }
function ns.GearSpecs(class)
  local spec = SPEC_WEIGHTS[tonumber(class) or -1]
  if not spec then return nil end
  local out = {}
  for t = 0, 4 do -- (06.12.2026) 4: the druid's Bear
    local w = spec[t]
    if w then
      local e = { tree = t, str = w[1] or 0, agi = w[2] or 0, sta = w[3] or 0, int = w[4] or 0, spi = w[5] or 0,
        hitk = w.hitk, critk = w.critk, hit = w.hit, crit = w.crit, shit = w.shit, cur = w.cur }
      for _, k in ipairs(SHOWN) do if (w[k] or 0) ~= 0 then e[k] = w[k] end end
      out[#out + 1] = e
    end
  end
  return out
end

-- Value of an item (link) for the player: total, then the parts stats (with AP and the secondary stats), armor, dps.
-- nil while unknown (the item is not loaded yet, or the class is unknown). hitBase: your hit without this item (default:
-- your hit now, less the item's own when you wear it). spellBase: the same for spell hit (melee specs with ssh only).
local ValueOf
function ns.GearValue(link, w, class, armorSta, hitBase, spellBase)
  if type(link) ~= "string" then return nil end
  if not w then w, class = ns.GearWeights() end
  if not w then return nil end
  local c = Read(link)
  if not c then return nil end
  return ValueOf(c, link, w, class, armorSta, hitBase, spellBase)
end
-- (10.12.2026) the value of read numbers c (an item's, or a set bonus's: Data/Gear_Sets.lua); link: the item, for
-- "do you wear it" (nil for a set bonus)
function ValueOf(c, link, w, class, armorSta, hitBase, spellBase)
  local eq = c.eq or NOEQ
  local stats = 0
  for i = 1, 5 do stats = stats + (w[i] or 0) * c[i] end
  local hunter = class == HUNTER
  local apW, rapW = w.ap, w.rap
  if apW == nil then -- the old class weights (tests, fallback)
    apW = (w[1] or 0) / (AP_PER_STR[class] or 1)
    rapW = hunter and (w[2] or 0) / 2 or 0
  end
  rapW = rapW or 0
  if hunter then
    -- "+X Attack Power" counts for ranged too; a ranged-only bonus only there
    stats = stats + math.max(c.rap, c.ap) * rapW + c.ap * apW
  else
    stats = stats + c.ap * apW + c.rap * rapW
  end
  -- secondary stats (26.11.2026)
  if next(eq) ~= nil or (w.agic or 0) > 0 then
    local hitP, critP, fixedSpellHit = HitCrit(w)
    local spellSpec = w.cur == 3 or w.cur == 4
    local cap, spellCap, softCap, softSpell = ns.GearHitCaps()
    local melee, spell = HitOfKind(w), HitOfKind(w)
    local mine_ = hitBase
    if spellSpec then
      local hit = eq.shit or 0
      local have = mine_ or (spell - (Worn()[link] and hit or 0))
      stats = stats + HitCounted(hit, have, spellCap, softSpell) * hitP + (eq.scrit or 0) * critP
    elseif w.cur == 0 then
      local hit = eq.hit or 0
      local have = mine_ or (melee - (Worn()[link] and hit or 0))
      stats = stats + HitCounted(hit, have, cap, softCap) * hitP + (eq.crit or 0) * critP
        + (eq.shit or 0) * fixedSpellHit
    else
      local hit = eq.hit or 0
      local have = mine_ or (melee - (Worn()[link] and hit or 0))
      local room = math.max(0, softCap - have)
      -- (10.12.2026, Daniel: Arcanoweave Cloak, Retribution at 8.5 % melee hit) ssh: the share of the damage from
      -- spells (Retribution's holy spells, Daniel's damage meter 44 %); hit counts for the rest against the melee cap
      -- and for this share against the spell cap, from your spell hit (on Forever hit on items is mostly both)
      local ssh = w.ssh or 0
      stats = stats + HitCounted(hit, have, cap, softCap) * hitP * (1 - ssh) + (eq.crit or 0) * critP
      if ssh > 0 then
        local shit = eq.shit or 0
        local _, spellNow = PlayerHit()
        local sHave = spellBase or (spellNow - (Worn()[link] and shit or 0))
        stats = stats + HitCounted(shit, sHave, spellCap, softSpell) * hitP * ssh
      end
      -- weapon skill: wsk of 1 % hit per point, while there is room under the cap
      if room > 0 then stats = stats + (eq.wskill or 0) * (w.wskill or (w.wsk or 0) * hitP) end
      -- Agility's crit (the weights carry only its attack power)
      if (w.agic or 0) > 0 then stats = stats + c[2] * critP / w.agic end
    end
    if next(eq) ~= nil then
      stats = stats + (eq.sd or 0) * (w.sd or 0) + (eq.heal or 0) * (w.heal or 0) + (eq.mp5 or 0) * (w.mp5 or 0)
        + (eq.hp5 or 0) * (w.hp5 or 0) + (eq.def or 0) * (w.def or 0) + (eq.dodge or 0) * (w.dodge or 0)
        + (eq.parry or 0) * (w.parry or 0) + (eq.block or 0) * (w.block or 0) + (eq.bv or 0) * (w.bv or 0)
        + (eq.pen or 0) * (w.pen or 0)
      for _, school in ipairs({ "holy", "fire", "nature", "frost", "shadow", "arcane" }) do
        local v = eq["sd_" .. school]
        if v then stats = stats + v * (w["sd_" .. school] or 0) end
      end
    end
  end
  local dps = 0
  if c.weapon and not c.wand then
    -- (26.11.) your own number per 1 DPS from the options (dpsFix) for the weapons that count
    if c.ranged then dps = (hunter and not c.thrown) and (w.dpsFix or 14 * rapW) * c.dps or 0
    elseif not hunter then dps = (w.dpsFix or 14 * apW) * c.dps
    else dps = 14 * apW * c.dps end
  end
  local armor = c.armor * (armorSta or ns.GearArmorStamina()) * (w[3] or 0) * HEALTH_PER_STA / (w.hps or OLD_HEALTH_PER_STA)
  return stats + dps + armor, stats, armor, dps
end

-- hit of one side (a link or a list of links), in percent of the spec's kind
local function SideHit(x, w, key)
  if x == nil then return 0 end
  key = key or (w.cur == 3 or w.cur == 4) and "shit" or "hit"
  local list = type(x) == "string" and { x } or x
  local h = 0
  for _, link in ipairs(list) do
    local c = Read(link)
    if c and c.eq then h = h + (c.eq[key] or 0) end
  end
  return h
end

-- Sum over a side: a link, a list of links (a two-hand weapon against both hands), or nil (an empty slot: 0).
-- Returns value, dps, ilvl, wand (the side is one wand), known.
local function Side(x, w, class, armorSta, hitBase, spellBase)
  if x == nil then return 0, 0, 0, false, true end
  if type(x) == "string" then
    local v = ns.GearValue(x, w, class, armorSta, hitBase, spellBase)
    if not v then return nil end
    local c = Read(x)
    return v, c.dps, c.ilvl, c.wand, true
  end
  local v, d, l, n = 0, 0, 0, 0
  for _, link in ipairs(x) do
    local a = ns.GearValue(link, w, class, armorSta, hitBase, spellBase)
    if not a then return nil end
    local c = Read(link)
    v, d, l, n = v + a, d + c.dps, l + c.ilvl, n + 1
  end
  return v, d, n > 0 and l / n or 0, false, true
end

-- Is a better than b for the player? a, b: a link, a list of links (a two-hand weapon against both hands), or nil
-- (nothing worn there). b is what you wear: both sides count their hit against your hit without b.
-- Returns 1, -1 or 0 (alike in value, DPS and item level), then the value gain a - b; nil while either is unknown.
-- Wand against wand: the DPS decides when it differs by 5 % or more. Otherwise the value; when the values are alike,
-- the DPS, then the item level.
---------------------------------------------------------------------------
-- (10.12.2026, Daniel with Deathbone Chestplate: Girdle and Sabatons worn, 2/5, the chest makes 3/5; gewählt "Ja,
-- Setboni einrechnen") Set bonuses. What an item adds to your sets or takes from them counts in the comparison, in
-- points of the tree's weights (Data/Gear_Sets.lua from Forever's client tables, tools/open/build_gear_sets.py).
-- Daniel's choices 10.12.2026: a proc counts with its estimated share of time active (u); a proc when hit (tank) only
-- in the tank rows (those with hps); bonuses that change spells or cooldowns give no points, the tooltip names them
-- (hint); the points are part of the gain, so the arrow and the percent carry them.
-- The gear the pieces are counted in: the links given (Geardon: the gear it compares with, an equipment set too),
-- else what you wear. Side b: that gear; side a: that gear without b, with a. An item counts once per set (two of the
-- same ring are one piece).
---------------------------------------------------------------------------
local setOf -- [itemID] = setID
local function SetOf(link)
  if type(link) ~= "string" or not ns.GEAR_SETS then return nil end
  if not setOf then
    setOf = {}
    for id, s in pairs(ns.GEAR_SETS) do
      for _, item in ipairs(s.i or {}) do setOf[item] = setOf[item] or id end
    end
  end
  return setOf[tonumber(link:match("item:(%d+)")) or -1]
end
ns.GearSetOf = SetOf -- (tests)
local function Links(x)
  if x == nil then return {} end
  if type(x) == "string" then return { x } end
  return x
end
local function AnySet(x)
  for _, link in ipairs(Links(x)) do if SetOf(link) then return true end end
  return false
end
-- pieces per set of a list of links (each item ID once)
local function Count(list)
  local n, seen = {}, {}
  for _, link in ipairs(list) do
    local s = SetOf(link)
    local id = s and tonumber(link:match("item:(%d+)"))
    if id and not seen[id] then
      seen[id] = true
      n[s] = (n[s] or 0) + 1
    end
  end
  return n
end
-- the value of one bonus for the weights w (0 for a proc when hit outside the tank rows)
local function BonusValue(bonus, w, class, armorSta, hitBase, spellBase)
  local k = bonus.k
  if not k or next(k) == nil then return 0 end
  if bonus.tank and not w.hps then return 0 end
  local c = { k.str or 0, k.agi or 0, k.sta or 0, k.int or 0, k.spi or 0, ap = k.ap or 0, rap = k.rap or 0,
    armor = k.armor or 0, dps = 0, eq = k }
  return (ValueOf(c, nil, w, class, armorSta, hitBase, spellBase) or 0) * (bonus.u or 1)
end
-- Points that a (instead of b) gains or loses through set bonuses, and the sets that change:
-- { { id, name, from, to, pieces, points, hint } } (from: pieces with b, to: with a; hint: a bonus without points
-- comes or goes). gear: list of links (default: what you wear).
function ns.GearSetGain(a, b, w, class, gear, armorSta, hitBase, spellBase)
  if not ns.GEAR_SETS or not (AnySet(a) or AnySet(b)) then return 0, nil end
  if not w then w, class = ns.GearWeights() end
  if not w then return 0, nil end
  local drop = {}
  for _, link in ipairs(Links(b)) do drop[link] = true end
  local base = {}
  if gear then
    for _, link in ipairs(gear) do if not drop[link] then base[#base + 1] = link end end
  else
    for link in pairs(Worn()) do if not drop[link] then base[#base + 1] = link end end
  end
  local sideA, sideB = {}, {}
  for i, link in ipairs(base) do sideA[i], sideB[i] = link, link end
  for _, link in ipairs(Links(a)) do sideA[#sideA + 1] = link end
  for _, link in ipairs(Links(b)) do sideB[#sideB + 1] = link end
  local na, nb = Count(sideA), Count(sideB)
  local ids = {}
  for id in pairs(na) do ids[id] = true end
  for id in pairs(nb) do ids[id] = true end
  armorSta = armorSta or ns.GearArmorStamina()
  local total, changes = 0, nil
  for id in pairs(ids) do
    local to, from = na[id] or 0, nb[id] or 0
    if to ~= from then
      local s = ns.GEAR_SETS[id]
      local points, hint, lo, hi = 0, false, math.min(to, from), math.max(to, from)
      for _, bonus in ipairs(s) do
        if bonus.t > lo and bonus.t <= hi then
          local v = BonusValue(bonus, w, class, armorSta, hitBase, spellBase)
          points = points + (to > from and v or -v)
          if bonus.m then hint = true end
        end
      end
      if points ~= 0 or hint then
        total = total + points
        changes = changes or {}
        changes[#changes + 1] = { id = id, name = s.n, from = from, to = to, pieces = #(s.i or {}), points = points,
          hint = hint }
      end
    end
  end
  if changes then table.sort(changes, function(x, y) return x.id < y.id end) end
  return total, changes
end

-- (10.12.2026) gear: the links the set pieces are counted in (see above; default what you wear). Third return: the
-- part of the gain from set bonuses.
function ns.GearCompare(a, b, w, class, gear)
  if not w then w, class = ns.GearWeights() end
  if not w then return nil end
  local armorSta = ns.GearArmorStamina()
  local hitBase, spellBase
  if w.cur ~= nil then
    local have = HitOfKind(w)
    -- b worn: its hit is part of yours; b not worn (a question about two bag items): yours as it is
    local worn = Worn()
    local bWorn = b ~= nil and (type(b) ~= "string" or worn[b]) and (type(b) == "string" or worn[b[1] or ""])
    hitBase = have - (bWorn and SideHit(b, w) or 0)
    -- (10.12.2026) melee specs with a spell share: the same for spell hit
    if (w.ssh or 0) > 0 then
      local _, spellNow = PlayerHit()
      spellBase = spellNow - (bWorn and SideHit(b, w, "shit") or 0)
    end
  end
  local va, da, la, wa = Side(a, w, class, armorSta, hitBase, spellBase)
  if not va then return nil end
  local vb, db, lb, wb = Side(b, w, class, armorSta, hitBase, spellBase)
  if not vb then return nil end
  local setGain = ns.GearSetGain(a, b, w, class, gear, armorSta, hitBase, spellBase)
  local gain = va - vb + setGain
  if wa and wb and math.max(da, db) > 0 and math.abs(da - db) >= WAND_DPS_SHARE * math.max(da, db) then
    return da > db and 1 or -1, gain, setGain
  end
  if math.abs(gain) >= 0.01 then return gain > 0 and 1 or -1, gain, setGain end
  if math.abs(da - db) >= 0.01 then return da > db and 1 or -1, gain, setGain end
  if la ~= lb then return la > lb and 1 or -1, gain, setGain end
  return 0, gain, setGain
end

-- (26.11.2026) lines for diagnostics (Geardon's /gd diag through DonDataAPI 5 GearDiag): spec, damage, your hit as the
-- game counts it next to the hit of your worn items, school talents, caps, and what 1 % hit and crit are worth now
function ns.GearDiagLines()
  local out = {}
  local w, class = ns.GearWeights()
  if not w then return { "gear: class unknown" } end
  local c, t = ClassID(), Tree()
  out[#out + 1] = ("gear: class %s tree %s (by talents %s, chosen %s), currency %s, damage %.0f, own numbers %s"):format(
    tostring(c), tostring(t), tostring(AutoTree()), tostring(chosen), tostring(w.cur), ns.GearDamage(),
    overrides[OverrideKey(c, t)] and "yes" or "no")
  local gameMelee = (ns.Num(Call(rawget(_G, "GetHitModifier"))) or 0)
  local gameSpell = (ns.Num(Call(rawget(_G, "GetSpellHitModifier"))) or 0)
  local gearMelee, gearSpell = 0, 0
  for link in pairs(Worn()) do
    local r = Read(link)
    if r and r.eq then gearMelee, gearSpell = gearMelee + (r.eq.hit or 0), gearSpell + (r.eq.shit or 0) end
  end
  local melee, spell, ranged = PlayerHit()
  local school = MainSchool(w)
  local cap, spellCap = ns.GearHitCaps()
  out[#out + 1] = ("hit: game melee %.1f (modifier %.1f), ranged %.1f, spell %.1f (modifier %.1f); worn items melee %.1f, spell %.1f; school talents %s %.1f; caps %d / %d")
    :format(melee, gameMelee, ranged, spell, gameSpell, gearMelee, gearSpell, tostring(school), school and w.cur == 3
      and ns.GearSchoolTalentHit(school) or 0, cap, spellCap)
  local hitP, critP = HitCrit(w)
  out[#out + 1] = ("worth now: 1 %% hit %.2f, 1 %% crit %.2f points"):format(hitP, critP)
  -- (06.12.2026, Daniel: "ob das Auslesen zum Beispiel von Defensive Skill oder Hit oder Spell Hit auch richtig
  -- funktioniert") what the game counts against what DonData reads from the worn items: defense skill (UnitDefense:
  -- base, bonus from gear and talents), the game's rating bonuses, dodge, parry and block
  local dBase, dMod = Call(rawget(_G, "UnitDefense"), "player")
  local function Rating(name)
    local id = rawget(_G, name)
    return id and ns.Num(Call(rawget(_G, "GetCombatRatingBonus"), id)) or 0
  end
  local g = { def = 0, dodge = 0, parry = 0, block = 0 }
  for link in pairs(Worn()) do
    local r = Read(link)
    if r and r.eq then for k in pairs(g) do g[k] = g[k] + (r.eq[k] or 0) end end
  end
  out[#out + 1] = ("defense: game %s + %s; worn items %.0f; ratings hit %.2f / spell hit %.2f / defense %.2f %%"):format(
    tostring(dBase), tostring(dMod), g.def, Rating("CR_HIT_MELEE"), Rating("CR_HIT_SPELL"), Rating("CR_DEFENSE_SKILL"))
  out[#out + 1] = ("avoid: game dodge %.2f, parry %.2f, block %.2f %%; worn items dodge %.1f, parry %.1f, block %.1f %%")
    :format(ns.Num(Call(rawget(_G, "GetDodgeChance"))) or 0, ns.Num(Call(rawget(_G, "GetParryChance"))) or 0,
      ns.Num(Call(rawget(_G, "GetBlockChance"))) or 0, g.dodge, g.parry, g.block)
  return out
end

-- (06.12.2026, Daniel: check how an item's defense, hit and spell hit are read) one item: the game's raw GetItemStats
-- next to what DonData reads from it (the table Data/Gear_Equip.lua, the live stats of new items), as lines
function ns.GearItemLines(link)
  if type(link) ~= "string" or not link:find("item:", 1, true) then return { "gear item: no item link" } end
  local out = {}
  local id = tonumber(link:match("item:(%d+)"))
  local fn = (C_Item and C_Item.GetItemStats) or rawget(_G, "GetItemStats")
  local ok, st = false, nil
  if type(fn) == "function" then ok, st = pcall(fn, link) end
  local raw = {}
  for k, v in pairs(ok and type(st) == "table" and st or {}) do raw[#raw + 1] = tostring(k) .. "=" .. tostring(v) end
  table.sort(raw)
  out[#out + 1] = ("item %s %s, game stats: %s"):format(tostring(id), link, #raw > 0 and table.concat(raw, " ") or "none")
  local tbl = id and ns.GEAR_EQUIP and ns.GEAR_EQUIP[id]
  local function List(t)
    local l = {}
    for k, v in pairs(t or {}) do l[#l + 1] = ("%s=%s"):format(k, tostring(v)) end
    table.sort(l)
    return #l > 0 and table.concat(l, " ") or "none"
  end
  out[#out + 1] = "table (equip spells): " .. List(tbl)
  local r = Read(link)
  if not r then
    out[#out + 1] = "read: not loaded yet, try again"
  else
    out[#out + 1] = ("read: str %s agi %s sta %s int %s spi %s, ap %s, rap %s, armor %s, dps %s; %s"):format(
      tostring(r[1]), tostring(r[2]), tostring(r[3]), tostring(r[4]), tostring(r[5]), tostring(r.ap), tostring(r.rap),
      tostring(r.armor), tostring(r.dps), List(r.eq))
    out[#out + 1] = "(hit, crit, dodge, parry, block in percent; defense, spell damage, healing in points)"
  end
  return out
end
