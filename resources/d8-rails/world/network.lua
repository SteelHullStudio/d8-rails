-- d8-rails: which towns get a railway, and where it runs. Only thinks: it reads the world (w) and gives back stations and
-- lines; nothing is changed here. Runs while a server makes its world, without players, see docs of world_scripts.
D8World = D8World or {}
local W = D8World
local sin, cos, abs, floor, max, min, sqrt, rad = math.sin, math.cos, math.abs, math.floor, math.max, math.min, math.sqrt, math.rad

W.Defaults = {
    Radius = 100, Grade = 0.03,        -- tightest bend (m) and steepest slope of a line
    Ease = 20,                          -- metres in which a bend begins and ends
    StationLength = 100,                -- straight, level track along a platform
    TownGaps = { 24, 60, 110, 170 },    -- from the last street of a town to the track: the nearest that fits
    TownTiles = 6,                      -- a town has a station from this many blocks of street (150 x 150 m) on
    Junction = 250, DeadEnd = 200,      -- what a junction costs, and a station that the track cannot go on from, in metres of track
    Round = 2600,                       -- how far a line may go on from where it ends, to close a round
    Clear = 15,                         -- metres from the middle of the track to buildings and to the edge of a street block
    Edge = 180,                         -- nothing closer to the edge of the world
    Away = 600,                         -- a station only counts where a line gets this far away from it
    Limit = 250000,                     -- the most places a search looks at
    Doors = 24,                         -- the most ways into a town that are weighed against each other
}

local function dist(ax, az, bx, bz) return sqrt((ax - bx) ^ 2 + (az - bz) ^ 2) end
-- degrees between a heading and the way from a to b, 0 to 180
local function off(yaw, ax, az, bx, bz)
    local a = math.deg(math.atan2(bx - ax, bz - az)) - yaw
    a = a % 360 return a > 180 and 360 - a or a
end

-- can a train get away from here: straight on, or in a bend to one of the sides?
local function leaves(g, x, z, yaw, y, set)
    local R, best = set.Radius * 1.25, nil
    for _, bend in ipairs({ { 0, 160 }, { R, 170 }, { -R, 170 }, { 2 * R, 200 }, { -2 * R, 200 } }) do for _, first in ipairs({ 20, 90 }) do
        local cost = g:try({ from = { x = x, z = z, yaw = yaw, y = y }, parts = { { length = first }, { length = bend[2], radius = bend[1] } }, grade = set.Grade })
        if cost then cost = cost / (first + bend[2]) if not best or cost < best then best = cost end end
    end end
    return best
end

--- Places along the outer streets of a town where a station can stand, the best first: { x, z, yaw, y, cost }; x, z is where
--- the platform track begins, yaw which way it goes.
function W.Sites(g, town, set)
    local at, list, tiles, L = {}, {}, town.tiles, set.StationLength
    for i = 1, #tiles, 2 do at[tiles[i] .. ':' .. tiles[i + 1]] = true end
    for i = 1, #tiles, 2 do
        local x, z = tiles[i], tiles[i + 1]
        for _, side in ipairs({ { 0, 1, 90 }, { 0, -1, 90 }, { 1, 0, 0 }, { -1, 0, 0 } }) do
            if not at[(x + side[1] * 150) .. ':' .. (z + side[2] * 150)] then
                for _, gap in ipairs(set.TownGaps) do for _, shift in ipairs({ 0, -40, 40 }) do
                    local cx = x + 75 + side[1] * (75 + gap) + side[2] * side[2] * shift
                    local cz = z + 75 + side[2] * (75 + gap) + side[1] * side[1] * shift
                    local yaw = side[3]
                    local bx, bz = cx - sin(rad(yaw)) * L / 2, cz - cos(rad(yaw)) * L / 2
                    local cost, y, low, high = g:straight(bx, bz, yaw, L)
                    if cost and high - low < 5 then
                        -- room to go on in a straight line and bend away: at the far end, at the near end
                        local ahead = leaves(g, cx + sin(rad(yaw)) * L / 2, cz + cos(rad(yaw)) * L / 2, yaw, y, set)
                        local back = leaves(g, bx, bz, (yaw + 180) % 360, y, set)
                        local s = { ahead = ahead, back = back, town = town.id, x = bx, z = bz, yaw = yaw, y = y, cost = cost - L + 25 * (high - low) + 0.5 * gap + 60 * ((ahead or 1) + (back or 1) - 2) + 0.15 * dist(cx, cz, town.x, town.z) + abs(shift) / 4 }
                        if ahead or back then list[#list + 1] = s end
                    end
                end end
            end
        end
    end
    table.sort(list, function(a, b) if a.cost ~= b.cost then return a.cost < b.cost end if a.x ~= b.x then return a.x < b.x end return a.z < b.z end)
    return list
end

-- a station can be passed both ways: where a line comes in and where it goes on
local function ways(site, L)
    local ex, ez = site.x + sin(rad(site.yaw)) * L, site.z + cos(rad(site.yaw)) * L
    return { site = site, x = site.x, z = site.z, ox = ex, oz = ez, yaw = site.yaw }, { site = site, x = ex, z = ez, ox = site.x, oz = site.z, yaw = (site.yaw + 180) % 360 }
end

-- Looking for a line stops in time, also on a large world, with the best line so far. What counts is the work done (places
-- looked at), which is the same on every machine, so the same world gets the same line. The clock is only there for a machine
-- so slow that the resource would drop out otherwise.
function W.Watch(note, work, seconds)
    local clock = os and os.clock or function() return 0 end
    local begin = clock() or 0
    note.time = function() return (clock() or 0) - begin end
    note.work, note.most, note.seconds = 0, work, seconds
end
-- past three quarters of it a search gets one try and no station is moved any more; past all of it the looking ends
function W.Hurry(note) return note.work ~= nil and (note.work > note.most * 0.75 or note.time() > note.seconds * 0.75) end
function W.Late(note) return note.work ~= nil and (note.work > note.most or note.time() > note.seconds) end

--- A line without faults, or nil and why. Where one goes wrong it costs more to go, and it is looked for again.
function W.Search(g, from, to, set, note)
    local why = nil
    for try = 1, 4 do
        local line, no = g:path({ from = from, to = to, radius = set.Radius, grade = set.Grade, ease = set.Ease, rounding = set.Rounding, free = set.Free or 60, limit = set.Limit })
        note.searched = note.searched + 1
        note.looked = note.looked + (line and line.looked or 0)
        if note.work then note.work = note.work + 3000 + (line and line.looked or tonumber(tostring(no):match('(%d+) places')) or 0) end
        if not line then return nil, why or no end
        if #line.faults == 0 then return line end
        why = line.faults[1].what
        if W.Hurry(note) then break end
        for _, f in ipairs(line.faults) do
            note.faults[f.what] = (note.faults[f.what] or 0) + 1
            g:area(f.x, f.z, 32, 6 * try * try)
        end
    end
    return nil, why
end

--- The whole network: { stations, lines, note }.
function W.Network(w, settings)
    local set = {} for k, v in pairs(W.Defaults) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    local note = { searched = 0, looked = 0, faults = {}, left = {} }
    local g = w:grid({ cell = 8 })
    g:buildings(set.Clear, set.Clear + 25, 0.6):edge(set.Edge)

    local L, stations, lines, towns = set.StationLength, {}, {}, {}
    for _, town in ipairs(w:towns()) do
        if #town.tiles / 2 >= set.TownTiles then
            town.sites = W.Sites(g, town, set)
            if #town.sites > 0 then towns[#towns + 1] = town
            else note.left[#note.left + 1] = ('town %d: no place for a station'):format(town.id) end
        end
    end
    if #towns < 2 then return { stations = {}, lines = {}, note = note } end

    local function away(site, x, z, yaw)
        return g:escape({ from = { x = x, z = z, yaw = yaw, y = site.y }, radius = set.Radius, grade = set.Grade, ease = set.Ease, distance = set.Away })
    end
    -- the ways into a town: at each place for a station from both sides, when a train can get there
    local function doors(town)
        local list = {}
        for _, site in ipairs(town.sites) do
            if #list >= set.Doors then break end
            -- not many times nearly the same place: other sides of the town are worth more
            local near = false
            for _, way in ipairs(list) do if way.site.yaw == site.yaw and dist(way.site.x, way.site.z, site.x, site.z) < 95 then near = true break end end
            local a, b = ways(site, L)
            if near then site = {} end
            if not near and not site.tested then
                site.tested = true
                site.ahead = site.ahead and away(site, a.ox, a.oz, site.yaw) and site.ahead or nil
                site.back = site.back and away(site, site.x, site.z, b.yaw) and site.back or nil
            end
            for _, way in ipairs({ site.back and a or false, site.ahead and b or false }) do
                if way then
                    way.y, way.cost, way.on = site.y, max(0, site.cost) + (site.ahead and site.back and 0 or set.DeadEnd), way == a and site.ahead or way == b and site.back
                    list[#list + 1] = way
                end
            end
        end
        return list
    end
    local function exit(town, way, price) return { x = way.ox, z = way.oz, yaw = way.yaw, y = way.site.y, cost = price, town = town, way = way } end
    local function lay(line, from, to)
        lines[#lines + 1] = line
        line.leaves, line.from, line.to = from.line and { line = from.line, at = from.at, back = from.back } or nil, from.town and from.town.station.id, to
        g:line(line, 14)
    end
    local function stand(town, way)
        local s = { id = #stations + 1, town = town.id, x = way.x, z = way.z, yaw = way.yaw, y = way.site.y, length = L, tiles = #town.tiles / 2 }
        stations[s.id] = s
        local p = {} for d = 0, L, 4 do local q = #p p[q + 1], p[q + 2], p[q + 3], p[q + 4] = way.x + sin(rad(way.yaw)) * d, s.y, way.z + cos(rad(way.yaw)) * d, way.yaw end
        s.places = p g:line(s, 14)
        town.station, town.way = s, way
        s.open = way.on and exit(town, way, 0) or nil -- the track can go on here
        return s
    end
    -- where another line can leave (or join) the lines that lie there: straight and level for 60 m
    local function junctions(price)
        local list = {}
        for _, line in ipairs(lines) do
            local p = line.places
            for i = 41, #p - 120, 20 do
                local j = i + 60
                if abs(p[j + 1] - p[i + 1]) < 0.45 and abs(p[j + 3] - p[i + 3]) < 0.05 then
                    list[#list + 1] = { x = p[i], y = p[i + 1], z = p[i + 2], yaw = p[i + 3], cost = price, line = line, at = (i - 1) / 4 * line.step }
                    list[#list + 1] = { x = p[j], y = p[j + 1], z = p[j + 2], yaw = (p[j + 3] + 180) % 360, cost = price, line = line, at = (j - 1) / 4 * line.step, back = true }
                end
            end
        end
        return list
    end

    -- ---- the first line of a net: between the two towns that lie nearest to each other, large ones first ----
    local function begin(some)
        local couples = {}
        for i = 1, #some do for j = i + 1, #some do
            local a, b = some[i], some[j]
            couples[#couples + 1] = { a = a, b = b, d = dist(a.x, a.z, b.x, b.z) - 20 * min(#a.tiles + #b.tiles, 60) }
        end end
        table.sort(couples, function(p, q) if p.d ~= q.d then return p.d < q.d end if p.a.id ~= q.a.id then return p.a.id < q.a.id end return p.b.id < q.b.id end)
        for i = 1, min(#couples, 6) do
            local c = couples[i]
            local starts, ends = {}, doors(c.b)
            for _, way in ipairs(doors(c.a)) do if way.on then starts[#starts + 1] = exit(c.a, way, way.cost) end end
            local line = #starts > 0 and #ends > 0 and W.Search(g, starts, ends, set, note)
            if line then
                local from = starts[line.start]
                local s = stand(c.a, from.way) lay(line, from, stand(c.b, ends[line.goal]).id)
                -- the track can go on at the other side of the first station as well
                local way, site = from.way, from.way.site
                local on = way.yaw == site.yaw and site.back or way.yaw ~= site.yaw and site.ahead
                s.open = on and { x = way.x, z = way.z, yaw = (way.yaw + 180) % 360, y = site.y, cost = 0, town = c.a, way = way } or nil
                return true
            end
        end
        return false
    end

    -- ---- then it grows, every time to the town that lies nearest to it; gives back the towns it cannot reach ----
    local function grow(free)
        local tried, left = {}, {}
        while #free > 0 do
            local starts = junctions(set.Junction)
            for _, s in ipairs(stations) do if s.open then starts[#starts + 1] = s.open end end
            if #starts == 0 then for _, town in ipairs(free) do left[#left + 1] = town end break end
            local best, at = nil, nil
            for i, town in ipairs(free) do
                local d = 1e18
                for _, s in ipairs(starts) do d = min(d, dist(s.x, s.z, town.x, town.z)) end
                d = d - 8 * #town.tiles + 4000 * (tried[town.id] or 0)
                if not best or d < best then best, at = d, i end
            end
            local town = table.remove(free, at)
            local ends = doors(town)
            local line, why = nil, 'no place that a line gets away from'
            if #ends > 0 then line, why = W.Search(g, starts, ends, setmetatable({ Free = 90, Limit = set.Limit * (tried[town.id] and 2 or 1) }, { __index = set }), note) end
            if line then
                local from = starts[line.start]
                if from.town then from.town.station.open = nil end
                lay(line, from, stand(town, ends[line.goal]).id)
            else
                town.why = why
                tried[town.id] = (tried[town.id] or 0) + 1
                if #ends > 0 and tried[town.id] < 2 and #free > 0 then free[#free + 1] = town -- perhaps from what is still to come
                else left[#left + 1] = town end
            end
        end
        return left
    end

    -- land that a line cannot get across makes more than one net
    local free = towns
    while #free > 1 and begin(free) do
        local rest = {}
        for _, town in ipairs(free) do if not town.station then rest[#rest + 1] = town end end
        free = grow(rest)
    end
    for _, town in ipairs(free) do note.left[#note.left + 1] = ('town %d at %d %d: %s'):format(town.id, town.x, town.z, tostring(town.why)) end

    -- ---- rounds: where a line ends, it goes on to another one when that saves a long way back ----
    for _, s in ipairs(stations) do
        if s.open then
            local goals = {}
            for _, j in ipairs(junctions(set.Junction)) do
                local d = dist(s.open.x, s.open.z, j.x, j.z)
                if j.line.to ~= s.id and j.line.from ~= s.id and d > 200 and d < set.Round then
                    goals[#goals + 1] = { to = j, d = d * 1.15 + 2.2 * (off(s.open.yaw, s.open.x, s.open.z, j.x, j.z) + off((j.yaw + 180) % 360, s.open.x, s.open.z, j.x, j.z)) }
                end
            end
            for _, o in ipairs(stations) do if o ~= s and o.open then
                local d = dist(s.open.x, s.open.z, o.open.x, o.open.z)
                if d > 200 and d < set.Round then goals[#goals + 1] = { station = o, to = { x = o.open.x, z = o.open.z, y = o.open.y, yaw = (o.open.yaw + 180) % 360 }, d = d * 1.15 - 300 + 2.2 * (off(s.open.yaw, s.open.x, s.open.z, o.open.x, o.open.z) + off((o.open.yaw + 180) % 360, s.open.x, s.open.z, o.open.x, o.open.z)) } end
            end end
            table.sort(goals, function(a, b) if a.d ~= b.d then return a.d < b.d end if a.to.x ~= b.to.x then return a.to.x < b.to.x end return a.to.z < b.to.z end)
            local tries, seen = 0, {}
            for _, goal in ipairs(goals) do
                local key = floor(goal.to.x / 300) .. ':' .. floor(goal.to.z / 300)
                if not seen[key] and tries < 3 then
                    seen[key] = true tries = tries + 1
                    local to = goal.station and goal.to or { x = goal.to.x, z = goal.to.z, y = goal.to.y, yaw = goal.to.yaw }
                    local line = W.Search(g, s.open, to, setmetatable({ Free = 90, Limit = set.Limit / 2 }, { __index = set }), note)
                    if line then
                        lay(line, s.open, goal.station and goal.station.id or nil)
                        if goal.station then goal.station.open = nil else line.joins = { line = goal.to.line, at = goal.to.at, back = goal.to.back } end
                        s.open = nil
                        break
                    end
                end
            end
        end
    end
    for i, line in ipairs(lines) do line.id = i end
    for _, line in ipairs(lines) do for _, j in ipairs({ line.leaves or false, line.joins or false }) do if j then j.line = j.line.id end end end
    for _, s in ipairs(stations) do s.open = nil end
    return { stations = stations, lines = lines, note = note }
end
