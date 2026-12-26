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
    Rounding = 100,                     -- metres in which a slope changes
    Earth = 60000,                      -- the most cubic metres one may take; dearer places get none
    Reach = 900,                        -- so near to one no road crosses on the level: it goes to the underpass
    Free = 500,                         -- none so near to where a drawn highway crosses: there is a viaduct or a bridge there already
    Beside = 17,                        -- metres of bridge past both edges of a highway
    Below = 7.5,                        -- a highway so far above the rails stays: the line goes through a tunnel under it
    Under = 34,                         -- where a road has a bridge of its own over the line: metres that stay free under it, for the slopes of its banks
}

local BED, SIDE = 6, 1.5
local function volume(h) h = abs(h) return h * (BED + SIDE * h) end

-- the ground in the opening: its highest place, or nil where it is wet
local function under(w, p, i, step)
    local top = -1e9
    local reach = floor(12 / step + 0.5)
    for k = i - reach, i + reach do
        local x, z, h = p[k * 4 + 1], p[k * 4 + 3], rad(p[k * 4 + 4])
        for side = -30, 30, 10 do
            local px, pz = x + cos(h) * side, z - sin(h) * side
            if w:water(px, pz) then return nil end
            if abs(side) <= 10 then top = max(top, w:height(px, pz)) end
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
    local ground, shut = {}, {}
    for i = 0, n do ground[i] = w:height(p[i * 4 + 1], p[i * 4 + 3]) end
    for _, s in ipairs(line.stretches) do
        if s.kind == 'bridge' or s.kind == 'tunnel' then for i = max(0, floor(s.from / step) - 5), min(n, floor(s.to / step) + 6) do shut[i] = true end end
    end
    for _, s in ipairs(line.fixed or {}) do for i = max(0, floor(s.from / step) - 2), min(n, floor(s.to / step) + 3) do shut[i] = true end end
    local function clear(at) for i = max(0, floor((at - set.Free) / step)), min(n, floor((at + set.Free) / step)) do shut[i] = true end end
    for _, at in ipairs(not over and line.highways or {}) do clear(at) end
    for _, b in ipairs(not over and line.bridged or {}) do clear(b.at) end
    -- What a place costs, and how much the line is lifted there: from the opening it goes down with one slope until it meets
    -- the line that was there, and every change of slope is spread over Rounding metres.
    local round = max(1, floor(set.Rounding / 2 / step + 0.5))
    local function try(i, need, g)
        local peak, lift, a, b = need, nil, nil, nil
        for _ = 1, 4 do
            local more = {}
            local function over(k) return peak - g * max(0, abs(k - i) * step - 10) - p[k * 4 + 2] end
            if over(i) <= 0 then return nil end
            a, b = i, i
            while a > 0 and over(a) > 0 do more[a] = over(a) a = a - 1 end
            while b < n and over(b) > 0 do more[b] = over(b) b = b + 1 end
            a, b = a - round, b + round
            if a < 1 or b > n - 1 then return nil end
            lift = {}
            local sum = 0
            for k = a - round, a + round do sum = sum + (more[k] or 0) end
            for k = a, b do
                lift[k] = sum / (2 * round + 1)
                sum = sum + (more[k + round + 1] or 0) - (more[k - round] or 0)
            end
            local least = 1e9
            for k = i - 3, i + 3 do least = min(least, p[k * 4 + 2] + (lift[k] or 0)) end
            if least >= need - 0.02 then break end
            peak = peak + need - least
        end
        local cost = 0
        for k = a, b do
            if shut[k] then return nil end
            local y, was = p[k * 4 + 2] + lift[k], p[k * 4 + 2]
            local steep = abs(y - p[k * 4 - 2] - (lift[k - 1] or 0))
            if steep > set.Grade * step * 1.005 and steep > abs(was - p[k * 4 - 2]) + 1e-6 then return nil end
            if not over and lift[k] > 0.1 and y - ground[k] > set.Rise * 1.7 then return nil end
            cost = cost + (volume(y - ground[k]) - volume(was - ground[k])) * step
        end
        return { i = i, a = a, b = b, cost = cost, lift = lift }
    end
    local list = {}
    local jump = max(1, floor(20 / step + 0.5))
    for _, o in ipairs(over or {}) do
        local i, need, one = floor(o.at / step + 0.5), o.top + set.Rise, nil
        if i > 3 and i < n - 3 then
            for _, g in ipairs(set.Slopes) do one = one or try(i, need, g) end
            -- high enough already: only the opening
            if not one and p[i * 4 + 2] >= need - 0.02 and not shut[i] then one = { i = i, a = i, b = i, cost = 0, lift = { [i] = 0 } } end
        end
        if one then one.rise, one.opening = max(0, need - p[i * 4 + 2]), o.opening list[#list + 1] = one else o.failed = true end
    end
    for i = jump, over and 0 or n - jump, jump do
        if not shut[i] then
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
    for _, c in ipairs(chosen) do
        for k = c.a, c.b do p[k * 4 + 2] = p[k * 4 + 2] + c.lift[k] end
        for k = c.a, c.b do
            local over = p[k * 4 + 2] - ground[k]
            kinds[k], most[k] = over < -1 and 'cutting' or over > 1 and 'bank' or 'ground', abs(over)
        end
        local half = floor((c.opening and c.opening / 2 or flat) / step + 0.5)
        for k = c.i - half, c.i + half - 1 do kinds[k] = 'under' end
        line.unders[#line.unders + 1] = { at = c.i * step, from = (c.i - half) * step, to = (c.i + half) * step, rise = c.rise, place = c.i }
    end
    table.sort(line.unders, function(a, b) return a.at < b.at end)
    local out = {}
    for k = 0, n - 1 do
        local last, road, water = out[#out], kinds[k] == 'under' or nil, wet[k]
        local kind = road and 'bridge' or kinds[k] or 'ground'
        if last and last.kind == kind and last.road == road then last.to, last.most, last.water = (k + 1) * step, max(last.most, most[k] or 0), last.water or water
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
    for i = 1, #p - 7, 4 do
        local k = floor(p[i] / cell) * 65536 + floor(p[i + 2] / cell)
        squares[k] = squares[k] or {}
        table.insert(squares[k], i)
    end
    for _, road in ipairs(roads) do
        local q, last = road.line, nil
        for j = 1, #q - 2 * size + 1, size do
            local ax, az, bx, bz = q[j], q[j + size - 1], q[j + size], q[j + 2 * size - 1]
            local dx, dz = bx - ax, bz - az
            for cx = floor(min(ax, bx) / cell) - 1, floor(max(ax, bx) / cell) + 1 do for cz = floor(min(az, bz) / cell) - 1, floor(max(az, bz) / cell) + 1 do
                for _, i in ipairs(squares[cx * 65536 + cz] or {}) do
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
    return out
end

--- The roads that were drawn for this world, as they lie there. An older Day8Core has none.
function W.Laid(w) return w.laid and w:laid() or {} end

--- A piece of the line, from and to in metres, becomes of another kind.
function W.Piece(line, from, to, kind, most)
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
    line.stretches = out
end

--- No train crosses a highway on the level: the line goes over it on a viaduct, or under it where the road lies high enough. Returns how many, and why one got neither.
--- every: metres between two values of line.beside.
function W.OverHighways(w, net, settings, every)
    local set, count, wrong = {}, 0, {}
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
    end
    return count, wrong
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
        local t = {}
        for i = max(0, floor(max(a, from) / step + 0.5)), min(n, floor(min(b, to) / step + 0.5)) do
            local q, x, z = #t, p[i * 4 + 1], p[i * 4 + 3]
            t[q + 1], t[q + 2], t[q + 3] = x, y and y(i, x, z) or p[i * 4 + 2], z
        end
        if #t >= 6 then options.line = t w:keep(options) end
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
