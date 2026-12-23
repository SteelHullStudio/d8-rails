-- d8-rails effects, client side: engine, wheels, brakes, horn, couplings, crashes, exhaust smoke, lamps and the levers
-- in the cab. Everything follows the train states of server/fx.lua and stops when the train stops, is out of range or
-- is gone. How hard a train works and how fast it goes is read from the train this game shows, where Day8Core can tell
-- (GetTrain in client scripts): then the engine answers the driver at once. Day8 allows a resource 16 sounds at once:
-- 2 engines (2 loops each), 2 trains rolling and braking, and 6 short ones.
--
-- Nothing here happens every frame: the trains are looked at four times a second (a parked one with its engine off once a
-- second), volumes that change glide twenty times a second, and Day8Core keeps a sound on its engine by itself (before it
-- could, the script had to move it along).

local SOUND = { -- volume, range in metres
    engine_idle = { 0.55, 80 }, engine_load = { 0.8, 110 }, engine_start = { 0.8, 80 }, engine_stop = { 0.7, 70 },
    rolling = { 0.7, 70 }, brakes = { 0.35, 70 }, horn = { 1, 200 }, coupling = { 1, 80 }, crash = { 1, 160 },
    derail = { 1, 160 },
}
local ENGINES, TRAINS, SHOTS = 2, 2, 6
local SMOKE_RANGE = 130
local GRACE_MS = 700 -- a car is looked for this long before its effects go (couplings renumber the cars)
local LOOK_EVERY = 0.25 -- seconds

local state = {} -- trainId -> { cars, run, t, b, v, l }
local parked = {} -- trainId -> { s, obj, again, locos }: silent and standing, the last time it was looked at
local locos = {} -- car id -> { obj, run, level, lights, t, b, smoke, seen, startAt }
local loops = {} -- stream id -> { vol, want, obj, child }
local engines = {} -- the engines heard now: { id, e, s }
local follows = nil -- Day8Core keeps a sound on an object; nil: not tried yet
local sinceLook = LOOK_EVERY
local gliding = false -- a volume or an engine is on its way to what it should be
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

-- Starts a loop on a part of an object (child nil: its middle).
local function startLoop(id, name, obj, child)
    local o = { url = 'audio/' .. name .. '.ogg', volume = 0, range = SOUND[name][2], loop = true, channel = 'ambient' }
    if follows ~= false then
        o.object, o.child = obj, child
        local ok, why = CreateAudioStream(id, o)
        if ok then follows = true return true end
        if follows or not tostring(why):find('pos', 1, true) then return false end
        follows = false -- a Day8Core that wants a place, and does not know objects yet
        o.object, o.child = nil, nil
    end
    o.pos = GetObjectChildPosition(obj, child)
    return o.pos ~= nil and CreateAudioStream(id, o)
end

-- A loop that should sound now, this loud; loops nobody asks for fade out and are freed.
local function loop(id, name, obj, child, vol)
    if cfg().Sounds == false or not obj then return end
    local l = loops[id]
    if not l then
        if vol <= 0.01 or not startLoop(id, name, obj, child) then return end
        l = { vol = 0, obj = obj, child = child }
        loops[id] = l
    end
    if l.obj ~= obj then
        l.obj, l.child = obj, child
        if follows then SetAudioStreamPosition(id, { object = obj, child = child }) end
    end
    l.want, l.asked = volume(name) * math.max(0, math.min(1, vol)), true
end

-- Lets the volumes glide; true when one of them is not there yet.
local function runLoops(dt)
    local busy = false
    for id, l in pairs(loops) do
        local want = l.asked and l.want or 0
        local step = dt * 2.5
        local vol = l.vol + math.max(-step, math.min(step, want - l.vol))
        if vol ~= l.vol then
            l.vol, busy = vol, true
            SetAudioStreamVolume(id, vol)
        end
        if not follows then
            local pos = GetObjectChildPosition(l.obj, l.child)
            if pos then SetAudioStreamPosition(id, pos) end
        end
        if vol <= 0 and want <= 0 then
            DestroyAudioStream(id)
            loops[id] = nil
        end
    end
    return busy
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

-- How hard the engine works and the brakes hold (0..1), and the speed in km/h: of the train as this game shows it, else
-- (and when it stands with its engine off) as the server last said.
local function motion(trainId, s)
    local live = (s.run or s.v > 0) and type(GetTrain) == 'function' and GetTrain(trainId) or nil
    if not live then return s.t / 10, s.b / 5, s.v end
    local kmh = math.abs(live.speedKmh or 0)
    return s.run and D8Rails.EnginePower(live) or 0, math.max(live.brake or 0, live.handbrake and 1 or 0),
        kmh > 0.7 and not live.derailed and kmh or 0
end

-- The engine works up and calms down over a second or so; true while it does.
local function work(e, s, dt)
    local want = s.run and e.t or 0
    if e.level == want then return false end
    e.level = e.level + math.max(-dt * 0.8, math.min(dt * 0.6, want - e.level))
    return true
end

local function engineLoops(id, e)
    loop('idle' .. id, 'engine_idle', e.obj, 'Snd_Engine', 1 - 0.75 * e.level)
    loop('load' .. id, 'engine_load', e.obj, 'Snd_Engine', e.level ^ 0.7)
end

-- Was this train silent and standing, and has nothing been said about it since? Once a second it is looked at all the
-- same: a model that has only just arrived has its lamps to set.
local function stillParked(trainId, s, now)
    local q = parked[trainId]
    if not q or q.s ~= s or now >= q.again or GetTrainCarObject(trainId, 1) ~= q.obj then return false end
    for _, e in ipairs(q.locos) do e.seen = now end
    return true
end

-- One train of the pass below.
local function lookAt(trainId, s, dt, now, at, near, rolling)
    local closest, closestD, first = nil, nil, nil
    local power, brake, kmh = 0, 0, 0
    local mine = {}
    for i, id in ipairs(s.cars) do
        local obj = GetTrainCarObject(trainId, i)
        if not obj and i == 1 then break end -- a train that is not here
        first = first or obj
        if i == 1 then power, brake, kmh = motion(trainId, s) end
        local pos = obj and GetObjectChildPosition(obj, 'Snd_Engine')
        -- the middle of a car without an engine only counts for the sound of the wheels
        local any = pos or (obj and kmh > 0 and GetObjectChildPosition(obj)) or nil
        if any then
            local d = dist(at, any)
            if not closestD or d < closestD then closest, closestD = obj, d end
        end
        if pos then
            local e = locos[id]
            if not e then e = { level = power } locos[id] = e end
            if e.obj ~= obj then
                -- another object (just come into range, or the cars were renumbered): it knows nothing yet
                puff(e, 'thin', false)
                puff(e, 'thick', false)
                e.obj, e.lights, e.t, e.b, e.anim = obj, nil, nil, nil, nil
            end
            e.seen, e.d = now, dist(at, pos)
            mine[#mine + 1] = e
            if e.lights ~= s.l then e.lights = s.l setLamps(obj, s.l) end
            if e.t ~= power then e.t = power SetModelAnimParam(obj, 'Throttle', power) end
            if e.b ~= brake then e.b = brake SetModelAnimParam(obj, 'Brake', brake) end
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
            if not e.heard then work(e, s, dt) end
            local smoke = cfg().Smoke ~= false and s.run and e.d < SMOKE_RANGE
            puff(e, 'thin', smoke)
            puff(e, 'thick', smoke and e.level > (e.smoke.thick and 0.4 or 0.6))
            if s.run and now - (e.startAt or -1e9) > 1700 then near[#near + 1] = { id = id, e = e, s = s } end
        end
    end
    if closest and kmh > 0 then rolling[#rolling + 1] = { id = s.cars[1], v = kmh, b = brake, obj = closest, d = closestD } end
    -- (again: not all of them in the same pass)
    parked[trainId] = first and not s.run and kmh == 0 and { s = s, obj = first, again = now + 750 + trainId * 97 % 500, locos = mine } or nil
end

-- One pass over the trains: lamps, levers, engines and smoke of every locomotive shown here.
local function look(dt, now, at)
    local near, rolling = {}, {}
    for _, l in pairs(loops) do l.asked = false end
    for trainId, s in pairs(state) do
        if not stillParked(trainId, s, now) then lookAt(trainId, s, dt, now, at, near, rolling) end
    end
    for id, e in pairs(locos) do
        if now - e.seen > GRACE_MS then forget(id, e) end
    end

    table.sort(near, function(a, b) return a.e.d < b.e.d end)
    for _, n in ipairs(engines) do n.e.heard = false end
    engines = {}
    for i = 1, math.min(#near, ENGINES) do
        local n = near[i]
        if n.e.d < SOUND.engine_load[2] then
            n.e.heard = true
            engines[#engines + 1] = n
            engineLoops(n.id, n.e)
        end
    end
    table.sort(rolling, function(a, b) return a.d < b.d end)
    for i = 1, math.min(#rolling, TRAINS) do
        local r = rolling[i]
        if r.d < SOUND.rolling[2] then
            loop('roll' .. r.id, 'rolling', r.obj, nil, 0.12 + r.v / 50)
            if r.b > 0 and r.v >= 3 then
                loop('brake' .. r.id, 'brakes', r.obj, nil, r.b * math.min(1, r.v / 15))
            end
        end
    end
end

-- dt in seconds. Returns how long to wait: a look a few times a second, with a sound that glides more often (and every
-- frame when this Day8Core cannot keep a sound on its engine).
function RailsEffectsStep(dt)
    sinceLook = sinceLook + dt
    if sinceLook >= LOOK_EVERY then
        local at = me()
        if at then look(sinceLook, GetGameTimer(), at) end
        sinceLook = 0
    end
    -- the first step after a quiet moment is a small one too: the time before it was not spent gliding
    local step = gliding and dt or math.min(dt, 0.05)
    gliding = false
    for _, n in ipairs(engines) do
        if work(n.e, n.s, step) then gliding = true engineLoops(n.id, n.e) end
    end
    if runLoops(step) then gliding = true end
    if next(loops) and not follows then return 0 end
    return gliding and 50 or math.max(50, (LOOK_EVERY - sinceLook) * 1000)
end

RegisterNetEvent('d8-rails:fx', function(trainId, s)
    state[trainId] = type(s) == 'table' and s or nil
    if not state[trainId] then lastHorn[trainId], parked[trainId] = nil, nil end
end)

RegisterNetEvent('d8-rails:fxAll', function(all)
    gotAll = true
    local fresh = {}
    for _, t in ipairs(type(all) == 'table' and all or {}) do fresh[t.id] = t.s end
    state, parked = fresh, {}
end)

RegisterNetEvent('d8-rails:sound', function(name, pos, vol) RailsPlaySound(name, pos, vol) end)

-- The lamps at once, without waiting for the next state.
function RailsSetLights(trainId, on)
    if state[trainId] then state[trainId].l, parked[trainId] = on == true, nil end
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
        TriggerServerEvent('d8-rails:fxHello', type(GetTrain) == 'function')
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
