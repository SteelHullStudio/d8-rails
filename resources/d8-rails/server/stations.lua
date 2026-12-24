-- d8-rails stations on the server: finds the place along the track, shows a builder what it costs and what is in the way,
-- sets the blocks, lays the track that is missing, and can take all of it away again. The storage and the lever are in freight.lua.

RailsState.stations = {} -- id -> { id, kind, name, owner, x, y, z, turn, mode, by, names, cells, before, paid }

local S = D8Rails.Stations
local KEY = 'd8rails:station:'
local PIECE, PIECE_ITEM = 'Track_Straight_2m', 'd8railTrackStraight2m'
local nextId = 1
local asked = {} -- source -> { kind, anchor, found, at }: what this player was shown last and may say yes to
local last = {} -- source -> { id, at }: the station they built last (/railstation undo)
local busy = false -- blocks are being set: one station at a time

local function setting(name, default)
    local v = type(Config.Stations) == 'table' and Config.Stations[name]
    if v == nil or (v == false and type(default) == 'number') then return default end
    return v
end

local function enabled() return type(Config.Stations) ~= 'table' or Config.Stations.Enabled ~= false end

function RailsStationStore(st) return 'station:' .. st.id end
function RailsStationSlots(st) return math.min(64, math.max(1, tonumber((S.Kinds[st.kind] or {}).slots) or 48)) end

-- May this player open the storage and set the lever? True, or false and what to tell them.
function RailsStationCheck(source, st)
    if not RailsIsPlayerId(st.owner) or RailsSharesWith(source, st.owner, 'station') then return true end
    return false, ('%s belongs to %s: ask them to share it with /railshare'):format(st.name, RailsOwnerName(st.owner))
end

local function mayChange(source, st)
    return RailsIsStaff(source) or not RailsIsPlayerId(st.owner) or GetPlayerSteamId(source) == st.owner
end

-- ---- where it goes -------------------------------------------------------------------------------------------------

-- Straight, level track through the middle of this block: 0 when it runs north and south, 1 when east and west; or nil.
local function straightAt(x, y, z)
    local rail = y + D8Rails.RailTop
    local tp = FindTrack(vector3(x + 0.5, rail, z + 0.5), 0.35)
    if not tp or not tp.heading or not tp.position or math.abs(tp.position.y - rail) > 0.06 then return nil end
    local turn = tp.heading / 90
    local near = math.floor(turn + 0.5)
    if math.abs(turn - near) > 0.02 then return nil end
    return near % 2
end

-- The place of a station whose middle is at pos: along the track that is there, else as the builder looks (yaw). from: where
-- they stand, the platform comes on that side; flip: on the other one.
local function anchorAt(plan, pos, yaw, from, flip)
    local x, y, z = math.floor(pos.x), math.floor(pos.y + 0.05), math.floor(pos.z)
    local turn = math.floor((tonumber(yaw) or 0) / 90 + 0.5) % 4
    local tp = FindTrack(vector3(pos.x, pos.y + D8Rails.RailTop, pos.z), 2.5)
    if tp and tp.position then
        x, y, z = math.floor(tp.position.x), math.floor(tp.position.y - D8Rails.RailTop + 0.05), math.floor(tp.position.z)
        local way = straightAt(x, y, z)
        if not way then return nil, 'a station stands along straight, level track in the direction of the blocks' end
        turn = way
        local side = S.Local({ x = x, y = y, z = z, turn = turn }, from or pos)
        if side < 0 then turn = turn + 2 end
    end
    if flip then turn = (turn + 2) % 4 end
    local a = { x = x, y = y, z = z, turn = turn }
    a.x, a.y, a.z = S.At(a, 0, 0, -math.floor(plan.length / 2))
    return a
end

-- What of the track is there, and what has to be laid: { pieces, first = lay the first one too, ahead, back } or nil and why.
local function trackAt(plan, a)
    local from, to = nil, nil
    for z = 0, plan.length - 1 do
        local x, y, wz = S.At(a, 0, 0, z)
        if straightAt(x, y, wz) == a.turn % 2 then
            if to and to ~= z - 1 then return nil, 'the track is interrupted here' end
            from, to = from or z, z
        end
    end
    local len = plan.length - 1
    if not from then
        local n = math.ceil(len / 2)
        return { pieces = n, first = true, ahead = n - 1, back = 0 }
    end
    -- the open end of the track just past this place of the station, way 1 ahead or -1 back: how far along it is
    local function open(z, way)
        local at = S.Middle(a, 0, 0, z)
        for _, e in ipairs(GetFreeTrackEnds(vector3(at.x, at.y + D8Rails.RailTop, at.z), 1.3) or {}) do
            local ex, ey, ez = S.Local(a, e.position)
            if math.abs(ex) < 0.1 and math.abs(ey - D8Rails.RailTop) < 0.1 and (ez - z) * way > -0.05 then return ez end
        end
        return nil
    end
    local t = { pieces = 0, ahead = 0, back = 0 }
    if to < len then
        t.aheadFrom = open(to, 1)
        if not t.aheadFrom then return nil, ('it needs %d m of straight track, and the track goes another way after %d m'):format(len, to - from + 1) end
        t.ahead = math.max(0, math.ceil((len - t.aheadFrom) / 2 - 0.05))
    end
    if from > 0 then
        t.backFrom = open(from, -1)
        if not t.backFrom then return nil, ('it needs %d m of straight track, and the track goes another way after %d m'):format(len, to - from + 1) end
        t.back = math.max(0, math.ceil(t.backFrom / 2 - 0.05))
    end
    t.pieces = t.ahead + t.back
    return t
end

-- Other track where the station comes: a siding beside it, or a switch that branches off to the platform.
local function trackBeside(plan, a)
    for x = plan.from, plan.to do
        if math.abs(x) > S.TrackRow + 1 then
            for z = 0, plan.length - 1, 2 do
                local at = S.Middle(a, x, 0, z)
                local tp = FindTrack(vector3(at.x, at.y + D8Rails.RailTop, at.z), 1.2)
                if tp and tp.position and math.abs((S.Local(a, tp.position))) > 0.8 then return true end
            end
        end
    end
    return false
end

local function overlaps(plan, a)
    local lo, hi = S.Box(a, { plan.keepFrom, -2, 0, plan.keepTo, 6, plan.length - 1 })
    for _, st in pairs(RailsState.stations) do
        local p = S.Plan(st.kind)
        local slo, shi = S.Box(st, p and { p.keepFrom, -2, 0, p.keepTo, 6, p.length - 1 } or { -1, -2, 0, 6, 6, 15 })
        if lo.x < shi.x and hi.x > slo.x and lo.y < shi.y and hi.y > slo.y and lo.z < shi.z and hi.z > slo.z then return st end
    end
    return nil
end

local function pretty(name)
    if name == PIECE_ITEM then return D8Rails.TrackByPrefab[PIECE].label:lower() end
    return (tostring(name):gsub('^resource', ''):gsub('Shapes:.*$', ''):gsub('^terr', ''):gsub('^cnt', ''):gsub('(%l)(%u)', '%1 %2'):lower())
end

-- Looks at every block of the place: what has to be set, what has to go, and whether this player may. Waits in between.
local function inspect(source, plan, a)
    local f = { set = {}, clear = {}, before = {}, ground = 0, other = 0, gone = 0, filled = 0, what = {} }
    local other = overlaps(plan, a)
    if other then return nil, other.name .. ' stands here already' end
    local track, why = trackAt(plan, a)
    if not track then return nil, why end
    f.track = track
    if trackBeside(plan, a) then return nil, 'there is other track on the side of the platform' end
    local looked = 0
    local function see(x, y, z)
        looked = looked + 1
        if looked % 50 == 0 then Wait(0) end
        local st = GetBlockState(x, y, z)
        if not st then return nil, 'the ground here is not loaded yet, try again in a moment' end
        if source and source > 0 then
            local may, no = CanPlayerBuildAt(source, x, y, z)
            if not may then return nil, ('you may not build at %d %d %d (%s)'):format(x, y, z, tostring(no)) end
        end
        return st, nil, not st.isAir and not D8Rails.IsNonSolidBlockName(st.name)
    end
    local function goes(st, lx, ly, lz)
        if st.tileEntity then return ('%s is in the way at %d %d %d: take it away first'):format(pretty(st.name), st.x, st.y, st.z) end
        if st.terrain then f.ground = f.ground + 1 else
            f.other = f.other + 1
            f.what[pretty(st.name)] = (f.what[pretty(st.name)] or 0) + 1
        end
        if st.multiBlock then f.gone = f.gone + 1 else
            f.before[#f.before + 1] = { lx, ly, lz, st.name, st.rotation or 0, st.damage or 0 }
        end
        return nil
    end
    for _, c in ipairs(plan.clear) do
        local x, y, z = S.At(a, c.x, c.y, c.z)
        local st, no, solid = see(x, y, z)
        if not st then return nil, no end
        if solid then
            no = goes(st, c.x, c.y, c.z)
            if no then return nil, no end
            f.clear[#f.clear + 1] = { c.x, c.y, c.z, multi = st.multiBlock }
        end
    end
    local bed, under, depth = {}, {}, math.max(0, setting('Foundation', 4))
    for _, c in ipairs(plan.cells) do
        local x, y, z = S.At(a, c.x, c.y, c.z)
        local st, no, solid = see(x, y, z)
        if not st then return nil, no end
        if solid then
            no = goes(st, c.x, c.y, c.z)
            if no then return nil, no end
        end
        f.set[#f.set + 1] = { c.x, c.y, c.z, c.name, c.turn, multi = solid and st.multiBlock }
        if c.y == 0 then bed[#bed + 1] = { c.x, c.z } end
    end
    -- under the floors, and under track that is laid here, down to the ground
    local middle = track.first and { 0, plan.length - 1 } or nil
    for z = 0, plan.length - 1 do
        local new = middle or (track.aheadFrom and z > track.aheadFrom) or (track.backFrom and z < track.backFrom)
        if new then for x = -S.TrackRow, S.TrackRow do bed[#bed + 1] = { x, z } end end
    end
    local block = (plan.def.foundation or 'concreteShapes:cube')
    for _, b in ipairs(bed) do
        local down = 1
        while true do
            local x, y, z = S.At(a, b[1], -down, b[2])
            local st, no, solid = see(x, y, z)
            if not st then return nil, no end
            if solid then break end
            if down > depth then return nil, ('the ground is more than %d m lower at %d %d: choose a flatter place'):format(depth, x, z) end
            under[#under + 1] = { b[1], -down, b[2], block, 0 }
            f.filled = f.filled + 1
            down = down + 1
        end
    end
    if f.ground > setting('MaxGround', 150) then return nil, ('%d blocks of ground are in the way, at most %d may go: choose a flatter place'):format(f.ground, setting('MaxGround', 150)) end
    if f.other > setting('MaxReplace', 60) then return nil, ('%d blocks are in the way, at most %d may be replaced'):format(f.other, setting('MaxReplace', 60)) end
    table.sort(under, function(p, q)
        if p[2] ~= q[2] then return p[2] < q[2] end
        if p[3] ~= q[3] then return p[3] < q[3] end
        return p[1] < q[1]
    end)
    for _, c in ipairs(f.set) do under[#under + 1] = c end -- from the bottom up, each on or beside the ones before it
    f.set = under
    f.sum = ('%d/%d/%d/%d/%d'):format(f.ground, f.other, f.gone, f.filled, track.pieces)
    return f
end

-- ---- what it costs ---------------------------------------------------------------------------------------------------

local function costOf(plan, found)
    local list = {}
    if setting('Cost', true) ~= false then
        for _, c in ipairs(plan.def.cost or {}) do
            if type(c) == 'table' and type(c[1]) == 'string' and (tonumber(c[2]) or 0) > 0 then list[#list + 1] = { c[1], math.floor(c[2]) } end
        end
    end
    if found.track.pieces > 0 then list[#list + 1] = { PIECE_ITEM, found.track.pieces, track = true } end
    return list
end

-- Takes the list from a player, one after the other; what was taken goes back when something is missing.
local function pay(source, list, done, i, taken)
    i, taken = i or 1, taken or {}
    local c = list[i]
    if not c then return done(true, taken) end
    TakeItem(source, c[1], c[2], function(ok, why)
        if ok then
            taken[#taken + 1] = c
            return pay(source, list, done, i + 1, taken)
        end
        for _, t in ipairs(taken) do GiveItem(source, t[1], t[2]) end
        done(false, ('you need %d %s (%s)'):format(c[2], pretty(c[1]), tostring(why)))
    end)
end

local function giveBack(source, list)
    for _, t in ipairs(list or {}) do if source and GetPlayer(source) then GiveItem(source, t[1], t[2]) end end
end

-- ---- blocks ----------------------------------------------------------------------------------------------------------

local EACH_TICK = 40

-- Puts things as they were: what this station set goes, unless somebody changed it since; what stood there comes back.
-- track: the track stays, so nothing changes where the trains go and under it. Returns how many blocks were left as they are.
local function restore(a, cells, before, source, track)
    local old, left = {}, 0
    local function rails(c) return track and math.abs(c[1]) <= S.TrackRow and c[2] < S.TrackHeight end
    for _, b in ipairs(before) do if not rails(b) then old[b[1] .. ':' .. b[2] .. ':' .. b[3]] = b end end
    local n = 0
    local function put(x, y, z, b)
        n = n + 1
        if n % EACH_TICK == 0 then Wait(0) end
        if SetBlock(x, y, z, b and b[4] or 'air', { rotation = b and b[5] or 0, damage = b and b[6] or 0, by = source or 0, force = true }) ~= true then left = left + 1 end
    end
    for i = #cells, 1, -1 do
        local c = cells[i]
        local x, y, z = S.At(a, c[1], c[2], c[3])
        local k = c[1] .. ':' .. c[2] .. ':' .. c[3]
        local st = not rails(c) and GetBlockState(x, y, z)
        if rails(c) then -- stays
        elseif st and st.name:lower() == c[4]:lower() then put(x, y, z, old[k])
        elseif not st or not st.isAir then left = left + 1 end
        old[k] = nil
    end
    local rest, low = {}, {}
    for _, b in pairs(old) do
        rest[#rest + 1] = { x = b[1], y = b[2], z = b[3], b = b }
        local column = b[1] .. ':' .. b[3]
        low[column] = math.min(low[column] or b[2], b[2])
    end
    table.sort(rest, function(p, q)
        if p.y ~= q.y then return p.y < q.y end
        if p.z ~= q.z then return p.z < q.z end
        return p.x < q.x
    end)
    rest = S.Order(rest, function(c) return low[c.x .. ':' .. c.z] == c.y end)
    for _, c in ipairs(rest) do
        local b = c.b
        local x, y, z = S.At(a, b[1], b[2], b[3])
        local st = GetBlockState(x, y, z)
        if st and st.isAir then put(x, y, z, b) end
    end
    return left
end

-- Who stands where the platform comes is put on top of it: in front, along the track.
local function liftPlayers(plan, a)
    local f = plan.floors[1]
    if not f or type(SetPlayerPosition) ~= 'function' then return end
    for _, src in ipairs(GetPlayers() or {}) do
        local p = GetPlayer(src)
        if p and p.position then
            local x, y, z = S.Local(a, p.position)
            if x > S.TrackRow + 0.4 and x < plan.to + 0.9 and z > -0.9 and z < plan.length - 0.1 and y > -1 and y < 4 then
                local at = S.Middle(a, f[1], f[5], math.max(f[2], math.min(f[4], math.floor(z + 0.5))))
                SetPlayerPosition(src, vector3(at.x, at.y + 0.05, at.z))
            end
        end
    end
end

-- Sets everything; when a block or a piece of track does not go, all of it is taken back. Returns the ids of the track, or nil and why.
local function construct(source, plan, a, found, owner)
    local done, pieces = {}, {}
    local function undo(why)
        for i = #pieces, 1, -1 do RailsRemoveTrackInternal(pieces[i]) end
        restore(a, done, found.before, source)
        return nil, why
    end
    local n = 0
    local function set(c, name, turn)
        n = n + 1
        if n % EACH_TICK == 0 then Wait(0) end
        local x, y, z = S.At(a, c[1], c[2], c[3])
        local ok, why = SetBlock(x, y, z, name, { rotation = turn and (turn + a.turn) % 4 or 0, by = source or 0, force = c.multi or nil })
        if ok ~= true then return ('%s at %d %d %d: %s'):format(pretty(name), x, y, z, tostring(why)) end
        return nil
    end
    for _, c in ipairs(found.clear) do
        local why = set(c, 'air')
        if why then return undo(why) end
    end
    liftPlayers(plan, a)
    for _, c in ipairs(found.set) do
        local why = set(c, c[4], c[5])
        if why then return undo(why) end
        done[#done + 1] = c
    end
    local t = found.track
    local function lay(z, attach)
        local at = S.Middle(a, 0, 0, z)
        local id, why, again = RailsPlaceTrackInternal(PIECE, at, a.turn * 90, attach
            and { attach = true, snapRadius = 0.3, connector = 'Conn_A', raised = true, owner = owner } or { grid = true, owner = owner })
        if id and not again then pieces[#pieces + 1] = id end
        return id, why
    end
    if t.first then
        local id, why = lay(0, false)
        if not id then return undo('the track: ' .. tostring(why)) end
        t.aheadFrom = 2
    end
    for i = 0, t.ahead - 1 do
        local id, why = lay(t.aheadFrom + 2 * i, true)
        if not id then return undo('the track: ' .. tostring(why)) end
    end
    for i = 0, t.back - 1 do
        local id, why = lay(t.backFrom - 2 * i, true)
        if not id then return undo('the track: ' .. tostring(why)) end
    end
    return pieces
end

-- ---- the list of stations --------------------------------------------------------------------------------------------

local function pack(cells)
    local names, index, out = {}, {}, {}
    for i, c in ipairs(cells) do
        if not index[c[4]] then names[#names + 1] = c[4] index[c[4]] = #names end
        out[i] = ('%d,%d,%d,%d,%d'):format(c[1], c[2], c[3], index[c[4]], c[5])
    end
    return names, table.concat(out, ';')
end

local function unpackCells(st)
    local cells = {}
    for x, y, z, n in tostring(st.cells or ''):gmatch('(%-?%d+),(%-?%d+),(%-?%d+),(%d+),%d+') do
        cells[#cells + 1] = { tonumber(x), tonumber(y), tonumber(z), (st.names or {})[tonumber(n)] or 'air' }
    end
    return cells
end

local function save(st)
    if not Config.EnablePersistence then return end
    SetResourceKvp('d8rails:stations', { nextId = nextId })
    SetResourceKvp(KEY .. st.id, {
        id = st.id, kind = st.kind, name = st.name, owner = st.owner, x = st.x, y = st.y, z = st.z, turn = st.turn, mode = st.mode, by = st.by,
        names = st.names, cells = st.cells, before = st.before, paid = st.paid,
    })
end
RailsSaveStation = save

-- What others may know of a station.
local function public(st)
    local plan = S.Plan(st.kind)
    local mid, places = S.Middle(st, 0, 0, plan and (plan.length - 1) / 2 or 7), {}
    for name, b in pairs(plan and plan.places or {}) do local lo, hi = S.Box(st, b) places[name] = { from = lo, to = hi } end
    return {
        id = st.id, kind = st.kind, label = plan and plan.label or st.kind, name = st.name, owner = st.owner, lever = st.mode,
        pos = mid, yaw = st.turn * 90, length = plan and plan.length or 15, x = st.x, y = st.y, z = st.z, turn = st.turn, floors = plan and plan.floors or {},
        places = places,
    }
end

local function list()
    local out = {}
    for _, st in pairs(RailsState.stations) do out[#out + 1] = public(st) end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function tell(target) TriggerClientEvent('d8-rails:stations', target or -1, list()) end

local function pointId(st, what) return ('d8rails:st:%d:%s'):format(st.id, what) end

local LEVER = {
    off = 'Press {key} to load the carts that stand here (the lever is off)',
    load = 'Press {key} to unload the carts instead (the lever loads them)',
    unload = 'Press {key} to switch it off (the lever unloads the carts)',
}

-- The points at the storage and the lever, the mark on the map, the stop on the track and the name on the sign.
local function show(st)
    local plan = S.Plan(st.kind)
    if not plan then return end
    for what, at in pairs(plan.points) do
        local pos = S.Middle(st, at[1], at[2], at[3])
        RailsAddPoint(pointId(st, what), {
            pos = pos, radius = 1.8, cooldownMs = 600,
            text = what == 'lever' and LEVER[st.mode] or ('Press {key} to open the storage of %s'):format(st.name),
        })
    end
    local map = setting('Map', {})
    local mid = S.Middle(st, 0, 0, (plan.length - 1) / 2)
    if type(map) == 'table' and map.Show ~= false and type(AddBlip) == 'function' then
        AddBlip('d8rails:station:' .. st.id, { pos = mid, label = st.name, icon = map.Icon, color = map.Color, map = true, compass = map.Compass == true })
    end
    if st.marker then RemoveTrackMarker(st.marker) st.marker = nil end
    local tp = FindTrack(vector3(mid.x, mid.y + D8Rails.RailTop, mid.z), 1.0)
    if tp then st.marker = AddTrackMarker('station', tp, { name = st.name, radius = plan.length / 2 }) end
    for _, at in ipairs(plan.signs) do
        local x, y, z = S.At(st, at[1], at[2], at[3])
        if type(SetSignText) == 'function' then SetSignText(x, y, z, st.name) end -- a Day8Core that can
    end
end

local function hide(st)
    RailsRemovePoint(pointId(st, 'storage'))
    RailsRemovePoint(pointId(st, 'lever'))
    if type(RemoveBlip) == 'function' then RemoveBlip('d8rails:station:' .. st.id) end
    if st.marker then RemoveTrackMarker(st.marker) st.marker = nil end
end

local function cleanName(name)
    if type(name) ~= 'string' then return nil end
    name = name:gsub('[%c<>]', ''):gsub('%s+', ' '):match('^%s*(.-)%s*$')
    if name == '' then return nil end
    return name:sub(1, 32)
end

local function add(st)
    RailsState.stations[st.id] = st
    RailsState.cartStorage[RailsStationStore(st)] = RailsState.cartStorage[RailsStationStore(st)] or { items = {} }
    show(st)
end

function RailsInitStations()
    if Config.EnablePersistence then
        local meta = GetResourceKvp('d8rails:stations')
        nextId = type(meta) == 'table' and tonumber(meta.nextId) or 1
        local count = 0
        for _, k in ipairs(GetResourceKvpKeys(KEY) or {}) do
            local st = GetResourceKvp(k)
            if type(st) == 'table' and st.id and st.x then
                st.mode = LEVER[st.mode] and st.mode or 'off'
                nextId = math.max(nextId, st.id + 1)
                add(st)
                count = count + 1
                if count % 10 == 0 then Wait(0) end
            end
        end
        if count > 0 then RailsLog(('Restored %d stations.'):format(count)) end
    end
    tell()
    if RailsFreightLookAll then RailsFreightLookAll() end
end

-- ---- building --------------------------------------------------------------------------------------------------------

-- Builds a station at an anchor that was inspected. In a thread. Returns the station, or nil and why.
local function build(source, kind, a, found, options)
    if busy then return nil, 'another station is being built at this moment' end
    busy = true
    local plan = S.Plan(kind)
    local ok, pieces, why = pcall(construct, source, plan, a, found, options.owner)
    busy = false
    if not ok then RailsLog('Building a station failed: ' .. tostring(pieces)) return nil, 'something went wrong, see the server log' end
    if not pieces then return nil, why end
    local st = { id = nextId, kind = kind, owner = options.owner, x = a.x, y = a.y, z = a.z, turn = a.turn, mode = 'off', before = found.before, paid = options.paid, pieces = pieces }
    nextId = nextId + 1
    st.name = cleanName(options.name) or ('%s %d'):format(plan.label, st.id)
    st.names, st.cells = pack(found.set)
    add(st)
    save(st)
    for _, at in ipairs(plan.lamps) do
        local x, y, z = S.At(a, at[1], at[2], at[3])
        if type(SetLight) == 'function' then SetLight(x, y, z, true) end
    end
    tell()
    TriggerEvent('d8-rails:stationBuilt', st.id, public(st), source or 0, options.tag)
    return st
end

-- Takes a station away: its blocks, unless somebody changed them, and what stood there comes back. track: the track laid for
-- it too. True when it goes, and done(how many blocks stay) when it is gone; or false and why not.
function RailsRemoveStation(id, source, track, done)
    local st = RailsState.stations[id]
    if not st then return false, 'there is no such station' end
    if busy then return false, 'another station is being built at this moment' end
    local sid = RailsStationStore(st)
    if RailsStoreSize(sid) > 0 or RailsStoreBusy(sid) then return false, 'there are goods in its storage: take them out first' end
    if track and next(st.pieces or {}) and RailsTrainsAt(st) then return false, 'a train stands on its track' end
    busy = true
    hide(st)
    RailsState.stations[id] = nil
    RailsState.cartStorage[sid] = nil
    RailsSaveStore(sid)
    if Config.EnablePersistence then DeleteResourceKvp(KEY .. id) end
    local back, stays = {}, not track
    if track then
        for i = #(st.pieces or {}), 1, -1 do
            if RailsRemoveTrackInternal(st.pieces[i]) then back[1] = { PIECE_ITEM, (back[1] and back[1][2] or 0) + 1 }
            elseif RailsState.tracks[st.pieces[i]] then stays = true end
        end
    end
    CreateThread(function()
        local ok, left = pcall(restore, st, unpackCells(st), st.before or {}, source, stays)
        busy = false
        if not ok then RailsLog('Taking a station away failed: ' .. tostring(left)) left = 0 end
        if source and Config.RefundOnRemove ~= false then giveBack(source, st.paid) giveBack(source, back) end
        tell()
        TriggerEvent('d8-rails:stationRemoved', id, st.name, source or 0)
        if done then done(left) end
    end)
    return true
end

local function rename(st, name)
    name = cleanName(name)
    if not name then return false, 'a name has 1 to 32 letters' end
    st.name = name
    show(st)
    save(st)
    tell()
    TriggerEvent('d8-rails:stationRenamed', st.id, name)
    return true
end

function RailsSetLever(st, mode, by)
    if not LEVER[mode] or st.mode == mode then return LEVER[mode] ~= nil end
    st.mode, st.by = mode, by
    RailsSetPointText(pointId(st, 'lever'), LEVER[mode])
    save(st)
    if RailsFreightLook then RailsFreightLook(st) end
    TriggerEvent('d8-rails:stationLever', st.id, mode)
    return true
end

-- ---- what a builder asks ---------------------------------------------------------------------------------------------

local function mayBuild(source)
    if not enabled() then return false, 'there are no stations on this server' end
    if not Config.EnableBuilding then return false, 'track building is disabled on this server' end
    if setting('Build', 'everyone') == 'staff' and not RailsIsStaff(source) then return false, 'only staff build stations here' end
    if #S.Names == 0 then return false, 'there are no kinds of stations' end
    return true
end

local function kindAfter(kind, step)
    for i, n in ipairs(S.Names) do if n == kind then return S.Names[(i - 1 + step) % #S.Names + 1] end end
    return S.Names[1]
end

-- The outline while somebody holds the plan: only where it goes; what is in the way is looked at when they click.
RegisterNetEvent('d8-rails:stationLook', {
    rate = 5, burst = 8, maxBytes = 256,
    args = { 'string', 'integer', 'number', 'number', 'number', 'number', 'boolean' },
}, function(kind, step, x, y, z, yaw, flip)
    local source = source
    local ok, why = mayBuild(source)
    if not ok then return TriggerClientEvent('d8-rails:stationAt', source, { why = why }) end
    kind = kindAfter(kind, step)
    local p, plan = GetPlayer(source), S.Plan(kind)
    if not p or not p.position then return end
    local out = { kind = kind, label = plan.label, length = plan.length, kinds = #S.Names }
    local pos = vector3(x, y, z)
    if RailsDist3(p.position, pos) > setting('Reach', 16) then out.why = 'too far away' else
        local a, no = anchorAt(plan, pos, yaw, p.position, flip)
        out.why = no
        local track = a and nil
        if a then track, out.why = trackAt(plan, a) end
        if a then
            out.boxes = {}
            for i, b in ipairs(plan.boxes) do local lo, hi = S.Box(a, b) out.boxes[i] = { lo, hi } end
            local lo, hi = S.Box(a, { -1, 0, 0, 1, S.TrackHeight - 1, plan.length - 1 })
            out.boxes[#out.boxes + 1] = { lo, hi }
        end
        asked[source] = track and { kind = kind, anchor = a, at = GetGameTimer() } or nil
    end
    TriggerClientEvent('d8-rails:stationAt', source, out)
end)

local function sorted(map)
    local out = {}
    for name, n in pairs(map) do out[#out + 1] = { name, n } end
    table.sort(out, function(a, b) return a[2] == b[2] and a[1] < b[1] or a[2] > b[2] end)
    return out
end

-- Looks at the place and shows the builder what it takes. changed: it was asked before and is different now.
local function offer(source, ask, changed)
    local plan = S.Plan(ask.kind)
    local ok, found, why = pcall(inspect, source, plan, ask.anchor)
    if not ok then RailsLog('Looking at a place for a station failed: ' .. tostring(found)) found, why = nil, 'something went wrong, see the server log' end
    if asked[source] ~= ask then return nil end
    if not found then
        asked[source] = nil
        Notify(source, ('No %s here: %s.'):format(plan.label:lower(), why), { type = 'error', seconds = 7 })
        return nil
    end
    ask.found, ask.at = found, GetGameTimer()
    local cost = costOf(plan, found)
    GetInventory(source, function(inv)
        local have, rows = {}, {}
        for _, it in ipairs(inv or {}) do have[it.name] = (have[it.name] or 0) + (it.count or 0) end
        for i, c in ipairs(cost) do rows[i] = { item = c[1], label = pretty(c[1]), count = c[2], have = have[c[1]] or 0 } end
        TriggerClientEvent('d8-rails:stationQuote', source, {
            label = plan.label, name = ('%s %d'):format(plan.label, nextId), length = plan.length, cost = rows, ground = found.ground, filled = found.filled,
            other = sorted(found.what), gone = found.gone, track = found.track.pieces, changed = changed == true, undo = setting('UndoMinutes', 10),
        })
    end)
    return found
end

RegisterNetEvent('d8-rails:stationAsk', { rate = 1, burst = 3, maxBytes = 32, args = {} }, function()
    local source = source
    local ask = asked[source]
    if not ask or ask.looking or not mayBuild(source) then return end
    ask.looking = true
    CreateThread(function() offer(source, ask) ask.looking = nil end)
end)

RegisterNetEvent('d8-rails:stationBuild', { rate = 1, burst = 2, maxBytes = 256, args = { 'string' } }, function(name)
    local source = source
    local ask = asked[source]
    if not ask or not ask.found or ask.looking or not mayBuild(source) then return end
    if GetGameTimer() - ask.at > 120000 then asked[source] = nil return Notify(source, 'That took a while: aim at the place again.', { type = 'error' }) end
    ask.looking = true
    CreateThread(function()
        local function stop(why) asked[source] = nil if GetPlayer(source) then Notify(source, why, { type = 'error', seconds = 7 }) end end
        local plan, before = S.Plan(ask.kind), ask.found.sum
        local ok, found, why = pcall(inspect, source, plan, ask.anchor)
        if not ok or not found then return stop(('No %s here: %s.'):format(plan.label:lower(), tostring(ok and why or 'something went wrong'))) end
        if found.sum ~= before then
            offer(source, ask, true)
            ask.looking = nil
            return
        end
        pay(source, costOf(plan, found), function(paid, taken)
            if not paid then return stop('The station is not built: ' .. tostring(taken) .. '.') end
            CreateThread(function()
                local keep = {}
                for _, t in ipairs(taken) do if not t.track then keep[#keep + 1] = { t[1], t[2] } end end
                local owner = GetPlayerSteamId(source)
                local st, no = build(source, ask.kind, ask.anchor, found, { owner = owner, name = name, paid = keep })
                asked[source] = nil
                if not st then
                    giveBack(source, taken)
                    return stop('The station is not built, everything is as it was: ' .. tostring(no) .. '.')
                end
                last[source] = { id = st.id, at = GetGameTimer() }
                Notify(source, ('%s is there. /railstation undo takes it away again within %d minutes.'):format(st.name, setting('UndoMinutes', 10)), { type = 'success', seconds = 8 })
            end)
        end)
    end)
end)

RegisterNetEvent('d8-rails:stationsHello', { rate = 1, burst = 3, maxBytes = 32 }, function() tell(source) end)

AddEventHandler('playerDropped', function(player)
    local src = type(player) == 'table' and player.source or player
    if src then asked[src], last[src] = nil, nil end
end)

-- ---- /railstation ----------------------------------------------------------------------------------------------------

-- The station whose ground a player stands on, or within `reach` metres of it.
local function stationAt(pos, reach)
    local best, bestD = nil, reach or 6
    for _, st in pairs(RailsState.stations) do
        local plan = S.Plan(st.kind)
        local x, y, z = S.Local(st, pos)
        local dx = math.max(0, (plan and plan.from or -1) - x, x - (plan and plan.to or 5))
        local dz = math.max(0, -z, z - (plan and plan.length or 15) + 1)
        local d = math.sqrt(dx * dx + dz * dz)
        if math.abs(y) < 12 and d < bestD then best, bestD = st, d end
    end
    return best
end
RailsStationAt = stationAt

local USAGE = 'Hold the station plan and aim at your track to build one. /railstation undo, remove, name <text>, list.'
RegisterCommand('railstation', function(source, args)
    if source <= 0 then return end
    local what = tostring(args and args[1] or ''):lower()
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local function say(text, kind) Notify(source, text, { type = kind or 'info', seconds = 7 }) end
    if what == 'list' then
        local names = {}
        for i, st in ipairs(list()) do if i <= 12 then names[i] = ('%s (%d, %d)'):format(st.name, math.floor(st.pos.x), math.floor(st.pos.z)) end end
        return say(#names > 0 and table.concat(names, ', ') or 'There are no stations yet.')
    end
    local st, track = stationAt(p.position), false
    if what == 'undo' then
        local l = last[source]
        if not l or GetGameTimer() - l.at > setting('UndoMinutes', 10) * 60000 or not RailsState.stations[l.id] then return say('There is nothing to undo.') end
        st, track = RailsState.stations[l.id], true
    elseif what ~= 'remove' and what ~= 'name' then return say(USAGE) end
    if not st then return say('Stand on the station.', 'error') end
    if not mayChange(source, st) then return say(('%s belongs to %s.'):format(st.name, RailsOwnerName(st.owner)), 'error') end
    if what == 'name' then
        local ok, why = rename(st, table.concat(args, ' ', 2))
        return say(ok and ('This is %s now.'):format(st.name) or ('Usage: /railstation name <text>: %s.'):format(why), ok and 'success' or 'error')
    end
    local ok, why = RailsRemoveStation(st.id, source, track, function(left)
        if not GetPlayer(source) then return end
        say(('%s is gone.%s'):format(st.name, left > 0 and (' %d blocks were changed since and stay.'):format(left) or ''), 'success')
    end)
    if not ok then return say(('%s stays: %s.'):format(st.name, why), 'error') end
    last[source] = nil
end, false)

-- ---- for other resources ---------------------------------------------------------------------------------------------

exports('GetStations', function() return list() end)
exports('GetStation', function(id) local st = RailsState.stations[tonumber(id)] return st and public(st) or nil end)
exports('GetStationAt', function(pos, reach) local st = stationAt(pos, reach) return st and public(st) or nil end)
exports('GetStationKinds', function()
    local out = {}
    for i, n in ipairs(S.Names) do local p = S.Plan(n) out[i] = { kind = n, label = p.label, length = p.length, blocks = #p.cells } end
    return out
end)
exports('RegisterStationKind', function(name, def)
    local ok, why = S.Register(name, def)
    if ok then -- stations of this kind that were there before the resource that knows it
        for _, st in pairs(RailsState.stations) do if st.kind == name then show(st) end end
        if RailsState.ready then tell() end
    end
    return ok, why
end)
-- The middle of the station at pos, the track running to yaw (0, 90, 180 or 270), the platform on its right. options: name,
-- owner, by (a player whose claims count), tag. True when it starts: then the event d8-rails:stationBuilt(id, station, by, tag)
-- comes, or d8-rails:stationRefused(why, tag).
exports('BuildStation', function(kind, pos, yaw, options)
    local plan, why = S.Plan(kind)
    if not plan then return false, why end
    options = type(options) == 'table' and options or {}
    local a = { x = math.floor(pos.x), y = math.floor(pos.y + 0.05), z = math.floor(pos.z), turn = math.floor((tonumber(yaw) or 0) / 90 + 0.5) % 4 }
    a.x, a.y, a.z = S.At(a, 0, 0, -math.floor(plan.length / 2))
    CreateThread(function()
        local ok, found, no = pcall(inspect, options.by, plan, a)
        if not ok then found, no = nil, found end
        local st, bad = nil, no
        if found then st, bad = build(options.by, kind, a, found, { owner = options.owner, name = options.name, tag = options.tag }) end
        if not st then TriggerEvent('d8-rails:stationRefused', tostring(bad), options.tag) end
    end)
    return true
end)
exports('RemoveStation', function(id) return RailsRemoveStation(tonumber(id)) end)
exports('SetStationName', function(id, name)
    local st = RailsState.stations[tonumber(id)]
    if not st then return false, 'there is no such station' end
    return rename(st, name)
end)
-- mode: 'off', 'load' or 'unload'.
exports('SetStationLever', function(id, mode)
    local st = RailsState.stations[tonumber(id)]
    return st ~= nil and RailsSetLever(st, mode, st.owner)
end)
exports('GetStationGoods', function(id)
    local store = RailsState.cartStorage['station:' .. tostring(tonumber(id))]
    return store and store.items or nil
end)
exports('AddStationGoods', function(id, item)
    local st = RailsState.stations[tonumber(id)]
    if not st or type(item) ~= 'table' then return 0 end
    local n = RailsStoreAdd(RailsStationStore(st), item, RailsStationSlots(st))
    if n > 0 and RailsFreightLook then RailsFreightLook(st) end
    return n
end)
exports('TakeStationGoods', function(id, name, count)
    local st = RailsState.stations[tonumber(id)]
    return st and RailsStoreTake(RailsStationStore(st), name, math.floor(tonumber(count) or 0)) or 0
end)
