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
local function watchRenames()
    Events.OnGameStart.Remove(watchRenames)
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
end
Events.OnGameStart.Add(watchRenames)
