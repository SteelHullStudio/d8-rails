-- d8-rails: a passing loop at a station: a second track beside the platform track, with a switch at both ends. Only thinks.
-- It lies on the straight, level track of the station, on the side where the platform is not.
D8World = D8World or {}
local W = D8World
local sin, cos, rad, sqrt, floor, max = math.sin, math.cos, math.rad, math.sqrt, math.floor, math.max

W.Siding = {
    Away = 5,                           -- metres between the two tracks
    Radius = 60,                        -- the bend of a switch
    Straight = 6,                       -- between the bend of the switch and the bend back
    Margin = 6,                         -- from the ends of the station to the switches
    Clear = 3.6,                        -- a train may stand where the tracks are at least so far apart
    Least = 40,                         -- no passing loop where fewer metres are left to stand on
    Step = 2,                           -- metres between two places
}

-- the angle at which the second track leaves, so that two bends and the straight between them bring it Away metres aside
local function angle(set)
    local low, high = 0, math.pi / 2
    for _ = 1, 50 do
        local a = (low + high) / 2
        if 2 * set.Radius * (1 - cos(a)) + set.Straight * sin(a) < set.Away then low = a else high = a end
    end
    return (low + high) / 2
end

-- how far aside the second track is, and how it is turned (radians), s metres after the switch
local function aside(set, a, s)
    local R, bend, on = set.Radius, set.Radius * sin(a), set.Straight * cos(a)
    if s <= 0 then return 0, 0 end
    if s < bend then local t = math.asin(s / R) return R * (1 - cos(t)), t end
    if s < bend + on then return R * (1 - cos(a)) + (s - bend) * math.tan(a), a end
    if s < 2 * bend + on then local t = math.asin((2 * bend + on - s) / R) return set.Away - R * (1 - cos(t)), t end
    return set.Away, 0
end

--- The passing loop of a station { x, y, z, yaw, length, side = where the platform is (1 right, -1 left) }, or nil when it is too short.
--- { places = { x, y, z, yaw, ... }, step, side, room = metres to stand on, switches = { { x, y, z, yaw, hand, radius, angle, length }, ... } }
function W.PassingLoop(station, settings)
    local set = {} for k, v in pairs(W.Siding) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    local a, hand = angle(set), -(station.side or 1)
    local lead = 2 * set.Radius * sin(a) + set.Straight * cos(a)
    local from, to = set.Margin, station.length - set.Margin
    -- where a train clears the other track
    local clear = 0
    while clear < lead and aside(set, a, clear) < set.Clear do clear = clear + 0.5 end
    local room = to - from - 2 * clear
    if room < set.Least or 2 * lead > to - from then return nil end
    local yaw = rad(station.yaw)
    local fx, fz, rx, rz = sin(yaw), cos(yaw), cos(yaw), -sin(yaw)
    local n = floor((to - from) / set.Step + 0.5)
    local out = { places = {}, step = (to - from) / n, side = hand, room = room, from = from, to = to, switches = {} }
    for i = 0, n do
        local s = i * out.step
        local off, turn = aside(set, a, s)
        if s > (to - from) / 2 then off, turn = aside(set, a, to - from - s) turn = -turn end
        local d, q = from + s, #out.places
        out.places[q + 1], out.places[q + 2] = station.x + fx * d + rx * off * hand, station.y
        out.places[q + 3], out.places[q + 4] = station.z + fz * d + rz * off * hand, (station.yaw + math.deg(turn) * hand) % 360
    end
    -- the points of a switch look to the loop: into the station at the one end, back into it at the other
    for i, d in ipairs({ from, to }) do
        out.switches[i] = { x = station.x + fx * d, y = station.y, z = station.z + fz * d, yaw = (station.yaw + (i - 1) * 180) % 360,
            hand = i == 1 and hand or -hand, radius = set.Radius, angle = math.deg(a), length = lead }
    end
    return out
end
