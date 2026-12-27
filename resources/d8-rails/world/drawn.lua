-- d8-rails: a railway along lines somebody drew, instead of one that looks for its own way. The lines come from Config.World.Lines
-- or from another resource, which saves them with the world before the step 'first': w:save('raillines', {
--     lines = { { points = { { x, z }, ... }, closed = true }, { points = { ... }, joins = true } },
--     stations = { { name = 'Harbour', x = , z = }, ... },
--     roads = { { kind = 'highway', points = { ... }, closed = true }, ... } })      the roads of the same drawing, when it has any
-- The first line is the main line. A line with joins ends at the main line, with a switch for trains from either direction.
-- Between the stations the line is looked for like every other, but only in a strip along the drawing: so it has the same
-- bends, slopes, cuttings and bridges, and leaves the drawing no further than it has to. Only thinks.
D8World = D8World or {}
local W = D8World
local sin, cos, rad, deg, sqrt, abs, max, min, floor, atan2 = math.sin, math.cos, math.rad, math.deg, math.sqrt, math.abs, math.max, math.min, math.floor, math.atan2 or math.atan

W.Drawing = {
    Widths = { 160, 320, 640 },         -- metres the line may lie beside the drawing: the first that gives a line from one stop to the next is taken
    Tries = { { 1, 1 }, { 1, 2 }, { 2, 2 }, { 1, 3 }, { 2, 3 }, { 3, 2 }, { 3, 3 } }, -- which width with which of MainLine.Bends, one after the other
    Longer = 1.25,                      -- a line so many times as long as the drawing between two stops is taken only when there is no other
    Work = 4000000,                     -- see MainLine.Work: a drawn network has more lines
    MaxBridge = 52,                     -- the highest bridge (m): a drawing may cross a deep valley
    Raise = 6,                          -- metres the straight for a switch may lie above or below the ground
    Reach = 700,                        -- a station belongs to a line at most so far from it (m)
    Limit = 120000,                     -- the most places one search looks at
    Every = 1900,                       -- metres between stations when the drawing names none
    Away = 40,                          -- no road of the drawing crosses so close to the straight of a station (m): the station moves along the line
    Ramp = 280,                         -- metres of line it takes to come over a highway: when the line can not, it is planned once more with stations and switches so far from it; false: never
    JoinRadius = 150, JoinStraight = 60, -- where a line joins another: the bend, and the straight, level track for a switch
    SwitchRadius = 150, SwitchAngle = 6, -- the switch itself: the bend, and the degrees at which its branch leaves
}

local function dist(ax, az, bx, bz) return sqrt((ax - bx) ^ 2 + (az - bz) ^ 2) end
local function turn(a, b) return (b - a + 540) % 360 - 180 end -- from one heading to another, -180 to 180

-- A flowing curve through the points: { x, z, yaw } every step metres, with at(s) for any metre of it.
local function curve(points, closed)
    local p, n = {}, #points
    for i, q in ipairs(points) do p[i] = { x = q.x or q[1], z = q.z or q[2] } end
    local function get(i) if closed then return p[(i - 1) % n + 1] end if i < 1 then return { x = 2 * p[1].x - p[2].x, z = 2 * p[1].z - p[2].z } end if i > n then return { x = 2 * p[n].x - p[n - 1].x, z = 2 * p[n].z - p[n - 1].z } end return p[i] end
    -- The curve is gone along while it is made, a few metres at a time. A drawing has tens of thousands of such pieces: none is kept.
    local out, count, step = { closed = closed, step = 16 }, 0, 16
    local ax, az, firstX, firstZ, gone, want = nil, nil, nil, nil, 0, 0
    local function on(x, z)
        if ax then
            local d = dist(ax, az, x, z)
            if d > 0 then
                local to = gone + d
                while want <= to do
                    local f = (want - gone) / d
                    count = count + 1
                    out[count] = { x = ax + (x - ax) * f, z = az + (z - az) * f }
                    want = want + step
                end
                gone = to
            end
        else firstX, firstZ = x, z end
        ax, az = x, z
    end
    for i = 1, closed and n or n - 1 do
        local a, b, c, d = get(i - 1), get(i), get(i + 1), get(i + 2)
        -- the turn at a point lies between its neighbours; its strength goes by the root of the distance, so nothing loops
        local t1, t2, t3 = sqrt(dist(a.x, a.z, b.x, b.z)) + 1e-6, sqrt(dist(b.x, b.z, c.x, c.z)) + 1e-6, sqrt(dist(c.x, c.z, d.x, d.z)) + 1e-6
        local function m(k)
            local one = ((b[k] - a[k]) / t1 - (c[k] - a[k]) / (t1 + t2) + (c[k] - b[k]) / t2) * t2
            local two = ((c[k] - b[k]) / t2 - (d[k] - b[k]) / (t2 + t3) + (d[k] - c[k]) / t3) * t2
            return one, two
        end
        local mx, nx = m('x') local mz, nz = m('z')
        local parts = max(2, floor(t2 * t2 / 4))
        local bx, bz, cx, cz = b.x, b.z, c.x, c.z
        for j = 0, parts - 1 do
            local t = j / parts local tt, ttt = t * t, t * t * t
            local h1, h2, h3, h4 = 2 * ttt - 3 * tt + 1, ttt - 2 * tt + t, 3 * tt - 2 * ttt, ttt - tt
            on(h1 * bx + h2 * mx + h3 * cx + h4 * nx, h1 * bz + h2 * mz + h3 * cz + h4 * nz)
        end
    end
    if closed then on(firstX, firstZ) else on(p[n].x, p[n].z) end
    out.length = gone
    for i, q in ipairs(out) do
        local a, b = out[i - 1] or closed and out[count - 1] or q, out[i + 1] or closed and out[2] or q
        q.yaw = deg(atan2(b.x - a.x, b.z - a.z)) % 360
    end
    function out.at(s)
        if closed then s = s % gone else s = max(0, min(gone, s)) end
        return out[max(1, min(count, floor(s / step + 0.5) + 1))]
    end
    -- the metre nearest to a place, and how far it is from there. The curve lies in squares, and those are looked at from the place outwards
    local squares, cell = nil, 256
    function out.near(x, z)
        if not squares then
            squares = {}
            for i, q in ipairs(out) do
                local k = floor(q.x / cell) * 65536 + floor(q.z / cell)
                local s = squares[k]
                if not s then s = {} squares[k] = s end
                s[#s + 1] = i
            end
        end
        local best, at, seen, r, cx, cz = 1e18, 1, 0, 0, floor(x / cell), floor(z / cell)
        repeat
            for i = cx - r, cx + r do for j = cz - r, cz + r, (i == cx - r or i == cx + r) and 1 or 2 * r do
                local s = squares[i * 65536 + j]
                if s then
                    for _, k in ipairs(s) do
                        local q = out[k]
                        local d = (q.x - x) ^ 2 + (q.z - z) ^ 2
                        if d < best or d == best and k < at then best, at = d, k end
                    end
                    seen = seen + #s
                end
            end end
            r = r + 1
            -- what has not been looked at yet lies at least r - 1 squares away
        until best < ((r - 1) * cell) ^ 2 or seen >= count or r > 200
        return (at - 1) * step, sqrt(best)
    end
    return out
end

-- Both sides of the drawing are shut, width metres away, and get dearer halfway there.
local function strip(g, curves, width)
    -- the places of the curves three by three, in squares: most of those near by are passed over with one look at the middle one
    local squares, near = {}, curves[1].step + 0.1
    local cell = width + 30 + near
    for _, c in ipairs(curves) do for i = 2, #c + 1, 3 do
        local one, q, two = c[i - 1], c[i] or c[i - 1], c[i + 1] or c[i] or c[i - 1]
        local k = floor(q.x / cell) * 65536 + floor(q.z / cell)
        local s = squares[k]
        if not s then s = {} squares[k] = s end
        s[#s + 1] = { x = q.x, z = q.z, ax = one.x, az = one.z, bx = two.x, bz = two.z }
    end end
    -- is no curve closer than least? That is at most width + 30
    local function free(x, z, least)
        local close, maybe = least * least, (least + near) ^ 2
        local cx, cz = floor(x / cell), floor(z / cell)
        for i = cx - 1, cx + 1 do for j = cz - 1, cz + 1 do
            local s = squares[i * 65536 + j]
            if s then
                for _, q in ipairs(s) do
                    local d = (q.x - x) ^ 2 + (q.z - z) ^ 2
                    if d < maybe and (d < close or (q.ax - x) ^ 2 + (q.az - z) ^ 2 < close or (q.bx - x) ^ 2 + (q.bz - z) ^ 2 < close) then return false end
                end
            end
        end end
        return true
    end
    for _, c in ipairs(curves) do for i = 1, #c, 3 do
        local q = c[i] local rx, rz = cos(rad(q.yaw)), -sin(rad(q.yaw))
        for side = -1, 1, 2 do
            local x, z = q.x + rx * side * (width + 40), q.z + rz * side * (width + 40)
            if free(x, z, width + 30) then g:area(x, z, 40) end
            x, z = q.x + rx * side * width * 0.7, q.z + rz * side * width * 0.7
            if free(x, z, width * 0.6) then g:area(x, z, width * 0.2, 0.4) end
        end
    end end
end

-- Straight, level places of L metres near metre s of the drawing, the best first. spread: metres along it and beside it, degrees.
local function places(w, g, c, s, L, spread, set, town, lift)
    local list, count = {}, 0
    -- the drawn roads near by, in pieces { x, z, x, z, half its width }: none may come across the straight, or close to its ends
    local roads, more = {}, L >= set.StationLength and set.Away or 10
    local here, far = c.at(s), spread[1] + spread[2] + L + more + 40
    for _, road in ipairs(set.Roads or {}) do
        local q = road.line
        for i = 1, #q - 3, 2 do
            if abs(q[i] - here.x) < far and abs(q[i + 1] - here.z) < far then roads[#roads + 1] = { q[i], q[i + 1], q[i + 2], q[i + 3], road.width / 2 } end
        end
    end
    local function crossed(x, z, fx, fz)            -- from the middle of the straight, the way it goes
        for _, r in ipairs(roads) do
            local e = L / 2 + more + r[5]
            local a1, b1 = (r[1] - x) * fx + (r[2] - z) * fz, (r[1] - x) * fz - (r[2] - z) * fx   -- along and beside the straight
            local a2, b2 = (r[3] - x) * fx + (r[4] - z) * fz, (r[3] - x) * fz - (r[4] - z) * fx
            if b1 * b2 <= 0 and b1 ~= b2 then local a = a1 + (a2 - a1) * b1 / (b1 - b2) if abs(a) < e then return true end
            elseif min(abs(b1), abs(b2)) < r[5] + 12 and (abs(a1) < L / 2 or abs(a2) < L / 2) then return true end      -- beside it, on the platform
        end
        return false
    end
    -- the highways that cross the drawing near by, in metres along it and how high the ground is there
    local gates, reach = {}, spread[1] + L / 2 + (set.Ramp or 0)
    for _, road in ipairs(set.Ramp and set.Roads or {}) do if road.highway then
        local q, a = road.line, c.at(s - reach)
        for at = -reach + 16, reach + 15, 16 do
            local b = c.at(s + at)
            local ex, ez = b.x - a.x, b.z - a.z
            for i = 1, #q - 3, 2 do
                if abs(q[i] - a.x) < 80 and abs(q[i + 1] - a.z) < 80 then
                    local dx, dz = q[i + 2] - q[i], q[i + 3] - q[i + 1]
                    local d = dx * ez - dz * ex
                    if abs(d) > 1e-6 then
                        local t, u = ((a.x - q[i]) * ez - (a.z - q[i + 1]) * ex) / d, ((a.x - q[i]) * dz - (a.z - q[i + 1]) * dx) / d
                        if t >= 0 and t < 1 and u >= 0 and u < 1 then gates[#gates + 1] = { at = at - 16 + 16 * u, y = w:height(a.x + ex * u, a.z + ez * u) } end
                    end
                end
            end
            a = b
        end
    end end
    for _, most in ipairs({ 7, 14 }) do
        for i = -4, 4 do
            local q = c.at(s + i / 4 * spread[1])
            for j = -2, 2 do for k = -2, 2 do
                local yaw = (q.yaw + k / 2 * spread[3]) % 360
                local fx, fz, off = sin(rad(yaw)), cos(rad(yaw)), j / 2 * spread[2]
                local x, z = q.x + fz * off, q.z - fx * off
                local bx, bz = x - fx * L / 2, z - fz * L / 2
                local cost, y, low, high = g:straight(bx, bz, yaw, L)
                if cost and high - low < most and not crossed(x, z, fx, fz) then
                    local dry = true
                    for e = -L / 2, L / 2, 20 do
                        local ex, ez = x + fx * e, z + fz * e
                        if w:water(ex - fz * 12, ez + fx * 12) or w:water(ex + fz * 12, ez - fx * 12) then dry = false break end
                    end
                    if dry then
                        local side, at = 1, town or { x = x, z = z }
                        if town and (town.x - x) * fz - (town.z - z) * fx < 0 then side = -1 end
                        cost = 20 * (high - low) + abs(i / 4 * spread[1]) * 0.4 + abs(off) + abs(k / 2 * spread[3]) * 3
                        -- too near to climb over it; where the highway lies on a hill the line goes under it
                        for _, gate in ipairs(gates) do
                            local gap = abs(gate.at - i / 4 * spread[1]) - L / 2
                            if gap < set.Ramp and gate.y - y < 7 then cost = cost + (set.Ramp - gap) end
                        end
                        -- up on a bank or down in a cutting as well, where that is asked for
                        for up = -(lift or 0), lift or 0, lift and lift / 2 or 1 do
                            count = count + 1
                            list[count] = { x = bx, z = bz, y = y + up, yaw = yaw, ox = bx + fx * L, oz = bz + fz * L, side = side, length = L, town = at, cost = cost + abs(up) * 12 }
                        end
                    end
                end
            end end
        end
        if count > 0 then break end
    end
    table.sort(list, function(p, q) if p.cost ~= q.cost then return p.cost < q.cost end if p.x ~= q.x then return p.x < q.x end if p.z ~= q.z then return p.z < q.z end if p.yaw ~= q.yaw then return p.yaw < q.yaw end return p.y < q.y end)
    local good, bend = {}, set.Bends[#set.Bends]
    local function away(x, z, yaw, y) return g:escape({ from = { x = x, z = z, yaw = yaw, y = y }, radius = bend.radius, grade = bend.grade, ease = set.Ease, distance = 200, limit = 3000 }) end
    for _, p in ipairs(list) do
        if #good >= set.Choice * (lift and 4 or 1) then break end
        if away(p.ox, p.oz, p.yaw, p.y) and away(p.x, p.z, (p.yaw + 180) % 360, p.y) then good[#good + 1] = p end
    end
    return good
end

-- Lines and straights one after the other as one line with one step. Places between two others lie on the bend between them.
local function together(list)
    local p, many, at, stretches = {}, 0, 0, {}
    for _, l in ipairs(list) do
        local was = l.places
        local n = #was / 4
        for i = many > 0 and 1 or 0, n - 1 do
            local q = i * 4
            many = many + 1
            p[many] = { s = at + i * l.step, x = was[q + 1], y = was[q + 2], z = was[q + 3], yaw = was[q + 4] }
        end
        for _, s in ipairs(l.stretches or {}) do
            local last = stretches[#stretches]
            if last and last.kind == s.kind and s.kind == 'ground' then last.to = at + s.to last.most = max(last.most or 0, s.most or 0)
            else local t = {} for k, v in pairs(s) do t[k] = v end t.from, t.to = at + s.from, at + s.to stretches[#stretches + 1] = t end
        end
        at = at + (n - 1) * l.step
    end
    local n = max(1, floor(at / list[1].step + 0.5))
    local now = {}
    local out = { places = now, step = at / n, length = at, stretches = stretches, crossings = {}, cost = 0, faults = {} }
    local k = 1
    for i = 0, n do
        local s = min(at, i * out.step)
        while p[k + 2] and p[k + 1].s <= s do k = k + 1 end
        local a, b = p[k], p[k + 1]
        local d = b.s - a.s local t = d > 0 and max(0, min(1, (s - a.s) / d)) or 0
        local tt, ttt, ya, yb = t * t, t * t * t, rad(a.yaw), rad(b.yaw)
        local h1, h2, h3, h4 = 2 * ttt - 3 * tt + 1, ttt - 2 * tt + t, 3 * tt - 2 * ttt, ttt - tt
        local q = i * 4
        now[q + 1] = h1 * a.x + h2 * d * sin(ya) + h3 * b.x + h4 * d * sin(yb)
        now[q + 2] = a.y + (b.y - a.y) * t
        now[q + 3] = h1 * a.z + h2 * d * cos(ya) + h3 * b.z + h4 * d * cos(yb)
        now[q + 4] = (a.yaw + turn(a.yaw, b.yaw) * t) % 360
    end
    for _, l in ipairs(list) do out.cost = out.cost + (l.cost or 0) out.radius = l.radius and min(out.radius or 1e9, l.radius) or out.radius end
    return out
end

-- How far a line leaves the drawing: the most, and where.
local function beside(line, c)
    local most, x, z = 0, nil, nil
    for i = 1, #line.places, 4 * 8 do
        local _, d = c.near(line.places[i], line.places[i + 2])
        if d > most then most, x, z = d, line.places[i], line.places[i + 2] end
    end
    return most, x, z
end

-- The end of a switch: its straight way (Conn_B) or its branch (Conn_C), as a place to go on from.
local function leaves(sw, branch)
    local a, R = rad(sw.angle), sw.radius
    local ahead, off = R * sin(a), branch and sw.hand * R * (1 - cos(a)) or 0
    local s, c = sin(rad(sw.yaw)), cos(rad(sw.yaw))
    return { x = sw.x + s * ahead + c * off, z = sw.z + c * ahead - s * off, y = sw.y, yaw = (sw.yaw + (branch and sw.hand * sw.angle or 0)) % 360 }
end

local function straight(p) -- as a line
    local n = max(1, floor(p.length / 4 + 0.5))
    local t = { places = {}, step = p.length / n, stretches = { { kind = 'ground', from = 0, to = p.length, most = 0 } } }
    for i = 0, n do local q, d = #t.places, i * t.step t.places[q + 1], t.places[q + 2], t.places[q + 3], t.places[q + 4] = p.x + sin(rad(p.yaw)) * d, p.y, p.z + cos(rad(p.yaw)) * d, p.yaw end
    return t
end

--- The ground with a strip of so many metres on both sides of the drawing, one for every width that is asked for. What is
--- laid is in all of them.
function W.Strips(w, set, land, curves)
    local all, laid = {}, {}
    return {
        get = function(wide)
            if not all[wide] then
                local g = W.LineGround(w, set, land) strip(g, curves, wide)
                for _, l in ipairs(laid) do g:line(l[1], l[2]) end
                all[wide] = g
            end
            return all[wide]
        end,
        line = function(line, clear) laid[#laid + 1] = { line, clear } for _, g in pairs(all) do g:line(line, clear) end end,
    }
end

--- From place to place in the order of sites, each time the cheapest way in the narrowest strip that has one:
--- { stations, lines, closed, left }. Where it cannot go on, the place before is chosen again.
function W.Walk(w, grids, sites, closed, set, note)
    local net = { stations = {}, lines = {}, closed = false, left = {}, cost = 0 }
    -- drawn: metres of the drawing between the two. A line that is much longer is only taken when no other is found.
    local function leg(from, to, drawn)
        local why, long
        for _, t in ipairs(set.Tries) do
            local wide, bend = set.Widths[min(t[1], #set.Widths)], set.Bends[min(t[2], #set.Bends)]
            local line, no = W.Search(grids.get(wide), from, to, { Radius = bend.radius, Grade = bend.grade, Ease = set.Ease, Rounding = set.Rounding, Free = set.StationLength, Limit = set.Limit }, note)
            if line then
                line.radius = bend.radius
                if line.length < drawn * set.Longer + 100 then return line end
                if not long or line.length < long.length then long = line end
            end
            why = why or no
            if W.Late(note) then break end
        end
        return long, why
    end
    local function drawn(a, b) local d = a.s and b.s and b.s - a.s or 1e9 if d <= 0 and closed then d = d + closed end return d > 0 and d or 1e9 end
    local last = closed and #sites or #sites - 1
    local way, k, again = { { place = sites[1][1], n = 1 } }, 1, {}
    while k <= last do
        local here, ends = way[#way], {}
        if W.Late(note) and #way > 1 and closed ~= false then net.left[#net.left + 1] = 'no more time for the rest of the line' break end
        if k == #sites then ends[1] = way[1].place else for _, p in ipairs(sites[k + 1]) do if not p.dead then ends[#ends + 1] = p end end end
        local line, why = nil, 'no place left'
        local ready = here.place.onward
        if ready and #ends == 1 then line = ready line.goal = 1
        elseif #ends > 0 then line, why = leg({ x = here.place.ox, z = here.place.oz, yaw = here.place.yaw, y = here.place.y }, ends, drawn(here.place.stop, ends[1].stop, k == #sites)) end
        if line then
            if here.line then grids.line(here.line, 20) end
            way[#way + 1] = { place = ends[line.goal], line = line, n = k + 1 }
            k = k + 1
        elseif #way > 1 and #sites[k] > 1 and not W.Hurry(note) and here.n == k and (again[k] or 0) < set.Again and #ends > 0 then
            again[k] = (again[k] or 0) + 1
            for _, p in ipairs(sites[k]) do if dist(p.x, p.z, here.place.x, here.place.z) < 60 then p.dead = true end end
            way[#way], k = nil, k - 1
        else
            net.left[#net.left + 1] = ('no line from %s to %s: %s'):format(tostring(here.place.stop.name or 'a switch'), tostring((ends[1] and ends[1].stop or {}).name or 'a switch'), tostring(why))
            k = k + 1
        end
    end
    local function stand(p)
        local s = { id = #net.stations + 1, x = p.x, y = p.y, z = p.z, yaw = p.yaw, side = p.side, stop = p.stop, length = p.length, places = straight(p).places }
        net.stations[s.id] = s
        return s
    end
    local at = stand(way[1].place)
    for i = 2, #way do
        local to = way[i].n == #sites + 1 and net.stations[1] or stand(way[i].place)
        local l = way[i].line l.id, l.from, l.to = i - 1, at.id, to.id
        net.lines[i - 1], net.cost, at = l, net.cost + l.cost, to
    end
    net.closed = closed ~= false and #way > 1 and at.id == 1
    return net
end

--- What was drawn, or nil.
function W.Drawn(w, settings)
    local own = settings.Lines
    if type(own) ~= 'table' then
        local ok, saved = pcall(function() return w:load('raillines') end)
        own = ok and saved or nil
    end
    if type(own) ~= 'table' then return nil end
    local lines = own.lines or own
    local good = {}
    for i, l in ipairs(lines) do
        local points = type(l) == 'table' and (l.points or l) or nil
        local fine = type(points) == 'table' and #points >= (l.closed and 3 or 2)
        if fine then for _, q in ipairs(points) do if type(q) ~= 'table' or type(q.x or q[1]) ~= 'number' or type(q.z or q[2]) ~= 'number' then fine = false end end end
        if fine then good[#good + 1] = { points = points, closed = l.closed == true, joins = l.joins == true or #good > 0 }
        else print(('railway: drawn line %d is left out: it needs points { x, z }, two or more, three for a closed one'):format(i)) end
    end
    -- the roads of the same drawing: the line goes over its highways, and no station stands where one crosses
    local highways, roads = {}, {}
    for _, r in ipairs(type(own.roads) == 'table' and own.roads or {}) do
        if type(r) == 'table' and type(r.points) == 'table' and #r.points >= 2 then
            local line = {}
            for i, q in ipairs(curve(r.points, r.closed)) do line[i * 2 - 1], line[i * 2] = q.x, q.z end
            local road = { line = line, highway = r.kind == 'highway', width = tonumber(r.width) or r.kind == 'highway' and 26 or r.kind == 'provincial' and 17 or 12 }
            roads[#roads + 1] = road
            if r.kind == 'highway' then highways[#highways + 1] = road end
        end
    end
    return good[1] and { lines = good, highways = highways, roads = roads, over = type(own.over) == 'table' and own.over or {}, stations = type(own.stations) == 'table' and own.stations or {} } or nil
end

--- The railway along the drawing, in the same form as W.Main: { stations, lines, towns, closed, junctions, note }.
--- apart: stations and switches stay Ramp metres from a highway that crosses the line, where they can.
function W.Follow(w, drawn, settings, own, apart)
    local set = {} for k, v in pairs(W.MainLine) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    for k, v in pairs(W.Drawing) do set[k] = v end
    for k, v in pairs(own or {}) do set[k] = v end
    set.Roads = drawn.roads
    if not apart then set.Ramp = nil end
    local note = { searched = 0, looked = 0, faults = {}, left = {} }
    local function say(...) note.left[#note.left + 1] = string.format(...) end
    local curves = {}
    for i, l in ipairs(drawn.lines) do curves[i] = curve(l.points, l.closed) end
    W.Watch(note, set.Work, set.Seconds)
    set.Coast = -1e9 -- who draws a line along the coast wants it there
    local land = W.Survey(w, set, curves)
    local ring = curves[1]

    -- who stops where
    local stops = {} for i in ipairs(curves) do stops[i] = {} end
    for _, st in ipairs(drawn.stations) do
        local line, at, least = nil, nil, set.Reach
        -- the main line first: a town where another line joins it has one station
        for i, c in ipairs(curves) do local s, d = c.near(st.x or st[1], st.z or st[2]) if d < least and line ~= 1 then line, at, least = i, s, d end end
        if line then stops[line][#stops[line] + 1] = { s = at, name = st.name, town = { x = st.x or st[1], z = st.z or st[2] } }
        else say('no station for %s: no line within %d m', tostring(st.name), set.Reach) end
    end
    if #stops[1] == 0 then
        local n = max(ring.closed and 3 or 2, floor(ring.length / set.Every + 0.5))
        for i = 1, n do stops[1][i] = { s = ring.closed and (i - 0.5) * ring.length / n or (i - 1) * ring.length / (n - 1) } end
    end

    -- where the other lines join: two places on the main line, one for each direction, and one on the line itself
    local joints = {}
    for i = 2, #curves do for e = 1, 2 do
        local c = curves[i]
        local tip = c.at(e == 1 and 0 or c.length)
        local s, d = ring.near(tip.x, tip.z)
        if d < set.Reach then
            local in_ = c.at(e == 1 and 250 or c.length - 250)
            local home = ring.at(s)
            local way = deg(atan2(in_.x - home.x, in_.z - home.z)) % 360
            local with = turn(home.yaw, way) -- how far a train that goes along the drawing turns to get onto it
            local function room(a) return set.JoinRadius * math.tan(rad(min(140, abs(a)) / 2)) + 100 end
            local one, two = room(with), room(180 - abs(with))
            -- on a slope they stand further apart: the line has to climb from one to the other
            local grade = set.Bends[1].grade * 0.6
            for _ = 1, 16 do
                local a, b = ring.at(s - one), ring.at(s + two)
                if abs(w:height(a.x, a.z) - w:height(b.x, b.z)) <= (one + two - set.JoinStraight - 100) * grade then break end
                one, two = one + 40, two + 40
            end
            joints[#joints + 1] = { line = i, e = e, far = max(one, two), hand = with > 0 and 1 or -1 }
            for k, off in ipairs({ -one, two }) do stops[1][#stops[1] + 1] = { s = s + off, joint = #joints, k = k } end
        end
    end end
    if ring.closed then for _, st in ipairs(stops[1]) do st.s = st.s % ring.length end end
    -- a station gives way to a switch
    for _, st in ipairs(stops[1]) do if not st.joint then for _, o in ipairs(stops[1]) do if o.joint then
        local gap = st.s - o.s if ring.closed then gap = (gap + ring.length / 2) % ring.length - ring.length / 2 end
        local need = set.StationLength / 2 + set.JoinStraight / 2 + 330
        if abs(gap) < need then st.s = o.s + (gap < 0 and -need or need) st.moved = true end
    end end end end
    if ring.closed then for _, st in ipairs(stops[1]) do st.s = st.s % ring.length end end

    local grids = W.Strips(w, set, land, curves)
    local sites = {}
    table.sort(stops[1], function(a, b) return a.s < b.s end)
    for _, st in ipairs(stops[1]) do
        local L, found = st.joint and set.JoinStraight or set.StationLength, {}
        for _, wide in ipairs(set.Widths) do
            if #found == 0 then found = places(w, grids.get(wide), ring, st.s, L, st.joint and { 120, 50, 10 } or { 200, min(120, wide), 20 }, set, st.town, st.joint and set.Raise or nil) end
        end
        for _, p in ipairs(found) do p.stop = st end
        st.found = found
        if #found > 0 then sites[#sites + 1] = found else say('no place for %s', st.joint and 'a switch' or 'the station of ' .. tostring(st.name)) end
    end
    -- the two places for the switches of one joint are chosen together: between them is little room to climb
    for i in ipairs(joints) do
        local one, two for _, st in ipairs(stops[1]) do if st.joint == i then if st.k == 1 then one = st else two = st end end end
        if one and two and #one.found > 0 and #two.found > 0 then
            local from = {} for n, p in ipairs(one.found) do from[n] = { x = p.ox, z = p.oz, yaw = p.yaw, y = p.y, cost = p.cost } end
            local short
            for _, t in ipairs(set.Tries) do
                local wide, bend = set.Widths[min(t[1], #set.Widths)], set.Bends[min(t[2], #set.Bends)]
                local line, no = W.Search(grids.get(wide), from, two.found, { Radius = bend.radius, Grade = bend.grade, Ease = set.Ease, Rounding = set.Rounding, Free = 100, Limit = set.Limit }, note)
                local a, b = line and one.found[line.start], line and two.found[line.goal]
                -- no round trip to climb a few metres
                if line then
                    line.radius = bend.radius
                    if not short or line.length < short.line.length then short = { line = line, a = a, b = b } end
                    if line.length < 1.35 * dist(a.ox, a.oz, b.x, b.z) then break end
                end
                if W.Hurry(note) then break end
            end
            if short then
                for n = #one.found, 1, -1 do one.found[n] = nil end for n = #two.found, 1, -1 do two.found[n] = nil end
                one.found[1], two.found[1] = short.a, short.b
                short.a.onward = short.line
            end
        end
    end
    local best = #sites >= 2 and W.Walk(w, grids, sites, ring.closed and ring.length or false, set, note) or nil
    if not best then return { stations = {}, lines = {}, towns = {}, junctions = {}, closed = false, note = note } end
    for _, l in ipairs(best.left) do note.left[#note.left + 1] = l end

    -- the places of the switches are no stations: the line goes on through them
    local net = { stations = {}, lines = {}, towns = {}, closed = best.closed, junctions = {}, note = note, cost = best.cost, drawn = true }
    local all, from = best.stations, {}
    for _, l in ipairs(best.lines) do from[l.from] = l end
    local first = nil
    for _, s in ipairs(all) do if not s.stop.joint and not first then first = s end end
    if not best.closed then first = all[1] end
    local here, line, on = first, nil, {}
    local spots = {}
    local function station(s)
        local id = #net.stations + 1
        net.stations[id] = { id = id, x = s.x, y = s.y, z = s.z, yaw = s.yaw, side = s.side, length = s.length, places = s.places, name = s.stop.name }
        net.towns[id] = { x = s.stop.town and s.stop.town.x or s.x, z = s.stop.town and s.stop.town.z or s.z, radius = set.TownRadius, station = id, own = s.stop.town ~= nil }
        return id
    end
    if first then
        local id, seen = station(first), 0
        while from[here.id] and seen <= #all do
            seen = seen + 1
            line = line or { from = id, list = {} }
            local leg = from[here.id]
            line.list[#line.list + 1] = leg
            here = all[leg.to]
            if here.stop.joint and here ~= first then
                local before = 0 for _, l in ipairs(line.list) do before = before + (#l.places / 4 - 1) * l.step end
                spots[#spots + 1] = { stop = here.stop, line = #net.lines + 1, at = before, p = here }
                line.list[#line.list + 1] = straight(here)
            end
            if not here.stop.joint or here == first or not from[here.id] then
                local whole = together(line.list)
                whole.id, whole.from, whole.to = #net.lines + 1, line.from, here == first and 1 or station(here)
                -- the straights with switches stay as they are, whatever else is done to the line
                whole.fixed = {}
                for _, s in ipairs(spots) do if s.line == whole.id then whole.fixed[#whole.fixed + 1] = { from = s.at, to = s.at + s.p.length } end end
                net.lines[whole.id], line, id = whole, nil, whole.to
            end
            if here == first then break end
        end
    end
    local most, x, z = 0, nil, nil
    for _, l in ipairs(net.lines) do local d, a, b = beside(l, ring) if d > most then most, x, z = d, a, b end end
    say('the drawn line is followed; at most %d m beside it%s', floor(most), x and (', at %d, %d'):format(floor(x), floor(z)) or '')
    W.Join(w, net, { drawn = drawn, curves = curves, joints = joints, spots = spots, stops = stops, land = land, grids = grids, straight = straight, places = places, strip = strip, leaves = leaves, beside = beside, together = together, dist = dist, say = say }, set)
    return net
end
