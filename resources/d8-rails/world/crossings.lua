-- d8-rails: where the roads of a world meet the line. Only thinks.
D8World = D8World or {}
local W = D8World
local abs, floor, max, min, sqrt = math.abs, math.floor, math.max, math.min, math.sqrt

--- For every line of the net: { { at, x, y, z, yaw, angle, width, kind, over = rails above the road, level, road, place }, ... }.
--- place is where on the road it is: after point place (1, 2, ...) of road number road. A drawn road (w:road) has neither, but drawn = true:
--- it is painted in strips, its lanes and its cycle path, and still meets the line once, where its own middle does; wide is its whole width.
function W.Crossings(w, net, roads, level)
    local cell, squares = 32, {}
    for l, line in ipairs(net.lines) do
        line.crossings = {}
        local p = line.places
        for i = 1, #p - 7, 4 do
            local k = floor(p[i] / cell) * 65536 + floor(p[i + 2] / cell)
            squares[k] = squares[k] or {}
            table.insert(squares[k], { l, i })
        end
    end
    -- every place where a line of points (x first, z last of every stride numbers) meets the rails
    local function meets(q, stride, found)
        for j = 1, #q - stride * 2 + 1, stride do
            local ax, az = q[j], q[j + stride - 1]
            local dx, dz = q[j + stride] - ax, q[j + stride * 2 - 1] - az
            for cx = floor(min(ax, ax + dx) / cell) - 1, floor(max(ax, ax + dx) / cell) + 1 do
                for cz = floor(min(az, az + dz) / cell) - 1, floor(max(az, az + dz) / cell) + 1 do
                    for _, one in ipairs(squares[cx * 65536 + cz] or {}) do
                        local line, i = net.lines[one[1]], one[2]
                        local p = line.places
                        local ex, ez = p[i + 4] - p[i], p[i + 6] - p[i + 2]
                        local d = dx * ez - dz * ex
                        if abs(d) > 1e-6 then
                            local t, s = ((p[i] - ax) * ez - (p[i + 2] - az) * ex) / d, ((p[i] - ax) * dz - (p[i + 2] - az) * dx) / d
                            if t >= 0 and t < 1 and s >= 0 and s < 1 then
                                local x, z = ax + dx * t, az + dz * t
                                local y = p[i + 1] + (p[i + 5] - p[i + 1]) * s
                                local over = y - w:height(x, z)
                                found(line, { at = ((i - 1) / 4 + s) * line.step, x = x, y = y, z = z, yaw = p[i + 3],
                                    angle = math.deg(math.asin(min(1, abs(d) / sqrt((dx * dx + dz * dz) * (ex * ex + ez * ez))))),
                                    over = over, level = abs(over) <= level }, (j - 1) / stride + 1)
                            end
                        end
                    end
                end
            end
        end
    end
    for number, road in ipairs(roads) do
        meets(road.points, 2, function(line, c, place)
            c.width, c.kind, c.road, c.place = min(road.width, 20), road.kind, number, place
            line.crossings[#line.crossings + 1] = c
        end)
    end
    for _, r in ipairs(w.laid and w:laid() or {}) do
        meets(r.line, 3, function(line, c)
            for _, b in ipairs(r.bridges or {}) do -- on a bridge of its own it does not come down to the rails
                local dx, dz = b.to.x - b.from.x, b.to.z - b.from.z
                local t = ((c.x - b.from.x) * dx + (c.z - b.from.z) * dz) / max(1, dx * dx + dz * dz)
                if t > -0.02 and t < 1.02 and (b.from.x + dx * t - c.x) ^ 2 + (b.from.z + dz * t - c.z) ^ 2 < 25 then return end
            end
            local reach, kept = r.width / 2 / max(0.3, math.sin(math.rad(c.angle))) + 6, {}
            for _, o in ipairs(line.crossings) do if abs(o.at - c.at) > reach or o.drawn then kept[#kept + 1] = o end end
            c.width, c.wide, c.kind, c.drawn = min(r.width, 20), r.width, r.kind == 'gravel' and 'gravel' or 'highway', true
            kept[#kept + 1] = c
            line.crossings = kept
        end)
    end
    -- one road that wobbles over the line, or two that share their last metres, is one crossing
    for _, line in ipairs(net.lines) do
        table.sort(line.crossings, function(a, b) return a.at < b.at end)
        local kept = {}
        for _, c in ipairs(line.crossings) do
            local last = kept[#kept]
            if last and c.at - last.at < 12 then last.width, last.angle, last.wide = max(last.width, c.width), min(last.angle, c.angle), (last.wide or c.wide) and max(last.wide or 0, c.wide or 0) else kept[#kept + 1] = c end
        end
        line.crossings = kept
    end
end

-- the ground beside the line lies as much higher or lower from it as the line went down or up. was: the heights it had, by place
local function follow(line, was, every)
    local p, step, n = line.places, line.step, #line.places / 4 - 1
    for _, side in ipairs(line.beside and { line.beside[-1], line.beside[1] } or {}) do
        for i = 1, #side do local k = min(floor((i - 1) * every / step + 0.5), n) if was[k] then side[i] = side[i] - (p[k * 4 + 2] - was[k]) end end
    end
end

--- Over a tunnel a road may have cut itself so deep into the land that no ground is left for a roof: the tunnel would be open there, a
--- hole in the road. The line goes so much deeper under it, in an easy dip. Stations, switches, bridges, level crossings and the ends of
--- the line stay as high as they are. wide, high: the tunnel; every: metres between two values of line.beside. Changes line.places;
--- returns how many times, and the places where there is no room for it.
function W.UnderRoads(w, line, wide, high, every)
    -- metres of ground over the arch (as w:dig asks), how much steeper the line may get for it (at best, at most), and how deep a dip may be
    local THICK, EASY, STEEP, DEEPEST = 3, 0.012, 0.025, 4
    local p, step, n = line.places, line.step, #line.places / 4 - 1
    local count, wrong, was, shut = 0, {}, {}, { { -1, 0 }, { n * step, n * step + 1 } }
    for _, s in ipairs(line.stretches) do if s.kind == 'bridge' then shut[#shut + 1] = { s.from, s.to } end end
    for _, s in ipairs(line.fixed or {}) do shut[#shut + 1] = { s.from, s.to } end
    for _, c in ipairs(line.crossings) do if c.level then shut[#shut + 1] = { c.at - 25, c.at + 25 } end end
    for _, c in ipairs(line.crossings) do
        local tunnel = false
        for _, s in ipairs(line.stretches) do if not c.level and s.kind == 'tunnel' and c.at > s.from and c.at < s.to then tunnel = true end end
        if tunnel then
            local half, lack = ((c.wide or c.width or 8) / 2 + 1.5) / math.sin(math.rad(max(20, min(90, c.angle or 90)))), 0
            for k = max(0, floor((c.at - half) / step)), min(n, math.ceil((c.at + half) / step)) do
                local x, z, a, top = p[k * 4 + 1], p[k * 4 + 3], math.rad(p[k * 4 + 4]), p[k * 4 + 2] + high + THICK
                local dx, dz = math.cos(a) * (wide / 2 + 1), -math.sin(a) * (wide / 2 + 1)
                lack = max(lack, top - w:height(x, z), top - 1 - w:height(x + dx, z + dz), top - 1 - w:height(x - dx, z - dz))
            end
            if lack > 0 then
                lack = lack + 0.15
                local from, to = c.at - half - step, c.at + half + step
                -- the slope of a dip is nowhere more than 1.875 times its depth over its length, and it is round: a circle of 1500 m at least
                local long, before, after = max(1.875 * lack / EASY, math.sqrt(5.7735 * lack * 1500)), 1e9, 1e9
                for _, s in ipairs(shut) do
                    if s[2] <= from then before = min(before, from - s[2]) elseif s[1] >= to then after = min(after, s[1] - to) else before = -1 end
                end
                before, after = min(long, before), min(long, after)
                if lack > DEEPEST or min(before, after) < max(1.875 * lack / STEEP, long / 2) then
                    wrong[#wrong + 1] = ('no roof on the tunnel under the road at %d, %d: %.1f m of ground too little'):format(c.x, c.z, lack)
                else
                    for k = max(0, math.ceil((from - before) / step)), min(n, floor((to + after) / step)) do
                        local s = k * step
                        local u = min(1, (s - from + before) / before, (to + after - s) / after)
                        was[k] = was[k] or p[k * 4 + 2]
                        p[k * 4 + 2] = p[k * 4 + 2] - lack * u * u * u * (u * (u * 6 - 15) + 10)
                    end
                    c.y, c.over = c.y - lack, c.over - lack
                    count = count + 1
                end
            end
        end
    end
    if count > 0 then follow(line, was, every) end
    return count, wrong
end

--- A road lies level where it crosses the rails, so they may hardly climb there: on a slope they would sink into the asphalt at one edge
--- of the road and lie bare at the other. The line goes nearly level over every level crossing and makes up for it before and behind
--- it. Bridges, tunnels, switches and the ends of the line stay where they are. every: metres between two values of line.beside.
--- Changes line.places; returns how many crossings.
function W.EvenCrossings(line, settings, every)
    local set = W.LevelCrossings
    local most, run = settings and settings.Even, settings and settings.Run
    if most == nil then most = set.Even end
    run = run or set.Run
    if not most then return 0 end
    local p, step, n, count = line.places, line.step, #line.places / 4 - 1, 0
    local function y(i) return p[i * 4 + 2] end
    -- metres of line that stay as they are, and the other crossings
    local shut = { { -1, 0 }, { n * step, n * step + 1 } }
    for _, s in ipairs(line.stretches) do if s.kind == 'bridge' or s.kind == 'tunnel' then shut[#shut + 1] = { s.from, s.to } end end
    for _, s in ipairs(line.fixed or {}) do shut[#shut + 1] = { s.from, s.to } end
    local half = {}
    for i, c in ipairs(line.crossings) do
        local a = math.rad(max(20, min(90, c.angle or 90)))
        half[i] = ((c.wide or c.width or 8) / 2 + 1.5) / math.sin(a) + 0.8 * math.cos(a) / math.sin(a)
    end
    local was = {}
    for i, c in ipairs(line.crossings) do if c.level then
        local a, b = floor((c.at - half[i]) / step), math.ceil((c.at + half[i]) / step)
        local low, high = c.at - half[i] - 2 * run, c.at + half[i] + 2 * run
        for _, s in ipairs(shut) do
            if s[2] <= c.at then low = max(low, s[2]) elseif s[1] >= c.at then high = min(high, s[1]) else a = -1 end
        end
        for j, o in ipairs(line.crossings) do if j ~= i and o.level then
            if o.at < c.at then low = max(low, (o.at + half[j] + c.at - half[i]) / 2) else high = min(high, (o.at - half[j] + c.at + half[i]) / 2) end
        end end
        local from, to = math.ceil(low / step), floor(high / step)
        if a - from >= 5 and to - b >= 5 then
            local k = min(n - 1, floor(c.at / step))
            local mid = y(k) + (y(k + 1) - y(k)) * (c.at / step - k)
            local slope, even = (y(b) - y(a)) / ((b - a) * step), most / half[i]
            if abs(slope) > even * 1.001 then
                even = slope > 0 and even or -even
                -- a little steeper before and behind it, but never much more than the line is there already, or than 3 %
                local steepest = 0.03
                for j = from, to - 1 do steepest = max(steepest, abs(y(j + 1) - y(j)) / step) end
                steepest = steepest + 0.009
                local new
                -- the first that is not too steep: evened out in run metres, in more of them, and at last not quite level
                for try = 0, 29 do
                    local grade, good = slope + (even - slope) * (10 - floor(try / 3)) / 10, true
                    new = {}
                    for j = a, b do new[j] = mid + grade * (j * step - c.at) end
                    for _, e in ipairs({ { a, from, -1 }, { b, to, 1 } }) do
                        -- off: how far the line has to come back to where it was; turn: how much steeper it is there. It becomes the other way
                        -- steeper over round metres, stays so, and is as it was again after length metres
                        local at, last, way = e[1], e[2], e[3]
                        local length = min(abs(last - at), floor(run * (1 + try % 3 / 2) / step)) * step
                        local off, turn = new[at] - y(at), (grade - (y(at + way) - y(at)) / step * way) * way
                        local round = min(30, length / 3)
                        local back = -(off + turn * round / 2) / (length - round)
                        for j = 1, length / step do
                            local u, d = j * step, nil
                            if u <= round then d = off + turn * u + (back - turn) * u * u / (2 * round)
                            elseif u <= length - round then d = off + (turn + back) * round / 2 + back * (u - round)
                            else d = -back * (length - u) ^ 2 / (2 * round) end
                            new[at + j * way] = y(at + j * way) + d
                        end
                    end
                    -- not too steep, and no kink in it: a slope changes over a circle of 600 m at least
                    for j = from, to - 1 do
                        local one, two, before = new[j], new[j + 1], new[j - 1]
                        if one and two and (abs(two - one) / step > steepest or before and abs(two - 2 * one + before) / (step * step) > 1 / 600) then good = false break end
                    end
                    if good then break end
                    new = nil
                end
                if new then
                    for j, h in pairs(new) do was[j] = was[j] or y(j) p[j * 4 + 2] = h end
                    count = count + 1
                end
            end
        end
    end end
    if count > 0 then follow(line, was, every) end
    return count
end
