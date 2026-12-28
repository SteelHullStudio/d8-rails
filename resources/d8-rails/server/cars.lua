-- d8-rails: what belongs to each rail car, whatever train it is in. Trains join, split and turn round, and their cars
-- get other numbers; a car's own id (GetTrain(train).cars[i].id) stays. Who owns a car, whether it is saved, the
-- framework's data and the mine cart's storage hang on that id.

RailsState.cars = RailsState.cars or {} -- car id -> { owner, persist, managed, meta, storage, tipped, health, wreck, deadAt, plough = the player who put it on, or true: a script, type, loco }

-- The record of a car (made when it has none), or nil when the game gives its cars no ids.
function RailsCar(car)
    if not car or not car.id then return nil end
    local rec = RailsState.cars[car.id]
    if not rec then
        rec = {}
        RailsState.cars[car.id] = rec
    end
    if car.type and not rec.type then rec.type, rec.loco = car.type, car.loco == true end
    return rec
end

-- What wears of a car, in its row of the save.
function RailsWearRow(row, rec)
    row.health = rec.health and math.floor(rec.health) or nil
    row.wreck, row.deadAt, row.plough = rec.wreck, rec.deadAt, rec.plough
    return row
end

-- Every car of a train that was just spawned gets the owner, persistence and data it was spawned with; a train from the
-- save has them per car (options.carInfo).
function RailsTagCars(trainId, options)
    local live = GetTrain(trainId)
    local smap = RailsState.carStorageMap[trainId] or {}
    for i, car in ipairs(live and live.cars or {}) do
        local rec = RailsCar(car)
        if rec then
            local own = type(options.carInfo) == 'table' and type(options.carInfo[i]) == 'table' and options.carInfo[i] or options
            rec.owner, rec.meta = own.owner, own.meta
            rec.persist = options.persist ~= false
            rec.managed = own.managed == true or nil
            rec.tipped = own.tipped == true or nil
            -- a wear that came with the car (damage.lua); one that was burning when the server stopped is a wreck
            rec.health = own ~= options and tonumber(own.health) or nil
            rec.wreck = own ~= options and (own.wreck == true or rec.health ~= nil and rec.health <= 0) or nil
            local plough = own ~= options and own.plough
            rec.plough = (plough == true or type(plough) == 'string') and plough or nil
            rec.deadAt = rec.wreck and (tonumber(own.deadAt) or os.time()) or nil
            rec.storage = smap[i]
            if rec.owner and RailsOwnerName then RailsOwnerName(rec.owner) end -- known by name from now on
        end
    end
end

-- The storage of each mine cart by its present number in the train. False when the cars have no ids.
function RailsSyncStorage(trainId)
    local live = GetTrain(trainId)
    if not live or not live.cars or not live.cars[1] or not live.cars[1].id then return false end
    local map = {}
    RailsState.carStorageMap[trainId] = map
    for i, car in ipairs(live.cars) do
        local rec = RailsCar(car)
        if rec.storage then
            map[i] = rec.storage
            if RailsUpdateCartWeight then RailsUpdateCartWeight(trainId, i) end
        elseif D8Rails.HasStorage(car.type) and RailsBindCartStorage then
            rec.storage = RailsBindCartStorage(trainId, i, nil)
        end
    end
    return true
end

-- Whether a car is written to the save.
function RailsCarPersists(car, st)
    local rec = car and car.id and RailsState.cars[car.id]
    if rec and rec.persist ~= nil then return rec.persist end
    return not st or st.persist ~= false
end

-- The parts of a train that are saved: runs of cars that persist, each as a train of its own, with the place of its
-- front and rear and its share of the fuel. A depot's locomotive coupled to a player's cart: only the cart is saved.
-- And of each part the ids of its cars (false: it has none).
function RailsSavedParts(trainId, st)
    local live = GetTrain(trainId)
    if not live or not live.front or not live.cars then return {}, {} end
    local locos = 0
    for _, c in ipairs(live.cars) do if c.loco then locos = locos + 1 end end
    -- The end of car i towards the front (1) or the rear (-1) of the train, on its track: where a train that lies beside
    -- it belongs, and where the start of the server looks for track.
    local function edge(i, way)
        if way > 0 and i == 1 then return RailsVecTable(live.front) end
        if way < 0 and i == #live.cars then return live.rear and RailsVecTable(live.rear) or nil end
        local a, b = GetTrainCarPosition(trainId, i, true), GetTrainCarPosition(trainId, i - way, true)
        if not a or not b then return nil end
        local la = (RailsState.registeredCars[live.cars[i].type] or {}).length or 1
        local lb = (RailsState.registeredCars[live.cars[i - way].type] or {}).length or 1
        local k = la / (la + lb)
        return { x = a.x + (b.x - a.x) * k, y = a.y + (b.y - a.y) * k, z = a.z + (b.z - a.z) * k }
    end
    local parts, ids, i = {}, {}, 1
    while i <= #live.cars do
        if RailsCarPersists(live.cars[i], st) then
            local last = i
            while live.cars[last + 1] and RailsCarPersists(live.cars[last + 1], st) do last = last + 1 end
            local part = { consist = {}, storageIds = {}, carInfo = {}, front = edge(i, 1), rear = edge(last, -1) }
            local own, smap, cars = 0, RailsState.carStorageMap[trainId] or {}, {}
            for k = i, last do
                local c = live.cars[k]
                part.consist[#part.consist + 1] = c.flipped and { type = c.type, flipped = true } or c.type
                part.storageIds[#part.storageIds + 1] = smap[k] or false
                local mine = RailsState.cars[c.id or 0] or { owner = st.owner }
                part.carInfo[#part.carInfo + 1] = RailsWearRow({ owner = mine.owner, managed = mine.managed, meta = mine.meta, tipped = mine.tipped }, mine)
                cars[#cars + 1] = c.id or false
                if c.loco then own = own + 1 end
            end
            local whole = i == 1 and last == #live.cars
            local rec = RailsState.cars[live.cars[i].id or 0] or { owner = st.owner }
            part.fuel = whole and st.fuel or (locos > 0 and (st.fuel or 0) * own / locos or 0)
            part.maxFuel = whole and st.maxFuel or nil
            part.lights = st.lights == true
            part.handbrake = live.handbrake == true
            part.owner = rec.owner
            part.meta = rec.meta or (whole and st.meta or nil)
            if part.front then
                parts[#parts + 1] = part
                ids[#parts] = cars
            end
            i = last + 1
        else
            i = i + 1
        end
    end
    return parts, ids
end

-- { { id, index, type, loco, owner, persist, managed, meta }, ... } of a train, front to rear; nil when it is gone.
function RailsTrainCars(trainId)
    local live = GetTrain(trainId)
    if not live or not live.cars then return nil end
    local st = RailsState.trains[trainId]
    local out = {}
    for i, c in ipairs(live.cars) do
        local rec = c.id and RailsState.cars[c.id] or {}
        out[i] = { id = c.id, index = i, type = c.type, loco = c.loco == true, owner = rec.owner, persist = RailsCarPersists(c, st),
            managed = rec.managed == true, meta = rec.meta }
    end
    return out
end

local findCar
function RailsCarExists(carId) return findCar(carId) ~= nil end

function findCar(carId)
    for _, tid in ipairs(GetTrains() or {}) do
        local live = GetTrain(tid)
        for i, c in ipairs(live and live.cars or {}) do
            if c.id == carId then return tid, i, live end
        end
    end
    return nil
end

RailsFindCar = findCar -- the train a car is in, its number there and the train as it is now; nil when it is gone

-- Takes cars out of the world, wherever they are; the cars they were coupled to stay, on the handbrake.
-- True, or false and why (then some may be gone already).
function RailsRemoveCars(carIds)
    local gone = {}
    for _, id in ipairs(carIds or {}) do gone[id] = true end
    for _, id in ipairs(carIds or {}) do
        local tid, i, live = findCar(id)
        if tid then
            local first, last = i, i
            while live.cars[first - 1] and gone[live.cars[first - 1].id] do first = first - 1 end
            while live.cars[last + 1] and gone[live.cars[last + 1].id] do last = last + 1 end
            local count, target = #live.cars, tid
            local function keep(train)
                local st = RailsState.trains[train]
                if GetTrain(train) and not (st and st.driver) then SetTrainControl(train, { throttle = 0, brake = 1, handbrake = true, cruiseKmh = false }) end
            end
            if last < count then
                local rest, why = UncoupleCars(tid, last)
                if not rest then return false, why end
                keep(rest)
            end
            if first > 1 then
                local mine, why = UncoupleCars(tid, first - 1)
                if not mine then return false, why end
                keep(tid)
                target = mine
            end
            if not RailsDeleteTrainInternal(target) then return false, 'the train could not be removed' end
        end
    end
    return true
end

-- Changes who a car belongs to: { owner, persist, managed, meta } (false clears meta).
function RailsSetCarInfo(carId, info)
    if type(info) ~= 'table' or not findCar(carId) then return false end
    local rec = RailsCar({ id = carId })
    if info.owner ~= nil then rec.owner = info.owner or nil end
    if info.persist ~= nil then rec.persist = info.persist == true end
    if info.managed ~= nil then rec.managed = info.managed == true or nil end
    if info.meta ~= nil then rec.meta = info.meta or nil end
    if RailsLend then RailsLend(carId, rec, RailsState.trains[findCar(carId)]) end
    RailsMarkDirty('trains')
    return true
end
