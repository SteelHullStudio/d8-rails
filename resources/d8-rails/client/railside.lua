-- d8-rails: what stands along the railway of the world: arms, lamps, signs, fences. The world was made with a list of it
-- (GetWorldFile), so nothing is sent for it. Only what is near the player exists in this game; each kind is one small model
-- (data/railside.glb) that is drawn in one go however often it stands there. A few squares of the map are looked at each
-- frame, so walking or riding past costs the same everywhere.

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
local FILE, CELL, UP = 'data/railside.glb?', 64, 84
local OWN = { Enabled = true, Far = 260, PerFrame = 3, Squares = 10 }
-- metres to where a kind is still there; what is thin is gone sooner
local FAR = { Mast = 260, Post = 180, Cross = 180, Warn_1 = 180, Warn_2 = 180, Fence = 110, Relay = 160, Arm = 260 }
local LARGE = { Portal = 700, Wings = 400 }
local SOLID = { Fence = true, Relay = true, Arm = true }

local function C(key)
    local own = nil
    if type(Config.Railside) == 'table' then own = Config.Railside[key] end
    if type(own) == type(OWN[key]) then return own end
    return OWN[key]
end

local cells, shown, count = {}, {}, 0 -- square -> { thing, ... }; things that are there now
local large = {}                      -- the few that are seen from far away
local crossings = {}                  -- number of a crossing of the world -> { mask, pos, posts = { thing }, arms = { thing } }

local function add(model, x, y, z, yaw, scale)
    local kind = model:match('^(%a+)_%d%d$') == 'Arm' and 'Arm' or model
    local t = { model = FILE .. model, x = x, y = y, z = z, yaw = yaw, scale = scale, solid = SOLID[kind] == true, far = min(C('Far'), FAR[kind] or 120) }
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
    local turn = t.arm and { x = 0, y = t.yaw, z = down(t.arm.mask, t.bit) and 0 or UP } or t.yaw
    t.h = CreateObject(t.model, { x = t.x, y = t.y, z = t.z }, turn, { collision = t.solid, scale = type(t.scale) == 'table' and t.scale or t.scale and { x = t.scale, y = 1, z = 1 } or nil })
    count = count + 1
    shown[count] = t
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
        for kind, p in pairs(file.kinds) do
            for i = 1, #p, 4 do add(kind, p[i], p[i + 1], p[i + 2], p[i + 3], LARGE[kind] and fit or nil) end
        end
    end
end

local function look()
    local at, wide = nil, math.ceil(C('Far') / CELL)
    local squares, made, i = 0, 0, 0
    local function rest()
        squares, made = 0, 0
        Wait(0)
    end
    while true do
        at = GetEntityCoords(PlayerPedId())
        if at then
            local cx, cz, any = floor(at.x / CELL), floor(at.z / CELL), count > 0
            for a = -wide, wide do for b = -wide, wide do
                local list = cells[(cx + a) * 65536 + cz + b]
                if list then
                    any = true
                    squares = squares + 1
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
            Wait(any and 400 or 1500)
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
