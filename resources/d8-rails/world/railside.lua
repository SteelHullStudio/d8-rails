-- d8-rails: what stands along the line of a new world, worked out once and saved with it as 'railside': a list of numbers per
-- kind. client/railside.lua shows what is near the player, server/platforms.lua lays the platforms, server/signals.lua says which
-- signals are red. Everything stays clear of the track, the roads, the water and the towns; what finds no place is left out.
D8World = D8World or {}
local W = D8World
local floor, ceil, max, min, abs, sqrt, sin, cos, rad, deg = math.floor, math.ceil, math.max, math.min, math.abs, math.sqrt, math.sin, math.cos, math.rad, math.deg
local atan2 = math.atan2 or math.atan

W.Dressing = {
    Enabled = true,
    Clear = 3.2,                        -- metres everything stays away from the middle of any track (a platform: 2.2)
    KmPosts = 200,                      -- metres between two posts with the distance; 0: none
    Poles = 50, PoleSide = -1, PoleAway = 7.5, -- telegraph: metres between poles, 1 right or -1 left of the line, metres from it; Poles = 0: none
    Whistle = 200,                      -- metres before a level crossing where a board says: sound the horn; 0: none
    Signals = 70,                       -- metres before a station or a switch where a signal stands; 0: none
    Relays = true,                      -- a cabinet at every station and where lines join
    Buffers = true,                     -- a buffer stop where a line ends
    Sleepers = true,                    -- a heap of old sleepers near every station
    Platforms = { Enabled = true, Length = 100, Width = 4, Height = 0.95, Lamps = 16, Clock = true, Shelter = true },
    Fences = true,                      -- draw the fences that were planned along the line (World.Fences)
}

local function short(v) return floor(v * 100 + 0.5) / 100 end

--- A list of things under construction: add(kind, x, y, z, yaw, pitch, scale). kinds is what is saved: four numbers for each, or
--- six for a kind that is stretched from one place to the next (pitch and scale come with it).
function W.Things()
    local kinds, count = {}, 0
    local function add(kind, x, y, z, yaw, pitch, scale)
        local list = kinds[kind]
        if not list then list = {} kinds[kind] = list end
        local q = #list
        list[q + 1], list[q + 2], list[q + 3], list[q + 4] = short(x), short(y), short(z), floor(yaw % 360 * 10 + 0.5) / 10
        if scale then list[q + 5], list[q + 6] = floor(pitch * 10 + 0.5) / 10, floor(scale * 1000 + 0.5) / 1000 end
        count = count + 1
    end
    return add, kinds, function() return count end
end

-- from one place to the next, for a model that lies along +x and is long metres
local function between(add, kind, a, b, long)
    local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local flat = sqrt(dx * dx + dz * dz)
    add(kind, a[1], a[2], a[3], deg(atan2(dx, dz)) - 90, deg(atan2(dy, flat)), sqrt(flat * flat + dy * dy) / long)
end

--- A portal at both ends of every roof, with walls along the cutting before it unless the next tunnel begins there.
function W.Portals(lines, add)
    local count = 0
    for _, line in ipairs(lines) do
        local all = {}
        for _, s in ipairs(line.stretches) do for _, r in ipairs(s.roofs or {}) do all[#all + 1] = r end end
        table.sort(all, function(a, b) return a.from < b.from end)
        for i, r in ipairs(all) do
            for _, e in ipairs({ { r.first, i > 1 and r.from - all[i - 1].to or 99 }, { r.last, all[i + 1] and all[i + 1].from - r.to or 99 } }) do
                local p = e[1]
                add('Portal', p.x, p.y, p.z, p.yaw)
                if e[2] > 22 then add('Wings', p.x, p.y, p.z, p.yaw) end
                count = count + 1
            end
        end
    end
    return count
end

--- Everything along the lines of a plan. set: W.Dressing; see: { height(x, z), free(x, z, room): no road, water or town there }.
--- road(x, z, room): a road there? Gives { signals = { { x, y, z, guard } }, guards = { { y, radius, spots = { x, z, ... } } },
--- platforms = { ... } } and a count per kind. A guard is a row of circles along the line: a train in one of them makes it busy.
function W.Dress(plan, set, see, add)
    local out, told = { signals = {}, guards = {}, platforms = {} }, { posts = 0, poles = 0, boards = 0, panels = 0 }
    -- all rails, in squares: the lines, the straights of the stations, the passing loops
    local cells, cell = {}, 32
    local function rail(x, z)
        local key = floor(x / cell) * 65536 + floor(z / cell)
        local list = cells[key]
        if not list then list = {} cells[key] = list end
        local q = #list
        list[q + 1], list[q + 2] = x, z
    end
    for _, l in ipairs(plan.lines) do for i = 1, #l.places, 4 do rail(l.places[i], l.places[i + 2]) end end
    for _, s in ipairs(plan.stations) do
        for m = 0, s.length, 2 do rail(s.x + sin(rad(s.yaw)) * m, s.z + cos(rad(s.yaw)) * m) end
        if s.siding and s.siding.places then for i = 1, #s.siding.places, 4 do rail(s.siding.places[i], s.siding.places[i + 2]) end end
    end
    local function toRail(x, z)
        local best, cx, cz = 1e9, floor(x / cell), floor(z / cell)
        for a = cx - 1, cx + 1 do for b = cz - 1, cz + 1 do
            local list = cells[a * 65536 + b]
            if list then for i = 1, #list, 2 do local d = (list[i] - x) ^ 2 + (list[i + 1] - z) ^ 2 if d < best then best = d end end end
        end end
        return sqrt(max(0, best - 1)) -- a place every 2 m: at most 1 m beside the nearest
    end
    local function stands(x, z, room, track) return toRail(x, z) >= max(set.Clear, track or 0) and see.free(x, z, room or 0.6) end

    local function place(l, at)
        local p, n = l.places, max(0, min(#l.places / 4 - 1, at / l.step))
        local i = min(#p / 4 - 2, floor(n))
        local q, part = i * 4, n - i
        return p[q + 1] + (p[q + 5] - p[q + 1]) * part, p[q + 2] + (p[q + 6] - p[q + 2]) * part, p[q + 3] + (p[q + 7] - p[q + 3]) * part, p[q + 4] + ((p[q + 8] - p[q + 4] + 540) % 360 - 180) * part
    end
    local function beside(l, at, aside) local x, y, z, yaw = place(l, at) return x + cos(rad(yaw)) * aside, y, z - sin(rad(yaw)) * aside, yaw end
    local function length(l) return (#l.places / 4 - 1) * l.step end
    -- on land: not on a bridge or in a tunnel, nor so near to one
    local function land(l, at, room)
        for _, s in ipairs(l.stretches) do if (s.kind == 'bridge' or s.kind == 'tunnel') and at > s.from - room and at < s.to + room then return false end end
        return true
    end
    local function crossing(l, at) local best = 1e9 for _, c in ipairs(l.crossings) do if c.level then best = min(best, abs(c.at - at)) end end return best end
    -- something for who rides one way (1 or -1), on their right, about there: a bit nearer to them when there is no room
    local function facing(l, at, way, kind, tries)
        for more = 0, (tries or 6) * 10, 10 do
            local a = at - way * more
            if a > 4 and a < length(l) - 4 and land(l, a, 4) and crossing(l, a) > 14 then
                local x, y, z, yaw = beside(l, a, way * 3.5)
                local h = see.height(x, z)
                if h and abs(h - y) < 1.6 and stands(x, z) then
                    add(kind, x, h, z, yaw + (way < 0 and 180 or 0))
                    return { x = x, y = h, z = z, yaw = (yaw + (way < 0 and 180 or 0)) % 360, at = a }
                end
            end
        end
        return nil
    end

    for _, l in ipairs(plan.lines) do
        local whole = length(l)
        if set.Whistle > 0 then
            for _, c in ipairs(l.crossings) do if c.level then for _, way in ipairs({ 1, -1 }) do
                if facing(l, c.at - way * set.Whistle, way, 'Whistle', 5) then told.boards = told.boards + 1 end
            end end end
        end
        if set.KmPosts > 0 then
            for at = set.KmPosts, whole - 20, set.KmPosts do
                local p = facing(l, at, 1, 'KmPost', 2)
                -- the number of the line, then kilometres over hundreds of metres, to be read from both sides
                if p then
                    told.posts = told.posts + 1
                    local fx, fz = sin(rad(p.yaw)), cos(rad(p.yaw))
                    for _, side in ipairs({ -1, 1 }) do
                        local text = { tostring(floor(at / 1000)), tostring(floor(at / 100) % 10) }
                        for row, t in ipairs(text) do for i = 1, #t do
                            local off = (i - (#t + 1) / 2) * 0.19
                            add('D' .. t:sub(i, i), p.x + fz * off * -side + fx * 0.06 * side, p.y + (row == 1 and 1.65 or 1.28), p.z - fx * off * -side + fz * 0.06 * side, p.yaw + (side > 0 and 180 or 0))
                        end end
                    end
                end
            end
        end
        if set.Poles > 0 then
            local last = nil
            for at = 25, whole - 25, set.Poles do
                local pole = nil
                if land(l, at, 12) and crossing(l, at) > 16 then
                    for _, more in ipairs({ 0, 2.5, 5 }) do
                        local x, y, z, yaw = beside(l, at, set.PoleSide * (set.PoleAway + more))
                        local h = see.height(x, z)
                        if h and abs(h - y) < 9 and stands(x, z, 1.5, set.Clear + 1) then pole = { x, h, z, yaw } break end
                    end
                end
                if pole then
                    add('Pole', pole[1], pole[2], pole[3], pole[4])
                    told.poles = told.poles + 1
                    -- the wires hang between two that follow each other, also over a road
                    if last and at - last.at <= set.Poles * 2 + 1 then between(add, 'Wire', { last[1], last[2] + 6.23, last[3] }, { pole[1], pole[2] + 6.23, pole[3] }, 1) end
                    last = pole
                    last.at = at
                elseif last and at - last.at > set.Poles * 2 or not land(l, at, 0) then last = nil end
            end
        end
        if set.Fences then
            for _, f in ipairs(l.fences or {}) do
                local every, was = 8, nil
                for i, away in ipairs(f.away) do
                    local x, _, z = beside(l, min(whole, f.from + (i - 1) * every), f.side * away)
                    local h = see.height(x, z)
                    local at = h and stands(x, z, 0.5) and { x, h, z } or nil
                    if at and was and abs(at[2] - was[2]) < 5 then between(add, f.kind == 'wire' and 'FenceWire' or 'FenceOld', was, at, 8) told.panels = told.panels + 1 end
                    was = at
                end
            end
        end
        if set.Buffers and not l.link and not plan.closed then
            -- the first and the last station of an open line: nobody comes from beyond
            for _, s in ipairs(plan.stations) do if not s.link then
                local before, after = false, false
                for _, o in ipairs(plan.lines) do if not o.link then before, after = before or o.to == s.id, after or o.from == s.id end end
                if l.from == s.id and not before then add('Buffer', s.x, s.y, s.z, s.yaw + 180) end
                if l.to == s.id and not after then add('Buffer', s.x + sin(rad(s.yaw)) * s.length, s.y, s.z + cos(rad(s.yaw)) * s.length, s.yaw) end
            end end
        end
        if set.Buffers and l.link then
            local n = #l.places
            if not l.begin then add('Buffer', l.places[1], l.places[2], l.places[3], l.places[4] + 180) end
            if not l.finish then add('Buffer', l.places[n - 3], l.places[n - 2], l.places[n - 1], l.places[n]) end
        end
    end

    -- a signal belongs to a guard: a round piece of the world. Is a train in it, then its signals are red.
    local function signal(l, at, way, guard)
        if set.Signals <= 0 then return end
        local p = facing(l, at, way, 'Signal', 8)
        if p then
            local q = #out.signals
            out.signals[q + 1] = { x = short(p.x), y = short(p.y), z = short(p.z), guard = guard }
        end
    end
    -- which line passes there, and where on it: { line, metres, same way }
    local function on(x, z, yaw, reach)
        local best, found = reach * reach, nil
        for _, l in ipairs(plan.lines) do for i = 1, #l.places, 4 do
            local d = (l.places[i] - x) ^ 2 + (l.places[i + 2] - z) ^ 2
            if d < best then best, found = d, { l, (i - 1) / 4 * l.step, cos(rad(l.places[i + 3] - yaw)) > 0 and 1 or -1 } end
        end end
        return found
    end
    local own = {} for k, v in pairs(W.Dressing.Platforms) do own[k] = v end
    if type(set.Platforms) == 'table' then for k, v in pairs(set.Platforms) do own[k] = v end end
    if set.Platforms == false then own.Enabled = false end
    for _, s in ipairs(plan.stations) do
        local dx, dz, side = sin(rad(s.yaw)), cos(rad(s.yaw)), s.siding and -s.siding.side or s.side or 1
        local rx, rz = dz * side, -dx * side
        local function P(m, off) return s.x + dx * m + rx * off, s.z + dz * m + rz * off end
        local guard = #out.guards + 1
        local spots, pieces = {}, max(1, ceil(s.length / 50))
        for i = 0, pieces do local x, z = P(s.length * i / pieces, 0) local q = #spots spots[q + 1], spots[q + 2] = short(x), short(z) end
        out.guards[guard] = { y = s.y, radius = 40, spots = spots }
        for _, way in ipairs({ 1, -1 }) do
            local x, z = P(way > 0 and -set.Signals or s.length + set.Signals, 0)
            local l = on(x, z, s.yaw + (way < 0 and 180 or 0), 40)
            if l then signal(l[1], l[2], l[3], guard) end
        end
        local long = min(own.Length, s.length - 50)
        local from, faces = (s.length - long) / 2, s.yaw + (side > 0 and 90 or -90) -- the front of a model looks to the track
        -- a road that comes through takes a part of it: the longest piece that is left, with 3 m of steps at both ends
        local best, begin = 0, nil
        for m = from - 3, from + long + 4 do
            local clear = m <= from + long + 3
            for _, off in ipairs({ 2.2, 2.2 + own.Width / 2, 2.2 + own.Width }) do local x, z = P(m, off) if see.road(x, z, 1) then clear = false end end
            if clear then begin = begin or m elseif begin then
                if m - 1 - begin > best then best, from = m - 1 - begin, begin + 3 end
                begin = nil
            end
        end
        long = floor(best - 6)
        if own.Enabled and long >= 20 then
            out.platforms[#out.platforms + 1] = { x = s.x, y = s.y, z = s.z, yaw = s.yaw, side = side, from = from, to = from + long, width = own.Width, height = own.Height, station = s.id }
            local top, back = s.y + own.Height, 2.2 + own.Width
            local function put(kind, m, off, turn) local x, z = P(m, off) add(kind, x, top, z, faces + (turn or 0)) end
            if own.Lamps > 0 then
                local n = max(2, floor(long / own.Lamps + 0.5))
                for i = 0, n - 1 do put('Lamp', from + long * (i + 0.5) / n, back - 0.7) end
            end
            local mid = from + long / 2
            if own.Shelter then put('Shelter', mid - 6, back - 1.15) end
            put('Bench', mid - long * 0.3, back - 0.7) put('Bench', mid + long * 0.3, back - 0.7)
            if own.Clock then
                local m = mid + 5
                put('Clock', m, back - 1.2)
                -- two hands on both faces: the faces look along the platform
                local cx, cz = P(m, back - 1.2)
                for _, way in ipairs({ -1, 1 }) do
                    local x, z = cx + dx * way * 0.125, cz + dz * way * 0.125
                    add('HandH', x, top + 3.2, z, s.yaw + (way > 0 and 180 or 0)) add('HandM', x, top + 3.2, z, s.yaw + (way > 0 and 180 or 0))
                end
            end
        end
        if set.Relays then
            for _, m in ipairs({ s.length - 12, 12, s.length + 15 }) do
                local x, z = P(m, 4.6)
                if stands(x, z, 1) then add('Relay', x, see.height(x, z) or s.y, z, faces + 180) break end
            end
        end
        if set.Sleepers then
            for _, m in ipairs({ -22, s.length + 24, -40, s.length + 45 }) do
                local x, z = P(m, 5.5)
                local h = see.height(x, z)
                if h and abs(h - s.y) < 1.2 and stands(x, z, 2, set.Clear + 1.2) then add('Sleepers', x, h, z, s.yaw + 83) break end
            end
        end
    end
    -- where lines join: the switches of one joint are one guard, with a signal on every line that comes to it
    local joints = {}
    for _, l in ipairs(plan.lines) do if l.link then for _, e in ipairs({ { l.begin, -1 }, { l.finish, 1 } }) do
        local j = e[1] and plan.junctions and plan.junctions[e[1][1]]
        if j then
            local first, low, high, main, spots = nil, 1e9, -1e9, nil, {}
            for n, o in ipairs(plan.junctions) do if (o.x - j.x) ^ 2 + (o.z - j.z) ^ 2 < 700 ^ 2 then
                first = first or n
                spots[#spots + 1] = short(o.x) spots[#spots + 1] = short(o.z)
                if o.line then main, low, high = o.line, min(low, o.at), max(high, o.at) end
            end end
            local guard, fresh = joints[first], false
            if not guard then
                guard, fresh = #out.guards + 1, true
                joints[first] = guard
                out.guards[guard] = { y = j.y, radius = 40, spots = spots }
            end
            -- a short line between two switches of the same joint is a part of what is guarded; it has no signal of its own
            local o = l.begin and l.finish and plan.junctions[(e[2] < 0 and l.finish or l.begin)[1]]
            if o and (o.x - j.x) ^ 2 + (o.z - j.z) ^ 2 < 700 ^ 2 and length(l) < 1500 then
                if e[2] < 0 then for at = 50, length(l) - 25, 50 do local x, _, z = place(l, at) spots = out.guards[guard].spots spots[#spots + 1] = short(x) spots[#spots + 1] = short(z) end end
            else signal(l, e[2] < 0 and set.Signals or length(l) - set.Signals, e[2], guard) end
            if fresh and high - low < 1500 then for _, o in ipairs(plan.lines) do if o.id == main then
                spots = out.guards[guard].spots
                for at = low + 50, high - 25, 50 do local x, _, z = place(o, at) spots[#spots + 1] = short(x) spots[#spots + 1] = short(z) end
                signal(o, low - set.Signals, 1, guard) signal(o, high + set.Signals, -1, guard)
            end end end
            if set.Relays and fresh then
                local rx, rz = j.x + cos(rad(j.yaw)) * 4.8, j.z - sin(rad(j.yaw)) * 4.8
                if not stands(rx, rz, 1) then rx, rz = j.x - cos(rad(j.yaw)) * 4.8, j.z + sin(rad(j.yaw)) * 4.8 end
                if stands(rx, rz, 1) then add('Relay', rx, see.height(rx, rz) or j.y, rz, j.yaw + 90) end
            end
        end
    end end end
    return out, told
end

AddWorldStep('ground', function(w)
    local settings = type(Config) == 'table' and type(Config.World) == 'table' and Config.World or {}
    local plan = settings.Enabled == true and w:load('rails')
    if type(plan) ~= 'table' then return end
    local add, kinds = W.Things()
    local own = nil
    if type(settings.Track) == 'table' then own = settings.Track.Tunnels end
    if own ~= false and not (type(own) == 'table' and own.Portals == false) then
        local n = W.Portals(plan.lines, add)
        if n > 0 then print(('railway: %d tunnel portals'):format(n)) end
    end
    local set = {} for k, v in pairs(W.Dressing) do set[k] = v end
    for k, v in pairs(type(settings.Dressing) == 'table' and settings.Dressing or {}) do set[k] = v end
    local out = { version = 1, kinds = kinds }
    if settings.Dressing ~= false and set.Enabled then
        local pieces, tiles = W.CutRoads(w.laid and w:laid() or {}, w:roads()), {}
        for _, t in ipairs(w:towns()) do for i = 1, #t.tiles, 2 do tiles[#tiles + 1] = { t.tiles[i], t.tiles[i + 1] } end end
        -- the roads in squares of 128 m: asked for tens of thousands of places
        local squares = {}
        for _, p in ipairs(pieces) do for a = floor((p.x0 - 30) / 128), floor((p.x1 + 30) / 128) do for b = floor((p.z0 - 30) / 128), floor((p.z1 + 30) / 128) do
            local key = a * 65536 + b
            squares[key] = squares[key] or {}
            table.insert(squares[key], p)
        end end end
        local function near(x, z) return squares[floor(x / 128) * 65536 + floor(z / 128)] end
        local see = {
            road = function(x, z, room) local list = near(x, z) return list ~= nil and W.ToRoad(x, z, list) < room end,
            height = function(x, z) if abs(x) < w.size / 2 - 4 and abs(z) < w.size / 2 - 4 then return w:height(x, z) end end,
            free = function(x, z, room)
                for _, t in ipairs(tiles) do if x > t[1] - room and x < t[1] + 150 + room and z > t[2] - room and z < t[2] + 150 + room then return false end end
                local list = near(x, z)
                if list and W.ToRoad(x, z, list) < room + 0.4 then return false end
                local wet = w:water(x, z)
                return wet == nil or wet < w:height(x, z)
            end,
        }
        local more, told = W.Dress(plan, set, see, add)
        for k, v in pairs(more) do out[k] = v end
        for _, p in ipairs(out.platforms) do -- with its steps at both ends
            local dx, dz, off = sin(rad(p.yaw)), cos(rad(p.yaw)), (2.2 + p.width / 2) * p.side
            local function at(m) return p.x + dx * m + dz * off, p.z + dz * m - dx * off end
            local ax, az = at(p.from - 3) local bx, bz = at(p.to + 3)
            W.KeepClear(w, { ax, p.y, az, bx, p.y, bz }, p.width + 2, 4)
        end
        print(('railway: beside it %d signals, %d posts with the distance, %d boards, %d poles, %d platforms, %.1f km of fence'):format(#out.signals, told.posts, told.boards, told.poles, #out.platforms, told.panels * 8 / 1000))
    end
    w:save('railside', out)
end)
