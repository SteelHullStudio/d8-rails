-- d8-rails damage: every car has health, kept with the car itself (RailsState.cars), so it stays right when trains join and
-- split. A worn locomotive smokes and pulls less, a destroyed one burns, explodes and stays on the track as a wreck that can
-- be pushed, towed or repaired. The server decides all of it; a game only shows it (client/damage.lua) and hears one short
-- message when a car comes to another stage. Config.Damage; Enabled = false: nothing of this runs.
-- What stands on the track is server/obstacles.lua.

local max, min, floor, abs = math.max, math.min, math.floor, math.abs

local STANDARD = {
    Enabled = true, ToBlocks = true, ToTrain = true, Explode = true, FireSeconds = 15,
    MaxHealth = 5000, CarHealth = 2500, BlockDamagePerKmh = 40, TrainDamagePerKmh = 20, TrainDamageScale = 1.0, SafeKmh = 10,
    RespectClaims = true, WhenParked = false, WreckMinutes = 60, Chain = false,
}
local PLOUGH = { Force = 1.5, Damage = 0.3 }
local DERAILED = { Percent = 0.6, BlowPercent = 0.8 }
local BLAST = { Radius = 6, BlockDamage = 500, EntityDamage = 200, FuelScale = 1.0 }
local REPAIR = { Tool = true, ToolMaxPercent = 60, Item = 'resourceForgedIron', Count = 1, Percent = 5, Kit = true, AtStation = 2, PickupPercent = 90 }

--- One setting of Config.Damage, or what it is when it is not there.
function RailsDamageSet(key)
    local own = Config.Damage
    if own == false then return key ~= 'Enabled' and STANDARD[key] or false end
    if type(own) == 'table' and type(own[key]) == type(STANDARD[key]) then return own[key] end
    return STANDARD[key]
end
local C = RailsDamageSet

local function part(name, standard, key)
    local own = type(Config.Damage) == 'table' and type(Config.Damage[name]) == 'table' and Config.Damage[name] or nil
    if own and type(own[key]) == type(standard[key]) then return own[key] end
    return standard[key]
end

local function on() return C('Enabled') and C('ToTrain') end

--- Is a plough of any use here? It breaks blocks harder and spares the train: one of those two has to be on.
function RailsPloughOfUse() return C('Enabled') and (C('ToTrain') or C('ToBlocks')) end

-- ---- health ----

local function most(car)
    local kind = car.type
    local own = type(Config.Damage) == 'table' and type(Config.Damage.PerModel) == 'table' and tonumber(Config.Damage.PerModel[kind]) or nil
    if own then return max(1, own) end
    return max(1, car.loco and C('MaxHealth') or C('CarHealth'))
end

-- 0 whole, 1 grey smoke, 2 black smoke, 3 the engine is off, 4 burning, 5 a burnt-out wreck
local burning = {} -- car id -> { at, by }
local function stageOf(car, rec)
    if not rec or not rec.health and not rec.wreck then return 0 end
    if burning[car.id] then return 4 end
    if rec.wreck then return 5 end
    local share = (rec.health or most(car)) / most(car)
    return share >= 0.6 and 0 or share >= 0.3 and 1 or share >= 0.1 and 2 or 3
end

-- The car a call about a train means: the one asked for, else its first locomotive, else its first car.
local function pick(trainId, index)
    local live = GetTrain(tonumber(trainId) or -1)
    if not live or not live.cars then return nil end
    if index then return live.cars[index], index, live end
    for i, c in ipairs(live.cars) do if c.loco then return c, i, live end end
    return live.cars[1], 1, live
end

--- Health and most health of a car; nil when there is no such train.
function RailsCarHealth(trainId, index)
    local car = pick(trainId, index)
    if not car then return nil end
    local rec = car.id and RailsState.cars[car.id]
    local top = most(car)
    if rec and rec.wreck then return 0, top end
    return rec and rec.health or top, top
end

local PULLS = { [0] = 1, 0.8, 0.5, 0, 0, 0 }
-- train -> how much of its power is left, and how much its best engine has: a dead one behind a whole one gives no power, but
-- does not make that one stall or drive slower; train -> what the games were told of it
local shares, bests, told = {}, {}, {}

-- Works out how much a train still pulls, and tells the games when a car of it came to another stage.
local function weigh(trainId)
    local live = GetTrain(trainId)
    if not live or not live.cars then
        if told[trainId] then TriggerClientEvent('d8-rails:worn', -1, trainId, false) end
        shares[trainId], bests[trainId], told[trainId] = nil, nil, nil
        return 1, 1
    end
    local engines, pulls, best, cars, key = 0, 0, 0, {}, {}
    for i, car in ipairs(live.cars) do
        local stage = on() and stageOf(car, car.id and RailsState.cars[car.id]) or 0
        if car.loco then engines, pulls, best = engines + 1, pulls + PULLS[stage], max(best, PULLS[stage]) end
        local plough = car.id and RailsState.cars[car.id] and RailsState.cars[car.id].plough
        if not car.loco and stage < 4 then stage = 0 end -- a worn wagon has nothing that smokes
        if stage > 0 or plough then
            local n = #cars + 1
            cars[n] = { i, stage, car.id, plough and ((D8Rails.CarDef(car.type) or {}).length or 8) / 2 or nil }
            key[n] = i .. ':' .. stage .. ':' .. tostring(car.id) .. (plough and 'p' or '')
        end
    end
    local share = engines > 0 and pulls / engines or 1
    if engines == 0 then best = 1 end
    shares[trainId], bests[trainId] = share, best
    local what = #cars > 0 and table.concat(key, ' ') or nil
    if what ~= (told[trainId] and told[trainId].key) then
        told[trainId] = what and { key = what, cars = cars, share = share, best = best } or nil
        TriggerClientEvent('d8-rails:worn', -1, trainId, what and { cars = cars, share = share, best = best } or false)
        if RailsFxTouch then RailsFxTouch(trainId) end
    end
    return share, best
end

--- How much of its power a train still has, 0 to 1, and how much its best engine has.
function RailsEngineShare(trainId)
    if not on() then return 1, 1 end
    if shares[trainId] then return shares[trainId], bests[trainId] end
    return weigh(trainId)
end

local function again(trainId)
    if trainId and RailsPloughOfUse() then shares[trainId] = nil weigh(trainId) end
end
AddEventHandler('trainCoupled', function(trainId, joined) shares[joined], bests[joined] = nil, nil if told[joined] then told[joined] = nil TriggerClientEvent('d8-rails:worn', -1, joined, false) end again(trainId) end)
AddEventHandler('trainUncoupled', function(trainId, new) again(trainId) again(new) end)
AddEventHandler('d8-rails:trainSpawned', again)
AddEventHandler('d8-rails:trainDeleted', function(trainId) shares[trainId], bests[trainId] = nil, nil if told[trainId] then told[trainId] = nil TriggerClientEvent('d8-rails:worn', -1, trainId, false) end end)

RegisterNetEvent('d8-rails:wornHello', { rate = 1, burst = 3, maxBytes = 64 }, function()
    for trainId, t in pairs(told) do TriggerClientEvent('d8-rails:worn', source, trainId, { cars = t.cars, share = t.share, best = t.best }) end
end)

-- Another resource may stop a blow or change it: Config.DamageCheck = { resource, export }, called with the train, the number
-- of the car, the amount, the cause and who did it; false: no damage, a number: that much.
local function asked(trainId, index, amount, cause, by)
    local c = Config.DamageCheck
    if type(c) ~= 'table' or type(c.resource) ~= 'string' or type(c.export) ~= 'string' then return amount end
    if type(GetResourceState) == 'function' and GetResourceState(c.resource) ~= 'started' then return amount end
    local ok, answer = pcall(function() local e = exports[c.resource] return e[c.export](e, trainId, index, amount, cause, by) end)
    if ok and answer == false then return 0 end
    return ok and type(answer) == 'number' and max(0, answer) or amount
end

local ignite

-- What it did to the whole train: how much that still pulls, and with a dead engine its throttle is closed.
local function settle(trainId)
    again(trainId)
    local _, _, brake, _, reverse, handbrake = D8Rails.Motion(trainId)
    if brake and RailsEngineShare(trainId) <= 0 then
        SetTrainControl(trainId, { throttle = 0, brake = brake, reverse = reverse == true, handbrake = handbrake == true, cruiseKmh = false })
    end
end

--- Hurts a car. opts: { cause, by, car, quiet = the driver is not told, more = more of its cars follow at once, and then
--- settle, leave = so much of its health it keeps in any case }. Its health after it, or nil and why not.
function RailsDamageTrain(trainId, amount, opts)
    opts = type(opts) == 'table' and opts or {}
    if not on() then return nil, 'damage to trains is switched off' end
    local car, index = pick(trainId, tonumber(opts.car))
    if not car or not car.id then return nil, 'no such train' end
    amount = floor(asked(trainId, index, tonumber(amount) or 0, opts.cause, opts.by) * C('TrainDamageScale') + 0.5)
    local rec, top = RailsCar(car), most(car)
    if rec.wreck or burning[car.id] then return 0 end
    local before = rec.health or top
    local after = max(min(before, tonumber(opts.leave) or 0), before - amount)
    if after >= before then return before end
    local stage = stageOf(car, rec)
    rec.health = after
    RailsWearChanged(trainId, car.id)
    TriggerEvent('d8-rails:trainDamaged', trainId, index, before - rec.health, rec.health, top, opts.cause, opts.by)
    local st = RailsState.trains[trainId]
    if rec.health <= 0 then
        ignite(trainId, index, car, rec, opts.by)
    elseif stageOf(car, rec) > stage then
        local now = stageOf(car, rec)
        if st and st.driver and car.loco and not opts.quiet then
            Notify(st.driver, now == 3 and 'The engine gave out: repair the locomotive or have it towed.' or now == 2 and 'The locomotive is badly damaged: half its power is left.' or 'The locomotive is damaged and pulls less.', { type = 'error' })
        end
        if now == 3 then TriggerEvent('d8-rails:trainDisabled', trainId, index) end
    end
    if not opts.more then settle(trainId) end
    return rec.health
end

--- Repairs a car: amount of health, or nil for all of it; by: the player who does it. Its health after it, or nil and why not.
function RailsRepairTrain(trainId, amount, index, by)
    local car, i = pick(trainId, tonumber(index))
    if not car or not car.id then return nil, 'no such train' end
    if burning[car.id] then return nil, 'it is on fire' end
    local rec, top = RailsCar(car), most(car)
    local before = rec.wreck and 0 or rec.health or top
    local after = min(top, before + (tonumber(amount) or top))
    if after <= before then return before end
    rec.health, rec.wreck, rec.deadAt = after < top and after or nil, nil, nil
    RailsWearChanged(trainId, car.id)
    again(trainId)
    TriggerEvent('d8-rails:trainRepaired', trainId, i, after, top, by, after - before)
    return after
end

-- ---- the plough ----

--- Can a plough go on this locomotive? true, or false and why not.
function RailsPloughFits(trainId, index)
    if not RailsPloughOfUse() then return false, 'A plough is of no use here: damage by and to trains is switched off on this server.' end
    local car = pick(trainId, index)
    local rec = car and car.loco and car.id and RailsState.cars[car.id]
    if not rec then return false, 'A plough does not fit here.' end
    if rec.plough then return false, 'It has a plough already.' end
    if rec.wreck or burning[car.id] then return false, 'Repair the locomotive first.' end
    return true
end

--- How much harder a train hits with the plough at the end that goes first, and what share of the damage it still takes.
function RailsPloughShare(trainId, kmh)
    local live = GetTrain(trainId)
    local car = live and live.cars and live.cars[kmh < 0 and #live.cars or 1]
    local rec = car and car.id and RailsState.cars[car.id]
    -- its front has to go first
    if not rec or not rec.plough or (car.flipped == true) ~= (kmh < 0) then return 1, 1 end
    return part('Plough', PLOUGH, 'Force'), part('Plough', PLOUGH, 'Damage')
end

local function closeTo(source, trainId, index)
    local p = GetPlayer(source)
    local live = p and p.position and GetTrain(trainId)
    if not live or not live.cars or not live.cars[index] or math.abs(live.speed or 0) > 0.5 then return false end
    local at = GetTrainCarPosition(trainId, index)
    return at ~= nil and RailsDist3(at, p.position) <= 9
end

local function fit(source, trainId, index)
    if not closeTo(source, trainId, index) then return end
    local fits, why = RailsPloughFits(trainId, index)
    if not fits then return Notify(source, why, { type = 'error' }) end
    local car = pick(trainId, index)
    if RailsMayUse and not RailsMayUse(source, car, 'pickup') then return Notify(source, 'This locomotive belongs to somebody else.', { type = 'error' }) end
    local who = GetPlayerSteamId(source)
    TakeItem(source, D8Rails.Items.Plough, 1, function(ok)
        if not ok then return Notify(source, 'You need a Locomotive Plough.', { type = 'error' }) end
        local rec = RailsState.cars[car.id]
        if not rec or rec.plough or not RailsCarExists(car.id) then return GiveItem(source, D8Rails.Items.Plough, 1) end
        rec.plough = who or true -- it goes back to them when the locomotive is taken away (server/tow.lua)
        local now = RailsFindCar(car.id)
        RailsWearChanged(now, car.id)
        again(now)
        Notify(source, 'The plough is on.', { type = 'success', seconds = 3 })
    end)
end
RegisterNetEvent('d8-rails:plough', { rate = 2, burst = 3, maxBytes = 64, args = { 'integer', 'integer' } }, function(trainId, index) fit(source, trainId, index) end)

-- Takes the plough off the nearest locomotive that has one, or puts one on.
RegisterCommand('railplough', function(source)
    for _, wanted in ipairs({ true, false }) do
        for _, trainId in ipairs(GetTrains() or {}) do
            local live = GetTrain(trainId)
            for i, car in ipairs(live and live.cars or {}) do
                local rec = car.id and RailsState.cars[car.id]
                if car.loco and rec and (rec.plough ~= nil) == wanted and closeTo(source, trainId, i) then
                    if not wanted then return fit(source, trainId, i) end
                    if RailsMayUse and not RailsMayUse(source, car, 'pickup') then return Notify(source, 'This locomotive belongs to somebody else.', { type = 'error' }) end
                    rec.plough = nil
                    RailsWearChanged(trainId, car.id)
                    again(trainId)
                    GiveItem(source, D8Rails.Items.Plough, 1)
                    return Notify(source, 'The plough is off.', { seconds = 3 })
                end
            end
        end
    end
    Notify(source, 'Stand next to a locomotive that stands still.', { type = 'error' })
end, false)

-- ---- what hurts a train ----

-- The car that goes first at this speed, or as the train goes now.
local function leading(trainId, kmh)
    kmh = kmh or D8Rails.Motion(trainId)
    local live = GetTrain(trainId)
    return kmh and kmh < 0 and live and live.cars and #live.cars or 1
end

-- The car of a train that was hit at a place: an end of it, or one in the middle where two tracks cross.
local function carAt(trainId, live, p)
    local best, far = 1, 1e9
    for i, car in ipairs(live.cars) do
        local at = GetTrainCarPosition(trainId, i)
        local d = at and RailsDist3(at, p) - ((D8Rails.CarDef(car.type) or {}).length or 8) / 2 or 1e9
        if d < far then best, far = i, d end
    end
    return best
end

local function blow(kmh) return max(0, kmh - C('SafeKmh')) * C('TrainDamagePerKmh') end

-- own, theirs: how fast the two went just before. By now both may stand still. A Day8Core before 0.7.258 does not tell, and
-- it reports a train that waits where two tracks cross again and again.
local old = false
AddEventHandler('trainCollided', function(trainId, other, kmh, own, theirs)
    kmh = tonumber(kmh) or 0
    if not C('Enabled') or kmh <= C('SafeKmh') then return end
    -- a block takes the blow too, also when trains never wear
    local way, keep = nil, nil
    if other == -1 and RailsObstacleHit then way, keep = RailsObstacleHit(trainId, kmh) end
    -- one that nobody may break takes none, and then neither does the train: else a single block in somebody's own land claim,
    -- across the line, is a way to wreck every train that comes by
    if not on() or keep then return end
    if own == nil and not old then
        old = true
        RailsLog('WARNING: damage to trains needs Day8Core 0.7.258 or newer. On this one a train that waits where two tracks cross is hurt again and again: update it, or set Config.Damage.ToTrain = false until then.')
    end
    own = tonumber(own) or way or D8Rails.Motion(trainId) or 0
    local st = RailsState.trains[trainId]
    local by = st and st.driver
    local live = GetTrain(trainId)
    -- which end was hit: the one nearest to the other train, else the one that goes first
    local mine = leading(trainId, own)
    if other ~= -1 and live and live.front and live.rear then
        local o = GetTrain(other)
        if o and o.front and o.rear then
            local function near(p) return min(RailsDist3(p, o.front), RailsDist3(p, o.rear)) end
            mine = near(live.front) <= near(live.rear) and 1 or #live.cars
            -- one that stood still did nothing wrong
            local stood = not (RailsState.trains[other] and RailsState.trains[other].driver) and abs(tonumber(theirs) or D8Rails.Motion(other) or 0) < 1
            if C('WhenParked') or not stood then RailsDamageTrain(other, blow(kmh), { cause = 'train', by = by, car = carAt(other, o, mine == 1 and live.front or live.rear) }) end
        end
    end
    -- a plough takes its share of what stands on the track, not of a train or of the end of the track
    local _, share = 1, 1
    if way then _, share = RailsPloughShare(trainId, way) end
    RailsDamageTrain(trainId, blow(kmh) * share, { cause = way and 'block' or other ~= -1 and 'train' or 'track', by = by, car = mine })
end)

-- A train that leaves its rails: the ground it goes over takes a share of the health of every car, by how fast it went. What
-- a car meets on its way (it falls over, off a bridge, against a wall) comes on top of that, the moment it happens.
local function offTheRails(trainId, index, kmh, percent, opts)
    local car = pick(trainId, index)
    local share = max(0, (tonumber(kmh) or 0) - C('SafeKmh')) * percent / 100
    if not car or share <= 0 then return end
    opts.cause, opts.car = 'derailed', index
    RailsDamageTrain(trainId, most(car) * share, opts)
end
AddEventHandler('trainDerailed', function(trainId, kmh)
    local live = on() and GetTrain(trainId)
    local count = live and live.cars and #live.cars or 0
    local st = RailsState.trains[trainId]
    -- while it slides on, what became of it is told when it lies still (server/derail.lua)
    local slides = type(GetTrainWreck) == 'function' and GetTrainWreck(trainId) ~= nil
    for i = 1, count do
        offTheRails(trainId, i, kmh, part('Derailment', DERAILED, 'Percent'), { by = st and st.driver, quiet = slides, more = true })
    end
    if count > 0 then settle(trainId) end
end)
--- A car beside its rails gets a blow (server/derail.lua): kmh is how hard.
function RailsDerailBlow(trainId, index, kmh, by)
    if on() then offTheRails(trainId, index, kmh, part('Derailment', DERAILED, 'BlowPercent'), { by = by, quiet = true }) end
end

-- car: the one that hit, of a train that slides beside its rails; else it is the one that goes first.
AddEventHandler('d8-rails:trainHit', function(trainId, kind, _, kmh, _, _, car)
    if not on() or kind == 'player' then return end
    local way, _, _, _, _, _, derailed = D8Rails.Motion(trainId)
    local _, share = RailsPloughShare(trainId, way or 0)
    if derailed then share = 1 end
    RailsDamageTrain(trainId, (kind == 'vehicle' and blow(kmh) * 0.5 or max(0, kmh - C('SafeKmh')) * 0.5) * share, { cause = kind, car = car or leading(trainId, way) })
end)

-- A badly damaged engine stalls now and then, for some seconds.
local stalls = {}
local function strain(trainId, t)
    local st = RailsState.trains[trainId]
    local _, throttle, brake, cruise, reverse, handbrake, derailed = D8Rails.Motion(trainId)
    if t.share <= 0 then -- a script may still ask for power
        if throttle and (throttle > 0 or cruise > 0) then SetTrainControl(trainId, { throttle = 0, brake = brake, reverse = reverse == true, handbrake = handbrake == true, cruiseKmh = false }) end
    elseif t.best <= 0.5 and st and st.driver and not derailed and RailsHoldTrain then
        stalls[trainId] = (stalls[trainId] or 0) + 1
        if stalls[trainId] >= 6 + trainId % 4 then
            stalls[trainId] = 0
            RailsHoldTrain(trainId, 0, 2500)
            Notify(st.driver, 'The engine stalls.', { type = 'error', seconds = 2 })
        end
    end
end
CreateThread(function()
    while true do
        Wait(5000)
        if on() then
            for trainId, t in pairs(told) do D8Rails.Try('a worn engine', strain, trainId, t) end
        end
    end
end)

-- ---- fire, the blast and the wreck ----

local function pvp() return type(GetConvarInt) ~= 'function' or GetConvarInt('gamepref_PlayerKillingMode', 3) ~= 0 end

--- A blast at a place: { radius, blockDamage, entityDamage, by, trainId }. Blocks in land claims, protected areas and at
--- traders stay whole (Config.Damage.RespectClaims); on a server without player killing no player is hurt.
function RailsBlast(pos, o)
    local radius = max(1, min(32, tonumber(o.radius) or 6))
    TriggerClientEvent('d8-rails:blast', -1, { x = pos.x, y = pos.y, z = pos.z }, radius)
    -- the balls stand on the ground instead of in it: what the track lies on stays. The middle is hit hardest.
    if type(DamageBlocksInRadius) == 'function' and (o.blockDamage or 0) > 0 then
        local ground, amount, keep = pos.y - D8Rails.RailTop, max(1, floor(o.blockDamage / 2)), { respectProtection = C('RespectClaims') }
        local function ball(x, z, r) DamageBlocksInRadius(x, ground + r - 0.35, z, r, amount, keep) end
        ball(pos.x, pos.z, radius)
        ball(pos.x, pos.z, radius / 2)
        for i = 1, 6 do ball(pos.x + math.cos(i * math.pi / 3) * radius / 2, pos.z + math.sin(i * math.pi / 3) * radius / 2, radius / 2) end
    end
    local hurts, reach = pvp(), radius * 1.5
    for _, e in ipairs(GetEntitiesInArea(vector3(pos.x, pos.y, pos.z), reach, { 'zombie', 'animal', 'player', 'vehicle' }) or {}) do
        local p = e.pos or pos
        local dx, dz = p.x - pos.x, p.z - pos.z
        local d = math.sqrt(dx * dx + dz * dz)
        local force = 1 - 0.8 * min(1, d / reach)
        local amount = floor((o.entityDamage or 0) * force + 0.5)
        if amount >= 1 then
            if e.kind == 'zombie' or e.kind == 'animal' then
                local k = d > 0.1 and 9 * force / d or 0
                if type(DamageEntity) == 'function' then DamageEntity(e.id, amount * 2, { type = 'heat', velocity = vector3(dx * k, 4 * force, dz * k), by = o.by }) end
            elseif e.kind == 'vehicle' then
                local v = type(GetVehicle) == 'function' and GetVehicle(e.id)
                if v and type(v.health) == 'number' then SetVehicleHealth(e.id, max(1, v.health - amount * 3)) end
            elseif hurts then
                for _, src in ipairs(GetPlayers() or {}) do
                    local who = GetPlayer(src)
                    if who and who.entityId == e.id and not (type(IsPlayerSafe) == 'function' and IsPlayerSafe(src)) then
                        DamagePlayer(src, amount, 'heat')
                        RagdollPlayer(src, 1 + 2 * force, 600 * force)
                    end
                end
            end
        end
    end
end

local function blowUp(carId, b)
    burning[carId] = nil
    local trainId, index, live = RailsFindCar(carId)
    if not trainId then return end
    local car, st = live.cars[index], RailsState.trains[trainId]
    local rec, pos = RailsCar(car), GetTrainCarPosition(trainId, index)
    rec.health, rec.wreck, rec.deadAt = 0, true, os.time()
    -- the tank: the locomotives share it
    local locos = 0
    for _, c in ipairs(live.cars) do if c.loco then locos = locos + 1 end end
    local fuel = 0
    if car.loco and st and (st.fuel or 0) > 0 then
        fuel = min(1, st.fuel / max(1, st.maxFuel or 1000))
        st.fuel = st.fuel * (locos - 1) / locos
    end
    RailsMarkDirty('trains')
    if RailsUnseatDriver and st and st.driver and (locos <= 1 or st.driverCarId == carId) then RailsUnseatDriver(st.driver, nil, 'the locomotive exploded') end
    if pos and C('Explode') and fuel > 0.01 then
        local size = 0.5 + 0.5 * min(2, fuel * part('Explosion', BLAST, 'FuelScale'))
        RailsBlast(pos, { radius = part('Explosion', BLAST, 'Radius') * size, blockDamage = part('Explosion', BLAST, 'BlockDamage') * size, entityDamage = part('Explosion', BLAST, 'EntityDamage') * size, by = b.by })
        -- what stands next to it is hurt; unless Chain, nothing else goes up in flames from it
        for _, i in ipairs({ index - 1, index + 1 }) do
            local other = live.cars[i]
            if other and other.id then
                RailsDamageTrain(trainId, part('Explosion', BLAST, 'BlockDamage') * size, { cause = 'explosion', by = b.by, car = i, leave = not C('Chain') and 1 or nil })
            end
        end
    end
    again(trainId)
    TriggerEvent('d8-rails:trainDestroyed', trainId, index, b.by)
end

function ignite(trainId, index, car, rec, by)
    local pos = GetTrainCarPosition(trainId, index)
    if not C('Explode') or not car.loco then -- it only stops
        rec.health, rec.wreck, rec.deadAt = 0, true, os.time()
        TriggerEvent('d8-rails:trainDestroyed', trainId, index, by)
        return
    end
    local seconds = max(0, C('FireSeconds'))
    burning[car.id] = { at = GetGameTimer() + seconds * 1000, by = by }
    for _, src in ipairs(GetPlayers() or {}) do
        local p = GetPlayer(src)
        if p and p.position and pos and RailsDist3(p.position, pos) < 30 then Notify(src, ('The locomotive is on fire: get away from it! It explodes in %d seconds.'):format(floor(seconds)), { type = 'error', seconds = 6 }) end
    end
    CreateThread(function()
        while burning[car.id] and GetGameTimer() < burning[car.id].at do Wait(250) end
        if burning[car.id] then blowUp(car.id, burning[car.id]) end
    end)
end

-- ---- a wreck that stands in the way ----

-- After a while a wreck is put beside the track, so no line stays closed for ever: the locomotive waits there for both repair
-- kits, a wagon is gone once nothing is in it any more. Those beside the track are kept over a restart, each by itself.
local BURNT = 'd8rails:burnt:'          -- .. id of the wreck -> { pos, yaw, owner, car, plough }
local BESIDE, STEP, STEPS = 4.6, 20, 30 -- metres from the middle of the rails; a look every STEP metres, so often both ways along them
local FAR, RING = 300, 20               -- no room there: open ground no further away than this; metres from one ring of looks to the next
local DRIVEN = { 'asphalt', 'gravel', 'concrete' } -- in the name of the ground: that is a road
local aside = {}                        -- id -> what is saved of it
local said = {}                         -- car id -> what the console was told of it

local function keepAside(id)
    if not Config.EnablePersistence then return end
    if aside[id] then SetResourceKvp(BURNT .. id, aside[id]) else DeleteResourceKvp(BURNT .. id) end
end

local function sayOnce(carId, text)
    if said[carId] ~= text then said[carId] = text RailsLog(text) end
end

--- How high somebody stands at this place, by the map: that is there where nothing is loaded too. It has the height of the
--- highest block of ground, so one stands a metre above it, and it wants whole numbers: it cuts off what is behind the point.
function RailsStandHeight(x, z)
    local height = tonumber((GetTerrainHeight(floor(x), floor(z))))
    return height and height + 1
end

-- Would a locomotive here stand on the road of a level crossing, or in its arms? Those roads are models, so no block tells of
-- them. Along the track it takes half the road and half a locomotive, and more where the road goes over slantwise. Beside a
-- barrier of a player there is a road as well.
local function onRoad(x, z)
    local function within(p, metres) return (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z) < metres * metres end
    for _, c in ipairs(RailsWorldCrossings or {}) do
        local half = 0
        for _, b in ipairs(c.bands or {}) do half = max(half, abs(b[2]), abs(b[3])) end
        if within(c, max(half / max(0.3, c.across or 1) + 2, c.reach or 6) + 5 + abs(c.k or 0) * 7) then return true end
    end
    for _, b in pairs(RailsState.barriers or {}) do if within(b.pos, 15) then return true end end
    return false
end

-- Can a locomotive stand here, along a track whose underside is at y? How high the ground is there; nil: it is rock, a bank,
-- the air beside a bridge, a platform, another track, a road over the track, a house or the place of another wreck.
-- open: away from the track. It may be as high as it is then, such as on top of a tunnel, but no lower: there may be water.
-- And it is nobody's: no road, no land claim and no trader.
local function roomAt(x, y, z, way, open)
    local low, high, at = 1e9, -1e9, {}
    for side = open and -2 or 0, open and 2 or 0, 2 do
        for along = -3, 3, 3 do
            local px, pz = D8Rails.RotateXZ(x, z, side, along, way)
            local ground = RailsStandHeight(px, pz)
            if not ground then return nil end
            low, high = min(low, ground), max(high, ground)
            if low < y - 2 or high - low > 1 or high > y + 0.8 and not open then return nil end
            at[#at + 1] = { px, ground, pz }
        end
    end
    local here = { x = x, y = (low + high) / 2, z = z }
    if onRoad(x, z) or RailsNearStation(here) or FindTrack(vector3(x, (open and here.y or y) + D8Rails.RailTop, z), open and 8 or 2.6) then return nil end
    for _, w in pairs(RailsState.wrecks) do if w.handle and RailsDist3(w.pos, here) < 9 then return nil end end
    for _, p in ipairs(at) do
        -- the ground ends between two blocks: standing at 61.6 the block at 61 is ground as well
        local first = floor(p[2] + 0.5)
        for up = 0, 2 do
            -- nil: that part of the world is not loaded, nobody is near. Then the map has to do, but it knows no houses:
            -- away from the track that is not enough.
            local b = GetBlock(floor(p[1]), first + up, floor(p[3]))
            if b and not D8Rails.IsNonSolidBlockName(b.name) or open and not b then return nil end
        end
        local under = open and GetBlock(floor(p[1]), first - 1, floor(p[3]))
        for _, word in ipairs(under and DRIVEN or {}) do if tostring(under.name):lower():find(word, 1, true) then return nil end end
    end
    if open then
        local bx, by, bz, who = floor(x), floor(here.y + 0.5), floor(z), (GetPlayers() or {})[1]
        if GetBlockOwner(bx, by, bz) or who and CanPlayerBuildAt(who, bx, by, bz) == false then return nil end
    end
    return here.y
end

-- The nearest place beside the track, both ways along it: the place and which way the track goes there; nil: there is none.
local function placeBeside(pos, yaw)
    local function sides(p, way)
        for _, side in ipairs({ BESIDE, -BESIDE }) do
            local x, z = D8Rails.RotateXZ(p.x, p.z, side, 0, way)
            local y = roomAt(x, p.y - D8Rails.RailTop, z, way)
            if y then return { x = x, y = y, z = z }, way end
        end
    end
    local place, way = sides(pos, yaw)
    local walks = { { p = pos, way = yaw }, { p = pos, way = yaw + 180 } }
    for _ = 1, STEPS do
        for _, w in ipairs(walks) do
            if place then return place, way end
            if w.p then
                local x, z = D8Rails.RotateXZ(w.p.x, w.p.z, 0, STEP, w.way)
                local at = FindTrack(vector3(x, w.p.y, z), 8)
                w.p = at and at.position
                if at then
                    local turn = (at.heading - w.way + 180) % 360 - 180
                    w.way = abs(turn) > 90 and at.heading + 180 or at.heading
                    place, way = sides(w.p, w.way)
                end
            end
        end
    end
    return place, way
end

--- Is this car burning? Then nobody takes it anywhere.
function RailsOnFire(carId) return burning[carId] ~= nil end

--- Takes a wreck off the track: a locomotive comes to stand beside it, a wagon is gone. emptied: who asks looks after what is
--- in it. ground: a place for when there is no room beside the track (RailsWreckAway). True, and how many metres away it
--- stands when that was so; or false, why not now, and true when it is for want of room.
function RailsWreckAside(carId, emptied, ground)
    local trainId, index, live = RailsFindCar(carId)
    if not trainId then return false, 'it is gone' end
    if burning[carId] then return false, 'it is on fire' end
    local car, rec, st = live.cars[index], RailsState.cars[carId] or {}, RailsState.trains[trainId]
    -- taking a car out uncouples what is behind it: not while the train is in use
    if abs(tonumber(live.speed) or 0) > 0.1 or live.driver or st and st.driver then return false, 'the train is in use' end
    if not emptied and rec.storage and (RailsStoreHolds(rec.storage) or RailsStoreBusy(rec.storage)) then return false, 'there are goods in it' end
    local def, away
    -- one of a depot goes: that depot (another resource) sees that and has it again, so here it would be there twice
    if car.loco and not rec.managed then
        local pos, yaw = GetTrainCarPosition(trainId, index)
        if not pos then return false, 'it is gone' end
        local _, _, _, _, _, _, derailed = D8Rails.Motion(trainId)
        local rails = FindTrack(pos, 2.6)
        local place, way
        if derailed and not rails and onRoad(pos.x, pos.z) then rails = FindTrack(pos, 30) end -- not there: back to the track
        if derailed and not rails then
            -- one that left its rails stands where it lies
            local ground = RailsStandHeight(pos.x, pos.z)
            place, way = { x = pos.x, y = ground and abs(ground - pos.y) < 3 and ground or pos.y - D8Rails.RailTop, z = pos.z }, yaw
        else
            local from, heading = rails and rails.position or pos, rails and rails.heading or yaw or 0
            place, way = placeBeside(from, heading)
            if not place and ground and roomAt(ground.x, from.y - D8Rails.RailTop, ground.z, ground.way, true) then
                place, way, away = { x = ground.x, y = ground.y, z = ground.z }, ground.way, ground.far
            end
        end
        if not place then return false, 'there is no room beside the track', true end
        def = { id = 'burnt_' .. tostring(carId) .. '_' .. tostring(rec.deadAt or 0), model = 'Wreck_Loco_Rusted', pos = place, yaw = way or 0, owner = rec.owner, car = car.type, burnt = true, plough = rec.plough }
        if not RailsSpawnWreck(def) then return false, 'it could not be put there' end
        rec.plough = nil -- it stays on the wreck: nobody gets it back
    end
    local ok, why = RailsRemoveCars({ carId })
    if not ok then -- it is still in its train: then it is not beside the track as well
        if def then RailsRemoveWreck(def.id) RailsState.wrecks[def.id], rec.plough = nil, def.plough end
        return false, why
    end
    said[carId] = nil
    if def then
        aside[def.id] = { pos = def.pos, yaw = def.yaw, owner = def.owner, car = def.car, plough = def.plough }
        keepAside(def.id)
    end
    RailsSaveAll(false) -- it leaves the saved trains in the same moment
    if away then
        local where = ('at %d, %d now, %d m from its track: there was no room beside it.'):format(floor(def.pos.x), floor(def.pos.z), away)
        RailsLog('A burnt-out locomotive stands ' .. where)
        local owner = RailsIsPlayerId(def.owner) and RailsOnline(def.owner)
        if owner then Notify(owner, 'Your burnt-out locomotive stands ' .. where, { seconds = 10 }) end
    end
    return true, away
end

--- The same where there is no room along the track, as on a line that is all under ground or all at a station: on the nearest
--- open ground around it. A look every 25 m on rings around it, which takes up to 20 ms: `pause` is called after each ring.
function RailsWreckAway(carId, emptied, pause)
    local trainId, index = RailsFindCar(carId)
    if not trainId then return false, 'it is gone' end
    local pos, yaw = GetTrainCarPosition(trainId, index)
    if not pos then return false, 'it is gone' end
    local rails = FindTrack(pos, 2.6)
    local way = rails and rails.heading or yaw or 0
    for far = 15, FAR, RING do
        local n = max(8, floor(far / 4))
        for k = 1, n do
            local x, z = D8Rails.RotateXZ(pos.x, pos.z, 0, far, k * 360 / n)
            local y = roomAt(x, pos.y - D8Rails.RailTop, z, way, true)
            if y then return RailsWreckAside(carId, emptied, { x = x, y = y, z = z, way = way, far = far }) end
        end
        if pause then pause() end
    end
    sayOnce(carId, ('A burnt-out locomotive stays on the track at %d, %d: there is no room for it beside the track, nor on open ground within %d m. Staff take it away with /railtow away.'):format(floor(pos.x), floor(pos.z), FAR))
    return false, ('there is no room for it within %d m'):format(FAR), true
end

--- A wreck beside the track was repaired or taken away.
function RailsBurntDone(id)
    if aside[id] then aside[id] = nil keepAside(id) end
end

CreateThread(function()
    while not RailsState.ready do Wait(500) end
    for i, key in ipairs(Config.EnablePersistence and GetResourceKvpKeys(BURNT) or {}) do
        local id, w = key:sub(#BURNT + 1), GetResourceKvp(key)
        if type(w) == 'table' and RailsSpawnWreck({ id = id, model = 'Wreck_Loco_Rusted', pos = w.pos, yaw = w.yaw, owner = w.owner, car = w.car, burnt = true, plough = w.plough }) then aside[id] = w end
        if i % 50 == 0 then Wait(0) end
    end
    for trainId in pairs(RailsState.trains) do again(trainId) end
    while true do
        Wait(60000)
        local minutes = C('WreckMinutes')
        if on() and minutes > 0 then
            local late = {}
            for id, rec in pairs(RailsState.cars) do
                if rec.wreck and os.time() - (rec.deadAt or 0) >= minutes * 60 then late[#late + 1] = id end
            end
            for _, id in ipairs(late) do
                local ok, err, _, full = pcall(RailsWreckAside, id)
                if ok and full then ok, err = pcall(RailsWreckAway, id, false, function() Wait(0) end) end
                if not ok then sayOnce(id, 'A wreck could not be put beside the track: ' .. tostring(err)) end
                Wait(0)
            end
        end
    end
end)

-- ---- repairs ----

--- Is this place at a station, one that players built or one of the world?
function RailsNearStation(p)
    for _, st in pairs(RailsState.stations or {}) do if st.x and RailsDist3(st, p) < 35 then return true end end
    for _, st in ipairs(RailsWorldStations and RailsWorldStations() or {}) do if RailsDist3(st.position, p) < (st.length or 60) / 2 + 20 then return true end end
    return false
end

local busy = {}
-- Taking an item asks the player's game and takes a moment (at most 5 s). In that time the car can be coupled to another
-- train, repaired by somebody else, wrecked or gone: what it costs and what it gives is worked out again when the items are
-- in, for the car the player stood at, and what was no use comes back.
local function repair(source, trainId, index)
    local car = pick(trainId, index)
    local health, top = RailsCarHealth(trainId, index)
    if not car or not on() or busy[source] then return end
    if burning[car.id] then Notify(source, 'It is on fire: get away!', { type = 'error' }) return end
    if health >= top then Notify(source, 'This one is not damaged.') return end
    local carId, rec, percent = car.id, RailsCar(car), health / top * 100
    local limit, item, count = part('Repair', REPAIR, 'ToolMaxPercent'), part('Repair', REPAIR, 'Item'), floor(part('Repair', REPAIR, 'Count'))
    local engine, gear = D8Rails.Items.KitEngine, D8Rails.Items.KitRunningGear
    local wrecked = rec.wreck == true
    local noFurther = ('From %d%% on it takes a repair kit.'):format(limit)
    local function done(after, why)
        busy[source] = nil
        Notify(source, after and ('%s: %d%%.'):format(D8Rails.CarLabel(car.type), floor(after / top * 100 + 0.5)) or tostring(why), { type = after and 'success' or 'error', seconds = 3 })
    end
    local function giveBack(list, upTo)
        for k = 1, upTo do if list[k][2] > 0 then pcall(GiveItem, source, list[k][1], list[k][2]) end end
    end
    -- takes the items one after the other; what was taken comes back when one is missing
    local function take(list, i, good, missing)
        local want = list[i]
        if not want then return good() end
        if want[2] < 1 then return take(list, i + 1, good, missing) end
        local asked, err = pcall(TakeItem, source, want[1], want[2], function(ok)
            if ok then return take(list, i + 1, good, missing) end
            giveBack(list, i - 1)
            missing()
        end)
        if not asked then -- an item that does not exist (Damage.Repair.Item)
            RailsLog(('A repair asks for %s x %s: %s'):format(tostring(want[2]), tostring(want[1]), tostring(err)))
            giveBack(list, i - 1)
            done(nil, 'It cannot be repaired here: something is wrong with the settings.')
        end
    end
    -- gain: how much health it gives a car that has so much now; nil: all of it
    local function finish(list, gain) return function()
        local now, at = RailsFindCar(carId)
        local health = now and RailsCarHealth(now, at)
        local amount = gain and health and gain(health)
        local after, why
        if not health then why = 'It is gone.'
        elseif health >= top then why = 'This one is not damaged.'
        elseif (rec.wreck == true) ~= wrecked then why = wrecked and 'Somebody repaired it already.' or 'It is a wreck now: that takes both repair kits.'
        elseif amount and amount <= 0 then why = noFurther
        else after, why = RailsRepairTrain(now, amount, at, source) end
        if not after then giveBack(list, #list) end
        done(after, why)
    end end
    -- at a station there is a pit to work from
    local at = GetTrainCarPosition(trainId, index)
    local better = at and RailsNearStation(at) and max(1, part('Repair', REPAIR, 'AtStation')) or 1
    busy[source] = true
    local kits = wrecked and { { engine, 1 }, { gear, 1 } } or { { car.loco and engine or gear, 1 } }
    local function withKit()
        if not part('Repair', REPAIR, 'Kit') then return done(nil, 'It cannot be repaired any further here.') end
        take(kits, 1, finish(kits), function()
            done(nil, wrecked and 'A wreck needs a Locomotive Engine Repair Kit and a Running-Gear Repair Kit.'
                or percent < limit and ('You need %d %s, or a repair kit.'):format(count, item) or noFurther)
        end)
    end
    if wrecked or not part('Repair', REPAIR, 'Tool') or percent >= limit then return withKit() end
    local iron = { { item, count } }
    take(iron, 1, finish(iron, function(health) return min(top * part('Repair', REPAIR, 'Percent') * better / 100, top * limit / 100 - health) end), withKit)
end

RegisterNetEvent('d8-rails:repair', { rate = 3, burst = 4, maxBytes = 64, args = { 'integer', 'integer' } }, function(trainId, index)
    local source = source
    local p, live = GetPlayer(source), GetTrain(trainId)
    if not p or not p.position or not live or not live.cars or not live.cars[index] then return end
    local at = GetTrainCarPosition(trainId, index)
    if at and RailsDist3(at, p.position) <= 9 then repair(source, trainId, index) end
end)
AddEventHandler('playerDropped', function(player) if player and player.source then busy[player.source] = nil end end)

--- What the look prompt says of a car: percent, and wreck.
function RailsWearInfo(trainId, index)
    if not on() then return nil end
    local health, top = RailsCarHealth(trainId, index)
    if not health or health >= top then return nil end
    return floor(health / top * 100), health <= 0
end

--- What the driver's bar shows of the car with this id: how whole it is in percent, nil when nothing is wrong with it. From
--- its own record: GetTrain makes a table of every car of the train, and this runs every second for every driver.
function RailsDriverWear(carId)
    local rec = carId and on() and RailsState.cars[carId]
    if not rec or not rec.health and not rec.wreck then return nil end
    local top, health = most(rec), rec.wreck and 0 or rec.health
    if health >= top then return nil end
    return floor(health / top * 100)
end

--- Is this car too worn to be picked up? nil: no, else why. Once it is in a bag its wear is gone, so it has to be nearly
--- whole; where there are no kits, as whole as the tool makes it.
function RailsTooWorn(trainId, index)
    local percent, wreck = RailsWearInfo(trainId, index)
    if not percent then return nil end
    if wreck then return 'It is a wreck: repair it first.' end
    local need = min(100, part('Repair', REPAIR, 'PickupPercent'))
    if part('Repair', REPAIR, 'Tool') and not part('Repair', REPAIR, 'Kit') then need = min(need, part('Repair', REPAIR, 'ToolMaxPercent')) end
    local health, top = RailsCarHealth(trainId, index)
    if health / top * 100 >= need - 0.01 then return nil end
    return ('It is damaged (%d%%): repair it to %d%% first.'):format(percent, need)
end

exports('SetTrainPlough', function(trainId, fitted, index)
    local car = pick(trainId, tonumber(index))
    if not car or not car.loco or not car.id then return false end
    local rec = RailsCar(car)
    rec.plough = fitted == true and (rec.plough or true) or nil
    RailsWearChanged(trainId, car.id)
    again(trainId)
    return true
end)
exports('GetTrainHealth', function(trainId, car) return RailsCarHealth(trainId, tonumber(car)) end)
exports('SetTrainHealth', function(trainId, health, car)
    local now = RailsCarHealth(trainId, tonumber(car))
    health = tonumber(health)
    if not now or not health then return false end
    if health > now then return RailsRepairTrain(trainId, health - now, car) ~= nil end
    if health == now then return true end
    local c = pick(trainId, tonumber(car))
    local rec = RailsCar(c)
    if not rec then return false end
    if health <= 0 then return RailsDamageTrain(trainId, 1e9, { cause = 'script', car = car }) ~= nil end
    rec.health = health
    RailsWearChanged(trainId, c.id)
    again(trainId)
    return true
end)
exports('DamageTrain', function(trainId, amount, opts) return RailsDamageTrain(trainId, amount, opts) end)
exports('RepairTrain', function(trainId, amount, car, by) return RailsRepairTrain(trainId, amount, car, by) end)
--- Do trains have health here (Config.Damage)?
exports('IsTrainDamageOn', function() return on() end)
