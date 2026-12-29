if isClient() then return end

-- Crops are protected from neglect while everyone who looks after them is offline: the player who
-- planted them, that player's faction, and the members (and owner's faction) of the safehouse they
-- stand in. Wraps the vanilla farming system; trampling, vehicles and players still destroy crops.
require "Farming/SFarmingSystem"
require "Farming/SPlantGlobalObject"
require "Farming/farming_vegetableconf"

OfflineCropGuard = OfflineCropGuard or {}
local Guard = OfflineCropGuard

local ROT_HOLD_HOURS = 24 -- game hours a finished crop still has once protection ends

local function option(name, default)
    local options = SandboxVars.OfflineCropGuard
    if options and options[name] ~= nil then return options[name] end
    return default
end

-- Who planted what. The vanilla plant.owner is a local player number on a server, so it can't be used.

local function keyOf(plant)
    return plant.x .. "," .. plant.y .. "," .. plant.z
end

local function planters()
    return ModData.getOrCreate("OfflineCropGuard")
end

local function setPlanter(plant, player)
    planters()[keyOf(plant)] = player:getUsername()
    Guard.verdicts = {}
end

-- Who is online, and since when.

Guard.sessions = {} -- username -> { since, lastSeen, online }
Guard.verdicts = {} -- plant key -> team is away, for the current tick

function Guard.refreshPlayers()
    Guard.verdicts = {}
    if not isServer() then return end
    local now = getTimestampMs()
    local grace = option("ReturnGraceMinutes", 30) * 60000
    local online = {}
    local players = getOnlinePlayers()
    for i = 0, players:size() - 1 do
        online[players:get(i):getUsername()] = true
    end
    for username, session in pairs(Guard.sessions) do
        if not online[username] then session.online = false end
    end
    for username in pairs(online) do
        local session = Guard.sessions[username]
        if not session then
            session = { since = now }
            Guard.sessions[username] = session
        elseif not session.online and now - session.lastSeen > grace then
            -- Only a real absence restarts the grace period, not a quick relog.
            session.since = now
        end
        session.online = true
        session.lastSeen = now
    end
end

local function isTending(username)
    local session = Guard.sessions[username]
    if not session or not session.online then return false end
    return getTimestampMs() - session.since >= option("ReturnGraceMinutes", 30) * 60000
end

local function anyTending(usernames)
    for i = 0, usernames:size() - 1 do
        if isTending(usernames:get(i)) then return true end
    end
    return false
end

local function isTeamTending(username)
    if isTending(username) then return true end
    local faction = Faction.getPlayerFaction(username)
    return faction ~= nil and (isTending(faction:getOwner()) or anyTending(faction:getPlayers()))
end

-- By coordinates, because the plant's square is usually not loaded while its team is away.
local function safehouseAt(x, y)
    local houses = SafeHouse.getSafehouseList()
    for i = 0, houses:size() - 1 do
        local house = houses:get(i)
        if x >= house:getX() and x < house:getX2() and y >= house:getY() and y < house:getY2() then
            return house
        end
    end
    return nil
end

local function isTeamAway(plant)
    if not isServer() then return false end
    local planter = planters()[keyOf(plant)]
    local house = safehouseAt(plant.x, plant.y)
    if not planter and not house then return false end
    if planter and isTeamTending(planter) then return false end
    if house and (isTeamTending(house:getOwner()) or anyTending(house:getPlayers())) then return false end
    return true
end

function Guard.isAway(plant)
    local key = keyOf(plant)
    if Guard.verdicts[key] == nil then Guard.verdicts[key] = isTeamAway(plant) end
    return Guard.verdicts[key]
end

function Guard.isProtected(plant)
    return plant.state == "seeded" and (option("AlwaysProtect", false) or Guard.isAway(plant))
end

-- Recording the planter. A crop with no recorded planter goes to the first player who tends it.

local function onComplete(action, findPlant)
    local complete = action.complete
    function action:complete(...)
        local result = complete(self, ...)
        local plant = findPlant(self)
        if plant and plant.state == "seeded" and not planters()[keyOf(plant)] then
            setPlanter(plant, self.character)
        end
        return result
    end
end

local function actionPlant(action)
    return SFarmingSystem.instance:getLuaObjectAt(action.plant.x, action.plant.y, action.plant.z)
end

-- A new crop forgets the previous planter; the seeding action then records the new one.
local seed = SPlantGlobalObject.seed
function SPlantGlobalObject:seed(...)
    planters()[keyOf(self)] = nil
    return seed(self, ...)
end

onComplete(ISSeedActionNew, actionPlant)
onComplete(ISFertilizeAction, actionPlant)
onComplete(ISCurePlantAction, actionPlant)
onComplete(ISWaterPlantAction, function(action)
    return SFarmingSystem.instance:getLuaObjectOnSquare(action.sq)
end)

local aboutToRemove = SPlantGlobalObject.aboutToRemoveFromSystem
function SPlantGlobalObject:aboutToRemoveFromSystem()
    planters()[keyOf(self)] = nil
    return aboutToRemove(self)
end

-- Holding neglect back.

local everyTenMinutes = SFarmingSystem.EveryTenMinutes
function SFarmingSystem:EveryTenMinutes()
    Guard.refreshPlayers()
    Guard.hoursBefore = self.hoursElapsed
    return everyTenMinutes(self)
end

local lowerWaterLvl = SPlantGlobalObject.lowerWaterLvl
function SPlantGlobalObject:lowerWaterLvl(...)
    if Guard.isProtected(self) then return end
    return lowerWaterLvl(self, ...)
end

local upDisease = SPlantGlobalObject.upDisease
function SPlantGlobalObject:upDisease()
    if Guard.isProtected(self) then return end
    return upDisease(self)
end

local diseaseThis = SFarmingSystem.diseaseThis
function SFarmingSystem:diseaseThis(plant)
    if Guard.isProtected(plant) then return end
    return diseaseThis(self, plant)
end

local changeHealth = SFarmingSystem.changeHealth
function SFarmingSystem:changeHealth()
    local held = {}
    for i = 1, self:getLuaObjectCount() do
        local plant = self:getLuaObjectByIndex(i)
        if Guard.isProtected(plant) then
            table.insert(held, { plant = plant, health = plant.health, cursed = plant.cursed })
        end
    end
    changeHealth(self)
    for _, before in ipairs(held) do
        before.plant.health = math.max(before.plant.health, before.health)
        before.plant.cursed = before.cursed
    end
end

local checkWater = SFarmingSystem.checkWater
function SFarmingSystem:checkWater(plant)
    local before = plant.waterLvl
    checkWater(self, plant)
    if not Guard.isProtected(plant) then return end
    -- Rain may water the crop, but never past its maximum.
    local most = math.max(before, plant.waterNeededMax or 100)
    plant.waterLvl = math.min(math.max(plant.waterLvl, before), most)
end

local checkStat = SPlantGlobalObject.checkStat
function SPlantGlobalObject:checkStat()
    if not Guard.isProtected(self) then return checkStat(self) end
    self.health = math.max(0, math.min(100, self.health))
end

-- True when vanilla would grow the crop rather than set it back, kill it or rot it.
local function canGrow(plant)
    local conf = farming_vegetableconf
    return conf.calcWater(plant.waterNeeded, plant.waterLvl) >= 0
        and conf.calcWater(plant.waterLvl, plant.waterNeededMax) >= 0
        and conf.calcDisease(plant.mildewLvl) >= 0
end

local checkPlant2 = SFarmingSystem.checkPlant2
function SFarmingSystem:checkPlant2(plant)
    if plant and plant.nextGrowing and Guard.isProtected(plant) then
        local prop = farming_vegetableconf.props[plant.typeOfSeed]
        if prop and plant.nbOfGrow > prop.fullGrown then
            -- The next step is rotting.
            plant.nextGrowing = math.max(plant.nextGrowing, self.hoursElapsed + ROT_HOLD_HOURS)
        elseif Guard.isAway(plant) and not option("GrowOffline", true) then
            plant.nextGrowing = plant.nextGrowing + self.hoursElapsed - (Guard.hoursBefore or self.hoursElapsed)
            plant.nextGrowing = math.max(plant.nextGrowing, self.hoursElapsed + 1)
        elseif self.hoursElapsed >= plant.nextGrowing and not canGrow(plant) then
            plant.nextGrowing = self.hoursElapsed + 1
        end
    end
    return checkPlant2(self, plant)
end

print("[OfflineCropGuard] loaded")
