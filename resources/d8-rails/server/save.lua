-- d8-rails save: how the railway is kept in stored values. Day8Core takes at most 64 KB in one value, so nothing that
-- grows with the railway is in a single one.
--
-- Track pieces and barriers are kept in groups. A piece stays in the group it was put in for as long as it exists, and
-- each group is written by itself, only when something in it changed. So every group on the disk is complete at any
-- moment, a piece is never in two of them, and one new piece costs one small write however long the line is.
-- A train changes all the time and gives cars to other trains, so all trains are written together under a new number;
-- the value 'd8rails:trains' names the number that counts, and is changed last.
--
-- What the save holds but could not be put back (a piece another version of d8-rails knows, a train whose track is
-- missing) stays in the save.

RailsState.restoring = true -- until the save is read nothing of it is written
RailsState.trackGrid = {}   -- cell -> { [track record] = true }, by the middle of the piece
RailsState.switches = {}    -- pieceId -> track record, of the pieces with more than one way

local CELL = 8.0
local TRAINS, TRAIN = 'd8rails:trains', 'd8rails:train:'
local KINDS = {
    tracks = { key = 'd8rails:track:', old = 'd8rails:tracks', size = 150 },
    barriers = { key = 'd8rails:barrier:', old = 'd8rails:barriers', size = 40 },
}
for _, k in pairs(KINDS) do k.groups, k.open = {}, 1 end

-- ---- groups ----
local function group(kind, n)
    local k = KINDS[kind]
    if not k.groups[n] then k.groups[n] = { recs = {}, count = 0, kept = {} } end
    return k.groups[n]
end

local function enter(kind, rec, n)
    local g = group(kind, n)
    rec.group = n
    g.recs[rec] = true
    g.count = g.count + 1
    return g
end

-- Puts a record in the save (persist = false: never).
function RailsSaveAdd(kind, rec)
    if rec.persist == false or rec.group or RailsState.restoring then return end
    local k = KINDS[kind]
    while k.groups[k.open] and k.groups[k.open].count + #k.groups[k.open].kept >= k.size do k.open = k.open + 1 end
    enter(kind, rec, k.open).dirty = true
    RailsMarkDirty(kind)
end

function RailsSaveDrop(kind, rec)
    local k = KINDS[kind]
    local g = rec.group and k.groups[rec.group]
    if not g or not g.recs[rec] then return end
    g.recs[rec] = nil
    g.count = g.count - 1
    g.dirty = true
    k.open = math.min(k.open, rec.group)
    rec.group = nil
    RailsMarkDirty(kind)
end

-- Something about a record changed.
function RailsSaveTouch(kind, rec)
    local g = rec.group and KINDS[kind].groups[rec.group]
    if g then g.dirty = true RailsMarkDirty(kind) end
end

-- ---- what one group looks like ----
local pack, unpackGroup = {}, {}

-- { p = kinds, o = owners, r = { { kind, x, y, z, yaw, way, owner (0: none), gap, gapPrefab }, ... } }
function pack.tracks(g)
    local prefabs, owners, rows, known = {}, {}, {}, {}
    local function number(list, v)
        if v == nil then return 0 end
        local id = (list == prefabs and 'p' or 'o') .. tostring(v)
        if not known[id] then list[#list + 1] = v known[id] = #list end
        return known[id]
    end
    local function row(rec, branch)
        local r = { number(prefabs, rec.prefab), rec.pos.x, rec.pos.y, rec.pos.z, rec.yaw or 0, branch or 1, number(owners, rec.owner) }
        if rec.gap then r[8], r[9] = rec.gap, rec.gapPrefab end
        rows[#rows + 1] = r
    end
    for rec in pairs(g.recs) do
        if GetTrackPiece(rec.id) then row(rec, GetSwitch(rec.id) or rec.branch) end
    end
    for _, rec in ipairs(g.kept) do row(rec, rec.branch) end
    return #rows > 0 and { p = prefabs, o = owners, r = rows } or nil
end

function unpackGroup.tracks(v)
    local out = {}
    for _, r in ipairs(type(v.r) == 'table' and v.r or {}) do
        out[#out + 1] = { prefab = v.p[r[1]], pos = { x = r[2], y = r[3], z = r[4] }, yaw = r[5], branch = r[6], owner = v.o and v.o[r[7]] or nil,
            gap = r[8], gapPrefab = r[9] }
    end
    return out
end

function pack.barriers(g)
    local list = {}
    for b in pairs(g.recs) do
        local m = b.markerId and GetTrackMarker(b.markerId)
        list[#list + 1] = {
            pos = b.pos,
            yaw = b.yaw or 0,
            kind = b.kind or 'gate',
            name = b.name or 'Crossing',
            -- one that worked by itself starts open: a train may not find it shut after a restart
            closed = not b.auto and (m and (m.state == 'closed' or m.state == 'closing') or (not m and b.closed == true)),
            owner = b.owner,
            electric = b.electric,
        }
    end
    for _, b in ipairs(g.kept) do list[#list + 1] = b end
    return #list > 0 and { b = list } or nil
end

function unpackGroup.barriers(v) return type(v.b) == 'table' and v.b or {} end

-- Writes the groups that changed; at most `most` of them, then it returns true when there are more. Each group is
-- complete by itself, so the rest can wait for the next tick.
local function saveGroups(kind, most)
    local k, why, todo = KINDS[kind], nil, {}
    for n, g in pairs(k.groups) do if g.dirty then todo[#todo + 1] = n end end
    for i, n in ipairs(todo) do
        local g = k.groups[n]
        if most and i > most and not why then return true end
        do
            local v = pack[kind](g)
            local ok, err = true, nil
            if v then ok, err = pcall(SetResourceKvp, k.key .. n, v) else DeleteResourceKvp(k.key .. n) end
            if ok then g.dirty = nil else why = err end
        end
    end
    if why then
        RailsMarkDirty(kind) -- tried again at the next save
        error(why, 0)
    end
end

function RailsSaveTracks(most)
    -- a switch another resource threw with the native
    for id, rec in pairs(RailsState.switches) do
        local way = GetSwitch(id)
        if way and way ~= rec.branch then
            rec.branch = way
            if rec.world then RailsMarkDirty('worldline') else RailsSaveTouch('tracks', rec) end
        end
    end
    return saveGroups('tracks', most)
end

function RailsSaveBarriers(most) return saveGroups('barriers', most) end

-- Goes through every saved record of a kind: for group, record in RailsReadSaved(kind). A save from before the groups
-- (all in one value) comes as group 0: RailsSaveLoaded puts those in groups of their own.
function RailsReadSaved(kind)
    local k, numbers = KINDS[kind], {}
    for _, key in ipairs(GetResourceKvpKeys(k.key) or {}) do
        local n = tonumber(key:sub(#k.key + 1))
        if n then numbers[#numbers + 1] = n end
    end
    table.sort(numbers)
    numbers[#numbers + 1] = 0
    local at, n, list, i = 0, nil, {}, 0
    return function() -- one group at a time: thousands of pieces at once take too long
        while i >= #list do
            at, i = at + 1, 0
            n = numbers[at]
            if not n then return nil end
            local v = GetResourceKvp(n == 0 and k.old or k.key .. n)
            list = type(v) == 'table' and (n == 0 and v or unpackGroup[kind](v)) or {}
        end
        i = i + 1
        return n, list[i]
    end
end

-- A saved record is in the world as rec. False when rec already stands for another saved one: the save held it twice.
function RailsSaveEnter(kind, rec, n)
    rec.persist = nil
    if n == 0 then n = nil end
    if n and not rec.group then
        enter(kind, rec, n)
        return true
    end
    if n then
        group(kind, n).dirty = true
        RailsMarkDirty(kind)
        return false
    end
    if rec.group or rec.fromOld then return false end
    rec.fromOld = true
    return true
end

-- A saved record that could not be put back.
function RailsSaveKeep(kind, saved, n)
    local k = KINDS[kind]
    if n == 0 then -- a group of its own, after those there are
        k.leftover = k.leftover or #(GetResourceKvpKeys(k.key) or {}) + 1000
        n = k.leftover
    end
    local g = group(kind, n)
    g.kept[#g.kept + 1] = saved
    if n == k.leftover then g.dirty = true RailsMarkDirty(kind) end
end

-- What stands there now takes the place of the saved ones that could not be put back: isSame(saved) tells which.
function RailsSaveReplace(kind, isSame)
    for _, g in pairs(KINDS[kind].groups) do
        for i = #g.kept, 1, -1 do
            if isSame(g.kept[i]) then
                table.remove(g.kept, i)
                g.dirty = true
                RailsMarkDirty(kind)
            end
        end
    end
end

-- The save is read: from here on it is written. What has no group yet gets one, and then the old value goes.
function RailsSaveLoaded()
    RailsState.restoring = false
    for kind, list in pairs({ tracks = RailsState.tracks, barriers = RailsState.barriers }) do
        for _, rec in pairs(list) do
            rec.fromOld = nil
            RailsSaveAdd(kind, rec)
        end
        if GetResourceKvp(KINDS[kind].old) ~= nil then
            if pcall(saveGroups, kind) then DeleteResourceKvp(KINDS[kind].old) end
        end
    end
end

-- ---- trains ----
local current = { gen = 0, count = 0 }
RailsState.keptTrains = {}
local ROW = 1000
local rows = {} -- car id -> where the last save has it: the number of its train there * ROW + its own in that
local worn = {} -- car id -> true: it was hit or repaired since then

function RailsSaveTrains()
    local gen, n, places = current.gen + 1, 0, {}
    local function write(part, cars)
        n = n + 1
        SetResourceKvp(TRAIN .. gen .. ':' .. n, part)
        for k, id in ipairs(cars or {}) do if id then places[id] = n * ROW + k end end
    end
    for id, st in pairs(RailsState.trains) do
        local parts, cars = RailsSavedParts(id, st)
        for i, part in ipairs(parts) do write(part, cars and cars[i]) end
    end
    for _, t in ipairs(RailsState.keptTrains) do write(t) end
    SetResourceKvp(TRAINS, { gen = gen, count = n })
    for i = 1, current.count do DeleteResourceKvp(TRAIN .. current.gen .. ':' .. i) end
    current = { gen = gen, count = n }
    rows, worn, RailsState.dirty.wear = places, {}, nil
end

--- The health of this car changed, or its plough: that is one row of one train in the save.
function RailsWearChanged(trainId, carId)
    local rec, st = RailsState.cars[carId], RailsState.trains[tonumber(trainId) or 0]
    if RailsLend then RailsLend(carId, rec, st) end
    if not st or rec and rec.persist == false then return end -- not in the save at all
    if rows[carId] then worn[carId] = true end
    RailsMarkDirty(rows[carId] and 'wear' or 'trains')
end

-- Only the trains with such a car are written again, and for the rest as the last save has them: the places of all trains in
-- it are of one moment, so after a crash none stands in another. It costs the same however many trains there are.
function RailsSaveWear()
    local parts = {}
    for id in pairs(worn) do
        local place, rec = rows[id], RailsState.cars[id]
        if place and rec then
            local n = math.floor(place / ROW)
            if parts[n] == nil then parts[n] = GetResourceKvp(TRAIN .. current.gen .. ':' .. n) or false end
            local row = parts[n] and type(parts[n].carInfo) == 'table' and parts[n].carInfo[place % ROW]
            if row then RailsWearRow(row, rec) end
        end
    end
    worn = {}
    for n, part in pairs(parts) do if part then SetResourceKvp(TRAIN .. current.gen .. ':' .. n, part) end end
end

function RailsReadTrains()
    local head = GetResourceKvp(TRAINS)
    if type(head) ~= 'table' then return {} end
    if not head.gen then return head end -- all in one value, as it was before
    current = { gen = head.gen, count = head.count or 0 }
    local list, mine = {}, TRAIN .. head.gen .. ':'
    for i = 1, current.count do
        local t = GetResourceKvp(mine .. i)
        if type(t) == 'table' then list[#list + 1] = t end
    end
    -- of a save that was never finished
    for _, key in ipairs(GetResourceKvpKeys(TRAIN) or {}) do
        if key:sub(1, #mine) ~= mine then DeleteResourceKvp(key) end
    end
    return list
end

-- ---- the track pieces that are there, by place ----
local function cellOf(x, z) return math.floor(x / CELL) * 1048576 + math.floor(z / CELL) end

-- persist = false: not in the save.
function RailsAddTrack(rec, persist)
    if persist == false then rec.persist = false end
    RailsState.tracks[rec.id] = rec
    if not rec.mid then
        local _, mid = D8Rails.Reuse.TrackEnds(rec.prefab, rec.pos, rec.yaw)
        rec.mid = mid or rec.pos
    end
    local key = cellOf(rec.mid.x, rec.mid.z)
    local cell = RailsState.trackGrid[key]
    if not cell then cell = {} RailsState.trackGrid[key] = cell end
    cell[rec] = true
    local meta = D8Rails.TrackByPrefab[rec.prefab]
    if meta and (meta.branches or 1) >= 2 then RailsState.switches[rec.id] = rec end
    RailsSaveAdd('tracks', rec)
    return rec
end

function RailsDropTrack(id)
    local rec = RailsState.tracks[id]
    if not rec then return nil end
    RailsState.tracks[id] = nil
    RailsState.switches[id] = nil
    local key = rec.mid and cellOf(rec.mid.x, rec.mid.z)
    local cell = key and RailsState.trackGrid[key]
    if cell then
        cell[rec] = nil
        if next(cell) == nil then RailsState.trackGrid[key] = nil end
    end
    RailsSaveDrop('tracks', rec)
    return rec
end

-- The records of the pieces whose middle is within radius (seen from above; a few more at the edges).
function RailsTracksNear(x, z, radius)
    local out = {}
    for cx = math.floor((x - radius) / CELL), math.floor((x + radius) / CELL) do
        for cz = math.floor((z - radius) / CELL), math.floor((z + radius) / CELL) do
            for rec in pairs(RailsState.trackGrid[cx * 1048576 + cz] or {}) do out[#out + 1] = rec end
        end
    end
    return out
end
