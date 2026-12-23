-- d8-rails collisions: a moving train or cart hits what stands on the track in front of it (Config.Collision).
-- Zombies and animals are pushed aside (and damaged when Day8Core has DamageEntity), players are hurt and knocked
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

local function holdTrain(trainId, live, brake, ms)
    local now = GetGameTimer()
    local h = hold[trainId]
    if h and h.untilMs > now and h.brake >= brake then
        h.untilMs = math.max(h.untilMs, now + ms)
    else
        hold[trainId] = { untilMs = now + ms, brake = brake }
    end
    SetTrainControl(trainId, {
        throttle = 0,
        brake = math.max(brake, num(live.brake, 0)),
        reverse = live.reverse == true,
        handbrake = live.handbrake == true,
        cruiseKmh = false,
    })
end

-- 7DTD PlayerKillingMode: 0 no killing, 1 allies only, 2 strangers only, 3 everyone. Read every 30 s.
local function pvpAllowed()
    local now = GetGameTimer()
    if now - pvpCheckedMs > 30000 then
        pvpCheckedMs = now
        pvpMode = type(GetConvarInt) == 'function' and GetConvarInt('gamepref_PlayerKillingMode', 3) or 3
    end
    return pvpMode ~= 0
end

local function sourceOfEntity(entityId)
    for _, src in ipairs(GetPlayers() or {}) do
        local p = GetPlayer(src)
        if p and p.entityId == entityId then return src end
    end
    return nil
end

local function flat(a, b) -- XZ vector from a to b
    return b.x - a.x, b.z - a.z
end

-- The leading end of a moving train, the way it travels (unit XZ vector) and its speed in km/h; nil when standing.
function RailsTrainLead(live)
    if not live or not live.front or not live.rear then return nil end
    local kmh = math.abs(num(live.speedKmh, num(live.speed, 0) * 3.6))
    if kmh < num(C().MinSpeedKmh, 3) then return nil end
    local forward = num(live.speed, 0) >= 0
    local lead = forward and live.front or live.rear
    local tail = forward and live.rear or live.front
    local dx, dz = flat(tail, lead)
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

-- What a train moving this tick will hit: entities ahead of its leading end, within the track width.
-- Returns { { e = entity, ahead, side = -1|1 }, ... } nearest first.
function RailsCollisionTargets(live, dtSeconds)
    local cfg = C()
    local lead, dx, dz, kmh = RailsTrainLead(live)
    if not lead then return {}, 0 end
    local reach = 1.2 + (kmh / 3.6) * (dtSeconds or 0.1) * 1.5
    local halfWidth = num(cfg.HalfWidth, 1.6)
    local kinds = {}
    if cfg.Zombies ~= false then kinds[#kinds + 1] = 'zombie' end
    if cfg.Animals ~= false then kinds[#kinds + 1] = 'animal' end
    if cfg.Players ~= false then kinds[#kinds + 1] = 'player' end
    if cfg.Vehicles ~= false then kinds[#kinds + 1] = 'vehicle' end
    if #kinds == 0 then return {}, kmh end
    local centre = vector3(lead.x + dx * reach / 2, lead.y, lead.z + dz * reach / 2)
    local found = GetEntitiesInArea(centre, reach / 2 + halfWidth + 0.5, kinds) or {}
    local out = {}
    for _, e in ipairs(found) do
        local p = e.pos
        if p then
            local rx, rz = p.x - lead.x, p.z - lead.z
            local ahead = rx * dx + rz * dz
            local lateral = rx * dz - rz * dx -- right of the track positive
            if ahead >= -0.8 and ahead <= reach and math.abs(lateral) <= halfWidth and math.abs((p.y or lead.y) - lead.y) <= 2.5 then
                out[#out + 1] = { e = e, ahead = ahead, side = lateral >= 0 and 1 or -1, dx = dx, dz = dz }
            end
        end
    end
    table.sort(out, function(a, b) return a.ahead < b.ahead end)
    return out, kmh
end

-- Push away from the track: mostly sideways (the side it stands on), a little forward and up.
local function push(id, t, kmh, scale)
    local k = num(C().Knockback, 1.0) * (scale or 1)
    if k <= 0 then return end
    local power = math.min(12, 1.5 + kmh / 6) * k
    local sx, sz = t.dz * t.side, -t.dx * t.side -- right-hand normal times side
    ApplyForceToEntity(id, (sx + t.dx * 0.5) * power, math.min(4, 1 + kmh / 20) * k, (sz + t.dz * 0.5) * power)
end

-- One hit. Returns how the train should react: 'stop' (vehicle), 'slow', or nil (not hit after all).
function RailsCollisionHit(trainId, live, t, kmh)
    local cfg = C()
    local e = t.e
    local now = GetGameTimer()
    if hitAt[e.id] and now - hitAt[e.id] < num(cfg.HitCooldownMs, 1500) then return nil end
    local st = RailsState.trains[trainId]
    local damage = math.min(num(cfg.MaxDamage, 1000), math.floor(kmh * num(cfg.DamagePerKmh, 4) + 0.5))

    if e.kind == 'player' then
        local src = sourceOfEntity(e.id)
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
        TriggerEvent('d8-rails:trainHit', trainId, 'player', src, kmh, hurt and amount or 0)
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
        TriggerEvent('d8-rails:trainHit', trainId, 'vehicle', e.id, kmh, amount)
        return cfg.StopOnVehicle == false and 'slow' or 'stop'
    end

    -- zombie or animal
    hitAt[e.id] = now
    local dealt = 0
    if type(DamageEntity) == 'function' and damage >= 1 then
        -- Day8Core with DamageEntity: hurt (or kill) it the game's way
        local ok = pcall(DamageEntity, e.id, damage, { type = 'bashing' })
        if ok then dealt = damage end
    end
    push(e.id, t, kmh, 1.0)
    TriggerEvent('d8-rails:trainHit', trainId, e.kind, e.id, kmh, dealt)
    return 'slow'
end

-- One pass over every moving train.
function RailsCollisionTick(dtSeconds)
    local cfg = C()
    if cfg.Enabled == false then return end
    for _, tid in ipairs(GetTrains({ moving = true }) or {}) do
        local live = GetTrain(tid)
        if live and not live.derailed then
            local targets, kmh = RailsCollisionTargets(live, dtSeconds)
            local reaction = nil
            for _, t in ipairs(targets) do
                local r = RailsCollisionHit(tid, live, t, kmh)
                if r == 'stop' then reaction = 'stop' elseif r == 'slow' and reaction == nil then reaction = 'slow' end
            end
            if reaction == 'stop' then
                holdTrain(tid, live, 1.0, num(cfg.VehicleStopMs, 2500))
            elseif reaction == 'slow' then
                holdTrain(tid, live, num(cfg.SlowOnHit, 0.6), num(cfg.HitBrakeMs, 400))
            end
        end
    end
    -- forget old hits
    local now = GetGameTimer()
    for id, t in pairs(hitAt) do
        if now - t > 10000 then hitAt[id] = nil end
    end
end

CreateThread(function()
    while true do
        local ms = math.max(50, math.min(500, num(C().TickMs, 100)))
        Wait(ms)
        RailsCollisionTick(ms / 1000)
    end
end)
