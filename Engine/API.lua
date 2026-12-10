local _, ns = ...

---------------------------------------------------------------------------
-- (30.10.2026, DONCORE_PLAN.md "DonData Lese-Engine" L4) DonDataAPI: the reading part of QuestdonAPI, served by
-- DonData's engine, so a guide (Leveldon) can read the quest data without Questdon. Same names, same answers as
-- QuestdonAPI (Questdon's API.lua hands these functions on unchanged).
-- Versioned like QuestdonAPI: add functions, never change existing ones; bump VERSION when something is added.
--   1: GetQuest, QuestTitle, CanTakeQuest, CanTakeQuestLater, NotOfferedLevel, IsQuestDone, InQuestLog,
--      QuestNpcWalks, IsQuestComplete, CreatureName, QuestExists, QuestStart, BreadcrumbTargets, ObjectivePoints,
--      QuestPOI, ObjectiveHint, ItemName, TurnInPoint, DistanceTo, PlayerPosition, ObjectiveCreatures, TurnInNpc,
--      Ready (true once the engine started: with Questdon's settings or, without Questdon, at login)
--   2: (31.10.2026) QuestDungeon, DungeonName, DungeonLevelRange (Engine/Dungeons.lua): a dungeon's name in the
--      client's language and its level range without Questdon (Leveldon, Geardon)
--   3: (31.10.2026) GearValue, GearCompare, GearWeights (Engine/Gear.lua): one judgement of gear for the player's
--      class and talent tree (stats, armor, weapon DPS, item level last), shared by Geardon and Questdon
--   4: (31.10.2026, Leistungsrunde 6) RegisterCallback, UnregisterCallback, GearVersion: DonData says when its answers
--      may have changed, so a caller can keep its own results until then (Geardon's judgement per item)
--   5: (26.11.2026, Daniel: stat weights in the options "ähnlich wie bei pawn") GearShownWeights, SetGearOverrides:
--      the weights of your spec in points as an options page shows them, and your own numbers for them (Geardon)
--   6: (06.12.2026, Daniel: sets per spec, a second set in the tooltip, "mit einem klick auf holy ändern") GearSpecs,
--      GearValueFor, GearCompareFor, SetGearTree, GearTrees; GearShownWeights(own, tree) takes a tree; SetGearOverrides
--      keeps one set of your own numbers per class and tree (before: only the last one); (06.12.2026, before the
--      release of 6) tree 4 for druids: Bear, a tank set chosen by hand only (SetGearTree, GearSpecs, GearValueFor)
--   7: (10.12.2026, Daniel: Deathbone Chestplate, "Ja, Setboni einrechnen") set bonuses in the comparison:
--      GearCompare(a, b, gear) and GearCompareFor(a, b, tree, gear) count what a adds to or takes from your sets
--      (gear: the links the pieces are counted in, default what you wear) and return the set part third;
--      GearSetChange(a, b, tree, gear) names the sets that change for a tooltip
-- The dungeon list (Dungeons, DungeonsForLevel: entrances are Questdon's) and everything about the arrow, the
-- compass and Questdon's windows stay QuestdonAPI's. The arrow without Questdon: DonMapAPI.
---------------------------------------------------------------------------
local VERSION = 7

---------------------------------------------------------------------------
-- (moved from Questdon's Arrow.lua with the API) the state a quest's places depend on
---------------------------------------------------------------------------
-- (16.10. night, Daniel's /qd mem: "API ObjectivePoints" 156 KB and "arrow" 65 KB a second standing) the state a
-- quest's places depend on, as plain numbers in a table per quest (the signature was a new string of a dozen parts
-- at every look-up: the arrow 33 times a second, the list and the guide for every quest): complete, failed, from the
-- log; which objectives are done and how many each needs; the game's point; learned and shared places.
local function ObjState(questID)
  local mask, req, n = 0, 0, 0
  for i, o in ipairs(ns.ClientObjectives(questID)) do
    n = i
    if type(o) == "table" then
      if ns.True(o.finished) and i <= 30 then mask = mask + 2 ^ (i - 1) end
      req = req + (ns.Num(o.numRequired) or 0) * (i + 7)
    end
  end
  return mask, req, n
end
local function StampFill(questID, st)
  st.c, st.f, st.a = ns.IsQuestComplete(questID) and true or false, ns.IsQuestFailed(questID) and true or false,
    ns.IsAutoComplete(questID) and true or false
  st.mask, st.req, st.n = ObjState(questID)
  st.m, st.x, st.y = ns.QuestPOI(questID)
  st.lv = ns.LearnVersion and ns.LearnVersion() or 0
  st.pv = ns.SharedPlacesVersion and ns.SharedPlacesVersion(questID) or 0
  st.sv = ns.QuestSpotVersion and ns.QuestSpotVersion(questID) or 0
  return st
end
local function StampSame(questID, st)
  if type(st) ~= "table" then return false end
  if st.c ~= (ns.IsQuestComplete(questID) and true or false) or st.f ~= (ns.IsQuestFailed(questID) and true or false)
      or st.a ~= (ns.IsAutoComplete(questID) and true or false) then return false end
  local mask, req, n = ObjState(questID)
  if st.mask ~= mask or st.req ~= req or st.n ~= n then return false end
  local m, x, y = ns.QuestPOI(questID)
  if st.m ~= m or st.x ~= x or st.y ~= y then return false end
  return st.lv == (ns.LearnVersion and ns.LearnVersion() or 0)
    and st.pv == (ns.SharedPlacesVersion and ns.SharedPlacesVersion(questID) or 0)
    and st.sv == (ns.QuestSpotVersion and ns.QuestSpotVersion(questID) or 0)
end
ns.QuestStampFill, ns.QuestStampSame = StampFill, StampSame -- (the API keeps its places by the same state)
-- (23.10., /qd mem) which part of the state changed, for the "... new: <why>" counts (only while /qd mem runs)
local function StampWhy(questID, st)
  if type(st) ~= "table" then return "first" end
  if st.c ~= (ns.IsQuestComplete(questID) and true or false) or st.f ~= (ns.IsQuestFailed(questID) and true or false)
      or st.a ~= (ns.IsAutoComplete(questID) and true or false) then return "complete" end
  local mask, req, n = ObjState(questID)
  if st.mask ~= mask or st.req ~= req or st.n ~= n then return "objectives" end
  local m, x, y = ns.QuestPOI(questID)
  if st.m ~= m or st.x ~= x or st.y ~= y then return "game point" end
  if st.lv ~= (ns.LearnVersion and ns.LearnVersion() or 0) then return "learned" end
  if st.pv ~= (ns.SharedPlacesVersion and ns.SharedPlacesVersion(questID) or 0) then return "shared" end
  if st.sv ~= (ns.QuestSpotVersion and ns.QuestSpotVersion(questID) or 0) then return "spots" end
  return "time"
end
function ns.QuestStampWhy(questID, st, label)
  if ns.MemProfiling and ns.MemProfiling() then ns.MemCount(label .. ": " .. StampWhy(questID, st)) end
end

local Q = ns.ATT_QUESTS or {}

local function Copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

local API = { version = VERSION }

-- Static data: { questID, mapID, x, y (0-100), faction "A"/"H"/nil, minLevel, prereqs, givers, flags, name,
-- origin } origin (1.13): nil = ATT's current Forever data, "o" = only in ATT's older classic data
-- (zzOLD, may be gone in Forever), "of" = zzOLD but marked by ATT as added in Forever.
-- dungeon (1.18): ATT instance ID of the dungeon the quest belongs to, else nil (see QuestDungeon).
-- (23.10., Daniel's /qd mem with Leveldon: "API GetQuest" 3 KB a second at 2.5 calls) the data does not change: one
-- answer table per quest, kept (callers only read it)
local questAnswers = {}
function API.GetQuest(questID)
  local q = Q[questID]
  if not q then return nil end
  local kept = questAnswers[questID]
  if kept and kept.q == q then return kept.out end
  local out = {
    questID = questID, mapID = q[1], x = q[2], y = q[3], faction = q[4], minLevel = q[5],
    prereqs = Copy(q[6]), givers = Copy(q[7]), flags = q[8] or "", name = q[13], origin = q[14],
    dungeon = q[15],
    classes = Copy(q[9]), -- (1.3.6) class IDs of a class quest (1 warrior ... 11 druid), else nil
  }
  questAnswers[questID] = { q = q, out = out }
  return out
end

function API.QuestTitle(questID) return ns.QuestTitle(questID) end
-- CanTakeQuest: can this character pick the quest up right now, by best
-- knowledge. Data rules (level, faction, race, class, prerequisites), false for
-- quests the server does not know (1.13), and (1.24) false when this
-- character's quest giver did not offer it at the current level (until the
-- level rises) or when the client's quest lines say it is not available yet.
function API.CanTakeQuest(questID) return ns.CanTakeQuest(questID) end
-- (API 2, Leveldon 09.10.) CanTakeQuestLater: could this character take the quest once its level is high
-- enough? false when something else blocks it: a prerequisite not done, faction, race, class, profession,
-- a quest the server does not know. A guide skips such a quest instead of waiting for it.
function API.CanTakeQuestLater(questID)
  if ns.IsQuestDone(questID) or ns.InQuestLog(questID) then return false end
  return ns.CanTakeQuest(questID, nil, 100) and true or false
end
-- (1.3.6, Leveldon) the level at which this character's quest giver did not offer the quest (Questdon read
-- the NPC's dialog), while that holds (until a level up), else nil
function API.NotOfferedLevel(questID) return ns.NotOfferedLevel and ns.NotOfferedLevel(questID) or nil end
function API.IsQuestDone(questID) return ns.IsQuestDone(questID) end
function API.InQuestLog(questID) return ns.InQuestLog(questID) end
-- (1.3.6) the quest giver (turnin false) or turn-in NPC walks around (seen at places far apart, or known)
function API.QuestNpcWalks(questID, turnin) return ns.QuestNpcWalks and ns.QuestNpcWalks(questID, turnin) or false end
function API.IsQuestComplete(questID) return ns.IsQuestComplete(questID) end
function API.CreatureName(creatureID) return ns.CreatureName(creatureID) end

-- Does the quest exist on this server? (1.13)
-- true: in the log or confirmed by the server this session; false: the server
-- said it does not know the quest (CanTakeQuest is then false too); nil:
-- unknown, the server is asked (answer within seconds, QUEST_DATA_LOAD_RESULT).
function API.QuestExists(questID) return ns.QuestExists(questID) end

-- Where to pick the quest up: mapID, x, y (0-1), npcName
function API.QuestStart(questID)
  local m, x, y, npc = ns.QuestStart(questID)
  if not m or not x then return nil end
  return m, x / 100, y / 100, npc
end

-- (24.10.) The quests a breadcrumb quest leads to: { questID, ... }, empty for a quest that is no breadcrumb
function API.BreadcrumbTargets(questID)
  return ns.BreadcrumbTargets and ns.BreadcrumbTargets(questID) or {}
end

-- Points (0-1) for unfinished objectives of a quest in the log: { {mapID, x, y}, ... }
-- 1.14: a point may carry needsItem = itemID: the objective needs that item used
-- somewhere else, and this is where to get it. The place of use is not among the
-- points until the item is in the bags.
-- 1.15: Blizzard's own objective point (see QuestPOI) comes first, with
-- source = "blizzard"; the other points have no source field.
-- 1.16: optional index = objective index (client order, as in
-- C_QuestLog.GetQuestObjectives) the point belongs to. The Blizzard point
-- carries it only when exactly one objective is still open.
-- (16.10. late, Daniel's /qd mem) Leveldon asks for a quest's places several times a second (its window, the
-- nearest spot, the route fitting): the list is kept while the quest's state is the same (the arrow's signature:
-- complete, objectives done, the game's point, learned and shared places), until the bags change (an item to use,
-- an item to get), the zone changes or 30 seconds passed. The same table is returned: callers only read it.
local apiPts = {} -- [questID] = { sig =, at =, list =, bags = } (bags: its places depend on the bags)
for _, e in ipairs({ "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
  ns.On(e, function() apiPts = {} end)
end
-- (16.10. late) looting gives a bag update every few seconds: only the quests whose places depend on the bags
ns.On("BAG_UPDATE_DELAYED", function()
  for q, c in pairs(apiPts) do if c.bags then apiPts[q] = nil end end
end)
local lastBags
local apiSeen = {} -- (23.10., /qd mem) quests whose places were asked for before (to tell a forgotten entry from a first one)
function ns.ForgetApiPoints() apiPts = {} end -- (tests)
local BuildObjectivePoints
function API.ObjectivePoints(questID)
  questID = ns.Num(questID)
  if not questID or not ns.QuestStampSame then return BuildObjectivePoints(questID) end
  local now = ns.Num(ns.Value(GetTime)) or 0
  local c = apiPts[questID]
  if c and now - c.at <= 30 and now >= c.at and ns.QuestStampSame(questID, c.st) then return c.list end
  -- (23.10.) while /qd mem runs: why the places were worked out again ("first" also after a bag or zone change)
  if c and ns.QuestStampWhy then ns.QuestStampWhy(questID, c.st, "API points new")
  elseif ns.MemProfiling and ns.MemProfiling() then ns.MemCount(apiSeen[questID] and "API points new: bags or zone" or "API points new: first") end
  apiSeen[questID] = true
  local list = BuildObjectivePoints(questID)
  apiPts[questID] = { st = ns.QuestStampFill(questID, {}), at = now, list = list, bags = lastBags or #list == 0 }
  return list
end
function BuildObjectivePoints(questID)
  local list = {}
  local m, x, y, kind, source = ns.QuestPOI(questID)
  if m and kind == "objective" then
    local openIndex = ns.ObjectiveState and select(3, ns.ObjectiveState(questID)) or nil
    list[1] = { mapID = m, x = x, y = y, source = source, index = openIndex }
  end
  lastBags = false
  -- (23.10.) the points of AllObjectivePoints are handed on as they are (they were copied into a second set of
  -- tables); (24.11.2026) the data's points and the spawns among them are the engine's kept tables: callers only read
  for _, p in ipairs(ns.AllObjectivePoints(questID)) do
    if p.needsItem or p.useSpot then lastBags = true end
    list[#list + 1] = p
  end
  return list
end

-- (1.15) Blizzard's own point for a quest in the log (the client's quest POI
-- or next waypoint): mapID, x, y (0-1), kind ("objective" or "turnin"),
-- source ("blizzard"). nil when the client has none, the quest failed, or the
-- point is where an item must be used that the player does not have yet.
function API.QuestPOI(questID)
  local m, x, y, kind, source = ns.QuestPOI(questID)
  if not m then return nil end
  return m, x, y, kind, source
end

-- (1.14) itemID when an open objective needs an item the player does not have
-- yet (to use at a place), else nil. Second value: true if ObjectivePoints has
-- a place to get it; false: nothing known, say "first get <item>" instead.
function API.ObjectiveHint(questID)
  return ns.ObjectiveHint(questID)
end

-- (1.14) Item name for texts (falls back to "the quest item", localized).
function API.ItemName(itemID) return ns.ItemName(itemID) end

-- Best guess where to turn the quest in: mapID, x, y (0-1), source
-- ("blizzard", "learned", "data" = known turn-in NPC, "followup" = giver of the next quest, "giver" = same NPC;
-- 1.15: never "giver" for quests started by an item)
function API.TurnInPoint(questID)
  return ns.TurnInPoint(questID, true)
end

-- Distance in yards from the player (nil if another continent / no position)
-- (16.10.) one target table for all calls (the arrow's world position cache compares its fields, not only the table)
local distTarget = {}
function API.DistanceTo(mapID, x, y)
  if not ns.DistanceAndBearing then return nil end
  distTarget.mapID, distTarget.x, distTarget.y = mapID, x, y
  return ns.DistanceAndBearing(distTarget)
end

-- (23.10., Leveldon's /lvd mem) the player's map and position (0-1) as Questdon reads it: from UnitPosition where it
-- fits the map, so no new vector table as with C_Map.GetPlayerMapPosition. nil without a position.
function API.PlayerPosition()
  if not ns.PlayerPosition then return nil end
  return ns.PlayerPosition()
end
-- (1.3.6) The mobs of a quest's objectives: { [index] = { ids = { creatureID, ... }, need = n or nil, done } }
-- (data creatures; need and done from the game for a quest in the log)
-- (17.10.) kept until the next quest log event (the same table: callers only read it)
local apiCreatures, apiCreaturesGen = {}, {}
local BuildObjectiveCreatures
function API.ObjectiveCreatures(questID)
  local gen = ns.LogGen and ns.LogGen()
  if gen and type(questID) == "number" then
    if apiCreaturesGen[questID] == gen and apiCreatures[questID] then return apiCreatures[questID] end
    local out = BuildObjectiveCreatures(questID)
    apiCreatures[questID], apiCreaturesGen[questID] = out, gen
    return out
  end
  return BuildObjectiveCreatures(questID)
end
function BuildObjectiveCreatures(questID)
  local out = {}
  local objs = ns.ATT_OBJECTIVES and ns.ATT_OBJECTIVES[questID]
  local client = ns.InQuestLog(questID) and ns.ClientObjectives(questID) or {}
  if type(objs) ~= "table" then return out end
  for idx, o in pairs(objs) do
    if type(idx) == "number" and type(o) == "table" and type(o[1]) == "table" and #o[1] > 0 then
      local c = client[idx]
      out[idx] = { ids = Copy(o[1]), need = type(c) == "table" and ns.Num(c.numRequired) or nil,
        done = type(c) == "table" and ns.True(c.finished) or false }
    end
  end
  return out
end
-- (1.3.6) Who takes a quest: creature ID (nil if unknown) and name (game language where known)
function API.TurnInNpc(questID)
  local e = ns.QUEST_ENDS and ns.QUEST_ENDS[questID]
  local id = e and ns.Num(e[4]) or nil
  local name = id and ns.LocalNpcName and ns.LocalNpcName(id) or nil
  local learned = ns.db and ns.db.learned and ns.db.learned[questID]
  return id, name or (learned and learned.finish and learned.finish.npc) or nil
end
function API.Ready() return ns.Started and ns.Started() or false end

-- (2) Dungeon of a quest: instanceID (ATT), name in the client's language, uiMapID of the dungeon, minimum level of
-- the dungeon; nil when the quest is no dungeon quest (the same answer as QuestdonAPI.QuestDungeon)
function API.QuestDungeon(questID)
  local inst = ns.QuestDungeon(questID)
  if not inst then return nil end
  local d = ns.ATT_DUNGEONS and ns.ATT_DUNGEONS[inst] or {}
  return inst, ns.DungeonName(inst), d[2], d[6]
end
-- (2) A dungeon's name (ATT instance ID): the client's name of its map, else the English one
function API.DungeonName(inst) return ns.DungeonName(inst) end
-- (2) Level range of a dungeon (ATT instance ID): min, max, source ("game" = the client's Group Finder, "data" =
-- DonData's table); nil when unknown (the same answer as QuestdonAPI.DungeonLevelRange)
function API.DungeonLevelRange(inst)
  local lo, hi, source = ns.DungeonLevelRange(inst)
  if not lo then return nil end
  return lo, hi or lo, source
end

-- (3) Value of an item (link) for the player's class and tree: total, stats (with attack power), armor, DPS, in
-- points of the stat weights; nil while the item or the class is unknown
---------------------------------------------------------------------------
-- (4) Notices for callers that keep results: fn(what) with what =
--   "ready"   the engine started (settings and learned data are there),
--   "learned" learned quest data changed (checked after the quest events and the batched quest log refresh),
--   "gear"    GearValue and GearCompare may answer differently: the player's weights or the worth of armor changed
--             (level, talents, gear, health, armor), or an item they could not read yet has arrived.
-- Nothing is checked while no callback is registered. A callback's error does not reach DonData.
---------------------------------------------------------------------------
local callbacks = {}
local gearVersion = 0
local function Call(what)
  for i = 1, #callbacks do pcall(callbacks[i], what) end
end
-- (21.11.2026, Ruckler) "gear" at most once per GEAR_GAP s (buffs and health in a fight came several times a second, and
-- Geardon judges every bag item again on each): GearVersion goes up at once, the callbacks hear it at once when the
-- last notice is GEAR_GAP s back, else once at its end (so the last state is told). Without timers (ns.After) at once.
local GEAR_GAP = 1.5
local gearAt, gearLater
local function GearNotice()
  gearVersion = gearVersion + 1
  local now = ns.Num(ns.Value(GetTime))
  local canWait = ns.After and type(C_Timer) == "table" and type(C_Timer.After) == "function"
  if not now or not canWait or not gearAt or now - gearAt >= GEAR_GAP or now < gearAt then
    gearAt = now
    Call("gear")
    return
  end
  if gearLater then return end
  gearLater = true
  ns.After(GEAR_GAP - (now - gearAt), function()
    gearLater = nil
    gearAt = ns.Num(ns.Value(GetTime))
    Call("gear")
  end)
end
local function Notify(what)
  if what == "gear" then GearNotice() return end
  Call(what)
end
ns.ApiNotify = Notify
function API.RegisterCallback(fn)
  if type(fn) ~= "function" then return false end
  for i = 1, #callbacks do if callbacks[i] == fn then return true end end
  callbacks[#callbacks + 1] = fn
  return true
end
function API.UnregisterCallback(fn)
  for i = #callbacks, 1, -1 do if callbacks[i] == fn then table.remove(callbacks, i) end end
end
-- (4) goes up with every "gear" notice: a caller may keep gear answers while it stays the same
function API.GearVersion() return gearVersion end

ns.OnInit(function() if #callbacks > 0 then Notify("ready") end end)

-- learned data: the version of Learn.lua, compared after the events that learn (their listeners ran before these: the
-- engine's files load before API.lua) and after the batched refresh part "learn"
local lastLearn
local function CheckLearned()
  if #callbacks == 0 or not ns.LearnVersion then return end
  local v = ns.LearnVersion()
  if lastLearn ~= nil and v ~= lastLearn then lastLearn = v Notify("learned") return end
  lastLearn = v
end
for _, e in ipairs({ "QUEST_DETAIL", "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_ACCEPTED", "QUEST_PROGRESS", "QUEST_COMPLETE",
    "QUEST_TURNED_IN", "LOOT_READY", "PLAYER_ENTERING_WORLD" }) do
  ns.On(e, CheckLearned)
end
if ns.RegisterRefresh then
  ns.RegisterRefresh("api", CheckLearned) -- after "learn" (Learn.lua registers first)
  ns.On("QUEST_LOG_UPDATE", function() if #callbacks > 0 then ns.QueueRefresh("api") end end)
end

-- gear: what the player's answers rest on (weights, class, worth of a point of armor), taken at the first question;
-- compared again after the events on which Gear.lua forgets them (its listeners ran first)
local snapW, snapClass, snapArmor
local function Snap()
  local w, class = ns.GearWeights()
  return w, class, w and ns.GearArmorStamina() or nil
end
local function CheckGear(_, unit)
  if #callbacks == 0 or snapW == nil or (unit ~= nil and unit ~= "player") then return end
  local w, class, armor = Snap()
  if w ~= snapW or class ~= snapClass or (armor and snapArmor and math.abs(armor - snapArmor) > 1e-9) or (armor == nil) ~= (snapArmor == nil) then
    snapW, snapClass, snapArmor = w, class, armor
    Notify("gear")
  end
end
for _, e in ipairs({ "PLAYER_LEVEL_UP", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_ENTERING_WORLD" }) do
  ns.On(e, CheckGear)
end
-- (06.12.2026) the other talent set and Forever's trait talents (their arguments are no unit)
for _, e in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_UPDATED",
    "ACTIVE_COMBAT_CONFIG_CHANGED", "TRAIT_TREE_CURRENCY_INFO_UPDATED" }) do
  ns.On(e, function() CheckGear() end)
end
-- (21.11.2026, Ruckler) the player's health and resistances only (Gear.lua registers the same way, first)
for _, e in ipairs({ "UNIT_MAXHEALTH", "UNIT_RESISTANCES" }) do
  if ns.OnPlayerUnit then ns.OnPlayerUnit(e, CheckGear) else ns.On(e, CheckGear) end
end
-- items a gear question could not read yet (not loaded): their arrival is a "gear" notice
local missed, missedN = {}, 0
local function Missed(x)
  if type(x) == "string" then
    local id = tonumber(x:match("item:(%d+)"))
    if id and not missed[id] then
      if missedN >= 200 then missed, missedN = {}, 0 end
      missed[id], missedN = true, missedN + 1
    end
  elseif type(x) == "table" then
    for _, l in ipairs(x) do Missed(l) end
  end
end
ns.On("GET_ITEM_INFO_RECEIVED", function(_, itemID)
  local id = ns.Num(itemID)
  if id and missed[id] then
    missed[id], missedN = nil, missedN - 1
    if #callbacks > 0 then Notify("gear") end
  end
end)
local function Asked()
  if snapW == nil and #callbacks > 0 then snapW, snapClass, snapArmor = Snap() end
end

function API.GearValue(link)
  local v, a, b, c = ns.GearValue(link)
  if #callbacks > 0 then
    Asked()
    if v == nil then Missed(link) end
  end
  return v, a, b, c
end
-- (3) Is a better than b for the player? a, b: an item link, a list of links (a two-hand weapon against both hands)
-- or nil (an empty slot). 1, -1 or 0, then the value gain a - b; nil while unknown. Wearing (armor type, level, class)
-- is the caller's question.
-- (7) gear: a list of links the set pieces are counted in (default what you wear); third return: the part of the gain
-- from set bonuses
local function GearList(gear)
  if type(gear) ~= "table" then return nil end
  local out = {}
  for _, link in ipairs(gear) do if type(link) == "string" then out[#out + 1] = link end end
  return out
end
function API.GearCompare(a, b, gear)
  local sign, gain, setGain = ns.GearCompare(a, b, nil, nil, GearList(gear))
  if #callbacks > 0 then
    Asked()
    if sign == nil then Missed(a) Missed(b) end
  end
  return sign, gain, setGain
end
-- (3) The stat weights for the player (strength, agility, stamina, intellect, spirit; a copy) and the class ID
-- (26.11.2026) with the secondary weights of the talent tree as named fields (Engine/Gear.lua SPEC_WEIGHTS)
function API.GearWeights()
  local w, class = ns.GearWeights()
  if not w then return nil end
  local copy = {}
  for k, v in pairs(w) do copy[k] = v end
  return copy, class
end

-- (5) The weights of the player's spec in points (str agi sta int spi, hit crit shit scrit per 1 %, dps per 1 weapon DPS,
-- ap rap sd sd_<school> heal mp5 hp5 def dodge parry block bv wskill pen), then class ID and talent tree (0 = none).
-- own true: with your own numbers (SetGearOverrides), else the spec's defaults (hit and crit: their worth now).
function API.GearShownWeights(own, tree)
  local w, class, tree = ns.GearShownWeights(own and true or false, tree)
  if not w then return nil end
  local copy = {}
  for k, v in pairs(w) do copy[k] = v end
  return copy, class, tree
end
-- (5) Your own numbers for the spec of class/tree (same keys as GearShownWeights; nil or {} clears them). They count
-- only while you play that class and tree. Not kept by DonData: the caller sets them again after each login.
function API.SetGearOverrides(class, tree, values)
  local copy
  if type(values) == "table" then
    copy = {}
    for k, v in pairs(values) do if type(k) == "string" and tonumber(v) then copy[k] = tonumber(v) end end
  end
  ns.GearSetOverrides(class, tree, copy)
  Notify("gear")
  return true
end

-- (6) Every set of a class (default: the player's): a list of { tree, str, agi, sta, int, spi, hitk, critk, hit, crit,
-- shit, cur and the other keys with a weight (def, dodge, sd ...) }; tree 0 = the levelling spec. Then the class IDs
-- that have sets. Copies.
function API.GearSpecs(class)
  local myClass = ns.GearSpec()
  local list = ns.GearSpecs(class or myClass)
  local out = {}
  for i, e in ipairs(list or {}) do
    local c = {}
    for k, v in pairs(e) do c[k] = v end
    out[i] = c
  end
  local classes = {}
  for i, id in ipairs(ns.GEAR_SPEC_CLASSES) do classes[i] = id end
  return list and out or nil, classes
end
-- (6) The player's class, the tree the weights use now, the tree by talents, the tree chosen by hand (nil: by talents)
function API.GearTrees()
  local c, t = ns.GearSpec()
  return c, t, ns.GearAutoTree(), ns.GearChosenTree()
end
-- (6) Choose the tree of the player's class by hand (0 to 3, 4 where the class has a set 4: the druid's Bear, never
-- given by the talents; nil or a tree without a set: by talents again). Counts for every answer (arrow,
-- percent, Questdon's rewards) until changed or the next login (the caller sets it again).
function API.SetGearTree(tree)
  ns.GearSetTree(tree)
  if #callbacks > 0 then snapW = nil end
  Notify("gear")
  return true
end
-- (6) The value of an item for one tree of the player's class (your own numbers of that tree included), like GearValue
function API.GearValueFor(link, tree)
  local w, class = ns.GearWeightsFor(tree)
  if not w then return nil end
  return ns.GearValue(link, w, class)
end
-- (6) Like GearCompare, for one tree of the player's class
function API.GearCompareFor(a, b, tree, gear)
  local w, class = ns.GearWeightsFor(tree)
  if not w then return nil end
  return ns.GearCompare(a, b, w, class, GearList(gear))
end
-- (7) The sets that change when a replaces b, for tree (nil: the active one) and gear (as GearCompare): nil when none,
-- else { { id, name, from, to, pieces, points, hint } } (from/to: pieces with b and with a; points in the tree's
-- weights; hint: a bonus without points, a changed spell or cooldown, comes or goes); a copy
function API.GearSetChange(a, b, tree, gear)
  local w, class
  if tree ~= nil then w, class = ns.GearWeightsFor(tree) else w, class = ns.GearWeights() end
  if not w then return nil end
  local _, changes = ns.GearSetGain(a, b, w, class, GearList(gear))
  if not changes then return nil end
  local out = {}
  for i, c in ipairs(changes) do
    out[i] = { id = c.id, name = c.name, from = c.from, to = c.to, pieces = c.pieces, points = c.points, hint = c.hint }
  end
  return out
end

-- (5) Lines for a diagnostics report (spec, damage, hit as the game counts it, caps, worth of hit and crit now)
function API.GearDiag() return ns.GearDiagLines() end
-- (6, 06.12.2026) Lines for one item: the game's raw item stats next to what DonData reads from it
function API.GearItemDiag(link) return ns.GearItemLines(link) end

-- every API function in a scope of its own (Core.lua ns.ScopeCall)
for k, f in pairs(API) do
  if type(f) == "function" then API[k] = function(...) return ns.ScopeCall(f, ...) end end
end

DonDataAPI = API
ns.DonDataAPI = API
