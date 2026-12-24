-- d8-rails: the main line, laid over the bare land before there is a town: one loop with long bends, round the middle of the
-- land, with stations where a town has room beside it. Only thinks: gives back stations, lines and wishes for towns.
D8World = D8World or {}
local W = D8World
local sin, cos, abs, floor, max, min, sqrt, rad = math.sin, math.cos, math.abs, math.floor, math.max, math.min, math.sqrt, math.rad

W.MainLine = {
    -- tightest bend (m) and steepest slope: the first that gives a line is taken
    Bends = { { radius = 300, grade = 0.02 }, { radius = 220, grade = 0.025 }, { radius = 150, grade = 0.03 } },
    Again = 4,                          -- how often another place is tried for a station the line cannot go on from
    Rounds = 6,                         -- how often the loop is laid, each time from another station; the best one stays
    Ease = 60, Rounding = 120,          -- metres in which a bend begins, and in which a slope changes
    Place = 0.62,                       -- where the loop lies: 0 is the middle of the land, 1 its shore
    Every = 1900,                       -- metres between two stations, about
    Least = 4, Most = 12,               -- stations on the loop
    StationLength = 160,                -- straight, level track at a station
    Edge = 450, Shore = 90,             -- metres the line stays away from the edge of the world, and a station from water
    Away = 900,                         -- how far a line must get from a station, at both ends, for the place to count
    Choice = 30,                        -- the most places for one station that are weighed against each other
    Coast = 330,                        -- on an island: metres inland the line stays at least, past the deadly strip along the shore
    TownAway = 420,                     -- from the track to the middle of the town beside it
    TownRadius = 500,                   -- how far from there the town may begin
    -- a cutting deeper than MaxCut becomes a tunnel; Tunnel is what a metre of it costs beside a metre over flat ground (1),
    -- Portal what its two ends cost together; without a price there are no tunnels
    MaxCut = 12, Tunnel = 4, Portal = 300,
    -- a loop with a tunnel of at least LongTunnel metres may cost so much more than one without (metres of flat line)
    LongTunnel = 300, TunnelWish = 1500,
    Cover = 8, ShortTunnel = 40,        -- the least ground over the rails in a tunnel, and the shortest tunnel
    Limit = 60000,                      -- the most places a search looks at
    MaxBridge = 28,                     -- the highest bridge (m)
    Work = 2000000,                     -- looks at so many places in all, then the best line so far stays
    Seconds = 80,                       -- the same after so many seconds: for a slow machine (a step may take day8_worldStepSeconds, 120)
}

-- the map of costs, with what a tunnel costs and how deep a cutting may be
function W.LineGround(w, set, land)
    local g = w:grid({ cell = 16 })
    g:weights({ maxCut = set.MaxCut, tunnel = set.Tunnel, bridge = set.OverWater or W.Rivers.Price, portal = set.Portal, cover = set.Cover, shortTunnel = set.ShortTunnel, maxBridge = set.MaxBridge })
    g:edge(set.Edge)
    for _, p in ipairs(land.shores) do g:area(p[1], p[2], set.Band or W.Rivers.Band, set.Beside or W.Rivers.Beside) end
    for _, p in ipairs(land.shut) do g:area(p[1], p[2], land.cell * 0.75) end
    if set.Prepare then set.Prepare(g) end
    return g
end
local ground = W.LineGround

local function dist(ax, az, bx, bz) return sqrt((ax - bx) ^ 2 + (az - bz) ^ 2) end

-- the land in squares: heights, where it is wet, and its middle
-- curves: only what lies along these is looked at for shores
function W.Survey(w, set, curves)
    local cell, half = 64, w.size / 2
    local n = floor(w.size / cell)
    local land = { cell = cell, n = n, half = half, y = {}, wet = {}, shut = {}, out = {} }
    local island = w.toCoast and w:toCoast(0, 0) ~= nil
    local sx, sz, count = 0, 0, 0
    for j = 0, n - 1 do for i = 0, n - 1 do
        local x, z, at = (i + 0.5) * cell - half, (j + 0.5) * cell - half, j * n + i
        -- a river is narrower than a square: it is looked for in nine places
        local wet = w:water(x, z) and 2 or 0
        for a = -21, 21, 21 do for b = -21, 21, 21 do if wet < 2 and w:water(x + a, z + b) then wet = wet + 1 end end end
        land.y[at], land.wet[at] = w:height(x, z), wet >= 2
        if island and w:toCoast(x, z) < set.Coast then land.out[at] = true land.shut[#land.shut + 1] = { x, z } end
        if not land.wet[at] and not land.out[at] and max(abs(x), abs(z)) < half - set.Edge then sx, sz, count = sx + x, sz + z, count + 1 end
    end end
    land.shores = {}
    for _, p in ipairs(W.Shores(w, -half + 32, half - 32)) do
        if max(abs(p[1]), abs(p[2])) < half - set.Edge and not (island and w:toCoast(p[1], p[2]) < set.Coast) then land.shores[#land.shores + 1] = p end
    end
    land.x, land.z = count > 0 and sx / count or 0, count > 0 and sz / count or 0
    function land.at(x, z)
        local i, j = floor((x + half) / cell), floor((z + half) / cell)
        if i < 0 or j < 0 or i >= n or j >= n then return nil end
        return land.y[j * n + i], land.wet[j * n + i], land.out[j * n + i]
    end
    return land
end

-- from the middle of the land outwards: how far until the sea or the edge (a lake or a river is passed over)
local function reach(land, a, set)
    local d, dry = 0, 0
    while true do
        local x, z = land.x + sin(a) * d, land.z + cos(a) * d
        if max(abs(x), abs(z)) > land.half - set.Edge then return d end
        local y, wet, out = land.at(x, z)
        if out then return d end
        if not wet then dry = d elseif d - dry > 500 then return dry end
        d = d + land.cell
    end
end

-- how good a place is for a town: how far its ground lies from the level of the track; wet ground counts heavily
local function room(land, x, z, level)
    local sum = 0
    for dx = -2, 2 do for dz = -2, 2 do
        local y, wet = land.at(x + dx * 100, z + dz * 100)
        sum = sum + (not y and 60 or wet and 40 or min(abs(y - level), 40))
    end end
    return sum / 25
end

-- places for a station round one direction from the middle, the best first
local function places(w, g, land, a, step, set)
    local list, L = {}, set.StationLength
    for turn = -2, 2 do
        local b = a + turn * step * 0.16
        local far = reach(land, b, set)
        for out = -4, 3 do
            local r = far * (set.Place + out * 0.06)
            local x, z = land.x + sin(b) * r, land.z + cos(b) * r
            for lean = -30, 30, 15 do
                local yaw = (math.deg(b) + 90 + lean) % 360
                local s, c = sin(rad(yaw)), cos(rad(yaw))
                local bx, bz = x - s * L / 2, z - c * L / 2
                local cost, y, low, high = g:straight(bx, bz, yaw, L)
                if cost and high - low < 7 then
                    local dry = true
                    local near = false
                    for _, q in ipairs(land.shores) do if dist(q[1], q[2], x, z) < set.Shore + L then near = true break end end
                    local function look(d, e) if dry and w:water(x + c * d + s * e, z - s * d + c * e) then dry = false end end
                    if near then
                        for e = -L / 2, L / 2, 40 do for d = -set.Shore, set.Shore, 4 do look(d, e) end end
                        for d = -12, 12, 12 do for e = -L / 2 - 20, L / 2 + 20, 4 do look(d, e) end end
                    end
                    if dry then
                        local right, left = room(land, x + c * set.TownAway, z - s * set.TownAway, y), room(land, x - c * set.TownAway, z + s * set.TownAway, y)
                        local side = right <= left and 1 or -1
                        list[#list + 1] = { x = bx, z = bz, y = y, yaw = yaw, ox = bx + s * L, oz = bz + c * L, side = side, town = { x = x + side * c * set.TownAway, z = z - side * s * set.TownAway },
                            cost = 20 * (high - low) + 25 * min(right, left) + abs(out) * 40 + abs(turn) * 40 + abs(lean) * 3 }
                    end
                end
            end
        end
    end
    table.sort(list, function(p, q) if p.cost ~= q.cost then return p.cost < q.cost end if p.x ~= q.x then return p.x < q.x end if p.z ~= q.z then return p.z < q.z end return p.yaw < q.yaw end)
    -- only places a train gets away from, at both ends
    local good = {}
    local function away(x, z, yaw, y) return g:escape({ from = { x = x, z = z, yaw = yaw, y = y }, radius = set.Bends[1].radius, grade = set.Bends[1].grade, ease = set.Ease, distance = set.Away, limit = 3000 }) end
    for _, p in ipairs(list) do
        if #good >= set.Choice then break end
        if away(p.ox, p.oz, p.yaw, p.y) and away(p.x, p.z, (p.yaw + 180) % 360, p.y) then good[#good + 1] = p end
    end
    return good
end

-- the loop once, begun at one of the sites: { stations, lines, towns, closed, cost }; nil when it gets dearer than bound
function W.Loop(w, land, sites, first, set, note, bound)
    local g = ground(w, set, land)
    local net = { stations = {}, lines = {}, towns = {}, closed = false, cost = 0, left = {} }

    local function leg(from, to)
        local why
        for _, bend in ipairs(set.Bends) do
            local line, no = W.Search(g, from, to, { Radius = bend.radius, Grade = bend.grade, Ease = set.Ease, Rounding = set.Rounding, Free = set.StationLength, Limit = set.Limit }, note)
            if line then
                -- slantwise over a river: that place gets dearer and the line looks for another; the squarest one stays
                local angle, x, z = W.Slant(w, line)
                for _ = 1, set.OverAgain or W.Rivers.Again do
                    if not angle or angle >= (set.Square or W.Rivers.Square) or W.Hurry(note) then break end
                    g:area(x, z, 48, 12)
                    local other = W.Search(g, from, to, { Radius = bend.radius, Grade = bend.grade, Ease = set.Ease, Rounding = set.Rounding, Free = set.StationLength, Limit = set.Limit }, note)
                    if not other then break end
                    local now, ox, oz = W.Slant(w, other)
                    if not now or now > angle then line, angle, x, z = other, now, ox, oz else x, z = ox, oz end
                end
                -- a round with a slanting bridge counts as longer, so one without is chosen when there is one
                if angle then line.cost = line.cost + max(0, (set.Square or W.Rivers.Square) - angle) * 40 end
                line.radius = bend.radius
                return line
            end
            why = no
            if W.Late(note) then break end
        end
        return nil, why
    end
    local function exit(s) return { x = s.ox, z = s.oz, yaw = s.yaw, y = s.y } end
    local function track(p)
        local t = {}
        for d = 0, p.length or set.StationLength, 4 do local q = #t t[q + 1], t[q + 2], t[q + 3], t[q + 4] = p.x + sin(rad(p.yaw)) * d, p.y, p.z + cos(rad(p.yaw)) * d, p.yaw end
        return t
    end
    local function stand(p)
        local s = { id = #net.stations + 1, x = p.x, y = p.y, z = p.z, yaw = p.yaw, side = p.side, stop = p.stop, length = p.length or set.StationLength, places = track(p) }
        net.stations[s.id] = s
        net.towns[s.id] = { x = p.town.x, z = p.town.z, radius = set.TownRadius, station = s.id }
        return s
    end
    local function lay(line, from, to) line.id, line.from, line.to = #net.lines + 1, from.id, to.id net.lines[line.id] = line net.cost = net.cost + line.cost end

    -- from there round, each time to the place that is cheapest to get to. Where the line cannot go on from a station, that
    -- place does not count any more and the one before it looks for another.
    local begin = nil
    for _, p in ipairs(sites[first]) do if not p.dead then begin = p break end end
    if not begin then net.cost = 1e9 return net end
    g:line({ places = track(begin) }, 20)
    local way, again, k = { { place = begin } }, {}, 1
    local last = set.Open and #sites - 1 or #sites -- an open line does not come back
    while k <= last do
        local spent = 0
        for _, one in ipairs(way) do spent = spent + (one.line and one.line.cost or 0) end
        if spent > bound + set.TunnelWish then return nil end
        if W.Late(note) then
            if bound < math.huge then return nil end -- there is a better one
            net.left[#net.left + 1] = ('no more time: the line stops at station place %d of %d'):format(#way, #sites)
            break
        end
        local here, ends = way[#way], { }
        if k == #sites then ends[1] = begin
        else for _, p in ipairs(sites[(first + k - 1) % #sites + 1]) do if not p.dead then ends[#ends + 1] = p end end end
        local line, why = nil, 'no place for a station'
        if #ends > 0 then line, why = leg(exit(here.place), ends) end
        if line then
            if here.line and not here.drawn then g:line(here.line, 20) g:line({ places = track(here.place) }, 20) here.drawn = true end
            way[#way + 1] = { place = ends[line.goal], line = line, k = k }
            k = k + 1
        elseif #ends > 0 and here.line and not here.drawn and not W.Hurry(note) and (again[here.k] or 0) < set.Again then
            again[here.k] = (again[here.k] or 0) + 1
            for _, p in ipairs(sites[(first + here.k - 1) % #sites + 1]) do if dist(p.x, p.z, here.place.x, here.place.z) < 300 then p.dead = true end end
            way[#way], k = nil, here.k
        else
            net.left[#net.left + 1] = k == #sites and 'the loop does not close: ' .. tostring(why) or ('no line to station place %d: %s'):format(k + 1, tostring(why))
            k = k + 1
        end
    end
    local at = stand(begin)
    local home = at
    for i = 2, #way do
        local to = way[i].k == #sites and home or stand(way[i].place)
        lay(way[i].line, at, to) at = to
    end
    net.closed = #way > 1 and at == home
    local wish = 0
    for _, line in ipairs(net.lines) do for _, s in ipairs(line.stretches) do if s.kind == 'tunnel' and s.to - s.from >= set.LongTunnel then wish = set.TunnelWish end end end
    net.cost = net.cost - wish + (net.closed and 0 or 1e6) + (#sites - #net.stations) * set.Every
    return net
end

local loop = W.Loop

local survey = W.Survey

--- The main line: { stations, lines, towns, closed, note }. towns are wishes, one beside every station.
function W.Main(w, settings)
    local set = {} for k, v in pairs(W.MainLine) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    local note = { searched = 0, looked = 0, faults = {}, left = {} }
    W.Watch(note, set.Work, set.Seconds)
    local land = survey(w, set)
    local g = ground(w, set, land)

    -- how many stations: from the length of the loop as it would be without hills
    local round, px, pz = 0, nil, nil
    for i = 0, 72 do
        local a = i / 72 * 2 * math.pi local r = reach(land, a, set) * set.Place
        local x, z = land.x + sin(a) * r, land.z + cos(a) * r
        if px then round = round + sqrt((x - px) ^ 2 + (z - pz) ^ 2) end
        px, pz = x, z
    end
    local n = max(set.Least, min(set.Most, floor(round / set.Every + 0.5)))
    local sites, step = {}, 2 * math.pi / n
    for i = 1, n do
        local found = places(w, g, land, (i - 0.5) * step, step, set)
        if #found > 0 then sites[#sites + 1] = found else note.left[#note.left + 1] = ('no place for a station at %d degrees'):format(math.deg((i - 0.5) * step)) end
    end
    if #sites < 2 then return { stations = {}, lines = {}, towns = {}, closed = false, note = note } end
    -- the best places first to begin at
    local order = {}
    for i = 1, #sites do order[i] = i end
    table.sort(order, function(p, q) if sites[p][1].cost ~= sites[q][1].cost then return sites[p][1].cost < sites[q][1].cost end return p < q end)
    local best
    for i = 1, min(set.Rounds, #order) do
        local net = loop(w, land, sites, order[i], set, note, best and best.cost or math.huge)
        if net and (not best or net.cost < best.cost) then best = net end
        if DEBUG then print(('round %d: %.1f s, work %d, %s'):format(i, note.time(), note.work, net and ('%.0f, %s'):format(net.cost, net.closed and 'closed' or 'open') or 'given up')) end
        if W.Late(note) then break end
    end
    note.took = note.time()
    for _, l in ipairs(best.left) do note.left[#note.left + 1] = l end
    best.left, best.note = nil, note
    return best
end
