-- d8-rails derailments, server side (Config.Derailment): a train that comes off its rails slides on beside them. Where
-- its cars go Day8Core works out once, for everybody (GetTrainWreck). Here is what that does to people: who sits in the
-- train gets hurt, by how fast it went and by every hard blow their own car gets, and the sliding cars hit what is in
-- their way as a moving train does (Config.Collision). While nothing slides there is nothing to do here.
-- With Enabled = false, and with a Day8Core before 0.7.257, a train that derails stands still at once, as it always did.

local function D() return Config.Derailment or {} end
local function num(v, d) return type(v) == 'number' and v or d end

local sliding = {} -- trainId -> { since, began, total, hits, at, hurt = { [source] = damage }, cars, riders, driver }
local running = false

local BESIDE = { player = 0.35, zombie = 0.35, animal = 0.5, vehicle = 1.1 } -- how far they reach from their middle (m)
local TALL = 1.7
local STEP = 1.5 -- a fast car is looked at every so many metres of its way

-- Everybody who sits in this train: source -> the number of their car.
local function inside(trainId)
    local who, st = {}, RailsState.trains[trainId]
    if st and st.driver then who[st.driver] = st.driverCar or 1 end
    for source, rec in pairs(RailsState.passengers or {}) do if rec.trainId == trainId then who[source] = rec.carIndex end end
    for source, rec in pairs(RailsState.gunners or {}) do if rec.trainId == trainId then who[source] = rec.carIndex end end
    return who
end

-- Somebody in or on the train is thrown about. kmh: how fast it went, or how hard the blow is that their car gets.
local function hurt(source, trainId, kmh, t)
    local cfg = D()
    local amount = (kmh - num(cfg.HurtFromKmh, 20)) * num(cfg.HurtPerKmh, 0.8)
    amount = math.floor(math.min(amount, num(cfg.MaxHurt, 90) - (t.hurt[source] or 0)) + 0.5)
    if amount < 1 then return end
    if type(IsPlayerHeld) == 'function' and IsPlayerHeld(source) then return end
    if type(IsPlayerSafe) == 'function' and IsPlayerSafe(source) then return end
    t.hurt[source] = (t.hurt[source] or 0) + amount
    DamagePlayer(source, math.min(10000, amount), 'bashing')
    TriggerEvent('d8-rails:derailHurt', trainId, source, amount, kmh)
end

-- How big its cars are. (Again when somebody uncouples some of them meanwhile.)
local function measure(trainId, t)
    local live = GetTrain(trainId)
    t.cars = {}
    for i, car in ipairs(live and live.cars or {}) do
        local def = RailsState.registeredCars and RailsState.registeredCars[car.type] or {}
        t.cars[i] = { long = (def.length or 8) / 2, wide = (def.width or 2.6) / 2, high = def.height or 3.4 }
    end
end

-- Where the cars are now, and where they were at the last look. Returns the middle of those that go at least this fast,
-- and how far they reach from it; nil: none does.
local function follow(trainId, t, slow)
    local x0, y0, z0, x1, y1, z1, most = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9, 0
    for i = 1, #t.cars do
        local c = t.cars[i]
        local pos, heading, _, roll, kmh = GetTrainCarPosition(trainId, i)
        c.moves = false
        if pos then
            c.px, c.py, c.pz = c.x or pos.x, c.y or pos.y, c.z or pos.z
            c.x, c.y, c.z = pos.x, pos.y, pos.z
            c.heading, c.roll, c.kmh = math.rad(heading or 0), math.rad(roll or 0), kmh or 0
            if c.kmh >= slow then
                c.moves = true
                -- a circle around it and its way: who is outside that is not looked at any closer
                local wx, wz = c.x - c.px, c.z - c.pz
                local around = c.long + c.high + math.sqrt(wx * wx + wz * wz) / 2 + 1.2
                c.mx, c.mz, c.around = (c.x + c.px) / 2, (c.z + c.pz) / 2, around * around
                x0, y0, z0 = math.min(x0, c.x, c.px), math.min(y0, c.y, c.py), math.min(z0, c.z, c.pz)
                x1, y1, z1 = math.max(x1, c.x, c.px), math.max(y1, c.y, c.py), math.max(z1, c.z, c.pz)
                most = math.max(most, c.long + c.high)
            end
        end
    end
    if x1 < x0 then return nil end
    local dx, dy, dz = x1 - x0, y1 - y0, z1 - z0
    return vector3((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), math.min(200, math.sqrt(dx * dx + dy * dy + dz * dz) / 2 + most + 2)
end

-- Does this car run into somebody at p, somewhere on its way from where it was at the last look to where it is now? Seen
-- from the front it is a box that leans over: what counts is how far that reaches to both sides, up and down.
local function meets(c, p, beside)
    local dx, dy, dz = c.x - c.px, c.y - c.py, c.z - c.pz
    local sh, ch, sr, cr = math.sin(c.heading), math.cos(c.heading), math.sin(c.roll), math.cos(c.roll)
    local across, up = c.wide * math.abs(cr), c.wide * math.abs(sr)
    local left, right = math.min(0, c.high * sr) - across - beside, math.max(0, c.high * sr) + across + beside
    local low, top = math.min(0, c.high * cr) - up - TALL, math.max(0, c.high * cr) + up
    local n = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / STEP))
    for k = 1, n do
        local s = k / n
        local rx, ry, rz = p.x - c.px - dx * s, p.y - c.py - dy * s, p.z - c.pz - dz * s
        local side = rx * ch - rz * sh
        if math.abs(rx * sh + rz * ch) <= c.long + beside and side >= left and side <= right and ry >= low and ry <= top then return true end
    end
    return false
end

-- Who stands on a car the moment it leaves the rails is thrown about like those inside, not run over by it.
local function onTop(trainId, t, kmh)
    local kinds = RailsCollisionKinds and RailsCollisionKinds() or {}
    if #kinds == 0 then return end
    local at, reach = follow(trainId, t, -1)
    for _, e in ipairs(at and GetEntitiesInArea(at, reach, kinds) or {}) do
        for i = 1, #t.cars do
            local c = t.cars[i]
            if c.x and e.pos and not t.riders[e.id] then
                local rx, ry, rz = e.pos.x - c.x, e.pos.y - c.y, e.pos.z - c.z
                local sh, ch = math.sin(c.heading), math.cos(c.heading)
                if ry > 0.4 and ry < c.high + 0.8 and math.abs(rx * sh + rz * ch) <= c.long and math.abs(rx * ch - rz * sh) <= c.wide then
                    t.riders[e.id] = true
                    local source = e.kind == 'player' and not (RailsIsSeated and RailsIsSeated(e.id)) and RailsSourceOf and RailsSourceOf(e.id)
                    if source then hurt(source, trainId, kmh, t) end
                end
            end
        end
    end
end

-- What is in the way of the cars: hit as by any train (server/collision.lua), thrown the way the car goes.
local function sweep(trainId, t)
    local kinds = D().Hits ~= false and RailsCollisionKinds and RailsCollisionKinds() or nil
    if not kinds or #kinds == 0 then return end
    local at, reach = follow(trainId, t, num((Config.Collision or {}).MinSpeedKmh, 3))
    if not at then return end
    for _, e in ipairs(GetEntitiesInArea(at, reach, kinds) or {}) do
        local p = e.pos
        local x, z = p and p.x, p and p.z
        for i = 1, x and #t.cars or 0 do
            local c = t.cars[i]
            if c.moves and (x - c.mx) * (x - c.mx) + (z - c.mz) * (z - c.mz) <= c.around and meets(c, p, BESIDE[e.kind] or 0.4) then
                if t.riders[e.id] or e.kind == 'player' and RailsIsSeated and RailsIsSeated(e.id) then break end
                local dx, dz = c.x - c.px, c.z - c.pz
                local far = math.sqrt(dx * dx + dz * dz)
                if far < 0.02 then dx, dz, far = math.sin(c.heading), math.cos(c.heading), 1 end
                dx, dz = dx / far, dz / far
                local side = (x - c.x) * dz - (z - c.z) * dx >= 0 and 1 or -1
                if RailsCollisionHit(trainId, { e = e, ahead = 0, side = side, dx = dx, dz = dz, car = i }, c.kmh) then break end
            end
        end
    end
end

-- One look at a train that slides. False: it lies still, somebody put it back on its rails, or it is gone.
local function look(trainId, t, now)
    local _, _, _, _, _, _, derailed, count = D8Rails.Motion(trainId)
    if not derailed then return false end
    if count ~= #t.cars then
        measure(trainId, t)
        local wreck = GetTrainWreck(trainId)
        if not wreck then return false end
        t.hits = wreck.hits
    end
    local seconds, hard = t.began + (now - t.since) / 1000, num(D().HurtFromKmh, 20)
    while t.hits[t.at] and t.hits[t.at].seconds <= seconds do
        local blow = t.hits[t.at]
        t.at = t.at + 1
        if blow.kmh > hard then
            for source, car in pairs(inside(trainId)) do if car == blow.car then hurt(source, trainId, blow.kmh, t) end end
        end
        if RailsDerailBlow then RailsDerailBlow(trainId, blow.car, blow.kmh, t.driver) end -- the car itself (server/damage.lua)
    end
    sweep(trainId, t)
    return seconds < t.total
end

-- One look at every train that slides (ten times a second, as long as there is one).
function RailsDerailStep(now)
    for trainId, t in pairs(sliding) do
        local ok, goes = pcall(look, trainId, t, now)
        if not ok then print('[d8-rails] derailment of train #' .. trainId .. ': ' .. tostring(goes)) end
        if not ok or not goes then
            sliding[trainId] = nil
            local _, _, _, _, _, _, derailed = D8Rails.Motion(trainId)
            if derailed then
                local left, gone = nil, false -- of its locomotive (server/damage.lua)
                if RailsWearInfo then left, gone = RailsWearInfo(trainId) end
                if t.driver and GetPlayer(t.driver) and not gone then
                    Notify(t.driver, 'The train lies still. Get out and press the use key at it (or /rerail) to put it back on the track.'
                        .. (left and (' The locomotive is at %d%%.'):format(left) or ''))
                end
                TriggerEvent('d8-rails:derailedAtRest', trainId)
            end
        end
    end
    return next(sliding) ~= nil
end

local function run()
    if running then return end
    running = true
    CreateThread(function()
        local ms = math.max(50, math.min(250, num((Config.Collision or {}).TickMs, 100)))
        local ok, more
        repeat
            Wait(ms)
            -- whatever goes wrong with one of them: the others go on, and so does the next one that leaves its rails
            ok, more = pcall(RailsDerailStep, GetGameTimer())
            if not ok then
                print('[d8-rails] derailment: ' .. tostring(more))
                more = next(sliding) ~= nil
            end
        until not more
        running = false
    end)
end

-- Staff: the train they drive, or the one with this number, leaves its rails as it goes now (to see what that looks like,
-- or for a story).
RegisterCommand('railderail', function(source, args)
    if type(DerailTrain) ~= 'function' then
        SendChatMessage(source, 'railderail: this needs Day8Core 0.7.257.')
        return
    end
    local trainId = tonumber(args[1]) or RailsState.driverToTrain[source]
    if not trainId or not GetTrain(trainId) then
        SendChatMessage(source, 'railderail: drive the train, or give its number: /railderail <train>')
    elseif not DerailTrain(trainId) then
        SendChatMessage(source, 'railderail: this train is off its rails already.')
    end
end, true)

AddEventHandler('trainDerailed', function(trainId, kmh)
    local wreck = type(GetTrainWreck) == 'function' and GetTrainWreck(trainId) or nil
    if not wreck then return end
    local st = RailsState.trains[trainId]
    local t = { since = GetGameTimer(), began = wreck.seconds, total = wreck.total, hits = wreck.hits, at = 1, hurt = {}, riders = {}, driver = st and st.driver }
    sliding[trainId] = t
    measure(trainId, t)
    run()
    for source in pairs(inside(trainId)) do
        local p = GetPlayer(source)
        if p then t.riders[p.entityId] = true end -- who is thrown out or jumps is not run over by their own train
        hurt(source, trainId, kmh or 0, t)
    end
    onTop(trainId, t, kmh or 0)
end)
