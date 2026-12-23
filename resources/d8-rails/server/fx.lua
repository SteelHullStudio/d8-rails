-- d8-rails effects, server side: tells every game what each train is doing (engine, throttle, speed, brakes, lights),
-- so drivers and bystanders hear and see the same, also those who come later. client/effects.lua makes the rest.
-- Throttle, speed and brakes change all the time while a train drives: they only go to the games that cannot read them
-- from the train they show (a Day8Core without GetTrain in client scripts).

local sent = {} -- trainId -> { sig, drive, state, cars = { [car id] = true } }
local bumpAt = {} -- trainId -> GetGameTimer() of its last bump
local reads = {} -- source -> does that game read them itself? Every game says so when it has loaded the resource

function RailsGameReads(source) return reads[source] == true end

-- The engines of a train run while someone drives it (or a script does) and there is fuel. A derailed one stalls.
function RailsEngineRuns(live, st)
    if not live or not st or live.derailed or (st.fuel or 0) <= 0 then return false end
    local loco = false
    for _, car in ipairs(live.cars or {}) do
        if car.loco or car.type == 'shunter' then loco = true break end
    end
    if not loco then return false end
    return st.driver ~= nil or (live.throttle or 0) > 0.01 or (tonumber(live.cruiseKmh or 0) or 0) > 0
end

local function stateOf(trainId, st)
    local live = GetTrain(trainId)
    if not live or not live.cars then return nil end
    local ids = {}
    for i, car in ipairs(live.cars) do ids[i] = car.id or -(trainId * 100 + i) end
    local run = RailsEngineRuns(live, st)
    local kmh = math.abs(live.speedKmh or 0)
    local power = D8Rails.EnginePower(live)
    local moving = kmh > 0.7 and not live.derailed
    return {
        cars = ids,
        run = run,
        t = run and math.floor(power * 10 + 0.5) or 0,
        b = math.floor(math.max(live.brake or 0, live.handbrake and 1 or 0) * 5 + 0.5),
        v = moving and math.max(1, math.floor(kmh / 2 + 0.5) * 2) or 0,
        l = st.lights == true,
    }
end

local function remember(trainId, s)
    local cars = {}
    for _, id in ipairs(s.cars) do cars[id] = true end
    sent[trainId] = { state = s, cars = cars, drive = ('%d|%d|%d'):format(s.t, s.b, s.v),
        sig = table.concat(s.cars, ',') .. ('|%s|%s'):format(tostring(s.run), tostring(s.l)) }
end

-- Sends what changed since the last call (4 times a second).
function RailsFxTick()
    for trainId, st in pairs(RailsState.trains) do
        local s = stateOf(trainId, st)
        if s then
            local before = sent[trainId] or {}
            remember(trainId, s)
            if sent[trainId].sig ~= before.sig then
                TriggerClientEvent('d8-rails:fx', -1, trainId, s)
            elseif sent[trainId].drive ~= before.drive then
                for source, itself in pairs(reads) do
                    if not itself then TriggerClientEvent('d8-rails:fx', source, trainId, s) end
                end
            end
        end
    end
    for trainId in pairs(sent) do
        if not RailsState.trains[trainId] or not GetTrain(trainId) then
            sent[trainId], bumpAt[trainId] = nil, nil
            TriggerClientEvent('d8-rails:fx', -1, trainId, false)
        end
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
    local all = {}
    for trainId, e in pairs(sent) do all[#all + 1] = { id = trainId, s = e.state } end
    TriggerClientEvent('d8-rails:fxAll', source, all)
end)

AddEventHandler('playerDropped', function(player)
    if player and player.source then reads[player.source] = nil end
end)

local function sound(name, pos, volume)
    if pos then TriggerClientEvent('d8-rails:sound', -1, name, { x = pos.x, y = pos.y, z = pos.z }, volume) end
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
    local live = GetTrain(trainId)
    sound('derail', live and live.front, 1)
end)

AddEventHandler('trainCollided', function(trainId, other, kmh)
    kmh = kmh or 0
    local live = GetTrain(trainId)
    local now = GetGameTimer()
    if kmh < 2 or not live or now - (bumpAt[trainId] or -1e9) < 1200 then return end
    local ph = Config.Physics or {}
    -- slow enough to couple: that makes its own sound
    if other ~= -1 and ph.AutoCouple ~= false and kmh <= (ph.AutoCoupleKmh or 8) then return end
    bumpAt[trainId] = now
    local pos = live.reverse and live.rear or live.front
    if kmh <= 8 then sound('coupling', pos, 0.7) else sound('crash', pos, math.min(1, 0.4 + kmh / 60)) end
end)
