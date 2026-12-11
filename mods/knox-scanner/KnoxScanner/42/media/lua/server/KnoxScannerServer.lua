if not isServer() then return end
require "KnoxScanner"
local S = KnoxScanner
local kinds = {}
for _, id in ipairs(S.TOGGLES) do
    if id ~= "enabled" and id ~= "note" then kinds[id] = true end
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= "KnoxScanner" or command ~= "report" or not SandboxVars.KnoxScanner.ServerJournal then return end
    if not player or type(args) ~= "table" or not kinds[args.kind] then return end
    if type(args.text) ~= "string" or #args.text == 0 or #args.text > S.HOST_TEXT_LIMIT then return end
    if type(args.named) ~= "boolean" then return end
    local vehicle = args.vehicle
    if vehicle ~= nil and (not args.named or (args.kind ~= "trip" and args.kind ~= "engine")
        or type(vehicle) ~= "number" or vehicle < 0 or vehicle > 32767 or vehicle ~= math.floor(vehicle)) then return end
    S.writeReport("KnoxScannerServer.txt", player, args.kind, args.text, args.named, vehicle)
end)
