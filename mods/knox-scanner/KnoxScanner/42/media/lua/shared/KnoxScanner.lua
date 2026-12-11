-- One JSON object per line in the host or local journal.

KnoxScanner = KnoxScanner or {}
local S = KnoxScanner

-- The game only opens ini, cfg, txt, log and json files for mods.
S.FILE = "KnoxScanner.txt"
-- ceiling: leave room in Discord's 2,000-character message for attribution, place and clock.
S.HOST_TEXT_LIMIT = 1600
S.HORDE_SIZE = 40
S.HORDE_RADIUS = 20
S.HORDE_COOLDOWN_HOURS = 6
S.KILL_STEP = 100
S.DAY_STEP = 7

-- ceiling: hand-drawn rectangles around each town, replace with map zone data if the game exposes town names
S.TOWNS = {
    { "Muldraugh", 10500, 9200, 11100, 10700 },
    { "West Point", 10800, 6500, 12400, 7200 },
    { "Riverside", 5700, 5100, 7500, 6100 },
    { "Rosewood", 7550, 11200, 8600, 12400 },
    { "March Ridge", 9700, 12400, 10500, 13300 },
    { "Valley Station", 12300, 4700, 14200, 5900 },
    { "Louisville", 11700, 900, 14700, 4700 },
    { "Fallas Lake", 7100, 8100, 7500, 8500 },
    { "Ekron", 100, 9450, 800, 10100 },
    { "Brandenburg", 1600, 5600, 2800, 6600 },
    { "Irvington", 1500, 13900, 2700, 14800 },
    { "Echo Creek", 3300, 10600, 3900, 11200 },
}

-- Matched against the lower-case room name, first hit wins.
S.LANDMARKS = {
    { "police", "a police station" },
    { "gunstore", "a gun store" },
    { "prison", "the prison" },
    { "fire", "a fire station" },
    { "pharmacy", "a pharmacy" },
    { "hospital", "the hospital" },
    { "medical", "a medical clinic" },
    { "spiffo", "a Spiffo's" },
    { "army", "an army storeroom" },
    { "church", "a church" },
    { "bank", "a bank" },
    { "school", "a school" },
    { "classroom", "a school" },
}

-- Tick boxes in Mod Options, in display order. Every event kind is one of these ids.
S.TOGGLES = { "enabled", "note", "death", "bitten", "hurt", "town", "landmark", "helicopter", "power",
    "storm", "horde", "kills", "days", "request", "trip", "fight", "recovery", "breakage", "label", "skill",
    "farm", "loot", "animal", "daybreak",
    "stash", "meal", "craft", "fence", "fall", "injury", "engine", "clothing" }

local function sendsToHost()
    local settings = SandboxVars.KnoxScanner
    return settings and settings.ServerJournal and isClient()
end

function S.on(id)
    if id ~= "note" and sendsToHost() then return true end
    return S.options:getOption(id):getValue()
end

function S.townAt(x, y)
    for _, town in ipairs(S.TOWNS) do
        if x >= town[2] and y >= town[3] and x <= town[4] and y <= town[5] then return town[1] end
    end
end

function S.landmarkIn(roomName)
    local name = string.lower(roomName)
    for _, landmark in ipairs(S.LANDMARKS) do
        if string.find(name, landmark[1], 1, true) then return landmark[2] end
    end
end

function S.quoted(text)
    local escaped = string.gsub(text, '[%c\\"]', function(c)
        if c == '"' or c == '\\' then return '\\' .. c end
        return string.format("\\u%04x", string.byte(c))
    end)
    return '"' .. escaped .. '"'
end

function S.note(player, kind)
    HaloTextHelper.addText(player, getText("IGUI_KnoxScanner_sent", kind))
end

function S.writeReport(file, player, kind, text, named, vehicleId)
    local actor
    if named and kind ~= "power" and kind ~= "storm" and kind ~= "helicopter" and kind ~= "daybreak" then
        actor = player:getFullName()
        text = string.gsub(text, "^[Aa] survivor", function() return actor end)
        text = string.gsub(text, "closing in on a survivor%.$", function() return "closing in on " .. actor .. "." end)
    end
    local time = getGameTime()
    local minute = time:getMinutes()
    local hour = time:getHour()
    local day = math.floor(time:getWorldAgeHours() / 24) + 1
    local place = S.townAt(player:getX(), player:getY()) or "the countryside"
    local content = kind .. " | " .. place .. " | day " .. day .. ", " .. (hour < 10 and "0" or "") .. hour .. string.format(":%02d | ", minute) .. text
    if actor and vehicleId then content = content .. " [vehicle " .. vehicleId .. "]" end
    local writer = getFileWriter(file, true, true)
    -- 📡 is the satellite antenna emoji as a JSON escape, so the file stays ASCII.
    writer:write('{"username":"Knox Scanner","content":"\\ud83d\\udce1 ' .. string.sub(S.quoted(content), 2)
        .. ',"kind":' .. S.quoted(kind) .. ',"place":' .. S.quoted(place) .. ',"day":' .. day .. ',"hour":' .. hour
        .. ',"minute":' .. minute .. (actor and ',"character":' .. S.quoted(actor) or "")
        .. (actor and vehicleId and ',"vehicle_id":' .. vehicleId or "")
        .. ',"allowed_mentions":{"parse":[]},"text":' .. S.quoted(text) .. '}\n')
    writer:close()
end

function S.emit(kind, text, vehicleId)
    if not (S.on("enabled") and S.on(kind)) then return end
    local player = getSpecificPlayer(0)
    if not player then return end
    if sendsToHost() then
        if #text > S.HOST_TEXT_LIMIT then
            -- Cut at an ASCII space so a long translated or custom item name stays valid Unicode.
            local prefix = string.sub(text, 1, S.HOST_TEXT_LIMIT - 3)
            text = (string.match(prefix, "^(.*) ") or "") .. "..."
        end
        sendClientCommand(player, "KnoxScanner", "report", {
            kind=kind, text=text, vehicle=vehicleId,
        })
    else
        S.writeReport(S.FILE, player, kind, text, S.on("names"), vehicleId)
    end
    if S.on("note") then S.note(player, kind) end
end

function S.zombiesNear(player)
    -- One engine call per zombie for the distance. Reading x and y separately cost half as much again.
    local zombies = getCell():getZombieList()
    local reach = S.HORDE_RADIUS * S.HORDE_RADIUS
    local count = 0
    local distance, at = player.getDistanceSq, zombies.get
    for i = 0, zombies:size() - 1 do
        if distance(player, at(zombies, i)) <= reach then count = count + 1 end
    end
    return count
end

local function confirmLoot(state)
    local pending = state.pendingLoot
    if not pending then return end
    if not S.on("loot") then state.pendingLoot = nil; return end
    local counts, order, waiting = {}, {}, false
    for id, attempt in pairs(pending) do
        local item = attempt.dest:getItemWithID(id)
        if item then
            local name = item:getDisplayName()
            if not counts[name] then order[#order+1] = name end
            counts[name] = (counts[name] or 0) + 1
            pending[id] = nil
        elseif not attempt.action.started then
            attempt.polls = (attempt.polls or 0) + 1
            if attempt.polls >= 3 then pending[id] = nil else waiting = true end
        else
            waiting = true
        end
    end
    for _, name in ipairs(order) do
        S.emit("loot", "A survivor picked up " .. counts[name] .. " x " .. S.quoted(name) .. ".")
    end
    if not waiting then state.pendingLoot = nil end
end

-- Runs once a game minute. The first poll of a character records where things stand and
-- reports nothing. A check whose tick box is off costs nothing.
function S.poll()
    if not S.on("enabled") then return end
    local player = getSpecificPlayer(0)
    if not player or player:isDead() then return end
    local time = getGameTime()
    local body = player:getBodyDamage()
    local town = S.townAt(player:getX(), player:getY())
    local bites = body:getNumPartsBitten()
    local health = body:getOverallBodyHealth()
    local kills = player:getZombieKills()
    local killMark = math.floor(kills / S.KILL_STEP)
    local vehicle = S.on("trip") and player:getVehicle() or nil
    local held = S.on("breakage") and player:getPrimaryHandItem() or nil
    local usable = held and held:getCondition() > 0
    local power = getWorld():isHydroPowerOn()
    local helicopter = time:getNightsSurvived() == time:getHelicopterDay1()
        and time:getTimeOfDay() >= time:getHelicopterStartHour() and time:getTimeOfDay() < time:getHelicopterEndHour()
    local landmark
    if S.on("landmark") then
        local square = player:getCurrentSquare()
        local room = square and square:getRoom()
        landmark = room and S.landmarkIn(room:getName())
    end
    local day = math.floor(time:getWorldAgeHours() / 24) + 1
    local x, y = math.floor(player:getX()), math.floor(player:getY())
    local was = S.state
    local farm = was and was.farm
    if not S.on("farm") then
        farm = nil
    elseif not was or was.x ~= x or was.y ~= y or farm == nil then
        farm = false
        local zones = getWorld():getMetaGrid():getZonesAt(x, y, 0)
        for i = 0, (zones and zones:size() or 0) - 1 do
            local kind = zones:get(i):getType()
            if kind == "Farm" or kind == "FarmLand" then farm = true; break end
        end
    end
    if not was then
        S.state = { x = x, y = y, farm = farm, day = day, vehicle = vehicle, held = held, usable = usable, kills = kills, age = time:getWorldAgeHours(), town = town, landmark = landmark, bites = bites, hurt = health < 50, killMark = killMark,
            power = power, helicopter = helicopter, hordeAt = -S.HORDE_COOLDOWN_HOURS }
        S.baselineTravel(player)
        return
    end

    S.pollIgnition(player)
    confirmLoot(was)
    if farm and was.farm == false then S.emit("farm", "A survivor reached farmland.") end
    was.x, was.y, was.farm = x, y, farm
    if day > was.day then S.emit("daybreak", "A new world day began.") end
    was.day = day
    if was.hutch then
        if was.hutch:getObjectIndex() >= 0 and not was.hutch:isDoorClosed() then
            S.emit("animal", "A survivor saw the animal hutch door open.")
        end
        was.hutch = nil
    end
    if not S.on("trip") then was.ride, was.origin, was.rideId = nil, nil, nil end
    if vehicle ~= was.vehicle then
        if vehicle then
            local seat = vehicle:getDriver() == player and " took the wheel of " or " rode as a passenger in "
            local model = ISVehicleMenu.getVehicleDisplayName(vehicle)
            was.rideId = S.vehicleId(vehicle)
            S.emit("trip", "A survivor" .. seat .. model .. ".", was.rideId)
            was.ride = model
            was.origin = town or "the countryside"
        elseif was.ride then
            S.emit("trip", "A survivor left " .. was.ride .. " after boarding in " .. was.origin .. ".", was.rideId)
            was.ride, was.origin, was.rideId = nil, nil, nil
        end
        was.vehicle = vehicle
    end
    if was.usable and was.held:getCondition() <= 0 then
        S.emit("breakage", "A survivor's " .. was.held:getDisplayName() .. " broke.")
    end
    was.held, was.usable = held, usable
    local age = time:getWorldAgeHours()
    if killMark == was.killMark and kills - was.kills >= 5 and age > was.age and age - was.age < 2 / 60 then
        S.emit("fight", "A survivor's kill count rose by " .. (kills - was.kills) .. " in one game minute.")
    end
    was.kills, was.age = kills, age
    if town and town ~= was.town then
        was.town = town
        S.emit("town", "A survivor reached " .. town .. ".")
    end
    if landmark and landmark ~= was.landmark then
        S.emit("landmark", "A survivor went into " .. landmark .. ".")
    end
    was.landmark = landmark
    if bites > was.bites then S.emit("bitten", "A survivor was bitten by a zombie.") end
    was.bites = bites
    if health < 50 and not was.hurt then
        was.hurt = true
        S.emit("hurt", "A survivor is badly hurt.")
    elseif health >= 70 and was.hurt then
        S.emit("recovery", "A survivor recovered from below half health to at least seventy percent.")
        was.hurt = false
    end
    if killMark > was.killMark then
        S.emit("kills", "A survivor has killed " .. (killMark * S.KILL_STEP) .. " zombies.")
    end
    was.killMark = killMark
    if was.power and not power then S.emit("power", "The power grid went down.") end
    was.power = power
    if helicopter and not was.helicopter then S.emit("helicopter", "A helicopter is circling overhead.") end
    was.helicopter = helicopter
    -- The zombie scan is the one check that grows with the world, so it waits out its cooldown.
    if S.on("horde") and time:getWorldAgeHours() - was.hordeAt >= S.HORDE_COOLDOWN_HOURS then
        local horde = S.zombiesNear(player)
        if horde >= S.HORDE_SIZE then
            was.hordeAt = time:getWorldAgeHours()
            S.emit("horde", "A horde of about " .. horde .. " zombies is closing in on a survivor.")
        end
    end
end

function S.onDeath(player)
    if not player:isLocalPlayer() then return end
    S.emit("death", "A survivor died after " .. math.floor(player:getHoursSurvived() / 24) .. " days and "
        .. player:getZombieKills() .. " zombie kills.")
    S.state = nil
end

function S.onDay()
    local player = getSpecificPlayer(0)
    if not player or player:isDead() then return end
    local days = math.floor(player:getHoursSurvived() / 24)
    if days > 0 and days % S.DAY_STEP == 0 then S.emit("days", "A survivor has lasted " .. days .. " days.") end
end

function S.onWeather(period)
    local storm = period:isBlizzard() and "A blizzard" or period:isTropicalStorm() and "A tropical storm"
        or period:isThunderStorm() and "A thunderstorm"
    if storm then S.emit("storm", storm .. " is rolling in.") end
end

function S.onKey(key)
    if key ~= 0 and key == S.requestKey:getValue() and getSpecificPlayer(0) then
        S.emit("request", "A survivor is asking for a broadcast.")
    end
end
