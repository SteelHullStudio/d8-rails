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
function W.Raise(w, line, settings)
    local set = {} for k, v in pairs(W.Underpasses) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    line.unders = {}
    if not set.Enabled or #line.places < 80 then return 0, 0 end
    local p, step = line.places, line.step
    local n, flat = #p / 4 - 1, set.Opening / 2
    local ground, shut = {}, {}
    for i = 0, n do ground[i] = w:height(p[i * 4 + 1], p[i * 4 + 3]) end
    for _, s in ipairs(line.stretches) do
        if s.kind == 'bridge' or s.kind == 'tunnel' then for i = max(0, floor(s.from / step) - 5), min(n, floor(s.to / step) + 6) do shut[i] = true end end
    end
    for _, s in ipairs(line.fixed or {}) do for i = max(0, floor(s.from / step) - 2), min(n, floor(s.to / step) + 3) do shut[i] = true end end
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
            if lift[k] > 0.1 and y - ground[k] > set.Rise * 1.7 then return nil end
            cost = cost + (volume(y - ground[k]) - volume(was - ground[k])) * step
        end
        return { i = i, a = a, b = b, cost = cost, lift = lift }
    end
    local list = {}
    local jump = max(1, floor(20 / step + 0.5))
    for i = jump, n - jump, jump do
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
    local want, chosen, earth = max(1, floor(line.length / set.Every + 0.5)), {}, 0
    for _, one in ipairs(list) do
        if #chosen >= want then break end
        local free = true
        for _, c in ipairs(chosen) do if one.a <= c.b + 2 and one.b >= c.a - 2 then free = false end end
        if free then chosen[#chosen + 1] = one earth = earth + max(0, one.cost) end
    end
    if #chosen == 0 then return 0, 0 end
    table.sort(chosen, function(a, b) return a.i < b.i end)

    -- every step of the line has a kind; those on a bank get a new one
    local kinds, most, wet = {}, {}, {}
    for _, s in ipairs(line.stretches) do for k = floor(s.from / step + 0.5), floor(s.to / step + 0.5) - 1 do kinds[k], most[k], wet[k] = s.kind, s.most, s.water end end
    for _, c in ipairs(chosen) do
        for k = c.a, c.b do p[k * 4 + 2] = p[k * 4 + 2] + c.lift[k] end
        for k = c.a, c.b do
            local over = p[k * 4 + 2] - ground[k]
            kinds[k], most[k] = over < -1 and 'cutting' or over > 1 and 'bank' or 'ground', abs(over)
        end
        local half = floor(flat / step + 0.5)
        for k = c.i - half, c.i + half - 1 do kinds[k] = 'under' end
        line.unders[#line.unders + 1] = { at = c.i * step, from = (c.i - half) * step, to = (c.i + half) * step, rise = c.rise, place = c.i }
    end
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
    local at = from
    for u, one in ipairs(line.unders or {}) do
        local before, after = line.unders[u - 1], line.unders[u + 1]
        local a = max(from, before and (before.at + one.at) / 2 or one.at - set.Reach)
        local b = min(to, after and (after.at + one.at) / 2 or one.at + set.Reach)
        -- far from both: roads may cross on the level
        if before then a = max(a, one.at - set.Reach) end
        if after then b = min(b, one.at + set.Reach) end
        if a > at then keep(at, a, { width = width, every = every }) end
        keep(a, one.at - 60, { width = wide, cross = false })
        -- the only place where the height fits is the middle of the opening
        keep(one.at - 60, one.at + 60, { width = wide, every = 100 }, function(i, x, z) return w:height(x, z) - (abs(i - one.place) * step <= 9 and 0 or 100) end)
        keep(one.at + 60, b, { width = wide, cross = false })
        at = max(at, b)
    end
    if to > at then keep(at, to, { width = width, every = every }) end
end
