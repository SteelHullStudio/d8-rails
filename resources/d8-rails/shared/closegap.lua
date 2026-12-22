-- d8-rails: closing a gap between two open track ends that no piece fits (a loop that comes back a few centimetres
-- beside itself). The gap is filled with an S-bend of two equal turns, laid from both ends towards a joint in
-- between, out of pieces made to measure: 'Fit_<model>_<length>_<turn>'. The name holds everything about such a
-- piece, so a saved one can be made again after a restart.
D8Rails = D8Rails or {}

local Gap = {}
D8Rails.Gap = Gap

Gap.MinLength = 0.6   -- metres along the track; shorter: take up a piece first
Gap.MaxLength = 9.0
Gap.MinRadius = 10.0  -- metres; the tightest bend an S may have (trains hold about 27 km/h there)
Gap.Connector = 'Close' -- what the client sends instead of a connector name

local Models = {
    { prefab = 'Track_Straight_1m', length = 1.0 },
    { prefab = 'Track_Diagonal_Short', length = 1.41421 },
    { prefab = 'Track_Straight_2m', length = 2.0 },
    { prefab = 'Track_Diagonal_Long', length = 4.24264 },
}

local function wrap(d) return (d + 180) % 360 - 180 end
local function round(v) return math.floor(v + 0.5) end

function Gap.Name(model, chord, turn)
    return ('Fit_%d_%d_%s%d'):format(model, round(chord * 1e6), turn < 0 and 'L' or 'R', round(math.abs(turn) * 1e6))
end

-- Makes a Fit_ piece known (connectors, footprint, model) from its name. Returns its entry in TrackByPrefab, or nil.
function Gap.Piece(name)
    if type(name) ~= 'string' then return nil end
    if D8Rails.TrackByPrefab[name] then return D8Rails.TrackByPrefab[name] end
    local m, c, side, t = name:match('^Fit_(%d+)_(%d+)_([LR])(%d+)$')
    local model = Models[tonumber(m or 0)]
    if not model then return nil end
    local chord, turn = tonumber(c) / 1e6, tonumber(t) / 1e6 * (side == 'L' and -1 or 1)
    if chord < 0.05 or chord > 5 or math.abs(turn) > 60 then return nil end
    -- the piece lies along its chord: the track enters half the turn before it and leaves half the turn after it
    D8Rails.Connectors[name] = {
        { name = 'Conn_A', x = 0, y = D8Rails.RailTop, z = 0, yaw = 180 - turn / 2 },
        { name = 'Conn_B', x = 0, y = D8Rails.RailTop, z = chord, yaw = turn / 2 },
    }
    D8Rails.TrackByPrefab[name] = {
        prefab = name, label = 'Fitted track', kind = 'fit', length = chord, model = model.prefab,
        footprint = { { 0, 0 }, { 0, chord / 2 }, { 0, chord } },
    }
    return D8Rails.TrackByPrefab[name]
end

-- How one half (chord metres, turning turn degrees) is cut into pieces whose models cover it with little overlap.
local function cut(chord, turn, least)
    local best = nil
    for n = least or 1, 5 do
        for i, m in ipairs(Models) do
            local a = math.rad(math.abs(turn)) / 2
            local part = a < 1e-7 and chord / n or chord * math.sin(a / n) / math.sin(a)
            if part <= m.length + 0.02 then
                local score = m.length - part + n * 0.15
                if not best or score < best.score then best = { score = score, n = n, model = i, chord = part, turn = turn / n } end
            end
        end
    end
    return best
end

-- The gap from end a to end b (free ends as the client gets them: x, y = rail base, z, yaw back into their piece):
-- metres along the track from a (negative: they overlap) and metres to the right. nil when they do not face each other.
function Gap.Measure(a, b)
    if math.abs(wrap((b.yaw or 0) - (a.yaw or 0) - 180)) > 0.2 or math.abs(a.y - b.y) > 0.02 then return nil end
    local h = math.rad((a.yaw or 0) + 180)
    local dx, dz = b.x - a.x, b.z - a.z
    return dx * math.sin(h) + dz * math.cos(h), dx * math.cos(h) - dz * math.sin(h)
end

-- Day8Core joins two ends when they round to the same 2 mm: how far a coordinate is from where that rounding flips.
local function clear(v)
    local q = v * 500
    return math.abs(q - math.floor(q) - 0.5) / 500
end

-- The pieces that close the gap: { length, side, radius, yaw, a = { name, ... }, b = { name, ... }, poses = {
-- { prefab, x, y, z, yaw } ... } }. a continues end a, b continues end b, and they meet in the middle.
-- variant 2 cuts it otherwise (for the rare gap whose joints Day8Core rounds apart).
-- nil and why ('overlap', 'short', 'long', 'sharp') when it cannot be closed; nil alone when b does not face a.
function Gap.Plan(a, b, variant)
    local len, side = Gap.Measure(a, b)
    if not len then return nil end
    if len < 0 then return nil, 'overlap', len, side end
    if len > Gap.MaxLength then return nil, 'long', len, side end
    if len < Gap.MinLength then return nil, 'short', len, side end
    local radius = math.abs(side) < 1e-6 and math.huge or (len * len + side * side) / (4 * math.abs(side))
    if radius < Gap.MinRadius then return nil, 'sharp', len, side end
    local atan2 = math.atan2 or math.atan
    local turn = 2 * math.deg(atan2(side, len))
    local dist = math.sqrt(len * len + side * side)
    -- the joint may lie anywhere on the line between the ends; take the spot nearest the middle that rounds safely
    local middle = variant == 2 and 0.41 or 0.5
    local t, bestClear = middle, -1
    for i = 0, 400 do
        local try = middle + ((i % 2 == 0) and 1 or -1) * math.ceil(i / 2) * 0.0007
        local c = math.min(clear(a.x + (b.x - a.x) * try), clear(a.z + (b.z - a.z) * try))
        if c > bestClear then t, bestClear = try, c end
        if bestClear >= 0.0007 then break end
    end
    local plan = { length = len, side = side, radius = radius, yaw = ((a.yaw or 0) + 180 + turn / 2) % 360, a = {}, b = {}, poses = {} }
    for _, half in ipairs({ { list = plan.a, e = a, chord = dist * t }, { list = plan.b, e = b, chord = dist * (1 - t) } }) do
        local c = cut(half.chord, turn, variant == 2 and 2 or 1)
        if c and variant == 2 then c = cut(half.chord, turn, half.list == plan.a and 3 or 2) end
        if not c then return nil, 'long', len, side end
        local x, z, h = half.e.x, half.e.z, (half.e.yaw or 0) + 180
        for i = 1, c.n do
            local name = Gap.Name(c.model, c.chord, c.turn)
            half.list[i] = name
            local yaw = h + c.turn / 2
            plan.poses[#plan.poses + 1] = { prefab = name, x = x, y = half.e.y, z = z, yaw = yaw % 360 }
            x, z = x + math.sin(math.rad(yaw)) * c.chord, z + math.cos(math.rad(yaw)) * c.chord
            h = h + c.turn
        end
        half.list.x, half.list.z = x, z
    end
    return plan
end

-- Only plain straight pieces close a gap.
function Gap.Fits(prefab)
    local meta = D8Rails.TrackByPrefab[prefab]
    return meta ~= nil and (meta.kind == 'straight' or meta.kind == 'diagonal')
end

-- The gap from end e to the nearest end facing it: plan, that end; or nil, a hint for the player (or nothing).
function Gap.Find(e, ends)
    local best, bestEnd, hint, hintD = nil, nil, nil, nil
    for _, o in ipairs(ends or {}) do
        if o ~= e and math.abs(o.x - e.x) + math.abs(o.z - e.z) + math.abs(o.y - e.y) > 0.001 then
            local plan, why, len, side = Gap.Plan(e, o)
            if plan then
                if not best or plan.length < best.length then best, bestEnd = plan, o end
            elseif why and math.abs(side) < 1.0 then
                local d = math.abs(len)
                local text = nil
                -- the two ends of one straight line are exactly in line and "overlap" by its length: not a gap
                if why == 'overlap' and math.abs(side) > 0.003 and len > -3 then
                    text = ('Overlaps the other end by %.1f m: take up the last piece (RMB), then close the gap'):format(-len)
                elseif why == 'short' or (why == 'sharp' and len < 5) then
                    text = ('%.1f m is too short to bend %d cm: take up one more piece (RMB)'):format(len, round(math.abs(side) * 100))
                end
                if text and (not hint or d < hintD) then hint, hintD = text, d end
            end
        end
    end
    if best then return best, bestEnd end
    return nil, hint
end
