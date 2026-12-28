-- d8-rails world railway: at the start the line that was planned and saved with the world (world/rails.lua) is laid as
-- real track, so trains, switches and FindTrack know it. It is laid again from that plan at every start and is not in
-- the save; only the way its switches lie is. Players cannot take it up.
--
-- PlaceTrackLine (Day8Core) lays a long line as a few pieces that a player's game gets and draws near the player only.
-- At a station with a passing loop there are two switches: the line runs from switch to switch, and so does the loop.

local Line = { pieces = {}, switches = {}, stations = {}, metres = 0 }
RailsState.worldLine = Line -- pieces: id -> true; switches: id -> record (also in RailsState.switches)

local SAVED = 'd8rails:worldswitches'
local rad, sin, cos = math.rad, math.sin, math.cos

local function settings()
    local world = type(Config.World) == 'table' and Config.World or {}
    return type(world.Track) == 'table' and world.Track or {}
end

function RailsWorldStations() return Line.stations end
function RailsIsWorldTrack(pieceId) return Line.pieces[pieceId] == true end

local function model(set)
    local m = set.Model
    if m == nil then return D8Rails.Bundles.Track .. '?Track_Straight_2m' end
    return m or nil
end

-- A switch of the plan: its kind is made from its radius, angle and hand, one straight model bent along both ways.
local function switchKind(sw, set)
    local name = ('World_Switch_%s_%.2f_%s'):format(tostring(sw.radius), sw.angle, sw.hand > 0 and 'R' or 'L')
    if not RailsState.registeredTracks[name] then
        local a, top = rad(sw.angle), D8Rails.RailTop
        local ahead = sw.radius * sin(a)
        RegisterTrackPiece(name, { kind = 'switch', bend = true, model = model(set), connectors = {
            Conn_A = { x = 0, y = top, z = 0, yaw = 180 },
            Conn_B = { x = 0, y = top, z = ahead, yaw = 0 },
            Conn_C = { x = sw.hand * sw.radius * (1 - cos(a)), y = top, z = ahead, yaw = sw.hand * sw.angle },
        } })
        RailsState.registeredTracks[name] = { prefab = name, label = 'Switch', kind = 'switch', model = model(set), branches = 2, length = ahead, world = true }
    end
    return name
end

-- Where a switch stands, for the save: the same in every start of this world.
local function spot(sw) return ('%.1f,%.1f'):format(sw.x, sw.z) end

local function placeSwitch(sw, set, station)
    local kind = switchKind(sw, set)
    local id, why = PlaceTrack(kind, vector3(sw.x, sw.y, sw.z), sw.yaw, { snap = false })
    if not id then return nil, why end
    local ends = {}
    for _, c in ipairs(GetTrackPiece(id).connectors) do ends[c.name] = c end
    local mid = ends.Conn_B.position
    local rec = { id = id, prefab = kind, pos = { x = sw.x, y = sw.y, z = sw.z }, yaw = sw.yaw, branch = 1, persist = false, world = true,
        station = station and station.id, spot = spot(sw), mid = { x = (sw.x + mid.x) / 2, y = sw.y, z = (sw.z + mid.z) / 2 } }
    return { id = id, ends = ends, rec = rec, metres = sw.radius * (sin(rad(sw.angle)) + rad(sw.angle)) }
end

-- Adds the end of a switch to a line: leaving it, or coming to it.
local function join(line, sw, name, leaving)
    local c, q = sw.ends[name], #line
    line[q + 1], line[q + 2], line[q + 3] = c.position.x, c.position.y - D8Rails.RailTop, c.position.z
    line[q + 4] = leaving and c.yaw or (c.yaw + 180) % 360
end

local function add(line, x, y, z, yaw)
    local q = #line
    line[q + 1], line[q + 2], line[q + 3], line[q + 4] = x, y, z, yaw
end

-- The lines one after the other, from a station with switches if there is one. closed: they end where they begin.
local function chain(plan)
    local stations, from = {}, {}
    for _, s in ipairs(plan.stations) do stations[s.id] = s end
    for _, l in ipairs(plan.lines) do if not l.link then from[l.from] = l end end
    local first = plan.lines[1].from
    if plan.closed then
        for _, s in ipairs(plan.stations) do if s.siding and from[s.id] then first = s.id break end end
    end
    local out, at, seen = {}, first, {}
    while at and not seen[at] do
        seen[at] = true
        local l = from[at]
        out[#out + 1] = { station = stations[at], line = l }
        at = l and l.to
    end
    return out, at ~= nil and at == first
end

-- The part of a planned line between two distances, with its bridges.
local function stretch(l, from, to)
    local list, roads = {}, {}
    local part = { places = {}, step = l.step, length = to - from, stretches = list, crossings = roads }
    local p, q = l.places, 0
    for n = math.ceil(from / l.step - 1e-6), math.min(math.floor(to / l.step + 1e-6), #p / 4 - 1) do
        for k = 1, 4 do q = q + 1 part.places[q] = p[n * 4 + k] end
    end
    local first = math.ceil(from / l.step - 1e-6) * l.step
    for _, s in ipairs(l.stretches or {}) do
        if s.to > first and s.from < to then
            local one = {} for k, v in pairs(s) do one[k] = v end
            one.from, one.to = math.max(0, s.from - first), math.min(to, s.to) - first
            list[#list + 1] = one
        end
    end
    for _, c in ipairs(l.crossings or {}) do
        if c.at > first and c.at < to then
            local one = {} for k, v in pairs(c) do one[k] = v end
            one.at = c.at - first
            roads[#roads + 1] = one
        end
    end
    if l.kept then
        part.kept = {}
        for i, k in ipairs(l.kept) do part.kept[i] = { k[1] - first, k[2] - first } end
    end
    return part
end

-- pause: called between the parts, so that the server goes on meanwhile.
local function layWorld(pause)
    local set = settings()
    if set.Enabled == false or type(GetWorldFile) ~= 'function' then return end
    local ok, plan = pcall(GetWorldFile, 'rails')
    if not ok then return RailsLog('WARNING: the railway of this world cannot be read: ' .. tostring(plan)) end
    if type(plan) ~= 'table' or type(plan.lines) ~= 'table' or not plan.lines[1] or type(plan.stations) ~= 'table' then return end
    if type(PlaceTrackLine) ~= 'function' then
        return RailsLog('WARNING: this world has a railway, but this Day8Core cannot lay long lines yet: a newer one is needed.')
    end
    if plan.version ~= 1 then return RailsLog('WARNING: the railway of this world was made by a newer d8-rails; it is not laid.') end

    local options = { model = model(set), tolerance = set.Tolerance or 0.02, piece = set.Piece or 64, top = D8Rails.RailTop }
    local bridges, boxes, count = RailsBridgeSettings and RailsBridgeSettings(set.Bridges), {}, 0
    if bridges then options.range, options.seen = bridges.Range, bridges.Seen end
    local function ground(x, z) return tonumber((GetTerrainHeight(x, z))) end
    -- the roads that a script drew for this world and keeps in it (slip roads, cycle paths): no pillar on those either
    if bridges then
        local fine, drawn = pcall(GetWorldFile, 'roads')
        if fine and type(drawn) == 'table' and type(drawn.roads) == 'table' then
            for _, l in ipairs(plan.lines) do l.kept = RailsRoadsUnder(l, drawn.roads, bridges) pause() end
        end
    end
    local failed = {}
    local function lay(line, closed)
        if #line < 8 then return end
        options.closed = closed == true
        options.build = boxes[1] and boxes or nil
        boxes = {}
        local ids, metres = PlaceTrackLine(line, options)
        if ids then
            for _, id in ipairs(ids) do Line.pieces[id] = true end
            Line.metres = Line.metres + metres
        else
            failed[#failed + 1] = tostring(metres)
        end
        pause()
    end

    local saved = Config.EnablePersistence and json.decode(GetResourceKvp(SAVED) or '{}') or {}
    local function known(sw)
        Line.pieces[sw.id], Line.switches[sw.id], RailsState.switches[sw.id] = true, sw.rec, sw.rec
        if saved[sw.rec.spot] == 2 and SetSwitch(sw.id, 2) then sw.rec.branch = 2 end
        Line.metres = Line.metres + sw.metres
        if set.Throw ~= false then RailsRegisterTrackInteraction(sw.id) end
    end
    -- adds a planned line, or a part of it, to the track that is being laid, with its bridges
    local function follow(line, l)
        local places = l.places
        if bridges then
            -- the metres of track that lie before it in this line
            local before = 0
            for q = 4, #line, 4 do
                local x, y, z = line[q + 1] or places[1], line[q + 2] or places[2], line[q + 3] or places[3]
                before = before + math.sqrt((x - line[q - 3]) ^ 2 + (y - line[q - 2]) ^ 2 + (z - line[q - 1]) ^ 2)
            end
            count = count + RailsBridges(l, bridges, before, ground, boxes)
        end
        for n = 1, #places, 4 do add(line, places[n], places[n + 1], places[n + 2], places[n + 3]) end
    end

    -- where one line joins another: all three switches of a joint, or the line goes on without them
    local joints, along = {}, {}
    for i, j in ipairs(plan.junctions or {}) do
        local sw, why = placeSwitch(j, set)
        if sw then
            known(sw)
            sw.rec.junction = i
            joints[i] = sw
            if j.line then
                local on = along[j.line] or {}
                along[j.line] = on
                on[#on + 1] = { at = j.at, yaw = j.yaw, ahead = j.radius * sin(rad(j.angle)), sw = sw }
            end
        else failed[#failed + 1] = ('switch %d where two lines join: %s'):format(i, tostring(why)) end
    end
    local parts, round = chain(plan)
    local line, first = {}, nil
    for i, part in ipairs(parts) do
        local s = part.station
        local loop, one, two = s.siding, nil, nil
        if loop and set.Sidings ~= false then
            local why
            one, why = placeSwitch(loop.switches[1], set, s)
            if one then
                two, why = placeSwitch(loop.switches[2], set, s)
                if not two then RemoveTrack(one.id) one = nil end
            end
            if not one then failed[#failed + 1] = ('the switches of station %s: %s'):format(tostring(s.id), tostring(why)) end
        end
        if one then
            known(one) known(two)
            if i == 1 and round then
                first = one
            else
                if i == 1 then add(line, s.x, s.y, s.z, s.yaw) end
                join(line, one, 'Conn_A', false)
                lay(line)
            end
            -- straight on through the station, and the loop beside it
            line = {}
            join(line, one, 'Conn_B', true)
            join(line, two, 'Conn_B', false)
            lay(line)
            line = {}
            join(line, one, 'Conn_C', true)
            local ahead, step, places = loop.switches[1].radius * sin(rad(loop.switches[1].angle)) + 0.5, loop.step, loop.places
            local last = #places / 4 - 1
            for n = 0, last do
                if n * step > ahead and (last - n) * step > ahead then add(line, places[n * 4 + 1], places[n * 4 + 2], places[n * 4 + 3], places[n * 4 + 4]) end
            end
            join(line, two, 'Conn_C', false)
            lay(line)
            line = {}
            join(line, two, 'Conn_A', true)
        elseif i == 1 and not round then
            add(line, s.x, s.y, s.z, s.yaw)
        end
        if part.line then
            local l, on, from = part.line, along[part.line.id], 0
            if on then
                -- from switch to switch: a train along the line comes to its point or to its straight end
                for _, j in ipairs(on) do
                    local k = math.floor(j.at / l.step + 0.5) * 4 + 4
                    j.same = cos(rad(j.yaw - l.places[k])) > 0
                    j.from = j.same and j.at or j.at - j.ahead
                end
                table.sort(on, function(a, b) return a.from < b.from end)
                for _, j in ipairs(on) do
                    follow(line, stretch(l, from, j.from - 0.5))
                    join(line, j.sw, j.same and 'Conn_A' or 'Conn_B', false)
                    lay(line)
                    line, from = {}, j.from + j.ahead + 0.5
                    join(line, j.sw, j.same and 'Conn_B' or 'Conn_A', true)
                end
                follow(line, stretch(l, from, l.length))
            else follow(line, l) end
        else
            -- the last station of a line that does not close
            local h = rad(s.yaw)
            add(line, s.x + sin(h) * s.length, s.y, s.z + cos(h) * s.length, s.yaw)
        end
        Line.stations[#Line.stations + 1] = { id = s.id, position = vector3(s.x, s.y, s.z), yaw = s.yaw, length = s.length, side = s.side, town = s.town, name = s.name,
            switches = one and { one.id, two.id } or {} }
    end
    if first then
        join(line, first, 'Conn_A', false)
        lay(line)
    elseif round then
        -- a loop without a single switch: it ends in its own beginning
        add(line, line[1], line[2], line[3], line[4])
        lay(line, true)
    else
        lay(line)
    end

    -- the lines that join it, from switch to switch
    for _, l in ipairs(plan.lines) do if l.link then
        local a, b = l.begin and joints[l.begin[1]], l.finish and joints[l.finish[1]]
        line = {}
        if a then join(line, a, l.begin[2], true) end
        follow(line, stretch(l, a and 0.5 or 0, b and l.length - 0.5 or l.length))
        if b then join(line, b, l.finish[2], false) end
        lay(line)
    end end
    for _, s in ipairs(plan.stations) do if s.link then
        Line.stations[#Line.stations + 1] = { id = s.id, position = vector3(s.x, s.y, s.z), yaw = s.yaw, length = s.length, side = s.side, town = s.town, name = s.name, switches = {} }
    end end

    for _, why in ipairs(failed) do RailsLog('WARNING: a part of the railway of this world could not be laid: ' .. why) end
    local pieces, switches = 0, 0
    for _ in pairs(Line.pieces) do pieces = pieces + 1 end
    for _ in pairs(Line.switches) do switches = switches + 1 end
    RailsLog(('The railway of this world: %.1f km of track in %d pieces, %d stations, %d switches, %d bridges.'):format(Line.metres / 1000, pieces, #Line.stations, switches, count))
    Line.ready = true
    TriggerEvent('d8-rails:worldRailwayReady', Line.metres, #Line.stations)
end

-- Lays the railway of this world. A plan that is broken stops nothing but itself.
function RailsLayWorld(pause)
    local work = coroutine.create(layWorld)
    local ok, why = coroutine.resume(work, coroutine.yield)
    while ok and coroutine.status(work) ~= 'dead' do
        pause()
        ok, why = coroutine.resume(work)
    end
    if not ok then RailsLog('WARNING: the railway of this world could not be laid: ' .. tostring(why)) end
end

-- A switch of the world was thrown: how it lies is kept over a restart.
function RailsSaveWorldSwitches()
    local ways, any = {}, false
    for id, rec in pairs(Line.switches) do
        rec.branch = GetSwitch(id) or rec.branch
        if rec.branch == 2 then ways[rec.spot] = 2 any = true end
    end
    if any then SetResourceKvp(SAVED, json.encode(ways)) else DeleteResourceKvp(SAVED) end
end

exports('GetWorldRailway', function()
    if not Line.ready then return nil end
    local switches = {}
    for id, rec in pairs(Line.switches) do switches[#switches + 1] = { id = id, station = rec.station, junction = rec.junction, position = vector3(rec.pos.x, rec.pos.y, rec.pos.z), branch = GetSwitch(id) } end
    table.sort(switches, function(a, b) return a.id < b.id end)
    return { length = Line.metres, stations = Line.stations, switches = switches }
end)
exports('IsWorldTrack', function(pieceId) return RailsIsWorldTrack(tonumber(pieceId)) end)
