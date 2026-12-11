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

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= "JournalProbe" then return end
    local p, S = getSpecificPlayer(0), KnoxScanner
    if command == "record" then
        assert(SandboxVars.KnoxScanner.ServerJournal == true, "Host journal must default on")
        local named = S.options:getOption("names")
        assert(role == "Alice" or not named:getValue(), "Beth must start anonymous")
        named:setValue(role == "Alice")
        if role == "Alice" then
            S.poll()
            p:setZombieKills((math.floor(p:getZombieKills() / S.KILL_STEP) + 1) * S.KILL_STEP)
            S.poll()
        else
            S.requestKey:setValue(33)
            S.onKey(33)
        end
        assert(not getFileReader(S.FILE, false), "Host route also wrote a client journal")
        sendClientCommand(p, "JournalProbe", "recorded", {})
    elseif command == "finish" then
        print("PZ_TEST_CLIENT_PASS " .. role .. " default host journal, no local file")
    end
end)
