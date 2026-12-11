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
    -- The client's inventory update may arrive after the timed action leaves
    -- its queue. Keep the requested IDs until the destination confirms them.
    local function watchPickup(actionType, floor)
        local function remember(action)
            local player, dst, group = action.character, action.destContainer, action.queueList[1]
            if not S.state or not group or player ~= getSpecificPlayer(0) or not S.on("enabled") or not S.on("loot")
                or not dst:isInCharacterInventory(player) or (not floor and action.srcContainer:isInCharacterInventory(player)) then return end
            local pending = S.state.pendingLoot or {}
            S.state.pendingLoot = pending
            for _, entry in ipairs(group.items) do
                local item = floor and entry:getItem() or entry
                local id = item:getID()
                if not pending[id] and not dst:getItemWithID(id) then
                    pending[id] = {dest=dst, action=action}
                end
            end
        end
        local start = actionType.start
        actionType.start = function(action)
            remember(action)
            local result = start(action)
            remember(action) -- The inventory action can merge more items at start.
            return result
        end
        local transfer = actionType.perform
        actionType.perform = function(action)
            local result = transfer(action)
            remember(action) -- Vanilla starts the next queued group here.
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
