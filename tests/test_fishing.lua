-- Fishing.lua against a stand-in EasyFind and a small data set: the catch
-- found from its pools and zones, rows ordered fish, pools, other, the
-- "Other catches" switch, a row per zone map listing its fish, levels as
-- keywords, a fish's water drawn as one shape, GPS to the nearest shore,
-- the click gestures, "Next spawn point" walking a pool's points once,
-- catch chances and the hours or season a timed catch bites.
-- Run: lua tests/test_fishing.lua
local ROOT = (arg and arg[0] or ""):match("^(.-)tests[/\\]") or "./"

local providers, navigated, unreachable, shown = {}, {}, {}, {}
local refreshed, eventHandlers = {}, {}
local db = {}
local extension
local player = { map = 10, x = 0.1, y = 0.1 }
local skill, bonus = 150, 0
local ctrl, shift, alt = false, false, false
local gps = true
local clock, today = { h = 20, m = 0 }, { month = 6, monthDay = 1 }

EasyFind = { API = {
    VERSION = 1, MINOR = 1,
    RegisterExtension = function(def) extension = def end,
    RegisterSearchProvider = function(def) providers[def.key] = def end,
    RefreshSearchProvider = function(key) refreshed[#refreshed + 1] = key end,
    HasAction = function() return gps end,
    CallAction = function(_, action, dest)
        if action == "canNavigate" then return not unreachable[dest] end
        if action == "navigate" then navigated[#navigated + 1] = dest end
    end,
} }
-- Every map one continent, in yards = map units * 1000.
local MAP_NAMES = { [10] = "Elwynn Forest", [20] = "Azshara", [30] = "Undercity" }
C_Map = {
    GetBestMapForUnit = function() return player.map end,
    GetPlayerMapPosition = function() return { x = player.x, y = player.y } end,
    GetWorldPosFromMapPos = function(_, pos)
        return 1, { GetXY = function() return pos.x * 1000, pos.y * 1000 end }
    end,
    GetAreaInfo = function(id)
        return ({ [1] = "Elwynn Forest", [2] = "Azshara", [3] = "Undercity", [4] = "Ruins of Eldarath",
                  [5] = "Shore of Azshara" })[id] or (id >= 100 and "Area " .. id or nil)
    end,
    GetMapInfo = function(id) return { name = MAP_NAMES[id] or ("Map " .. id) } end,
}
CreateVector2D = function(x, y) return { x = x, y = y } end
local uncached, requests = {}, {}
C_Item = {
    GetItemNameByID = function(id) if not uncached[id] then return "Item " .. id end end,
    GetItemIconByID = function() return 1 end,
    GetItemInfo = function() end,
    RequestLoadItemDataByID = function(id) requests[#requests + 1] = id end,
}
GetNumSkillLines = function() return 1 end
GetSkillLineInfo = function() return "Fishing", false, false, skill, 0, bonus end
C_Spell = { GetSpellName = function() return "Fishing" end }
C_Timer = { After = function(_, fn) fn() end }
CreateFrame = function()
    local f = { RegisterEvent = function() end, UnregisterEvent = function() end }
    f.SetScript = function(_, script, fn) if script == "OnEvent" then eventHandlers[#eventHandlers + 1] = { f, fn } end end
    return f
end
GetGameTime = function() return clock.h, clock.m end
local loot = { fishing = true, items = {} }
IsFishingLoot = function() return loot.fishing end
GetNumLootItems = function() return #loot.items end
GetLootSlotLink = function(slot) return "|cff9d9d9d|Hitem:" .. loot.items[slot][1] .. "::::|h[x]|h|r" end
GetLootSlotInfo = function(slot) return 1, "x", loot.items[slot][2] end
C_DateAndTime = { GetCurrentCalendarTime = function() return today end }
IsShiftKeyDown = function() return shift end
IsControlKeyDown = function() return ctrl end
IsAltKeyDown = function() return alt end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
print = function() end

local ns = {}
local function Load(file)
    local chunk = assert(loadfile(ROOT .. file))
    chunk("EasyFind_Fishing", ns)
end
Load("Locales/enUS.lua")
-- Azshara's water: two squares side by side, its own (2) west of a seam
-- with its shore's (5); each run ends on the next one's first point.
local W = 10000
ns.DATA = {
    areas = {
        [1] = { skill = -20, map = 10, items = { 100, 101, 200 }, spots = { 10, 0.3, 0.3 } },
        [2] = { skill = 205, map = 20, items = { 102, 106 }, chance = { 5, 30 }, quest = { 103 },
                spots = { 20, 0.6, 0.6, 20, 0.8, 0.8 },
                water = { [20] = { { 0, { 0.7 * W, 0.7 * W, 0.5 * W, 0.7 * W, 0.5 * W, 0.5 * W, 0.7 * W, 0.5 * W },
                                     5, { 0.7 * W, 0.5 * W, 0.7 * W, 0.7 * W } } } } },
        [3] = { skill = nil, map = 30, items = { 101 }, spots = {} },
        [4] = { skill = 205, map = 20, items = { 102 }, chance = { 40 }, spots = {} },
        [5] = { skill = 205, map = 20, items = { 105, 106 }, chance = { 12, 20 }, spots = {},
                water = { [20] = { { 2, { 0.7 * W, 0.7 * W, 0.7 * W, 0.5 * W },
                                     0, { 0.7 * W, 0.5 * W, 0.9 * W, 0.5 * W, 0.9 * W, 0.7 * W, 0.7 * W, 0.7 * W } } } } },
    },
    pools = {
        { name = "Eel Swarm", items = { 102 }, chance = { 80 }, spots = { 20, 0.5, 0.5, 20, 0.9, 0.9, 10, 0.2, 0.2 },
          water = { [10] = { { 0, { 0.19 * W, 0.19 * W, 0.21 * W, 0.19 * W, 0.21 * W, 0.21 * W, 0.19 * W, 0.21 * W, 0.19 * W, 0.19 * W } } },
                    [20] = { { 0, { 0.88 * W, 0.88 * W, 0.92 * W, 0.88 * W, 0.92 * W, 0.92 * W, 0.88 * W, 0.92 * W, 0.88 * W, 0.88 * W } } } } },
        { name = "Glimmerpool", items = { 104 }, spots = {}, areas = { 2 } },
    },
    other = { [200] = true },
    when = { [101] = { day = { 1080, 1080 } }, [106] = { year = { 3, 20, 182.5 } } },
    names = {},
}
Load("Fishing.lua")
setmetatable(_G, { __newindex = function(t, k, v) rawset(t, k, v) end })
EasyFindFishingDB = db
local requestsAtLoad = #requests

local catch, zones = providers.fishing, providers.fishingZones

-- Another copy of the extension on its own data; the main copy's providers kept.
local function Fresh(data)
    local main = { fishing = providers.fishing, fishingZones = providers.fishingZones }
    local ns2 = {}
    assert(loadfile(ROOT .. "Locales/enUS.lua"))("EasyFind_Fishing", ns2)
    ns2.DATA = data
    assert(loadfile(ROOT .. "Fishing.lua"))("EasyFind_Fishing", ns2)
    local got = { fishing = providers.fishing, fishingZones = providers.fishingZones }
    providers.fishing, providers.fishingZones = main.fishing, main.fishingZones
    return got
end

-- A stand-in tooltip: its lines in order, a double line as "left | right".
local function Tip()
    local lines = {}
    local tt = { SetItemByID = function() end }
    function tt.SetText(_, text) lines[#lines + 1] = text end
    function tt.AddLine(_, text) lines[#lines + 1] = text end
    function tt.AddDoubleLine(_, left, right) lines[#lines + 1] = left .. " | " .. right end
    return tt, lines
end

local function Fire(event, ...)
    local h = eventHandlers[1]
    h[2](h[1], event, ...)
end
local function Find(rows, field, value)
    for _, r in ipairs(rows) do if r[field] == value then return r end end
end
local function Has(list, value)
    for _, v in ipairs(list) do if v == value then return true end end
    return false
end
local function Names(rows)
    local out = {}
    for _, r in ipairs(rows) do out[#out + 1] = r.name end
    return table.concat(out, ", ")
end

local tests = {}

-- Every fish asked of the server at login, both lists rebuilt on each
-- arrival and on every skill-up (weapon skills in a fight on Era).
function tests.noItemAskedAtLogin()
    assert(requestsAtLoad == 0, requestsAtLoad .. " items asked at load")
    wipe(requests)
    Fire("PLAYER_LOGIN")
    assert(#requests == 0, #requests .. " items asked at login")
end

function tests.aNameTheClientLacksIsAskedOnceAndRebuildsOnlyWhenItDiffers()
    uncached[105], uncached[106] = true, true
    ns.DATA.names[105], ns.DATA.names[106] = "Shore Fish", "Item 106"
    wipe(requests)
    local row = Find(catch.rows(), "fishItem", 105)
    assert(row.name == "Shore Fish", "the data's name while the client has none")
    catch.rows()
    assert(#requests == 2, "105 and 106 asked once each, not " .. #requests)
    uncached[105], uncached[106] = nil, nil
    wipe(refreshed)
    Fire("GET_ITEM_INFO_RECEIVED", 999, true)
    Fire("GET_ITEM_INFO_RECEIVED", 106, true)
    assert(#refreshed == 0, "another item, or the same name: nothing rebuilt")
    Fire("GET_ITEM_INFO_RECEIVED", 105, true)
    assert(#refreshed == 1 and refreshed[1] == "fishing", "the fish list alone: " .. table.concat(refreshed, ", "))
    ns.DATA.names[105], ns.DATA.names[106] = nil, nil
end

function tests.onlyAFishingSkillChangeRebuildsTheZoneList()
    zones.rows()
    wipe(refreshed)
    Fire("SKILL_LINES_CHANGED")
    assert(#refreshed == 0, "a weapon skill-up: nothing rebuilt")
    skill = 151
    Fire("SKILL_LINES_CHANGED")
    assert(#refreshed == 1 and refreshed[1] == "fishingZones", table.concat(refreshed, ", "))
    skill = 150
    zones.rows()
end

function tests.aFishsTooltipNamesItsNearestWaterFirstAndStopsAtTwelve()
    local areas = {}
    for k = 1, 14 do
        areas[100 + k] = { skill = 100, map = 10, items = { 300 }, spots = { 10, 0.1 + (15 - k) * 0.05, 0.1 } }
    end
    local copy = Fresh({ areas = areas, pools = {}, other = {}, names = {} })
    local row = Find(copy.fishing.rows(), "fishItem", 300)
    assert(row.searchCommandDesc == "Fishing: Elwynn Forest", "one zone, its areas in the tooltip: " .. row.searchCommandDesc)
    local tt, lines = Tip()
    copy.fishing.tooltip(row, tt)
    assert(lines[4] == "Area 114 | Fishing 100-195", "nearest first: " .. tostring(lines[4]))
    assert(lines[15] == "Area 103 | Fishing 100-195", tostring(lines[15]))
    assert(lines[16] == "2 more" and #lines == 16, "twelve, then the rest counted")
end

function tests.aPoolWithNoKnownSpawnOffersNoSpawnPoints()
    local pool = Find(catch.rows(), "pool", 2)
    assert(catch.menu(pool) == nil, "no Next spawn point")
    local tt, lines = Tip()
    catch.tooltip(pool, tt)
    for _, line in ipairs(lines) do assert(not line:find("spawn points"), line) end
end

function tests.shiftClickWithoutALinkStartsNoDirections()
    for i = #navigated, 1, -1 do navigated[i] = nil end
    shift = true
    catch.select(Find(catch.rows(), "fishItem", 102))
    shift = false
    assert(#navigated == 0, "Shift is the link, never directions")
end

local function HasLine(lines, text)
    for _, line in ipairs(lines) do if line == text then return true end end
    return false
end

function tests.aTimedCatchSaysWhenItBitesAndWhetherItDoesNow()
    local night = Find(catch.rows(), "fishItem", 101)
    assert(night.searchCommandDesc == "Fishing (18:00 to 12:00): Elwynn Forest, Undercity", night.searchCommandDesc)
    local tt, lines = Tip()
    clock.h = 20
    catch.tooltip(night, tt)
    assert(HasLine(lines, "Bites 18:00 to 12:00, server time | Now"), table.concat(lines, " / "))
    tt, lines = Tip()
    clock.h = 14
    catch.tooltip(night, tt)
    assert(HasLine(lines, "Bites 18:00 to 12:00, server time | In 4 h"), table.concat(lines, " / "))
    clock.h = 20
    local summer = Find(catch.rows(), "fishItem", 106)
    assert(summer.searchCommandDesc == "Fishing (20 March to 18 September): Azshara",
        summer.searchCommandDesc)
    tt, lines = Tip()
    today = { month = 1, monthDay = 1 }
    catch.tooltip(summer, tt)
    today = { month = 6, monthDay = 1 }
    assert(HasLine(lines, "Bites 20 March to 18 September, server time | In 78 days"), table.concat(lines, " / "))
end

function tests.tooltipsListTheLikeliestFirst_noNumbers()
    local tt, lines = Tip()
    catch.tooltip(Find(catch.rows(), "fishItem", 102), tt)
    local schools, eel, water, ruins
    for k, l in ipairs(lines) do
        if l == "Fished up in schools" then schools = k elseif l == "Eel Swarm" then eel = k
        elseif l == "Fished up in open water" then water = k elseif l == "Ruins of Eldarath | Fishing 205-300" then ruins = k end
    end
    assert(schools and eel == schools + 1 and water and water > eel and ruins and ruins > water,
        "a school under Schools, a zone's water under Open water: " .. table.concat(lines, " / "))
    tt, lines = Tip()
    zones.tooltip(Find(zones.rows(), "zoneMap", 20), tt)
    assert(lines[6] == "Item 106" and lines[7] == "Item 102" and lines[10] == "Item 105 | at Shore of Azshara",
        "its own water's chances, a subzone's or pool's catch after with none: " .. table.concat(lines, " / "))
    tt, lines = Tip()
    zones.tooltip(Find(zones.rows(), "areaID", 5), tt)
    assert(lines[6] == "Item 106" and lines[7] == "Item 105", "the likeliest first: " .. table.concat(lines, " / "))
end

-- The map tab lists a fish's zones under it; each is its water there.
function tests.aFishRowListsItsZones()
    local eel = Find(catch.rows(), "fishItem", 102)
    local list = catch.children(eel)
    assert(Names(list) == "Azshara, Elwynn Forest", Names(list))
    local azshara, elwynn = list[1], list[2]
    assert(azshara.zoneMap == 20 and azshara.fishItem == 102 and azshara.pct == 40, "its best water there: " .. azshara.pct)
    assert(azshara.searchCommandDesc == "Fishing: Eel Swarm, or open water in Ruins of Eldarath, Azshara",
        azshara.searchCommandDesc)
    assert(elwynn.searchCommandDesc == "Fishing: Eel Swarm", elwynn.searchCommandDesc)
    assert(catch.children(azshara) == nil, "a zone under a fish lists nothing")
    local regions = catch.areas(elwynn)
    assert(#regions == 1 and regions[1].mapID == 10, "Elwynn's part of the eel's water")
end

-- EasyFind's map tab (MINOR 17): a zone row heads its zone at its level,
-- a fish's zones and a zone's fish carry a note kept whole beside the name.
function tests.zoneRowsStandForTheirZoneAtTheirLevel()
    local rows = zones.rows()
    local azshara = Find(rows, "zoneMap", 20)
    assert(azshara.wholeZone and azshara.level == 300 and azshara.note == "Fishing 205-300", tostring(azshara.note))
    local ruins = Find(rows, "areaID", 4)
    assert(not ruins.wholeZone and ruins.level == 300 and ruins.mapID == 20, "a subzone: its level, its zone's map")
    assert(Find(rows, "zoneMap", 30).level == nil and Find(rows, "zoneMap", 30).note == nil, "an unknown level says nothing")
end

function tests.aFishsZonesNameTheirBestWaterAndItsSkill()
    local list = catch.children(Find(catch.rows(), "fishItem", 102))
    local azshara = Find(list, "zoneMap", 20)
    assert(azshara.wholeZone and azshara.mapID == 20, "the whole zone")
    assert(azshara.note == "Fishing 205-300", "its best water's skill: " .. tostring(azshara.note))
    assert(Find(list, "zoneMap", 10).note == nil, "a pool's zone alone: no water's chance to name")
end

function tests.aZonesFishNameASubzonesWaterWhenOnlyItGivesThem()
    local fish = zones.children(Find(zones.rows(), "zoneMap", 20))
    local summer = Find(fish, "fishItem", 106)
    assert(summer.note == nil and not summer.wholeZone and summer.mapID == 20, "its own water: no note")
    assert(Find(fish, "fishItem", 105).note == "at Shore of Azshara", tostring(Find(fish, "fishItem", 105).note))
    assert(Find(fish, "fishItem", 104).note == nil, "a pool's catch: no chance known")
end

function tests.withEasyFindsMapTab_aClickShowsTheMap()
    EasyFind.API.MINOR = 17
    local copy = Fresh({ areas = { [1] = { skill = -20, map = 10, items = { 100 }, spots = { 10, 0.3, 0.3 } } },
                         pools = {}, other = {}, names = {} })
    EasyFind.API.MINOR = 1
    local hint = copy.fishing.hint(Find(copy.fishing.rows(), "fishItem", 100))
    assert(hint.click == "Show on map" and hint.ctrl == "Directions" and hint.shift == "Link in chat")
end

function tests.everyCatchHasARowWithItsSources()
    local rows = catch.rows()
    local eel = Find(rows, "fishItem", 102)
    assert(eel, "the eel has a row")
    assert(eel.searchCommandDesc == "Fishing: Eel Swarm, or open water in Azshara",
        "schools, then open water, each the likeliest first: " .. eel.searchCommandDesc)
    local quest = Find(rows, "fishItem", 103)
    assert(quest.searchCommandDesc == "Fishing, while on its quest: Azshara", quest.searchCommandDesc)
    assert(Find(rows, "pool", 1).searchCommandDesc == "Fishing pool: Azshara, Elwynn Forest")
end

function tests.rowsComeFishThenPoolsThenOther()
    local rows = catch.rows()
    local kinds = {}
    for _, r in ipairs(rows) do kinds[#kinds + 1] = r.pool and "pool" or (r.other and "other" or "fish") end
    assert(table.concat(kinds, ",") == "fish,fish,fish,fish,fish,fish,fish,pool,pool,other", table.concat(kinds, ","))
    assert(rows[1].name < rows[2].name and rows[2].name < rows[3].name, "fish by name")
    assert(not catch.browse(rows[#rows]) and catch.browse(rows[1]), "the scope list leaves other catches out")
end

function tests.theOtherCatchesSwitchHidesThem()
    db.otherCatches = false
    assert(not Find(catch.rows(), "fishItem", 200), "hidden")
    db.otherCatches = nil
    assert(Find(catch.rows(), "fishItem", 200), "shown again")
end

function tests.aRowPerZoneMapAndPerSubzone()
    db.mySkillOnly = nil
    local rows = zones.rows()
    assert(Names(rows) == "Fishing in Azshara, Fishing in Elwynn Forest, Fishing in Ruins of Eldarath, "
        .. "Fishing in Shore of Azshara, Fishing in Undercity", Names(rows))
    local azshara = Find(rows, "zoneMap", 20)
    assert(azshara.mapID == 20 and not azshara.areaID, "the zone row is its map")
    assert(Find(rows, "areaID", 4), "a subzone with a table of its own keeps its row")
end

function tests.zonesSayTheirLevelAndCarryItAsKeywords()
    db.mySkillOnly = nil
    local rows = zones.rows()
    local elwynn, azshara, undercity = Find(rows, "zoneMap", 10), Find(rows, "zoneMap", 20), Find(rows, "zoneMap", 30)
    assert(elwynn.searchCommandDesc == "Fishing skill 1 to 75 (you have 150)", "fish from any skill: " .. elwynn.searchCommandDesc)
    assert(azshara.searchCommandDesc == "Fishing skill 205 to 300 (you have 150)", azshara.searchCommandDesc)
    assert(Has(azshara.keywords, "300") and Has(azshara.keywords, "205"), "both numbers searchable")
    assert(Has(elwynn.keywords, "75") and not Has(elwynn.keywords, "-20"), "no negative minimum")
    assert(undercity.searchCommandDesc == nil, "an unknown level says nothing")
end

function tests.onlyZonesICanFishUsesTheMinimum()
    db.mySkillOnly = true
    local rows = zones.rows()
    assert(#rows == 2 and not Find(rows, "zoneMap", 20), "Azshara and its subzones need 205, more than 150")
    bonus = 60
    rows = zones.rows()
    assert(#rows == 5, "150 + 60 can fish Azshara")
    assert(Find(rows, "zoneMap", 20).searchCommandDesc == "Fishing skill 205 to 300 (you have 150 + 60)")
    bonus, db.mySkillOnly = 0, nil
end

function tests.aZoneRowListsItsFishOneRowEach()
    local azshara = Find(zones.rows(), "zoneMap", 20)
    local fish = zones.children(azshara)
    assert(Names(fish) == "Item 106, Item 102, Item 103, Item 104, Item 105", "its own water's likeliest first: " .. Names(fish))
    for _, f in ipairs(fish) do assert(f.zoneMap == 20 and f.fishItem, "each a fish of this zone") end
    assert(Find(fish, "fishItem", 105).searchCommandDesc == "Fishing: Shore of Azshara")
    assert(zones.children(fish[1]) == nil, "a fish lists nothing")
end

function tests.aFishsWaterIsOneShape()
    local both = catch.areas(Find(catch.rows(), "fishItem", 106))
    assert(#both == 1 and both[1].mapID == 20, "one region on Azshara's map")
    assert(#both[1].fill == 2 and #both[1].edges == 2, "two pieces filled, the seam between them not stroked")
    local one = catch.areas(Find(catch.rows(), "fishItem", 105))
    assert(#one[1].fill == 1 and #one[1].edges == 2, "the shore's piece alone keeps its seam")
    local ring = one[1].fill[1]
    assert(#ring == 8 and ring[1] == 0.7 and ring[2] == 0.7, "four corners as map 0-1 points, none twice")
end

function tests.aFishUnderAZoneIsItsPartOfThatZone()
    local azshara = Find(zones.rows(), "zoneMap", 20)
    local eel = Find(zones.children(azshara), "fishItem", 102)
    local regions = zones.areas(eel)
    assert(#regions == 1 and regions[1].mapID == 20, "only Azshara's map, not the pool in Elwynn")
    assert(#regions[1].fill == 2, "Azshara's own water and the pool's there")
    assert(#zones.areas(azshara)[1].fill == 3, "the zone: both pieces and the pool")
end

function tests.directionsLeadToTheNearestShore()
    local shore = Find(catch.rows(), "fishItem", 105)
    local dest = catch.place(shore)
    assert(dest.mapID == 20 and dest.x == 0.7 and dest.y == 0.5, "the shore's corner nearest the player")
    assert(dest.area and dest.area.mapID == 20 and #dest.area.fill == 1, "the water it leads to")
    local eel = catch.place(Find(catch.rows(), "fishItem", 102))
    assert(eel.mapID == 10 and eel.x == 0.19, "the pool's water in the player's zone is nearer")
end

function tests.anUnreachableRegionIsSkipped()
    local pool = Find(catch.rows(), "pool", 1)
    local near = catch.place(pool)
    unreachable = setmetatable({}, { __index = function(_, d) return d.mapID == near.mapID end })
    local dest = catch.place(pool)
    unreachable = {}
    assert(near.mapID == 10 and dest.mapID == 20, "the next reachable map's water")
end

-- Water where a fish is rare is left out when better water gives it.
function tests.aFishsWaterLeavesOutWhereItIsRare()
    local eel = catch.areas(Find(catch.rows(), "fishItem", 102))
    for _, region in ipairs(eel) do
        assert(#region.fill == 1, "map " .. region.mapID .. ": the pool's water alone, not Azshara's 5% under 40%")
    end
end

-- A city's canal: no shore the GPS reaches, the water's own spots instead.
-- The water's edge toward the open sea is drawn, never led to: it lies out
-- in the water, the open sea's fatigue past it.
function tests.theOpenSeasEdgeIsDrawnNotLedTo()
    local W = 10000
    local copy = Fresh({ areas = { [1] = { skill = -20, map = 10, items = { 100 }, chance = { 50 }, spots = {},
        water = { [10] = { { 0, { 0.2 * W, 0.2 * W, 0.2 * W, 0.4 * W },
                             -2, { 0.2 * W, 0.4 * W, 0.6 * W, 0.4 * W, 0.6 * W, 0.2 * W, 0.2 * W, 0.2 * W } } } } } },
        pools = {}, other = {}, names = {} })
    local fish = Find(copy.fishing.rows(), "fishItem", 100)
    local region = copy.fishing.areas(fish)[1]
    assert(#region.edges == 2, "both edges stroked")
    player.x, player.y = 0.9, 0.3
    local dest = copy.fishing.place(fish)
    player.x, player.y = 0.1, 0.1
    assert(dest and dest.x == 0.2, "the shore, though the sea's edge lies nearer: " .. tostring(dest and dest.x))
end

function tests.anUnreachableShoreFallsBackToTheWatersSpots()
    unreachable = setmetatable({}, { __index = function(_, d) return not d.water end })
    local dest = catch.place(Find(catch.rows(), "fishItem", 106))
    unreachable = {}
    assert(dest and dest.mapID == 20 and dest.x == 0.6, "Azshara's nearest water spot")
end

-- An area filed under a map its water is not on (the Veiled Sea, filed
-- under Silithus, lies off Tanaris) is listed where its water is.
function tests.anAreaWithNoWaterOnItsFiledMap_isListedWhereItsWaterIs()
    local copy = Fresh({ areas = { [1] = { skill = -20, map = 10, items = { 100 }, chance = { 50 }, spots = { 10, 0.3, 0.3 } },
                                   [2] = { skill = 330, map = 30, items = { 101 }, chance = { 24 },
                                           spots = { 20, 0.5, 0.5, 20, 0.6, 0.6 } } },
                         pools = {}, other = {}, names = {} })
    local zoneRows = copy.fishingZones.rows()
    assert(Find(zoneRows, "zoneMap", 20) and not Find(zoneRows, "zoneMap", 30), Names(zoneRows))
    local fish = Find(copy.fishing.rows(), "fishItem", 101)
    assert(fish.searchCommandDesc == "Fishing: Azshara", fish.searchCommandDesc)
    local list = copy.fishing.children(fish)
    assert(#list == 1 and list[1].mapID == 20, "its zone: " .. Names(list))
    local dest = copy.fishing.place(list[1])
    assert(dest and dest.mapID == 20, "somewhere to lead to")
end

-- An area's water crossing onto a neighbor's map leads there only when its
-- own map's shore is out of reach.
function tests.waterPastABorderIsLedToOnlyWhenItsOwnMapsIsOutOfReach()
    local W = 10000
    local function Square(x, y, s)
        return { 0, { x * W, y * W, (x + s) * W, y * W, (x + s) * W, (y + s) * W, x * W, (y + s) * W, x * W, y * W } }
    end
    local copy = Fresh({ areas = { [1] = { skill = -20, map = 10, items = { 100 }, chance = { 50 }, spots = {},
        water = { [10] = { Square(0.8, 0.8, 0.1) }, [20] = { Square(0.15, 0.15, 0.01) } } } },
        pools = {}, other = {}, names = {} })
    local fish = Find(copy.fishing.rows(), "fishItem", 100)
    local dest = copy.fishing.place(fish)
    assert(dest and dest.mapID == 10, "its own map's water, though the sliver lies nearer: " .. tostring(dest and dest.mapID))
    unreachable = setmetatable({}, { __index = function(_, d) return d.mapID == 10 end })
    dest = copy.fishing.place(fish)
    unreachable = {}
    assert(dest and dest.mapID == 20, "the sliver when its own map's shore is out of reach")
end

-- A scrap of water past a border is left off the neighbor's map; a fair
-- piece of it is drawn there.
function tests.aScrapPastABorder_isLeftOffTheNeighborsMap()
    local W = 10000
    local function Square(x, y, s)
        return { 0, { x * W, y * W, (x + s) * W, y * W, (x + s) * W, (y + s) * W, x * W, (y + s) * W, x * W, y * W } }
    end
    local copy = Fresh({ areas = { [1] = { skill = -20, map = 10, items = { 100 }, chance = { 50 }, spots = {},
        water = { [10] = { Square(0.8, 0.8, 0.1) }, [20] = { Square(0.15, 0.15, 0.01) },
                  [30] = { Square(0.1, 0.1, 0.05) } } } },
        pools = {}, other = {}, names = {} })
    local maps = {}
    for _, r in ipairs(copy.fishing.areas(Find(copy.fishing.rows(), "fishItem", 100))) do maps[#maps + 1] = r.mapID end
    assert(table.concat(maps, " ") == "10 30", "its own map and the fair piece: " .. table.concat(maps, " "))
end

-- The data keeps each outline run as one string of whole numbers: drawn
-- exactly as the same run kept as a table.
function tests.anOutlineRunKeptAsAStringDrawsAsATable()
    local function Data(run)
        return { areas = { [1] = { skill = -20, map = 10, items = { 100 }, chance = { 50 }, spots = {},
            water = { [10] = { { 0, run } } } } }, pools = {}, other = {}, names = {} }
    end
    local asTable = Fresh(Data({ 2000, 2000, 4000, 2000, 4000, -100, 2000, 2000 }))
    local asString = Fresh(Data("2000,2000,4000,2000,4000,-100,2000,2000"))
    local a = asTable.fishing.areas(Find(asTable.fishing.rows(), "fishItem", 100))[1]
    local b = asString.fishing.areas(Find(asString.fishing.rows(), "fishItem", 100))[1]
    assert(#a.fill[1] == #b.fill[1] and #b.fill[1] > 0, "the same ring")
    for i, v in ipairs(a.fill[1]) do assert(b.fill[1][i] == v, "point " .. i) end
    assert(b.fill[1][6] == -0.01, "a point past the map's edge keeps its sign")
end

-- A dungeon's water has no map to draw on: listed under the zone its
-- entrance lies in, led to the entrance, never taken for the zone's water.
function tests.aDungeonsWaterIsListedAtItsEntrance()
    local copy = Fresh({ areas = {
        [1] = { skill = -20, map = 10, items = { 100 }, chance = { 50 }, spots = { 10, 0.3, 0.3 } },
        [718] = { skill = -20, map = 10, inside = true, items = { 100, 101 }, chance = { 20, 30 }, spots = { 10, 0.05, 0.05 } } },
        pools = {}, other = {}, names = {} })
    local rows = copy.fishingZones.rows()
    local dungeon = Find(rows, "areaID", 718)
    assert(dungeon and dungeon.mapID == 10, "listed on its entrance's zone map")
    local dest = copy.fishingZones.place(dungeon)
    assert(dest and dest.x == 0.05 and dest.step == "The dungeon's entrance. Its water is inside.",
           "led to the entrance: " .. tostring(dest and dest.step))
    assert(#copy.fishingZones.areas(dungeon) == 0, "no water drawn for it")
    local zone = Find(rows, "zoneMap", 10)
    local there = copy.fishingZones.place(zone)
    assert(there and there.x == 0.3, "the zone's own water, though the entrance lies nearer")
    local tt, lines = Tip()
    copy.fishingZones.tooltip(dungeon, tt)
    assert(lines[2] == "Its water is inside the dungeon. Directions lead to the entrance.", tostring(lines[2]))
end

function tests.dataWithoutOutlinesFallsBackToSpots()
    local smallfish = Find(catch.rows(), "fishItem", 100)
    assert(#catch.areas(smallfish) == 0, "Elwynn has no outline in this data")
    local dest = catch.place(smallfish)
    assert(dest and dest.mapID == 10 and dest.x == 0.3, "Elwynn's water spot")
    assert(dest.step == "Open water that gives it.", dest.step)
end

-- Icons fit one spot or a whole zone, never a vague area of water.
function tests.noPinsOnTheMap()
    assert(catch.places == nil and zones.places == nil, "water is drawn (areas), never pinned (places)")
end

function tests.aPoolWithNoKnownSpawnLeadsToItsZonesWater()
    local pool = Find(catch.rows(), "pool", 2)
    assert(pool.searchCommandDesc == "Fishing pool: Azshara", pool.searchCommandDesc)
    assert(catch.place(pool).mapID == 20, "Azshara's water")
    assert(#catch.areas(pool) == 1 and #catch.areas(pool)[1].fill == 1, "Azshara's own water outlined")
    assert(Find(catch.rows(), "fishItem", 104).searchCommandDesc == "Fishing: Glimmerpool")
end

function tests.aDrySubzoneLeadsToItsZoneMapsWater()
    local ruins = Find(zones.rows(), "areaID", 4)
    assert(zones.place(ruins).mapID == 20)
    assert(#zones.areas(ruins)[1].fill == 3, "the zone map's water")
end

function tests.nextSpawnPointIsForPoolsOnly()
    assert(catch.menu(Find(catch.rows(), "fishItem", 102)) == nil, "no menu on a fish")
    local pool = Find(catch.rows(), "pool", 1)
    local menu = catch.menu(pool)
    assert(#menu == 1 and menu[1].label == "Next spawn point")
    for i = #navigated, 1, -1 do navigated[i] = nil end
    for _ = 1, 4 do menu[1].onClick() end
    local seen = {}
    for i = 1, 3 do seen[navigated[i].mapID .. ":" .. navigated[i].x] = true end
    local n = 0
    for _ in pairs(seen) do n = n + 1 end
    assert(n == 3, "three different points")
    assert(navigated[4].x == navigated[1].x, "then the nearest again")
end

function tests.withoutTheGPS_noDirectionsAreOffered()
    gps = false
    local menu = catch.menu(Find(catch.rows(), "pool", 1))
    EasyFind.API.MINOR = 17
    local copy = Fresh({ areas = { [1] = { skill = -20, map = 10, items = { 100 }, spots = { 10, 0.3, 0.3 } } },
                         pools = {}, other = {}, names = {} })
    EasyFind.API.MINOR = 1
    local hint = copy.fishing.hint(Find(copy.fishing.rows(), "fishItem", 100))
    gps = true
    assert(menu == nil, "no Next spawn point")
    assert(hint.click == "Show on map" and hint.ctrl == nil, "no Directions hint")
end

function tests.aClickGivesDirectionsUntilEasyFindDrawsWater()
    local eel = Find(catch.rows(), "fishItem", 102)
    for i = #navigated, 1, -1 do navigated[i] = nil end
    catch.select(eel)
    assert(#navigated == 1, "directions")
    assert(catch.hint(eel).click == "Directions" and catch.hint(eel).ctrl == nil)
    local draws = false
    EasyFind.API.ShowPlaces = function(key, row) shown[#shown + 1] = key .. ":" .. row.name return draws end
    catch.select(eel)
    assert(#navigated == 2, "EasyFind draws no water yet: directions")
    draws = true
    wipe(shown)
    catch.select(eel)
    assert(shown[1] == "fishing:Item 102" and #navigated == 2, "the map")
    zones.select(Find(zones.rows(), "zoneMap", 10))
    assert(shown[2] == "fishingZones:Fishing in Elwynn Forest", shown[2])
    zones.select(Find(zones.children(Find(zones.rows(), "zoneMap", 20)), "fishItem", 105))
    assert(shown[3] == "fishing:Item 105", "a fish under a zone is a fish")
    ctrl = true
    catch.select(eel)
    ctrl = false
    assert(#navigated == 3 and #shown == 3, "Ctrl+click: directions")
    EasyFind.API.ShowPlaces = nil
end

-- Every fishing catch is counted on the zone it was fished in; a fish's
-- tooltip says how many you have, and how many in the zone of its row.
function tests.yourCatchesAreCountedByZone()
    db.caught = nil
    local tt, lines = Tip()
    catch.tooltip(Find(catch.rows(), "fishItem", 102), tt)
    assert(lines[2] == "You haven't caught one yet", table.concat(lines, " / "))
    player.map = 20
    loot.items = { { 102, 1 }, { 105, 2 } }
    Fire("LOOT_OPENED")
    loot.fishing = false
    Fire("LOOT_OPENED")
    loot.fishing = true
    player.map = 10
    loot.items = { { 102, 1 } }
    Fire("LOOT_OPENED")
    assert(db.caught[102][20] == 1 and db.caught[102][10] == 1 and db.caught[105][20] == 2, "by zone, a stack counted whole")
    tt, lines = Tip()
    catch.tooltip(Find(catch.rows(), "fishItem", 102), tt)
    assert(lines[2] == "You've caught 2 of these", table.concat(lines, " / "))
    tt, lines = Tip()
    catch.tooltip(Find(catch.children(Find(catch.rows(), "fishItem", 102)), "zoneMap", 20), tt)
    assert(lines[2] == "You've caught 2 of these, 1 in Azshara", table.concat(lines, " / "))
    player.map, db.caught = 10, nil
end

-- EasyFind's sources page of a catch (MINOR 18): Alt on its row opens it,
-- and its Fished in is this water, schools first, each zone with its range.
function tests.aCatchsSourcesPage_isOnAlt_andListsThisWater()
    local given, opened = {}, {}
    EasyFind.API.MINOR = 18
    EasyFind.API.RegisterItemSources = function(id, fn) given[id] = fn end
    EasyFind.API.ShowItemSources = function(id) opened[#opened + 1] = id return true end
    local copy = Fresh(ns.DATA)
    EasyFind.API.MINOR, EasyFind.API.RegisterItemSources, EasyFind.API.ShowItemSources = 1, nil, nil
    local page = given.fishing(102)
    local section = page.sections[1]
    assert(section.key == "fished" and section.replace == true, "stands in for EasyFind's own Fished in")
    assert(section.rows[1].name == "Eel Swarm" and section.rows[1].note == "School", "the school first")
    local names = {}
    for k = 2, #section.rows do names[#names + 1] = section.rows[k].name .. "=" .. tostring(section.rows[k].note) end
    assert(table.concat(names, ", ") == "Azshara=Fishing 205-300, Elwynn Forest=Open water", "nearest first: " .. table.concat(names, ", "))
    -- EasyFind's fallback for a place with no kind is a treasure: each says what it is.
    assert(section.rows[1].icon == 1 and section.rows[2].icon == 136245,
           "a school wears its catch's icon, open water the fishing pole")
    assert(section.rows[2].spots[1] == 20 and #section.rows[2].spots % 3 == 0, "flat map, x, y")
    assert(given.fishing(999999) == nil, "an item this water never gives: nothing")
    alt = true
    EasyFind.API.ShowItemSources = function(id) opened[#opened + 1] = id return true end
    copy.fishing.select(Find(copy.fishing.rows(), "fishItem", 102))
    alt, EasyFind.API.ShowItemSources = false, nil
    assert(opened[1] == 102, "Alt opens the catch's page")
end

-- A zone's fishing range is painted by your skill (MINOR 18): green when
-- every cast lands, yellow while fish get away, red below its first catch.
function tests.aRangesNoteState_followsYourSkill()
    local function State(level)
        skill, bonus = level, 0
        local copy = Fresh(ns.DATA)
        return Find(copy.fishingZones.rows(), "zoneMap", 20).noteState
    end
    assert(State(300) == "good", "every cast lands")
    assert(State(250) == "warn", "fish get away")
    assert(State(150) == "bad", "below 205")
    local real = GetSkillLineInfo
    GetSkillLineInfo = function() return "Cooking", false, false, 300, 0, 0 end
    local copy = Fresh(ns.DATA)
    assert(Find(copy.fishingZones.rows(), "zoneMap", 20).noteState == "bad", "no Fishing learned: out of reach")
    GetSkillLineInfo = real
    skill, bonus = 150, 0
end

-- Every client's own data file loads and lists: fish and zones, a sample
-- of fish placed, drawn and shown, the way a search and a hover walk them.
function tests.everyClientsDataLoadsAndLists()
    for _, file in ipairs({ "Data_Era.lua", "Data_TBC.lua", "Data_Forever.lua", "Data_Retail.lua" }) do
        local real = {}
        assert(loadfile(ROOT .. file))("EasyFind_Fishing", real)
        local copy = Fresh(real.DATA)
        local fish, zoneRows = copy.fishing.rows(), copy.fishingZones.rows()
        assert(#fish > 50 and #zoneRows > 50, file .. ": " .. #fish .. " fish, " .. #zoneRows .. " zones")
        for i = 1, #fish, 7 do
            local row = fish[i]
            copy.fishing.place(row)
            copy.fishing.areas(row)
            assert(copy.fishing.tooltip(row, Tip()), file .. ": no tooltip for " .. tostring(row.name))
        end
        for i = 1, #zoneRows, 7 do copy.fishingZones.place(zoneRows[i]) end
    end
end

-- Silverpine's water crosses onto Tirisfal Glades' map by a scrap: a
-- fish of Silverpine's draws its water on Silverpine's map alone.
function tests.silverpinesFish_drawNoWaterOnTirisfalsMap()
    local OILY_BLACKMOUTH, TIRISFAL, SILVERPINE = 6358, 1420, 1421
    for _, file in ipairs({ "Data_Era.lua", "Data_TBC.lua", "Data_Forever.lua" }) do
        local real = {}
        assert(loadfile(ROOT .. file))("EasyFind_Fishing", real)
        local copy = Fresh(real.DATA)
        local on = {}
        for _, r in ipairs(copy.fishing.areas(Find(copy.fishing.rows(), "fishItem", OILY_BLACKMOUTH))) do
            on[r.mapID] = true
        end
        assert(on[SILVERPINE] and not on[TIRISFAL], file .. ": water on Tirisfal's map: " .. tostring(on[TIRISFAL]))
    end
end

-- Ironforge's water is all inside the city's buildings, which the terrain
-- does not hold: each client's own data still leads its row there.
function tests.ironforgesRowLeadsToTheWaterInsideTheCity()
    for _, file in ipairs({ "Data_Era.lua", "Data_TBC.lua", "Data_Forever.lua", "Data_Retail.lua" }) do
        local real = {}
        assert(loadfile(ROOT .. file))("EasyFind_Fishing", real)
        local area = assert(real.DATA.areas[1537], file .. ": no Ironforge area")
        assert(#area.spots >= 3, file .. ": no water spot in Ironforge")
        local copy = Fresh(real.DATA)
        local row = Find(copy.fishingZones.rows(), "zoneMap", area.map)
        local dest = row and copy.fishingZones.place(row)
        assert(dest and dest.mapID == area.map and dest.step == "Open water that gives it.",
               file .. ": Ironforge's row leads nowhere in the city")
    end
end

-- A list pauses once per row, so EasyFind spreads it over frames (MINOR 12).
function tests.buildingALongList_pausesOncePerRow()
    local pauses = 0
    EasyFind.API.MINOR = 12
    EasyFind.API.SliceCheckpoint = function() pauses = pauses + 1 end
    local copy = Fresh(ns.DATA)
    EasyFind.API.MINOR, EasyFind.API.SliceCheckpoint = 1, nil
    local fish = copy.fishing.rows()
    assert(#fish > 0 and pauses >= #fish, "catch list: " .. pauses .. " pauses for " .. #fish .. " rows")
    pauses = 0
    local zoneRows = copy.fishingZones.rows()
    assert(#zoneRows > 0 and pauses >= #zoneRows, "zone list: " .. pauses .. " pauses for " .. #zoneRows .. " rows")
end

-- Blue hides on the map's own blue: violet, or the player's pick.
function tests.theWaterIsViolet_orTheColorPicked()
    local violet = catch.areaColor({})
    assert(violet[1] == 0.67 and violet[2] == 0.35 and violet[3] == 0.94, "violet unless picked")
    assert(zones.areaColor == catch.areaColor, "a zone's water the same")
    local row
    local function Placed() return { SetPoint = function() end } end
    local kit = {
        Title = Placed,
        Checkbox = Placed,
        Color = function(_, label, get, set, tooltip, default)
            row = { label = label, get = get, set = set, tooltip = tooltip, default = default, SetPoint = function() end }
            return row
        end,
    }
    extension.settings({}, kit)
    assert(row.label == "Water color on the map" and row.tooltip == nil, "its row")
    assert(row.default[1] == 0.67 and row.default[2] == 0.35 and row.default[3] == 0.94, "Default goes back to violet")
    row.set({ 1, 0.5, 0 })
    assert(catch.areaColor({})[1] == 1 and row.get()[2] == 0.5, "the pick is the water's")
    row.set(nil)
    assert(catch.areaColor({})[1] == 0.67 and db.waterColor == nil, "Default: violet, nothing saved")
    kit.Color = nil
    extension.settings({}, kit)
    -- Reset to default on its page: the color and both switches back.
    row.set({ 1, 0.5, 0 })
    db.otherCatches, db.mySkillOnly = false, true
    extension.resetSettings()
    assert(db.waterColor == nil and db.otherCatches == nil and db.mySkillOnly == nil, "reset: nothing left saved")
end

-- A school's spots are gold dots over its water, on each map they lie on.
-- @fishing uncaught: the fish never landed, the nearest water first;
-- @fishing now: what keeps hours or a season and bites at the moment.
function tests.itsPages_notCaughtYet_andBitingNow()
    local pages = catch.pages()
    assert(pages[1].title == "Not caught yet" and pages[2].title == "Biting now", pages[1].title .. ", " .. pages[2].title)
    local kept, h, m, d = db.caught, clock.h, today.month, today.monthDay
    db.caught = { [100] = { [10] = 2 } }
    local rows = pages[1].rows()
    assert(#rows > 1 and not Find(rows, "fishItem", 100), "a caught fish is off the page")
    assert(Find(rows, "fishItem", 102) and not Find(rows, "fishItem", 200), "fish only, no other catch")
    clock.h, today.month, today.monthDay = 20, 1, 1
    rows = pages[2].rows()
    assert(#rows == 1 and rows[1].fishItem == 101, "in its hours")
    clock.h = 14
    assert(#pages[2].rows() == 0, "out of its hours and season")
    db.caught, clock.h, today.month, today.monthDay = kept, h, m, d
end

function tests.aSchoolsSpotsAreDots()
    local eel = Find(catch.rows(), "fishItem", 102)
    local onMap = {}
    for _, r in ipairs(catch.areas(eel)) do onMap[r.mapID] = r.dots end
    assert(#onMap[20] == 4 and onMap[20][1] == 0.5 and onMap[20][4] == 0.9, "Azshara's two spots")
    assert(#onMap[10] == 2 and onMap[10][1] == 0.2, "Elwynn's one")
    local azshara = Find(catch.children(eel), "zoneMap", 20)
    local regions = catch.areas(azshara)
    assert(#regions == 1 and #regions[1].dots == 4, "a fish under a zone: that zone's spots alone")
    local tt, lines = Tip()
    catch.tooltip(Find(catch.rows(), "fishItem", 101), tt)
    for _, l in ipairs(lines) do assert(l ~= "Fished up in schools", "no schools heading without a school") end
end

local pass, fail = 0, 0
local names = {}
for name in pairs(tests) do names[#names + 1] = name end
table.sort(names)
for _, name in ipairs(names) do
    local ok, err = pcall(tests[name])
    if ok then
        pass = pass + 1
        io.write("  ok   " .. name .. "\n")
    else
        fail = fail + 1
        io.write("  FAIL " .. name .. ": " .. tostring(err) .. "\n")
    end
end
io.write(pass .. " passed, " .. fail .. " failed\n")
os.exit(fail == 0 and 0 or 1)
