-- Fishing in EasyFind: what each zone's water and each fishing pool gives,
-- found by name, with the water itself on the map and GPS to its nearest shore.
local _, ns = ...
local API = EasyFind and EasyFind.API
if not (API and API.VERSION == 1) then return end

local L = ns.L
if (API.MINOR or 0) < 1 then
    print("|cff66ccff" .. L["EXT_NAME"] .. ":|r " .. L["NEEDS_EASYFIND"])
    return
end
-- This client's data file (Data_<Client>.lua); none loads elsewhere.
local D = ns.DATA
if not D then return end

local KEY = "fishing"
local ZONES_KEY = "fishingZones"
local ICON = "Interface\\AddOns\\EasyFind_Fishing\\fish"
local POOL_ICON = 136245          -- Trade_Fishing
local FISHING_SPELL = 7620
local NO_MISS = 95                -- above the base skill, every cast lands
local MAX_LISTED = 3              -- sources named in a row's subtext
local MAX_TOOLTIP = 12
local SCALE = 10000               -- outline points in the data: map 0-1 times this
local OPEN_SEA = -2
local SCRAP = 0.0005              -- water past a border under this share of a map
local NONE = {}

local C_Item, C_Map = C_Item, C_Map
local sformat, tconcat, tsort, mhuge, mmin = string.format, table.concat, table.sort, math.huge, math.min
local mmax, mabs, floor = math.max, math.abs, math.floor
local gmatch, tonumber = string.gmatch, tonumber

local function Say(text)
    print("|cff66ccff" .. L["EXT_NAME"] .. ":|r " .. text)
end

local function DB()
    EasyFindFishingDB = EasyFindFishingDB or {}
    return EasyFindFishingDB
end

local function OtherShown() return DB().otherCatches ~= false end

-- The water's fill on the world map: violet unless the player picked another.
local WATER = { 0.67, 0.35, 0.94 }
local function WaterColor() return DB().waterColor or WATER end
local function SetWaterColor(color) DB().waterColor = color end

-- ==== the data, indexed once ===============================================

-- Spots as tables, the GPS's own shape; water spots say so.
local function SpotList(flat, water)
    local spots = {}
    for k = 1, #flat, 3 do spots[#spots + 1] = { mapID = flat[k], x = flat[k + 1], y = flat[k + 2], water = water } end
    return spots
end

-- Each catch's chance per cast in percent, where the data has one.
local function Pcts(t)
    local pct = {}
    for k, id in ipairs(t.items) do pct[id] = t.chance and t.chance[k] end
    return pct
end

-- item id -> { pools = { pool index }, areas = { area id }, quest = true when only on its quest }
local sources = {}
local function Source(id)
    local s = sources[id]
    if not s then
        s = { pools = {}, areas = {}, quest = true }
        sources[id] = s
    end
    return s
end

for i, pool in ipairs(D.pools) do
    pool.spotList = SpotList(pool.spots)
    pool.pct = Pcts(pool)
    for _, id in ipairs(pool.items) do
        local s = Source(id)
        s.pools[#s.pools + 1] = i
        s.quest = false
    end
end

-- A zone map's spots, for a subzone whose table covers no water of its own.
local mapSpots = {}
local function OnMap(spots)
    for _, spot in ipairs(spots) do
        local list = mapSpots[spot.mapID] or {}
        mapSpots[spot.mapID] = list
        list[#list + 1] = spot
    end
end
for _, pool in ipairs(D.pools) do OnMap(pool.spotList) end

-- The map an area is listed on: the one the client files it under, unless
-- none of its water is there (The Veiled Sea, filed under Silithus, lies off
-- Tanaris): then the map holding most of it.
local function HomeMap(area)
    local count = {}
    for _, spot in ipairs(area.spotList) do count[spot.mapID] = (count[spot.mapID] or 0) + 1 end
    for uid in pairs(area.water or NONE) do count[uid] = (count[uid] or 0) + 1 end
    if not next(count) or (area.map and count[area.map]) then return area.map end
    local home, most = nil, 0
    for uid, n in pairs(count) do
        if n > most or (n == most and uid < home) then home, most = uid, n end
    end
    return home
end

local OTHER = D.other or {}
local anySkill = false
for areaID, area in pairs(D.areas) do
    area.spotList = SpotList(area.spots or {}, not area.inside)
    area.pct = Pcts(area)
    area.map = HomeMap(area)
    -- A dungeon's water: its spot is the entrance, never its zone's water.
    if area.inside then
        for _, spot in ipairs(area.spotList) do spot.inside = true end
    else
        OnMap(area.spotList)
    end
    if area.skill then anySkill = true end
    for _, id in ipairs(area.items) do
        local s = Source(id)
        s.areas[#s.areas + 1] = areaID
        s.quest = false
    end
    for _, id in ipairs(area.quest or {}) do
        local s = Source(id)
        s.areas[#s.areas + 1] = areaID
    end
end

-- A zone map's fishing areas (its own table and its subzones'; a strip of
-- a neighbor's water past the border stays the neighbor's) and the pools
-- whose water is on it.
local zoneAreas, poolsOn = {}, {}
local function AddTo(index, uid, value)
    local list = index[uid] or {}
    index[uid] = list
    list[#list + 1] = value
end
for areaID, area in pairs(D.areas) do
    if area.map then AddTo(zoneAreas, area.map, areaID) end
end
for _, list in pairs(zoneAreas) do tsort(list) end
-- A pool's maps: its water's and spawn points', else its zones'.
for i, pool in ipairs(D.pools) do
    local maps = {}
    for uid in pairs(pool.water or NONE) do maps[uid] = true end
    for _, spot in ipairs(pool.spotList) do maps[spot.mapID] = true end
    for _, a in ipairs(pool.areas or NONE) do
        local uid = D.areas[a] and D.areas[a].map
        if uid then maps[uid] = true end
    end
    pool.maps = maps
    for uid in pairs(maps) do AddTo(poolsOn, uid, i) end
end

local function Gives(area, id)
    for _, v in ipairs(area.items) do if v == id then return true end end
    for _, v in ipairs(area.quest or NONE) do if v == id then return true end end
    return false
end

local function PoolGives(pool, id)
    for _, v in ipairs(pool.items) do if v == id then return true end end
    return false
end

local function AreaName(areaID)
    local name = C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaID)
    if name and name ~= "" then return name end
    local area = D.areas[areaID]
    local info = area and area.map and C_Map.GetMapInfo(area.map)
    return info and info.name or tostring(areaID)
end

local function MapName(mapID)
    local info = C_Map.GetMapInfo(mapID)
    return info and info.name or tostring(mapID)
end

-- A name the client lacks: the data's, the item asked of the server once.
local events = CreateFrame("Frame")
local pending, requested = {}, {}
local function ItemName(id)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
    if name then return name end
    name = D.names[id] or tostring(id)
    if C_Item.RequestLoadItemDataByID and not requested[id] then
        requested[id], pending[id] = true, name
        events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        C_Item.RequestLoadItemDataByID(id)
    end
    return name
end

-- ==== fishing skill ========================================================

-- The character's fishing skill and what its pole and lure add, from the
-- classic skill list or the profession slots; nil before it learns fishing.
local function FishingSkill()
    if GetNumSkillLines and GetSkillLineInfo then
        local fishing = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(FISHING_SPELL))
            or (GetSpellInfo and GetSpellInfo(FISHING_SPELL))
        for i = 1, GetNumSkillLines() do
            local name, header, _, rank, _, bonus = GetSkillLineInfo(i)
            if not header and name == fishing then return rank, bonus or 0 end
        end
    end
    if GetProfessions and GetProfessionInfo then
        local _, _, _, fishing = GetProfessions()
        if fishing then return select(3, GetProfessionInfo(fishing)), select(8, GetProfessionInfo(fishing)) or 0 end
    end
    return nil
end

-- Every cast lands from here (the level a zone is searched by).
local function ZoneLevel(area)
    return area.skill and area.skill + NO_MISS or nil
end

-- A water's skills: the first that lands fish there (1 cast in 20), and
-- the one from which every cast lands, 95 above its base.
local function SkillRange(area)
    if not area.skill then return nil end
    return mmax(1, area.skill), area.skill + NO_MISS
end

local function SkillNote(area)
    local first, sure = SkillRange(area)
    return first and sformat(L["NOTE_SKILL_FMT"], first, sure) or nil
end

-- The note's state for your fishing skill, lures and gear counted, which
-- EasyFind paints (MINOR 18): every cast lands, fish get away, none bite.
-- No Fishing learned is skill 0: every water out of reach.
local function SkillState(area)
    local first, sure = SkillRange(area)
    if not first then return nil end
    local rank, bonus = FishingSkill()
    local mine = (rank or 0) + (bonus or 0)
    if mine >= sure then return "good" end
    if mine >= first then return "warn" end
    return "bad"
end

-- What the two numbers mean, under a water's skill line.
local function SkillLines(tt, area)
    local first, sure = SkillRange(area)
    if not first then return end
    tt:AddLine(first > 1 and sformat(L["TT_SKILL_FIRST_FMT"], first) or L["TT_SKILL_ANY"], 0.7, 0.7, 0.7, true)
    tt:AddLine(sformat(L["TT_SKILL_SURE_FMT"], sure), 0.7, 0.7, 0.7, true)
end

local function SkillText(area)
    local first, sure = SkillRange(area)
    if not first then return nil end
    local text = sformat(L["SKILL_FMT"], first, sure)
    local mine, bonus = FishingSkill()
    if mine then
        if bonus > 0 then
            text = sformat(L["SKILL_YOURS_BONUS_FMT"], text, mine, bonus)
        else
            text = sformat(L["SKILL_YOURS_FMT"], text, mine)
        end
    end
    return text
end

-- ==== chances and hours ====================================================


-- The waters worth going to for a fish: those giving it at a quarter of its
-- best chance or more (every one where no chance is known).
local WORTH = 0.25
local function Worth(id, areas)
    local best = 0
    for _, a in ipairs(areas) do
        local pct = D.areas[a].pct[id] or 0
        if pct > best then best = pct end
    end
    if best == 0 then return areas end
    local out = {}
    for _, a in ipairs(areas) do
        if (D.areas[a].pct[id] or 0) >= best * WORTH then out[#out + 1] = a end
    end
    return out
end

-- The likeliest first, then by name.
local function ByChance(a, b)
    if a.pct ~= b.pct then return a.pct > b.pct end
    return a.name < b.name
end

local MONTHS = { "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER",
                 "OCTOBER", "NOVEMBER", "DECEMBER" }
local MONTH_DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

local function DayOfYear(month, day)
    for m = 1, month - 1 do day = day + MONTH_DAYS[m] end
    return day
end

local function DateText(doy)
    doy = (doy - 1) % 365 + 1
    local m = 1
    while doy > MONTH_DAYS[m] do doy, m = doy - MONTH_DAYS[m], m + 1 end
    local key = MONTHS[m]
    return sformat(L["DATE_FMT"], doy, _G["MONTH_" .. key] or (key:sub(1, 1) .. key:sub(2):lower()))
end

local function Clock(minute)
    minute = minute % 1440
    return sformat("%02d:%02d", floor(minute / 60), minute % 60)
end

local function Until(minutes)
    if minutes >= 2880 then return sformat(L["IN_DAYS_FMT"], floor(minutes / 1440)) end
    if minutes >= 60 then return sformat(L["IN_HOURS_FMT"], floor(minutes / 60)) end
    return sformat(L["IN_MINUTES_FMT"], minutes)
end

-- A timed catch's hours or season as text, server time, and whether it
-- bites now: true, or the minutes until it does (nil without a date).
local function When(id)
    local w = D.when and D.when[id]
    if not w then return nil end
    if w.day then
        local first, len = w.day[1], w.day[2]
        local h, m = GetGameTime()
        local now = h * 60 + m
        local text = sformat(L["RANGE_FMT"], Clock(first), Clock(first + len))
        if (now - first) % 1440 < len then return text, true end
        return text, (first - now) % 1440
    end
    local first, len = DayOfYear(w.year[1], w.year[2]), w.year[3]
    local text = sformat(L["RANGE_FMT"], DateText(first), DateText(first + floor(len)))
    local cal = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    if not cal then return text end
    local today = DayOfYear(cal.month, cal.monthDay)
    if (today - first) % 365 < len then return text, true end
    return text, ((first - today) % 365) * 1440
end

-- ==== places ===============================================================

local function PlayerWorld()
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    local ci, wp = C_Map.GetWorldPosFromMapPos(map, pos)
    if not wp then return nil end
    local x, y = wp:GetXY()
    return ci, x, y
end

-- A zone map's place in the world: its continent, its corner and the
-- world steps of its x and y, read once.
local frames = {}
local function Frame(uid)
    local f = frames[uid]
    if f == nil then
        local ci, w00 = C_Map.GetWorldPosFromMapPos(uid, CreateVector2D(0, 0))
        local _, w10 = C_Map.GetWorldPosFromMapPos(uid, CreateVector2D(1, 0))
        local _, w01 = C_Map.GetWorldPosFromMapPos(uid, CreateVector2D(0, 1))
        f = false
        if w00 and w10 and w01 then
            local x0, y0 = w00:GetXY()
            local x1, y1 = w10:GetXY()
            local x2, y2 = w01:GetXY()
            f = { ci = ci, x0 = x0, y0 = y0, ux = x1 - x0, uy = y1 - y0, vx = x2 - x0, vy = y2 - y0 }
        end
        frames[uid] = f
    end
    return f
end

-- Squared world distance from (ci, px, py) to a point of a map; huge on
-- another continent.
local function Dist2(uid, x, y, ci, px, py)
    local f = Frame(uid)
    if not (f and ci and f.ci == ci) then return mhuge end
    local dx = f.x0 + x * f.ux + y * f.vx - px
    local dy = f.y0 + x * f.uy + y * f.vy - py
    return dx * dx + dy * dy
end

-- Spots by distance from the player (those on another continent last).
local order = {}
local function Sorted(spots)
    local ci, px, py = PlayerWorld()
    wipe(order)
    for i = 1, #spots do
        local s = spots[i]
        order[#order + 1] = { spot = s, d = Dist2(s.mapID, s.x, s.y, ci, px, py) }
    end
    tsort(order, function(a, b) return a.d < b.d end)
    return order
end

-- Areas nearest first by their nearest water spot, else their map's middle;
-- by name among ties (another continent).
local function NearestAreas(ids)
    local ci, px, py = PlayerWorld()
    local list = {}
    for k, id in ipairs(ids) do
        local area, d = D.areas[id], mhuge
        for _, s in ipairs(area.spotList) do d = mmin(d, Dist2(s.mapID, s.x, s.y, ci, px, py)) end
        if d == mhuge and area.map then d = Dist2(area.map, 0.5, 0.5, ci, px, py) end
        list[k] = { id = id, d = d, name = AreaName(id) }
    end
    tsort(list, function(a, b)
        if a.d ~= b.d then return a.d < b.d end
        return a.name < b.name
    end)
    return list
end

-- The nearest spot the GPS can reach, skipping any in `skip`.
local function Nearest(spots, skip)
    for _, e in ipairs(Sorted(spots)) do
        if not (skip and skip[e.spot]) and API.CallAction("gps", "canNavigate", e.spot) ~= false then
            return e.spot
        end
    end
    return nil
end

local function Dest(spot, name)
    local step = L["STEP_POOL"]
    if spot.inside then step = L["STEP_DUNGEON"] elseif spot.water then step = L["STEP_WATER"] end
    return { name = name, mapID = spot.mapID, x = spot.x, y = spot.y, icon = POOL_ICON, step = step }
end

-- A row's spots: a pool's spawn points; a zone's water; a catch's pools
-- and the water of the zones it is caught in.
local function RowSpots(row)
    if row.pool then
        local pool = D.pools[row.pool]
        if #pool.spotList > 0 or not pool.areas then return pool.spotList end
        -- No known spawn point: the water of the zones it is fished in.
        local out = {}
        for _, areaID in ipairs(pool.areas) do
            for _, spot in ipairs(D.areas[areaID] and D.areas[areaID].spotList or {}) do out[#out + 1] = spot end
        end
        return out
    end
    if row.zoneMap and not row.fishItem then return mapSpots[row.zoneMap] or {} end
    if row.areaID then
        local area = D.areas[row.areaID]
        if #area.spotList > 0 then return area.spotList end
        return area.map and mapSpots[area.map] or {}
    end
    local s = row.fishItem and sources[row.fishItem]
    if not s then return {} end
    -- A fish listed under a zone: that zone's spots only.
    local uid = row.zoneMap
    local out = {}
    local function Add(list)
        for _, spot in ipairs(list) do
            if not uid or spot.mapID == uid then out[#out + 1] = spot end
        end
    end
    for _, i in ipairs(s.pools) do Add(D.pools[i].spotList) end
    for _, areaID in ipairs(uid and s.areas or Worth(row.fishItem, s.areas)) do Add(D.areas[areaID].spotList) end
    return out
end

-- ==== water ================================================================

-- A ring's runs as map 0-1 points, read once: { across, pts }, across
-- saying what lies past the run (0 shore, an area's water, -1 another map,
-- -2 the open sea past the shore's reach). The data keeps each run's points
-- as one string, a third of the memory of a table of numbers.
local decoded = setmetatable({}, { __mode = "k" })
local function Runs(ring)
    local runs = decoded[ring]
    if runs then return runs end
    runs = {}
    for k = 1, #ring, 2 do
        local raw, pts = ring[k + 1], {}
        if type(raw) == "string" then
            for v in gmatch(raw, "-?%d+") do pts[#pts + 1] = tonumber(v) / SCALE end
        else
            for i = 1, #raw do pts[i] = raw[i] / SCALE end
        end
        runs[#runs + 1] = { across = ring[k], pts = pts }
    end
    decoded[ring] = runs
    return runs
end

-- Rings into a map's region: each filled; a run stroked unless the water
-- goes on into a piece of the same region or onto another map.
local function AddRings(region, rings, pieces)
    for _, ring in ipairs(rings) do
        local fill = {}
        for _, run in ipairs(Runs(ring)) do
            local pts = run.pts
            -- each run ends on the next one's first point
            for i = 1, #pts - 2 do fill[#fill + 1] = pts[i] end
            local across = run.across
            if across == 0 then
                region.edges[#region.edges + 1] = pts
                region.shore[#region.shore + 1] = pts
            elseif across == OPEN_SEA or (across > 0 and not pieces[across]) then
                region.edges[#region.edges + 1] = pts
            end
        end
        region.fill[#region.fill + 1] = fill
    end
end

local function Set(list)
    local set = {}
    for _, v in ipairs(list) do set[v] = true end
    return set
end

-- What a row's water is made of: its areas (a set), its pools, and the one
-- map it keeps to. A zone row is its map's water; a fish listed under one,
-- the part of it that gives the fish.
local function WaterOf(row)
    if row.pool then
        local pool = D.pools[row.pool]
        if pool.water then return NONE, { row.pool } end
        return Set(pool.areas or NONE), NONE
    end
    local uid = row.zoneMap
    if not uid and row.areaID then
        local area = D.areas[row.areaID]
        if area.water then return { [row.areaID] = true }, NONE end
        if area.inside then return NONE, NONE end   -- a dungeon's: nothing to draw
        uid = area.map   -- a subzone with no water of its own table: its zone's
    end
    if uid then
        local id, set, pools = row.fishItem, {}, {}
        for _, a in ipairs(zoneAreas[uid] or NONE) do
            if not id or Gives(D.areas[a], id) then set[a] = true end
        end
        for _, i in ipairs(poolsOn[uid] or NONE) do
            if not id or PoolGives(D.pools[i], id) then pools[#pools + 1] = i end
        end
        return set, pools, uid
    end
    local s = row.fishItem and sources[row.fishItem]
    if not s then return NONE, NONE end
    return Set(Worth(row.fishItem, s.areas)), s.pools
end

-- A row's water, one region a map: { mapID, fill = { ring }, edges =
-- { line }, shore = { line }, dots = { x, y, ... } }: rings, lines and its
-- schools' spots as flat map 0-1 points.
local function Regions(row)
    local pieces, pools, only = WaterOf(row)
    local byMap, list = {}, {}
    local function On(uid)
        local r = byMap[uid]
        if not r then
            r = { mapID = uid, fill = {}, edges = {}, shore = {}, dots = {} }
            byMap[uid] = r
            list[#list + 1] = r
        end
        return r
    end
    for areaID in pairs(pieces) do
        local area = D.areas[areaID]
        for uid, rings in pairs(area.water or NONE) do
            if not only or uid == only then
                local r = On(uid)
                AddRings(r, rings, pieces)
                -- Water on the map the area is listed under, not past its border.
                if uid == area.map then r.home = true end
            end
        end
    end
    for _, i in ipairs(pools) do
        for uid, rings in pairs(D.pools[i].water or NONE) do
            if not only or uid == only then
                local r = On(uid)
                AddRings(r, rings, NONE)
                r.home = true
            end
        end
        for _, spot in ipairs(D.pools[i].spotList) do
            if not only or spot.mapID == only then
                local dots = On(spot.mapID).dots
                dots[#dots + 1] = spot.x
                dots[#dots + 1] = spot.y
            end
        end
    end
    tsort(list, function(a, b) return a.mapID < b.mapID end)
    return list
end

-- The share of its map a region's rings cover.
local function Share(region)
    local total = 0
    for _, ring in ipairs(region.fill) do
        local sum, n = 0, #ring
        for i = 1, n, 2 do
            local j = i + 2 < n and i + 2 or 1
            sum = sum + ring[i] * ring[j + 1] - ring[j] * ring[i + 1]
        end
        total = total + mabs(sum) / 2
    end
    return total
end

-- EasyFind's areas(row): the regions, named, with the step the GPS says.
-- A scrap of a neighbor's water past its border is left off a map.
local function Areas(row)
    local out = {}
    for _, r in ipairs(Regions(row)) do
        if r.home or #r.dots > 0 or Share(r) >= SCRAP then
            out[#out + 1] = { mapID = r.mapID, fill = r.fill, edges = r.edges, dots = r.dots, name = row.name,
                              step = L["STEP_WATER"] }
        end
    end
    return out
end

-- The shore point nearest the player that the GPS can reach (open water's
-- edge where a region has no shore); a region it cannot reach is passed over.
local function NearestShore(regions)
    local ci, px, py = PlayerWorld()
    local skip = {}
    while true do
        local bx, by, bestD, best = nil, nil, mhuge, nil
        for _, r in ipairs(regions) do
            if not skip[r] then
                for _, line in ipairs(#r.shore > 0 and r.shore or r.edges) do
                    for i = 1, #line, 2 do
                        local d = Dist2(r.mapID, line[i], line[i + 1], ci, px, py)
                        if not best or d < bestD then bx, by, bestD, best = line[i], line[i + 1], d, r end
                    end
                end
            end
        end
        if not best then return nil end
        local dest = { mapID = best.mapID, x = bx, y = by }
        if API.CallAction("gps", "canNavigate", dest) ~= false then return dest, best end
        skip[best] = true
    end
end

local function Place(row)
    local regions = Regions(row)
    -- A sliver past a border (Silverpine's water on Hillsbrad's map) only
    -- when no water on its own map has a shore the GPS reaches.
    local home = {}
    for _, r in ipairs(regions) do
        if r.home then home[#home + 1] = r end
    end
    local dest, region = NearestShore(home)
    if not dest and #home < #regions then dest, region = NearestShore(regions) end
    if dest then
        dest.name, dest.icon, dest.step = row.name, row.icon or POOL_ICON, L["STEP_WATER"]
        dest.area = { mapID = region.mapID, fill = region.fill }
        return dest
    end
    -- No outline yet, or no shore the GPS reaches (a city's canal): the water's spots.
    local spot = Nearest(RowSpots(row))
    return spot and Dest(spot, row.name) or nil
end

local function HasGPS() return API.HasAction("gps", "navigate") end

local function Navigate(dest)
    if HasGPS() then API.CallAction("gps", "navigate", dest, { popout = true }) end
end

local function Directions(row)
    local dest = Place(row)
    if not dest then return Say(L["NO_SPOT"]) end
    Navigate(dest)
end

-- A pool stands at some of its spawn points at a time: each "Next spawn
-- point" is the nearest not yet sent to this session, then from the start.
local visited = setmetatable({}, { __mode = "k" })
local function NextSpot(row)
    local spots = RowSpots(row)
    local seen = visited[spots] or {}
    visited[spots] = seen
    local spot = Nearest(spots, seen)
    if not spot and next(seen) then
        Say(sformat(L["ALL_VISITED_FMT"], row.name))
        wipe(seen)
        spot = Nearest(spots, seen)
    end
    if not spot then return Say(L["NO_SPOT"]) end
    seen[spot] = true
    Navigate(Dest(spot, row.name))
end

-- ==== rows =================================================================

local function Listed(names)
    if #names <= MAX_LISTED then return tconcat(names, ", ") end
    local shown = {}
    for i = 1, MAX_LISTED do shown[i] = names[i] end
    return sformat(L["MORE_FMT"], tconcat(shown, ", "), #names - MAX_LISTED)
end

-- A catch's schools, and its open water (byZone: zones, each at its best
-- water), each the likeliest first.
local function SourceNames(id, pools, areas, byZone)
    local schools, list, zone = {}, {}, {}
    for _, i in ipairs(pools) do schools[#schools + 1] = { name = D.pools[i].name, pct = D.pools[i].pct[id] or 0 } end
    for _, a in ipairs(areas) do
        local area = D.areas[a]
        local pct, uid = area.pct[id] or 0, byZone and area.map
        local e = uid and zone[uid]
        if e then
            if pct > e.pct then e.pct = pct end
        else
            e = { name = uid and MapName(uid) or AreaName(a), pct = pct }
            if uid then zone[uid] = e end
            list[#list + 1] = e
        end
    end
    tsort(schools, ByChance)
    tsort(list, ByChance)
    local schoolNames, waterNames = {}, {}
    for k, e in ipairs(schools) do schoolNames[k] = e.name end
    for k, e in ipairs(list) do waterNames[k] = e.name end
    return schoolNames, waterNames
end

-- "Oily Blackmouth School, or open water in Wetlands, Darkshore"
local function Where(schools, waters)
    if #schools == 0 then return Listed(waters) end
    if #waters == 0 then return Listed(schools) end
    return sformat(L["SCHOOLS_OR_WATER_FMT"], Listed(schools), Listed(waters))
end

local function CatchText(id, quest, schools, waters)
    local where = Where(schools, waters)
    if quest then return sformat(L["CATCH_QUEST_FMT"], where) end
    local when = When(id)
    if when then return sformat(L["CATCH_TIMED_FMT"], when, where) end
    return sformat(L["CATCH_SUBTEXT_FMT"], where)
end

-- A catch's pools and areas on one zone map.
local function InZone(uid, id)
    local pools, areas = {}, {}
    for _, i in ipairs(poolsOn[uid] or NONE) do
        if PoolGives(D.pools[i], id) then pools[#pools + 1] = i end
    end
    for _, a in ipairs(zoneAreas[uid] or NONE) do
        if Gives(D.areas[a], id) then areas[#areas + 1] = a end
    end
    return pools, areas
end

local function ItemIcon(id)
    return C_Item.GetItemIconByID and C_Item.GetItemIconByID(id) or POOL_ICON
end

-- A school wears its likeliest catch's icon; open water keeps the pole.
local function SchoolIcon(pool)
    local best, at = -1, nil
    for _, id in ipairs(pool.items) do
        local pct = pool.pct[id] or 0
        if not OTHER[id] and pct > best then best, at = pct, id end
    end
    return at and ItemIcon(at) or POOL_ICON
end

local function PoolMaps(pool)
    local seen, names = {}, {}
    if #pool.spotList == 0 and pool.areas then
        for _, areaID in ipairs(pool.areas) do names[#names + 1] = AreaName(areaID) end
        tsort(names)
        return names
    end
    for _, spot in ipairs(pool.spotList) do
        if not seen[spot.mapID] then
            seen[spot.mapID] = true
            names[#names + 1] = MapName(spot.mapID)
        end
    end
    tsort(names)
    return names
end

local function ByName(a, b) return a.name < b.name end

-- Lists built once; the skill the zone list was built with.
local built, builtRank, builtBonus = {}, nil, nil

-- Once per row built: EasyFind lets the frame go when its share is spent.
local function NoPause() end
local SliceCheckpoint = (API.MINOR or 0) >= 12 and API.SliceCheckpoint or NoPause

-- Fish first, then the pools, then the catches mobs also drop.
local function CatchRows()
    built[KEY] = true
    local fish, pools, other = {}, {}, {}
    local showOther = OtherShown()
    for id, s in pairs(sources) do
        SliceCheckpoint()
        local isOther = OTHER[id] or false
        if showOther or not isOther then
            local list = isOther and other or fish
            list[#list + 1] = { name = ItemName(id), fishItem = id, itemID = id, other = isOther, icon = ItemIcon(id),
                                searchCommandDesc = CatchText(id, s.quest, SourceNames(id, s.pools, s.areas, true)),
                                keywords = { "fish", "fishing" } }
        end
    end
    for i, pool in ipairs(D.pools) do
        SliceCheckpoint()
        pools[#pools + 1] = { name = pool.name, pool = i, icon = SchoolIcon(pool),
                              searchCommandDesc = sformat(L["POOL_SUBTEXT_FMT"], Listed(PoolMaps(pool))),
                              keywords = { "fishing", "pool", "school" } }
    end
    tsort(fish, ByName)
    tsort(pools, ByName)
    tsort(other, ByName)
    for _, r in ipairs(pools) do fish[#fish + 1] = r end
    for _, r in ipairs(other) do fish[#fish + 1] = r end
    return fish
end

local function Browse(row) return not row.other end

-- The catch rows, kept for the pages under @fishing.
local catches
local function AllCatches()
    catches = CatchRows()
    return catches
end

-- Nearest water first, by the zone it is in, then by name.
local function NearestFirst(list)
    local ci, px, py = PlayerWorld()
    local far = {}
    local function Far(uid)
        far[uid] = far[uid] or Dist2(uid, 0.5, 0.5, ci, px, py)
        return far[uid]
    end
    local near = {}
    for _, row in ipairs(list) do
        local s, best = sources[row.fishItem], math.huge
        for _, a in ipairs(s.areas) do
            if D.areas[a].map then best = mmin(best, Far(D.areas[a].map)) end
        end
        for _, i in ipairs(s.pools) do
            for uid in pairs(D.pools[i].maps) do best = mmin(best, Far(uid)) end
        end
        near[row] = best
    end
    tsort(list, function(a, b)
        if near[a] ~= near[b] then return near[a] < near[b] end
        return a.name < b.name
    end)
    return list
end

local function FishWhere(keep)
    local out = {}
    for _, row in ipairs(catches or AllCatches()) do
        if row.fishItem and not row.other and keep(row.fishItem) then out[#out + 1] = row end
    end
    return NearestFirst(out)
end

local function NotCaught(id) return not (DB().caught and DB().caught[id]) end
local function BitesNow(id) return select(2, When(id)) == true end

-- @fishing uncaught and, where some fish keep hours or a season, @fishing now.
local pages
local function Pages()
    if pages then return pages end
    pages = { { title = L["PAGE_NOT_CAUGHT"], words = { L["PAGE_NOT_CAUGHT"]:lower(), "uncaught", "not caught", "new" },
                rows = function() return FishWhere(NotCaught) end } }
    if D.when and next(D.when) then
        pages[2] = { title = L["PAGE_BITES_NOW"], words = { L["PAGE_BITES_NOW"]:lower(), "biting", "now" },
                     rows = function() return FishWhere(BitesNow) end }
    end
    return pages
end

-- A zone map's own table: the area named as the map.
local ownArea
local function OwnArea(uid)
    if not ownArea then
        ownArea = {}
        for map, list in pairs(zoneAreas) do
            local name = MapName(map)
            for _, a in ipairs(list) do
                if D.areas[a].map == map and AreaName(a) == name then ownArea[map] = a end
            end
        end
    end
    return ownArea[uid]
end

local function ZoneKeywords(area)
    local keywords = { "fishing", "fish", "skill" }
    local level = area and ZoneLevel(area)
    if level then
        keywords[#keywords + 1] = tostring(level)
        if area.skill > 0 then keywords[#keywords + 1] = tostring(area.skill) end
    end
    return keywords
end

-- A row a zone map, its subzones' water in it; a row a subzone with a
-- table of its own.
local function ZoneRows()
    local out = {}
    local rank, bonus = FishingSkill()
    built[ZONES_KEY], builtRank, builtBonus = true, rank, bonus
    local mine = DB().mySkillOnly and rank and rank + bonus
    local function Fits(area) return not (mine and area and area.skill and area.skill > mine) end
    for uid in pairs(zoneAreas) do
        SliceCheckpoint()
        local own = OwnArea(uid)
        local area = own and D.areas[own]
        if Fits(area) then
            local level = area and ZoneLevel(area)
            out[#out + 1] = { name = sformat(L["ZONE_NAME_FMT"], MapName(uid)), zoneMap = uid, ownArea = own, icon = POOL_ICON,
                              mapID = uid, wholeZone = true, level = level, note = area and SkillNote(area), noteState = area and SkillState(area),
                              searchCommandDesc = area and SkillText(area), keywords = ZoneKeywords(area) }
        end
    end
    for areaID, area in pairs(D.areas) do
        SliceCheckpoint()
        if not (area.map and OwnArea(area.map) == areaID) and Fits(area) then
            local level = ZoneLevel(area)
            out[#out + 1] = { name = sformat(L["ZONE_NAME_FMT"], AreaName(areaID)), areaID = areaID, icon = POOL_ICON,
                              mapID = area.map, level = level, note = SkillNote(area), noteState = SkillState(area),
                              searchCommandDesc = SkillText(area), keywords = ZoneKeywords(area) }
        end
    end
    tsort(out, ByName)
    return out
end

-- Its best chance among areas, and that area (the first with none known).
local function BestIn(id, areas)
    local best, at = 0, nil
    for _, a in ipairs(areas) do
        local pct = D.areas[a].pct[id] or 0
        if pct > best or not at then best, at = pct, a end
    end
    return best, at
end

-- Its chance in the zone's own water; a zone with none of its own, its
-- best subzone's. Subzones and pools have rows of their own.
local function ZonePct(uid, id, areas)
    local own = OwnArea(uid)
    if own then return D.areas[own].pct[id] or 0 end
    return BestIn(id, areas)
end

-- A fish in one zone: its part of the fish's water there. In a zone's
-- list ranked by the zone's own water (a catch only a subzone gives names
-- that water); in a fish's, the whole zone, its best water's skill.
local function FishInZone(id, uid, name, ownWater)
    local pools, areas = InZone(uid, id)
    local schools, waters = SourceNames(id, pools, areas)
    local best, at = BestIn(id, areas)
    local pct, note, state
    if ownWater then
        pct = ZonePct(uid, id, areas)
        if pct == 0 and at and best > 0 then note = sformat(L["NOTE_AT_FMT"], AreaName(at)) end
    else
        pct = best
        note = at and SkillNote(D.areas[at]) or nil
        state = at and SkillState(D.areas[at]) or nil
    end
    return { name = name, fishItem = id, itemID = id, zoneMap = uid, mapID = uid, wholeZone = not ownWater,
             other = OTHER[id] or false, pct = pct, note = note, noteState = state,
             icon = ItemIcon(id), searchCommandDesc = CatchText(id, sources[id].quest, schools, waters),
             keywords = { "fish", "fishing" } }
end

-- A fish's zones, nearest first.
local function FishZones(id)
    local s, maps = sources[id], {}
    for _, a in ipairs(s.areas) do
        local uid = D.areas[a].map
        if uid then maps[uid] = true end
    end
    for _, i in ipairs(s.pools) do
        for uid in pairs(D.pools[i].maps) do maps[uid] = true end
    end
    local ci, px, py = PlayerWorld()
    local out = {}
    for uid in pairs(maps) do
        local row = FishInZone(id, uid, MapName(uid))
        row.d = Dist2(uid, 0.5, 0.5, ci, px, py)
        out[#out + 1] = row
    end
    tsort(out, function(a, b)
        if a.d ~= b.d then return a.d < b.d end
        return a.name < b.name
    end)
    return out
end

-- A zone row's fish, the likeliest first, then the catches mobs also drop;
-- a fish row's zones.
local function Children(row)
    if row.fishItem then return not row.zoneMap and FishZones(row.fishItem) or nil end
    local uid = row.zoneMap
    if not uid then return nil end
    local ids = {}
    for _, a in ipairs(zoneAreas[uid] or NONE) do
        for _, id in ipairs(D.areas[a].items) do ids[id] = true end
        for _, id in ipairs(D.areas[a].quest or NONE) do ids[id] = true end
    end
    for _, i in ipairs(poolsOn[uid] or NONE) do
        for _, id in ipairs(D.pools[i].items) do ids[id] = true end
    end
    local fish, other = {}, {}
    local showOther = OtherShown()
    for id in pairs(ids) do
        if showOther or not OTHER[id] then
            local list = OTHER[id] and other or fish
            list[#list + 1] = FishInZone(id, uid, ItemName(id), true)
        end
    end
    tsort(fish, ByChance)
    tsort(other, ByChance)
    for _, r in ipairs(other) do fish[#fish + 1] = r end
    return fish
end

-- ==== the rows' gestures ===================================================

local function InsertChatLink(link)
    local active = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if active and active:IsShown() then
        active:Insert(link)
    elseif not (ChatEdit_InsertLink and ChatEdit_InsertLink(link)) and ChatFrame_OpenChat then
        ChatFrame_OpenChat(link)
    end
end

-- A click shows the row's water once EasyFind draws it (ShowPlaces says
-- true); until then, and on Ctrl+click, it gives directions. No pins.
local function Select(row)
    if IsShiftKeyDown() and row.itemID then
        local link = select(2, C_Item.GetItemInfo(row.itemID))
        if link then InsertChatLink(link) end
        return
    end
    -- Alt: the catch's page of sources (what it cooks into, who sells it).
    if IsAltKeyDown() and row.itemID and API.ShowItemSources and API.ShowItemSources(row.itemID) then return end
    if not IsControlKeyDown() and API.ShowPlaces then
        local zone = row.areaID or (row.zoneMap and not row.fishItem)
        if API.ShowPlaces(zone and ZONES_KEY or KEY, row) then return end
    end
    Directions(row)
end

-- EasyFind 5.x with MINOR 17 lists a row in its map tab and draws its water.
local SHOWS_MAP = (API.MINOR or 0) >= 17
local function Hint(row)
    if SHOWS_MAP then
        return { click = L["HINT_SHOW_MAP"], ctrl = HasGPS() and L["HINT_DIRECTIONS"] or nil, shift = row.itemID and L["HINT_LINK"] or nil,
                 alt = row.itemID and API.ShowItemSources and L["HINT_SOURCES"] or nil }
    end
    return { click = L["HINT_DIRECTIONS"], shift = row.itemID and L["HINT_LINK"] or nil }
end

local function Menu(row)
    if not (row.pool and #D.pools[row.pool].spotList > 0 and HasGPS()) then return nil end
    return {
        { kind = "action", label = L["MENU_NEXT_SPAWN"], tooltip = L["MENU_NEXT_SPAWN_TT"], onClick = function() NextSpot(row) end },
    }
end

local function Line(tt, left, right)
    if right then tt:AddDoubleLine(left, right, 1, 1, 1, 0.7, 0.7, 0.7) else tt:AddLine(left, 1, 1, 1) end
end

local function More(tt, n)
    tt:AddLine(sformat(L["TT_MORE_FMT"], n), 0.7, 0.7, 0.7)
end

-- A water's catch, the likeliest first.
local function ItemLines(tt, items, pct)
    local list = {}
    local showOther = OtherShown()
    for _, id in ipairs(items) do
        if showOther or not OTHER[id] then list[#list + 1] = { name = ItemName(id), pct = pct[id] or 0 } end
    end
    tsort(list, ByChance)
    for k, e in ipairs(list) do
        if k > MAX_TOOLTIP then return More(tt, #list - MAX_TOOLTIP) end
        Line(tt, e.name)
    end
end

-- ==== your catches ===========================================================

-- The zone a map lies in (a city's or a cave's own map climbs to it).
local function ZoneMapOf(uid)
    for _ = 1, 4 do
        local info = uid and C_Map.GetMapInfo(uid)
        if not (info and info.mapType and info.mapType > 3 and info.parentMapID) then return uid end
        uid = info.parentMapID
    end
    return uid
end

-- Each fishing catch counted on the zone it was fished in:
-- EasyFindFishingDB.caught[itemID][zone map] = how many.
local function RecordCatch()
    if not IsFishingLoot() then return end
    local uid = ZoneMapOf(C_Map.GetBestMapForUnit("player"))
    if not uid then return end
    local caught = DB().caught or {}
    DB().caught = caught
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        local id = link and tonumber(link:match("item:(%d+)"))
        if id then
            local mine = caught[id] or {}
            caught[id] = mine
            mine[uid] = (mine[uid] or 0) + (select(3, GetLootSlotInfo(slot)) or 1)
        end
    end
end

-- How many of a catch you have landed, and in the zone of the row.
local function CaughtLine(tt, id, uid)
    local mine = DB().caught and DB().caught[id]
    local total = 0
    for _, n in pairs(mine or NONE) do total = total + n end
    if total == 0 then
        tt:AddLine(L["NOT_CAUGHT"], 0.7, 0.7, 0.7)
    elseif uid and mine[uid] then
        tt:AddLine(sformat(L["CAUGHT_IN_FMT"], total, mine[uid], MapName(uid)), 0.7, 0.7, 0.7)
    else
        tt:AddLine(sformat(L["CAUGHT_FMT"], total), 0.7, 0.7, 0.7)
    end
end

-- A timed catch's hours or season, green while it bites.
local function WhenLine(tt, id)
    local text, now = When(id)
    if not text then return end
    text = sformat(L["TT_BITES_FMT"], text)
    if now == true then
        tt:AddDoubleLine(text, L["BITES_NOW"], 1, 0.82, 0, 0.25, 1, 0.25)
    elseif now then
        tt:AddDoubleLine(text, Until(now), 1, 0.82, 0, 0.7, 0.7, 0.7)
    else
        tt:AddLine(text, 1, 0.82, 0)
    end
end

local function Tooltip(row, tt)
    if row.fishItem then
        local id = row.fishItem
        tt:SetItemByID(id)
        tt:AddLine(" ")
        CaughtLine(tt, id, row.zoneMap)
        WhenLine(tt, id)
        local s = sources[id]
        local pools, areas = s.pools, s.areas
        if row.zoneMap then pools, areas = InZone(row.zoneMap, id) end
        if #pools > 0 then
            tt:AddLine(L["TT_SCHOOLS"], 1, 0.82, 0)
            for _, i in ipairs(pools) do Line(tt, D.pools[i].name) end
        end
        local list = NearestAreas(areas)
        if #list > 0 then tt:AddLine(L["TT_OPEN_WATER"], 1, 0.82, 0) end
        for k, e in ipairs(list) do
            if #pools + k > MAX_TOOLTIP then
                More(tt, #list - k + 1)
                break
            end
            Line(tt, e.name, SkillNote(D.areas[e.id]))
        end
        return true
    end
    if row.pool then
        local pool = D.pools[row.pool]
        tt:SetText(pool.name, 1, 1, 1)
        tt:AddLine(L["TT_CATCH"], 1, 0.82, 0)
        ItemLines(tt, pool.items, pool.pct)
        tt:AddLine(" ")
        tt:AddLine(L["TT_SPAWNS_IN"], 1, 0.82, 0)
        tt:AddLine(tconcat(PoolMaps(pool), ", "), 1, 1, 1, true)
        if #pool.spotList > 0 then tt:AddLine(sformat(L["TT_POOL_SPOTS_FMT"], #pool.spotList), 0.7, 0.7, 0.7) end
        return true
    end
    if row.zoneMap then
        local area = row.ownArea and D.areas[row.ownArea]
        tt:SetText(row.name, 1, 1, 1)
        local skill = area and SkillText(area)
        if skill then
            tt:AddLine(skill, 0.7, 0.7, 0.7)
            SkillLines(tt, area)
        end
        tt:AddLine(L["TT_CATCH"], 1, 0.82, 0)
        local fish = Children(row)
        for i = 1, mmin(#fish, MAX_TOOLTIP) do Line(tt, fish[i].name, fish[i].note) end
        if #fish > MAX_TOOLTIP then More(tt, #fish - MAX_TOOLTIP) end
        return true
    end
    if row.areaID then
        local area = D.areas[row.areaID]
        tt:SetText(row.name, 1, 1, 1)
        if area.inside then tt:AddLine(L["TT_INSIDE"], 0.7, 0.7, 0.7, true) end
        local skill = SkillText(area)
        if skill then
            tt:AddLine(skill, 0.7, 0.7, 0.7)
            SkillLines(tt, area)
        end
        tt:AddLine(L["TT_CATCH"], 1, 0.82, 0)
        ItemLines(tt, area.items, area.pct)
        return true
    end
    return false
end

-- ==== registration =========================================================

local function GetMySkill() return DB().mySkillOnly == true end
local function SetMySkill(on)
    if on then DB().mySkillOnly = true else DB().mySkillOnly = nil end
    API.RefreshSearchProvider(ZONES_KEY)
end

local function SetOther(on)
    if on then DB().otherCatches = nil else DB().otherCatches = false end
    API.RefreshSearchProvider(KEY)
end

API.RegisterExtension({
    id = KEY,
    name = L["EXT_NAME"],
    description = L["EXT_DESC"],
    icon = ICON,
    keywords = { "fishing", "fish", "pool" },
    scope = KEY,
    settings = function(page, kit)
        local below = kit.Title(page, L["EXT_NAME"], L["SETTINGS_HINT"])
        local other = kit.Checkbox(page, L["OPT_OTHER"], OtherShown, SetOther, L["OPT_OTHER_TIP"])
        other:SetPoint("TOPLEFT", below, "BOTTOMLEFT", -8, -8)   -- its label under the title's first letter
        local last = other
        if anySkill then
            last = kit.Checkbox(page, L["OPT_MY_SKILL"], GetMySkill, SetMySkill, L["OPT_MY_SKILL_TIP"])
            last:SetPoint("TOPLEFT", other, "BOTTOMLEFT", 0, -4)
        end
        if kit.Color then
            local water = kit.Color(page, L["OPT_WATER_COLOR"], WaterColor, SetWaterColor, nil, WATER)
            water:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -4)
        end
    end,
    resetSettings = function()
        SetOther(true)
        SetMySkill(false)
        SetWaterColor(nil)
    end,
})

-- The fish and the pools, searched by name like any other row.
API.RegisterSearchProvider({
    key = KEY,
    label = L["PROVIDER_LABEL"],
    extension = KEY,
    catalog = true,
    eager = true,
    words = { "fish", "fishing", "pool", "pools", "school" },
    aliases = { "fishing", "fish" },
    options = { { label = L["OPT_OTHER"], tooltip = L["OPT_OTHER_TIP"], get = OtherShown, set = SetOther } },
    rows = AllCatches,
    browse = Browse,
    pages = Pages,
    select = Select,
    tooltip = Tooltip,
    hint = Hint,
    menu = Menu,
    place = Place,
    areas = Areas,
    areaColor = WaterColor,
    children = Children,
})

-- The zones' water: only when "fishing" or "fish" is typed.
API.RegisterSearchProvider({
    key = ZONES_KEY,
    label = L["ZONES_LABEL"],
    extension = KEY,
    catalog = true,
    lazy = true,
    words = { "fish", "fishing" },
    options = anySkill and { { label = L["OPT_MY_SKILL"], tooltip = L["OPT_MY_SKILL_TIP"], get = GetMySkill, set = SetMySkill } } or nil,
    rows = ZoneRows,
    select = Select,
    tooltip = Tooltip,
    hint = Hint,
    place = Place,
    areas = Areas,
    areaColor = WaterColor,
    children = Children,
})

-- EasyFind's page of a catch's sources lists this water in its own Fished
-- in's place (MINOR 18): the schools, then each zone nearest first with
-- its fishing range, as map rows with directions.
local function Flat(spots)
    local out = {}
    for _, spot in ipairs(spots) do
        out[#out + 1], out[#out + 2], out[#out + 3] = spot.mapID, spot.x, spot.y
    end
    return out
end

local function FishedIn(itemID)
    local s = sources[itemID]
    if not s then return nil end
    local rows = {}
    for _, i in ipairs(s.pools) do
        local pool = D.pools[i]
        if #pool.spotList > 0 then
            rows[#rows + 1] = { name = pool.name, spots = Flat(pool.spotList), note = L["NOTE_SCHOOL"],
                                icon = SchoolIcon(pool) }
        end
    end
    for _, zone in ipairs(FishZones(itemID)) do
        local spots = RowSpots(zone)
        if #spots > 0 then
            rows[#rows + 1] = { name = zone.name, spots = Flat(spots), note = zone.note or L["NOTE_OPEN_WATER"],
                                icon = POOL_ICON }
        end
    end
    return { sections = { { key = "fished", replace = true, label = L["SOURCES_FISHED"], rows = rows } } }
end

if (API.MINOR or 0) >= 18 and API.RegisterItemSources then API.RegisterItemSources(KEY, FishedIn) end

-- A built list again, a second after its last change.
local due = {}
local function Refresh(key)
    if not built[key] or due[key] then return end
    due[key] = true
    C_Timer.After(1, function()
        due[key] = nil
        API.RefreshSearchProvider(key)
    end)
end

-- The fish rows take a name the server sends in the client's language; the
-- zone rows follow the fishing skill (the event fires for every skill).
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("LOOT_OPENED")
events:SetScript("OnEvent", function(self, event, itemID)
    if event == "LOOT_OPENED" then return RecordCatch() end
    if event == "GET_ITEM_INFO_RECEIVED" then
        local used = pending[itemID]
        if not used then return end
        pending[itemID] = nil
        if not next(pending) then self:UnregisterEvent("GET_ITEM_INFO_RECEIVED") end
        local name = C_Item.GetItemNameByID(itemID)
        if name and name ~= used then Refresh(KEY) end
        return
    end
    if not built[ZONES_KEY] then return end
    local rank, bonus = FishingSkill()
    if rank ~= builtRank or bonus ~= builtBonus then Refresh(ZONES_KEY) end
end)
