-- d8-rails effects, client side: engine, wheels, brakes, horn, couplings, crashes, exhaust smoke, lamps and the levers
-- in the cab. Everything follows the train states of server/fx.lua and stops when the train stops, is out of range or
-- is gone. Day8 allows a resource 16 sounds at once: 2 engines (2 loops each), 2 trains rolling and braking, and
-- 6 short ones.

local SOUND = { -- volume, range in metres
    engine_idle = { 0.55, 80 }, engine_load = { 0.8, 110 }, engine_start = { 0.8, 80 }, engine_stop = { 0.7, 70 },
    rolling = { 0.7, 70 }, brakes = { 0.35, 70 }, horn = { 1, 200 }, coupling = { 1, 80 }, crash = { 1, 160 },
    derail = { 1, 160 },
}
local ENGINES, TRAINS, SHOTS = 2, 2, 6
local SMOKE_RANGE = 130
local GRACE_MS = 700 -- a car is looked for this long before its effects go (couplings renumber the cars)

local state = {} -- trainId -> { cars, run, t, b, v, l }
local locos = {} -- car id -> { obj, run, level, lights, t, b, smoke, seen, startAt }
local loops = {} -- stream id -> { vol, want, pos }
local shots, shotAt = 0, {}
local lastHorn = {}
local gotAll = false

local function cfg() return Config.Effects or {} end
local function volume(name) return SOUND[name][1] * math.max(0, math.min(1, tonumber(cfg().Volume) or 1)) end

local function dist(a, b)
    local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(x * x + y * y + z * z)
end

local function me() return GetEntityCoords(PlayerPedId()) end

-- A short sound at a place, once.
function RailsPlaySound(name, pos, vol)
    if cfg().Sounds == false or not SOUND[name] or not pos then return false end
    local at = me()
    if not at or dist(at, pos) > SOUND[name][2] then return false end
    shots = shots % SHOTS + 1
    CreateAudioStream('shot' .. shots, { url = 'audio/' .. name .. '.ogg', pos = { x = pos.x, y = pos.y, z = pos.z },
        volume = volume(name) * (vol or 1), range = SOUND[name][2], channel = 'ambient' })
    shotAt[shots] = GetGameTimer()
    return true
end

-- A loop that should sound now, this loud; loops nobody asks for fade out and are freed.
local function loop(id, name, pos, vol)
    if cfg().Sounds == false or not pos then return end
    local l = loops[id]
    if not l then
        if vol <= 0.01 then return end
        if not CreateAudioStream(id, { url = 'audio/' .. name .. '.ogg', pos = { x = pos.x, y = pos.y, z = pos.z },
            volume = 0, range = SOUND[name][2], loop = true, channel = 'ambient' }) then return end
        l = { vol = 0 }
        loops[id] = l
    end
    l.want, l.pos, l.asked = volume(name) * math.max(0, math.min(1, vol)), pos, true
end

local function runLoops(dt)
    for id, l in pairs(loops) do
        local want = l.asked and l.want or 0
        local step = dt * 2.5
        local vol = l.vol + math.max(-step, math.min(step, want - l.vol))
        if vol ~= l.vol then
            l.vol = vol
            SetAudioStreamVolume(id, vol)
        end
        if l.pos then SetAudioStreamPosition(id, { x = l.pos.x, y = l.pos.y, z = l.pos.z }) end
        if vol <= 0 and want <= 0 then
            DestroyAudioStream(id)
            loops[id] = nil
        end
        l.asked = false
    end
end

local function setLamps(obj, on)
    for _, child in ipairs(D8Rails.Cars.shunter.lights) do SetObjectChildVisible(obj, child, on) end
    SetObjectEmission(obj, D8Rails.Cars.shunter.lampMaterial, on and 1.0 or 0.0)
end

-- The game's own smoke at the exhaust: thin while the engine runs, a thick plume under load.
local function puff(e, kind, on)
    e.smoke = e.smoke or {}
    if not on then
        if e.smoke[kind] then DeleteObject(e.smoke[kind]) e.smoke[kind] = nil end
        return
    end
    if e.smoke[kind] then return end
    local prefab = kind == 'thin' and 'p_generator' or 'p_smokePlume'
    local pos = GetObjectChildPosition(e.obj, 'Fx_Exhaust')
    if not pos then return end
    local ok, h = pcall(CreateObject, 'game:ParticleEffects/' .. prefab .. '.prefab', pos, 0, { collision = false })
    if not ok or not h then return end
    if kind == 'thin' then SetObjectChildVisible(h, 'sparks', false) end
    AttachObjectToObject(h, e.obj, 'Fx_Exhaust')
    e.smoke[kind] = h
end

local function forget(id, e)
    puff(e, 'thin', false)
    puff(e, 'thick', false)
    locos[id] = nil
end

-- One pass over the trains: lamps, levers, engines and smoke of every locomotive shown here.
local function look(dt, now, at)
    local near, rolling = {}, {}
    for trainId, s in pairs(state) do
        local closest, closestD
        for i, id in ipairs(s.cars) do
            local obj = GetTrainCarObject(trainId, i)
            local pos = obj and GetObjectChildPosition(obj, 'Snd_Engine')
            local any = pos or (obj and GetObjectChildPosition(obj))
            if any then
                local d = dist(at, any)
                if not closestD or d < closestD then closest, closestD = any, d end
            end
            if pos then
                local e = locos[id]
                if not e then e = { level = s.t / 10 } locos[id] = e end
                if e.obj ~= obj then
                    -- another object (just come into range, or the cars were renumbered): it knows nothing yet
                    puff(e, 'thin', false)
                    puff(e, 'thick', false)
                    e.obj, e.lights, e.t, e.b, e.anim = obj, nil, nil, nil, nil
                end
                e.seen, e.pos, e.d = now, pos, dist(at, pos)
                if e.lights ~= s.l then e.lights = s.l setLamps(obj, s.l) end
                if e.t ~= s.t then e.t = s.t SetModelAnimParam(obj, 'Throttle', s.t / 10) end
                if e.b ~= s.b then e.b = s.b SetModelAnimParam(obj, 'Brake', s.b / 5) end
                if e.run ~= s.run then
                    if e.run ~= nil then
                        RailsPlaySound(s.run and 'engine_start' or 'engine_stop', pos)
                        e.startAt = s.run and now or nil
                        PlayModelAnimation(obj, s.run and 'EngineStart' or 'EngineStop', { layer = 0 })
                        e.anim = s.run
                    end
                    e.run = s.run
                end
                if e.anim ~= s.run then
                    e.anim = s.run
                    if s.run then PlayModelAnimation(obj, 'EngineRun', { layer = 0 }) else StopModelAnimation(obj, 0) end
                end
                local want = s.run and s.t / 10 or 0
                e.level = e.level + math.max(-dt * 0.8, math.min(dt * 0.6, want - e.level))
                local smoke = cfg().Smoke ~= false and s.run and e.d < SMOKE_RANGE
                puff(e, 'thin', smoke)
                puff(e, 'thick', smoke and e.level > (e.smoke.thick and 0.4 or 0.6))
                if s.run and now - (e.startAt or -1e9) > 1700 then near[#near + 1] = { id = id, e = e } end
            end
        end
        if closest and s.v > 0 then rolling[#rolling + 1] = { id = s.cars[1], s = s, pos = closest, d = closestD } end
    end
    for id, e in pairs(locos) do
        if now - e.seen > GRACE_MS then forget(id, e) end
    end

    table.sort(near, function(a, b) return a.e.d < b.e.d end)
    for i = 1, math.min(#near, ENGINES) do
        local e = near[i].e
        if e.d < SOUND.engine_load[2] then
            loop('idle' .. near[i].id, 'engine_idle', e.pos, 1 - 0.75 * e.level)
            loop('load' .. near[i].id, 'engine_load', e.pos, e.level ^ 0.7)
        end
    end
    table.sort(rolling, function(a, b) return a.d < b.d end)
    for i = 1, math.min(#rolling, TRAINS) do
        local r = rolling[i]
        if r.d < SOUND.rolling[2] then
            loop('roll' .. r.id, 'rolling', r.pos, 0.12 + r.s.v / 50)
            if r.s.b > 0 and r.s.v >= 3 then
                loop('brake' .. r.id, 'brakes', r.pos, r.s.b / 5 * math.min(1, r.s.v / 15))
            end
        end
    end
end

-- dt in seconds. Returns how long to wait: every frame with a sound to move along, otherwise a few times a second.
function RailsEffectsStep(dt)
    local at = me()
    if at then look(dt, GetGameTimer(), at) end
    runLoops(dt)
    return next(loops) and 0 or 200
end

RegisterNetEvent('d8-rails:fx', function(trainId, s)
    state[trainId] = type(s) == 'table' and s or nil
    if not state[trainId] then lastHorn[trainId] = nil end
end)

RegisterNetEvent('d8-rails:fxAll', function(all)
    gotAll = true
    local fresh = {}
    for _, t in ipairs(type(all) == 'table' and all or {}) do fresh[t.id] = t.s end
    state = fresh
end)

RegisterNetEvent('d8-rails:sound', function(name, pos, vol) RailsPlaySound(name, pos, vol) end)

-- The lamps at once, without waiting for the next state.
function RailsSetLights(trainId, on)
    if state[trainId] then state[trainId].l = on == true end
end

RegisterNetEvent('d8-rails:lights', RailsSetLights)

RegisterNetEvent('d8-rails:horn', function(trainId, carIdx)
    local obj = GetTrainCarObject(trainId, carIdx or 1)
    local now = GetGameTimer()
    if not obj or now - (lastHorn[trainId] or -1e9) < 1200 then return end
    lastHorn[trainId] = now
    SetModelAnimParam(obj, 'Horn')
    RailsPlaySound('horn', GetObjectChildPosition(obj, 'Snd_Horn'))
end)

CreateThread(function()
    while not gotAll do
        TriggerServerEvent('d8-rails:fxHello')
        Wait(3000)
    end
end)

CreateThread(function()
    local last = GetGameTimer()
    while true do
        local now = GetGameTimer()
        local wait = RailsEffectsStep(math.min(0.5, (now - last) / 1000))
        last = now
        Wait(wait)
    end
end)
