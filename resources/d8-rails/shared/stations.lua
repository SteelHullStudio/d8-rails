-- d8-rails stations: what a station looks like, as a list of parts. This one list makes everything: the blocks the server
-- sets, the outline a builder sees, the room the trains need, and where the storage, the lever and the lamps are.
--
-- Places in a station: x = metres to the right of the rails (0: the row of blocks the track lies in), y = blocks above the
-- ground the track lies on, z = metres along the track, from 0. The other side of the track is the same station turned round.

D8Rails.Stations = { Kinds = {}, Names = {}, Parts = {} }
local S = D8Rails.Stations

-- The room of a train along the whole station: the locomotive is 1.30 m wide on each side and 3.82 m high above the ground,
-- so the rows -1, 0 and 1 stay empty up to this height. A platform starts in row 2, 1.5 m from the middle of the track.
S.TrackRow, S.TrackHeight = 1, 4
-- A person needs this many blocks above a floor.
S.Headroom = 3

-- Which way a block faces, as rotation 0-3 of the game: the high end of a ramp, the back of a lamp on a wall.
-- 'back' and 'ahead' are along the track, 'track' and 'away' across it.
local WAY = { back = 0, track = 1, ahead = 2, away = 3 }

local function key(x, y, z) return (x + 512) * 1048576 + (y + 512) * 1024 + z + 512 end
local function whole(v, default)
    if v == nil then v = default end
    v = tonumber(v)
    if not v or v ~= v or v ~= math.floor(v) or math.abs(v) > 400 then error('a whole number is missing', 0) end
    return v
end

-- ---- parts: each puts its blocks in the plan and says where its things are ----

-- plan:put(x, y, z, block, way): one block. way: a name from WAY or a rotation 0-3.
local Plan = {}
Plan.__index = Plan
function Plan:put(x, y, z, block, way)
    if type(block) == 'table' then block, way = block[1], block[2] or way end
    if type(block) ~= 'string' or block == '' then error('a block name is missing', 0) end
    local turn = WAY[way] or whole(way, 0)
    if turn < 0 or turn > 3 then error('a block is turned 0 to 3, or back, track, ahead or away', 0) end
    if math.abs(x) > 40 or z < 0 or z >= self.length or y < 0 or y > 30 then
        error(('%d %d %d is outside the station'):format(x, y, z), 0)
    end
    if math.abs(x) <= S.TrackRow and y < S.TrackHeight then error(('%d %d %d is where the train goes'):format(x, y, z), 0) end
    self.map[key(x, y, z)] = { x = x, y = y, z = z, name = block, turn = turn, loose = self.loose }
end
function Plan:box(what, x0, y0, z0, x1, y1, z1) self.boxes[#self.boxes + 1] = { what = what, x0, y0, z0, x1, y1, z1 } end

local Parts = S.Parts

-- A floor along the track. x, width across, from and to along the track.
function Parts.platform(plan, p)
    local x, w, from, to = whole(p.x, 2), whole(p.width, 4), whole(p.from, 0), whole(p.to, plan.length - 1)
    for z = from, to do for i = x, x + w - 1 do plan:put(i, 0, z, p.block or 'concreteShapes:cube') end end
    plan.floors[#plan.floors + 1] = { x, from, x + w - 1, to, 1 }
    plan:box('platform', x, 0, from, x + w - 1, 0, to)
end

-- One row of ramp, up to the platform. up: the side that is high.
function Parts.ramp(plan, p)
    local x, w, z, up = whole(p.x, 2), whole(p.width, 2), whole(p.z), p.up or 'ahead'
    for i = x, x + w - 1 do plan:put(i, 0, z, p.block or 'concreteShapes:ramp', up) end
end

-- A wall along the track.
function Parts.wall(plan, p)
    local x, y, h, from, to = whole(p.x), whole(p.y, 1), whole(p.height, 3), whole(p.from, 0), whole(p.to, plan.length - 1)
    for z = from, to do for i = y, y + h - 1 do plan:put(x, i, z, p.block or 'woodShapes:cube') end end
end

-- A flat roof at height y on posts that stand on the platform; posts = { { x, z }, ... }.
function Parts.roof(plan, p)
    local x, w, y, from, to = whole(p.x, 3), whole(p.width, 3), whole(p.y, 4), whole(p.from, 0), whole(p.to, plan.length - 1)
    for z = from, to do for i = x, x + w - 1 do plan:put(i, y, z, p.block or 'woodShapes:cubeHalf') end end
    for _, at in ipairs(p.posts or {}) do
        for i = 1, y - 1 do plan:put(whole(at[1]), i, whole(at[2]), p.post or 'woodShapes:poleCentered') end
    end
    plan:box('roof', x, y, from, x + w - 1, y, to)
end

-- The storage: a stack of crates one can walk up to. The goods lie in d8-rails, the crates only show where.
function Parts.storage(plan, p)
    if plan.points.storage then error('a station has one storage', 0) end
    local x, y, z, n, h = whole(p.x, 4), whole(p.y, 1), whole(p.z), whole(p.length, 3), whole(p.height, 2)
    for i = 0, h - 1 do for k = z, z + n - 1 - i do plan:put(x, y + i, k, p.block or 'woodShapes:cube') end end
    plan.points.storage = { x - 0.9, y, z + (n - 1) / 2 }
    plan:box('storage', x, y, z, x, y + h - 1, z + n - 1)
end

-- The lever that sets what the storage does with carts that stand here.
function Parts.lever(plan, p)
    if plan.points.lever then error('a station has one lever', 0) end
    local x, y, z = whole(p.x, 3), whole(p.y, 1), whole(p.z)
    plan:put(x, y, z, p.block or 'steelShapes:poleCentered')
    plan.points.lever = { x, y, z }
end

-- A crane that stands still: a mast and a beam over the track.
function Parts.crane(plan, p)
    local x, z, h = whole(p.x, 3), whole(p.z), whole(p.height, 5)
    for i = 1, h - 1 do plan:put(x, i, z, p.mast or 'steelShapes:poleCentered') end
    for i = x - whole(p.reach, x), x do plan:put(i, h, z, p.beam or 'steelShapes:cubeHalf') end
    plan:box('crane', x - whole(p.reach, x), h, z, x, h, z)
end

-- A place kept for something that comes later, such as the hopper of a mine: no blocks, but no other station there, and
-- GetStation tells where it is. The room of the train stays free here too.
function Parts.place(plan, p)
    if type(p.name) ~= 'string' or p.name == '' then error('a place needs a name', 0) end
    if plan.places[p.name] then error(('there are two places called %s'):format(p.name), 0) end
    local x, y, z = whole(p.x), whole(p.y, 0), whole(p.z)
    local x1, y1, z1 = x + whole(p.width, 1) - 1, y + whole(p.height, 1) - 1, z + whole(p.length, 1) - 1
    if x1 < x or y1 < y or z1 < z or z < 0 or z1 >= plan.length or math.max(math.abs(x), math.abs(x1)) > 40 then error('the place is outside the station', 0) end
    if x <= S.TrackRow and x1 >= -S.TrackRow and y < S.TrackHeight then error('the place is where the train goes', 0) end
    plan.places[p.name] = { x, y, z, x1, y1, z1 }
end

-- A lamp on a wall; at: the side the wall is on.
function Parts.lamp(plan, p)
    local x, y, z = whole(p.x), whole(p.y, 3), whole(p.z)
    plan.loose = true
    plan:put(x, y, z, p.block or 'industrialLight01', p.at or 'away')
    plan.loose = nil
    plan.lamps[#plan.lamps + 1] = { x, y, z }
end

-- A sign on a wall with the station's name; at: the side the wall is on.
function Parts.sign(plan, p)
    local x, y, z = whole(p.x), whole(p.y, 2), whole(p.z)
    plan.loose = true
    plan:put(x, y, z, p.block or 'playerSignWood1x1', p.at or 'away')
    plan.loose = nil
    plan.signs[#plan.signs + 1] = { x, y, z }
end

-- Blocks as drawn: layers from the bottom up, each a list of rows along the track, each row one letter per block from x on.
-- legend = { ['#'] = 'woodShapes:cube', ['/'] = { 'woodShapes:ramp', 'ahead' } }; a dot or a space is nothing.
function Parts.blocks(plan, p)
    local x, y, z = whole(p.x, 2), whole(p.y, 0), whole(p.z, 0)
    for i, rows in ipairs(p.layers or {}) do
        for k, row in ipairs(rows) do
            for c = 1, #row do
                local l = row:sub(c, c)
                if l ~= '.' and l ~= ' ' then
                    local what = (p.legend or {})[l]
                    if not what then error(("the letter '%s' is not in the legend"):format(l), 0) end
                    plan:put(x + c - 1, y + i - 1, z + k - 1, what)
                end
            end
        end
    end
end

-- The order to set blocks in so that each one holds on to something at once: the game looks ten times a second and lets fall
-- what hangs loose. From the bottom up; on one level first what stands on something, then what is beside it, and what only
-- hangs on a wall (loose = true: lamps, signs) at the very end. stands(cell): it stands on something that is not in the list.
-- Returns the list, and the first cell that nothing holds.
function S.Order(cells, stands)
    local out, placed, level, last, late = {}, {}, {}, {}, {}
    local function set(c) out[#out + 1] = c placed[key(c.x, c.y, c.z)] = not c.loose or nil end
    for _, c in ipairs(cells) do
        if c.loose then late[#late + 1] = c else
            level[c.y] = level[c.y] or {}
            table.insert(level[c.y], c)
        end
    end
    for y in pairs(level) do last[#last + 1] = y end
    table.sort(last)
    local function beside(c)
        return placed[key(c.x - 1, c.y, c.z)] or placed[key(c.x + 1, c.y, c.z)] or placed[key(c.x, c.y, c.z - 1)] or placed[key(c.x, c.y, c.z + 1)]
    end
    local hangs = nil
    for _, y in ipairs(last) do
        local rest = {}
        for _, c in ipairs(level[y]) do
            if placed[key(c.x, y - 1, c.z)] or stands(c) then set(c) else rest[#rest + 1] = c end
        end
        while #rest > 0 do
            local still = {}
            for _, c in ipairs(rest) do if beside(c) then set(c) else still[#still + 1] = c end end
            if #still == #rest then -- nothing holds these
                hangs = hangs or still[1]
                for _, c in ipairs(still) do set(c) end
                still = {}
            end
            rest = still
        end
    end
    for _, c in ipairs(late) do
        if not (beside(c) or placed[key(c.x, c.y - 1, c.z)] or placed[key(c.x, c.y + 1, c.z)] or stands(c)) then hangs = hangs or c end
        out[#out + 1] = c
    end
    return out, hangs
end

-- ---- a kind of station, and its plan ----

local plans = {}

-- Everything about a kind of station, made once: cells = { { x, y, z, name, turn }, ... } from the bottom up, clear = the
-- places that must be empty, boxes (for the outline), floors, points and lamps. Or nil and what is wrong.
function S.Plan(kind)
    local def = S.Kinds[kind]
    if not def then return nil, 'unknown kind of station' end
    if plans[kind] and plans[kind].def == def then return plans[kind] end
    local length = tonumber(def.length)
    if not length or length < 3 or length > 64 or length ~= math.floor(length) then return nil, 'length is a whole number from 3 to 64' end
    local plan = setmetatable({ def = def, kind = kind, label = def.label or kind, length = length, map = {}, boxes = {}, floors = {}, points = {}, lamps = {}, signs = {}, places = {} }, Plan)
    for i, p in ipairs(type(def.parts) == 'table' and def.parts or {}) do
        local make = type(p) == 'table' and Parts[p[1]]
        if not make then return nil, ('part %d: there is no part called %s'):format(i, tostring(type(p) == 'table' and p[1] or p)) end
        local ok, why = pcall(make, plan, p)
        plan.loose = nil
        if not ok then return nil, ('part %d (%s): %s'):format(i, p[1], tostring(why)) end
    end
    local cells, top, rows = {}, {}, { -S.TrackRow, S.TrackRow }
    for _, c in pairs(plan.map) do
        cells[#cells + 1] = c
        local column = key(c.x, 0, c.z)
        if not top[column] or c.y > top[column].y then top[column] = c end
        rows[1], rows[2] = math.min(rows[1], c.x), math.max(rows[2], c.x)
    end
    if #cells == 0 or #cells > 2000 then return nil, 'a station has 1 to 2000 blocks' end
    table.sort(cells, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        if a.z ~= b.z then return a.z < b.z end
        return a.x < b.x
    end)
    local hangs = nil
    cells, hangs = S.Order(cells, function(c) return c.y == 0 end)
    if hangs then return nil, ('%s at %d %d %d hangs in the air: it would fall'):format(hangs.name, hangs.x, hangs.y, hangs.z) end
    -- what must be empty: the room of the train, and over every floor the height of a person
    local clear = {}
    local function keep(x, y, z) if not plan.map[key(x, y, z)] then clear[#clear + 1] = { x = x, y = y, z = z } end end
    for z = 0, length - 1 do for x = -S.TrackRow, S.TrackRow do for y = 0, S.TrackHeight - 1 do keep(x, y, z) end end end
    for _, c in pairs(top) do
        if math.abs(c.x) > S.TrackRow then for y = 0, math.max(c.y, S.Headroom) do keep(c.x, y, c.z) end end
    end
    table.sort(clear, function(a, b) -- from the top down, so that nothing falls
        if a.y ~= b.y then return a.y > b.y end
        if a.z ~= b.z then return a.z < b.z end
        return a.x < b.x
    end)
    plan.cells, plan.clear, plan.from, plan.to, plan.map = cells, clear, rows[1], rows[2], nil
    -- the rows no other station may have: its blocks and the places it keeps
    plan.keepFrom, plan.keepTo = rows[1], rows[2]
    for _, b in pairs(plan.places) do plan.keepFrom, plan.keepTo = math.min(plan.keepFrom, b[1]), math.max(plan.keepTo, b[4]) end
    plans[kind] = plan
    return plan
end

-- Adds a kind of station: { label, length, parts, cost = { { item, count }, ... }, slots, itemsPerSecond }. True, or false and why not.
function S.Register(name, def)
    if type(name) ~= 'string' or not name:match('^[%w_%-]+$') or #name > 40 then return false, 'a name has letters, numbers, - and _' end
    if type(def) ~= 'table' then return false, 'a station is a table' end
    local before = S.Kinds[name]
    S.Kinds[name] = def
    local plan, why = S.Plan(name)
    if not plan then S.Kinds[name] = before return false, why end
    if not before then S.Names[#S.Names + 1] = name end
    return true
end

function S.Remove(name)
    S.Kinds[name], plans[name] = nil, nil
    for i, n in ipairs(S.Names) do if n == name then table.remove(S.Names, i) break end end
end

-- ---- in the world: anchor = { x, y, z (the block of place 0 0 0), turn = 0-3 (quarter turns; the track runs to +z, +x, -z, -x) } ----

function S.At(a, x, y, z)
    local t = a.turn
    if t == 0 then return a.x + x, a.y + y, a.z + z end
    if t == 1 then return a.x + z, a.y + y, a.z - x end
    if t == 2 then return a.x - x, a.y + y, a.z - z end
    return a.x - z, a.y + y, a.z + x
end

-- The middle of a place, at its bottom.
function S.Middle(a, x, y, z)
    local wx, wy, wz = S.At(a, x, y, z)
    return { x = wx + 0.5, y = wy, z = wz + 0.5 }
end

-- And back: how far right of the rails, above the ground and along the station a point in the world is.
function S.Local(a, pos)
    local dx, dy, dz, t = pos.x - a.x - 0.5, pos.y - a.y, pos.z - a.z - 0.5, a.turn
    if t == 0 then return dx, dy, dz end
    if t == 1 then return -dz, dy, dx end
    if t == 2 then return -dx, dy, -dz end
    return dz, dy, -dx
end

-- A box of the plan as two corners in the world, the far one past the last block.
function S.Box(a, b)
    local x0, y0, z0 = S.At(a, b[1], b[2], b[3])
    local x1, y1, z1 = S.At(a, b[4], b[5], b[6])
    return { x = math.min(x0, x1), y = math.min(y0, y1), z = math.min(z0, z1) },
        { x = math.max(x0, x1) + 1, y = math.max(y0, y1) + 1, z = math.max(z0, z1) + 1 }
end

-- ---- the kinds that come with d8-rails ----

S.Register('freight_stop', {
    label = 'Freight stop',
    length = 15,
    slots = 48,
    cost = { { 'resourceConcreteMix', 60 }, { 'resourceWood', 150 }, { 'resourceForgedIron', 12 } },
    parts = {
        { 'platform', x = 2, width = 4, from = 1, to = 13 },
        { 'ramp', x = 4, width = 2, z = 0, up = 'ahead' },
        { 'ramp', x = 4, width = 2, z = 14, up = 'back' },
        { 'wall', x = 5, from = 3, to = 9 },
        { 'roof', x = 3, width = 3, y = 4, from = 3, to = 9, posts = { { 3, 3 }, { 3, 9 } } },
        { 'storage', x = 4, z = 5, length = 3, height = 2 },
        { 'lamp', x = 4, z = 4, at = 'away' },
        { 'lamp', x = 4, z = 8, at = 'away' },
        { 'sign', x = 4, y = 2, z = 4, at = 'away' },
        { 'lever', x = 3, z = 10 },
        { 'crane', x = 3, z = 12, height = 5 },
        { 'place', name = 'hopper', x = -5, z = 5, width = 4, length = 5, height = 9 }, -- across the track, for the loading place of a mine
    },
})

-- Those of the server's own config.lua; false takes one of the above away.
for name, def in pairs(type(Config.Stations) == 'table' and type(Config.Stations.Kinds) == 'table' and Config.Stations.Kinds or {}) do
    if def == false then S.Remove(name) else
        local ok, why = S.Register(name, def)
        if not ok then print(('[d8-rails] Config.Stations.Kinds.%s is not used: %s'):format(tostring(name), tostring(why))) end
    end
end
