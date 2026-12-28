-- d8-rails bridges of the world railway: where the plan (world/rails.lua) lets the line hang over a road, a valley or
-- water, this says what stands there: a deck, two girders, railings and pillars, as plain boxes along the line.
-- Day8Core draws them bent with the track, only near a player, and lets players walk on them (PlaceTrackLine, build).
--
-- Every size is a setting: Config.World.Track.Bridges. false: no bridges are drawn.

local min, max, floor, ceil, sqrt, sin, cos, rad, abs = math.min, math.max, math.floor, math.ceil, math.sqrt, math.sin, math.cos, math.rad, math.abs

local STANDARD = {
    Enabled = true,
    Width = 4.2, Thick = 0.5,   -- the deck
    Girders = 1.1,              -- how high the two girders under it are; 0: none
    Railing = 1.0,              -- how high the railings are; 0: none
    Posts = 2,                  -- metres between the posts of a railing
    Span = 24,                  -- metres between two pillars, at most (more over a wide road); 0: no pillars
    Pillar = 1.2,               -- how thick a pillar is
    Clear = 1.5,                -- metres that stay free between a pillar and the edge of a road
    -- how wide the roads are that a script drew for this world, when they do not say it themselves; Road: any other
    Roads = { highway = 26, provincial = 17, village = 12, main = 17, lane = 7, slip = 6, ring = 8, cycle = 3, patch = 10, square = 20 }, Road = 8,
    Deck = 'concrete', Steel = 'metal', -- what it is made of: concrete, metal or wood
    Range = 1200,               -- from so many metres a player sees it with all its parts
    Seen = 3000,                -- and up to so many metres its outline; 0: nothing
}

--- The settings of a server with everything that is left out filled in; nil when bridges are off.
function RailsBridgeSettings(own)
    if own == false or type(own) == 'table' and own.Enabled == false then return nil end
    local set = {}
    for key, value in pairs(STANDARD) do
        local v = type(own) == 'table' and own[key]
        if type(v) == type(value) then set[key] = v else set[key] = value end
    end
    return set
end

-- Metres along a list of places, one for each.
local function lengths(places)
    local out, sum = { [0] = 0 }, 0
    for n = 1, #places / 4 - 1 do
        local q = n * 4
        local dx, dy, dz = places[q + 1] - places[q - 3], places[q + 2] - places[q - 2], places[q + 3] - places[q - 1]
        sum = sum + sqrt(dx * dx + dy * dy + dz * dz)
        out[n] = sum
    end
    return out
end

--- Where the pillars go between two ends: evenly, and out of the way of the roads underneath ({ from, to } each).
function RailsBridgePillars(from, to, span, under)
    if span <= 0 or to - from <= span then return {} end
    -- roads side by side with too little room between them for a pillar are one
    local list, roads = {}, {}
    for i, road in ipairs(under) do list[i] = road end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    for _, road in ipairs(list) do
        local last = roads[#roads]
        if last and road[1] <= last[2] then last[2] = max(last[2], road[2]) else roads[#roads + 1] = { road[1], road[2] } end
    end
    local count, out = ceil((to - from) / span - 0.01), {}
    for i = 1, count - 1 do
        local at = from + (to - from) * i / count
        for _, road in ipairs(roads) do
            if at > road[1] and at < road[2] then
                if at - road[1] < road[2] - at then at = road[1] else at = road[2] end
            end
        end
        local free = at > from + 3 and at < to - 3 and (not out[1] or at - out[#out] > 3)
        for _, road in ipairs(roads) do if at > road[1] and at < road[2] then free = false end end
        if free then out[#out + 1] = at end
    end
    return out
end

--- Where the roads that a script drew ({ { line = { x, y, z, ... }, width or kind }, ... }) lie under the bridges of a line of the plan:
--- { { from, to }, ... } in metres of its places, where no pillar fits. Also slip roads and cycle paths, which the plan does not know.
function RailsRoadsUnder(line, roads, set)
    local p, step, last = line.places, line.step, #line.places / 4 - 1
    local cell, squares, spots = 32, {}, {}
    for _, s in ipairs(line.stretches or {}) do if s.kind == 'bridge' and last > 0 then
        for at = floor(s.from), ceil(s.to) do
            local n = max(0, min(last, at / step))
            local i = min(last - 1, floor(n))
            local q, t = i * 4, n - i
            local spot = { at = at, x = p[q + 1] + (p[q + 5] - p[q + 1]) * t, y = p[q + 2] + (p[q + 6] - p[q + 2]) * t, z = p[q + 3] + (p[q + 7] - p[q + 3]) * t }
            local k = floor(spot.x / cell) * 65536 + floor(spot.z / cell)
            squares[k] = squares[k] or {}
            table.insert(squares[k], spot)
            spots[#spots + 1] = spot
        end
    end end
    if not spots[1] then return {} end
    -- the corner of a pillar is so far from its middle
    local corner = sqrt((set.Width * 0.3) ^ 2 + (set.Pillar / 2) ^ 2)
    for _, road in ipairs(roads) do
        local l, wide = road.line, tonumber(road.width) or set.Roads[road.kind] or set.Road
        local reach = wide / 2 + set.Clear + corner
        for j = 1, type(l) == 'table' and #l - 5 or 0, 3 do
            local ax, az, dx, dz = l[j], l[j + 2], l[j + 3] - l[j], l[j + 5] - l[j + 2]
            local long
            for cx = floor((min(ax, ax + dx) - reach) / cell), floor((max(ax, ax + dx) + reach) / cell) do
                for cz = floor((min(az, az + dz) - reach) / cell), floor((max(az, az + dz) + reach) / cell) do
                    for _, spot in ipairs(squares[cx * 65536 + cz] or {}) do if not spot.shut then
                        long = long or dx * dx + dz * dz
                        local t = long > 0 and max(0, min(1, ((spot.x - ax) * dx + (spot.z - az) * dz) / long)) or 0
                        if (ax + dx * t - spot.x) ^ 2 + (az + dz * t - spot.z) ^ 2 < reach * reach and l[j + 1] + (l[j + 4] - l[j + 1]) * t < spot.y - 2 then spot.shut = true end
                    end end
                end
            end
        end
    end
    local out = {}
    for _, spot in ipairs(spots) do
        if spot.shut then
            local one = out[#out]
            if one and spot.at - one[2] < 1.6 then one[2] = spot.at + 0.5 else out[#out + 1] = { spot.at - 0.5, spot.at + 0.5 } end
        end
    end
    return out
end

--- What is built along one line of the plan, added to the list boxes. start: metres of track before its first place;
--- height(x, z): the ground there, or nil. Returns the number of bridges.
function RailsBridges(line, set, start, height, boxes)
    local places, step, along, count = line.places, line.step, nil, 0
    local last = #places / 4 - 1
    local function box(b) boxes[#boxes + 1] = b end
    for _, s in ipairs(line.stretches or {}) do
        if s.kind == 'bridge' and last > 0 then
            along = along or lengths(places)
            local function metres(at)
                local n = max(0, min(last, at / step))
                local i = min(last - 1, floor(n))
                return start + along[i] + (along[i + 1] - along[i]) * (n - i)
            end
            local function place(at)
                local n = max(0, min(last, at / step))
                local i = min(last - 1, floor(n))
                local q, part = i * 4, n - i
                return places[q + 1] + (places[q + 5] - places[q + 1]) * part, places[q + 2] + (places[q + 6] - places[q + 2]) * part,
                    places[q + 3] + (places[q + 7] - places[q + 3]) * part
            end
            local from, to, half = metres(s.from - 1.5), metres(s.to + 1.5), set.Width / 2
            count = count + 1
            box({ material = set.Deck, width = set.Width, height = set.Thick, from = from, to = to })
            if set.Girders > 0 then
                for side = -1, 1, 2 do
                    box({ material = set.Steel, x = side * set.Width * 0.27, top = -set.Thick, width = 0.35, height = set.Girders, from = from, to = to })
                end
            end
            if set.Railing > 0 then
                for side = -1, 1, 2 do
                    local x = side * (half - 0.08)
                    box({ material = set.Steel, x = x, top = set.Railing, width = 0.08, height = 0.08, from = from, to = to })
                    box({ material = set.Steel, x = x, top = set.Railing / 2, width = 0.06, height = 0.06, from = from, to = to })
                    box({ material = set.Steel, x = x, top = set.Railing, width = 0.08, height = set.Railing, long = 0.08, from = from + 0.1, to = to, every = set.Posts })
                end
            end
            -- a road that passes under it keeps its whole width, however slantwise it goes
            local roads = {}
            for _, k in ipairs(line.kept or {}) do roads[#roads + 1] = k end
            for _, c in ipairs(line.crossings or {}) do
                if not c.level and c.at > s.from and c.at < s.to then
                    -- an older plan does not say how wide a highway is, only that it is 20 m or more
                    local a, wide = rad(c.angle or 90), c.wide or (c.width or 0) >= 20 and 26 or c.width or 8
                    local free = (wide / 2 + set.Clear + 0.3 + set.Width * 0.3 * abs(cos(a))) / max(0.35, sin(a)) + set.Pillar / 2 -- a road may bend there
                    roads[#roads + 1] = { c.at - free, c.at + free }
                end
            end
            local under = set.Thick + max(0, set.Girders)
            for _, at in ipairs(RailsBridgePillars(s.from, s.to, set.Span, roads)) do
                local x, y, z = place(at)
                local ground = height(x, z)
                if ground and ground < y - under - 1 then
                    local mid = metres(at)
                    box({ material = set.Deck, top = -under, width = set.Width * 0.85, height = 0.5, from = mid - set.Pillar * 0.7, to = mid + set.Pillar * 0.7 })
                    box({ material = set.Deck, top = -under - 0.4, width = set.Width * 0.6, long = set.Pillar, from = mid, to = mid, foot = ground - 1.5 })
                end
            end
        end
    end
    return count
end
