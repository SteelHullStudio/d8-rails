-- d8-rails tunnels of the world railway: a smooth lining of concrete inside every tunnel that was dug (world/rails.lua says from
-- where to where the ground closes over the line). Boxes along the line, as the bridges are, so they bend with the track. The
-- portals at both ends are models beside the track (world/railside.lua). Config.World.Track.Tunnels; false: bare rock.

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local STANDARD = {
    Enabled = true,
    Room = 0.5,         -- metres between the rock and the inside of the walls (they are 0.35 m thick)
    Lining = 'concrete',
    Ribs = 12,          -- metres between two ribs around it; 0: none
    Cables = true,      -- a tray with cables along one wall
}

--- The lining of one tunnel, metres from its beginning. width, height: of the hole in the rock.
function RailsTunnelLining(length, width, height, own)
    local set, boxes = {}, {}
    for k, v in pairs(STANDARD) do if type(own) == 'table' and type(own[k]) == type(v) then set[k] = own[k] else set[k] = v end end
    if own == false or not set.Enabled then return boxes end
    local function box(material, x, wide, top, tall, from, to, every, long) boxes[#boxes + 1] = { material = material, x = x, width = wide, top = top, height = tall, from = from or 0, to = to or length, every = every, long = long } end
    -- the hole has straight walls to three quarters of its height, and a flat arch on them
    local half, roof = width / 2 - set.Room, height - 0.6
    for side = -1, 1, 2 do
        box(set.Lining, side * (half + 0.175), 0.35, roof, roof + 0.6)
        -- where wall and roof meet the rock comes nearer: two steps hide it
        box(set.Lining, side * (half - 0.2), 0.4, roof, roof * 0.065)
        box(set.Lining, side * (half - 0.6), 0.4, roof, roof * 0.028)
        if set.Ribs > 0 then box(set.Lining, side * (half - 0.05), 0.1, roof, roof + 0.3, set.Ribs / 2, length, set.Ribs, 0.5) end
    end
    box(set.Lining, 0, half * 2 + 0.7, roof + 0.25, 0.25)
    if set.Ribs > 0 then box(set.Lining, 0, half * 2, roof, 0.12, set.Ribs / 2, length, set.Ribs, 0.5) end
    if set.Cables then box('metal', -half + 0.12, 0.2, 2.3, 0.05) box('metal', -half + 0.14, 0.06, 2.36, 0.06) box('metal', -half + 0.06, 0.05, 2.36, 0.06) end
    return boxes
end

--- The part of a line between two distances: x, y, z, yaw, ..., with its ends exactly there.
function RailsPartOfLine(line, from, to)
    local out, p, step, last = {}, line.places, line.step, #line.places / 4 - 1
    local function add(at)
        local n = max(0, min(last, at / step))
        local i = min(last - 1, floor(n))
        local q, part, k = i * 4, n - i, #out
        local turn = (p[q + 8] - p[q + 4] + 540) % 360 - 180
        out[k + 1], out[k + 2], out[k + 3] = p[q + 1] + (p[q + 5] - p[q + 1]) * part, p[q + 2] + (p[q + 6] - p[q + 2]) * part, p[q + 3] + (p[q + 7] - p[q + 3]) * part
        out[k + 4] = (p[q + 4] + turn * part) % 360
    end
    from, to = max(0, from), min(last * step, to)
    add(from)
    for i = ceil(from / step + 0.1), floor(to / step - 0.1) do add(i * step) end
    add(to)
    return out
end

local function lay()
    local world = type(Config.World) == 'table' and Config.World or {}
    local own, hole = nil, type(world.Ground) == 'table' and world.Ground or {}
    if type(world.Track) == 'table' then own = world.Track.Tunnels end
    local ok, plan = pcall(GetWorldFile, 'rails')
    if own == false or not ok or type(plan) ~= 'table' or type(PlaceTrackLine) ~= 'function' then return end
    local count, metres = 0, 0
    for _, line in ipairs(plan.lines) do for _, s in ipairs(line.stretches or {}) do for _, roof in ipairs(s.roofs or {}) do
        -- from just inside one portal to just inside the other
        local from, to = roof.from + 0.3, roof.to - 0.3
        local boxes = RailsTunnelLining(to - from, tonumber(hole.TunnelWidth) or 6, tonumber(hole.TunnelHeight) or 6, own)
        if boxes[1] and to - from > 2 then
            local ids, why = PlaceTrackLine(RailsPartOfLine(line, from, to), { track = false, tolerance = 0.03, build = boxes })
            if ids then count, metres = count + 1, metres + to - from else RailsLog('WARNING: the wall of a tunnel could not be laid: ' .. tostring(why)) end
            Wait(0)
        end
    end end end
    if count > 0 then RailsLog(('The railway of this world: %d tunnels with a lining, %d m.'):format(count, floor(metres))) end
end
AddEventHandler('d8-rails:worldRailwayReady', function() CreateThread(lay) end)
