-- d8-rails effects, server side: tells every game what each train is doing (engine, lights, whether it rolls), so drivers
-- and bystanders hear and see the same, also those who come later. client/effects.lua makes the rest.
-- Throttle, speed and brakes change all the time while a train drives: they only go to the games that cannot read them
-- from the train they show (a Day8Core without GetTrain in client scripts).
--
-- A parked train is left alone until something happens to it: whatever changes a train here says so (RailsFxTouch), and
-- Day8Core tells which trains roll.

local MOVING = { moving = true }
local IN_TURN = 8 -- every so many looks one parked train is looked at too, should something have changed it without a word

local motion = GetTrainMotion or D8Rails.Motion
local sent = {} -- trainId -> { state, cars = { [car id] = true }, drive }
local awake = {} -- the trains to look at: somebody drives them, their engine runs, they roll, or something changed
local touched = {} -- of those: the ones whose cars may be others now
local parked = nil -- the parked train looked at last
local bumpAt = {} -- trainId -> GetGameTimer() of its last bump
local rolling = {} -- the trains that rolled at the last look
local reads = {} -- source -> does that game read them itself? Every game says so when it has loaded the resource
local older = false -- there is a game that does not

RailsRunning = {} -- the trains whose engine runs: id -> true

function RailsGameReads(source) return reads[source] == true end

-- The ids of the trains that roll, at most a quarter of a second ago.
function RailsRolling() return rolling end

-- Something about this train changed: its cars, its lamps, who drives it, or it is gone. The games hear of it with the
-- next look.
function RailsFxTouch(trainId)
    if trainId then awake[trainId], touched[trainId] = true, true end
end

-- The ids of the cars of a train, the numbers of those with an engine, the ids once more to look one up, and the ids of the
-- carts that stand tipped (nil: none).
local function carsOf(trainId)
    local live = GetTrain(trainId)
    if not live or not live.cars then return nil end
    local ids, engines, known, tipped, litCars = {}, {}, {}, nil, nil
    for i, car in ipairs(live.cars) do
        local id = car.id or -(trainId * 100 + i)
        ids[i], known[id] = id, true
        local def = D8Rails.CarDef(car.type)
        if car.loco or (def and def.loco) then
            engines[#engines + 1] = i
        elseif def and def.lights and #def.lights > 0 then
            litCars = litCars or {}
            litCars[#litCars + 1] = i
        end
        local rec = RailsState.cars and RailsState.cars[id]
        if rec and rec.tipped and D8Rails.IsTippable(car.type) then
            tipped = tipped or {}
            tipped[#tipped + 1] = id
        end
    end
    return ids, engines, known, tipped, litCars
end

local NONE = {}
local function same(a, b)
    a, b = a or NONE, b or NONE
    for i = 1, math.max(#a, #b) do if a[i] ~= b[i] then return false end end
    return true
end

-- Looks at one train and tells the games what is new. True: it has to be looked at again next time; nil: it is gone.
-- The engines run while someone drives the train (or a script does) and there is fuel. A derailed one stalls.
local function lookAt(trainId, st)
    local kmh, throttle, brake, cruise, _, handbrake, derailed, count = motion(trainId)
    if not kmh then return nil end
    local e = sent[trainId]
    local s = e and e.state
    local ids, engines, known, tipped, litCars
    if e and not touched[trainId] and count == #s.cars then
        ids, engines, known, tipped, litCars = s.cars, s.e, e.cars, s.k, s.lc
    else
        ids, engines, known, tipped, litCars = carsOf(trainId)
        if not ids then return nil end
        touched[trainId] = nil
    end
    if kmh < 0 then kmh = -kmh end
    local driven = st.driver ~= nil
    local run = #engines > 0 and not derailed and (st.fuel or 0) > 0 and RailsEngineShare(trainId) > 0 and (driven or throttle > 0.01 or cruise > 0)
    local rolls = not derailed and kmh > (s and s.v > 0 and 0.3 or 0.7)
    local door = driven and (st.driverCarId or st.driverCar and -(trainId * 100 + st.driverCar)) or false -- shut in the cab somebody sits in
    local news = not s or s.run ~= run or s.d ~= door or (tipped ~= s.k and not same(tipped, s.k)) or s.l ~= (st.lights == true) or (s.v > 0) ~= rolls or (ids ~= s.cars and not same(ids, s.cars))
    if news or older then
        s = {
            cars = ids,
            e = engines,
            lc = litCars,
            run = run,
            t = run and math.floor(D8Rails.EnginePower(throttle, cruise, kmh) * 10 + 0.5) or 0,
            b = math.floor(math.max(brake, handbrake and 1 or 0) * 5 + 0.5),
            v = rolls and math.max(1, math.floor(kmh / 2 + 0.5) * 2) or 0,
            l = st.lights == true,
            d = door,
            k = tipped,
        }
        local drive = ('%d|%d|%d'):format(s.t, s.b, s.v)
        sent[trainId] = { state = s, cars = known, drive = drive }
        if news then
            TriggerClientEvent('d8-rails:fx', -1, trainId, s)
        elseif drive ~= e.drive then
            for source, itself in pairs(reads) do
                if not itself then TriggerClientEvent('d8-rails:fx', source, trainId, s) end
            end
        end
    end
    RailsRunning[trainId] = run or nil
    return driven or run or rolls
end

local function forget(trainId)
    RailsRunning[trainId], touched[trainId], bumpAt[trainId] = nil, nil, nil
    if sent[trainId] then
        sent[trainId] = nil
        TriggerClientEvent('d8-rails:fx', -1, trainId, false)
    end
end

-- The same at once, for what a player just did: their own game shows it already, and hears in one answer whether it stays.
function RailsFxNow(trainId)
    local st = RailsState.trains[trainId]
    if not st then return end
    RailsFxTouch(trainId)
    if lookAt(trainId, st) == nil then forget(trainId) end
end

local pass = 0

-- Sends what changed since the last call (4 times a second).
function RailsFxTick()
    pass = pass + 1
    rolling = GetTrains(MOVING) or {}
    for i = 1, #rolling do awake[rolling[i]] = true end
    if pass % IN_TURN == 0 then
        parked = next(RailsState.trains, RailsState.trains[parked or 0] and parked or nil)
        if parked then awake[parked] = true end
    end
    for trainId in pairs(awake) do
        local st, busy = RailsState.trains[trainId], nil
        if st then busy = lookAt(trainId, st) end
        if busy == nil then forget(trainId) end
        if not busy then awake[trainId] = nil end
    end
end

CreateThread(function()
    while true do
        Wait(250)
        RailsFxTick()
    end
end)

-- A game that just loaded the resource asks how everything stands.
RegisterNetEvent('d8-rails:fxHello', { rate = 1, burst = 3, maxBytes = 64 }, function(itself)
    local source = source
    reads[source] = itself == true
    if not itself then older = true end
    local all = {}
    for trainId, e in pairs(sent) do all[#all + 1] = { id = trainId, s = e.state } end
    TriggerClientEvent('d8-rails:fxAll', source, all)
end)

AddEventHandler('playerDropped', function(player)
    if not player or not player.source then return end
    reads[player.source] = nil
    older = false
    for _, itself in pairs(reads) do if not itself then older = true end end
end)

-- shown: a game that shows what happens plays the sound itself, at the right moment; this is for one that cannot.
local function sound(name, pos, volume, shown)
    if pos then TriggerClientEvent('d8-rails:sound', -1, name, { x = pos.x, y = pos.y, z = pos.z }, volume, shown) end
end

-- Where the cars that were in the train before meet the ones that joined.
AddEventHandler('trainCoupled', function(trainId)
    local live, before = GetTrain(trainId), sent[trainId]
    if not live or not live.cars then return end
    local pos = live.front
    for i = 1, #live.cars - 1 do
        local a, b = live.cars[i].id, live.cars[i + 1].id
        if before and a and b and (before.cars[a] == true) ~= (before.cars[b] == true) then
            local p, q = GetTrainCarPosition(trainId, i), GetTrainCarPosition(trainId, i + 1)
            if p and q then pos = { x = (p.x + q.x) / 2, y = (p.y + q.y) / 2, z = (p.z + q.z) / 2 } end
            break
        end
    end
    sound('coupling', pos, 0.9)
end)

AddEventHandler('trainUncoupled', function(trainId)
    local live = GetTrain(trainId)
    sound('coupling', live and live.rear, 0.6)
end)

AddEventHandler('trainDerailed', function(trainId)
    if type(GetTrainWreck) == 'function' and GetTrainWreck(trainId) then
        -- it slides on, and stands on the map where it will come to lie: its cars are still here (client/derail.lua)
        sound('derail', GetTrainCarPosition(trainId, 1), 1, true)
        return
    end
    local live = GetTrain(trainId)
    sound('derail', live and live.front, 1)
end)

AddEventHandler('trainCollided', function(trainId, other, kmh)
    kmh = kmh or 0
    local now = GetGameTimer()
    if kmh < 2 or now - (bumpAt[trainId] or -1e9) < 1200 then return end
    local ph = Config.Physics or {}
    -- slow enough to couple: that makes its own sound
    if other ~= -1 and ph.AutoCouple ~= false and kmh <= (ph.AutoCoupleKmh or 8) then return end
    local live = GetTrain(trainId)
    if not live then return end
    bumpAt[trainId] = now
    local pos = live.reverse and live.rear or live.front
    if kmh <= 8 then sound('coupling', pos, 0.7) else sound('crash', pos, math.min(1, 0.4 + kmh / 60)) end
end)
