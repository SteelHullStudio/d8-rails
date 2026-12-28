-- d8-rails: tells every game who stands in which cab, so the others see the driver held in it (Day8Core with
-- SeatPlayerOnObject; a player's own position lags behind the moving train), and puts the driver at the controls.

local list, rowOf, lastAt = {}, {}, -1e9 -- { { entityId, train id, car, seatChild, isPassenger }, ... } as sent last

-- Makes the list again; true when it is another one than before.
local function change()
    local rows = {}
    rowOf = {}
    for source, trainId in pairs(RailsState.driverToTrain) do
        local st, p = RailsState.trains[trainId], GetPlayer(source)
        if p and (p.entityId or -1) > 0 and st and st.driverCar then
            rows[#rows + 1] = { p.entityId, trainId, st.driverCar, 'Seat_Driver', false }
            rowOf[source] = rows[#rows]
        end
    end
    for source, rec in pairs(RailsState.passengers or {}) do
        if not rowOf[source] then
            local p = GetPlayer(source)
            if p and (p.entityId or -1) > 0 and rec.trainId and rec.carIndex then
                rows[#rows + 1] = { p.entityId, rec.trainId, rec.carIndex, rec.seatChild or 'Seat_Pass1', true }
                rowOf[source] = rows[#rows]
            end
        end
    end
    for source, rec in pairs(RailsState.gunners or {}) do
        if not rowOf[source] then
            local p = GetPlayer(source)
            if p and (p.entityId or -1) > 0 and rec.trainId and rec.carIndex then
                rows[#rows + 1] = { p.entityId, rec.trainId, rec.carIndex, 'Seat_Gunner', true }
                rowOf[source] = rows[#rows]
            end
        end
    end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    local same = #rows == #list
    for i, d in ipairs(same and rows or {}) do
        local e = list[i]
        if d[1] ~= e[1] or d[2] ~= e[2] or d[3] ~= e[3] or d[4] ~= e[4] or d[5] ~= e[5] then same = false end
    end
    list = rows
    return not same
end

-- Is everyone still in the seat they were in?
local function asBefore()
    local n = 0
    for source, trainId in pairs(RailsState.driverToTrain) do
        local d, st = rowOf[source], RailsState.trains[trainId]
        if not d or not st or d[2] ~= trainId or d[3] ~= st.driverCar or d[5] == true then return false end
        n = n + 1
    end
    for source, rec in pairs(RailsState.passengers or {}) do
        if not RailsState.driverToTrain[source] then
            local d = rowOf[source]
            if not d or d[2] ~= rec.trainId or d[3] ~= rec.carIndex or d[4] ~= (rec.seatChild or 'Seat_Pass1') or d[5] ~= true then return false end
            n = n + 1
        end
    end
    for source, rec in pairs(RailsState.gunners or {}) do
        if not RailsState.driverToTrain[source] and not (RailsState.passengers and RailsState.passengers[source]) then
            local d = rowOf[source]
            if not d or d[2] ~= rec.trainId or d[3] ~= rec.carIndex or d[4] ~= 'Seat_Gunner' or d[5] ~= true then return false end
            n = n + 1
        end
    end
    return n == #list
end

-- Is this somebody at the controls of a train?
function RailsIsDriver(entityId)
    for i = 1, #list do if list[i][1] == entityId and not list[i][5] then return true end end
    return false
end

-- Does this somebody sit in a train at all: at the controls, as a passenger, at a gun?
function RailsIsSeated(entityId)
    for i = 1, #list do if list[i][1] == entityId then return true end end
    return false
end

-- Sends the list when it changed (server/trains.lua calls this at once when it may have), and every 5 s while someone
-- drives, for players who just joined.
function RailsSendDrivers()
    local changed, now = not asBefore() and change(), GetGameTimer()
    if not changed and (#list == 0 or now - lastAt < 5000) then return false end
    lastAt = now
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
    local wanted = not (Config.CabView and Config.CabView.DriverPose == false)
    for id in pairs(posing) do
        if not wanted or not RailsIsDriver(id) then
            posing[id] = nil
            pcall(StopAnimation, id, POSE) -- only this clip: an emote or being down stays
        end
    end
    for i = 1, wanted and #list or 0 do
        local id = list[i][1]
        if not list[i][5] and (not posing[id] or (type(GetPlayingAnimation) == 'function' and GetPlayingAnimation(id) == nil)) then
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
    local pass, posed = 0, nil -- the list the poses were last seen to for
    while true do
        Wait(250)
        if next(RailsState.driverToTrain) or next(RailsState.passengers or {}) or next(RailsState.gunners or {}) or #list > 0 or next(posing) then
            pass = pass + 1
            RailsSendDrivers()
            if posed ~= list or pass % 2 == 0 then
                posed = list
                RailsPoseDrivers()
            end
        end
    end
end)
