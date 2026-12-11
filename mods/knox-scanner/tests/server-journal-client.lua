local role = '@ROLE@'
Events.OnMainMenuEnter.Add(function()
    getCore():setOptionShowSurvivalGuide(false)
    getCore():setTutorialDone(true)
    serverConnect(role, 'test-only', '127.0.0.1', '127.0.0.1', '16511', '', 'pz-test', false, true, 1, '')
end)
Events.OnConnected.Add(function()
    local region = assert(MapSpawnSelect.instance:useDefaultSpawnRegion(), 'No spawn region')
    setSpawnRegion(region.name)
    getWorld():setMap("Muldraugh, KY")
    getWorld():setLuaPlayerDesc(SurvivorFactory.CreateSurvivor())
    GameWindow.doRenderEvent(false)
    forceChangeState(LoadingQueueState.new())
end)
Events.OnConnectFailed.Add(function(message) print('PZ_TEST_FAIL connect ' .. role .. ' ' .. tostring(message)) end)

local ready = false
Events.OnTick.Add(function()
    local p = getSpecificPlayer(0)
    if ready or not p or not isClient() or not p:getCurrentSquare() then return end
    ready = true
    sendClientCommand(p, "JournalProbe", "ready", {})
end)

-- Representative reports for categories whose gameplay is outside this transport fixture.
-- The local-journal native suite separately plays the timed inventory and vehicle actions.
local transport = {
    death = "A survivor died after 3 days and 17 zombie kills.",
    landmark = "A survivor went into a police station.",
    helicopter = "A helicopter is circling overhead.",
    power = "The power grid went down.",
    storm = "A thunderstorm is rolling in.",
    horde = "A horde of about 45 zombies is closing in on a survivor.",
    trip = "A survivor took the wheel of a van.",
    breakage = "A survivor's Hammer broke.",
    skill = "A survivor reached level 5 in Tailoring.",
    farm = "A survivor reached farmland.",
    loot = 'A survivor picked up 1 x "Caf' .. string.char(233) .. ' @everyone".',
    animal = "A survivor saw the animal hutch door open.",
    stash = 'A survivor dropped 1 x "Duct Tape" on the ground.',
    meal = "A survivor ate 25% of Apple (fresh).",
    craft = 'A survivor crafted 10 x "Ripped Sheets" with 1 x "Sheet".',
    engine = "A survivor was at the wheel of a van with the engine running.",
}

local function record(player, args)
    local S = KnoxScanner
    assert(SandboxVars.KnoxScanner.ServerJournal == true, "Host journal must default on")
    -- These controls apply to the personal journal. Exercise the host path with every
    -- personal switch off, including the master switch, before and after reconnect.
    for _, id in ipairs(S.TOGGLES) do
        local option = S.options:getOption(id)
        option:setValue(false)
        assert(option:getValue() == false, "Could not disable " .. id)
    end
    S.options:getOption("names"):setValue(false)
    assert(not S.options:getOption("names"):getValue(), "Could not disable personal attribution")
    S.poll()
    local body = player:getBodyDamage()
    S.state.town = nil
    S.state.day = S.state.day - 1
    player:setZombieKills((math.floor(player:getZombieKills() / S.KILL_STEP) + 1) * S.KILL_STEP)
    S.poll()
    S.state.age = getGameTime():getWorldAgeHours() - 1 / 60
    player:setZombieKills(player:getZombieKills() + 5)
    S.poll()
    body:getBodyPart(BodyPartType.Hand_L):SetBitten(true)
    S.poll()
    body:RestoreToFullHealth()
    S.poll()
    body:setOverallBodyHealth(40)
    S.poll()
    body:RestoreToFullHealth()
    body:setOverallBodyHealth(100)
    S.poll()
    player:setHoursSurvived(7 * 24)
    S.onDay()
    S.requestKey:setValue(33)
    S.onKey(33)

    local fence, x = ClimbOverFenceState.instance(), player:getX()
    triggerEvent("OnAIStateChange", player, fence, nil)
    player:setX(x + 1)
    triggerEvent("OnAIStateChange", player, nil, fence)
    player:setX(x)
    triggerEvent("OnAIStateChange", player, PlayerFallDownState.instance(), nil)
    triggerEvent("OnPlayerGetDamage", player, "FALLDOWN", 1)

    local hat = instanceItem("Base.Hat_BaseballCap")
    player:getInventory():AddItem(hat)
    player:setWornItem(hat:getBodyLocation(), hat)
    triggerEvent("OnClothingUpdated", player)
    local bag = instanceItem("Base.Garbagebag")
    local label = function() return "Knox test bag" end
    ISInventoryPaneContextMenu:onRenameBagClick({internal="OK", parent={entry={
        getText=label, getInternalText=label}}}, player, bag)
    assert(bag:getName() == label(), "Vanilla rename failed")
    for kind, message in pairs(transport) do
        local vehicle = (kind == "trip" or kind == "engine") and args.vehicle or nil
        S.emit(kind, message, vehicle)
    end
    assert(not getFileReader(S.FILE, false), "Host route also wrote a client journal")
end

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= "JournalProbe" then return end
    local p = getSpecificPlayer(0)
    if command == "record" then
        record(p, args)
        sendClientCommand(p, "JournalProbe", "recorded", {})
    elseif command == "finish" then
        print("PZ_TEST_CLIENT_PASS " .. role .. " default host journal, no local file")
    end
end)
