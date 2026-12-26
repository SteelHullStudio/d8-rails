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
    local out = {}
    for lane = from, to, 64 do for way = 1, 2 do
        local open = nil
        for d = from, to + 4, 4 do
            local wet
            if d <= to then if way == 1 then wet = w:water(d, lane) else wet = w:water(lane, d) end end
            if wet and not open then open = d end
            if open and not wet then
                local last = d - 4
                local at = last - open > 80 and { open, last } or { (open + last) / 2 }
                for _, a in ipairs(at) do out[#out + 1] = way == 1 and { a, lane } or { lane, a } end
                open = nil
            end
        end
    end end
    return out
end

-- where a line lies over water, looked at every metre: { { from, to, level, seen }, ... } in places; seen: at one of its places
local function wetParts(w, line)
    local p, out, open = line.places, {}, nil
    local n = #p / 4 - 1
    for i = 0, n do for part = 0, i < n and 0.75 or 0, 0.25 do
        local q = i * 4
        local x, z = p[q + 1], p[q + 3]
        if part > 0 then x, z = x + (p[q + 5] - x) * part, z + (p[q + 7] - z) * part end
        local level = w:water(x, z)
        if level then
            if not open then open = { from = i + part, level = level } out[#out + 1] = open end
            open.to = i + part
            if part == 0 then open.seen = true end
        else open = nil end
    end end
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
local function wetFoot(w, p, i, way, free)
    local x, y, z, h = p[i * 4 + 1], p[i * 4 + 2], p[i * 4 + 3], rad(p[i * 4 + 4])
    for turn = -90, 90, way == 0 and 180 or 15 do
        local a = h + rad(turn) + (way < 0 and math.pi or 0)
        local sx, sz = sin(a), cos(a)
        for d = 0, 45, 1.5 do
            local px, pz = x + sx * d, z + sz * d
            local bank = y - max(0, d - BED / 2 - free) / SIDE
            local level = w:water(px, pz)
            if level then
                if bank > level - 2 then return true end
                break
            end
            if d > BED / 2 + free and w:height(px, pz) >= bank then break end
        end
    end
    return false
end

--- Makes every bridge over water of a line as long as it has to be, and one where a brook has none. Changes line.stretches.
function W.Banks(w, line, settings)
    local set = {} for k, v in pairs(W.Rivers) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    local p, step = line.places, line.step
    local n = #p / 4 - 1
    local kinds, parts = {}, wetParts(w, line)
    for _, s in ipairs(line.stretches) do for k = floor(s.from / step + 0.5), min(n - 1, floor(s.to / step + 0.5) - 1) do kinds[k] = s end end
    -- a bank that would slide into water beside the line: a bridge there too
    local open = nil
    for k = 0, n do
        if wetFoot(w, p, k, 0, 0) then
            if open and k - open.to <= 6 then open.to = k else open = { from = k, to = k } parts[#parts + 1] = open end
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
