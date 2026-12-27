-- d8-rails level crossings that work by themselves. Every barrier of kind 'road' belongs to a crossing; barriers that stand
-- together are one. The server works out for every train that moves which crossings it comes to and when, at the speed it
-- really has: lamps first, then the arms, open again after the last wagon. A game hears of it once per change.
--
-- An arm never comes down on a player or a vehicle: it waits, and the crossing keeps warning. It goes up again for a
-- vehicle that is still on the rails. Numbers and switches: Config.Crossings.

local max, min, abs, sqrt, sin, cos, rad = math.max, math.min, math.abs, math.sqrt, math.sin, math.cos, math.rad

local STANDARD = {
    Enabled = true, Power = true,
    Warn = 20, WarnMetres = 60, -- seconds before the train the lamps begin, and metres at least
    Arm = 5,                    -- seconds of warning before the arms move
    Closed = 8,                 -- seconds before the train the arms are down at the latest
    Open = 3,                   -- seconds after the last wagon the arms go up
    Tick = 0.25,                -- seconds between two looks
    Together = 14,              -- metres: barriers this near to each other are one crossing
    ArmLength = 4.3, ArmFree = 1.0, VehicleFree = 2.6, -- the room an arm keeps to a player and to the middle of a vehicle
    Rails = 3.5,                -- metres from the middle of the track that count as on the rails
}

local function C(key)
    local own = Config.Crossings
    own = type(own) == 'table' and own[key] or nil
    if own == nil and type(Config.Crossings) == 'table' and Config.Crossings[key] == false then own = false end
    if type(own) == type(STANDARD[key]) then return own end
    return STANDARD[key]
end

local crossings, stale = {}, true -- id (the lowest number of its barriers) -> crossing

--- Barriers came or went: the crossings are put together again before the next look.
function RailsCrossingsChanged() stale = true end

local function dist(a, b)
    local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
    return sqrt(x * x + y * y + z * z)
end

local function now() return GetGameTimer() / 1000 end

local near = {} -- train id -> { at, reach, length, list = { { c, need, at, v } } }: the crossings around it, and what was found last

local function gather()
    stale, near = false, {}
    local ids, old = {}, crossings
    for id, b in pairs(RailsState.barriers) do if (b.kind == 'road' or b.electric) and b.markerId then ids[#ids + 1] = id end end
    table.sort(ids)
    crossings = {}
    for _, id in ipairs(ids) do
        local b, m = RailsState.barriers[id], GetTrackMarker(RailsState.barriers[id].markerId)
        if m then
            local home = nil
            for _, c in pairs(crossings) do if not home and dist(c.pos, m.position) <= C('Together') then home = c end end
            if not home then
                local at = FindTrack(m.position, 3.0)
                home = old[id] or { id = id, state = 'open' }
                home.pos, home.yaw, home.barriers, home.points, home.wide, home.name = m.position, at and at.heading or 0, {}, {}, 0, b.name
                crossings[id] = home
            end
            home.barriers[#home.barriers + 1] = b
            -- every barrier marks a place on the track; with two tracks beside each other they mark one each
            local known = false
            for _, p in ipairs(home.points) do if dist(p, m.position) < 1 then known = true end end
            if not known then
                for _, p in ipairs(home.points) do home.wide = max(home.wide, dist(p, m.position)) end
                home.points[#home.points + 1] = m.position
            end
            -- the core would work it by itself, always at the same distance; from here on it waits for this file
            if not b.auto and C('Enabled') and b.kind == 'road' then b.auto = true SetRailBarrier(b.markerId, b.down == true) end
        end
    end
    -- those of the world itself have a number below 0, and arms of their own
    for i, w in ipairs(RailsWorldCrossings or {}) do
        if #w.arms > 0 then
            crossings[-i] = old[-i] or { id = -i, state = 'open', world = w, pos = w.pos, yaw = w.yaw, barriers = {}, points = { w.pos }, wide = 0, mask = 0 }
        end
    end
end

-- Has a crossing power? What a resource said of it, else a barrier that needs none (kind 'road'), else the network: one
-- barrier that is connected is enough for all of them.
local function hasPower(c)
    if not C('Power') then return false end
    if c.power ~= nil then return c.power end
    if c.world then return true end
    for _, b in ipairs(c.barriers) do if not b.electric or RailsBarrierPowered(b) then return true end end
    return false
end

function RailsCrossingPowered(b)
    if not C('Enabled') then return false end
    if stale then gather() end
    for _, c in pairs(crossings) do
        for _, o in ipairs(c.barriers) do if o == b then return hasPower(c) end end
    end
    return RailsBarrierPowered(b) and true or false
end

-- How far the core looks along the track. An older one stops at 100 m; from there on it is guessed out of the direction.
local see, asked = 100, 0

-- Metres of track between the end of a train that goes first and a crossing, or nil when the train does not come there.
-- Along the track is never shorter than straight, so it goes ahead by what is left in a straight line until it is there.
-- world: a crossing of the world, whose track is known further on than the core looks.
local function away(train, lead, point, reach, world)
    local m, last = dist(lead, point), nil
    for _ = 1, 60 do
        if m > reach then return nil end
        if see < 1000 and m > see and asked < 40 then
            asked = asked + 1
            local a, b = GetTrainLead(train, see), GetTrainLead(train, see + 50)
            if a and b and dist(a, b) > 1 then see = 2000 end
        end
        local p, heading = GetTrainLead(train, min(m, see))
        if not p then return nil end
        local d = dist(p, point)
        if d <= 1.5 then return m end
        if m >= see then
            local rest = world and RailsMetresBefore(world, p.x, p.y, p.z, heading)
            if rest then return see + rest <= reach and see + rest or nil end
            local h = rad(heading)
            local toward = (sin(h) * (point.x - p.x) + cos(h) * (point.z - p.z)) / d
            return toward > 0.7 and see + d <= reach and see + d or nil
        end
        if last and dist(p, last) < 0.05 then return nil end -- the end of the track
        m, last = m + d, p
    end
    return nil
end

-- Does the train stand or ride over it? By way of the crossing its ends are no further apart than it is long.
local function covers(train, point)
    if not train.front or not train.rear then return false end
    return dist(train.front, point) + dist(train.rear, point) <= (train.length or 0) + 1
end

-- What stands around a crossing, looked up once for all its arms.
local function around(c)
    local list = {}
    for _, e in ipairs(GetEntitiesInArea(c.pos, 14, { 'player', 'vehicle' }) or {}) do list[#list + 1] = e end
    return list
end

local function underArm(b, list)
    local h = rad(b.yaw)
    local ax, az = cos(h), -sin(h) -- the arm lies along +X of the model
    for _, e in ipairs(list) do
        local x, z = e.pos.x - b.pos.x, e.pos.z - b.pos.z
        local along = max(0, min(C('ArmLength'), x * ax + z * az))
        local dx, dz = x - ax * along, z - az * along
        if abs(e.pos.y - b.pos.y) < 4 and sqrt(dx * dx + dz * dz) < (e.kind == 'vehicle' and C('VehicleFree') or C('ArmFree')) then return true end
    end
    return false
end

-- Is a vehicle on the rails?
local function onRails(c, list)
    local h = rad(c.yaw)
    for _, e in ipairs(list) do
        if e.kind == 'vehicle' then
            for _, p in ipairs(c.points) do
                if abs(e.pos.y - p.y) < 3 and abs((e.pos.x - p.x) * cos(h) - (e.pos.z - p.z) * sin(h)) < C('Rails') then return true end
            end
        end
    end
    return false
end

local function arm(b, down)
    if (b.down == true) == down then return end
    b.down = down
    SetRailBarrier(b.markerId, down)
end

-- The lamps: on or off for everybody, and the games near it make them blink (client/effects.lua).
local function lampsOf(c)
    if c.world then return { id = c.id, mask = c.mask } end
    local handles = {}
    for _, b in ipairs(c.barriers) do if b.objectHandle and DoesObjectExist(b.objectHandle) then handles[#handles + 1] = b.objectHandle end end
    return { id = c.id, handles = handles, pos = { x = c.pos.x, y = c.pos.y, z = c.pos.z } }
end

local function lamps(c, on)
    if c.world then return end
    for _, b in ipairs(c.barriers) do
        b.warns = on
        if b.objectHandle and DoesObjectExist(b.objectHandle) then
            SetObjectEmission(b.objectHandle, 'Lamp', on and 1.0 or 0.0)
        end
    end
    local l = on and lampsOf(c)
    TriggerClientEvent('d8-rails:crossing', -1, c.id, on, l and l.handles, l and l.pos)
end

-- A game that just came in: the crossings that warn at this moment.
RegisterNetEvent('d8-rails:crossingsHello', { rate = 1, burst = 3, maxBytes = 64 }, function()
    local list = {}
    for _, c in pairs(crossings) do if c.state ~= 'open' then list[#list + 1] = lampsOf(c) end end
    TriggerClientEvent('d8-rails:crossings', source, list)
end)

local function moving() return type(Config.Physics) == 'table' and tonumber(Config.Physics.BarrierSeconds) or 3 end

-- What stands around the arms of a crossing of the world, as metres along its road (s) and to the right of it (t).
local function aroundWorld(w)
    local list = {}
    for _, e in ipairs(GetEntitiesInArea(w.pos, min(60, w.reach), { 'player', 'vehicle' }) or {}) do
        if abs(e.pos.y - w.y) < 4 then
            local x, z = e.pos.x - w.x, e.pos.z - w.z
            list[#list + 1] = { vehicle = e.kind == 'vehicle', x = e.pos.x, z = e.pos.z, s = x * w.dx + z * w.dz, t = x * w.dz - z * w.dx }
        end
    end
    return list
end

local function underWorldArm(a, list)
    local h = rad(a.arm)
    local ax, az = cos(h), -sin(h)
    for _, e in ipairs(list) do
        local x, z = e.x - a.x, e.z - a.z
        local along = max(0, min(a.length, x * ax + z * az))
        local dx, dz = x - ax * along, z - az * along
        if sqrt(dx * dx + dz * dz) < (e.vehicle and C('VehicleFree') or C('ArmFree')) then return true end
    end
    return false
end

-- Is somebody between the arms? On a road only vehicles count, who walks there walks on.
local function inside(zone, list, walkers)
    for _, e in ipairs(list) do
        if (e.vehicle or walkers) and e.s > zone.from and e.s < zone.to and e.t > zone.left - 0.5 and e.t < zone.right + 0.5 then return true end
    end
    return false
end

-- A crossing of the world. In front of who comes the arm goes down first; behind them, where a car leaves the crossing, last and
-- never while one is still between the arms. A road with one arm on each side opens again for who is in there.
local function workWorld(c, at)
    local w, moves, mask, was = c.world, moving(), 0, c.told
    if not c.need then
        if at - (c.last or 0) < C('Open') then return end
        for _, a in ipairs(w.arms) do a.down = nil end
        c.state, c.since, c.looked, c.mask, c.told = 'open', nil, nil, 0, nil
        TriggerClientEvent('d8-rails:worldCrossing', -1, c.id, false, 0)
        TriggerEvent('d8-rails:crossingOpened', c.id)
        return
    end
    c.last = at
    if c.state == 'open' then
        c.state, c.since = 'warning', at
        TriggerEvent('d8-rails:crossingClosing', c.id, c.need, c.train)
    end
    if at - c.since >= C('Arm') or c.need <= C('Closed') + moves * 2 + C('Tick') then
        if c.state == 'closed' and at - (c.looked or 0) < 1 then return end
        c.looked = at
        local list, all, first = aroundWorld(w), true, {}
        for _, a in ipairs(w.arms) do if not a.exit and not (a.down and at - a.down >= moves) then first[a.group] = true end end
        for _, a in ipairs(w.arms) do
            local zone, still = w.zones[a.group], a.down and at - a.down >= moves
            local busy = false
            if a.exit or not zone.exit then busy = inside(zone, list, a.kind ~= 'lanes') end
            -- a train that is there has the rails: what is down stays down
            if c.covered and still then busy = false end
            if not still and not busy then busy = underWorldArm(a, list) end
            if a.exit and first[a.group] and not a.down then busy = true end
            if busy then a.down = nil elseif not a.down then a.down = at end
            if not a.down or at - a.down < moves then all = false end
        end
        c.state = all and 'closed' or 'closing'
    end
    for i, a in ipairs(w.arms) do if a.down then mask = mask + 2 ^ (i - 1) end end
    if mask ~= was then
        c.mask, c.told = mask, mask
        TriggerClientEvent('d8-rails:worldCrossing', -1, c.id, true, mask)
    end
end

local function open(c)
    for _, b in ipairs(c.barriers) do b.byHand = nil arm(b, false) end
    c.state, c.since = 'open', nil
    lamps(c, false)
    if not hasPower(c) then for _, b in ipairs(c.barriers) do RailsBarrierWorks(b, false) end end
    TriggerEvent('d8-rails:crossingOpened', c.id)
end

local function work(c, at)
    if c.world then return workWorld(c, at) end
    if not c.need then
        if c.state ~= 'open' and at - (c.last or 0) >= C('Open') then open(c) end
        return
    end
    c.last = at
    if c.state == 'open' then
        c.state, c.since = 'warning', at
        for _, b in ipairs(c.barriers) do RailsBarrierWorks(b, true) end
        lamps(c, true)
        TriggerEvent('d8-rails:crossingClosing', c.id, c.need, c.train)
    end
    local moves = moving()
    if at - c.since < C('Arm') and c.need > C('Closed') + moves + C('Tick') then return end
    if c.state == 'closed' and at - (c.looked or 0) < 1 then return end
    c.looked = at
    local list, all = around(c), true
    -- a train that is there already has the rails: nobody is let onto them any more
    local caught = not c.covered and onRails(c, list)
    for _, b in ipairs(c.barriers) do
        if not b.byHand then
            local state = b.down and (GetTrackMarker(b.markerId) or {}).state
            if caught or (not b.down or state == 'closing') and underArm(b, list) then arm(b, false) else arm(b, true) end
            if not b.down or state ~= 'closed' then all = false end
        end
    end
    c.state = all and 'closed' or 'closing'
end

local function look()
    if stale then gather() end
    if not next(crossings) then return end
    local at = now()
    for _, c in pairs(crossings) do
        c.need, c.covered = nil, false
        -- closed without a train (CloseCrossing): as if one keeps coming
        if c.held then
            if at < c.held and hasPower(c) then c.need, c.train = C('Warn'), nil else c.held = nil end
        end
    end
    do
        local warn, metres = C('Warn') + C('Tick'), C('WarnMetres')
        for train in pairs(RailsState.trains) do
            local kmh = GetTrainMotion(train)
            local lead = kmh and GetTrainLead(train)
            local v = kmh and abs(kmh) / 3.6 or 0
            local live = nil
            if not lead then live = GetTrain(train) lead = live and live.front end -- off the rails: it may still lie there
            if lead then
                local reach = max(metres, v * warn)
                local mine = near[train]
                if not mine or mine.reach < reach * 1.4 or dist(mine.at, lead) > 100 then
                    live = live or GetTrain(train)
                    mine = { at = lead, reach = reach * 1.4 + 30, length = live and live.length or 0, list = {} }
                    local far = max(mine.reach, mine.length + C('Together')) + 100
                    for _, c in pairs(crossings) do if dist(c.pos, lead) < far then mine.list[#mine.list + 1] = { c = c } end end
                    near[train] = mine
                end
                for _, e in ipairs(mine.list) do
                    local c = e.c
                    local d, need = dist(lead, c.pos), nil
                    if d <= max(reach * 1.4, mine.length + C('Together')) and hasPower(c) then
                        if d <= mine.length + C('Together') then
                            live = live or GetTrain(train)
                            for _, p in ipairs(c.points) do if live and covers(live, p) then need, c.covered = 0, true break end end
                        end
                        -- a crossing that warns already keeps on a little longer, so a train that slows down does not make it blink
                        local far = c.state ~= 'open' and reach * 1.4 or reach
                        if not need and v > 0.3 and d <= far then
                            local since = e.at and at - e.at or 9
                            if since < (e.need and 1 or 0.4) and abs(v - e.v) < 0.05 * v and (not e.need or e.need > 3) then
                                need = e.need and e.need - since -- found less than a second ago, at this speed
                            else
                                for _, p in ipairs(c.points) do
                                    local left = away(train, lead, p, far, c.world)
                                    if left then need = max(0, left - c.wide) / v break end
                                end
                                e.need, e.at, e.v = need, at, v
                            end
                        end
                        if need and (not c.need or need < c.need) then c.need, c.train = need, train end
                    end
                end
            end
        end
    end
    for train in pairs(near) do if not RailsState.trains[train] then near[train] = nil end end
    for _, c in pairs(crossings) do if c.need or c.state ~= 'open' then work(c, at) end end
end
RailsLookAtCrossings = look

CreateThread(function()
    while true do
        Wait(math.floor(max(0.1, C('Tick')) * 1000))
        if C('Enabled') and type(GetTrainLead) == 'function' and type(GetTrainMotion) == 'function' and RailsState.ready ~= false then look() end
    end
end)

--- The crossings of this world: { { id, name, position, state = 'open'|'warning'|'closing'|'closed', seconds, power, barriers } }.
--- One that was made with the world has an id below 0, no barriers, and arms = how many it has and down = how many are down.
exports('GetCrossings', function()
    if stale then gather() end
    local out = {}
    for id, c in pairs(crossings) do
        local list = {}
        for i, b in ipairs(c.barriers) do list[i] = b.id end
        local down = nil
        if c.world then down = 0 for _, a in ipairs(c.world.arms) do if a.down then down = down + 1 end end end
        out[#out + 1] = { id = id, name = c.name, position = c.pos, state = c.state, seconds = c.need, power = hasPower(c), barriers = list, arms = c.world and #c.world.arms, down = down }
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end)

--- Power of one crossing, for electricity that Day8 cannot see: true, false, or nil to look at the network again. Without
--- it the lamps are dark, the arms go up, and who placed them works them by hand.
exports('SetCrossingPower', function(id, on)
    if stale then gather() end
    local c = crossings[tonumber(id) or 0]
    if not c then return false end
    if on == nil then c.power = nil else c.power = on == true end
    return true
end)

--- Closes a crossing without a train for so many seconds (30; 0: it opens again): lamps and bell first, then the arms, and still
--- never on somebody who is under one. To see whether it works, for a film, or to keep a road shut. false: there is no such crossing.
local function close(id, seconds)
    if stale then gather() end
    local c = crossings[tonumber(id) or 0]
    if not c then return false end
    c.held = now() + max(0, min(3600, tonumber(seconds) or 30))
    return true
end
exports('CloseCrossing', close)

-- Admin command, also in the server console: railcrossing <number|near|all> [seconds]. The number is that of GetCrossings.
RegisterCommand('railcrossing', function(source, args)
    if stale then gather() end
    local which, count, seconds = string.lower(tostring(args[1] or 'near')), 0, tonumber(args[2]) or 30
    if which == 'all' then
        for id in pairs(crossings) do if close(id, seconds) then count = count + 1 end end
    elseif tonumber(which) then
        count = close(which, seconds) and 1 or 0
    else
        local p, best, most = GetPlayer(source), nil, 150
        for id, c in pairs(crossings) do
            local d = p and p.position and dist(c.pos, p.position)
            if d and d < most then best, most = id, d end
        end
        if best then count = close(best, seconds) and 1 or 0 end
    end
    local text = count > 0 and ('%d level crossing(s) closed for %d s.'):format(count, seconds) or 'railcrossing <number|near|all> [seconds]: no crossing found.'
    if (tonumber(source) or 0) > 0 then SendChatMessage(source, text) else print('[d8-rails] ' .. text) end
end, true)
