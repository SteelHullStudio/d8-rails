-- d8-rails effects, client side: engine, wheels, brakes, horn, couplings, crashes, exhaust smoke, lamps and the levers
-- in the cab. Everything follows the train states of server/fx.lua and stops when the train stops, is out of range or
-- is gone. How hard a train works and how fast it goes is read from the train this game shows, where Day8Core can tell
-- (D8Rails.Motion): then the engine answers the driver at once. Day8 allows a resource 16 sounds at once: 2 engines
-- (2 loops each), 2 trains rolling and braking, and 6 short ones.
--
-- Nothing here happens every frame. The trains whose engine runs or that roll are looked at four times a second, and
-- as long as they go on as they did that is all there is to it. The others are left alone, however many there are. Volumes
-- that change glide ten times a second, and Day8Core keeps a sound on its engine by itself (before it could, the script
-- had to move it along).

local SOUND = { -- volume, range in metres
    engine_idle = { 0.55, 80 }, engine_load = { 0.8, 110 }, engine_start = { 0.8, 80 }, engine_stop = { 0.7, 70 },
    rolling = { 0.7, 70 }, brakes = { 0.35, 70 }, horn = { 1, 200 }, coupling = { 1, 80 }, crash = { 1, 160 },
    derail = { 1, 160 }, gun_fire = { 1.0, 220 }, gun_empty = { 0.65, 30 },
    cannon_fire = { 1.0, 320 }, cannon_reload = { 0.75, 40 },
}
local ENGINES, TRAINS, SHOTS = 2, 2, 6
local SMOKE_RANGE = 130
local GRACE_MS = 700 -- a car is looked for this long before its effects go (couplings renumber the cars)
local LOOK_EVERY, GLIDE_EVERY = 0.25, 0.1 -- seconds
local START_MS = 1700 -- the engine starts, then it runs

-- trainId -> { cars, e, run, t, b, v, l, d, k }: what the server said last (e: the numbers of the cars with an engine, d: the
-- car whose cab door is shut, k: the carts that stand tipped, each also as tip<car id>), with what is expected in its place
local state = {}
local expected = {} -- trainId -> { key of its state -> { value, n } }: what this player just did, shown before the server said so
local tips, tipShown = {}, {} -- the trains with a tipped cart; car id -> the object that stands tipped
local busy = {} -- trainId -> { again, power, b, v, obj, d, cab, engines, roll, brake }: the trains that do something, and how they did it at the last look
local quiet = {} -- trainId -> the object of its first engine, false: not here. Silent, standing and all set
local version = nil -- of the cars in this game, at the last look
local engines = {} -- car id -> { obj, train, of, run, power, level, t, b, smoke, seen, again, d, startAt, sounds, heard, idle, load }
local lost = false -- an engine was not where it was: it is given up after a while
local loops, playing = {}, {} -- stream id -> { id, vol, want, obj, child }; the same in a row
local near, rolling, heard = {}, {}, {} -- the engines that run, the trains that roll, the engines that sound now
local follows = nil -- Day8Core keeps a sound on an object; nil: not tried yet
local sinceLook = LOOK_EVERY
local gliding = false -- a volume or an engine is on its way to what it should be
local sounds, loud = true, 1 -- Config.Effects, as read at the last look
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

-- How loud a loop should be from now on (0..1).
local function want(l, vol)
    vol = l.most * (vol > 1 and 1 or vol > 0 and vol or 0)
    local off = vol - l.want
    if off > 0.01 or off < -0.01 or vol == 0 then l.want = vol end -- less than that nobody hears
end

-- A loop that should sound now, this loud; loops nobody asks for fade out and are freed.
local function loop(id, name, obj, child, vol)
    if not sounds or not obj then return nil end
    local l = loops[id]
    if not l then
        if vol <= 0.01 or not startLoop(id, name, obj, child) then return nil end
        l = { id = id, vol = 0, want = 0, obj = obj, child = child }
        loops[id], playing[#playing + 1] = l, l
    elseif l.obj ~= obj then
        l.obj, l.child = obj, child
        if follows then SetAudioStreamPosition(id, { object = obj, child = child }) end
    end
    l.asked, l.most = true, SOUND[name][1] * loud
    want(l, vol)
    return l
end

-- Lets the volumes glide; true when one of them is not there yet.
local function runLoops(dt)
    local moves, step = false, dt * 1.25
    for i = #playing, 1, -1 do
        local l = playing[i]
        local vol, want = l.vol, l.want
        if vol ~= want then
            if vol < want - step then vol = vol + step elseif vol > want + step then vol = vol - step else vol = want end
            l.vol = vol
            if vol ~= want then moves = true end
            SetAudioStreamVolume(l.id, vol)
        end
        if not follows then
            local pos = GetObjectChildPosition(l.obj, l.child)
            if pos then SetAudioStreamPosition(l.id, pos) end
        end
        if vol <= 0 and want <= 0 then
            DestroyAudioStream(l.id)
            loops[l.id], l.gone = nil, true
            table.remove(playing, i)
        end
    end
    return moves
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

-- How hard the engine works and the brakes hold (0..1), and the speed in km/h: of the train as this game shows it, else
-- as the server last said.
local function motion(trainId, s)
    local kmh, throttle, brake, cruise, _, handbrake, derailed = D8Rails.Motion(trainId)
    if not kmh then return s.t / 10, s.b / 5, s.v end
    if kmh < 0 then kmh = -kmh end
    return s.run and D8Rails.EnginePower(throttle, cruise, kmh) or 0, handbrake and 1 or brake, kmh > 0.7 and not derailed and kmh or 0
end

-- The engine works up and calms down over a second or so; true while it does.
local function work(e, dt)
    local want, level = e.run and e.power or 0, e.level
    if level == want then return false end
    if level < want - dt * 0.6 then level = level + dt * 0.6 elseif level > want + dt * 0.8 then level = level - dt * 0.8 else level = want end
    e.level = level
    return true
end

local function engineLoops(e)
    e.idles = loop(e.idle, 'engine_idle', e.obj, 'Snd_Engine', 1 - 0.75 * e.level)
    e.loads = loop(e.load, 'engine_load', e.obj, 'Snd_Engine', e.level ^ 0.7)
end

-- The same while it sounds: only how loud.
local function engineVolume(e)
    local a, b = e.idles, e.loads
    if not a or not b or a.gone or b.gone then return engineLoops(e) end
    want(a, 1 - 0.75 * e.level)
    want(b, e.level ^ 0.7)
end

local function wheels(r)
    r.rolls = loop(r.roll, 'rolling', r.obj, nil, 0.12 + r.v / 50)
    r.brakes = r.b > 0 and r.v >= 3 and loop(r.brake, 'brakes', r.obj, nil, r.b * math.min(1, r.v / 15)) or nil
end

-- An engine seen for the first time, in another object (just come into range, or the cars got other numbers: that one
-- knows nothing yet), or not for a second: where it is now. False: its model is not here yet.
local function meet(id, e, obj, now, at)
    local pos = GetObjectChildPosition(obj, 'Snd_Engine')
    if not pos then return false end
    if not e then
        e = { id = id, level = 0, idle = 'idle' .. id, load = 'load' .. id }
        engines[id] = e
    end
    if e.obj ~= obj then
        puff(e, 'thin', false)
        puff(e, 'thick', false)
        e.obj, e.t, e.b, e.anim, e.shut = obj, nil, nil, nil, nil
    end
    e.d, e.again = dist(at, pos), now + 1000
    return e
end

-- One engine of a train: its levers, start and stop, smoke.
local function engine(e, s, power, brake, now)
    local obj, run = e.obj, s.run
    e.power = power
    local shut = s.d == e.id -- the driver's door; a new object has it open
    if (e.shut == true) ~= shut then
        e.shut = shut
        PlayModelAnimation(obj, shut and 'DoorL_Close' or 'DoorL_Open', { layer = 1 })
    end
    if RailsCabObject and RailsCabObject() == obj then
        e.t, e.b = nil, nil -- the driver's own hands move the levers of the cab they sit in (client/main.lua)
    else
        if e.t ~= power then e.t = power SetModelAnimParam(obj, 'Throttle', power) end
        if e.b ~= brake then e.b = brake SetModelAnimParam(obj, 'Brake', brake) end
    end
    if e.run ~= run then
        if e.run ~= nil then
            RailsPlaySound(run and 'engine_start' or 'engine_stop', GetObjectChildPosition(obj, 'Snd_Engine'))
            e.startAt = run and now or nil
            PlayModelAnimation(obj, run and 'EngineStart' or 'EngineStop', { layer = 0 })
            e.anim = run
        end
        e.run = run
    end
    if e.anim ~= run then
        e.anim = run
        if run then PlayModelAnimation(obj, 'EngineRun', { layer = 0 }) else StopModelAnimation(obj, 0) end
    end
    if not e.heard then e.level = run and power or 0 end
    local smokes = run and e.d < SMOKE_RANGE and cfg().Smoke ~= false
    puff(e, 'thin', smokes)
    puff(e, 'thick', smokes and power > (e.smoke.thick and 0.4 or 0.6))
    e.sounds = run and (not e.startAt or now - e.startAt > START_MS)
end

-- The car of a train nearest to the player: its object, how far, and its number.
local function nearestCar(trainId, s, at)
    if GetNearestTrainCar then
        local i, d, obj = GetNearestTrainCar(trainId, at)
        return obj, d, i
    end
    local best, bestD, number = nil, nil, nil
    for i = 1, #s.cars do
        local obj = GetTrainCarObject(trainId, i)
        local pos = obj and GetObjectChildPosition(obj)
        local d = pos and dist(at, pos)
        if d and (not bestD or d < bestD) then best, bestD, number = obj, d, i end
    end
    return best, bestD, number
end

-- The cars of a train as this game has them. GetTrain makes a table for every one of them, so it is asked again only when
-- a car came, went or got another number (never kept for a train beside its rails: that has none to give).
local trainCars = {} -- trainId -> { version, cars }
local function carsOf(trainId)
    local v, known = D8Rails.CarsVersion(), trainCars[trainId]
    if known and known.version == v then return known.cars end
    local t = GetTrain and GetTrain(trainId)
    trainCars[trainId] = t and t.cars and { version = v, cars = t.cars } or nil
    return t and t.cars
end

-- The object of a car, only when this game has that car at that number (rail.sync and d8-rails:fx do not come together).
local function carObject(trainId, i, id)
    local cars = carsOf(trainId)
    local c = cars and cars[i]
    if c and c.id and id and id > 0 and c.id ~= id then return nil end
    return GetTrainCarObject(trainId, i)
end

-- ---- lamps
-- With the lights of a train on, every lamp glows: that is only its material, and costs nothing. A lamp that also shines
-- on what is around it is a real light, and those are among the dearest things in a game: all that stands around one is
-- drawn again for it. So only the few that matter do: those of the cars nearest to the player (Config.Effects.LitCars), and
-- the head lamps at the two ends of the train, looking out. A car is touched only when something about its lamps changes
-- (Day8Core keeps them for a model that is not here yet), and a train with its lights off is not looked at at all.
local LAMPS = { 'Light_Head_F_Beam', 'Light_Head_R_Beam', 'Light_Cab_Beam', 'Light_Cab2_Beam', 'Light_Cupola_Beam', 'Light_Tail_Beam' } -- of a car whose kind is not known (yet)
local SHINE_RANGE = 200 -- metres: farther away the lamps of a train only glow
local LAMPS_EVERY = 500
local lamps = {} -- car id -> { obj, names, back, glow, [lamp] = shines }: which lamps it has and how they were set; back: its rear is in front
local lights = {} -- trainId -> { near, version }: the trains whose lamps burn or still have to be set; near: the car they are set around
local lampsAt = 0

local function setLamps(l, glow, front, rear, others)
    local obj, names = l.obj, l.names
    if l.glow ~= glow then
        l.glow = glow
        SetObjectEmission(obj, D8Rails.Cars.shunter.lampMaterial, glow and 1.0 or 0.0)
    end
    for i = 1, #names do
        local name, on = names[i], others
        if name == 'Light_Head_F_Beam' then on = front elseif name == 'Light_Head_R_Beam' then on = rear end
        if l[name] ~= on then
            l[name] = on
            SetObjectChildVisible(obj, name, on)
        end
    end
end

-- The numbers of the cars with lamps, from the front of the train to its end.
local function lampCars(s)
    local list = s.lamps
    if list then return list end
    list = {}
    for i = 1, #s.e do list[i] = s.e[i] end
    for i = 1, type(s.lc) == 'table' and #s.lc or 0 do list[#list + 1] = s.lc[i] end
    table.sort(list)
    s.lamps = list
    return list
end

-- Sets the lamps of a train. near: the number of the car nearest to the player, false: it is far away. True: all are set.
local function setTrainLamps(trainId, s, near)
    local list, on, count, all = lampCars(s), s.l == true, #s.cars, true
    -- close by: of the cars with lamps so many around the nearest one, list[from] to list[to]
    local from, to = 1, 0
    if on and near then
        while list[from] and list[from] < near do from = from + 1 end
        to = from - 1
        for _ = 1, math.min(#list, tonumber(cfg().LitCars) or 3) do
            local before, after = list[from - 1], list[to + 1]
            if before and (not after or near - before <= after - near) then from = from - 1 else to = to + 1 end
        end
    end
    local cars = carsOf(trainId)
    for k = 1, #list do
        local i = list[k]
        local id = s.cars[i]
        local obj, l = carObject(trainId, i, id), lamps[id]
        if obj then
            if not l or l.obj ~= obj then
                l = { obj = obj, names = LAMPS, back = false }
                lamps[id] = l
            end
            local c = cars and cars[i] -- (a train beside its rails cannot tell: as it was)
            if c then
                local def = D8Rails.CarDef(c.type)
                l.names, l.back = def and def.lights or LAMPS, c.flipped == true
            end
            local close, first, last = k >= from and k <= to, on and near and i == 1, on and near and i == count
            setLamps(l, on, close or (first and not l.back or last and l.back) == true, close or (first and l.back or last and not l.back) == true, close)
        else
            lamps[id], all = nil, false
        end
    end
    return all
end

-- The trains whose lamps burn or have to be set, twice a second (and at once when something about them changed).
local function lookAtLamps(now, at)
    lampsAt = now + LAMPS_EVERY
    for trainId, l in pairs(lights) do
        local s = state[trainId]
        local near = l.near
        if s.l then
            local _, d, i = nearestCar(trainId, s, at)
            -- (beside its rails nobody can tell: the ones that burn go on doing so)
            if i then near = d <= SHINE_RANGE and i else near = near == nil and 1 or near end
        end
        -- (a Day8Core that cannot tell that a car came or went: is the first one with lamps still the same object?)
        local cars = version
        if not GetRailCarsVersion then cars = lampCars(s)[1] and GetTrainCarObject(trainId, lampCars(s)[1]) or 0 end
        if l.version ~= cars or near ~= l.near then
            l.near, l.version = near, cars
            -- (a car that is not here yet: the cars get another version when it comes)
            if setTrainLamps(trainId, s, near) and not s.l then lights[trainId] = nil end
        end
    end
end

-- One train that does something: true when there is something new to it (once a second at least: where it is). Afterwards
-- it is left alone when it stands silent and all is set.
local function lookAt(trainId, r, now, at)
    local s = state[trainId]
    local power, brake, kmh = motion(trainId, s)
    local news = false
    if kmh > 0 then
        local obj, d = r.cab, 0 -- (in its cab the wheels are right there)
        if not obj then obj, d = nearestCar(trainId, s, at) end
        r.d = d
        if obj ~= r.obj or r.v == 0 then
            r.obj, r.v, news = obj, kmh, true
        elseif kmh > r.v + 0.4 or kmh < r.v - 0.4 then
            r.v = kmh
            if r.rolls and not r.rolls.gone and not r.brakes and brake == 0 then want(r.rolls, 0.12 + kmh / 50) else news = true end
        end
    elseif r.v > 0 then
        r.obj, r.v, news = nil, 0, true
    end
    if now < r.again and power == r.power and brake == r.b then return news end

    r.power, r.b, r.again, r.cab = power, brake, now + 1000, nil
    local first, ready = false, true
    local seat = RailsCabObject and RailsCabObject()
    for i = 1, #s.e do
        local id = s.cars[s.e[i]]
        local obj = carObject(trainId, s.e[i], id)
        local e = engines[id]
        if obj and (not e or e.obj ~= obj or now >= e.again) then e = meet(id, e, obj, now, at) end
        if i == 1 then first = obj or false end
        if obj and e then
            e.train, e.of = trainId, r
            if obj == seat then r.cab = obj end
            engine(e, s, power, brake, now)
            if s.run and not e.sounds then r.again = math.min(r.again, e.startAt + START_MS + 1) end
            r.engines[i] = e
        else
            r.engines[i], lost = false, true
            if e and e.of == r then e.of, e.seen = nil, now end
            if obj then ready, r.again = false, now end -- its model is on its way
        end
    end
    if ready and not (first and s.run) and not ((first or #s.e == 0) and (kmh > 0 or s.v > 0)) then
        busy[trainId] = nil
        if #s.e > 0 then quiet[trainId] = first end
    end
    return true
end

-- Something is or was going on with this train: it is looked at from now on.
local function wake(trainId)
    local s = state[trainId]
    if quiet[trainId] or busy[trainId] then
        -- its engines are where they were until now, and may go on in another train
        local now = GetGameTimer()
        for _, e in pairs(engines) do if e.train == trainId then e.of, e.seen = nil, now end end
    end
    quiet[trainId], lost = nil, true
    busy[trainId] = s and { again = 0, v = 0, engines = {}, roll = 'roll' .. s.cars[1], brake = 'brake' .. s.cars[1] } or nil
    lights[trainId], lampsAt = s and { near = lights[trainId] and lights[trainId].near } or nil, 0
    if not s then trainCars[trainId] = nil end
end

-- The engines that are not found any more.
local function giveUp(now)
    lost = false
    for id, e in pairs(engines) do
        if not e.of then
            if now - e.seen > GRACE_MS then
                puff(e, 'thin', false)
                puff(e, 'thick', false)
                engines[id] = nil
            else
                lost = true
            end
        end
    end
end

local function closer(a, b) return a.d < b.d end

-- What sounds, after something changed: the engines and the wheels nearest to the player.
local function choose()
    for i = 1, #playing do playing[i].asked = false end
    for i = 1, #rolling do rolling[i].rolls, rolling[i].brakes = nil, nil end
    if #near > ENGINES then table.sort(near, closer) end
    for i = #heard, 1, -1 do heard[i].heard, heard[i] = false, nil end
    for i = 1, math.min(#near, ENGINES) do
        local e = near[i]
        if e.d < SOUND.engine_load[2] then
            e.heard, heard[#heard + 1] = true, e
            engineLoops(e)
        end
    end
    if #rolling > TRAINS then table.sort(rolling, closer) end
    for i = 1, math.min(#rolling, TRAINS) do
        if rolling[i].d < SOUND.rolling[2] then wheels(rolling[i]) end
    end
    for i = 1, #playing do if not playing[i].asked then playing[i].want = 0 end end
end

-- The carts of a train that stand tipped, each in the object this game has for it now. falls: they tip over now; else they
-- did before this game saw them, and stand so at once.
local AT_ONCE = { layer = 0, speed = 100, blend = 0 }
local function tipCarts(trainId, falls)
    local s, any = state[trainId], nil
    for i = 1, #s.cars do
        local id = s.cars[i]
        local on, was = s['tip' .. id], tipShown[id]
        if on then any = true end
        if on or was then
            local obj = carObject(trainId, i, id)
            if not on then
                tipShown[id] = nil
                if obj and obj == was then PlayModelAnimation(obj, 'Untip', { layer = 0 }) end
            elseif obj and obj ~= was then
                tipShown[id] = obj
                PlayModelAnimation(obj, 'Tip', falls and { layer = 0 } or AT_ONCE)
            end
        end
    end
    tips[trainId] = any
    if RailsHudTipped then RailsHudTipped(trainId) end
end

-- Whether this cart stands tipped, as this game shows it; nil: not known here.
function RailsTipped(trainId, carIdx)
    local s = state[trainId]
    local id = s and s.cars[carIdx]
    if not id or id < 0 then return nil end -- (cars without ids: a server with an older Day8Core)
    return s['tip' .. id] == true
end

-- One pass over the trains that do something: levers, engines, wheels and smoke; and over those whose lamps burn.
local function look(now)
    local v = D8Rails.CarsVersion()
    if v ~= version then
        version = v
        for trainId, obj in pairs(quiet) do
            if (GetTrainCarObject(trainId, state[trainId].e[1]) or false) ~= obj then wake(trainId) end
        end
        for _, r in pairs(busy) do r.again = 0 end
        for trainId in pairs(tips) do tipCarts(trainId) end
        lampsAt = 0
    end
    local at = nil
    if now >= lampsAt and next(lights) ~= nil then
        at = me()
        if at then lookAtLamps(now, at) end
    end
    if next(busy) == nil and not lost then return end

    at = at or me()
    if not at then return end
    local news = lost
    for trainId, r in pairs(busy) do
        if lookAt(trainId, r, now, at) then news = true end
    end
    if lost then giveUp(now) end
    if not news then return end

    sounds, loud = cfg().Sounds ~= false, volume('horn') / SOUND.horn[1]
    for i = #near, 1, -1 do near[i] = nil end
    for i = #rolling, 1, -1 do rolling[i] = nil end
    for _, r in pairs(busy) do
        for i = 1, #r.engines do
            local e = r.engines[i]
            if e and e.sounds then near[#near + 1] = e end
        end
        if r.v > 0 and r.obj then rolling[#rolling + 1] = r end
    end
    choose()
end

-- dt in seconds. Returns how long to wait: a look a few times a second, with a sound that glides more often (and every
-- frame when this Day8Core cannot keep a sound on its engine).
function RailsEffectsStep(dt)
    sinceLook = sinceLook + dt
    if sinceLook >= LOOK_EVERY then
        look(GetGameTimer())
        sinceLook = 0
    end
    -- the first step after a quiet moment is a small one too: the time before it was not spent gliding
    local step = gliding and dt or math.min(dt, GLIDE_EVERY)
    gliding = false
    for i = 1, #heard do
        if work(heard[i], step) then gliding = true engineVolume(heard[i]) end
    end
    if #playing > 0 then
        if runLoops(step) then gliding = true end
        if not follows then return 0 end
    end
    local left = (LOOK_EVERY - sinceLook) * 1000
    return gliding and math.min(left, GLIDE_EVERY * 1000) or math.max(50, left)
end

local moves, newsAt = {}, -1e9 -- the trains that roll, as the server says; when it last said anything

-- Has every train stood where it stands now for some seconds?
function RailsAllStand() return next(moves) == nil and GetGameTimer() - newsAt > 2000 end

local function news(trainId, s)
    local before = state[trainId]
    state[trainId], newsAt = s, GetGameTimer()
    moves[trainId] = s and s.v > 0 or nil
    if s then
        for _, id in ipairs(s.k or {}) do s['tip' .. id] = true end
        local said = {}
        for key, value in pairs(s) do said[key] = value end
        s.said = said
        for key, e in pairs(expected[trainId] or {}) do s[key] = e.value end
        tipCarts(trainId, before ~= nil)
    else
        tips[trainId] = nil
        for _, id in ipairs(before and before.cars or {}) do lamps[id] = nil end
    end
    wake(trainId)
end

local function set(trainId, key, value)
    local s = state[trainId]
    if not s or (s[key] or false) == value then return end
    s[key] = value
    if key:sub(1, 3) == 'tip' then return tipCarts(trainId, true) end
    wake(trainId)
    look(GetGameTimer())
end

-- What this player just did shows in the same frame. Until the server has handled it, it counts, whatever the server still
-- says about the moment before (keys pressed twice); from then on the server's word counts again, also when that is no.
-- False: this has to wait for the server (a Day8Core that cannot tell when it has handled something).
function RailsExpect(trainId, key, value)
    local s = state[trainId]
    if not s or type(AfterServer) ~= 'function' then return false end
    local all = expected[trainId] or {}
    local e = all[key] or { n = 0 }
    local heard = AfterServer(function()
        e.n = e.n - 1
        if e.n > 0 then return end
        all[key] = nil
        if next(all) == nil and expected[trainId] == all then expected[trainId] = nil end
        local now = state[trainId]
        if not now then return end
        set(trainId, key, now.said[key] or false)
        if key == 'l' then RailsHudLights(trainId, now.said.l == true) end
    end)
    if not heard then return false end
    expected[trainId], all[key] = all, e
    e.n, e.value = e.n + 1, value
    set(trainId, key, value)
    if key == 'l' then RailsHudLights(trainId, value) end
    return true
end

-- What is shown before the server said so; nil: nothing.
function RailsExpected(trainId, key)
    local e = expected[trainId] and expected[trainId][key]
    if e then return e.value end
    return nil
end

-- The player gets into the cab of this car (nil: out of it): the door, and the engine when it is known to start (true) or
-- stop (false).
function RailsExpectDriver(trainId, carIdx, runs)
    local s = state[trainId]
    if not s then return end
    RailsExpect(trainId, 'd', carIdx and s.cars[carIdx] or false)
    if runs ~= nil then RailsExpect(trainId, 'run', runs) end
end

function RailsExpectTip(trainId, carIdx, on)
    local id = state[trainId] and state[trainId].cars[carIdx]
    if id then RailsExpect(trainId, 'tip' .. id, on) end
end

-- Whether its lamps are on; nil: not known here.
function RailsLightsOn(trainId)
    if not state[trainId] then return nil end
    return state[trainId].l == true
end

-- When a whole yard starts, the news of every train comes in the same frame: one look at all of them together, or each
-- would start the sounds of those that came before it.
local looks = false
RegisterNetEvent('d8-rails:fx', function(trainId, s)
    news(trainId, type(s) == 'table' and s or nil)
    if not state[trainId] then lastHorn[trainId] = nil end
    if looks then return end
    looks = true
    CreateThread(function()
        Wait(0)
        looks = false
        look(GetGameTimer())
    end)
end)

RegisterNetEvent('d8-rails:fxAll', function(all)
    gotAll = true
    local fresh = {}
    for _, t in ipairs(type(all) == 'table' and all or {}) do fresh[t.id] = t.s end
    for trainId in pairs(state) do if not fresh[trainId] then news(trainId, nil) end end
    for trainId, s in pairs(fresh) do news(trainId, s) end
end)

RegisterNetEvent('d8-rails:sound', function(name, pos, vol, shown)
    if shown and type(GetTrainWreck) == 'function' then return end -- client/derail.lua
    RailsPlaySound(name, pos, vol)
end)

-- The lamps at once, without waiting for the next state.
function RailsSetLights(trainId, on)
    local s = state[trainId]
    if not s then return end
    s.said.l = on == true
    if RailsExpected(trainId, 'l') == nil then set(trainId, 'l', on == true) end
end

RegisterNetEvent('d8-rails:lights', RailsSetLights)

-- The horn of a train. True: it sounds; false: it does already; nil: the train is not here. gap: this long after the last.
function RailsHorn(trainId, carIdx, gap)
    local obj = GetTrainCarObject(trainId, carIdx or 1)
    if not obj then return nil end
    local now = GetGameTimer()
    if now - (lastHorn[trainId] or -1e9) < (gap or 1200) then return false end
    lastHorn[trainId] = now
    SetModelAnimParam(obj, 'Horn')
    RailsPlaySound('horn', GetObjectChildPosition(obj, 'Snd_Horn'))
    return true
end

-- by: the driver whose own game played it already. For the others two in a row may arrive a little closer.
RegisterNetEvent('d8-rails:horn', function(trainId, carIdx, by)
    if by == nil or by ~= PlayerPedId() then RailsHorn(trainId, carIdx, by and 900) end
end)

CreateThread(function()
    while not gotAll do
        TriggerServerEvent('d8-rails:fxHello', GetTrainMotion ~= nil or GetTrain ~= nil)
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
