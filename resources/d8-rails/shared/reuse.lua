-- d8-rails: what is already in the world is found and used again instead of being placed a second time.
-- Day8Core keeps no track, train, marker or prop over a restart: after a crash d8-rails builds the railway again from
-- its own save, and other resources (the showcase railway, a framework) lay theirs again through the exports. A piece,
-- train or barrier that is already there is reused, and a save that holds one twice is written back with it once.
D8Rails = D8Rails or {}

local Reuse = {}
D8Rails.Reuse = Reuse

-- Metres between the rail ends of two pieces of the same kind that make them one piece.
Reuse.TrackTolerance = 0.25
-- Metres between the fronts of two trains with the same cars, in the same order, that make them one train.
Reuse.TrainTolerance = 1.0
-- How far a piece's rail ends reach from its origin (the 90 degree curve: 6 m across and 6 m along).
Reuse.MaxPieceReach = 9.0

local function xyz(p)
    if type(p) ~= 'table' and type(p) ~= 'userdata' then return nil end
    local x = tonumber(p.x or p[1])
    local y = tonumber(p.y or p[2])
    local z = tonumber(p.z or p[3])
    if not x or not y or not z then return nil end
    return x, y, z
end
Reuse.XYZ = xyz

function Reuse.Distance(a, b)
    local ax, ay, az = xyz(a)
    local bx, by, bz = xyz(b)
    if not ax or not bx then return math.huge end
    local dx, dy, dz = ax - bx, ay - by, az - bz
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Math.Round as Day8Core uses it: halves go to the even number (2.5 -> 2, 3.5 -> 4).
function Reuse.RoundEven(v)
    local f = math.floor(v)
    local d = v - f
    if d > 0.5 then return f + 1 end
    if d < 0.5 then return f end
    return (f % 2 == 0) and f or f + 1
end

-- Where PlaceTrack really puts a piece: with snap (its default) x and z go to whole numbers and the heading to a
-- step of 45 degrees, exactly as Day8Core rounds them. Returns x, y, z, yaw.
function Reuse.PlacedPose(pos, yaw, snap)
    local x, y, z = xyz(pos)
    if not x then return nil end
    yaw = tonumber(yaw) or 0
    if snap ~= false then
        x, z = Reuse.RoundEven(x), Reuse.RoundEven(z)
        yaw = Reuse.RoundEven(yaw / 45.0) * 45.0
    end
    return x, y, z, yaw
end

-- The rail ends of a piece in the world: { { x, y, z, yaw }, ... } (yaw: the way the rails leave the piece there),
-- and their middle. Pieces without connector data have their origin as the only end.
function Reuse.TrackEnds(prefab, pos, yaw)
    local px, py, pz = xyz(pos)
    if not px then return nil end
    yaw = tonumber(yaw) or 0
    local conns = D8Rails.Connectors and D8Rails.Connectors[prefab]
    local pts = {}
    if type(conns) == 'table' and #conns > 0 then
        for i, c in ipairs(conns) do
            local wx, wz = D8Rails.RotateXZ(px, pz, c.x, c.z, yaw)
            pts[i] = { x = wx, y = py + c.y, z = wz, yaw = (yaw + (c.yaw or 0)) % 360 }
        end
    else
        pts[1] = { x = px, y = py, z = pz, yaw = yaw % 360 }
    end
    local cx, cy, cz = 0, 0, 0
    for _, p in ipairs(pts) do cx, cy, cz = cx + p.x, cy + p.y, cz + p.z end
    local n = #pts
    return pts, { x = cx / n, y = cy / n, z = cz / n }
end

local function yawSame(a, b)
    local d = ((tonumber(a) or 0) - (tonumber(b) or 0)) % 360
    return d < 0.5 or d > 359.5
end

-- Two placed pieces are the same piece: the same kind with its rail ends on the same spots, leaving the same way.
-- A straight laid from its other end is the same piece; a curve laid from its other end bends the other way, so it
-- is not. a and b are { prefab, pos, yaw }.
function Reuse.SameTrack(a, b, tol)
    if type(a) ~= 'table' or type(b) ~= 'table' or a.prefab ~= b.prefab then return false end
    tol = tol or Reuse.TrackTolerance
    local pa = Reuse.TrackEnds(a.prefab, a.pos, a.yaw)
    local pb = Reuse.TrackEnds(b.prefab, b.pos, b.yaw)
    if not pa or not pb or #pa ~= #pb then return false end
    local used = {}
    for _, p in ipairs(pa) do
        local hit = nil
        for j, q in ipairs(pb) do
            if not used[j] and Reuse.Distance(p, q) <= tol and yawSame(p.yaw, q.yaw) then hit = j break end
        end
        if not hit then return false end
        used[hit] = true
    end
    return true
end

-- The cars of a train front to back as one string: 'shunter+minecart'. Takes a consist ({ 'shunter' } or
-- { { type = 'shunter', flipped = true } }) or the cars of GetTrain.
function Reuse.ConsistKey(cars)
    if type(cars) ~= 'table' then return '' end
    local parts = {}
    for i, c in ipairs(cars) do
        parts[i] = tostring(type(c) == 'table' and c.type or c)
    end
    return table.concat(parts, '+')
end

-- A grid of what is already placed, to find a match near a point without comparing against everything.
-- index:Add(pos, item), index:Find(pos, radius, match) -> the first item within radius for which match(item) is true.
local Index = {}
Index.__index = Index

function Reuse.NewIndex(cell)
    return setmetatable({ cell = cell or 4.0, cells = {} }, Index)
end

function Index:Add(pos, item)
    local x, _, z = xyz(pos)
    if not x then return end
    local key = math.floor(x / self.cell) .. ':' .. math.floor(z / self.cell)
    local list = self.cells[key]
    if not list then list = {} self.cells[key] = list end
    list[#list + 1] = { pos = { x = pos.x or pos[1], y = pos.y or pos[2], z = pos.z or pos[3] }, item = item }
end

function Index:Find(pos, radius, match)
    local x, _, z = xyz(pos)
    if not x then return nil end
    local reach = math.max(1, math.ceil(radius / self.cell))
    local cx, cz = math.floor(x / self.cell), math.floor(z / self.cell)
    for ix = cx - reach, cx + reach do
        for iz = cz - reach, cz + reach do
            local list = self.cells[ix .. ':' .. iz]
            if list then
                for _, e in ipairs(list) do
                    if Reuse.Distance(e.pos, pos) <= radius and (not match or match(e.item)) then return e.item end
                end
            end
        end
    end
    return nil
end
