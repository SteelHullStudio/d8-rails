-- d8-rails passengers: multi-seat riding in passenger coaches, armored railbuses and locomotive co-driver seats.
-- Players board with F (or /railride), toggle 1st/3rd person view with V, switch seats with R (/railseat) and exit with F.

RailsState.passengers = RailsState.passengers or {} -- source -> { trainId, carIndex, carId, seatIndex, seatChild, carType }

local function carSeatList(carType)
    return D8Rails.PassengerSeats(carType)
end

-- Returns freeCount, totalCount for a car's passenger seats.
function RailsSeatCount(trainId, carIndex)
    local live = GetTrain(trainId)
    local car = live and live.cars and live.cars[carIndex]
    local seats = car and carSeatList(car.type)
    if not seats then return 0, 0 end
    local used = 0
    for _, rec in pairs(RailsState.passengers) do
        if rec.trainId == trainId and ((car.id and rec.carId == car.id) or rec.carIndex == carIndex) then
            used = used + 1
        end
    end
    return math.max(0, #seats - used), #seats
end

-- True when any passenger sits in this train (or specifically in carIndex when given).
function RailsHasPassengers(trainId, carIndex)
    local live = GetTrain(trainId)
    local car = carIndex and live and live.cars and live.cars[carIndex]
    for _, rec in pairs(RailsState.passengers) do
        if rec.trainId == trainId then
            if not carIndex then return true end
            if (car and car.id and rec.carId == car.id) or rec.carIndex == carIndex then return true end
        end
    end
    return false
end

local function isSeatTaken(trainId, carIndex, carId, seatIndex, ignoreSource)
    for src, rec in pairs(RailsState.passengers) do
        if src ~= ignoreSource and rec.trainId == trainId and rec.seatIndex == seatIndex then
            if (carId and rec.carId == carId) or rec.carIndex == carIndex then return true end
        end
    end
    return false
end

local function findFreeSeat(trainId, carIndex, carId, seats, startIdx, ignoreSource)
    local n = #seats
    local from = tonumber(startIdx) or 1
    for off = 0, n - 1 do
        local idx = ((from - 1 + off) % n) + 1
        if not isSeatTaken(trainId, carIndex, carId, idx, ignoreSource) then
            return idx, seats[idx]
        end
    end
    return nil
end

function RailsUnseatPassenger(source, exitPos, why)
    local rec = RailsState.passengers[source]
    if not rec then return false end
    RailsState.passengers[source] = nil
    local trainId, carIndex = rec.trainId, rec.carIndex
    local who = GetPlayer(source)
    RailsLog(('%s left passenger seat %s of train #%d (%s).'):format(
        who and who.name or ('player ' .. tostring(source)), tostring(rec.seatChild), trainId, why or 'left'))
    TriggerClientEvent('d8-rails:passengerSeat', source, false)

    if type(exitPos) == 'table' and exitPos.x and exitPos.y and exitPos.z then
        local live = GetTrain(trainId)
        local ref = (live and GetTrainCarPosition(trainId, carIndex)) or (live and live.front)
        if ref and RailsDist3(ref, exitPos) <= 8.0 then
            SetPlayerPosition(source, { x = exitPos.x, y = exitPos.y + 0.1, z = exitPos.z })
        end
    end

    if RailsSendDrivers then RailsSendDrivers() end
    if RailsFxTouch then RailsFxTouch(trainId) end
    TriggerEvent('d8-rails:passengerExited', source, trainId, carIndex)
    return true
end

function RailsUnseatTrainPassengers(trainId)
    local list = {}
    for src, rec in pairs(RailsState.passengers) do
        if rec.trainId == trainId then list[#list + 1] = src end
    end
    for _, src in ipairs(list) do
        RailsUnseatPassenger(src, nil, 'train removed')
    end
end

-- Keeps seated passengers attached to their car when trains couple or uncouple.
function RailsRebindPassengers(trainA, trainB)
    local liveA = trainA and GetTrain(trainA)
    local liveB = trainB and GetTrain(trainB)
    local function locate(carId)
        if not carId then return nil end
        for _, pair in ipairs({ { trainA, liveA }, { trainB, liveB } }) do
            local tid, live = pair[1], pair[2]
            for i, c in ipairs(live and live.cars or {}) do
                if c.id == carId then return tid, i end
            end
        end
        return nil
    end
    for src, rec in pairs(RailsState.passengers) do
        if rec.trainId == trainA or rec.trainId == trainB then
            local nt, ni = locate(rec.carId)
            if nt and ni then
                rec.trainId, rec.carIndex = nt, ni
            end
        end
    end
    if RailsSendDrivers then RailsSendDrivers() end
end

local function boardPassenger(source, trainId, carIndex, preferredSeat)
    local live = GetTrain(trainId)
    if not live or type(live.cars) ~= 'table' or not live.cars[carIndex] then return end
    local car = live.cars[carIndex]
    local seats = carSeatList(car.type)
    if not seats then
        Notify(source, 'This rail car has no passenger seats.')
        return
    end
    if type(IsPlayerDowned) == 'function' and IsPlayerDowned(source) then return end

    local p = GetPlayer(source)
    if not p or not p.position then return end
    local cp = GetTrainCarPosition(trainId, carIndex)
    if cp and RailsDist3(p.position, cp) > 9.5 then
        Notify(source, 'Move closer to the ' .. D8Rails.CarLabel(car.type) .. '.')
        return
    end

    local seatIdx, seatChild = findFreeSeat(trainId, carIndex, car.id, seats, preferredSeat or 1, source)
    if not seatIdx then
        Notify(source, 'All passenger seats in this ' .. D8Rails.CarLabel(car.type) .. ' are taken.')
        return
    end

    if RailsState.driverToTrain[source] and RailsUnseatDriver then
        RailsUnseatDriver(source, nil, 'moved to passenger seat')
    end
    if RailsState.passengers[source] then
        RailsState.passengers[source] = nil
    end

    RailsState.passengers[source] = {
        trainId = trainId,
        carIndex = carIndex,
        carId = car.id,
        seatIndex = seatIdx,
        seatChild = seatChild,
        carType = car.type,
    }
    TriggerClientEvent('d8-rails:passengerSeat', source, trainId, carIndex, seatIdx, seatChild, car.type)
    if RailsSendDrivers then RailsSendDrivers() end
    if RailsFxTouch then RailsFxTouch(trainId) end
    TriggerEvent('d8-rails:passengerEntered', source, trainId, carIndex, seatIdx)
end

RegisterNetEvent('d8-rails:enterPassenger', {
    rate = 3,
    burst = 5,
    maxBytes = 128,
    args = { 'integer', 'integer', 'integer?' },
}, function(trainId, carIndex, preferredSeat)
    local source = source
    boardPassenger(source, trainId, carIndex, preferredSeat)
end)

RegisterNetEvent('d8-rails:leavePassenger', {
    rate = 3,
    burst = 5,
    maxBytes = 256,
    args = { 'table?', 'string?' },
}, function(exitPos, why)
    local source = source
    RailsUnseatPassenger(source, exitPos, why and ('client: ' .. why:sub(1, 120)) or 'pressed F')
end)

RegisterNetEvent('d8-rails:switchSeat', {
    rate = 3,
    burst = 5,
    maxBytes = 64,
}, function()
    local source = source
    local rec = RailsState.passengers[source]
    if not rec then return end
    local seats = carSeatList(rec.carType)
    if not seats or #seats < 2 then return end
    local nextIdx, nextChild = findFreeSeat(rec.trainId, rec.carIndex, rec.carId, seats, (rec.seatIndex % #seats) + 1, source)
    if not nextIdx or nextIdx == rec.seatIndex then
        Notify(source, 'No other free seat in this car.')
        return
    end
    rec.seatIndex, rec.seatChild = nextIdx, nextChild
    TriggerClientEvent('d8-rails:passengerSeat', source, rec.trainId, rec.carIndex, nextIdx, nextChild, rec.carType)
    if RailsSendDrivers then RailsSendDrivers() end
end)

RegisterNetEvent('d8-rails:passengerCar', {
    rate = 5,
    burst = 10,
    maxBytes = 64,
    args = { 'integer', 'integer' },
}, function(trainId, carIndex)
    local source = source
    local rec = RailsState.passengers[source]
    if not rec then return end
    local live = GetTrain(trainId)
    local car = live and live.cars and live.cars[carIndex]
    if not car or not carSeatList(car.type) or not rec.carId or car.id ~= rec.carId then return end -- the same wagon only
    rec.trainId, rec.carIndex, rec.carId, rec.carType = trainId, carIndex, car.id, car.type
    if RailsSendDrivers then RailsSendDrivers() end
end)

RegisterCommand('railride', function(source)
    if RailsState.passengers[source] then
        RailsUnseatPassenger(source, nil, '/railride')
        return
    end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local bestT, bestC, bestD = nil, nil, 8.0
    for _, tid in ipairs(GetTrains() or {}) do
        local live = GetTrain(tid)
        for i, c in ipairs(live and live.cars or {}) do
            if carSeatList(c.type) then
                local cp = GetTrainCarPosition(tid, i)
                local d = cp and RailsDist3(cp, p.position)
                if d and d < bestD then bestT, bestC, bestD = tid, i, d end
            end
        end
    end
    if not bestT then
        Notify(source, 'Stand next to a passenger coach or railbus to board.')
        return
    end
    boardPassenger(source, bestT, bestC)
end, false)

RegisterCommand('railseat', function(source)
    local rec = RailsState.passengers[source]
    if not rec then
        Notify(source, 'Sit in a passenger car first.')
        return
    end
    local seats = carSeatList(rec.carType)
    if not seats or #seats < 2 then return end
    local nextIdx, nextChild = findFreeSeat(rec.trainId, rec.carIndex, rec.carId, seats, (rec.seatIndex % #seats) + 1, source)
    if not nextIdx or nextIdx == rec.seatIndex then
        Notify(source, 'No other free seat in this car.')
        return
    end
    rec.seatIndex, rec.seatChild = nextIdx, nextChild
    TriggerClientEvent('d8-rails:passengerSeat', source, rec.trainId, rec.carIndex, nextIdx, nextChild, rec.carType)
    if RailsSendDrivers then RailsSendDrivers() end
end, false)

AddEventHandler('playerDowned', function(player)
    if player and player.source then RailsUnseatPassenger(player.source, nil, 'went down') end
end)

AddEventHandler('playerDied', function(player)
    if player and player.source then RailsUnseatPassenger(player.source, nil, 'died') end
end)

AddEventHandler('playerDropped', function(player)
    if player and player.source then RailsUnseatPassenger(player.source, nil, 'disconnected') end
end)
