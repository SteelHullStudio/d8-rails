-- d8-rails: places where the line goes over the roads. On chosen spots between two stations it climbs a low bank with an
-- opening, so that a road goes underneath and no train meets it. Only thinks; the shaping and the strips are in rails.lua.
D8World = D8World or {}
local W = D8World
local sin, cos, rad, floor, max, min, abs, sqrt = math.sin, math.cos, math.rad, math.floor, math.max, math.min, math.abs, math.sqrt

W.Underpasses = {
    Enabled = true,
    Every = 800,                        -- metres between two of them, about
    Rise = 6.5,                         -- from the road to the rails: what drives there and the bridge itself fit in it
    Opening = 56,                       -- metres of bridge, with the slopes of the bank under both ends
    Grade = 0.03, Slopes = { 0.02, 0.025, 0.03 }, -- the steepest the line may get, and how it climbs: the first that fits
    Steep = 0.04,                       -- as steep as it may get to come over a highway that is there already, when nothing flatter fits: better than a train across it
    Rounding = 100,                     -- metres in which a slope changes
    Earth = 60000,                      -- the most cubic metres one may take; dearer places get none
    Reach = 900,                        -- so near to one no road crosses on the level: it goes to the underpass
    Free = 500,                         -- none so near to where a drawn highway crosses: there is a viaduct or a bridge there already
    Beside = 17,                        -- metres of bridge past both edges of a highway
    Scrap = 40,                         -- a piece of bank shorter than this between that bridge and another one is not made
    Low = 3,                            -- where the foot of a bank would lie on a highway there is a bridge instead, when the rails are so high over the ground; lower the bank gets steeper
    Wall = 0.15,                        -- the steepest that bank or a cutting beside a highway gets: metres sideways for one metre up or down
    Below = 7.5,                        -- a highway so far above the rails stays: the line goes through a tunnel under it
    Under = 34,                         -- where a road has a bridge of its own over the line: metres that stay free under it, for the slopes of its banks
}

local BED, SIDE, NONE = 6, 1.5, {}
local function volume(h) h = abs(h) return h * (BED + SIDE * h) end

-- the ground in the opening: its highest place, or nil where it is wet
local function under(w, p, i, step)
    local top = -1e9
    local reach = floor(12 / step + 0.5)
    for k = i - reach, i + reach do
        local x, z, h = p[k * 4 + 1], p[k * 4 + 3], rad(p[k * 4 + 4])
        local c, s = cos(h), sin(h)
        for side = -30, 30, 10 do
            if w:water(x + c * side, z - s * side) then return nil end
        end
        for side = -10, 10, 10 do
            local y = w:height(x + c * side, z - s * side)
            if y > top then top = y end
        end
    end
    return top
end

--- Raises the line where a road is to go underneath: changes its places and stretches and gives
--- line.unders = { { at, from, to, rise }, ... } (from, to: the bridge). Returns how many, and the earth they take.
--- over: places where a road is already: { { at, top = height of the road, opening }, ... }. Then only those are raised, and one
--- that does not fit gets the word failed.
function W.Raise(w, line, settings, over)
    local set = {} for k, v in pairs(W.Underpasses) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    if not over then line.unders = {} end
    if not (set.Enabled or over) or #line.places < 80 then return 0, 0 end
    local p, step = line.places, line.step
    local n, flat = #p / 4 - 1, set.Opening / 2
    -- how high the rails lie, the ground under them, and the earth between the two
    local rails, ground, earthwork, shut = {}, {}, {}, {}
    for i = 0, n do
        local q = i * 4
        rails[i], ground[i] = p[q + 2], w:height(p[q + 1], p[q + 3])
        earthwork[i] = volume(rails[i] - ground[i])
    end
    for _, s in ipairs(line.stretches) do
        -- where a road is already, a bridge near it hangs higher too
        if s.kind == 'tunnel' or s.kind == 'bridge' and not over then for i = max(0, floor(s.from / step) - 5), min(n, floor(s.to / step) + 6) do shut[i] = true end end
    end
    for _, s in ipairs(line.fixed or {}) do for i = max(0, floor(s.from / step) - 2), min(n, floor(s.to / step) + 3) do shut[i] = true end end
    local function clear(at) for i = max(0, floor((at - set.Free) / step)), min(n, floor((at + set.Free) / step)) do shut[i] = true end end
    for _, at in ipairs(not over and line.highways or {}) do clear(at) end
    for _, b in ipairs(not over and line.bridged or {}) do clear(b.at) end
    -- the nearest place on either side that stays as it is: a bank ends before it
    local before, after, near = {}, {}, 0
    for k = 0, n do if shut[k] then near = k end before[k] = near end
    near = n
    for k = n, 0, -1 do if shut[k] then near = k end after[k] = near end

    -- What a place costs, and how much the line is lifted there: from the opening it goes down with one slope until it meets
    -- the line that was there, and every change of slope is spread over Rounding metres. This runs for every 20 m of a line and
    -- every slope: no functions are called in its loops, and its tables are used again (a long world has thousands of these).
    local round = max(1, floor(set.Rounding / 2 / step + 0.5))
    local wide, steepest, highest = 2 * round + 1, set.Grade * step * 1.005, set.Rise * 1.7
    local drops, more = {}, {}
    -- how far a bank with its top at peak lies over the line: in more, from place a to place b (there it is on the line again), with
    -- nothing for as far past both as the rounding looks. nil: it would reach a place that stays as it is
    local function bank(i, peak, slope, low, high)
        local drop = drops[slope]
        if not drop then
            drop = {} for d = 0, n do drop[d] = slope * max(0, d * step - 10) end
            drops[slope] = drop
        end
        local a, b, d = i, i + 1, 0
        while true do
            if a <= low then return nil end
            local up = peak - drop[d] - rails[a]
            if not (up > 0) then break end
            more[a] = up
            a, d = a - 1, d + 1
        end
        if d == 0 then return nil end
        d = 1
        while true do
            if b >= high then return nil end
            local up = peak - drop[d] - rails[b]
            if not (up > 0) then break end
            more[b] = up
            b, d = b + 1, d + 1
        end
        for k = a - 2 * round, a do more[k] = 0 end
        for k = b, b + wide do more[k] = 0 end
        return a, b
    end
    local function try(i, need, slope, most)
        local steepest = most and most * step * 1.005 or steepest
        local peak, low, high = need, before[i] + round, after[i] - round
        for again = 1, 4 do
            local a, b = bank(i, peak, slope, low, high)
            if not a then return nil end
            a, b = a - round, b + round
            -- is it high enough in the middle, now that the top is rounded? If not, the top goes up by what is missing
            local sum, least = 0, min(a > i - 3 and rails[i - 3] or 1e9, b < i + 3 and rails[i + 3] or 1e9)
            for k = a, min(b, i + 3) do
                if k >= i - 3 then least = min(least, rails[k] + sum / wide) end
                sum = sum + more[k + round + 1] - more[k - round]
            end
            if least >= need - 0.02 or again == 4 then
                local cost, last = 0, 0
                sum = 0
                for k = a, b do
                    local was, lift = rails[k], sum / wide
                    local y = was + lift
                    local steep = y - rails[k - 1] - last
                    if steep < 0 then steep = -steep end
                    if steep > steepest and steep > abs(was - rails[k - 1]) + 1e-6 then return nil end
                    local h = y - ground[k]
                    if lift > 0.1 and h > highest and not over then return nil end
                    if h < 0 then h = -h end
                    cost = cost + (h * (BED + SIDE * h) - earthwork[k]) * step
                    last = lift
                    sum = sum + more[k + round + 1] - more[k - round]
                end
                return { i = i, a = a, b = b, cost = cost, peak = peak, slope = slope }
            end
            peak = peak + need - least
        end
    end
    local function lift(c)
        bank(c.i, c.peak, c.slope, -1, n + 1)
        local sum = 0
        for k = c.a, c.b do
            p[k * 4 + 2] = p[k * 4 + 2] + sum / wide
            sum = sum + more[k + round + 1] - more[k - round]
        end
    end
    local list = {}
    local jump = max(1, floor(20 / step + 0.5))
    for _, o in ipairs(over or {}) do
        local i, need, one = floor(o.at / step + 0.5), o.top + set.Rise, nil
        if i > 3 and i < n - 3 then
            for _, g in ipairs(set.Slopes) do one = one or try(i, need, g) end
            for _, g in ipairs({ set.Grade, (set.Grade + set.Steep) / 2, set.Steep }) do one = one or try(i, need, g, set.Steep) end
            -- high enough already: only the opening
            if not one and p[i * 4 + 2] >= need - 0.02 and not shut[i] then one = { i = i, a = i, b = i, cost = 0 } end
        end
        if one then
            one.rise, one.opening = max(0, need - p[i * 4 + 2]), o.opening
            list[#list + 1] = one
            -- the next road may be so near that it needs less by now
            if one.peak then lift(one) for k = one.a, one.b do rails[k] = p[k * 4 + 2] end end
        else o.failed = true end
    end
    for i = jump, over and 0 or n - jump, jump do
        if i > before[i] + round and i + 1 < after[i] - round then
            local top = under(w, p, i, step)
            local H = top and top + set.Rise - p[i * 4 + 2]
            if H and H > 0.5 then
                for _, g in ipairs(set.Slopes) do
                    local one = try(i, top + set.Rise, g)
                    if one and one.cost <= set.Earth then one.rise = H list[#list + 1] = one break end
                end
            end
        end
    end
    table.sort(list, function(a, b) if a.cost ~= b.cost then return a.cost < b.cost end return a.i < b.i end)
    local want, chosen, earth = over and #list or max(1, floor(line.length / set.Every + 0.5)), {}, 0
    for _, one in ipairs(list) do
        if #chosen >= want then break end
        local free = true
        for _, c in ipairs(chosen) do if one.a <= c.b + 2 and one.b >= c.a - 2 then free = false end end
        if free or over then chosen[#chosen + 1] = one earth = earth + max(0, one.cost) end
    end
    if #chosen == 0 then return 0, 0 end
    table.sort(chosen, function(a, b) return a.i < b.i end)

    -- every step of the line has a kind; those on a bank get a new one
    local kinds, most, wet = {}, {}, {}
    for _, s in ipairs(line.stretches) do for k = floor(s.from / step + 0.5), floor(s.to / step + 0.5) - 1 do kinds[k], most[k], wet[k] = s.road and 'under' or s.kind, s.most, s.water end end
    local function hangs(k) return kinds[k] == 'bridge' or kinds[k] == 'under' end
    for _, c in ipairs(chosen) do
        if c.peak and not over then lift(c) end
        for k = c.a, c.b do
            local up = p[k * 4 + 2] - ground[k]
            if not hangs(k) then kinds[k] = up < -1 and 'cutting' or up > 1 and 'bank' or 'ground' end
            most[k] = abs(up)
        end
        local half = floor((c.opening and c.opening / 2 or flat) / step + 0.5)
        for k = max(0, c.i - half), min(n, c.i + half) - 1 do kinds[k] = 'under' end
        -- a scrap of bank between this opening and the next bridge becomes a part of the bridge
        if over then for way = -1, 1, 2 do
            local edge = way < 0 and c.i - half - 1 or c.i + half
            local k, far = edge, edge + way * floor(set.Scrap / step + 0.5)
            while k ~= far and k >= 0 and k < n and not hangs(k) do k = k + way end
            if hangs(k) then for q = edge, k - way, way do kinds[q] = 'bridge' end end
        end end
        line.unders[#line.unders + 1] = { at = c.i * step, from = (c.i - half) * step, to = (c.i + half) * step, rise = c.rise, place = c.i }
    end
    table.sort(line.unders, function(a, b) return a.at < b.at end)
    local out = {}
    for k = 0, n - 1 do
        local last, road, water = out[#out], kinds[k] == 'under' or nil, wet[k]
        local kind = road and 'bridge' or kinds[k] or 'ground'
        if last and last.kind == kind and (last.road == road or over) then
            last.to, last.most, last.water, last.road = (k + 1) * step, max(last.most, most[k] or 0), last.water or water, last.road or road
        else out[#out + 1] = { kind = kind, from = k * step, to = (k + 1) * step, most = most[k] or 0, road = road, water = water } end
    end
    out[#out].to = line.length
    line.stretches = out
    return #chosen, earth
end

--- Where a line crosses roads: { { at, x, z, sin = of the angle between them, y = height of the road, road }, ... }. A road has a
--- line of size numbers a point: 3 (x, y, z) or 2 (x, z).
function W.Meets(line, roads, size)
    local out, p, cell, squares = {}, line.places, 64, {}
    local x0, x1, z0, z1 = 1e9, -1e9, 1e9, -1e9
    local at, list, count = nil, nil, 0
    for i = 1, #p - 7, 4 do
        local x, z = p[i], p[i + 2]
        local k = floor(x / cell) * 65536 + floor(z / cell)
        if k ~= at then
            at, list = k, squares[k]
            if list then count = #list else list, count = {}, 0 squares[k] = list end
        end
        count = count + 1
        list[count] = i
        if x < x0 then x0 = x end if x > x1 then x1 = x end
        if z < z0 then z0 = z end if z > z1 then z1 = z end
    end
    -- most of a long road is nowhere near this line: a piece that lies past one of its sides cannot meet it
    local past = 16 + line.step
    x0, x1, z0, z1 = x0 - past, x1 + past, z0 - past, z1 + past
    for _, road in ipairs(roads) do
        local q = road.line
        local ax, az, bx, bz = nil, nil, q[1], q[size]
        for j = 1, #q - 2 * size + 1, size do
            ax, az, bx, bz = bx, bz, q[j + size], q[j + 2 * size - 1]
            if not (ax < x0 and bx < x0 or ax > x1 and bx > x1 or az < z0 and bz < z0 or az > z1 and bz > z1) then
                local dx, dz = bx - ax, bz - az
                for cx = floor(min(ax, bx) / cell) - 1, floor(max(ax, bx) / cell) + 1 do for cz = floor(min(az, bz) / cell) - 1, floor(max(az, bz) / cell) + 1 do
                    for _, i in ipairs(squares[cx * 65536 + cz] or NONE) do
                        local ex, ez = p[i + 4] - p[i], p[i + 6] - p[i + 2]
                        local d = dx * ez - dz * ex
                        if abs(d) > 1e-6 then
                            local t, s = ((p[i] - ax) * ez - (p[i + 2] - az) * ex) / d, ((p[i] - ax) * dz - (p[i + 2] - az) * dx) / d
                            if t >= 0 and t < 1 and s >= 0 and s < 1 then
                                out[#out + 1] = { at = ((i - 1) / 4 + s) * line.step, x = ax + dx * t, z = az + dz * t, y = size == 3 and q[j + 1] + (q[j + 4] - q[j + 1]) * t or nil,
                                    sin = min(1, abs(d) / sqrt((dx * dx + dz * dz) * (ex * ex + ez * ez))), road = road }
                            end
                        end
                    end
                end end
            end
        end
    end
    return out
end

--- The roads that were drawn for this world, as they lie there. An older Day8Core has none.
function W.Laid(w) return w.laid and w:laid() or {} end

--- A piece of the line, from and to in metres, becomes of another kind. join: it is one with what is of that kind beside it.
function W.Piece(line, from, to, kind, most, join)
    local out = {}
    for _, s in ipairs(line.stretches) do
        local function part(a, b) if b - a > 0.5 then local t = {} for k, v in pairs(s) do t[k] = v end t.from, t.to = a, b out[#out + 1] = t end end
        if s.to <= from or s.from >= to then out[#out + 1] = s
        else
            part(s.from, from)
            if s.from <= from then out[#out + 1] = { kind = kind, from = from, to = to, most = most } end
            part(to, s.to)
        end
    end
    if join then
        local one = {}
        for _, s in ipairs(out) do
            local last = one[#one]
            if last and last.kind == kind and s.kind == kind then
                last.to, last.most, last.road, last.water = s.to, max(last.most or 0, s.most or 0), last.road or s.road, last.water or s.water
            else one[#one + 1] = s end
        end
        out = one
    end
    line.stretches = out
end

--- Which highways of the drawing the lines will not get over or under, as far as can be said before the roads are there: how many.
function W.Stuck(w, net, drawn, settings)
    local set, stuck = {}, 0
    for k, v in pairs(W.Underpasses) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    for _, line in ipairs(net.lines) do
        local over = {}
        for _, m in ipairs(W.Meets(line, drawn.highways, 2)) do
            local top, own = w:height(m.x, m.z), false
            for _, o in ipairs(drawn.over or {}) do if (o.x - m.x) ^ 2 + (o.z - m.z) ^ 2 < 150 ^ 2 then own = true end end      -- there the highway has a bridge
            if not own and top - line.places[floor(m.at / line.step + 0.5) * 4 + 2] < set.Below then
                over[#over + 1] = { at = m.at, top = top, opening = (m.road.width + 2 * set.Beside) / max(0.5, m.sin), x = m.x, z = m.z }
            end
        end
        if #over > 0 then
            local trial = { step = line.step, length = line.length, fixed = line.fixed, unders = {}, places = {}, stretches = {} }
            for i, v in ipairs(line.places) do trial.places[i] = v end
            for i, s in ipairs(line.stretches) do trial.stretches[i] = s end
            W.Raise(w, trial, settings, over)
            for _, o in ipairs(over) do if o.failed then stuck = stuck + 1 end end
        end
    end
    return stuck
end

-- a piece of the line gets steep sides: metres sideways for one metre up or down
local function steepen(line, from, to, side)
    local out = {}
    for _, s in ipairs(line.stretches) do
        local function part(a, b, steep)
            if b - a < 0.5 then return end
            local t = {} for k, v in pairs(s) do t[k] = v end
            t.from, t.to, t.steep = a, b, steep
            out[#out + 1] = t
        end
        if s.to <= from or s.from >= to or s.kind == 'bridge' or s.kind == 'tunnel' then out[#out + 1] = s
        else
            part(s.from, from, s.steep)
            part(max(s.from, from), min(s.to, to), side)
            part(to, s.to, s.steep)
        end
    end
    line.stretches = out
end

--- A highway may run so near to a line that the foot of its bank would lie on the road, or its cutting would take the ground from
--- under it. High over the land the line goes on over a bridge there, elsewhere its bank or cutting gets as steep as it takes.
--- roads: { { line = { x, y, z, ... }, width }, ... }. Changes line.stretches, returns how many metres became bridge and how many steep.
function W.Narrow(w, line, roads, set)
    local p, step, cell, squares = line.places, line.step, 64, nil
    local n, hit, wall, long, steep = #p / 4 - 1, {}, {}, 0, 0
    for _, s in ipairs(line.stretches) do if s.kind ~= 'bridge' and s.kind ~= 'tunnel' then
        if not squares then
            squares = {}
            for _, road in ipairs(roads) do
                local q, half = road.line, road.width / 2
                for j = 1, #q - 5, 3 do
                    local one, hangs = { q[j], q[j + 1], q[j + 2], q[j + 3] - q[j], q[j + 4] - q[j + 1], q[j + 5] - q[j + 2], half }, false
                    -- where the road has a bridge of its own there is no ground of it
                    for _, b in ipairs(road.bridges or {}) do
                        if b.from and ((b.from.x + b.to.x) / 2 - one[1] - one[4] / 2) ^ 2 + ((b.from.z + b.to.z) / 2 - one[3] - one[6] / 2) ^ 2 < (b.length / 2 + 2) ^ 2 then hangs = true end
                    end
                    if not hangs then for cx = floor(min(q[j], q[j + 3]) / cell), floor(max(q[j], q[j + 3]) / cell) do for cz = floor(min(q[j + 2], q[j + 5]) / cell), floor(max(q[j + 2], q[j + 5]) / cell) do
                        local at = cx * 65536 + cz
                        local list = squares[at]
                        if not list then list = {} squares[at] = list end
                        list[#list + 1] = one
                    end end end
                end
            end
        end
        for k = max(0, math.ceil(s.from / step)), min(n, floor(s.to / step)) do
            local x, y, z, high = p[k * 4 + 1], p[k * 4 + 2], p[k * 4 + 3], nil
            for cx = floor((x - 40) / cell), floor((x + 40) / cell) do for cz = floor((z - 40) / cell), floor((z + 40) / cell) do
                for _, r in ipairs(squares[cx * 65536 + cz] or NONE) do
                    local size = r[4] * r[4] + r[6] * r[6]
                    local t = size > 0 and max(0, min(1, ((x - r[1]) * r[4] + (z - r[3]) * r[6]) / size)) or 0
                    local dx, dz, up = r[1] + r[4] * t - x, r[3] + r[6] * t - z, y - r[2] - r[5] * t
                    if up > 1 or up < -1 then
                        -- metres from the bed to the edge of the road, and what the slope between them needs
                        local room = sqrt(dx * dx + dz * dz) - r[7] - BED / 2
                        if room < SIDE * abs(up) + 1 then
                            high = high or y - w:height(x, z)
                            if up > 2 and high >= set.Low then hit[k] = true
                            else wall[k] = min(wall[k] or SIDE, max(set.Wall, (room - 1) / abs(up))) end
                        end
                    end
                end
            end end
        end
    end end
    -- one bridge for places near each other, a little longer than the foot of the bank needs
    local from, last = nil, nil
    local function make()
        -- at least so long that it stays: a shorter dry bridge becomes a bank again
        local more = max(2, math.ceil((W.Bridges.Shortest + 4 - (last - from) * step) / 2 / step))
        local a, b = max(0, from - more) * step, min(n, last + more) * step
        for _, s in ipairs(line.stretches) do
            if s.kind == 'bridge' then
                if s.to <= a and a - s.to < set.Scrap then a = s.to end
                if s.from >= b and s.from - b < set.Scrap then b = s.from end
            end
        end
        long = long + b - a
        W.Piece(line, a, b, 'bridge', nil, true)
    end
    for k = 0, n do if hit[k] then
        if from and (k - last) * step > set.Scrap then make() from = nil end
        from, last = from or k, k
    end end
    if from then make() end
    -- the same for the steep pieces, each as steep as its narrowest place asks
    from, last = nil, nil
    local side = SIDE
    local function sides()
        local a, b = max(0, from - 2) * step, min(n, last + 2) * step
        steep = steep + b - a
        steepen(line, a, b, side)
    end
    for k = 0, n do if wall[k] then
        if from and (k - last) * step > 16 then sides() from, side = nil, SIDE end
        from, last, side = from or k, k, min(side, wall[k])
    end end
    if from then sides() end
    return long, steep
end

--- No train crosses a highway on the level: the line goes over it on a viaduct, or under it where the road lies high enough. Returns how many, why one got neither,
--- how many metres of viaduct there are because the foot of a bank would lie on one, and how many metres of bank and cutting are steeper for that.
--- every: metres between two values of line.beside.
function W.OverHighways(w, net, settings, every)
    local set, count, wrong, long, steep = {}, 0, {}, 0, 0
    for k, v in pairs(W.Underpasses) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    local highways = {}
    for _, road in ipairs(W.Laid(w)) do if road.kind == 'highway' then highways[#highways + 1] = road end end
    for _, line in ipairs(net.lines) do
        local over = {}
        for _, m in ipairs(W.Meets(line, highways, 3)) do
            local k = floor(m.at / line.step + 0.5)
            local below = m.y - line.places[k * 4 + 2]
            -- a road that has its own bridge here needs nothing of the line
            for _, b in ipairs(m.road.bridges or {}) do
                if b.from and ((b.from.x + b.to.x) / 2 - m.x) ^ 2 + ((b.from.z + b.to.z) / 2 - m.z) ^ 2 < (b.length / 2 + 2) ^ 2 and below > 5 then below = nil count = count + 1 break end
            end
            if below and below >= set.Below then
                -- as long as the bank of the road over it is higher than the arch
                local half = (m.road.width / 2 + 2 * (below - 6) + 9) / max(0.5, m.sin)
                local a, b = max(0, floor((m.at - half) / line.step)) * line.step, math.ceil((m.at + half) / line.step) * line.step
                W.Piece(line, a, min(b, line.length), 'tunnel', below)
                below, count = nil, count + 1
            end
            if below then
            over[#over + 1] = { at = m.at, top = m.y, opening = (m.road.width + 2 * set.Beside) / max(0.5, m.sin), x = m.x, z = m.z }
            end
        end
        if #over > 0 then
            local p, was = line.places, {}
            for i = 2, #p, 4 do was[i] = p[i] end
            count = count + W.Raise(w, line, settings, over)
            -- the ground beside a line that is higher now lies further below it
            for _, side in ipairs(line.beside and { line.beside[-1], line.beside[1] } or {}) do
                for i = 1, #side do local k = min(floor((i - 1) * every / line.step + 0.5), #p / 4 - 1) * 4 + 2 side[i] = side[i] - (p[k] - was[k]) end
            end
            for _, o in ipairs(over) do if o.failed then wrong[#wrong + 1] = ('no room for a viaduct over the highway at %d, %d'):format(o.x, o.z) end end
        end
        if #highways > 0 then
            local bridge, bank = W.Narrow(w, line, highways, set)
            long, steep = long + bridge, steep + bank
        end
    end
    return count, wrong, long, steep
end

--- Bridges that make no sense become a bank, so that the track lies on the ground there and the ground does not come up
--- through it: a short one over a dry dip, and, once the roads are there (roads = true), an opening without a road
--- that the land around it has filled for a part. Changes line.stretches; returns how many.
W.Bridges = {
    Shortest = 24,                      -- metres: a dry bridge without a road under it is at least so long
    Room = 4.5,                         -- metres from the ground to the rails an opening without a road needs to stay
}

function W.Tidy(w, line, roads)
    local set, p, step = W.Bridges, line.places, line.step
    local gone, out = 0, {}
    for _, s in ipairs(line.stretches) do
        local useless = false
        if s.kind == 'bridge' and not s.water then
            if not s.road then
                useless = s.to - s.from < set.Shortest
            elseif roads then
                useless = true
                for _, c in ipairs(line.crossings or {}) do if not c.level and c.over > 0 and c.at > s.from and c.at < s.to then useless = false end end
                if useless then
                    local mid, room = floor((s.from + s.to) / 2 / step + 0.5), 1e9
                    for i = max(0, mid - 1), min(#p / 4 - 1, mid + 1) do room = min(room, p[i * 4 + 2] - w:height(p[i * 4 + 1], p[i * 4 + 3])) end
                    useless = room < set.Room
                end
            end
        end
        if useless then
            gone = gone + 1
            for i = #(line.unders or {}), 1, -1 do local at = line.unders[i].at if at > s.from and at < s.to then table.remove(line.unders, i) end end
            s = { kind = 'bank', from = s.from, to = s.to, most = s.most }
        end
        local last = out[#out]
        if last and last.kind == 'bank' and s.kind == 'bank' then last.to, last.most = s.to, max(last.most, s.most) else out[#out + 1] = s end
    end
    line.stretches = out
    return gone
end

--- Asks the generator for the strip of a line between from and to (metres): roads go through the openings, and on the level
--- only further away. every: metres between two level crossings at most.
function W.KeepRoads(w, line, from, to, width, every, settings)
    local set = {} for k, v in pairs(W.Underpasses) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    local p, step, n = line.places, line.step, #line.places / 4 - 1
    local wide = max(width, BED + 2 * SIDE * set.Rise + 4)
    local function keep(a, b, options, y)
        local t, q = {}, 0
        for i = max(0, floor(max(a, from) / step + 0.5)), min(n, floor(min(b, to) / step + 0.5)) do
            local x, z = p[i * 4 + 1], p[i * 4 + 3]
            t[q + 1], t[q + 2], t[q + 3] = x, y and y(i, x, z) or p[i * 4 + 2], z
            q = q + 3
        end
        if q >= 6 then options.line = t w:keep(options) end
    end
    local over = {}
    for _, at in ipairs(line.highways or {}) do over[#over + 1] = { at = at } end
    for _, b in ipairs(line.bridged or {}) do over[#over + 1] = b end
    table.sort(over, function(a, b) return a.at < b.at end)
    -- a piece of the strip. Where a highway comes it never crosses on the level: it does not get the height of the line there,
    -- and where the road has a bridge of its own there is room for that (an older Day8Core has none: the road lies as the ground does)
    local function free(a, b, options)
        for _, h in ipairs(over) do
            if h.at + 40 > a and h.at - 40 < b then
                if h.at - 40 > a then keep(a, h.at - 40, options) end
                keep(max(a, h.at - 40), min(b, h.at + 40), { width = h.kind and set.Under or options.width, cross = false, bridge = h.kind })
                a = h.at + 40
            end
        end
        if b > a then keep(a, b, options) end
    end
    local level, closed = { width = width, every = every }, { width = wide, cross = false }
    local at = from
    for u, one in ipairs(line.unders or {}) do
        local before, after = line.unders[u - 1], line.unders[u + 1]
        local a = max(from, before and (before.at + one.at) / 2 or one.at - set.Reach)
        local b = min(to, after and (after.at + one.at) / 2 or one.at + set.Reach)
        -- far from both: roads may cross on the level
        if before then a = max(a, one.at - set.Reach) end
        if after then b = min(b, one.at + set.Reach) end
        if a > at then free(at, a, level) end
        free(a, one.at - 60, closed)
        -- the only place where the height fits is the middle of the opening
        keep(one.at - 60, one.at + 60, { width = wide, every = 100 }, function(i, x, z) return w:height(x, z) - (abs(i - one.place) * step <= 9 and 0 or 100) end)
        free(one.at + 60, b, closed)
        at = max(at, b)
    end
    if to > at then free(at, to, level) end
end
