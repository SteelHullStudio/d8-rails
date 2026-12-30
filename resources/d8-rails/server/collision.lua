-- d8-rails collisions: a moving train or cart hits what stands on the track in front of it (Config.Collision).
-- Zombies and animals are run over: damaged, thrown ahead as a ragdoll and torn (Day8Core with DamageEntity; before it
-- they are only pushed aside), players are hurt and knocked
-- over (never while safe or held, and not hurt when PvP is off), vehicles are damaged and pushed and stop the train.
-- The train brakes on every hit. With Collision.Enabled = false nothing is hit.

local hitAt = {} -- entityId -> GetGameTimer() of its last hit (one hit per pass)
local hold = {} -- trainId -> { untilMs, brake }
local pvpMode, pvpCheckedMs = nil, -1e9

local function C() return Config.Collision or {} end
local function num(v, d) return type(v) == 'number' and v or d end

-- Forced braking after a hit: the driver's throttle is ignored until it runs out. Used by d8-rails:control.
function RailsCollisionHold(trainId)
    local h = hold[trainId]
    if not h then return nil end
    if GetGameTimer() >= h.untilMs then
        hold[trainId] = nil
        return nil
    end
    return h.brake
end

-- The driver's own game moves the train too (PredictTrainControl), so it has to brake as long.
function RailsTellHold(source, trainId)
    local brake = RailsCollisionHold(trainId)
    if brake then TriggerClientEvent('d8-rails:hold', source, trainId, brake, hold[trainId].untilMs - GetGameTimer()) end
end

local function holdTrain(trainId, brake, ms)
    local now = GetGameTimer()
    local h = hold[trainId]
    if h and h.untilMs > now and h.brake >= brake then
        h.untilMs = math.max(h.untilMs, now + ms)
    else
        hold[trainId] = { untilMs = now + ms, brake = brake }
    end
    local _, _, held, _, reverse, handbrake = D8Rails.Motion(trainId)
    SetTrainControl(trainId, {
        throttle = 0,
        brake = math.max(brake, held or 0),
        reverse = reverse == true,
        handbrake = handbrake == true,
        cruiseKmh = false,
    })
    local st = RailsState.trains[trainId]
    if st and st.driver then RailsTellHold(st.driver, trainId) end
end
RailsHoldTrain = holdTrain

-- 7DTD PlayerKillingMode: 0 no killing, 1 allies only, 2 strangers only, 3 everyone. Read every 30 s.
local function pvpAllowed()
    local now = GetGameTimer()
    if now - pvpCheckedMs > 30000 then
        pvpCheckedMs = now
        pvpMode = type(GetConvarInt) == 'function' and GetConvarInt('gamepref_PlayerKillingMode', 3) or 3
    end
    return pvpMode ~= 0
end

function RailsSourceOf(entityId)
    for _, src in ipairs(GetPlayers() or {}) do
        local p = GetPlayer(src)
        if p and p.entityId == entityId then return src end
    end
    return nil
end

-- The end of a train that goes first: its place, the way it goes there (a unit vector seen from above) and its speed in
-- km/h; nil when it stands, creeps or is off the rails. A Day8Core that can tell (GetTrainLead) knows the track under it.
function RailsTrainLead(trainId)
    local slow = num(C().MinSpeedKmh, 3)
    if type(GetTrainLead) == 'function' then
        local at, heading, kmh = GetTrainLead(trainId)
        if not at or kmh < slow then return nil end
        local h = math.rad(heading)
        return at, math.sin(h), math.cos(h), kmh
    end
    local live = GetTrain(trainId)
    if not live or live.derailed or not live.front or not live.rear then return nil end
    local kmh = math.abs(num(live.speedKmh, num(live.speed, 0) * 3.6))
    if kmh < slow then return nil end
    local forward = num(live.speed, 0) >= 0
    local lead, tail = forward and live.front or live.rear, forward and live.rear or live.front
    local dx, dz = lead.x - tail.x, lead.z - tail.z
    local len = math.sqrt(dx * dx + dz * dz)
    if len < 0.1 then return nil end
    dx, dz = dx / len, dz / len
    -- on a curve the line from tail to lead cuts the corner: use the track heading at the lead, turned the same way
    if type(FindTrack) == 'function' then
        local tp = FindTrack(vector3(lead.x, lead.y, lead.z), 2.0)
        if tp and type(tp.heading) == 'number' then
            local hx, hz = math.sin(math.rad(tp.heading)), math.cos(math.rad(tp.heading))
            if hx * dx + hz * dz < 0 then hx, hz = -hx, -hz end
            dx, dz = hx, hz
        end
    end
    return lead, dx, dz, kmh
end

-- What a train can hit at all, as GetEntitiesInArea wants it (Config.Collision).
local kinds, kindsFor = {}, nil
local function hittable(cfg)
    local as = (cfg.Zombies ~= false and 1 or 0) + (cfg.Animals ~= false and 2 or 0) + (cfg.Players ~= false and 4 or 0)
        + (cfg.Vehicles ~= false and 8 or 0)
    if as ~= kindsFor then
        kinds, kindsFor = {}, as
        if cfg.Zombies ~= false then kinds[#kinds + 1] = 'zombie' end
        if cfg.Animals ~= false then kinds[#kinds + 1] = 'animal' end
        if cfg.Players ~= false then kinds[#kinds + 1] = 'player' end
        if cfg.Vehicles ~= false then kinds[#kinds + 1] = 'vehicle' end
    end
    return kinds
end

-- The same for a train that slides beside its rails (server/derail.lua); empty when trains hit nothing.
local NOTHING = {}
function RailsCollisionKinds()
    local cfg = C()
    return cfg.Enabled ~= false and hittable(cfg) or NOTHING
end

-- Who stands at least so high above the rails (metres) is on a platform or a wall beside them: only what comes within the
-- width of the locomotive itself hits them.
local ABOVE, BODY = 0.5, 1.35

-- What a train moving this tick will hit: entities ahead of its leading end, within the track width.
-- Returns { { e = entity, ahead, side = -1|1 }, ... } nearest first.
function RailsCollisionTargets(trainId, dtSeconds)
    local cfg = C()
    local lead, dx, dz, kmh = RailsTrainLead(trainId)
    if not lead then return {}, 0 end
    local reach = 1.2 + (kmh / 3.6) * (dtSeconds or 0.1) * 1.5
    local halfWidth = num(cfg.HalfWidth, 1.6)
    if #hittable(cfg) == 0 then return {}, kmh end
    local centre = vector3(lead.x + dx * reach / 2, lead.y, lead.z + dz * reach / 2)
    local found = GetEntitiesInArea(centre, reach / 2 + halfWidth + 0.5, kinds) or {}
    local out = {}
    for _, e in ipairs(found) do
        local p = e.pos
        if p then
            local rx, rz = p.x - lead.x, p.z - lead.z
            local ahead = rx * dx + rz * dz
            local lateral = rx * dz - rz * dx -- right of the track positive
            local above = (p.y or lead.y) - lead.y
            local wide = above >= ABOVE and math.min(halfWidth, BODY) or halfWidth
            if ahead >= -0.8 and ahead <= reach and math.abs(lateral) <= wide and math.abs(above) <= 2.5 then
                out[#out + 1] = { e = e, ahead = ahead, side = lateral >= 0 and 1 or -1, dx = dx, dz = dz }
            end
        end
    end
    table.sort(out, function(a, b) return a.ahead < b.ahead end)
    return out, kmh
end

-- Is there nothing a train could hit for a while? Nearly always, and then there is nothing to work out. A look counts for
-- LOOK_MS: it is at the track the train comes to in that time, with room for whatever comes from aside. The people at the
-- controls of a train do not count. (A Day8Core without GetTrainLead: never clear.)
local LOOK_MS, FAST = 300, 15 -- m/s
local looked, clear = {}, {} -- trainId -> GetGameTimer() until which its look counts, and what it was

local function trackIsClear(trainId, dtSeconds)
    if type(GetTrainLead) ~= 'function' then return false end
    local now = GetGameTimer()
    if now < (looked[trainId] or 0) then return clear[trainId] end
    looked[trainId], clear[trainId] = now + LOOK_MS, true
    local cfg, kmh = C(), D8Rails.Motion(trainId)
    if kmh and kmh < 0 then kmh = -kmh end
    if not kmh or kmh < num(cfg.MinSpeedKmh, 3) or #hittable(cfg) == 0 then return true end
    local far = 1.2 + kmh / 3.6 * (dtSeconds * 1.5 + LOOK_MS / 1000)
    local centre = GetTrainLead(trainId, far / 2)
    if not centre then return true end
    for _, e in ipairs(GetEntitiesInArea(centre, far / 2 + num(cfg.HalfWidth, 1.6) + 0.5 + FAST * LOOK_MS / 1000, kinds) or {}) do
        if e.kind ~= 'player' or not (RailsIsDriver and RailsIsDriver(e.id)) then clear[trainId] = false break end
    end
    return clear[trainId]
end

-- Push away from the track: mostly sideways (the side it stands on), a little forward and up.
local function push(id, t, kmh, scale)
    local k = num(C().Knockback, 1.0) * (scale or 1)
    if k <= 0 then return end
    local power = math.min(12, 1.5 + kmh / 6) * k
    local sx, sz = t.dz * t.side, -t.dx * t.side -- right-hand normal times side
    -- low: who is not a ragdoll sails through the air standing up
    ApplyForceToEntity(id, (sx + t.dx * 0.5) * power, math.min(1.5, 0.5 + kmh / 40) * k, (sz + t.dz * 0.5) * power)
end

-- Runs over a zombie or animal: hurt the game's own way, thrown ahead and off the track as a ragdoll, and from GoreKmh up
-- it loses limbs. Returns the health it took and whether it died; nil when it was dead already.
local function runOver(t, kmh, damage, driver)
    local cfg = C()
    local speed, throw = kmh / 3.6, math.max(0, num(cfg.Knockback, 1.0))
    local falls = kmh >= num(cfg.RagdollKmh, 8)
    local velocity = nil
    if falls and throw > 0 then
        local ahead, aside = speed * num(cfg.ThrowForward, 1.1) * throw, speed * num(cfg.ThrowAside, 0.35) * throw
        local sx, sz = t.dz * t.side, -t.dx * t.side -- right-hand normal times side
        velocity = vector3(t.dx * ahead + sx * aside, math.min(6, speed * num(cfg.ThrowUp, 0.15)) * throw, t.dz * ahead + sz * aside)
    end
    local limbs, gore = 0, num(cfg.GoreKmh, 25)
    if cfg.Gore ~= false and kmh >= gore then
        -- one limb at GoreKmh, one more for every 15 km/h on top of it
        limbs = math.min(5, math.max(0, math.floor(num(cfg.GoreLimbs, 3))), 1 + math.floor((kmh - gore) / 15))
    end
    local amount = math.max(1, math.min(num(cfg.MaxDamage, 1000), math.floor(damage * num(cfg.ZombieDamageScale, 2.0) + 0.5)))
    return DamageEntity(t.e.id, amount, {
        type = 'crushing', velocity = velocity, ragdoll = falls and num(cfg.RagdollSeconds, 3) or 0,
        dismember = limbs, blood = cfg.Gore ~= false, by = driver, xp = num(cfg.KillXp, 0.5),
    })
end

-- One hit. t.car: the car that did it, when it slides beside its rails; on them it is the one that goes first (nil).
-- Returns how the train should react: 'stop' (vehicle), 'slow', or nil (not hit after all).
function RailsCollisionHit(trainId, t, kmh)
    local cfg = C()
    local e = t.e
    local now = GetGameTimer()
    if hitAt[e.id] and now - hitAt[e.id] < num(cfg.HitCooldownMs, 1500) then return nil end
    local st = RailsState.trains[trainId]
    local damage = math.min(num(cfg.MaxDamage, 1000), math.floor(kmh * num(cfg.DamagePerKmh, 4) + 0.5))

    if e.kind == 'player' then
        local src = RailsSourceOf(e.id)
        if not src then return nil end
        if st and st.driver == src then return nil end
        if RailsState.driverToTrain[src] then return nil end -- someone driving (this or another train)
        if type(IsPlayerHeld) == 'function' and IsPlayerHeld(src) then return nil end
        if type(IsPlayerSafe) == 'function' and IsPlayerSafe(src) then return nil end
        hitAt[e.id] = now
        local hurt = cfg.RespectPvP == false or pvpAllowed()
        local amount = math.floor(damage * num(cfg.PlayerDamageScale, 0.5) + 0.5)
        if hurt and amount >= 1 then DamagePlayer(src, math.min(10000, amount), 'bashing') end
        if kmh >= num(cfg.RagdollKmh, 8) then
            RagdollPlayer(src, math.min(4, 1 + kmh / 15), math.min(1500, kmh * 25 * num(cfg.Knockback, 1.0)))
        end
        push(e.id, t, kmh, 0.8)
        if st and st.driver then Notify(st.driver, ('You hit %s at %d km/h.'):format(e.name or 'someone', math.floor(kmh)), { type = 'error' }) end
        Notify(src, ('Hit by a train at %d km/h.'):format(math.floor(kmh)), { type = 'error' })
        TriggerEvent('d8-rails:trainHit', trainId, 'player', src, kmh, hurt and amount or 0, false, t.car)
        return 'slow'
    end

    if e.kind == 'vehicle' then
        hitAt[e.id] = now
        local v = type(GetVehicle) == 'function' and GetVehicle(e.id) or nil
        local amount = math.floor(damage * num(cfg.VehicleDamageScale, 2.0) + 0.5)
        if v and type(v.health) == 'number' and amount >= 1 then
            SetVehicleHealth(e.id, math.max(1, v.health - amount))
        end
        push(e.id, t, kmh, 0.6)
        if st and st.driver then Notify(st.driver, ('Collision with a vehicle at %d km/h.'):format(math.floor(kmh)), { type = 'error' }) end
        TriggerEvent('d8-rails:trainHit', trainId, 'vehicle', e.id, kmh, amount, false, t.car)
        return cfg.StopOnVehicle == false and 'slow' or 'stop'
    end

    -- zombie or animal
    if type(DamageEntity) == 'function' then
        local dealt, died = runOver(t, kmh, damage, st and st.driver)
        if not dealt then return nil end -- it was dead already: the train rolls on
        hitAt[e.id] = now
        TriggerEvent('d8-rails:trainHit', trainId, e.kind, e.id, kmh, dealt, died == true, t.car)
        return 'slow'
    end
    hitAt[e.id] = now
    push(e.id, t, kmh, 1.0)
    TriggerEvent('d8-rails:trainHit', trainId, e.kind, e.id, kmh, 0, false, t.car)
    return 'slow'
end

-- How many a train ran over lately: every one counts for one, and SlowFrom of them wear off in SlowWithinMs. A few on the
-- track are nothing to a train; those of a horde add up faster than they wear off.
local crowd = {} -- trainId -> { n, at }

-- How hard the train brakes for the ones it hit just now (0: not at all).
local function crowdBrake(tid, hits)
    local cfg = C()
    local from, now = num(cfg.SlowFrom, 12), GetGameTimer()
    if from <= 0 then return 0 end
    local c = crowd[tid]
    if not c then c = { n = 0, at = now } crowd[tid] = c end
    c.n = math.max(0, c.n - (now - c.at) * from / math.max(100, num(cfg.SlowWithinMs, 4000))) + hits
    c.at = now
    return num(cfg.SlowOnHit, 0.6) * math.max(0, math.min(1, (c.n - from + 1) / from))
end

-- One pass over every moving train. Returns how long the next one can wait (ms): nothing rolls, and it takes a train
-- longer than that to reach a speed at which it hits anything; or the track in front of every one of them is clear.
local swept = 0
function RailsCollisionTick(dtSeconds)
    local cfg = C()
    if cfg.Enabled == false then return LOOK_MS end
    local rolling, wait = RailsRolling and RailsRolling() or GetTrains({ moving = true }) or {}, LOOK_MS
    for i = 1, #rolling do
        local tid = rolling[i]
        if not trackIsClear(tid, dtSeconds) then
            wait = dtSeconds * 1000
            local targets, kmh = RailsCollisionTargets(tid, dtSeconds)
            local stop, brake, hits = false, 0, 0
            for _, t in ipairs(targets) do
                local r = RailsCollisionHit(tid, t, kmh)
                if r == 'stop' then stop = true
                elseif r == 'slow' and t.e.kind == 'vehicle' then brake = num(cfg.SlowOnHit, 0.6)
                elseif r == 'slow' then hits = hits + 1 end
            end
            if hits > 0 then brake = math.max(brake, crowdBrake(tid, hits)) end
            if stop then
                holdTrain(tid, 1.0, num(cfg.VehicleStopMs, 2500))
            elseif brake > 0 then
                holdTrain(tid, brake, num(cfg.HitBrakeMs, 400))
            end
        end
    end
    local now = GetGameTimer()
    if now - swept > 10000 then -- forget old hits, and trains that are gone
        swept = now
        for id, t in pairs(hitAt) do if now - t > 10000 then hitAt[id] = nil end end
        for tid, c in pairs(crowd) do if now - c.at > 10000 then crowd[tid] = nil end end
        for tid, t in pairs(looked) do if now > t then looked[tid], clear[tid] = nil, nil end end
    end
    return wait
end

CreateThread(function()
    if C().Enabled == false then return end
    local ms = math.max(50, math.min(500, num(C().TickMs, 100)))
    local wait = LOOK_MS
    while true do
        Wait(wait)
        wait = D8Rails.Try('what a train hits', RailsCollisionTick, ms / 1000) or LOOK_MS
    end
end)
