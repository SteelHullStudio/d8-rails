-- d8-rails platforms of the world railway: a platform of concrete beside the track at every station of the world, with a white
-- line, and steps at both ends. Where they are comes with the world (world/railside.lua); lamps, benches and the clock on them
-- are shown by client/railside.lua. Config.World.Dressing.Platforms = false: none.

--- The boxes of a platform p = { side, width, height } of long metres, with room metres of steps before and after it.
function RailsPlatformBoxes(p, long, room)
    local boxes, edge, steps = {}, 2.2, 5
    local function box(material, x, wide, top, tall, from, to) boxes[#boxes + 1] = { material = material, x = p.side * x, width = wide, top = top, height = tall, from = from, to = to } end
    local middle, last = edge + p.width / 2, room + long
    box('concrete', middle, p.width, p.height, p.height + 0.4, room, last)
    box('asphalt', edge + 0.8 + (p.width - 1) / 2, p.width - 1, p.height + 0.012, 0.05, room + 0.15, last - 0.15)
    box('white', edge + 0.7, 0.12, p.height + 0.014, 0.03, room, last)
    for i = 1, steps do
        local top, a = p.height * (1 - i / (steps + 1)), room * (i - 1) / steps
        box('concrete', middle, p.width, top, top + 0.4, room - a - room / steps, room - a)
        box('concrete', middle, p.width, top, top + 0.4, last + a, last + a + room / steps)
    end
    return boxes
end

--- The straight line beside which it comes: x, y, z, yaw, ... from room metres before it to room metres after it.
function RailsPlatformLine(p, room)
    local out, h = {}, math.rad(p.yaw)
    local from, to = p.from - room, p.to + room
    local n = math.max(1, math.ceil((to - from) / 4))
    for i = 0, n do
        local m, q = from + (to - from) * i / n, #out
        out[q + 1], out[q + 2], out[q + 3], out[q + 4] = p.x + math.sin(h) * m, p.y, p.z + math.cos(h) * m, p.yaw
    end
    return out
end

local function lay()
    local own = type(Config.World) == 'table' and Config.World.Dressing
    if own == false or type(own) == 'table' and (own.Enabled == false or own.Platforms == false) or type(PlaceTrackLine) ~= 'function' then return end
    local ok, file = pcall(GetWorldFile, 'railside')
    if not ok or type(file) ~= 'table' or file.version ~= 1 then return end
    local count, room = 0, 3
    for _, p in ipairs(file.platforms or {}) do
        local ids, why = PlaceTrackLine(RailsPlatformLine(p, room), { track = false, tolerance = 0.03, build = RailsPlatformBoxes(p, p.to - p.from, room) })
        if ids then count = count + 1 else RailsLog('WARNING: a platform could not be laid: ' .. tostring(why)) end
        Wait(0)
    end
    if count > 0 then RailsLog(('The railway of this world: %d platforms.'):format(count)) end
end
AddEventHandler('d8-rails:worldRailwayReady', function() CreateThread(lay) end)
