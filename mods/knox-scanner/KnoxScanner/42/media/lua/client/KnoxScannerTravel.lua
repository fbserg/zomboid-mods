require "KnoxScanner"
local S = KnoxScanner

local function localEnabled(player, kind)
    return S.state and player == getSpecificPlayer(0) and S.on("enabled") and S.on(kind)
end

local function outfit(player, report)
    local worn = player:getWornItems()
    local current, added, removed = {}, {}, {}
    local previous = S.state.outfit
    for i = 0, worn:size() - 1 do
        local item = worn:getItemByIndex(i)
        if instanceof(item, "Clothing") then
            local id = item:getID()
            current[id] = item:getDisplayName()
            if previous and not previous[id] then added[#added + 1] = current[id] end
        end
    end
    S.state.outfit = current
    if not report or not previous then return end
    for id, name in pairs(previous) do
        if not current[id] then removed[#removed + 1] = name end
    end
    local changes = {}
    if #removed > 0 then changes[#changes + 1] = "took off " .. table.concat(removed, ", ") end
    if #added > 0 then changes[#changes + 1] = "put on " .. table.concat(added, ", ") end
    if #changes > 0 then S.emit("clothing", "A survivor " .. table.concat(changes, " and ") .. ".") end
end

function S.baselineTravel(player)
    if S.on("clothing") then outfit(player, false) end
end

Events.OnClothingUpdated.Add(function(player)
    if S.state and player and player == getSpecificPlayer(0) then
        if S.on("enabled") and S.on("clothing") then outfit(player, true) else S.state.outfit = nil end
    end
end)

Events.OnAIStateChange.Add(function(player, current, previous)
    if not S.state or player ~= getSpecificPlayer(0) or not S.on("enabled") then return end
    local state = S.state
    local crossing = state.crossing
    if crossing and previous == crossing.state then
        state.crossing = nil
        local distance = math.abs(math.floor(player:getX()) - crossing.x) + math.abs(math.floor(player:getY()) - crossing.y)
        if distance == 1 then
            S.emit("fence", "A survivor climbed over " .. crossing.object .. ".")
        elseif distance == 0 then
            S.emit("fence", "A survivor tried to climb " .. crossing.object .. " and ended up on the same tile.")
        end
    end
    if S.on("fence") then
        local object
        if current == ClimbOverFenceState.instance() then object = "a fence"
        elseif current == ClimbOverWallState.instance() then object = "a high wall" end
        if object then state.crossing = {state=current, object=object, x=math.floor(player:getX()), y=math.floor(player:getY())} end
    end
    if not S.on("fall") then state.fallHeight = nil; return end
    local falling = PlayerFallingState.instance()
    local knockedDown = current == PlayerFallDownState.instance()
    if current == falling then state.fallHeight = player:getZ() end
    if previous == falling and state.fallHeight then
        local levels = math.floor(state.fallHeight) - math.floor(player:getZ())
        state.fallHeight = nil
        if levels > 0 then
            S.emit("fall", "A survivor fell " .. levels .. (levels == 1 and " floor." or " floors."))
            return
        end
    end
    if knockedDown then S.emit("fall", "A survivor fell to the ground.") end
end)

local damageTypes = { FALLDOWN="in a fall", WEAPONHIT="from a weapon hit", CARHITDAMAGE="from a vehicle hit", CARCRASHDAMAGE="in a vehicle crash" }
Events.OnPlayerGetDamage.Add(function(player, cause, amount)
    if damageTypes[cause] and amount and amount > 0 and localEnabled(player, "injury") then
        S.emit("injury", "A survivor took damage " .. damageTypes[cause] .. ".")
    end
end)

local function identifyVehicle(vehicle)
    if not vehicle or not isClient() or not S.on("names") then return nil end
    local id = vehicle:getId()
    if id >= 0 then return id end
end
S.vehicleId = identifyVehicle

local function watchIgnition()
    Events.OnGameStart.Remove(watchIgnition)
    local perform = ISStartVehicleEngine.perform
    ISStartVehicleEngine.perform = function(action)
        local player = action.character
        local vehicle = player:getVehicle()
        if vehicle and vehicle:isDriver(player) and localEnabled(player, "engine") then
            local tank = vehicle:getPartById("GasTank")
            local fuel = ""
            if tank and tank:getContainerCapacity() > 0 then
                local percent = math.floor(100 * tank:getContainerContentAmount() / tank:getContainerCapacity() + 0.5)
                fuel = " with the fuel gauge at " .. percent .. "%"
            end
            S.emit("engine", "A survivor tried to start " .. ISVehicleMenu.getVehicleDisplayName(vehicle) .. " from the driver's seat" .. fuel .. ".", identifyVehicle(vehicle))
            S.state.ignition = vehicle
        end
        return perform(action)
    end
end
Events.OnGameStart.Add(watchIgnition)

function S.pollIgnition(player)
    local vehicle = S.state.ignition
    if not vehicle then return end
    S.state.ignition = nil
    if vehicle == player:getVehicle() and vehicle:isDriver(player) and vehicle:isEngineRunning() then
        S.emit("engine", "A survivor was at the wheel of " .. ISVehicleMenu.getVehicleDisplayName(vehicle) .. " with the engine running.", identifyVehicle(vehicle))
    end
end
