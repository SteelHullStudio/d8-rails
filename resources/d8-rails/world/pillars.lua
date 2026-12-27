-- d8-rails: where a road goes over the line on a bridge of its own, the line keeps away from the pillars. It moves aside there, over so
-- long a piece that it stays an easy bend. Only thinks. w:laid() says where the pillars stand; an older Day8Core does not, and nothing moves.
D8World = D8World or {}
local W = D8World
local sin, cos, rad, deg, floor, ceil, max, min, abs, sqrt = math.sin, math.cos, math.rad, math.deg, math.floor, math.ceil, math.max, math.min, math.abs, math.sqrt

W.Pillars = {
    Pillars = 3.4,                      -- metres from the middle of the track to the middle of a pillar: half a train, half a pillar and some air; false: the line stays
    Aside = 5,                          -- so many metres it moves aside at most
    Bend = 1200,                        -- in no tighter bend than this radius, on top of the bend it has there
    Level = 8,                          -- so many metres before the first pillar it is all the way aside, and as many past the last
    Beside = 14,                        -- where another track lies nearer than this, nothing moves
}

local CELL, NONE = 32, {}

-- how far aside, and how much further with each metre: u goes from 0 (not yet) to 1 (all the way) over long metres
local function shift(u, long)
    if u <= 0 then return 0, 0 elseif u >= 1 then return 1, 0 end
    return u * u * u * (u * (u * 6 - 15) + 10), 30 * u * u * (1 - u) * (1 - u) / long
end

-- the pillars beside a line whose deck hangs over it, in the order it passes them: { s = metres along it, off = metres to the right of it, x, z }
local function beside(line, squares, far)
    local p, step, best, seen, out = line.places, line.step, {}, {}, {}
    for k = 0, #p / 4 - 1 do
        local x, z = p[k * 4 + 1], p[k * 4 + 3]
        for cx = floor((x - far) / CELL), floor((x + far) / CELL) do for cz = floor((z - far) / CELL), floor((z + far) / CELL) do
            for _, one in ipairs(squares[cx * 65536 + cz] or NONE) do
                local d, b = (one.x - x) ^ 2 + (one.z - z) ^ 2, best[one.id]
                if not b then b = { d = 1e9, one = one } best[one.id] = b seen[#seen + 1] = b end
                if d < b.d then b.d, b.k = d, k end
            end
        end end
    end
    for _, b in ipairs(seen) do
        local q, one = b.k * 4, b.one
        local yaw, dx, dz = rad(p[q + 4]), one.x - p[q + 1], one.z - p[q + 3]
        local ahead, off = dx * sin(yaw) + dz * cos(yaw), dx * cos(yaw) - dz * sin(yaw)
        local s, over = b.k * step + ahead, one.top > p[q + 2] + 3
        for _, t in ipairs(line.stretches or NONE) do if t.kind == 'tunnel' and s > t.from and s < t.to then over = false end end     -- they stand on the ground over it
        if over and abs(off) < far and abs(ahead) <= step * 1.5 then out[#out + 1] = { s = s, off = off, x = one.x, z = one.z } end
    end
    table.sort(out, function(a, b) if a.s ~= b.s then return a.s < b.s end if a.off ~= b.off then return a.off < b.off end return a.x < b.x end)
    return out
end

--- Moves the lines of a net aside where a pillar of a road over them stands too near. roads: what w:laid() gives.
--- Changes the places of the lines; returns how many times, and the places where there is no room for it.
function W.PastPillars(net, roads, settings)
    local set, wrong, count, id, squares = {}, {}, 0, 0, {}
    for k, v in pairs(W.Pillars) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    if not set.Pillars then return 0, wrong end
    for _, road in ipairs(roads) do for _, b in ipairs(road.bridges or NONE) do
        local q = b.pillars or NONE
        for i = 1, #q - 1, 2 do
            local at = floor(q[i] / CELL) * 65536 + floor(q[i + 1] / CELL)
            local list = squares[at]
            if not list then list = {} squares[at] = list end
            id = id + 1
            list[#list + 1] = { x = q[i], z = q[i + 1], id = id, top = b.top or 1e9 }
        end
    end end
    if id == 0 then return 0, wrong end

    for _, line in ipairs(net.lines) do
        local p, step, n = line.places, line.step, #line.places / 4 - 1
        local all = beside(line, squares, set.Pillars + set.Aside)
        -- the pillars first to last of all, those of one bridge
        local function pass(first, last)
            local a, z, now = all[first], all[last], 1e9
            for i = first, last do now = min(now, abs(all[i].off)) end
            if now >= set.Pillars then return end
            local from, to = a.s - set.Level, z.s + set.Level
            -- how much of a shift there is at s metres, when it takes long metres to get there and back
            local function part(s, before, after)
                if s < from then return shift((s - from + before) / before, before) end
                local off, more = shift((to + after - s) / after, after)
                return off, -more
            end
            -- the shortest way aside that gives room and brings no other pillar too near; when none is enough, the best there is. It stays on
            -- its own side of every pillar, unless that stands in the middle of it: past the next one may be the bank of the road
            local aside, most, long = 0, now, 0
            for t = 1, floor(set.Aside * 10 + 0.5) do
                local l = sqrt(5.7735 * t / 10 * set.Bend)              -- then the bends of the shift are nowhere tighter
                for way = -1, 1, 2 do
                    local free, d = 1e9, way * t / 10
                    for i, one in ipairs(all) do
                        local own = i >= first and i <= last
                        local off = one.off - d * (own and 1 or part(one.s, l, l))
                        if off * one.off < 0 and abs(one.off) > 1 then free = -1
                        elseif own then free = min(free, abs(off))
                        elseif abs(off) < min(set.Pillars, abs(one.off)) - 0.01 then free = -1 end
                    end
                    if free > most + 0.001 then aside, most, long = d, free, l end
                end
                if most >= set.Pillars then break end
            end
            -- stations and switches stay where they are, and so does a track with another one beside it
            local others, x0, x1, z0, z1, far = {}, 1e9, -1e9, 1e9, -1e9, set.Beside + set.Aside
            for k = max(0, floor((from - long) / step)), min(n, ceil((to + long) / step)) do
                x0, x1, z0, z1 = min(x0, p[k * 4 + 1]), max(x1, p[k * 4 + 1]), min(z0, p[k * 4 + 3]), max(z1, p[k * 4 + 3])
            end
            for _, other in ipairs(net.lines) do if other ~= line then for i = 1, #other.places, 4 do
                local x, y = other.places[i], other.places[i + 2]
                if x > x0 - far and x < x1 + far and y > z0 - far and y < z1 + far then local q = #others others[q + 1], others[q + 2] = x, y end
            end end end
            local function stays(k)
                if k <= 0 or k >= n then return true end
                for _, s in ipairs(line.fixed or NONE) do if (k + 1) * step > s.from and (k - 1) * step < s.to then return true end end
                for i = 1, #others, 2 do if (others[i] - p[k * 4 + 1]) ^ 2 + (others[i + 1] - p[k * 4 + 3]) ^ 2 < set.Beside ^ 2 then return true end end
                return false
            end
            local i, j, before, after, free = floor(from / step), ceil(to / step), 0, 0, aside ~= 0
            for k = i, j do if stays(k) then free = false end end
            while free and before < long and not stays(i) do i, before = i - 1, from - (i - 1) * step end
            while free and after < long and not stays(j) do j, after = j + 1, (j + 1) * step - to end
            before, after = min(long, before), min(long, after)
            if not free or min(before, after) < long * 0.8 then     -- with less room for it, it would be a sharp bend
                wrong[#wrong + 1] = ('the pillars of the road over the line at %d, %d stand %.1f m from the middle of the track'):format(a.x, a.z, now)
                return
            end
            if most < set.Pillars then wrong[#wrong + 1] = ('no more than %.1f m between the track and the pillars of the road over it at %d, %d'):format(most, a.x, a.z) end
            for k = max(0, ceil((from - before) / step)), min(n, floor((to + after) / step)) do
                local q, off, more = k * 4, part(k * step, before, after)
                local yaw = rad(p[q + 4])
                p[q + 1], p[q + 3] = p[q + 1] + cos(yaw) * off * aside, p[q + 3] - sin(yaw) * off * aside
                p[q + 4] = (p[q + 4] + deg(math.atan(more * aside))) % 360
            end
            for _, one in ipairs(all) do one.off = one.off - aside * part(one.s, before, after) end
            count = count + 1
        end
        local first = 1
        for i = 2, #all + 1 do
            if not all[i] or all[i].s - all[i - 1].s > 60 then pass(first, i - 1) first = i end
        end
    end
    return count, wrong
end
