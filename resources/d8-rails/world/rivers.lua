-- d8-rails: the line over a river. The search pays for every metre over water, so it looks for a narrow place and goes over
-- it square; here a bridge gets its length: from bank to bank, so that the slopes under its ends stay out of the water.
D8World = D8World or {}
local W = D8World
local sin, cos, rad, floor, max, min, abs = math.sin, math.cos, math.rad, math.floor, math.max, math.min, math.abs

W.Rivers = {
    Price = 24,     -- what a metre over water costs beside a metre over flat ground (1): more is narrower, squarer and further round
    Beside = 4,     -- what a metre along the water costs more, up to Band metres from it: the way straight over is the cheapest
    Band = 56,
    Square = 65,    -- degrees: where the line crosses a river more slantwise, another way is tried, and the better one stays
    Again = 3,      -- how often
    Free = 2,       -- metres of dry ground between the water and the foot of the bank
    Longest = 60,   -- metres a bridge goes on past the water at most
}

local BED, SIDE = 6, 1.5

--- Where there is water on this land: places on the banks and in the middle of rivers and brooks, at most some 64 m apart. Looks
--- along lines 64 m apart, every 4 m, so a brook of 4 m is not missed.
function W.Shores(w, from, to)
    local out, count = {}, 0
    local function add(way, lane, open, last)
        if last - open > 80 then
            out[count + 1], out[count + 2] = way == 1 and { open, lane } or { lane, open }, way == 1 and { last, lane } or { lane, last }
            count = count + 2
        else
            local middle = (open + last) / 2
            count = count + 1
            out[count] = way == 1 and { middle, lane } or { lane, middle }
        end
    end
    for lane = from, to, 64 do for way = 1, 2 do
        if w.wet then -- the whole lane in one go
            for _, part in ipairs(w:wet({ line = way == 1 and { from, 0, lane, to, 0, lane } or { lane, 0, from, lane, 0, to }, every = 4 })) do
                add(way, lane, from + part.from, from + part.to)
            end
        else
            local open, last = nil, nil
            for d = from, to, 4 do
                local wet
                if way == 1 then wet = w:water(d, lane) else wet = w:water(lane, d) end
                if wet then
                    if not open then open = d end
                    last = d
                elseif open then
                    add(way, lane, open, last)
                    open = nil
                end
            end
            if open then add(way, lane, open, last) end
        end
    end end
    return out
end

-- where a line lies over water, looked at every metre: { { from, to, level, seen }, ... } in places; seen: at one of its places
local function wetParts(w, line)
    local p, out, open = line.places, {}, nil
    local n = #p / 4 - 1
    local x, z = p[1], p[3]
    for i = 0, n do
        local q = i * 4
        local nx, nz = p[q + 5], p[q + 7]
        for part = 0, i < n and 0.75 or 0, 0.25 do
            local level
            if part == 0 then level = w:water(x, z) else level = w:water(x + (nx - x) * part, z + (nz - z) * part) end
            if level then
                if not open then open = { from = i + part, level = level } out[#out + 1] = open end
                open.to = i + part
                if part == 0 then open.seen = true end
            else open = nil end
        end
        x, z = nx, nz
    end
    return out
end

function W.Atan(y, x) return (math.atan2 or math.atan)(y, x) end

--- How square a line crosses water: the least angle in degrees (90 is square) and where; nil without water of a river.
function W.Slant(w, line)
    local p, step = line.places, line.step
    local n, least, lx, lz = #p / 4 - 1, nil, nil, nil
    for _, part in ipairs(wetParts(w, line)) do
        local at = (part.from + part.to) / 2
        local m = min(n - 1, floor(at))
        local x, z = p[m * 4 + 1] + (p[m * 4 + 5] - p[m * 4 + 1]) * (at - m), p[m * 4 + 3] + (p[m * 4 + 7] - p[m * 4 + 3]) * (at - m)
        -- a brook between two places of the line, with the rails too low for a bridge: that is no way over it
        if not part.seen and p[m * 4 + 2] < part.level + 1.9 then
            least, lx, lz = 0, x, z
        else
            -- which way the water lies: the long axis of what is wet round the middle of the crossing
            local reach = max(24, min(70, (part.to - part.from) * step * 1.5))
            local grid, count, mx, mz, xx, zz, xz = reach / 10, 0, 0, 0, 0, 0, 0
            for a = -10, 10 do for b = -10, 10 do
                local dx, dz = a * grid, b * grid
                if a * a + b * b <= 100 and w:water(x + dx, z + dz) then count, mx, mz, xx, zz, xz = count + 1, mx + dx, mz + dz, xx + dx * dx, zz + dz * dz, xz + dx * dz end
            end end
            local best = nil
            if count > 4 then
                xx, zz, xz = xx - mx * mx / count, zz - mz * mz / count, xz - mx * mz / count
                local apart, all = math.sqrt((xx - zz) ^ 2 + 4 * xz * xz), xx + zz
                -- a lake is as long as it is wide
                if apart > all * 0.25 then
                    local off = (math.deg(0.5 * W.Atan(2 * xz, zz - xx)) - p[m * 4 + 4]) % 180
                    best = 90 - min(off, 180 - off)
                end
            end
            if best and (not least or 90 - abs(best) < least) then least, lx, lz = 90 - abs(best), x, z end
        end
    end
    return least, lx, lz
end

--- Is there water where the bank of the line would lie at place i, looking ahead (way 1) or back (-1) to the bridge, or only to
--- both sides (way 0)? The bank goes down to all sides until it meets the ground, or the bed of the river 2 m under its surface.
local feet = {} -- how far to the side is looked, and how far the bank has gone down by there; for every free
local function wetFoot(w, p, i, way, free)
    local foot = feet[free]
    if not foot then
        foot = { level = 0 } feet[free] = foot
        for d = 0, 45, 1.5 do
            local n = #foot + 1
            foot[n] = { d, max(0, d - BED / 2 - free) / SIDE }
            if d <= BED / 2 + free then foot.level = n end
        end
    end
    local q = i * 4
    local x, y, z, h, level = p[q + 1], p[q + 2], p[q + 3], rad(p[q + 4]), foot.level
    for turn = -90, 90, way == 0 and 180 or 15 do
        local a = h + rad(turn) + (way < 0 and math.pi or 0)
        local sx, sz = sin(a), cos(a)
        for n, one in ipairs(foot) do
            local d = one[1]
            local px, pz = x + sx * d, z + sz * d
            local wet = w:water(px, pz)
            if wet then
                if y - one[2] > wet - 2 then return true end
                break
            end
            if n > level and w:height(px, pz) >= y - one[2] then break end
        end
    end
    return false
end

--- Makes every bridge over water of a line as long as it has to be, and one where a brook has none. Changes line.stretches.
--- known: a table of the caller's, for when the same line is looked at again on the same land: what lies as high as the last time
--- is not looked at twice.
function W.Banks(w, line, settings, known)
    local set = {} for k, v in pairs(W.Rivers) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    local p, step = line.places, line.step
    local n = #p / 4 - 1
    known = known or {}
    known.dry, known.parts = known.dry or {}, known.parts or wetParts(w, line)
    local kinds, parts, dry = {}, {}, known.dry
    for i, part in ipairs(known.parts) do parts[i] = part end
    for _, s in ipairs(line.stretches) do for k = floor(s.from / step + 0.5), min(n - 1, floor(s.to / step + 0.5) - 1) do kinds[k] = s end end
    -- a bank that would slide into water beside the line: a bridge there too
    local open = nil
    for k = 0, n do
        local y = p[k * 4 + 2]
        if dry[k] ~= y then
            if wetFoot(w, p, k, 0, 0) then
                if open and k - open.to <= 6 then open.to = k else open = { from = k, to = k } parts[#parts + 1] = open end
            else dry[k] = y end
        end
    end
    if #parts == 0 then return 0 end
    table.sort(parts, function(a, b) return a.from < b.from end)
    local bridge, count, last, most = {}, 0, -1, floor(set.Longest / step + 0.5)
    for _, part in ipairs(parts) do
        local a, b = floor(part.from), min(n, floor(part.to) + 1)
        local from, to = a, b
        while from > 0 and a - from < most and wetFoot(w, p, from, 1, set.Free) do from = from - 1 end
        while to < n and to - b < most and wetFoot(w, p, to, -1, set.Free) do to = to + 1 end
        local over = false
        for k = from, to - 1 do if not (kinds[k] and kinds[k].kind == 'tunnel') then bridge[k], over = true, true end end
        if over and from > last then count = count + 1 end
        last = max(last, to)
    end
    local out = {}
    for k = 0, n - 1 do
        local was, last = kinds[k] or {}, out[#out]
        local kind, water = bridge[k] and 'bridge' or was.kind or 'ground', bridge[k] or nil
        local road = not water and was.road or nil
        local over = abs(p[k * 4 + 2] - w:height(p[k * 4 + 1], p[k * 4 + 3]))
        if last and last.kind == kind and last.road == road and (kind == 'bridge' or last.was == was) then
            last.to, last.most, last.water = (k + 1) * step, max(last.most, kind == 'bridge' and over or was.most or 0), last.water or water
        else out[#out + 1] = { kind = kind, from = k * step, to = (k + 1) * step, most = kind == 'bridge' and over or was.most or 0, road = road, water = water, was = was } end
    end
    for _, s in ipairs(out) do s.was = nil end
    out[#out].to = line.length
    line.stretches = out
    return count
end

--- A bridge begins where the ground falls away from the rails, not before: along a slope the bank of a line may slide into the water
--- on one side while the ground on the other side still lies above the rails. What was bridge there becomes a cutting with steep
--- sides (steep = true), so that nothing slides. Changes line.stretches; returns how many ends moved.
function W.Ends(w, line)
    local p, step, out, moved = line.places, line.step, {}, 0
    local least = math.ceil(3.5 / step) -- the bank before a bridge is still level so far past its end
    local function high(k)
        local x, y, z, h = p[k * 4 + 1], p[k * 4 + 2], p[k * 4 + 3], rad(p[k * 4 + 4])
        for side = -2, 2 do if w:height(x + cos(h) * side, z - sin(h) * side) > y - 0.3 then return true end end
        return false
    end
    for _, s in ipairs(line.stretches) do
        local a, b = floor(s.from / step + 0.5), min(#p / 4 - 1, floor(s.to / step + 0.5))
        local from, to = a, b
        if s.kind == 'bridge' then
            while from < b and high(from) and high(from + 1) do from = from + 1 end
            while to > from and high(to) and high(to - 1) do to = to - 1 end
            if from - a < least then from = a end
            if b - to < least then to = b end
        end
        if from == a and to == b then out[#out + 1] = s
        else
            local function add(i, j, kind)
                if j <= i then return end
                local t = {} for k, v in pairs(s) do t[k] = v end
                t.from, t.to, t.kind = i == a and s.from or i * step, j == b and s.to or j * step, kind
                if kind == 'cutting' then t.water, t.road, t.steep, t.most, moved = nil, nil, true, 0, moved + 1 end
                for k = i, j do if kind == 'cutting' then t.most = max(t.most, abs(w:height(p[k * 4 + 1], p[k * 4 + 3]) - p[k * 4 + 2])) end end
                out[#out + 1] = t
            end
            add(a, from, 'cutting') add(from, to, 'bridge') add(to, b, 'cutting')
        end
    end
    line.stretches = out
    return moved
end
