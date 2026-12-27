-- d8-rails: what stands along the railway of the world: arms, lamps, signs, fences. The world was made with a list of it
-- (GetWorldFile), so nothing is sent for it. Only what is near the player exists in this game; each kind is one model that gets
-- simpler with the distance, all of them with one of two sheets, so they are drawn together however many there are.
-- What only stands there (nearly all of it) is given to the game once, as a list: the game shows what is near by itself and uses
-- the same models again and again (PlaceProps). What lights up or moves, this script shows: it looks at a few squares of the map
-- each frame. With a Day8Core that has no PlaceProps yet it does so for everything.

local floor, max, min, sqrt, sin, cos, rad = math.floor, math.max, math.min, math.sqrt, math.sin, math.cos, math.rad
local FILE, STATION, CELL, UP = 'data/d8rails_side.unity3d?', 'data/railside.glb?', 64, 84
local CABINET, SIZE, UNDER = 'game:Entities/Industrial/utilityElectricalBox_01Prefab.prefab', 1.35, 0.51 -- the game's own; it begins so far under its place
local BACK, AXLE = 0.42, 1.05       -- the drive stands so much nearer to the track than its mast; its axle is so high
local OWN = { Enabled = true, Far = 300, PerFrame = 3, Squares = 6, Lamps = 12, Night = { 19, 6 }, Broken = 0.15 }
-- metres to where a kind is still there; what is thin is gone sooner
local FAR = { Mast = 260, Post = 180, Cross = 180, Drive = 200, Warn_1 = 180, Warn_2 = 180, Fence = 110, Cabinet = 160, Arm = 260, Deck_A = 90, Deck_B = 90,
    Signal = 260, KmPost = 120, Whistle = 180, Pole = 300, Wire = 300, Buffer = 180, Sleepers = 120, Lamp = 220, Bench = 100, Shelter = 220,
    Clock = 180, HandH = 70, HandM = 70, FenceWire = 110, FenceOld = 110 }
for d = 0, 9 do FAR['D' .. d] = 50 end
local STRETCHED = { Wire = true, FenceWire = true, FenceOld = true } -- six numbers each: also how steep and how long
local LARGE = { Portal = 700, Wings = 400 }
local SOLID = { Fence = true, Cabinet = true, Arm = true, Buffer = true, Bench = true, Sleepers = true, Mast = true, Post = true, Cross = true, Drive = true, Signal = true, Pole = true }
local AT_STATION = { Portal = true, Wings = true, Lamp = true, Bench = true, Shelter = true, Clock = true, HandH = true, HandM = true }
-- these have a broken twin; a sign never stands quite straight any more
local BREAKS = { Mast = true, Post = true, Cross = true, Warn_1 = true, Warn_2 = true, Whistle = true, Fence = true, FenceWire = true, FenceOld = true, Pole = true, Wire = true }
local LIVE = { Mast = true, Post = true, Arm = true, Signal = true, Lamp = true, HandH = true, HandM = true } -- they light up or move
local TORN = {} -- an arm that was driven off is there in five lengths
for long = 25, 80, 5 do TORN[long] = ('Arm_%02d_Broken'):format(long < 35 and 30 or long < 45 and 40 or long < 60 and 50 or long < 70 and 60 or 80) end
local LEANS = { Cross = true, Warn_1 = true, Warn_2 = true, Whistle = true }

local function C(key)
    local own = nil
    if type(Config.Railside) == 'table' then own = Config.Railside[key] end
    if type(own) == type(OWN[key]) then return own end
    return OWN[key]
end

local cells, shown, count = {}, {}, 0 -- square -> { thing, ... }; things that are there now
local large = {}                      -- the few that are seen from far away
local crossings = {}                  -- number of a crossing of the world -> { mask, pos, posts = { thing }, arms = { thing } }

-- 0 to 1, always the same for a place: what stands there looks the same in everybody's game
local function chance(x, z, salt)
    local v = sin(x * 12.9898 + z * 78.233 + salt * 37.719) * 43758.5453
    return v - floor(v)
end

local names = {}                      -- model -> what there is to know about it: made once
local rows = type(PlaceProps) == 'function' and {} or nil -- what waits to be given to the game
local waiting, given = 0, 0           -- places in it; lists the game has got (it takes 64)
local broken = 0                      -- Config.Railside.Broken
local ready = false                   -- the world's own things are all there

local function naming(model)
    local kind = model:gsub('_Broken$', '')
    if kind:match('^Arm_%d%d$') then kind = 'Arm' end
    local name = { address = kind == 'Cabinet' and CABINET or (AT_STATION[kind] and STATION or FILE) .. model, solid = SOLID[kind] == true,
        far = LARGE[model] or min(C('Far'), FAR[kind] or 120), large = LARGE[model] ~= nil, leans = LEANS[model] == true, script = not rows or LIVE[kind] == true }
    names[model] = name
    if BREAKS[model] then name.twin = naming(model .. '_Broken') end
    return name
end

-- Gives to the game what waits: some hundreds of places at a time, so it is done with them in a part of a frame.
local function give()
    local list = rows
    rows, waiting = {}, 0
    for _, name in pairs(names) do name.straight, name.turned = nil, nil end
    if list[1] then
        given = given + 1
        PlaceProps(list)
    end
end

local function row(name, numbers)
    local places = {}
    rows[#rows + 1] = { model = name.address, numbers = numbers, away = max(10, min(1000, name.far)), collision = name.solid, places = places }
    return places, 0
end

-- One more place in the row of its model: four numbers when it stands straight, else nine, with how it is turned (rx, ry, rz) and its size.
local function stand(name, x, y, z, yaw, rx, ry, rz, scale)
    if rx or scale then
        local p, q = name.turned, name.turnedTo
        if not p then p, q = row(name, 9) name.turned = p end
        p[q + 1], p[q + 2], p[q + 3], p[q + 4], p[q + 5], p[q + 6] = x, y, z, rx or 0, ry or yaw, rz or 0
        if type(scale) == 'table' then p[q + 7], p[q + 8], p[q + 9] = scale.x, scale.y, scale.z else p[q + 7], p[q + 8], p[q + 9] = scale or 1, 1, 1 end
        name.turnedTo = q + 9
    else
        local p, q = name.straight, name.straightTo
        if not p then p, q = row(name, 4) name.straight = p end
        p[q + 1], p[q + 2], p[q + 3], p[q + 4] = x, y, z, yaw
        name.straightTo = q + 4
    end
    waiting = waiting + 1
    if waiting >= (given < 40 and 500 or 2000) then give() end
end

local function add(model, x, y, z, yaw, scale, pitch)
    if model == 'Relay' then
        -- two cabinets of the game side by side
        local dx, dz = cos(rad(yaw)) * 0.35, -sin(rad(yaw)) * 0.35
        add('Cabinet', x - dx, y + UNDER * SIZE, z - dz, yaw, { x = SIZE, y = SIZE, z = SIZE })
        return add('Cabinet', x + dx, y + UNDER * SIZE, z + dz, yaw, { x = SIZE, y = SIZE, z = SIZE })
    end
    local name = names[model] or naming(model)
    local rx, ry, rz = nil, nil, nil
    if name.leans then rx, ry, rz = (chance(x, z, 2) - 0.5) * 4, yaw + (chance(x, z, 3) - 0.5) * 8, (chance(x, z, 4) - 0.5) * 4
    elseif pitch then rx, ry, rz = 0, yaw, pitch end
    if name.twin and chance(x, z, 1) < broken then name = name.twin end
    if not name.script then
        stand(name, x, y, z, yaw, rx, ry, rz, scale)
        return nil
    end
    local t = { model = name.address, x = x, y = y, z = z, yaw = yaw, scale = scale, turn = rx and { x = rx, y = ry, z = rz } or nil, solid = name.solid, far = name.far }
    if name.large then
        large[#large + 1] = t
        return t
    end
    local key = floor(x / CELL) * 65536 + floor(z / CELL)
    local list = cells[key]
    if not list then list = {} cells[key] = list end
    list[#list + 1] = t
    return t
end

--- More of it, from another script of d8-rails: a list of { model, x, y, z, yaw, scale, pitch }.
function RailsideAdd(list)
    for _, t in ipairs(list) do add(t[1], t[2], t[3], t[4], t[5], t[6], t[7]) end
    if rows and ready then give() end
end

local function down(mask, bit) return floor(mask / 2 ^ (bit - 1)) % 2 == 1 end

local function show(t)
    local turn = t.turn or t.arm and { x = 0, y = t.yaw, z = down(t.arm.mask, t.bit) and 0 or UP } or t.yaw
    t.h = CreateObject(t.model, { x = t.x, y = t.y, z = t.z }, turn, { collision = t.solid, scale = type(t.scale) == 'table' and t.scale or t.scale and { x = t.scale, y = 1, z = 1 } or nil })
    count = count + 1
    shown[count] = t
    if t.shown then t.shown(t) end
end

local function hide(i)
    local t = shown[i]
    if DoesObjectExist(t.h) then DeleteObject(t.h) end
    t.h = nil
    shown[i], shown[count] = shown[count], nil
    count = count - 1
end

--- How the arms of a crossing lie from now on; how many seconds they take.
function RailsideArms(id, mask)
    local c = crossings[-id]
    if not c or c.mask == mask then return end
    local was, ms = c.mask, floor((type(Config.Physics) == 'table' and tonumber(Config.Physics.BarrierSeconds) or 3) * 1000)
    c.mask = mask
    for bit, t in ipairs(c.arms) do
        if t.h and down(was, bit) ~= down(mask, bit) then MoveObject(t.h, nil, { x = 0, y = t.yaw, z = down(mask, bit) and 0 or UP }, ms) end
    end
end

--- Where a crossing of the world lies, its posts with lamps and its arms.
function RailsideCrossing(id)
    local c = crossings[-id]
    if not c then return nil end
    return c.pos, c.posts, c.arms
end

local function unlit(t) t.lit = nil end -- a lamp that comes back is dark

-- ---- signals, clocks and lamps ----

local signals, red = {}, {}       -- number of a guard -> { signal, ... }; the guards with a train in them
local lamps, hands = {}, {}       -- those of the platforms
local time, asked = nil, -1e9     -- { minutes of the day, when, minutes of the day in a second }; when the server was asked

local function signalLight(t)
    if not t.h then return end
    SetObjectEmission(t.h, 'LampG', red[t.guard] and 0 or 2)
    SetObjectEmission(t.h, 'LampA', red[t.guard] and 2.5 or 0)
end
local function signalNews(guard, on)
    red[guard] = on or nil
    for _, t in ipairs(signals[guard] or {}) do signalLight(t) end
end
RegisterNetEvent('d8-rails:signal', signalNews)
RegisterNetEvent('d8-rails:signals', function(list) for _, g in ipairs(type(list) == 'table' and list or {}) do signalNews(g, true) end end)

RegisterNetEvent('d8-rails:clock', function(minutes)
    local at, speed = GetGameTimer() / 1000, time and time[3] or 0
    -- how fast a day goes is seen from two answers
    if time and at - time[2] > 5 then speed = ((minutes - time[1]) % 1440) / (at - time[2]) end
    time = { minutes, at, speed }
end)

--- The time of day in the world in minutes, as far as this game knows it; night: do the lamps burn?
function RailsideTime()
    if not time then return nil end
    local m = (time[1] + (GetGameTimer() / 1000 - time[2]) * time[3]) % 1440
    local night = C('Night')
    local from, to = (tonumber(night[1]) or 19) * 60, (tonumber(night[2]) or 6) * 60
    if from > to then return m, m >= from or m < to end
    return m, m >= from and m < to
end

-- Works only while a lamp or a clock is shown; else it looks once in two seconds whether one is.
local function platforms()
    while true do
        local any, now = false, GetGameTimer() / 1000
        for _, t in ipairs(lamps) do if t.h then any = true break end end
        if not any then for _, t in ipairs(hands) do if t.h then any = true break end end end
        if any then
            if now - asked > (time and time[3] > 0 and 60 or 10) then
                asked = now
                TriggerServerEvent('d8-rails:clockAsk')
            end
            local minutes, night = RailsideTime()
            if minutes then
                local lit = 0
                for _, t in ipairs(lamps) do
                    if t.h then
                        local on = night and lit < C('Lamps')
                        if on then lit = lit + 1 end
                        if t.lit ~= on then t.lit = on SetObjectEmission(t.h, 'LampW', on and 3 or 0) end
                    end
                end
                for _, t in ipairs(hands) do
                    if t.h then MoveObject(t.h, nil, { x = 0, y = t.yaw, z = -(t.hour and minutes / 2 or floor(minutes) * 6) % 360 }, 200) end
                end
            end
        end
        Wait(2000)
    end
end

local function load()
    broken = C('Broken')
    local ok, file = pcall(GetWorldFile, 'railcrossings')
    if ok and type(file) == 'table' and file.version == 1 then
        -- baulks over the rails, where the server lays planks of wood under them
        local own, set = type(Config.World) == 'table' and Config.World.LevelCrossings, nil
        if type(own) == 'table' then set = own.Look end
        local deck = set ~= false and (type(set) ~= 'table' or set.Deck ~= false and (set.Planks or 'wood') == 'wood')
        for i, w in ipairs(file.crossings) do
            local c = { mask = 0, pos = { x = w.x, y = w.y, z = w.z }, posts = {}, arms = {} }
            crossings[i] = c
            for n, a in ipairs(w.arms) do
                -- the drive, with the arm on its axle; the mast stands beside it, or right before it where there is no room
                local x, z, long = a.x + sin(rad(a.yaw)) * BACK, a.z + cos(rad(a.yaw)) * BACK, floor(a.length * 10 + 0.5)
                c.posts[#c.posts + 1] = add(a.post, a.mx or a.x, a.my or a.y, a.mz or a.z, a.yaw)
                -- the door that hangs open is on the side of the arm, there is room for it
                if chance(a.x, a.z, 5) < broken then add('Drive_Broken', x, a.y, z, a.arm) else add('Drive', x, a.y, z, a.yaw) end
                local torn = long >= 25 and chance(a.x, a.z, 6) < broken
                local arm = add(torn and TORN[floor(long / 5 + 0.5) * 5] or ('Arm_%02d'):format(long), x, a.y + AXLE, z, a.arm)
                arm.arm, arm.bit, arm.shown = c, n, unlit
                c.arms[n] = arm
            end
        end
        -- the arms are known now, whatever the server tells of them; the rest of a crossing comes one crossing a frame
        for _, w in ipairs(file.crossings) do
            Wait(0)
            RailsideAdd(w.things)
            if deck then RailsCrossingBaulks(w, function(n, x, y, z, yaw, pitch) add(n % 2 == 0 and 'Deck_B' or 'Deck_A', x, y + 0.2, z, yaw, nil, pitch) end) end
        end
    end
    -- the hole of a tunnel is 6 by 6 m unless the world was made with another
    local hole = type(Config.World) == 'table' and type(Config.World.Ground) == 'table' and Config.World.Ground or {}
    local wide, high = (tonumber(hole.TunnelWidth) or 6) / 6, (tonumber(hole.TunnelHeight) or 6) / 6
    local fit = (wide ~= 1 or high ~= 1) and { x = wide, y = high, z = 1 } or nil
    ok, file = pcall(GetWorldFile, 'railside')
    if ok and type(file) == 'table' and file.version == 1 then
        -- twenty a frame, over a few seconds: a world has thousands
        local done = 0
        for kind, p in pairs(file.kinds) do
            local wide = STRETCHED[kind] and 6 or 4
            for i = 1, #p, wide do
                local t = add(kind, p[i], p[i + 1], p[i + 2], p[i + 3], wide == 6 and p[i + 5] or LARGE[kind] and fit or nil, wide == 6 and p[i + 4] or nil)
                if kind == 'Signal' then
                    local s = file.signals[(i + 3) / 4]
                    t.guard, t.shown = s and s.guard or 0, signalLight
                    signals[t.guard] = signals[t.guard] or {}
                    table.insert(signals[t.guard], t)
                elseif kind == 'Lamp' then
                    lamps[#lamps + 1] = t
                    t.shown = function(o) o.lit = false end
                elseif kind == 'HandH' or kind == 'HandM' then
                    hands[#hands + 1] = t
                    t.hour = kind == 'HandH'
                end
                done = done + 1
                if done % 20 == 0 then Wait(0) end
            end
        end
        if next(signals) then TriggerServerEvent('d8-rails:signalsHello') end
        if lamps[1] or hands[1] then CreateThread(platforms) end
    end
    if rows then give() end
    ready = true
end

local function look()
    local at, wide, lx, lz = nil, math.ceil(C('Far') / CELL), 1e9, 1e9
    local squares, made, i = 0, 0, 0
    local function rest()
        squares, made = 0, 0
        Wait(0)
    end
    while true do
        at = GetEntityCoords(PlayerPedId())
        if at and (at.x - lx) * (at.x - lx) + (at.z - lz) * (at.z - lz) < 100 then
            Wait(300) -- less than 10 m further than at the last look: nothing comes or goes
        elseif at then
            lx, lz = at.x, at.z
            local cx, cz, any = floor(at.x / CELL), floor(at.z / CELL), count > 0
            for a = -wide, wide do for b = -wide, wide do
                local list = cells[(cx + a) * 65536 + cz + b]
                if list then
                    any = true
                    squares = squares + 1 + #list / 20
                    for n = 1, #list do
                        local t = list[n]
                        if not t.h then
                            local dx, dz = t.x - at.x, t.z - at.z
                            if dx * dx + dz * dz < t.far * t.far then
                                show(t)
                                made = made + 1
                                if made >= C('PerFrame') then rest() end
                            end
                        end
                    end
                    if squares >= C('Squares') then rest() end
                end
            end end
            for n = 1, #large do
                local t = large[n]
                if not t.h then
                    local dx, dz = t.x - at.x, t.z - at.z
                    if dx * dx + dz * dz < t.far * t.far then show(t) made = made + 1 any = true if made >= C('PerFrame') then rest() end end
                end
            end
            i = count
            while i > 0 do
                local t = shown[i]
                if t then
                    local dx, dz, far = t.x - at.x, t.z - at.z, t.far * 1.12
                    if dx * dx + dz * dz > far * far then hide(i) made = made + 1 end
                end
                i = i - 1
                squares = squares + 0.05
                if made >= C('PerFrame') * 2 or squares >= C('Squares') then rest() end
            end
            Wait(any and 300 or 1500)
        else
            Wait(1000)
        end
    end
end

CreateThread(function()
    if not C('Enabled') or type(GetWorldFile) ~= 'function' then return end
    load()
    if next(cells) or large[1] then look() end
end)
