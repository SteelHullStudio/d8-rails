-- d8-rails bridges of the world railway: where the plan (world/rails.lua) lets the line hang over a road, a valley or
-- water, this says what stands there: a deck, two girders, railings and pillars, as plain boxes along the line.
-- Day8Core draws them bent with the track, only near a player, and lets players walk on them (PlaceTrackLine, build).
--
-- Every size is a setting: Config.World.Track.Bridges. false: no bridges are drawn.

local min, max, floor, ceil, sqrt, sin, rad = math.min, math.max, math.floor, math.ceil, math.sqrt, math.sin, math.rad

local STANDARD = {
    Enabled = true,
    Width = 4.2, Thick = 0.5,   -- the deck
    Girders = 1.1,              -- how high the two girders under it are; 0: none
    Railing = 1.0,              -- how high the railings are; 0: none
    Posts = 2,                  -- metres between the posts of a railing
    Span = 24,                  -- metres between two pillars, at most (more over a wide road); 0: no pillars
    Pillar = 1.2,               -- how thick a pillar is
    Deck = 'concrete', Steel = 'metal', -- what it is made of: concrete, metal or wood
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
function RailsBridgePillars(from, to, span, roads)
    if span <= 0 or to - from <= span then return {} end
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
            for _, c in ipairs(line.crossings or {}) do
                if not c.level and c.at > s.from and c.at < s.to then
                    local free = (c.width or 8) / 2 / max(0.35, sin(rad(c.angle or 90))) + set.Width / 2 * 0.4 + set.Pillar / 2 + 1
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
