local players = {}
local consumed, vehicleId = 0, nil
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

local world = {power=true, helicopter=true, storm=true, daybreak=true}
-- Each client completes its batch before the next starts, so even world events can
-- be traced to a single sender without test-only fields in the runtime protocol.
local function checkBatch(name)
    local S = KnoxScanner
    local reader = assert(getFileReader("KnoxScannerServer.txt", false), "Missing host journal")
    for i = 1, consumed do assert(reader:readLine(), "Journal truncated") end
    local seen, count = {}, 0
    while true do
        local line = reader:readLine()
        if not line then break end
        local kind = assert(line:match('"kind":"([a-z]+)"'), "Missing event kind")
        assert(not seen[kind], "Duplicate " .. kind .. " from " .. name)
        seen[kind] = true
        local actor = not world[kind] and players[name]:getFullName()
        if actor then
            assert(line:find('"character":' .. S.quoted(actor), 1, true), "Wrong character for " .. kind)
        else
            assert(not line:find('"character":', 1, true), "Character disclosed on " .. kind)
        end
        if actor and (kind == "engine" or kind == "trip") then
            assert(line:find('"vehicle_id":' .. vehicleId .. ',', 1, true), "Wrong vehicle on " .. kind)
            assert(line:find("[vehicle " .. vehicleId .. "]", 1, true), "Missing vehicle in content")
        else
            assert(not line:find('"vehicle_id":', 1, true) and not line:find("[vehicle ", 1, true), "Unexpected vehicle")
        end
        assert(line:find('"allowed_mentions":{"parse":[]}', 1, true), "Unsafe mentions")
        if kind == "loot" then
            assert(line:find(S.quoted((actor or "A survivor") .. ' picked up 1 x "Caf' .. string.char(233) .. ' @everyone".'), 1, true),
                "Custom label changed in transit")
        end
        count = count + 1
    end
    reader:close()
    for _, kind in ipairs(S.TOGGLES) do
        if kind ~= "enabled" and kind ~= "note" then assert(seen[kind], "Missing " .. kind .. " from " .. name) end
    end
    assert(count == #S.TOGGLES - 2, "Unexpected host report count: " .. count)
    consumed = consumed + count
    print("PZ_TEST_PASS host journal round=" .. round .. " player=" .. name .. " personal_options=off"
        .. " distinct_kinds=" .. count .. " total_rows=" .. consumed)
end

local function requestBatch(name)
    sendServerCommand(players[name], "JournalProbe", "record", {vehicle=vehicleId})
end

Events.OnClientCommand.Add(function(module, command, player)
    if module ~= "JournalProbe" then return end
    local name = player:getUsername()
    if command == "ready" then
        players[name] = player
        if players.Alice and players.Beth then
            if not vehicleId then
                local p = players.Alice
                local square = getCell():getGridSquare(math.floor(p:getX()) + 3, math.floor(p:getY()), 0)
                vehicleId = assert(addVehicleDebug("Base.Van", IsoDirections.N, nil, square), "Van spawn failed"):getId()
            end
            requestBatch("Alice")
        end
    elseif command == "recorded" then
        checkBatch(name)
        if name == "Alice" then
            requestBatch("Beth")
        elseif round == PZ_TEST_ROUNDS then
            measureBurst()
            for _, p in pairs(players) do sendServerCommand(p, "JournalProbe", "finish", {}) end
            print("PZ_TEST_SERVER_PASS both players in host journal after " .. round .. " rounds, rows=" .. consumed)
        else
            round = round + 1
            players.Beth = nil
            print("PZ_TEST_RECONNECT_READY")
        end
    end
end)
