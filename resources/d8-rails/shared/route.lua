-- d8-rails: auto-complete. The way from one open track end to another out of the pieces there are: 45 and 90 degree
-- curves (6 m radius), straights cut to measure, ramps for a difference in height. Pure geometry; the server checks
-- the ground and lays it, the client only shows it.
D8Rails = D8Rails or {}

local Route = {}
D8Rails.Route = Route

local R = 6.0
Route.MinJoin = 0.6 -- the straight in which both halves meet is at least this long

local Straights = {
    { prefab = 'Track_Diagonal_Long', length = 4.24264 },
    { prefab = 'Track_Straight_2m', length = 2.0 },
    { prefab = 'Track_Diagonal_Short', length = 1.41421 },
    { prefab = 'Track_Straight_1m', length = 1.0 },
}
-- what the server counts in the player's inventory
Route.Prefabs = { 'Track_Diagonal_Long', 'Track_Straight_2m', 'Track_Diagonal_Short', 'Track_Straight_1m',
    'Track_Curve90_R6', 'Track_Curve45_R6_R', 'Track_Curve45_R6_L', 'Track_Ramp_1Block' }

local function wrap(d) return (d + 180) % 360 - 180 end
local function dir(h) return math.sin(math.rad(h)), math.cos(math.rad(h)) end

-- All turn sequences of 0 to 4 curves, by their total turn.
local byTurn = {}
do
    local steps = { 90, 45, -45, -90 }
    local function add(seq, total)
        local key = (total % 360 + 360) % 360
        byTurn[key] = byTurn[key] or {}
        table.insert(byTurn[key], seq)
        if #seq == 4 then return end
        for _, s in ipairs(steps) do
            local nextSeq = {}
            for i, v in ipairs(seq) do nextSeq[i] = v end
            nextSeq[#nextSeq + 1] = s
            add(nextSeq, total + s)
        end
    end
    add({}, 0)
end

-- Routes from free end a to free end b (x, y = rail base, z, yaw back into their piece), shortest first:
-- { { turns = { 90, -45 }, lengths = { s0, s1, s2 }, join = index of the straight the halves meet in, rise = blocks,
-- length = metres }, ... }. At most `limit`.
function Route.Solve(a, b, maxLength, limit)
    local ha, hb = (a.yaw or 0) + 180, b.yaw or 0
    local total = wrap(hb - ha)
    local step = math.floor(total / 45 + 0.5) * 45
    if math.abs(total - step) > 0.05 then return {} end
    local rise = math.floor(b.y - a.y + 0.5)
    if math.abs(b.y - a.y - rise) > 0.02 then return {} end
    local out, seen = {}, {}
    for _, turns in ipairs(byTurn[(step + 360) % 360] or {}) do
        local heads, h = { ha }, ha
        local rx, rz, arcs = b.x - a.x, b.z - a.z, 0
        for i, t in ipairs(turns) do
            local s = t > 0 and 1 or -1
            local lx, lz = s * R * (1 - math.cos(math.rad(math.abs(t)))), R * math.sin(math.rad(math.abs(t)))
            local sx, cz = dir(h)
            rx, rz = rx - (lx * cz + lz * sx), rz - (-lx * sx + lz * cz)
            h = h + t
            heads[i + 1] = h
            arcs = arcs + R * math.rad(math.abs(t))
        end
        local function try(lengths)
            local len, join = arcs, 1
            for i, s in ipairs(lengths) do
                if s < 0 or (s > 0 and s < 0.1) then return end
                len = len + s
                if s > lengths[join] then join = i end
            end
            if len > maxLength or lengths[join] < math.abs(rise) * 6 + Route.MinJoin then return end
            local key = ('%.3f'):format(len + #turns * 0.01) .. table.concat(turns, ',')
            if seen[key] then return end
            seen[key] = true
            out[#out + 1] = { turns = turns, lengths = lengths, join = join, rise = rise, length = len }
        end
        local n = #heads
        for i = 1, n do
            local ix, iz = dir(heads[i])
            local along, side = rx * ix + rz * iz, rx * iz - rz * ix
            if math.abs(side) < 0.001 and along > 0 then
                local l = {}
                for k = 1, n do l[k] = k == i and along or 0 end
                try(l)
            end
            for j = i + 1, n do
                local jx, jz = dir(heads[j])
                local det = ix * jz - iz * jx
                if math.abs(det) > 0.1 then
                    local si, sj = (rx * jz - rz * jx) / det, (ix * rz - iz * rx) / det
                    if math.abs(si) < 0.001 then si = 0 end
                    if math.abs(sj) < 0.001 then sj = 0 end
                    local l = {}
                    for k = 1, n do l[k] = k == i and si or k == j and sj or 0 end
                    try(l)
                end
            end
        end
    end
    -- short and simple first: a curve more counts as 3 m
    table.sort(out, function(p, q) return p.length + #p.turns * 3 < q.length + #q.turns * 3 end)
    while #out > (limit or 12) do out[#out] = nil end
    return out
end

-- Where a piece lies that continues free end e by a connector, and the free end it leaves: pose, next end.
function Route.Pose(prefab, connector, e)
    if not D8Rails.Connectors[prefab] then D8Rails.Gap.Piece(prefab) end
    local conns = D8Rails.Connectors[prefab]
    local c, far = nil, nil
    for _, k in ipairs(conns or {}) do if k.name == connector then c = k else far = k end end
    if not c or not far then return nil end
    local yaw = (e.yaw or 0) - c.yaw
    local wx, wz = D8Rails.RotateXZ(0, 0, c.x, c.z, yaw)
    local pose = { prefab = prefab, connector = connector, x = e.x - wx, y = e.y + D8Rails.RailTop - c.y, z = e.z - wz, yaw = yaw % 360 }
    local fx, fz = D8Rails.RotateXZ(pose.x, pose.z, far.x, far.z, yaw)
    return pose, { x = fx, y = pose.y + far.y - D8Rails.RailTop, z = fz, yaw = (yaw + far.yaw + 180) % 360 }
end

-- The pieces of a route, using what the player has first (stock: prefab -> count). Returns { a = { piece, ... },
-- b = { ... }, need = { prefab -> count } }: a continues end a, b continues end b, and one more straight piece
-- closes the gap left between them. A piece is { prefab, connector, pay = the prefab whose item it costs }.
function Route.Pieces(route, stock)
    local need, left = {}, {}
    for k, v in pairs(stock or {}) do left[k] = v end
    local function pay(prefab)
        need[prefab] = (need[prefab] or 0) + 1
        left[prefab] = (left[prefab] or 0) - 1
    end
    local function has(prefab) return (left[prefab] or 0) > 0 end
    local function cheapest()
        for i = #Straights, 1, -1 do if has(Straights[i].prefab) then return Straights[i].prefab end end
        return 'Track_Straight_1m'
    end
    local function lay(list, prefab, connector, cost)
        pay(cost or prefab)
        list[#list + 1] = { prefab = prefab, connector = connector or 'Conn_A', pay = cost or prefab }
    end
    -- whole pieces while more than `keep` stays; returns the rest
    local function tile(list, len, keep)
        while true do
            local pick = nil
            for _, s in ipairs(Straights) do
                if len - s.length >= keep and has(s.prefab) then pick = s break end
            end
            if not pick then
                -- nothing left that fits: what is missing is asked for in 2 m and 1 m pieces
                if len - 2.0 >= keep and len > 4.2 then pick = Straights[2] else return len end
            end
            lay(list, pick.prefab)
            len = len - pick.length
        end
    end
    local function turn(list, t)
        if math.abs(t) == 90 and not has('Track_Curve90_R6') and (left.Track_Curve45_R6_R or 0) + (left.Track_Curve45_R6_L or 0) >= 2 then
            turn(list, t / 2)
            turn(list, t / 2)
        elseif math.abs(t) == 90 then
            lay(list, 'Track_Curve90_R6', t > 0 and 'Conn_A' or 'Conn_B')
        else
            local own, other = 'Track_Curve45_R6_R', 'Track_Curve45_R6_L'
            if t < 0 then own, other = other, own end
            if has(own) or not has(other) then lay(list, own, 'Conn_A') else lay(list, other, 'Conn_B') end
        end
    end
    local function straight(list, len)
        if len <= 0 then return end
        len = tile(list, len, 0.1)
        -- the last bit is cut to measure
        for i = #Straights, 1, -1 do
            local s = Straights[i]
            if len <= s.length + 0.001 then
                local index = ({ Track_Straight_1m = 1, Track_Diagonal_Short = 2, Track_Straight_2m = 3, Track_Diagonal_Long = 4 })[s.prefab]
                lay(list, D8Rails.Gap.Name(index, len, 0), 'Conn_A', cheapest())
                return
            end
        end
    end
    local a, b = {}, {}
    for i = 1, route.join - 1 do
        straight(a, route.lengths[i])
        turn(a, route.turns[i])
    end
    for i = #route.lengths, route.join + 1, -1 do
        straight(b, route.lengths[i])
        turn(b, -route.turns[i - 1]) -- walked the other way, a right turn is a left turn
    end
    local len = route.lengths[route.join]
    for _ = 1, math.abs(route.rise) do
        lay(a, 'Track_Ramp_1Block', route.rise > 0 and 'Conn_A' or 'Conn_B')
        len = len - 6
    end
    tile(a, len, Route.MinJoin)
    local last = cheapest()
    pay(last)
    return { a = a, b = b, last = last, need = need }
end
