-- d8-rails: tells every game who stands in which cab, so the others see the driver held in it (Day8Core with
-- SeatPlayerOnObject; a player's own position lags behind the moving train), and puts the driver at the controls.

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

-- The driver's hands on the levers. It follows the list of drivers, so every way out of a cab ends it: F, down, dead,
-- gone, the train removed. Day8Core shows it to players who join later, and stops it when the player leaves the game or
-- this resource stops. An emote takes the place of the pose; when it is over the pose comes back (Day8Core with
-- GetPlayingAnimation; with an older one it is back the next time the player gets in).
local POSE = 'day8:train.json#train_drive'
local posing, noPose = {}, false -- entityId -> true; this Day8Core has no such clip

function RailsPoseDrivers()
    if noPose or type(PlayAnimation) ~= 'function' then return end
    local driving = {}
    if not (Config.CabView and Config.CabView.DriverPose == false) then
        for _, d in ipairs(RailsDrivers()) do driving[d[1]] = true end
    end
    for id in pairs(posing) do
        if not driving[id] then
            posing[id] = nil
            pcall(StopAnimation, id, POSE) -- only this clip: an emote or being down stays
        end
    end
    for id in pairs(driving) do
        if not posing[id] or (type(GetPlayingAnimation) == 'function' and GetPlayingAnimation(id) == nil) then
            local called, ok = pcall(PlayAnimation, id, POSE)
            if not called then
                noPose = true
                print('[d8-rails] drivers stand without a pose, this Day8Core has no clip for it: ' .. tostring(ok))
                return
            end
            posing[id] = ok and true or nil -- false: just went down or left; the next pass sees it
        end
    end
end

CreateThread(function()
    while true do
        Wait(200)
        RailsSendDrivers()
        RailsPoseDrivers()
    end
end)
