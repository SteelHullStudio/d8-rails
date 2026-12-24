-- d8-rails: where the roads of a world meet the line. Only thinks.
D8World = D8World or {}
local W = D8World
local abs, floor, max, min, sqrt = math.abs, math.floor, math.max, math.min, math.sqrt

--- For every line of the net: { { at, x, y, z, yaw, angle, width, kind, over = rails above the road, level, road, place }, ... }.
--- place is where on the road it is: after point place (1, 2, ...) of road number road.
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
    for number, road in ipairs(roads) do
        local q = road.points
        for j = 1, #q - 3, 2 do
            local ax, az, dx, dz = q[j], q[j + 1], q[j + 2] - q[j], q[j + 3] - q[j + 1]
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
                                table.insert(line.crossings, { at = ((i - 1) / 4 + s) * line.step, x = x, y = y, z = z, yaw = p[i + 3],
                                    angle = math.deg(math.asin(min(1, abs(d) / sqrt((dx * dx + dz * dz) * (ex * ex + ez * ez))))),
                                    width = min(road.width, 20), kind = road.kind, over = over, level = abs(over) <= level, road = number, place = (j + 1) / 2 })
                            end
                        end
                    end
                end
            end
        end
    end
    -- one road that wobbles over the line, or two that share their last metres, is one crossing
    for _, line in ipairs(net.lines) do
        table.sort(line.crossings, function(a, b) return a.at < b.at end)
        local kept = {}
        for _, c in ipairs(line.crossings) do
            local last = kept[#kept]
            if last and c.at - last.at < 12 then last.width = max(last.width, c.width) last.angle = min(last.angle, c.angle) else kept[#kept + 1] = c end
        end
        line.crossings = kept
    end
end
