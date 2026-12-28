-- d8-rails trains: locomotive driving, fuel consumption, lights, horn, doors,
-- coupling/uncoupling, mine cart spawning and driver HUD telemetry.

local function findLocoIndex(liveTrain)
    if not liveTrain or type(liveTrain.cars) ~= 'table' then return nil end
    for i, c in ipairs(liveTrain.cars) do
        if c.loco then return i end
    end
    return nil
end

-- The number the car with this id has in a train now; nil: it is not in it.
local function carWithId(live, id)
    for i, c in ipairs(id and live and live.cars or {}) do
        if c.id == id then return i end
    end
    return nil
end

-- The locomotive the driver sits in. Coupling and uncoupling give cars other numbers: the car keeps its id, and the
-- driver's game tells the new number as well (d8-rails:seatCar). For a train nobody drives: the first locomotive.
local function driverCar(live, st)
    local i = st and st.driverCar
    local car = i and live and type(live.cars) == 'table' and live.cars[i]
    if car and car.loco then return i end
    return findLocoIndex(live)
end

-- Day8Core drives a train the way its first locomotive faces. True when locomotive carIndex faces the other way: for
-- the driver in that one forward and reverse are swapped.
local function facesOtherWay(live, carIndex)
    local first = findLocoIndex(live)
    local a, b = first and live.cars[first], carIndex and live.cars[carIndex]
    return a ~= nil and b ~= nil and (a.flipped == true) ~= (b.flipped == true)
end

-- Something about these trains changed (their cars, their lamps, who drives them, or they are gone): everyone hears of it.
local function changed(trainId, otherId)
    if RailsFxTouch then
        RailsFxTouch(trainId)
        RailsFxTouch(otherId)
    end
    if RailsSendDrivers then RailsSendDrivers() end
end

-- The locomotive nearest to a position, wherever it is in its train: trainId, car number; nil when none is within range.
local function nearestLoco(pos, range)
    local bestT, bestC, bestD = nil, nil, range
    for _, tid in ipairs(GetTrains() or {}) do
        local live = GetTrain(tid)
        for i, c in ipairs(live and live.cars or {}) do
            local at = c.loco and GetTrainCarPosition(tid, i) or nil
            local d = at and RailsDist3(at, pos)
            if d and d < bestD then bestT, bestC, bestD = tid, i, d end
        end
    end
    return bestT, bestC
end

-- A train that lost its driver: no throttle, brakes on.
local function brakeTrain(trainId, live)
    SetTrainControl(trainId, {
        throttle = 0,
        brake = 1,
        handbrake = live.handbrake == true,
        cruiseKmh = false,
    })
end

-- A train with the same cars, in the same order, whose front already stands where this one would go (spawned again
-- after a restart, the showcase train over the one a crash left behind): its id, or nil. trackPos is a FindTrack
-- result or a position.
function RailsFindTrain(consist, trackPos)
    if type(trackPos) ~= 'table' then return nil end
    local at = trackPos.position or trackPos
    if not D8Rails.Reuse.XYZ(at) then return nil end
    local key = D8Rails.Reuse.ConsistKey(consist)
    for tid in pairs(RailsState.trains) do
        local live = GetTrain(tid)
        if live and live.front and D8Rails.Reuse.ConsistKey(live.cars) == key
            and D8Rails.Reuse.Distance(live.front, at) <= D8Rails.Reuse.TrainTolerance then
            return tid
        end
    end
    return nil
end

-- How many locomotives a consist ({ 'shunter' } or { { type = 'shunter' } }) or the cars of GetTrain hold.
local function locoCount(cars)
    local n = 0
    for _, c in ipairs(type(cars) == 'table' and cars or {}) do
        local ty = type(c) == 'table' and c.type or c
        local def = RailsState.registeredCars[ty] or D8Rails.Cars[ty]
        if def and def.loco then n = n + 1 end
    end
    return n
end

-- The tanks of a train together: sum of each locomotive's tank capacity.
local function tankSize(cars)
    local fallback = (Config.Locomotive and Config.Locomotive.MaxFuel) or 1000
    local total = 0
    for _, c in ipairs(type(cars) == 'table' and cars or {}) do
        local ty = type(c) == 'table' and c.type or c
        local def = RailsState.registeredCars[ty] or D8Rails.Cars[ty]
        if def and def.loco then
            total = total + (tonumber(def.maxFuel) or fallback)
        end
    end
    return total > 0 and total or fallback
end

local function startFuelFor(cars)
    local fallback = (Config.Locomotive and Config.Locomotive.StartFuel) or 250
    local total = 0
    for _, c in ipairs(type(cars) == 'table' and cars or {}) do
        local ty = type(c) == 'table' and c.type or c
        local def = RailsState.registeredCars[ty] or D8Rails.Cars[ty]
        if def and def.loco then
            total = total + (tonumber(def.startFuel) or fallback)
        end
    end
    return total
end

-- Spawns a train, or finds the same train already standing there and returns that one: trainId, nil, true.
-- options.reuse = false always spawns a new one.
function RailsSpawnTrainInternal(consist, trackPos, options)
    options = options or {}
    if type(consist) ~= 'table' or #consist == 0 then
        return nil, 'consist must be a non-empty list of car types'
    end

    if options.reuse ~= false then
        local again = RailsFindTrain(consist, trackPos)
        if again then return again, nil, true end
    end

    local trainId, err = SpawnTrain(consist, trackPos, { owner = options.owner })
    if not trainId then
        return nil, err or 'cannot spawn train here'
    end

    local locoCfg = Config.Locomotive or {}
    local maxFuel = math.min(tonumber(options.maxFuel) or math.huge, tankSize(consist))
    local startFuel = tonumber(options.fuel)
    if startFuel == nil then
        startFuel = locoCount(consist) > 0 and startFuelFor(consist) or 0
    end
    startFuel = math.max(0, math.min(maxFuel, startFuel))

    local state = {
        id = trainId,
        consist = consist,
        fuel = startFuel,
        maxFuel = maxFuel,
        lights = options.lights == true,
        driver = nil,
        persist = options.persist ~= false,
        owner = options.owner,
        meta = options.meta,
        outOfFuelNotified = false,
    }
    RailsState.trains[trainId] = state
    RailsState.carStorageMap[trainId] = {}

    -- Bind persistent storage for every cargo-capable car in the consist.
    local live = GetTrain(trainId)
    if live and type(live.cars) == 'table' then
        for i, car in ipairs(live.cars) do
            if D8Rails.HasStorage(car.type) and RailsBindCartStorage then
                local key = type(options.storageKeys) == 'table' and RailsStorageKey(options.storageKeys[i]) or nil
                local existingId = key or type(options.storageIds) == 'table' and options.storageIds[i] or nil
                RailsBindCartStorage(trainId, i, existingId, key ~= nil)
            end
        end
    end

    if RailsTagCars then RailsTagCars(trainId, options) end

    if options.handbrake then
        SetTrainControl(trainId, { throttle = 0, brake = 1, handbrake = true })
    end

    if state.lights then
        TriggerClientEvent('d8-rails:lights', -1, trainId, true)
    end
    changed(trainId)

    if not options.skipSave and state.persist then
        RailsMarkDirty('trains')
    end

    TriggerEvent('d8-rails:trainSpawned', trainId, consist, options)
    return trainId
end

function RailsDeleteTrainInternal(trainId)
    local st = RailsState.trains[trainId]
    if st and st.driver then
        local drv = st.driver
        RailsState.driverToTrain[drv] = nil
        st.driver = nil
        TriggerClientEvent('d8-rails:seat', drv, false)
        TriggerEvent('d8-rails:driverExited', drv, trainId)
    end
    if RailsUnseatTrainPassengers then RailsUnseatTrainPassengers(trainId) end
    if RailsUnseatTrainGunners then RailsUnseatTrainGunners(trainId) end

    local live = GetTrain(trainId)
    local ok = DeleteTrain(trainId)
    RailsState.trains[trainId] = nil
    RailsState.carStorageMap[trainId] = nil
    changed(trainId)
    local ploughs = nil
    for _, c in ipairs(ok and live and live.cars or {}) do
        if c.id and RailsState.cars then
            local rec = RailsState.cars[c.id]
            RailsState.cars[c.id] = nil
            if RailsLend then RailsLend(c.id) end
            if rec and rec.storage and RailsDropStore then RailsDropStore(rec.storage) end
            if rec and rec.plough then
                ploughs = ploughs or {}
                ploughs[#ploughs + 1] = rec.plough
            end
        end
    end
    if ok then
        RailsMarkDirty('trains')
        TriggerEvent('d8-rails:trainDeleted', trainId)
        if ploughs and RailsPloughsBack then RailsPloughsBack(ploughs) end
    end
    return ok
end

local function unseatDriver(source, exitPos, why)
    local trainId = RailsState.driverToTrain[source]
    if not trainId then return end
    local who = GetPlayer(source)
    RailsLog(('%s left the cab of train #%d (%s).'):format(who and who.name or ('player ' .. tostring(source)), trainId, why or 'left'))
    RailsState.driverToTrain[source] = nil
    local st = RailsState.trains[trainId]
    local live = GetTrain(trainId)
    local locoIdx = driverCar(live, st) or 1
    if st then
        st.driver, st.driverCar, st.driverCarId, st.lastCar = nil, nil, nil, locoIdx
    end
    changed(trainId)
    if live then
        brakeTrain(trainId, live)
    end
    if RailsFxNow then RailsFxNow(trainId) end -- the engine stops, the door opens
    TriggerClientEvent('d8-rails:seat', source, false)

    -- Move player cleanly to Exit_L / Exit_R if the client supplied a valid nearby exit position.
    if type(exitPos) == 'table' and exitPos.x and exitPos.y and exitPos.z and live and live.front then
        local carPos = GetTrainCarPosition(trainId, locoIdx)
        local ref = carPos or live.front
        if RailsDist3(ref, exitPos) <= 7.0 then
            SetPlayerPosition(source, { x = exitPos.x, y = exitPos.y + 0.1, z = exitPos.z })
        end
    end

    TriggerEvent('d8-rails:driverExited', source, trainId)
    RailsMarkDirty('trains')
end

RailsUnseatDriver = unseatDriver

-- =============================================================================
-- Cab seating, driving controls, horn, lights & refuel
-- =============================================================================
local hudSent = {} -- source -> what that driver's bar last got, and when
local tellHud -- (source, trainId), further down

RegisterNetEvent('d8-rails:enterCab', {
    rate = 3,
    burst = 5,
    maxBytes = 128,
    args = { 'integer', 'integer?' },
}, function(trainId, carIndex)
    local source = source
    local live = GetTrain(trainId)
    if not live then return end
    -- the locomotive the player stands at (a coupled train can have more than one); without a number the first
    local asked = carIndex and type(live.cars) == 'table' and live.cars[carIndex]
    local locoIdx = asked and asked.loco and carIndex or findLocoIndex(live)
    if not locoIdx then
        Notify(source, 'This train has no locomotive.')
        return
    end

    local st = RailsState.trains[trainId]
    if not st then
        -- Support trains spawned directly via core SpawnTrain (e.g. by another resource).
        local locoCfg = Config.Locomotive or {}
        st = {
            id = trainId,
            fuel = locoCfg.StartFuel or 250,
            maxFuel = locoCfg.MaxFuel or 1000,
            lights = false,
            driver = nil,
            persist = false,
        }
        RailsState.trains[trainId] = st
    end

    if st.driver and st.driver ~= source then
        Notify(source, 'Another driver is already in the cab.')
        return
    end
    if type(IsPlayerDowned) == 'function' and IsPlayerDowned(source) then return end
    if RailsDriveCheck then
        local okDrive, why = RailsDriveCheck(source, trainId, locoIdx)
        if not okDrive then
            Notify(source, why or 'You may not drive this train.', { type = 'error', seconds = 6 })
            return
        end
    end

    local p = GetPlayer(source)
    if not p or not p.position then return end
    local carPos = GetTrainCarPosition(trainId, locoIdx)
    local maxRange = (Config.Locomotive and Config.Locomotive.EnterRange) or 6.0
    if carPos and RailsDist3(p.position, carPos) > (maxRange + 2.5) then
        Notify(source, 'Move closer to the locomotive cab.')
        return
    end

    if RailsState.driverToTrain[source] then
        unseatDriver(source, nil, 'entered another cab')
    end
    if RailsState.passengers and RailsState.passengers[source] and RailsUnseatPassenger then
        RailsUnseatPassenger(source, nil, 'entered cab')
    end
    if RailsState.gunners and RailsState.gunners[source] and RailsUnseatGunner then
        RailsUnseatGunner(source, nil, 'entered cab')
    end

    st.driver, st.driverCar, st.driverCarId = source, locoIdx, live.cars[locoIdx].id
    st.back = facesOtherWay(live, locoIdx)
    st.outOfFuelNotified = false
    RailsState.driverToTrain[source] = trainId
    changed(trainId)
    -- The reverser is as it was left in this cab; in a cab nobody drove from yet, forward is where it faces.
    local reverse = false
    if st.lastCar == locoIdx or (not st.lastCar and not st.back) then
        reverse = (live.reverse == true) ~= st.back
    end
    TriggerClientEvent('d8-rails:seat', source, trainId, locoIdx, {
        carType = live.cars[locoIdx].type,
        reverse = reverse,
        handbrake = live.handbrake == true,
        cruiseKmh = (live.cruiseKmh or 0) > 0 and live.cruiseKmh, -- 0 is off, and true for a script
        lights = st.lights == true,
    })
    if RailsTellHold then RailsTellHold(source, trainId) end -- it hit something a moment ago
    if RailsFxNow then RailsFxNow(trainId) end -- the door shuts, the engine starts
    hudSent[source] = nil
    tellHud(source, trainId)
    RailsLog(('%s entered the cab of train #%d%s.'):format(p.name or ('player ' .. tostring(source)), trainId,
        #live.cars > 1 and (' (car %d of %d)'):format(locoIdx, #live.cars) or ''))
    TriggerEvent('d8-rails:driverEntered', source, trainId)
end)

RegisterNetEvent('d8-rails:leaveCab', {
    rate = 3,
    burst = 5,
    maxBytes = 256,
    args = { 'table?', 'string?' },
}, function(exitPos, why)
    local source = source
    unseatDriver(source, exitPos, why and ('client: ' .. why:sub(1, 120)) or 'pressed F')
end)

-- The driver's locomotive got another number, or came into another train (cars were coupled or uncoupled). The driver's
-- game keeps them in the cab they sit in and tells which car that is now.
RegisterNetEvent('d8-rails:seatCar', {
    rate = 5,
    burst = 10,
    maxBytes = 64,
    args = { 'integer', 'integer' },
}, function(trainId, carIndex)
    local source = source
    local oldId = RailsState.driverToTrain[source]
    if not oldId then return end
    local live = GetTrain(trainId)
    local car = live and type(live.cars) == 'table' and live.cars[carIndex]
    local st = RailsState.trains[trainId]
    if not car or not car.loco or not st then return end
    local p = GetPlayer(source)
    local at = GetTrainCarPosition(trainId, carIndex)
    if not p or not p.position or not at or RailsDist3(p.position, at) > 12.0 then return end
    if st.driver and st.driver ~= source then
        unseatDriver(source, nil, 'the train has another driver')
        return
    end
    if trainId ~= oldId then
        -- uncoupled: the driver left with this part, the other part stays behind and brakes
        local old, oldLive = RailsState.trains[oldId], GetTrain(oldId)
        if old and old.driver == source then
            old.driver, old.driverCar, old.driverCarId = nil, nil, nil
            if oldLive then brakeTrain(oldId, oldLive) end
        end
        RailsState.driverToTrain[source] = trainId
        st.driver = source
        st.outOfFuelNotified = false
        changed(oldId)
        TriggerEvent('d8-rails:driverExited', source, oldId)
        TriggerEvent('d8-rails:driverEntered', source, trainId)
    end
    st.driverCar, st.driverCarId = carIndex, car.id
    st.back = facesOtherWay(live, carIndex)
    changed(trainId)
    -- the car objects were made again: engine and door as they were
    if RailsFxNow then RailsFxNow(trainId) end
    RailsLog(('%s drives train #%d from car %d of %d now (cars were coupled or uncoupled).')
        :format(p.name or ('player ' .. tostring(source)), trainId, carIndex, #live.cars))
end)

RegisterNetEvent('d8-rails:control', {
    rate = 15,
    burst = 25,
    maxBytes = 256,
    args = { 'table' },
}, function(c)
    local source = source
    local trainId = RailsState.driverToTrain[source]
    if not trainId then return end
    local st = RailsState.trains[trainId]
    if not D8Rails.Motion(trainId) then -- the train is gone (another resource took it away): out of the cab in their game too
        RailsState.driverToTrain[source] = nil
        TriggerClientEvent('d8-rails:seat', source, false)
        return
    end

    local throttle = math.max(0, math.min(1, tonumber(c.throttle) or 0))
    local brake = math.max(0, math.min(1, tonumber(c.brake) or 0))
    local reverse = c.reverse == true
    local handbrake = c.handbrake == true
    local cruiseKmh = (type(c.cruiseKmh) == 'number' and c.cruiseKmh > 0) and c.cruiseKmh or false

    -- just hit something (Config.Collision): brake, whatever the driver does, until the hold runs out
    local held = RailsCollisionHold and RailsCollisionHold(trainId) or nil
    if held then
        throttle = 0
        cruiseKmh = false
        brake = math.max(brake, held)
    end

    if st and (st.fuel or 0) <= 0 then
        if (throttle > 0 or cruiseKmh) and not st.outOfFuelNotified then
            st.outOfFuelNotified = true
            Notify(source, 'Out of fuel. Use /railrefuel with gasoline cans.')
        end
        throttle = 0
        cruiseKmh = false
    end
    local share, best = RailsEngineShare(trainId)
    throttle, cruiseKmh = D8Rails.WornControl(share, throttle, cruiseKmh, best)

    SetTrainControl(trainId, {
        throttle = throttle,
        brake = brake,
        reverse = reverse ~= (st ~= nil and st.back == true),
        handbrake = handbrake,
        cruiseKmh = cruiseKmh,
    })
end)

RegisterNetEvent('d8-rails:horn', {
    rate = 3,
    burst = 5,
    maxBytes = 64,
    args = { 'boolean?' },
}, function(here) -- here: the driver's own game played it already
    local source = source
    local trainId = RailsState.driverToTrain[source]
    if not trainId then return end
    local live = GetTrain(trainId)
    if not live then return end
    local p = here == true and GetPlayer(source)
    TriggerClientEvent('d8-rails:horn', -1, trainId, driverCar(live, RailsState.trains[trainId]) or 1, p and p.entityId or nil)
end)

RegisterNetEvent('d8-rails:toggleLights', {
    rate = 4,
    burst = 6,
    maxBytes = 64,
    args = { 'boolean?' },
}, function(on) -- as the driver saw them when the key went down; nil: the other way
    local source = source
    local trainId = RailsState.driverToTrain[source]
    if not trainId then return end
    local st = RailsState.trains[trainId]
    if not st then return end
    if on == nil then on = not st.lights end
    st.lights = on
    TriggerClientEvent('d8-rails:lights', -1, trainId, st.lights)
    tellHud(source, trainId)
    RailsMarkDirty('trains')
end)

local function doRefuel(source)
    local p = GetPlayer(source)
    if not p or not p.position then return end

    local targetId = RailsState.driverToTrain[source] or nearestLoco(p.position, 7.0)

    if not targetId then
        Notify(source, 'Stand next to a locomotive (or sit in the cab) to refuel.')
        return
    end

    local st = RailsState.trains[targetId]
    if not st then return end
    local locoCfg = Config.Locomotive or {}
    local maxFuel = st.maxFuel or locoCfg.MaxFuel or 1000
    local missing = math.floor(maxFuel - (st.fuel or 0))
    if missing <= 0 then
        Notify(source, 'Fuel tank is already full.')
        return
    end

    local fuelItem = locoCfg.FuelItem or 'ammoGasCan'
    local batch = math.min(missing, locoCfg.RefuelBatch or 100)

    GetItemCount(source, fuelItem, function(have)
        local take = math.min(batch, tonumber(have) or 0)
        if take > 0 then
            TakeItem(source, fuelItem, take, function(ok, reason)
                if not ok then
                    Notify(source, 'Refuel failed: ' .. tostring(reason))
                    return
                end
                st.fuel = math.min(maxFuel, (st.fuel or 0) + take)
                st.outOfFuelNotified = false
                RailsMarkDirty('trains')
                Notify(source, ('Refueled +%d (%d / %d).'):format(take, math.floor(st.fuel), math.floor(maxFuel)))
            end)
            return
        end
        -- Fallback: draw fuel directly from any coupled fuel tanker wagon in this train.
        local live = GetTrain(targetId)
        local smap = RailsState.carStorageMap[targetId]
        local pumped = 0
        if live and live.cars and smap and RailsStoreTake then
            for i, c in ipairs(live.cars) do
                local def = D8Rails.CarDef(c.type)
                if def and def.refuelSource and smap[i] and pumped < batch then
                    local got = RailsStoreTake(smap[i], fuelItem, batch - pumped)
                    if got > 0 then
                        pumped = pumped + got
                        if RailsUpdateCartWeight then RailsUpdateCartWeight(targetId, i) end
                    end
                end
            end
        end
        if pumped > 0 then
            st.fuel = math.min(maxFuel, (st.fuel or 0) + pumped)
            st.outOfFuelNotified = false
            RailsMarkDirty('trains')
            Notify(source, ('Pumped +%d from coupled tanker (%d / %d).'):format(pumped, math.floor(st.fuel), math.floor(maxFuel)))
        else
            Notify(source, 'You have no ' .. fuelItem .. ' (and no coupled tanker has any) to refuel with.')
        end
    end)
end

RegisterNetEvent('d8-rails:refuel', {
    rate = 2,
    burst = 4,
    maxBytes = 64,
}, function()
    local source = source
    doRefuel(source)
end)

RegisterCommand('railrefuel', function(source)
    doRefuel(source)
end, false)

-- =============================================================================
-- Coupling, uncoupling & mine cart placement
-- =============================================================================
-- Another train whose end is close enough to an end of trainId to couple, or nil.
function RailsCoupleCandidate(trainA)
    local tA = GetTrain(trainA)
    if not tA or not tA.front or not tA.rear then return nil end
    local coupleRange = ((Config.Physics and Config.Physics.CoupleGap) or 1.5) + 3.0
    local trainB, bestGap = nil, coupleRange
    for _, tid in ipairs(GetTrains() or {}) do
        if tid ~= trainA then
            local tB = GetTrain(tid)
            if tB and tB.front and tB.rear then
                local gap = math.min(
                    RailsDist3(tA.front, tB.front),
                    RailsDist3(tA.front, tB.rear),
                    RailsDist3(tA.rear, tB.front),
                    RailsDist3(tA.rear, tB.rear)
                )
                if gap < bestGap then trainB, bestGap = tid, gap end
            end
        end
    end
    return trainB
end

-- The coupling between two cars nearest to a point, within range: train id, the car before it, or nil.
function RailsCouplingAt(pos, range)
    local bestT, bestI, bestD = nil, nil, range or 2.0
    for _, tid in ipairs(GetTrains() or {}) do
        local t = GetTrain(tid)
        for i = 1, #(t and t.cars or {}) - 1 do
            local a, b = GetTrainCarPosition(tid, i), GetTrainCarPosition(tid, i + 1)
            local function length(c) return (RailsState.registeredCars[c.type] or D8Rails.Cars[c.type] or {}).length or 1 end
            local la, lb = length(t.cars[i]), length(t.cars[i + 1])
            if a and b then
                local k = la / (la + lb)
                local dx, dz = a.x + (b.x - a.x) * k - pos.x, a.z + (b.z - a.z) * k - pos.z
                local d = math.sqrt(dx * dx + dz * dz)
                if d < bestD and math.abs(a.y + (b.y - a.y) * k - pos.y) <= 2.5 then bestT, bestI, bestD = tid, i, d end
            end
        end
    end
    return bestT, bestI
end

-- Splits a train behind car splitAt. Parts nobody drives get the handbrake, so they do not roll away.
local function split(source, trainId, splitAt)
    local newId, err = UncoupleCars(trainId, splitAt)
    if not newId then
        Notify(source, 'Not uncoupled: ' .. tostring(err) .. '.', { type = 'error' })
        return false
    end
    for _, tid in ipairs({ trainId, newId }) do
        local st = RailsState.trains[tid]
        if not (st and st.driver) then SetTrainControl(tid, { throttle = 0, brake = 1, handbrake = true, cruiseKmh = false }) end
    end
    return newId
end

-- On foot at a coupling: K takes it apart.
local function uncoupleHere(source, trainId, splitAt)
    local live = GetTrain(trainId)
    if live and math.abs(tonumber(live.speed) or 0) > 0.3 then
        Notify(source, 'Stop the train before you uncouple it.', { type = 'error' })
        return
    end
    if split(source, trainId, splitAt) then Notify(source, 'Uncoupled.', { type = 'success', seconds = 2 }) end
end

local function doCouple(source)
    local p = GetPlayer(source)
    if not p or not p.position then return end
    if not RailsState.driverToTrain[source] then
        local at, behind = RailsCouplingAt(p.position)
        if at then return uncoupleHere(source, at, behind) end
    end

    local trainA = RailsState.driverToTrain[source]
    local allTrains = GetTrains() or {}

    if not trainA then
        local bestD = 8.0
        for _, tid in ipairs(allTrains) do
            local t = GetTrain(tid)
            if t and t.front and t.rear then
                local d = math.min(RailsDist3(p.position, t.front), RailsDist3(p.position, t.rear))
                if d < bestD then trainA, bestD = tid, d end
            end
        end
    end
    if not trainA then
        Notify(source, 'No train nearby to couple.')
        return
    end

    local tA = GetTrain(trainA)
    if not tA then return end
    local trainB = RailsCoupleCandidate(trainA)

    if not trainB then
        Notify(source, 'No adjacent rail car close enough to couple.')
        return
    end

    local ok, err = CoupleCars(trainA, trainB)
    if not ok then
        Notify(source, 'Not coupled: ' .. tostring(err) .. '.', { type = 'error' })
        return
    end
    Notify(source, 'Coupled cars together.')
end

local function doUncouple(source, afterCar)
    local trainId = RailsState.driverToTrain[source]
    if not trainId then
        local p = GetPlayer(source)
        if not p or not p.position then return end
        local bestD = 8.0
        for _, tid in ipairs(GetTrains() or {}) do
            local t = GetTrain(tid)
            if t and t.front and t.rear then
                local d = math.min(RailsDist3(p.position, t.front), RailsDist3(p.position, t.rear))
                if d < bestD then trainId, bestD = tid, d end
            end
        end
    end
    if not trainId then
        Notify(source, 'No train nearby to uncouple.')
        return
    end
    local live = GetTrain(trainId)
    if not live or not live.cars or #live.cars < 2 then
        Notify(source, 'This train only has one car.')
        return
    end
    local splitAt = tonumber(afterCar) or (#live.cars - 1)
    splitAt = math.max(1, math.min(#live.cars - 1, math.floor(splitAt)))
    local newId = split(source, trainId, splitAt)
    if not newId then return end
    Notify(source, ('Uncoupled car(s) behind position %d (new train #%d).'):format(splitAt, newId))
end

RegisterNetEvent('d8-rails:couple', {
    rate = 2,
    burst = 4,
    maxBytes = 64,
}, function()
    local source = source
    doCouple(source)
end)

RegisterNetEvent('d8-rails:uncouple', {
    rate = 2,
    burst = 4,
    maxBytes = 64,
    args = { 'integer?' },
}, function(afterCar)
    local source = source
    doUncouple(source, afterCar)
end)

RegisterCommand('railcouple', function(source)
    doCouple(source)
end, false)

RegisterCommand('railuncouple', function(source, args)
    doUncouple(source, tonumber(args[1]))
end, false)

-- Preserve fuel, lights and mine cart storage maps when trains couple or uncouple.
AddEventHandler('trainCoupled', function(trainId, joinedId)
    local stA = RailsState.trains[trainId]
    local stB = RailsState.trains[joinedId]
    if stA then stA.lastCar = nil end -- the cars have other numbers now
    if stB and stB.driver then
        local drv = stB.driver
        if stA and not stA.driver then
            -- the driver of the joined part drives the whole train now, from the same cab
            stA.driver, stA.driverCar, stA.driverCarId = drv, nil, stB.driverCarId
            RailsState.driverToTrain[drv] = trainId
        else
            RailsState.driverToTrain[drv] = nil
            TriggerClientEvent('d8-rails:seat', drv, false)
        end
    end
    local whole = stA and GetTrain(trainId)
    if stA and stA.driver then
        stA.driverCar = carWithId(whole, stA.driverCarId) or stA.driverCar
        stA.back = facesOtherWay(whole, driverCar(whole, stA))
    end
    if stA and stB then
        -- the tanks count together from now on: nothing is lost
        stA.maxFuel = math.max(stA.maxFuel or 0, stB.maxFuel or 0, tankSize(whole and whole.cars))
        stA.fuel = math.min(stA.maxFuel, (stA.fuel or 0) + (stB.fuel or 0))
        stA.lights = stA.lights == true or stB.lights == true
    end
    -- Every mine cart keeps its own storage: by the car's id, or by number when the game gives no ids.
    local synced = RailsSyncStorage and RailsSyncStorage(trainId)
    local mapA = RailsState.carStorageMap[trainId] or {}
    local mapB = RailsState.carStorageMap[joinedId] or {}
    local live = GetTrain(trainId)
    if not synced and live and live.cars then
        local combined = {}
        local bOffset = #live.cars
        local bCount = 0
        for _ in pairs(mapB) do bCount = bCount + 1 end
        for i, car in ipairs(live.cars) do
            if mapA[i] then
                combined[i] = mapA[i]
            else
                -- Pick first unused storageId from mapB for newly attached minecarts.
                for k, sid in pairs(mapB) do
                    if sid then
                        combined[i] = sid
                        mapB[k] = nil
                        break
                    end
                end
                if not combined[i] and D8Rails.HasStorage(car.type) and RailsBindCartStorage then
                    combined[i] = RailsBindCartStorage(trainId, i, nil)
                end
            end
        end
        RailsState.carStorageMap[trainId] = combined
        for i, sid in pairs(combined) do
            if RailsUpdateCartWeight then RailsUpdateCartWeight(trainId, i) end
        end
    end
    RailsState.trains[joinedId] = nil
    RailsState.carStorageMap[joinedId] = nil
    if RailsRebindPassengers then RailsRebindPassengers(trainId, joinedId) end
    if RailsRebindGunners then RailsRebindGunners(trainId, joinedId) end
    changed(trainId, joinedId)
    RailsMarkDirty('trains')
end)

AddEventHandler('trainUncoupled', function(trainId, newTrainId)
    local stA = RailsState.trains[trainId]
    if stA then stA.lastCar = nil end
    local liveA = GetTrain(trainId)
    local liveB = GetTrain(newTrainId)
    local countA = (liveA and liveA.cars and #liveA.cars) or 1

    -- every locomotive takes an equal share of the fuel along; carts take none
    local locosA, locosB = locoCount(liveA and liveA.cars), locoCount(liveB and liveB.cars)
    local fuelB = 0
    if stA and locosA + locosB > 0 then
        fuelB = (stA.fuel or 0) * locosB / (locosA + locosB)
        stA.fuel = (stA.fuel or 0) - fuelB
        if locosB > 0 then stA.maxFuel = math.max(stA.fuel, tankSize(liveA and liveA.cars)) end
    end
    RailsState.trains[newTrainId] = {
        id = newTrainId,
        fuel = fuelB,
        maxFuel = math.max(fuelB, tankSize(liveB and liveB.cars)),
        lights = stA and stA.lights == true and locosB > 0,
        driver = nil,
        persist = stA and stA.persist ~= false or true,
        owner = stA and stA.owner or nil,
    }

    -- the driver stays in the cab they sit in; when that went along with the new part, this one stays behind and brakes
    local drv, went = stA and stA.driver, nil
    if drv then
        local at = carWithId(liveA, stA.driverCarId)
        went = not at and carWithId(liveB, stA.driverCarId)
        if went then
            local stB = RailsState.trains[newTrainId]
            stB.driver, stB.driverCar, stB.driverCarId, stB.back = drv, went, stA.driverCarId, facesOtherWay(liveB, went)
            stA.driver, stA.driverCar, stA.driverCarId = nil, nil, nil
            RailsState.driverToTrain[drv] = newTrainId
            brakeTrain(trainId, liveA)
        else
            stA.driverCar = at or stA.driverCar
            stA.back = facesOtherWay(liveA, driverCar(liveA, stA))
        end
    end
    if RailsRebindPassengers then RailsRebindPassengers(trainId, newTrainId) end
    if RailsRebindGunners then RailsRebindGunners(trainId, newTrainId) end
    changed(trainId, newTrainId)
    if went then
        TriggerEvent('d8-rails:driverExited', drv, trainId)
        TriggerEvent('d8-rails:driverEntered', drv, newTrainId)
    end

    if RailsSyncStorage and RailsSyncStorage(trainId) and RailsSyncStorage(newTrainId) then
        RailsMarkDirty('trains')
        return
    end
    local oldMap = RailsState.carStorageMap[trainId] or {}
    local newMapA, newMapB = {}, {}
    for idx, sid in pairs(oldMap) do
        if idx <= countA then
            newMapA[idx] = sid
        else
            newMapB[idx - countA] = sid
        end
    end
    RailsState.carStorageMap[trainId] = newMapA
    RailsState.carStorageMap[newTrainId] = newMapB
    for i in pairs(newMapA) do
        if RailsUpdateCartWeight then RailsUpdateCartWeight(trainId, i) end
    end
    for i in pairs(newMapB) do
        if RailsUpdateCartWeight then RailsUpdateCartWeight(newTrainId, i) end
    end
    RailsMarkDirty('trains')
end)

-- Place a mine cart item onto nearby track.
local function doPlaceCart(source)
    if not Config.EnableBuilding then
        Notify(source, 'Placing rolling stock is disabled on this server.')
        return
    end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local tp = FindTrack(p.position, 8.0)
    if not tp then
        Notify(source, 'Stand within 8 m of a railway track to place a mine cart.')
        return
    end
    TakeItem(source, D8Rails.Items.MineCart, 1, function(ok, reason)
        if not ok then
            Notify(source, 'You need a Mine Cart item.' .. (reason and (' (' .. tostring(reason) .. ')') or ''))
            return
        end
        local tid, err, reused = RailsSpawnTrainInternal({ 'minecart' }, tp, {
            handbrake = true,
            owner = GetPlayerSteamId(source),
            persist = true,
        })
        if not tid then
            GiveItem(source, D8Rails.Items.MineCart, 1)
            Notify(source, 'Cannot place mine cart here: ' .. tostring(err))
            return
        end
        if reused then
            GiveItem(source, D8Rails.Items.MineCart, 1)
            Notify(source, 'A mine cart already stands there (train #' .. tid .. ').')
            return
        end
        Notify(source, 'Placed mine cart (train #' .. tid .. ').')
    end)
end

RegisterNetEvent('d8-rails:placeCart', {
    rate = 2,
    burst = 4,
    maxBytes = 64,
}, function()
    local source = source
    doPlaceCart(source)
end)

RegisterCommand('railcart', function(source)
    doPlaceCart(source)
end, false)

-- =============================================================================
-- Rolling stock from an item: hold the locomotive or mine cart, aim at a track, left-click
-- =============================================================================
local function findForWalk(pos)
    local t = FindTrack(vector3(pos.x, pos.y, pos.z), 1.0)
    if not t or not t.position then return nil end
    return { position = t.position, heading = t.heading }
end

-- Where a car of carType goes for a player aiming at `aim` while looking `lookYaw` degrees: its front at the track
-- point under the crosshair, facing the way the player looks along the track, the rest of the car behind it toward
-- the player. Returns { trackPos, x, y, z, yaw, length } or nil, reason.
function RailsCarPlacement(carType, aim, lookYaw)
    local def = RailsState.registeredCars[carType]
    local car = D8Rails.Cars[carType]
    if not def or not car then return nil, 'unknown rail car' end
    local length = def.length or car.length
    local bogie = def.bogie or car.bogie
    local tp = FindTrack(vector3(aim.x, aim.y, aim.z), 3.0)
    if not tp or not tp.position then return nil, 'aim at a railway track' end
    local h = tp.heading or 0
    local diff = (h - (lookYaw or 0) + 180) % 360 - 180
    local dir = math.abs(diff) <= 90 and 1 or -1
    local back = dir > 0 and (h + 180) % 360 or h
    local pts, walked = D8Rails.WalkTrack(findForWalk, tp.position, back, length, 0.5)
    if walked < length - 0.1 then
        return nil, ('a %s needs %.1f m of track behind the aim point; this line has %.1f m there. Lay more track or aim further along'):format(
            car.label, length, walked)
    end
    local pose = D8Rails.CarPose(pts, length, bogie)
    pose.trackPos = { piece = tp.piece, path = tp.path, s = tp.s, dir = dir }
    pose.length = length
    return pose
end

RegisterNetEvent('d8-rails:queryCarPlacement', {
    rate = 8,
    burst = 12,
    maxBytes = 160,
    args = { 'string', 'number', 'number', 'number', 'number' },
}, function(carType, x, y, z, lookYaw)
    local source = source
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local aim = vector3(x, y, z)
    if RailsDist3(p.position, aim) > (Config.BuildRange or 14.0) + 2.0 then
        TriggerClientEvent('d8-rails:carPlacement', source, { ok = false, reason = 'too far away' })
        return
    end
    local pose, why = RailsCarPlacement(carType, aim, lookYaw)
    if not pose then
        TriggerClientEvent('d8-rails:carPlacement', source, { ok = false, reason = why, carType = carType })
        return
    end
    TriggerClientEvent('d8-rails:carPlacement', source, { ok = true, carType = carType, x = pose.x, y = pose.y, z = pose.z, yaw = pose.yaw })
end)

RegisterNetEvent('d8-rails:placeCar', {
    rate = 2,
    burst = 4,
    maxBytes = 160,
    args = { 'string', 'number', 'number', 'number', 'number' },
}, function(carType, x, y, z, lookYaw)
    local source = source
    if not Config.EnableBuilding then
        Notify(source, 'Placing rolling stock is disabled on this server.', { type = 'error' })
        return
    end
    local item = D8Rails.ItemByCar[carType]
    local car = D8Rails.Cars[carType]
    if not item or not car then return end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local aim = vector3(x, y, z)
    if RailsDist3(p.position, aim) > (Config.BuildRange or 14.0) + 2.0 then
        Notify(source, 'Too far away: aim at a track within ' .. math.floor(Config.BuildRange or 14.0) .. ' m.', { type = 'error' })
        return
    end
    local pose, why = RailsCarPlacement(carType, aim, lookYaw)
    if not pose then
        Notify(source, 'Cannot place the ' .. car.label .. ': ' .. tostring(why) .. '.', { type = 'error', seconds = 6 })
        return
    end
    TakeItem(source, item, 1, function(ok, reason)
        if not ok then
            Notify(source, 'You need a ' .. car.label .. ' in your inventory' .. (reason and (' (' .. tostring(reason) .. ')') or '') .. '.', { type = 'error' })
            return
        end
        local tid, err, reused = RailsSpawnTrainInternal({ carType }, pose.trackPos, {
            handbrake = true,
            owner = GetPlayerSteamId(source),
            persist = true,
        })
        if not tid then
            GiveItem(source, item, 1)
            Notify(source, 'Cannot place the ' .. car.label .. ': ' .. tostring(err) .. '.', { type = 'error', seconds = 6 })
            return
        end
        if reused then
            GiveItem(source, item, 1)
            Notify(source, 'A ' .. car.label .. ' already stands there (train #' .. tid .. ').', { type = 'error' })
            return
        end
        local hint = car.loco and ' Press F at the cab door to drive (W/S), Space releases the handbrake.' or ' Push it against a locomotive (or /railcouple) to couple.'
        Notify(source, 'Placed ' .. car.label .. ' (train #' .. tid .. ').' .. hint, { type = 'success', seconds = 6 })
    end)
end)

-- The car nearest to a point within range: trainId, car index, car type, distance.
local function carNear(pos, range)
    local bestT, bestI, bestType, bestD = nil, nil, nil, range
    for _, tid in ipairs(GetTrains() or {}) do
        local live = GetTrain(tid)
        if live and type(live.cars) == 'table' then
            for i, c in ipairs(live.cars) do
                local cp = GetTrainCarPosition(tid, i)
                if cp then
                    local d = RailsDist3(cp, pos)
                    if d < bestD then bestT, bestI, bestType, bestD = tid, i, c.type, d end
                end
            end
        end
    end
    return bestT, bestI, bestType, bestD
end

-- Whether a car can be picked up now: true, or false and why.
-- For this player (source), or for anyone when it is left out.
function RailsCanPickUp(tid, idx, source)
    local live = GetTrain(tid)
    if not live or type(live.cars) ~= 'table' or not live.cars[idx] then return false, 'That rail car is gone.' end
    local carType = live.cars[idx].type
    local st = RailsState.trains[tid]
    if not D8Rails.ItemByCar[carType] then return false, 'That rail car cannot be picked up.' end
    local rec = RailsState.cars and RailsState.cars[live.cars[idx].id or 0]
    if rec and rec.managed then
        local label = type(rec.meta) == 'table' and rec.meta.label
        return false, label and ('This belongs to ' .. tostring(label) .. ': bring it back to its depot.') or 'This rail car is not yours to take.'
    end
    if source and RailsMayUse then
        local may, owner = RailsMayUse(source, live.cars[idx], 'pickup')
        if not may then return false, ('This %s belongs to %s.'):format((D8Rails.Cars[carType] or {}).label or 'rail car', owner) end
    end
    if (st and st.driver) or live.driver then return false, 'Someone is driving it.' end
    if RailsHasPassengers and RailsHasPassengers(tid, idx) then return false, 'Passengers are still seated inside.' end
    if RailsHasGunner and RailsHasGunner(tid, idx) then return false, 'Someone is manning the turret.' end
    if math.abs(tonumber(live.speed) or 0) > 0.3 then return false, 'Stop it first.' end
    local worn = RailsTooWorn(tid, idx)
    if worn then return false, worn end
    if rec and rec.plough then return false, 'Take the plough off first (/railplough).' end
    if #live.cars > 1 then return false, 'Uncouple it first (K at the coupling).' end
    if D8Rails.HasStorage(carType) and RailsGetCartStorageItems then
        local items = RailsGetCartStorageItems(tid, idx)
        if type(items) == 'table' and next(items) ~= nil then return false, 'Empty the ' .. D8Rails.CarLabel(carType) .. ' first.' end
    end
    return true
end

-- Takes a standing, unmanned car back into the inventory. quiet: say nothing when no car is aimed at (empty hand).
-- tid/idx: the car the player looks at (the look prompt), else the car nearest to pos.
function RailsPickUpCar(source, pos, quiet, tid, idx)
    local carType
    if tid and idx then
        local live = GetTrain(tid)
        local cp = live and GetTrainCarPosition(tid, idx)
        if not cp or RailsDist3(cp, pos) > 9.0 then tid = nil end
        carType = live and live.cars and live.cars[idx] and live.cars[idx].type
    end
    if not tid then tid, idx, carType = carNear(pos, quiet and 2.5 or 4.0) end
    if not tid then
        if not quiet then Notify(source, 'Aim at a locomotive or mine cart to pick it up.', { type = 'error' }) end
        return false
    end
    local item = D8Rails.ItemByCar[carType]
    local label = (D8Rails.Cars[carType] and D8Rails.Cars[carType].label) or 'rail car'
    local can, why = RailsCanPickUp(tid, idx, source)
    if not can then
        Notify(source, why, { type = 'error' })
        return false
    end
    if not RailsDeleteTrainInternal(tid) then
        Notify(source, 'Could not pick up the ' .. label .. '.', { type = 'error' })
        return false
    end
    GiveItem(source, item, 1)
    Notify(source, 'Picked up the ' .. label .. '.', { type = 'success', seconds = 3 })
    return true
end

RegisterNetEvent('d8-rails:pickupCar', {
    rate = 2,
    burst = 4,
    maxBytes = 128,
    args = { 'number', 'number', 'number', 'boolean?', 'integer?', 'integer?' },
}, function(x, y, z, quiet, trainId, carIndex)
    local source = source
    if not Config.EnableBuilding then return end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local pos = vector3(x, y, z)
    if RailsDist3(p.position, pos) > (Config.BuildRange or 14.0) + 2.0 then pos = p.position end
    RailsPickUpCar(source, pos, quiet == true, trainId, carIndex)
end)

RegisterCommand('railpickup', function(source)
    local p = GetPlayer(source)
    if p and p.position then RailsPickUpCar(source, p.position, false) end
end, false)

-- Cars pushed together slowly couple (Config.Physics.AutoCouple, up to AutoCoupleKmh).
AddEventHandler('trainCollided', function(trainId, other, kmh)
    local ph = Config.Physics or {}
    if ph.AutoCouple == false then return end
    if not trainId or not other or (kmh or 0) > (ph.AutoCoupleKmh or 8) then return end
    if not RailsState.trains[trainId] or not RailsState.trains[other] then return end
    local ok = CoupleCars(trainId, other)
    if ok then
        local st = RailsState.trains[trainId]
        if st and st.driver then Notify(st.driver, 'Coupled.', { type = 'success', seconds = 2 }) end
    end
end)

-- Puts a derailed train back on the rails: the one asked for (the look prompt), the player's own, or the nearest.
local function doRerail(source, wanted)
    local trainId = wanted or RailsState.driverToTrain[source]
    if not trainId then
        local p = GetPlayer(source)
        if p and p.position then
            -- its cars may lie far from the track (Config.Derailment): any of them counts
            local bestD = 8.0
            for _, tid in ipairs(GetTrains() or {}) do
                local _, _, _, _, _, _, derailed, count = D8Rails.Motion(tid)
                for i = 1, derailed and count or 0 do
                    local at = GetTrainCarPosition(tid, i)
                    local d = at and RailsDist3(p.position, at)
                    if d and d < bestD then trainId, bestD = tid, d end
                end
            end
        end
    end
    if not trainId then
        Notify(source, 'No derailed train nearby.')
        return
    end
    local live = GetTrain(trainId)
    if not live or not live.derailed then
        Notify(source, 'This train is on the track.')
        return
    end
    if RerailTrain(trainId) then
        Notify(source, 'Back on the track.', { type = 'success', seconds = 3 })
    end
end

RegisterCommand('rerail', function(source) doRerail(source) end, false)

RegisterNetEvent('d8-rails:rerail', { rate = 2, burst = 4, maxBytes = 64, args = { 'integer' } }, function(trainId)
    local source = source
    local p = GetPlayer(source)
    local live = GetTrain(trainId)
    if not p or not p.position or not live or not live.cars then return end
    for i = 1, #live.cars do
        local cp = GetTrainCarPosition(trainId, i)
        if cp and RailsDist3(cp, p.position) <= 12.0 then return doRerail(source, trainId) end
    end
    Notify(source, 'Stand next to the derailed train.', { type = 'error' })
end)

-- Admin command to spawn a train on the nearest track.
RegisterCommand('railspawn', function(source, args)
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local tp = FindTrack(p.position, 15.0)
    if not tp then
        SendChatMessage(source, 'railspawn: no track within 15 m.')
        return
    end
    local consist = {}
    local free = args[1] == 'free' -- a train for everybody
    if free then table.remove(args, 1) end
    if #args == 0 then
        consist = { 'shunter', 'minecart' }
    else
        for _, a in ipairs(args) do
            if RailsState.registeredCars[a] then
                consist[#consist + 1] = a
            end
        end
    end
    if #consist == 0 then
        SendChatMessage(source, 'railspawn: specify car types (' .. table.concat(D8Rails.CarOrder, ', ') .. ').')
        return
    end
    local tid, err, reused = RailsSpawnTrainInternal(consist, tp, {
        owner = not free and GetPlayerSteamId(source) or nil,
        persist = true,
    })
    if not tid then
        SendChatMessage(source, 'railspawn: ' .. tostring(err))
        return
    end
    if reused then
        SendChatMessage(source, ('railspawn: train #%d (%s) already stands there.'):format(tid, table.concat(consist, ' + ')))
        return
    end
    SendChatMessage(source, ('Spawned train #%d (%s).'):format(tid, table.concat(consist, ' + ')))
end, true)

-- =============================================================================
-- Train events, fuel tick and driver HUD telemetry
-- =============================================================================
AddEventHandler('trainArrived', function(trainId, markerId, name)
    local st = RailsState.trains[trainId]
    if st and st.driver then
        Notify(st.driver, 'Arrived at ' .. tostring(name))
    end
end)

AddEventHandler('trainDerailed', function(trainId, kmh)
    local st = RailsState.trains[trainId]
    if st and st.driver then
        -- (while it slides on, how to put it back comes when it lies still: server/derail.lua)
        local text = type(GetTrainWreck) == 'function' and GetTrainWreck(trainId) and 'Derailed at %d km/h!'
            or 'Derailed at %d km/h! Get out and press the use key at the train (or /rerail) to put it back on the track.'
        Notify(st.driver, text:format(math.floor(kmh or 0)))
    end
end)

AddEventHandler('trainCollided', function(trainId, other, kmh)
    local st = RailsState.trains[trainId]
    if st and st.driver and (kmh or 0) >= 5 then
        if other == -1 then
            -- Day8Core holds the train at the last bit of track (or a closed gate): it cannot run off the end. What stands on
            -- the track and does not give way holds it as well (server/obstacles.lua).
            local block = RailsObstacleAt and RailsObstacleAt(trainId)
            local text = not block and 'End of the track' or block.keep and 'What stands on the track here may not be broken'
                or 'What stands on the track is too strong to break'
            Notify(st.driver, ('%s: the train stopped (%d km/h).'):format(text, math.floor(kmh or 0)), { type = 'error' })
        else
            Notify(st.driver, ('Collision at %d km/h!'):format(math.floor(kmh or 0)))
        end
    end
end)

-- A free spot beside the car a driver sits in, or nil when blocks stand on both sides.
local function besideCab(source)
    local trainId = RailsState.driverToTrain[source]
    local live = trainId and GetTrain(trainId)
    if not live then return nil end
    if live.derailed and type(GetTrainWreck) == 'function' and GetTrainWreck(trainId) then return nil end -- their own game finds one (client/derail.lua)
    local pos, yaw = GetTrainCarPosition(trainId, driverCar(live, RailsState.trains[trainId]) or 1)
    if not pos then return nil end
    local y = pos.y - D8Rails.RailTop
    for _, side in ipairs({ 2.4, -2.4 }) do
        local x, z = D8Rails.RotateXZ(pos.x, pos.z, side, 0, yaw or 0)
        local free = true
        for up = 0, 1 do
            local b = GetBlock(math.floor(x), math.floor(y + 0.05) + up, math.floor(z))
            if not b or not D8Rails.IsNonSolidBlockName(b.name) then free = false end
        end
        if free then return { x = x, y = y, z = z } end
    end
    return nil
end

-- A driver who goes down or dies lets go: the train brakes, and a downed driver lies beside it, where a medic can
-- reach them. (Without this the train ran on, and the cab seat pulled the player back in after a respawn.)
AddEventHandler('playerDowned', function(player)
    if player and player.source then unseatDriver(player.source, besideCab(player.source), 'went down') end
end)

AddEventHandler('playerDied', function(player)
    if player and player.source then unseatDriver(player.source, nil, 'died') end
end)

AddEventHandler('playerDropped', function(player)
    if player and player.source then
        unseatDriver(player.source, nil, 'disconnected')
    end
end)

-- What the engine burns now, in units a second, and what it burns at normal speed (Config.Locomotive.TankMinutes).
-- At top speed the throttle only keeps the train rolling, so that is normal speed too, like cruise control.
function RailsFuelBurn(kmh, throttle, cruise)
    local cfg = Config.Locomotive or {}
    local minutes = tonumber(cfg.TankMinutes) or 90
    if minutes <= 0 then
        local idle, full = cfg.FuelIdlePerSec or 0.05, cfg.FuelThrottlePerSec or 0.85
        return idle + throttle * full, idle + full
    end
    local normal = (cfg.MaxFuel or 1000) / (minutes * 60)
    local load = throttle
    if throttle > 0.6 and kmh >= (cfg.MaxSpeedKmh or 80) * 0.95 then load = 0.6 end
    if cruise > 0 then load = math.max(load, kmh < cruise - 2 and 0.8 or 0.6) end
    return normal * (0.1 + 0.9 * load / 0.6), normal
end

-- Minutes the tank lasts at the pace of the last while (standing still: at normal speed).
function RailsFuelMinutes(st)
    local _, normal = RailsFuelBurn(0, 0, 0)
    return (st.fuel or 0) / math.max(st.burn or normal, normal * 0.25) / 60
end

-- Fuel consumption loop (1 Hz): only the trains whose engine runs (server/fx.lua knows which).
CreateThread(function()
    while true do
        Wait(1000)
        for trainId in pairs(RailsRunning) do
            local st = RailsState.trains[trainId]
            local kmh, throttle, brake, cruise, reverse, handbrake = D8Rails.Motion(trainId)
            if kmh and st then
                if kmh < 0 then kmh = -kmh end
                local burn, normal = RailsFuelBurn(kmh, throttle, cruise)
                -- over about half a minute, and only while it drives: the time left does not jump about
                if kmh > 2 then st.burn = (st.burn or normal) + (burn - (st.burn or normal)) / 30 end
                st.fuel = math.max(0, (st.fuel or 0) - burn)
                if st.fuel <= 0 then
                    SetTrainControl(trainId, {
                        throttle = 0,
                        brake = brake,
                        reverse = reverse,
                        handbrake = handbrake,
                        cruiseKmh = false,
                    })
                    if st.driver and not st.outOfFuelNotified then
                        st.outOfFuelNotified = true
                        Notify(st.driver, 'Locomotive ran out of fuel! Use /railrefuel with gasoline cans.')
                    end
                end
                RailsMarkDirty('trains', true)
            end
        end
    end
end)

-- What the driver's bar shows. A game that reads speed and controls from the train itself only hears of it when something
-- changed that it cannot know, and now and then again.
function tellHud(source, trainId)
    local st = RailsState.trains[trainId]
    if not st then return end
    local kmh, throttle, brake, cruise, reverse, handbrake, derailed, count = D8Rails.Motion(trainId)
    if not kmh then return end
    if st.back then reverse = not reverse end
    local fuel, most, minutes = st.fuel or 0, st.maxFuel or 1000, RailsFuelMinutes(st)
    local lights, health = st.lights == true, RailsDriverWear and RailsDriverWear(st.driverCarId)
    local slow = RailsSlowTo and RailsSlowTo(trainId) -- for what comes (server/ahead.lua)
    if RailsGameReads and RailsGameReads(source) then
        -- as the bar shows them: whole percents and minutes
        local percent = math.floor((most > 0 and fuel / most or 0) * 100 + 0.5)
        local left = math.floor(math.min(minutes, 1e6) + 0.5)
        local last, now = hudSent[source], GetGameTimer()
        if last and now - last.at < 5000 and last.train == trainId and last.percent == percent and last.left == left
            and last.empty == (fuel <= 0) and last.reverse == reverse and last.lights == lights and last.derailed == derailed
            and last.count == count and last.health == health and last.slow == slow then return end
        hudSent[source] = { at = now, train = trainId, percent = percent, left = left, empty = fuel <= 0, reverse = reverse,
            lights = lights, derailed = derailed, count = count, health = health, slow = slow }
    end
    TriggerClientEvent('d8-rails:hud', source, {
        trainId = trainId,
        speedKmh = math.abs(kmh),
        throttle = throttle,
        brake = brake,
        reverse = reverse,
        handbrake = handbrake,
        cruiseKmh = cruise,
        fuel = fuel,
        maxFuel = most,
        fuelMinutes = minutes,
        lights = lights,
        derailed = derailed,
        cars = count,
        health = health,
        slow = slow,
    })
end
RailsTellHud = tellHud

-- Driver HUD telemetry loop: once a second, and four times when a driver's game does not read speed and controls from the
-- train itself. (Getting in and the lights are told at once.)
CreateThread(function()
    while true do
        local often = false
        for source in pairs(RailsState.driverToTrain) do
            if not RailsGameReads or not RailsGameReads(source) then often = true end
        end
        Wait(often and 250 or 1000)
        for source, trainId in pairs(RailsState.driverToTrain) do tellHud(source, trainId) end
        for source in pairs(hudSent) do
            if not RailsState.driverToTrain[source] then hudSent[source] = nil end
        end
    end
end)
