require "KnoxScanner"
local S = KnoxScanner

local function hasEntries(t)
    for _ in pairs(t) do return true end
    return false
end

local function enabled(player, kind)
    return S.state and player == getSpecificPlayer(0) and not player:isDead() and S.on("enabled") and S.on(kind)
end

-- Script names exclude custom labels, including names written on bags and food.
local function nameOf(item)
    return item:getScriptItem():getDisplayName()
end

local function names(items)
    local counts, order = {}, {}
    for i = 0, items:size() - 1 do
        local name = nameOf(items:get(i))
        if not counts[name] then order[#order+1] = name end
        counts[name] = (counts[name] or 0) + 1
    end
    for i, name in ipairs(order) do
        if counts[name] > 1 then order[i] = counts[name] .. " x " .. name end
    end
    return table.concat(order, ", ")
end

-- A finished MP action can precede its inventory update. Pending observations
-- belong to the current character and expire after three game-minute callbacks.
function S.pollGoods()
    local pending = S.state and S.state.goodsPending
    if not pending then return end
    for key, record in pairs(pending) do
        record.left = record.left - 1
        if not enabled(record.player, record.kind) or record.check() or record.left == 0 then
            pending[key] = nil
        end
    end
    if not hasEntries(pending) then S.state.goodsPending = nil end
end

local function confirm(key, player, kind, check)
    if not enabled(player, kind) then return end
    local pending = S.state.goodsPending
    if check() then
        if pending then pending[key] = nil end
    else
        if not pending then pending = {}; S.state.goodsPending = pending end
        pending[key] = {player=player, kind=kind, check=check, left=3}
    end
end

local function findOnFloor(square, entries, found)
    if not square then return end
    local objects = square:getWorldObjects()
    for i = 0, objects:size() - 1 do
        local item = objects:get(i):getItem()
        if item and entries[item:getID()] then
            found:add(item)
            entries[item:getID()] = nil
        end
    end
end

local function watchStash(player, entries, dest, square, adjacent)
    local bag = dest and dest:getContainingItem()
    local label = dest and (bag and nameOf(bag) or getTextOrNull("IGUI_ContainerTitle_" .. dest:getType()) or dest:getType())
    if bag and S.on("names") and bag:isCustomName() then
        label = label .. " labeled " .. S.quoted(bag:getName())
    end
    local function check()
        local found = ArrayList.new()
        if dest then
            for id in pairs(entries) do
                local item = dest:getItemWithID(id)
                if item then found:add(item); entries[id] = nil end
            end
        else
            findOnFloor(square, entries, found)
            if adjacent and square and hasEntries(entries) then
                for dx=-1,1 do
                    for dy=-1,1 do
                        if dx ~= 0 or dy ~= 0 then
                            findOnFloor(getCell():getGridSquare(square:getX()+dx, square:getY()+dy, square:getZ()), entries, found)
                        end
                    end
                end
            end
        end
        if found:size() > 0 then
            local text = label and " put " .. names(found) .. " in " .. label or " dropped " .. names(found) .. " on the ground"
            S.emit("stash", "A survivor" .. text .. ".")
        end
        return not hasEntries(entries)
    end
    confirm(entries, player, "stash", check)
end

local function install()
    Events.OnGameStart.Remove(install)
    local function rememberGroup(action)
        local player, dest = action.character, action.destContainer
        if not enabled(player, "stash") or not dest or not action.srcContainer or action.allowMissingItems or action.dontAdd
            or not action.srcContainer:isInCharacterInventory(player) or dest:isInCharacterInventory(player)
            or dest:getType() == "TradeUI" or not action.queueList[1] then return end
        local ids = action.knoxStashIDs or {}
        for _, item in ipairs(action.queueList[1].items) do
            if action.srcContainer:getItemWithID(item:getID()) then ids[item:getID()] = true end
        end
        action.knoxStashIDs = ids
    end
    local transferStart = ISInventoryTransferAction.start
    ISInventoryTransferAction.start = function(action)
        rememberGroup(action)
        return transferStart(action)
    end
    local merge = ISInventoryTransferAction.checkQueueList
    ISInventoryTransferAction.checkQueueList = function(action)
        local result = merge(action)
        rememberGroup(action)
        return result
    end
    local transfer = ISInventoryTransferAction.perform
    ISInventoryTransferAction.perform = function(action)
        local group = action.queueList and action.queueList[1]
        local result = transfer(action)
        if group and action.knoxStashIDs and enabled(action.character, "stash") then
            local ids = {}
            for _, item in ipairs(group.items) do
                local id = item:getID()
                if action.knoxStashIDs[id] then
                    ids[id] = true
                    action.knoxStashIDs[id] = nil
                end
            end
            if hasEntries(ids) then
                if action.destContainer:getType() == "floor" then
                    watchStash(action.character, ids, nil, action.character:getCurrentSquare(), true)
                else
                    watchStash(action.character, ids, action.destContainer)
                end
            end
        end
        return result
    end

    local drop = ISDropWorldItemAction.perform
    ISDropWorldItemAction.perform = function(action)
        if not enabled(action.character, "stash") then return drop(action) end
        local id, square = action.item:getID(), action.sq
        local result = drop(action)
        watchStash(action.character, {[id]=true}, nil, square)
        return result
    end

    local eatStart = ISEatFoodAction.start
    ISEatFoodAction.start = function(action)
        local result = eatStart(action)
        local food = action.item
        if enabled(action.character, "meal") and food and instanceof(food, "Food") and food:getHungChange() < 0
            and food:getBaseHunger() < 0 and not food:hasTag(ItemTag.SMOKABLE) then
            local pending = S.state.goodsPending
            local key = "meal" .. food:getID()
            -- A second serving starts a fresh comparison for the same food.
            if pending and pending[key] then pending[key].check(); pending[key] = nil end
            local condition = {}
            if food:isBurnt() then condition[#condition+1] = "burnt"
            elseif food:isCooked() then condition[#condition+1] = "cooked" end
            if food:isRotten() then condition[#condition+1] = "rotten"
            elseif food:isFresh() then condition[#condition+1] = "fresh"
            elseif food:getAge() >= food:getOffAge() then condition[#condition+1] = "stale" end
            local id, base, before = food:getID(), -food:getBaseHunger(), -food:getHungChange()
            local label = nameOf(food)
            local whole = action:isEatingRemaining(food)
            local container = action.container
            if #condition > 0 then label = label .. " (" .. table.concat(condition, ", ") .. ")" end
            action.knoxMealCheck = function()
                local current = container:getItemWithID(id)
                if not current and not whole then return false end
                local used = before - (current and math.abs(current:getHungChange()) or 0)
                local percent = math.floor(100 * used / base + 0.5)
                if percent <= 0 then return false end
                S.emit("meal", "A survivor ate " .. percent .. "% of " .. label .. ".")
                return true
            end
        end
        return result
    end

    local eatFinish = ISEatFoodAction.perform
    ISEatFoodAction.perform = function(action)
        if action.knoxMealCheck then
            confirm("meal" .. action.item:getID(), action.character, "meal", action.knoxMealCheck)
            action.knoxMealCheck = nil
        end
        return eatFinish(action)
    end

    local function reportCraft(inputs, products)
        if products:size() > 0 then
            local using = inputs ~= "" and " with " .. inputs or ""
            S.emit("craft", "A survivor crafted " .. names(products) .. using .. ".")
        end
    end

    local recipe = ISHandcraftAction.performRecipe
    ISHandcraftAction.performRecipe = function(action)
        local result = recipe(action)
        if enabled(action.character, "craft") and action.logic then
            local products = ArrayList.new()
            action.logic:getCreatedOutputItems(products)
            if products:size() > 0 then reportCraft(names(action.logic:getRecipeData():getAllConsumedItems()), products) end
        end
        return result
    end

    local craftStart = ISHandcraftAction.start
    ISHandcraftAction.start = function(action)
        local result = craftStart(action)
        if not isClient() or not enabled(action.character, "craft") or not action.craftStarted then return result end
        local pending = S.state.goodsPending
        if pending and pending.craft then pending.craft.check(); pending.craft = nil end
        local expected, seen = {}, {}
        local outputs = action.craftRecipe:getOutputs()
        for i = 0, outputs:size() - 1 do
            local output = outputs:get(i)
            if output:getResourceType() == ResourceType.Item then
                local possible = output:getPossibleResultItems()
                for j = 0, possible:size() - 1 do expected[possible:get(j):getFullName()] = true end
            end
        end
        if not hasEntries(expected) then return result end
        local inv = action.character:getInventory()
        local function collect(products)
            local items = inv:getItems()
            for i = 0, items:size() - 1 do
                local item = items:get(i)
                if expected[item:getFullType()] and not seen[item:getID()] then
                    seen[item:getID()] = true
                    if products then products:add(item) end
                end
            end
        end
        collect()
        local inputs = {}
        for i = 0, (action.items and action.items:size() or 0) - 1 do
            local item = action.items:get(i)
            local container = item:getContainer()
            if container then
                local readAmount
                if instanceof(item, "Food") then
                    readAmount = function(food) return math.abs(food:getHungChange()) end
                elseif instanceof(item, "DrainableComboItem") then
                    readAmount = function(drainable) return drainable:getCurrentUsesFloat() end
                end
                inputs[#inputs+1] = {item=item, container=container, read=readAmount, before=readAmount and readAmount(item)}
            end
        end
        local products = ArrayList.new()
        action.knoxCraftCheck = function()
            collect(products)
            if products:size() == 0 then return false end
            local used = ArrayList.new()
            for _, input in ipairs(inputs) do
                local current = input.container:getItemWithID(input.item:getID())
                if not current or (input.read and input.read(current) < input.before) then used:add(input.item) end
            end
            if used:size() == 0 then return false end
            reportCraft(names(used), products)
            return true
        end
        return result
    end

    local craftFinish = ISHandcraftAction.perform
    ISHandcraftAction.perform = function(action)
        -- The original perform() may immediately start the next multicraft.
        if action.knoxCraftCheck then
            confirm("craft", action.character, "craft", action.knoxCraftCheck)
            action.knoxCraftCheck = nil
        end
        return craftFinish(action)
    end
end

Events.OnGameStart.Add(install)
Events.EveryOneMinute.Add(S.pollGoods)
