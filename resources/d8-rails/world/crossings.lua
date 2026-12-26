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
