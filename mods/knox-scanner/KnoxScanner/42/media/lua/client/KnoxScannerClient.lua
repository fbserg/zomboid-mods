require "KnoxScanner"
local S = KnoxScanner

S.options = PZAPI.ModOptions:create("KnoxScanner", "Knox Scanner")
S.options:addDescription("IGUI_KnoxScanner_about")
for _, id in ipairs(S.TOGGLES) do
    S.options:addTickBox(id, getText("IGUI_KnoxScanner_" .. id), true, getText("IGUI_KnoxScanner_" .. id .. "_tip"))
end
S.options:addTickBox("names", getText("IGUI_KnoxScanner_names"), false, getText("IGUI_KnoxScanner_names_tip"))
S.requestKey = S.options:addKeyBind("requestKey", getText("IGUI_KnoxScanner_requestKey"), 0, getText("IGUI_KnoxScanner_requestKey_tip"))

Events.OnCreatePlayer.Add(function() S.state = nil end)
Events.EveryOneMinute.Add(S.poll)
Events.OnPlayerDeath.Add(S.onDeath)
Events.EveryDays.Add(S.onDay)
Events.OnWeatherPeriodStart.Add(S.onWeather)


Events.OnKeyPressed.Add(S.onKey)
Events.LevelPerk.Add(function(player, perk, level, increased)
    if not S.state or player ~= getSpecificPlayer(0) or increased == false then return end
    if level == 5 or level == 10 then
        S.emit("skill", "A survivor reached level " .. level .. " in " .. tostring(perk) .. ".")
    end
end)

-- Observe the accepted vanilla rename after the original callback validates and syncs it.
local function watchActions()
    Events.OnGameStart.Remove(watchActions)
    for _, method in ipairs({ "onRenameBagClick", "onRenameFoodClick" }) do
        local original = ISInventoryPaneContextMenu[method]
        ISInventoryPaneContextMenu[method] = function(target, button, player, item)
            if button.internal ~= "OK" or player ~= getSpecificPlayer(0) or not S.on("enabled") or not S.on("label") then
                return original(target, button, player, item)
            end
            local before = item:getName()
            local result = original(target, button, player, item)
            local after = item:getName()
            if before ~= after then
                S.emit("label", 'A survivor renamed "' .. before .. '" to "' .. after .. '".')
            end
            return result
        end
    end
    -- Vanilla completes one queue group per call. MP transfers already reside in
    -- the destination when the client completes their transaction.
    local function watchPickup(actionType, floor)
        local transfer = actionType.perform
        actionType.perform = function(action)
            local player, dest, group = action.character, action.destContainer, action.queueList[1]
            if player ~= getSpecificPlayer(0) or not group or not S.on("enabled") or not S.on("loot")
                or not dest:isInCharacterInventory(player) or (not floor and action.srcContainer:isInCharacterInventory(player)) then
                return transfer(action)
            end
            local ids = {}
            for i, entry in ipairs(group.items) do
                local item = floor and entry:getItem() or entry
                ids[i] = item:getID()
            end
            local result = transfer(action)
            local picks, order = {}, {}
            for _, id in ipairs(ids) do
                local item = dest:getItemWithID(id)
                if item then
                    local name = item:getDisplayName()
                    if not picks[name] then order[#order+1] = name end
                    picks[name] = (picks[name] or 0) + 1
                end
            end
            for _, name in ipairs(order) do
                S.emit("loot", "A survivor picked up " .. (picks[name] > 1 and (picks[name] .. " x ") or "") .. name .. ".")
            end
            return result
        end
    end
    watchPickup(ISInventoryTransferAction, false)
    watchPickup(ISGrabItemAction, true)

    local inspect = AnimalContextMenu.doAnimalBodyMenu
    AnimalContextMenu.doAnimalBodyMenu = function(context, index, body)
        local result = inspect(context, index, body)
        if index == 0 and S.state and S.on("enabled") and S.on("animal") and body ~= S.state.lastBody then
            S.emit("animal", "A survivor examined an animal carcass: " .. body:getCustomName() .. ".")
            S.state.lastBody = body
        end
        return result
    end

    local start = ISToggleHutchDoor.start
    ISToggleHutchDoor.start = function(action)
        local result = start(action)
        if action.character == getSpecificPlayer(0) and S.state and S.on("enabled") and S.on("animal")
            and action.hutch:isDoorClosed() then
            action.knoxScannerClosedHutch = action.hutch
        end
        return result
    end
    local finish = ISToggleHutchDoor.perform
    ISToggleHutchDoor.perform = function(action)
        local result = finish(action)
        if S.state and action.knoxScannerClosedHutch then S.state.hutch = action.knoxScannerClosedHutch end
        return result
    end
end
Events.OnGameStart.Add(watchActions)
