local players, recorded = {}, {}
local round = 1

Events.OnServerStarted.Add(function()
    assert(SandboxVars.KnoxScanner.ServerJournal == true)
    print("PZ_TEST_SERVER_UP")
end)

-- Three back-to-back appends on the same server thread and disk as the live journal.
local function measureBurst()
    local samples = {}
    for i = 1, 31 do
        local start = getTimestampMs()
        for _, name in ipairs({"Alice", "Beth", "Alice"}) do
            KnoxScanner.writeReport("KnoxScannerServerPerf.txt", players[name], "request",
                "A survivor is asking for a broadcast.", name == "Alice", nil)
        end
        samples[i] = getTimestampMs() - start
    end
    table.sort(samples)
    local p95 = samples[math.ceil(#samples * 0.95)]
    assert(p95 <= 6, "Three host appends exceeded 6 ms at p95: " .. p95)
    print("PZ_TEST_PASS host journal three_append_p95_ms=" .. p95 .. " budget_ms=6 samples=" .. #samples)
end

local function checkJournal()
    local reader = assert(getFileReader("KnoxScannerServer.txt", false), "Missing host journal")
    local named, anonymous = 0, 0
    local character = players.Alice:getFullName()
    while true do
        local line = reader:readLine()
        if not line then break end
        if line:find('"kind":"kills"', 1, true) then
            assert(line:find('"character":' .. KnoxScanner.quoted(character), 1, true), "Wrong actor on named event")
            assert(line:find(character .. " has killed ", 1, true), "Missing kill milestone")
            named = named + 1
        elseif line:find('"kind":"request"', 1, true) then
            assert(not line:find('"character":', 1, true), "Anonymous character disclosed")
            assert(line:find('A survivor is asking for a broadcast.', 1, true), "Missing broadcast request")
            anonymous = anonymous + 1
        end
    end
    reader:close()
    assert(named == round and anonymous == round, "Wrong host count: named=" .. named .. " anonymous=" .. anonymous)
    print("PZ_TEST_PASS host journal round=" .. round .. " named=" .. named .. " anonymous=" .. anonymous)
end

Events.OnClientCommand.Add(function(module, command, player)
    if module ~= "JournalProbe" then return end
    local name = player:getUsername()
    if command == "ready" then
        players[name] = player
        if players.Alice and players.Beth then
            for _, p in pairs(players) do sendServerCommand(p, "JournalProbe", "record", {}) end
        end
    elseif command == "recorded" then
        recorded[name] = true
        if not (recorded.Alice and recorded.Beth) then return end
        checkJournal()
        if round == PZ_TEST_ROUNDS then
            measureBurst()
            for _, p in pairs(players) do sendServerCommand(p, "JournalProbe", "finish", {}) end
            print("PZ_TEST_SERVER_PASS both players in host journal after " .. round .. " rounds")
        else
            round = round + 1
            recorded = {}
            players.Beth = nil
            print("PZ_TEST_RECONNECT_READY")
        end
    end
end)
