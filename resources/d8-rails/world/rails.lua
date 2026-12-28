-- d8-rails: the railway of a new world. In the step 'first' the main line is laid over the bare land and the generator is asked
-- to keep it free and to put towns beside its stations; in 'ground', with the roads and towns there, the ground gets its last
-- shape and everything is saved with the world as 'rails'. Off unless Config.World.Enabled is true.
D8World = D8World or {}
local W = D8World
local sin, cos, rad, floor, max, min, abs = math.sin, math.cos, math.rad, math.floor, math.max, math.min, math.abs

W.Ground = {
    Bed = 6, Slope = 1.5, Blend = 6,    -- the level strip under the track, and metres sideways for one metre up or down
    Rough = 0.35,                       -- the banks go up and down like land, 0 = straight slopes, at most 0.6
    Cover = { stones = 0.4, steep = 1.75, high = 4, bare = 0.12, wet = 'dirt', wide = 2.5 },    -- stones, bare earth and mud on them; false: none
    Steep = 0.6,                        -- the same where a bridge begins in a slope
    Strip = 14,                         -- metres kept free of buildings and streets along the line
    StationStrip = 44, StationBed = 22, -- the same at a station, with room for a platform, a passing loop and a hopper
    Quiet = 40,                         -- no road crosses so close to a station, a bridge or a tunnel
    RoadsEvery = 300,                   -- on the level roads cross about every so many metres at most
    Deep = 20,                          -- a tunnel deeper than this keeps nothing free above it
    Gravel = 5, Surface = 'concrete',   -- how wide the ground under the track is painted, and with what: 'concrete' is grey like the ballast, the game's 'gravel' is sandy
    TunnelWidth = 6, TunnelHeight = 6,  -- the arch of a tunnel in metres; a train needs 4 by 5.5
    Floor = 'stone',                    -- the floor of a tunnel: 'stone', 'asphalt' or 'gravel'
    Clear = 8, Trees = 4,               -- nothing grows or lies on a strip so wide along the rails, and so many metres beside it are without trees
    Level = 4,                          -- a road at most so far above or below the rails is crossed on the level
    Ramp = 30,                          -- metres of road on both sides that climb or fall to a level crossing
}

local net, settings = nil, nil

local function options(name)
    local set = {} for k, v in pairs(W[name]) do set[k] = v end
    local own = type(settings[name]) == 'table' and settings[name] or {}
    for k, v in pairs(own) do set[k] = v end
    return set
end

-- a piece of a list of places (x, y, z, yaw, ...) as x, y, z, ...
local function piece(p, step, from, to)
    local t, q = {}, 0
    for i = max(0, floor(from / step + 0.5)), min(#p / 4 - 1, floor(to / step + 0.5)) do
        t[q + 1], t[q + 2], t[q + 3] = p[i * 4 + 1], p[i * 4 + 2], p[i * 4 + 3]
        q = q + 3
    end
    return q >= 6 and t or nil
end

-- calls w:<name> with one option that an older Day8Core does not know: that one refuses it and then goes without
local told = {}
local function newer(w, name, options, key, value)
    if value ~= nil then
        local more = { [key] = value }      -- a copy: a key that was once in a table is still seen there when it is nil again
        for k, v in pairs(options) do more[k] = v end
        local ok, got = pcall(w[name], w, more)
        if ok then return got end
        if not told[key] then told[key] = true print('railway: without ' .. key .. ' = ' .. tostring(value) .. ': ' .. tostring(got)) end
    end
    return w[name](w, options)
end
W.Newer = newer

-- the ground under a track looks like its ballast, from near by and from so far that only the ground is seen
local function bed(w, set, line) newer(w, 'paint', { line = line, width = set.Gravel }, 'surface', set.Surface) end

--- Nothing of the wild grows on width metres along a line, and no trees, boulders and wrecks stand within beside metres of that
--- strip. An older Day8Core has no w:clear: there only trees and wrecks stay off, and only off the strip itself.
function W.KeepClear(w, line, width, beside)
    if w.clear then
        local t, q, n = {}, 0, #line    -- every second place is enough, and the last one
        for i = 1, n, 6 do t[q + 1], t[q + 2], t[q + 3] = line[i], line[i + 1], line[i + 2] q = q + 3 end
        if n % 6 == 0 then t[q + 1], t[q + 2], t[q + 3] = line[n - 2], line[n - 1], line[n] end
        w:clear({ line = t, width = width, beside = beside })
    elseif w.dig and width > 0 then
        w:dig({ line = line, width = min(16, width), bare = true })
    end
end

-- the line without its bridges and tunnels, piece by piece: { { line, steep }, ... }
local function onLand(line)
    local list, from, steep = {}, nil, nil
    local function close(at)
        local part = from and piece(line.places, line.step, from, at)
        if part then list[#list + 1] = { line = part, steep = steep } end
        from = nil
    end
    for _, s in ipairs(line.stretches) do
        local land = s.kind ~= 'bridge' and s.kind ~= 'tunnel'
        if from and (not land or steep ~= s.steep) then close(s.from) end
        if land and not from then from, steep = s.from, s.steep end
    end
    close(line.length)
    return list
end

local function ends(s, more) -- the straight of a station, more metres past both ends
    local dx, dz = sin(rad(s.yaw)), cos(rad(s.yaw))
    return { s.x - dx * more, s.y, s.z - dz * more, s.x + dx * (s.length + more), s.y, s.z + dz * (s.length + more) }
end

--- Behind a switch two tracks lie nearer to each other than their beds are wide. Where one of them climbs sooner its bed would lie on
--- the rails of the other: there the ground between them is shared, each half at the height of its own track.
--- lines: { { places, step, stretches }, ... }, spots: the switches { { x, z }, ... }. Returns how many pieces were made.
function W.Apart(w, lines, spots, set)
    local near, wide, made = 150, set.Bed, 0
    for _, spot in ipairs(spots) do
        -- the places round this switch that lie on the land
        local list, count = {}, 0
        for n, line in ipairs(lines) do
            local p, step, s, stretch = line.places, line.step, 1, nil
            for k = 0, #p / 4 - 1 do
                local x, z = p[k * 4 + 1], p[k * 4 + 3]
                if abs(x - spot.x) < near and abs(z - spot.z) < near then
                    while line.stretches[s + 1] and line.stretches[s].to < k * step do s = s + 1 end
                    stretch = line.stretches[s]
                    if stretch and stretch.kind ~= 'bridge' and stretch.kind ~= 'tunnel' then
                        count = count + 1
                        list[count] = { x = x, y = p[k * 4 + 2], z = z, line = n, k = k }
                    end
                end
            end
        end
        for i = 1, count do
            local a = list[i]
            local ax, az, least, up = a.x, a.z, wide * wide, 0
            for j = 1, count - 1 do
                local b = list[j]
                local dx, dz = b.x - ax, b.z - az
                if dx < 12 and dx > -12 and dz < 12 and dz > -12 and b.line ~= a.line then
                    -- to the piece of that track, not to its places
                    local c = list[j + 1]
                    local ex, ez, t = c.x - b.x, c.z - b.z, 0
                    if c.line == b.line and c.k == b.k + 1 then t = max(0, min(1, -(dx * ex + dz * ez) / (ex * ex + ez * ez))) else ex, ez = 0, 0 end
                    local d = (dx + ex * t) ^ 2 + (dz + ez * t) ^ 2
                    if d < least then least, up = d, b.y + (c.line == b.line and (c.y - b.y) * t or 0) - a.y end
                end
            end
            if abs(up) > 0.04 then
                local line = lines[a.line]
                local p, last = line.places, #line.places / 4 - 1
                local k = min(a.k, last - 1) * 4
                -- half way to the other track, but never narrower than its own rails
                w:shape({ line = { p[k + 1], p[k + 2], p[k + 3], p[k + 5], p[k + 6], p[k + 7] }, bed = max(1.2, min(wide, math.sqrt(least))), side = 0.3, blend = 0 })
                made = made + 1
            end
        end
    end
    return made
end

local function shape(w, set)
    local cut, fill = 0, 0
    local function add(line, bed, steep)
        local o = { line = line, bed = bed, side = steep == true and set.Steep or steep or set.Slope, blend = steep and 2 or set.Blend }
        local d
        if not steep and bed == set.Bed and (set.Rough or 0) > 0 then
            local ok, got = pcall(w.shape, w, { line = o.line, bed = o.bed, side = o.side, blend = o.blend, rough = set.Rough, banks = set.Cover or nil })
            if ok then d = got elseif not told.rough then told.rough = true print('railway: straight banks: ' .. tostring(got)) end     -- an older Day8Core
        end
        d = d or w:shape(o)
        cut, fill = cut + d.cut, fill + d.fill
    end
    for _, line in ipairs(net.lines) do
        local parts = onLand(line)
        for _, part in ipairs(parts) do if not part.steep then add(part.line, set.Bed) end end
        for _, part in ipairs(parts) do if part.steep then add(part.line, set.Bed, part.steep) end end
    end
    local spots = {} for i, j in ipairs(net.junctions or {}) do spots[i] = j.sw end
    W.Apart(w, net.lines, spots, set)
    for _, s in ipairs(net.stations) do add(ends(s, 0), set.StationBed) end
    return cut, fill
end

AddWorldStep('first', function(w)
    settings = type(Config) == 'table' and type(Config.World) == 'table' and Config.World or {}
    if settings.Enabled ~= true then return end
    local set, fence = options('Ground'), options('Fences')
    local main, rivers, over = options('MainLine'), options('Rivers'), 0
    main.OverWater, main.Beside, main.Band, main.Square, main.OverAgain = rivers.Price, rivers.Beside, rivers.Band, rivers.Square, rivers.Again
    local drawn = W.Drawn(w, settings)
    if drawn then
        local own = type(settings.Drawing) == 'table' and settings.Drawing or {}
        net = W.Follow(w, drawn, main, own)
        -- a train never crosses a highway on the level: a station or a switch may stand in the way of the ramp
        local left = own.Ramp ~= false and W.Stuck(w, net, drawn, options('Underpasses')) or 0
        if left > 0 then
            local function long(n) local sum = 0 for _, l in ipairs(n.lines) do sum = sum + l.length end return sum end
            local other = W.Follow(w, drawn, main, own, true)
            local now = W.Stuck(w, other, drawn, options('Underpasses'))
            local better = now < left and #other.lines >= #net.lines and #other.stations >= #net.stations and long(other) < 1.1 * long(net)
            print(('railway: %d highways could not be crossed; planned again: %d, %s'):format(left, now, better and 'taken' or 'not taken'))
            if better then net = other end
        end
    else
        net = W.Main(w, main)
    end
    if #net.lines == 0 then print('no railway in this world: ' .. (net.note.left[1] or 'no place for two stations')) net = nil return end
    -- places where a road goes under the line
    local under, unders, earth = options('Underpasses'), 0, 0
    for _, line in ipairs(net.lines) do
        local known = {}
        local wet = W.Banks(w, line, rivers, known)
        line.highways = {}
        line.bridged = {}       -- there the highway goes over the line, on a bridge of its own
        for _, meet in ipairs(W.Meets(line, drawn and drawn.highways or {}, 2)) do
            local kind
            for _, o in ipairs(drawn.over) do if (o.x - meet.x) ^ 2 + (o.z - meet.z) ^ 2 < 150 ^ 2 then kind = o.kind end end
            if kind then table.insert(line.bridged, { at = meet.at, kind = kind }) else table.insert(line.highways, meet.at) end
        end
        table.sort(line.highways)
        local n, m = W.Raise(w, line, under)
        -- a raised line has wider banks
        if n > 0 then wet = W.Banks(w, line, rivers, known) end
        W.Tidy(w, line)
        W.Ends(w, line)
        over = over + wet
        unders, earth = unders + n, earth + m
    end
    -- how the ground lies beside the line, before it is changed: the fences stand past the cuttings and banks
    for _, line in ipairs(net.lines) do
        line.beside = { [-1] = {}, [1] = {} }
        local p = line.places
        for i = 0, floor(line.length / fence.Every) do
            local k = min(floor(i * fence.Every / line.step + 0.5), #p / 4 - 1) * 4
            for side = -1, 1, 2 do
                line.beside[side][i + 1] = w:height(p[k + 1] + cos(rad(p[k + 4])) * side * set.Bed, p[k + 3] - sin(rad(p[k + 4])) * side * set.Bed) - p[k + 2]
            end
        end
    end
    local siding = type(settings.Siding) == 'table' and settings.Siding or {}
    for _, s in ipairs(net.stations) do s.siding = siding.Enabled ~= false and not s.link and W.PassingLoop(s, siding) or nil end

    local cut, fill = shape(w, set)
    for _, line in ipairs(net.lines) do
        local from = 0
        for _, s in ipairs(line.stretches) do
            -- no strip over a deep tunnel; roads stay away from bridges and mouths
            if s.kind == 'tunnel' and s.most >= set.Deep then
                W.KeepRoads(w, line, from, s.from + 12, set.Strip, set.RoadsEvery, under)
                from = s.to - 12
            end
            if s.kind == 'bridge' and not s.road or s.kind == 'tunnel' then
                for _, at in ipairs({ s.from, s.to }) do
                    local part = piece(line.places, line.step, at - set.Quiet / 2, at + set.Quiet / 2)
                    if part then w:keep({ line = part, width = set.Strip, cross = false }) end
                end
            end
        end
        W.KeepRoads(w, line, from, line.length, set.Strip, set.RoadsEvery, under)
    end
    for _, s in ipairs(net.stations) do w:keep({ line = ends(s, set.Quiet), width = set.StationStrip, cross = false }) end
    -- a drawing that names its stations has its own towns
    for _, t in ipairs(net.towns) do if not t.own then w:town({ x = t.x, z = t.z, radius = t.radius }) end end
    local length, tunnels, bridges = 0, 0, 0
    for _, line in ipairs(net.lines) do length = length + line.length
        for _, s in ipairs(line.stretches) do if s.kind == 'tunnel' then tunnels = tunnels + 1 elseif s.kind == 'bridge' and not s.road then bridges = bridges + 1 end end
    end
    print(('railway: %.1f km, %d stations, %d tunnels, %d bridges, %s; %d m3 dug, %d m3 filled'):format(length / 1000, #net.stations, tunnels, bridges,
        net.closed and 'one closed loop' or 'not a closed loop', cut, fill))
    if under.Enabled then print(('railway: %d places for a road to go under it, %d m3 of bank'):format(unders, earth)) end
    if over > 0 then print(('railway: %d bridges over water'):format(over)) end
    for _, why in ipairs(net.note.left) do print('railway: ' .. why) end
end)

-- a road goes up or down to the rails, over Ramp metres on both sides: one that roadcross.lua does not lay out
local function ramps(w, roads, set)
    local all, laid = options('LevelCrossings').Enabled ~= false, w.laid and #w:laid() or 0
    for _, line in ipairs(net.lines) do for _, c in ipairs(line.crossings) do
        if c.level and c.road and abs(c.over) > 0.2 and not (all and (laid == 0 or roads[c.road].kind == 'gravel')) then
            local q = roads[c.road].points
            for _, way in ipairs({ -1, 1 }) do
                local part, gone, x, z = { c.x, c.y, c.z }, 0, c.x, c.z
                local j = way < 0 and c.place or c.place + 1
                while q[j * 2] and j >= 1 and gone < set.Ramp do
                    local nx, nz = q[j * 2 - 1], q[j * 2]
                    gone = gone + math.sqrt((nx - x) ^ 2 + (nz - z) ^ 2) x, z = nx, nz
                    local n = #part
                    if gone > 0.5 then part[n + 1], part[n + 2], part[n + 3] = x, gone, z end
                    j = j + way
                end
                if #part >= 6 then
                    local far = w:height(x, z)
                    for i = 5, #part, 3 do part[i] = c.y + (far - c.y) * min(1, part[i] / gone) end
                    newer(w, 'shape', { line = part, bed = c.width, side = 2, blend = set.Blend }, 'ends', 'flat')
                end
            end
        end
    end end
end

local function short(v) return floor(v * 100 + 0.5) / 100 end
local function shortened(list) local t = {} for i, v in ipairs(list) do t[i] = short(v) end return t end

AddWorldStep('ground', function(w)
    if not net then return end
    local set, fence = options('Ground'), options('Fences')
    local roads, towns = w:roads(), w:towns()
    local aside, tight = W.PastPillars(net, W.Laid(w), options('Underpasses'))
    for _, why in ipairs(tight) do print('railway: ' .. why) end
    if aside > 0 then print(('railway: %d times a little aside, to keep away from the pillars of a road over the line'):format(aside)) end
    local viaducts, wrong, beside, steeper = W.OverHighways(w, net, options('Underpasses'), fence.Every)
    for _, why in ipairs(wrong) do print('railway: ' .. why) end
    if viaducts > 0 then print(('railway: %d times over or under a highway'):format(viaducts)) end
    if beside > 0 then print(('railway: %d m of viaduct beside a highway, where there is no room for a bank'):format(beside)) end
    if steeper > 0 then print(('railway: %d m beside a highway with steeper sides, where there is little room'):format(steeper)) end
    W.Crossings(w, net, roads, set.Level)
    for _, line in ipairs(net.lines) do
        local deeper, open = W.UnderRoads(w, line, set.TunnelWidth, set.TunnelHeight, fence.Every)
        if deeper > 0 then print(('railway: %d times deeper, for a roof on the tunnel under a road'):format(deeper)) end
        for _, why in ipairs(open) do print('railway: ' .. why) end
    end
    for _, line in ipairs(net.lines) do W.EvenCrossings(line, options('LevelCrossings'), fence.Every) end
    for _, line in ipairs(net.lines) do W.Tidy(w, line, true) W.Ends(w, line) end
    ramps(w, roads, set)
    shape(w, set)
    for _, line in ipairs(net.lines) do for _, part in ipairs(onLand(line)) do bed(w, set, part.line) end end
    -- the tunnels are dug, and nothing the game scatters about (grass, trees, wrecked cars) is on the rails. An older Day8Core has no w:dig
    local dug = 0
    for _, line in ipairs(net.lines) do
        for _, part in ipairs(onLand(line)) do W.KeepClear(w, part.line, set.Clear, set.Trees) end
        for _, s in ipairs(line.stretches) do
            local part = (s.kind == 'tunnel' or s.kind == 'bridge') and piece(line.places, line.step, s.from, s.to)
            if part and s.kind == 'bridge' then W.KeepClear(w, part, 0, set.Clear / 2) end -- no tree comes up through a bridge
            if part and s.kind == 'tunnel' and w.dig then
                s.roofs = newer(w, 'dig', { line = part, width = set.TunnelWidth, height = set.TunnelHeight }, 'floor', set.Floor)
                for _, roof in ipairs(s.roofs) do -- from metres along the tunnel to metres along the line
                    dug = dug + roof.to - roof.from
                    roof.from, roof.to = s.from + roof.from, s.from + roof.to
                end
            end
        end
    end
    for _, s in ipairs(net.stations) do
        bed(w, set, ends(s, 0))
        local second = s.siding and piece(s.siding.places, s.siding.step, 0, s.siding.to)
        if second then bed(w, set, second) W.KeepClear(w, second, set.Clear, set.Trees) end
    end
    local function near(x, z)
        for _, t in ipairs(towns) do for i = 1, #t.tiles, 2 do
            local dx, dz = max(t.tiles[i] - x, x - t.tiles[i] - 150, 0), max(t.tiles[i + 1] - z, z - t.tiles[i + 1] - 150, 0)
            if dx * dx + dz * dz < fence.Town ^ 2 then return true end
        end end
        return false
    end
    W.Together(net.lines, 24)
    local out, level, bridged, posts = { version = 1, closed = net.closed, stations = {}, lines = {} }, 0, 0, 0
    for i, line in ipairs(net.lines) do
        local crossings, fences, stretches = {}, W.FenceLine(line, near, fence, set.Bed, set.Slope), {}
        for j, c in ipairs(line.crossings) do
            crossings[j] = { at = short(c.at), x = short(c.x), y = short(c.y), z = short(c.z), yaw = short(c.yaw), angle = short(c.angle), width = c.width, wide = c.wide, drawn = c.drawn, kind = c.kind, over = short(c.over), level = c.level }
            if c.level then level = level + 1 else bridged = bridged + 1 end
        end
        for j, s in ipairs(line.stretches) do stretches[j] = { kind = s.kind, from = short(s.from), to = short(s.to), most = short(s.most), road = s.road, water = s.water, roofs = s.roofs and #s.roofs > 0 and s.roofs or nil } end
        for _, f in ipairs(fences) do posts = posts + f.to - f.from end
        out.lines[i] = { id = line.id, from = line.from, to = line.to, step = line.step, length = line.length, places = shortened(line.places), stretches = stretches, crossings = crossings, fences = fences,
            link = line.link, begin = line.begin, finish = line.finish }
    end
    -- the switches where one line joins another: line, at: on which main line, and how far along it
    if net.junctions and #net.junctions > 0 then
        out.junctions = {}
        for i, j in ipairs(net.junctions) do
            out.junctions[i] = { x = short(j.sw.x), y = short(j.sw.y), z = short(j.sw.z), yaw = j.sw.yaw, hand = j.sw.hand, radius = j.sw.radius, angle = j.sw.angle, line = j.line, at = j.at }
        end
    end
    for i, s in ipairs(net.stations) do
        local town, least = nil, nil
        for _, t in ipairs(towns) do local d = (t.x - net.towns[i].x) ^ 2 + (t.z - net.towns[i].z) ^ 2 if not least or d < least then town, least = t.id, d end end
        local siding = s.siding
        if siding then siding.places = shortened(siding.places) end
        out.stations[i] = { id = s.id, x = short(s.x), y = short(s.y), z = short(s.z), yaw = s.yaw, length = s.length, side = s.side, town = town, name = s.name, siding = siding, link = s.link }
    end
    w:save('rails', out)
    if dug > 0 then print(('railway: %d m of tunnel dug'):format(dug)) end
    print(('railway: %d level crossings, %d roads over or under it, %.1f km of fence'):format(level, bridged, posts / 1000))
end)
