-- d8-rails: what stands along the railway of the world: arms, lamps, signs, fences. The world was made with a list of it
-- (GetWorldFile), so nothing is sent for it. Only what is near the player exists in this game; each kind is one small model
-- (data/railside.glb) that is drawn in one go however often it stands there. A few squares of the map are looked at each
-- frame, so walking or riding past costs the same everywhere.

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
local FILE, CELL, UP = 'data/railside.glb?', 64, 84
local OWN = { Enabled = true, Far = 300, PerFrame = 3, Squares = 6, Lamps = 12, Night = { 19, 6 } }
-- metres to where a kind is still there; what is thin is gone sooner
local FAR = { Mast = 260, Post = 180, Cross = 180, Warn_1 = 180, Warn_2 = 180, Fence = 110, Relay = 160, Arm = 260,
    Signal = 260, KmPost = 120, Whistle = 180, Pole = 300, Wire = 300, Buffer = 180, Sleepers = 120, Lamp = 220, Bench = 100, Shelter = 220,
    Clock = 180, HandH = 70, HandM = 70, FenceWire = 110, FenceOld = 110 }
for d = 0, 9 do FAR['D' .. d] = 50 end
local STRETCHED = { Wire = true, FenceWire = true, FenceOld = true } -- six numbers each: also how steep and how long
local LARGE = { Portal = 700, Wings = 400 }
local SOLID = { Fence = true, Relay = true, Arm = true, Buffer = true, Bench = true, Sleepers = true }

local function C(key)
    local own = nil
    if type(Config.Railside) == 'table' then own = Config.Railside[key] end
    if type(own) == type(OWN[key]) then return own end
    return OWN[key]
end

local cells, shown, count = {}, {}, 0 -- square -> { thing, ... }; things that are there now
local large = {}                      -- the few that are seen from far away
local crossings = {}                  -- number of a crossing of the world -> { mask, pos, posts = { thing }, arms = { thing } }

local names = {}                      -- model -> { its address, its kind }: made once
local function add(model, x, y, z, yaw, scale)
    local name = names[model]
    if not name then
        name = { FILE .. model, model:match('^(%a+)_%d%d$') == 'Arm' and 'Arm' or model }
        names[model] = name
    end
    local kind = name[2]
    local t = { model = name[1], x = x, y = y, z = z, yaw = yaw, scale = scale, solid = SOLID[kind] == true, far = min(C('Far'), FAR[kind] or 120) }
    if LARGE[model] then
        t.far = LARGE[model]
        large[#large + 1] = t
        return t
    end
    local key = floor(x / CELL) * 65536 + floor(z / CELL)
    local list = cells[key]
    if not list then list = {} cells[key] = list end
    list[#list + 1] = t
    return t
end

--- More of it, from another script of d8-rails: a list of { model, x, y, z, yaw, scale }.
function RailsideAdd(list) for _, t in ipairs(list) do add(t[1], t[2], t[3], t[4], t[5], t[6]) end end

local function down(mask, bit) return floor(mask / 2 ^ (bit - 1)) % 2 == 1 end

local function show(t)
    local turn = t.pitch and { x = 0, y = t.yaw, z = t.pitch } or t.arm and { x = 0, y = t.yaw, z = down(t.arm.mask, t.bit) and 0 or UP } or t.yaw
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

--- Where a crossing of the world lies, and the posts with lamps of it that are there now.
function RailsideCrossing(id)
    local c = crossings[-id]
    if not c then return nil end
    return c.pos, c.posts
end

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
    local ok, file = pcall(GetWorldFile, 'railcrossings')
    if ok and type(file) == 'table' and file.version == 1 then
        for i, w in ipairs(file.crossings) do
            local c = { mask = 0, pos = { x = w.x, y = w.y, z = w.z }, posts = {}, arms = {} }
            crossings[i] = c
            for n, a in ipairs(w.arms) do
                local h = math.rad(a.yaw)
                c.posts[#c.posts + 1] = add(a.post, a.x, a.y, a.z, a.yaw)
                -- the arm turns behind its post
                local back = a.post == 'Mast' and 0.42 or 0.32
                local arm = add(('Arm_%02d'):format(floor(a.length * 10 + 0.5)), a.x - math.sin(h) * -back, a.y + 1.05, a.z - math.cos(h) * -back, a.arm)
                arm.arm, arm.bit = c, n
                c.arms[n] = arm
            end
            RailsideAdd(w.things)
        end
    end
    -- the hole of a tunnel is 6 by 6 m unless the world was made with another
    local hole = type(Config.World) == 'table' and type(Config.World.Ground) == 'table' and Config.World.Ground or {}
    local wide, high = (tonumber(hole.TunnelWidth) or 6) / 6, (tonumber(hole.TunnelHeight) or 6) / 6
    local fit = (wide ~= 1 or high ~= 1) and { x = wide, y = high, z = 1 } or nil
    ok, file = pcall(GetWorldFile, 'railside')
    if ok and type(file) == 'table' and file.version == 1 then
        -- forty at a time, over a few seconds: a world has thousands
        local done = 0
        for kind, p in pairs(file.kinds) do
            local wide = STRETCHED[kind] and 6 or 4
            for i = 1, #p, wide do
                local t = add(kind, p[i], p[i + 1], p[i + 2], p[i + 3], wide == 6 and p[i + 5] or LARGE[kind] and fit or nil)
                if wide == 6 then t.pitch = p[i + 4] end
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
                if done % 40 == 0 then Wait(0) end
            end
        end
        if next(signals) then TriggerServerEvent('d8-rails:signalsHello') end
        if lamps[1] or hands[1] then CreateThread(platforms) end
    end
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
