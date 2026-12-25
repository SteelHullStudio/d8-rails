-- d8-rails: the level crossings of a world that was made with a railway (world/roadcross.lua works out where everything stands).
-- Here the road and the planks between the rails are laid as models, bent along road and track, and it is known how far along
-- the track a train still is. The arms are worked by server/crossings.lua, players see them through client/railside.lua.

local min, max, abs, floor, sqrt, sin, cos, rad, deg = math.min, math.max, math.abs, math.floor, math.sqrt, math.sin, math.cos, math.rad, math.deg
local atan2 = math.atan2 or math.atan

local SURFACE = { lane = 'asphalt', shoulder = 'asphalt', cycle = 'red', pavement = 'concrete' }
local STRIP = 0.35      -- where the road ends slantwise at the planks it is laid in strips that step this much at most
local PLANKS = 1.35     -- metres from the middle of the track to where the road begins, just under the edge of the planks

local function look()
    local own = type(Config.World) == 'table' and type(Config.World.LevelCrossings) == 'table' and Config.World.LevelCrossings or {}
    local set = type(own.Look) == 'table' and own.Look or {}
    return { Enabled = own.Look ~= false, Planks = set.Planks or 'wood', Edge = set.Edge or 'concrete', Road = set.Road ~= false }
end

--- The surfaces that lie together, as { from, to } metres beside the middle of the road.
local function together(bands)
    local out = {}
    for _, b in ipairs(bands) do
        if SURFACE[b[1]] then
            local last = out[#out]
            if last and b[2] - last[2] < 0.6 then last[2] = b[3] else out[#out + 1] = { b[2], b[3] } end
        end
    end
    return out
end

--- The planks of a crossing: places along the track and what is laid on them.
function RailsCrossingPlanks(c, set)
    local boxes, slope, way = {}, abs(c.k), c.back and -1 or 1
    local total = (#c.track / 4 - 1) * sqrt((c.track[5] - c.track[1]) ^ 2 + (c.track[6] - c.track[2]) ^ 2 + (c.track[7] - c.track[3]) ^ 2)
    local function box(material, x, width, top, from, to) boxes[#boxes + 1] = { material = material, x = x, width = width, top = top, height = top, from = max(0, from), to = min(total, to) } end
    for _, g in ipairs(together(c.bands)) do
        local a, b = g[1] / c.across * way, g[2] / c.across * way
        if a > b then a, b = b, a end
        a, b = c.begin + a, c.begin + b
        box(set.Planks, 0, 0.84, 0.19, a - slope * 0.5 - 0.1, b + slope * 0.5 + 0.1)
        for side = -1, 1, 2 do
            -- a road that goes slantwise reaches the planks on the left and on the right of the rails at another place
            local shift = -side * c.k * 0.93
            box(set.Planks, side * 0.93, 0.6, 0.19, a + shift - slope * 0.35 - 0.1, b + shift + slope * 0.35 + 0.1)
            shift = -side * c.k * 1.33
            box(set.Edge, side * 1.33, 0.2, 0.188, a + shift - slope * 0.15 - 0.1, b + shift + slope * 0.15 + 0.1)
        end
    end
    return c.track, boxes
end

--- The road of a crossing: places along it, and the asphalt, cycle paths and pavements up to the planks, with their lines.
function RailsCrossingRoad(c)
    local p, places, metres, middle = c.road, {}, 0, 0
    for i = 1, #p / 3 do
        local a, b = max(1, i - 1), min(#p / 3, i + 1)
        if i > 1 then metres = metres + sqrt((p[i * 3 - 2] - p[i * 3 - 5]) ^ 2 + (p[i * 3 - 1] - p[i * 3 - 4]) ^ 2 + (p[i * 3] - p[i * 3 - 3]) ^ 2) end
        if i == c.middle + 1 then middle = metres end
        local q = #places
        places[q + 1], places[q + 2], places[q + 3], places[q + 4] = p[i * 3 - 2], p[i * 3 - 1], p[i * 3], deg(atan2(p[b * 3 - 2] - p[a * 3 - 2], p[b * 3] - p[a * 3]))
    end
    local boxes, edge = {}, PLANKS / max(0.2, c.across)
    local function box(material, a, b, top, tall, from, to)
        from, to = max(0, middle + from), min(metres, middle + to)
        if to - from > 0.05 and b - a > 0.02 then boxes[#boxes + 1] = { material = material, x = (a + b) / 2, width = b - a, top = top, height = tall, from = from, to = to } end
    end
    for _, b in ipairs(c.bands) do
        local material = SURFACE[b[1]]
        if material then
            local n = max(1, math.ceil((b[3] - b[2]) * abs(c.k) / STRIP))
            local far = max(c.k * b[2], c.k * b[3], -c.k * b[2], -c.k * b[3]) + edge
            for i = 0, n - 1 do
                local l, r = b[2] + (b[3] - b[2]) * i / n, b[2] + (b[3] - b[2]) * (i + 1) / n
                local s = c.k * (l + r) / 2
                if n > 1 then box(material, l, r, 0.05, 0.2, s + edge, far) box(material, l, r, 0.05, 0.2, -far, s - edge) end
            end
            if n == 1 then far = edge end
            local s = n == 1 and c.k * (b[2] + b[3]) / 2 or 0
            box(material, b[2], b[3], 0.05, 0.2, s + far, metres) box(material, b[2], b[3], 0.05, 0.2, -metres, s - far)
        end
    end
    local halves = {}
    for _, s in ipairs(c.stops) do
        local wide = s.thin and 0.3 or 0.45
        box('white', s.from, s.to, 0.062, 0.02, s.s - wide / 2, s.s + wide / 2)
        if not s.thin then halves[#halves + 1] = s end
    end
    -- the line in the middle does not stop before the crossing
    for _, s in ipairs(halves) do
        local other = halves[1] == s and halves[2] or halves[1]
        local mid = other and (max(s.from, other.from) + min(s.to, other.to)) / 2
        if mid and abs(s.to - s.from) < abs(max(s.to, other.to) - min(s.from, other.from)) - 0.1 then
            if s.s > 0 then box('white', mid - 0.07, mid + 0.07, 0.062, 0.02, s.s, metres) else box('white', mid - 0.07, mid + 0.07, 0.062, 0.02, -metres, s.s) end
        end
    end
    return places, boxes
end

local EVERY, REACH = 10, 900

-- Places every 10 m before a crossing, along the track, for a train that goes the way of the line (1) or against it (-1).
local function before(plan, c, way)
    local line, out = nil, { way = way }
    for _, l in ipairs(plan.lines) do if l.id == c.line then line = l end end
    if not line then return out end
    local at, gone, turns = c.at, 0, 0
    local count = #line.places / 4
    local function place(l, metres)
        local n = max(0, min(#l.places / 4 - 1, metres / l.step))
        local i = min(#l.places / 4 - 2, floor(n))
        local q, part = i * 4, n - i
        return l.places[q + 1] + (l.places[q + 5] - l.places[q + 1]) * part, l.places[q + 2], l.places[q + 3] + (l.places[q + 7] - l.places[q + 3]) * part, l.places[q + 4]
    end
    while gone <= REACH do
        if at < 0 or at > (count - 1) * line.step then
            -- through the station to the line before it
            local other, over = nil, at < 0 and -at or at - (count - 1) * line.step
            if line.link or turns > 4 then break end
            for _, l in ipairs(plan.lines) do if not l.link and l ~= line and (at < 0 and l.to == line.from or at >= 0 and l.from == line.to) then other = l end end
            if not other then break end
            local n, m = #line.places, #other.places
            local ax, az = at < 0 and line.places[1] or line.places[n - 3], at < 0 and line.places[3] or line.places[n - 1]
            local bx, bz = at < 0 and other.places[m - 3] or other.places[1], at < 0 and other.places[m - 1] or other.places[3]
            local length = sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
            local y = at < 0 and line.places[2] or line.places[n - 2]
            local yaw = at < 0 and line.places[4] or line.places[n]
            while over < length and gone <= REACH do
                out[#out + 1] = { x = ax + (bx - ax) * over / length, y = y, z = az + (bz - az) * over / length, yaw = (yaw + (way < 0 and 180 or 0)) % 360 }
                over, gone = over + EVERY, gone + EVERY
            end
            line, count, turns = other, m / 4, turns + 1
            if way > 0 then at = (count - 1) * line.step - (over - length) else at = over - length end
            if gone > REACH then break end
        end
        local x, y, z, yaw = place(line, at)
        out[#out + 1] = { x = x, y = y, z = z, yaw = (yaw + (way < 0 and 180 or 0)) % 360 }
        at, gone = at - way * EVERY, gone + EVERY
    end
    return out
end

--- Metres of track from a place that looks along heading to a crossing of the world; nil when it does not lie on the way there.
function RailsMetresBefore(c, x, y, z, heading)
    for _, list in ipairs(c.before or {}) do
        for i, p in ipairs(list) do
            local dx, dz = x - p.x, z - p.z
            if dx * dx + dz * dz < 64 and abs(y - p.y) < 6 and cos(rad(p.yaw - heading)) > 0.7 then
                return max(0, (i - 1) * EVERY - (dx * sin(rad(p.yaw)) + dz * cos(rad(p.yaw))))
            end
        end
    end
    return nil
end

--- The crossings of this world, ready for server/crossings.lua: { { pos, yaw, arms, ... }, ... }.
RailsWorldCrossings = {}

function RailsLoadWorldCrossings()
    local own = type(Config.World) == 'table' and Config.World.LevelCrossings
    if type(own) == 'table' and own.Enabled == false or type(GetWorldFile) ~= 'function' then return end
    local ok, file = pcall(GetWorldFile, 'railcrossings')
    local fine, plan = pcall(GetWorldFile, 'rails')
    if not ok or not fine or type(file) ~= 'table' or type(plan) ~= 'table' or file.version ~= 1 then return end
    local list = {}
    for i, c in ipairs(file.crossings) do
        c.number, c.pos = i, vector3(c.x, c.y, c.z)
        c.dx, c.dz = sin(rad(c.heading)), cos(rad(c.heading))
        c.zones, c.reach = {}, 6
        for n, a in ipairs(c.arms) do
            a.pos, a.number = { x = a.x, y = a.y, z = a.z }, n
            c.reach = max(c.reach, sqrt((a.x - c.x) ^ 2 + (a.z - c.z) ^ 2) + 3)
            -- between the arms of one road or path: who is in there is let out
            local zone = c.zones[a.group] or { from = 0, to = 0, left = 1e9, right = -1e9 }
            c.zones[a.group] = zone
            local ax, az = cos(rad(a.arm)) * a.length, -sin(rad(a.arm)) * a.length
            for _, q in ipairs({ { a.x, a.z }, { a.x + ax, a.z + az } }) do
                local t = (q[1] - c.x) * c.dz - (q[2] - c.z) * c.dx
                zone.left, zone.right = min(zone.left, t), max(zone.right, t)
            end
            if a.way < 0 then zone.from = min(zone.from, a.s) else zone.to = max(zone.to, a.s) end
            if a.exit then zone.exit = true end
        end
        c.before = { before(plan, c, 1), before(plan, c, -1) }
        list[i] = c
    end
    RailsWorldCrossings = list
    if RailsCrossingsChanged then RailsCrossingsChanged() end
    return list
end

local function lay()
    local list, set, wrong, laid = RailsLoadWorldCrossings() or {}, look(), 0, 0
    if not set.Enabled or type(PlaceTrackLine) ~= 'function' then return end
    for _, c in ipairs(list) do
        local places, boxes = RailsCrossingPlanks(c, set)
        local ids, why = PlaceTrackLine(places, { track = false, tolerance = 0.03, build = boxes })
        if ids and set.Road and not c.dirt and not c.gravel then
            places, boxes = RailsCrossingRoad(c)
            ids, why = PlaceTrackLine(places, { track = false, tolerance = 0.03, build = boxes })
        end
        if ids then laid = laid + 1 else wrong = wrong + 1 if wrong == 1 then RailsLog('WARNING: a level crossing of this world could not be laid: ' .. tostring(why)) end end
        Wait(0)
    end
    if laid > 0 then RailsLog(('The railway of this world: %d level crossings.'):format(laid)) end
end
AddEventHandler('d8-rails:worldRailwayReady', function() CreateThread(lay) end)
