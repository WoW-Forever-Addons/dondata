local _, ns = ...

---------------------------------------------------------------------------
-- (03.12.2026, Daniel chose the four new ForeverDB sources; offen/questdon.md "Sammelorte und Rares aus ForeverDB")
-- Rare spawns from Data/Rares.lua (tools/open/build_rares.py, ForeverDB's Data/Rares.lua). Only the data part; the map
-- symbols are Questdon's (GatherPins.lua). Every field keeps its source: "s" seen in WoW Forever by ForeverDB players,
-- "c" Classic data (CMaNGOS, may differ in Forever).
--   ns.Rare(id)          { id, name, level ("23" or "23-24"), levelSrc, rank (4 rare, 2 rare elite), rankSrc,
--                          respawnMin, respawnMax (seconds or nil), new (Forever added it), placesSrc,
--                          loot = { { item, quality, chance (percent), src, name }, ... } } or nil
--   ns.RaresOnMap(mapID) the places of the rares on that zone map { { id =, x = 0-1, y = 0-1 }, ... }, sorted by id;
--                        the same table every time (read only)
--   ns.RareIDs()         every rare's id, sorted (tests, /qd diag)
-- Read only on demand: the index of the maps is made at the first question. Forever only: without the data, empty.
---------------------------------------------------------------------------
local B36 = {}
for i = 0, 35 do B36[("0123456789abcdefghijklmnopqrstuvwxyz"):sub(i + 1, i + 1)] = i end
local EMPTY = {}
local parsed, byMap = {}, nil

function ns.Rare(id)
  id = tonumber(id)
  if not id then return nil end
  local r = parsed[id]
  if r ~= nil then return r or nil end
  local row = type(ns.RARES) == "table" and ns.RARES[id]
  if type(row) ~= "string" then parsed[id] = false return nil end
  local f = {}
  for part in (row .. "|"):gmatch("([^|]*)|") do f[#f + 1] = part end
  if #f < 11 then parsed[id] = false return nil end
  r = { id = id, name = f[1], level = f[2] ~= "" and f[2] or nil, levelSrc = f[3], rank = tonumber(f[4]), rankSrc = f[5],
    respawnMin = tonumber(f[6]), respawnMax = tonumber(f[7]), new = f[8] == "n", placesSrc = f[9], loot = {} }
  for e in f[11]:gmatch("[^~]+") do
    local item, q, chance, src, name = e:match("^(%d+),(%d+),([%d%.]+),(%a),(.*)$")
    if item and (src == "s" or src == "c") then
      r.loot[#r.loot + 1] = { item = tonumber(item), quality = tonumber(q), chance = tonumber(chance), src = src, name = name }
    end
  end
  parsed[id] = r
  return r
end

local function Index()
  byMap = {}
  if type(ns.RARES) ~= "table" then return end
  local ids = ns.RareIDs()
  for _, id in ipairs(ids) do
    local places = ns.RARES[id]:match("^[^|]*|[^|]*|[^|]*|[^|]*|[^|]*|[^|]*|[^|]*|[^|]*|[^|]*|([^|]*)|")
    for mapID, pts in (places or ""):gmatch("(%d+):([0-9a-z]+)") do
      mapID = tonumber(mapID)
      local list = byMap[mapID]
      if not list then list = {} byMap[mapID] = list end
      for i = 1, #pts - 3, 4 do
        local a, b, c, d = B36[pts:sub(i, i)], B36[pts:sub(i + 1, i + 1)], B36[pts:sub(i + 2, i + 2)], B36[pts:sub(i + 3, i + 3)]
        if a and b and c and d then list[#list + 1] = { id = id, x = (a * 36 + b) / 1000, y = (c * 36 + d) / 1000 } end
      end
    end
  end
end

function ns.RaresOnMap(mapID)
  if not byMap then Index() end
  return byMap[tonumber(mapID) or -1] or EMPTY
end

function ns.RareIDs()
  local out = {}
  if type(ns.RARES) == "table" then
    for id, row in pairs(ns.RARES) do if type(id) == "number" and type(row) == "string" then out[#out + 1] = id end end
  end
  table.sort(out)
  return out
end
