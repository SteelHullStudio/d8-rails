-- d8-rails: tells every game who stands in which cab, so the others see the driver held in it (Day8Core with
-- SeatPlayerOnObject; a player's own position lags behind the moving train).

local lastSent, lastAt = '', -1e9

-- { { entityId, train id, car }, ... } of everyone in a cab.
function RailsDrivers()
    local list = {}
    for trainId, st in pairs(RailsState.trains) do
        local p = st.driver and GetPlayer(st.driver)
        if p and (p.entityId or -1) > 0 and st.driverCar then list[#list + 1] = { p.entityId, trainId, st.driverCar } end
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    return list
end

-- Sends the list when it changed, and every 5 s while someone drives (for players who just joined).
function RailsSendDrivers()
    local list, parts = RailsDrivers(), {}
    for i, d in ipairs(list) do parts[i] = table.concat(d, ':') end
    local sig, now = table.concat(parts, ','), GetGameTimer()
    if sig == lastSent and (sig == '' or now - lastAt < 5000) then return false end
    lastSent, lastAt = sig, now
    TriggerClientEvent('d8-rails:drivers', -1, list)
    return true
end

CreateThread(function()
    while true do
        Wait(200)
        RailsSendDrivers()
    end
end)
