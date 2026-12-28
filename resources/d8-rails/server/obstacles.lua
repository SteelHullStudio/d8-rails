-- d8-rails: the train meets what is built or lies on the track (Config.Damage.ToBlocks). Day8Core tells which blocks are in
-- the space a train comes through (GetTrainObstacles); the look goes a little over a second ahead and only at the metres it
-- did not see yet, so a clear track costs next to nothing. What gives way flies apart and slows the train down. What does
-- not (too strong for this speed, or in a land claim, a protected area, at a trader) stops it: there is a closed gate on the
-- track in front of it for as long as the train is there, so every game sees it stop in the same place.

local max, min, floor, abs = math.max, math.min, math.floor, math.abs
local C = RailsDamageSet

local AHEAD, NEAR, LOOK = 1.2, 0.3, 250 -- seconds the look goes ahead; seconds before a block it is watched closely; ms between looks
local MOST = 40                         -- blocks broken in one round
-- how much stronger a block is than its health says, by its material: a boulder and a wall do not fly apart like a wreck
local HARD = { boulder = 8, stone = 4, concrete = 2, ore = 6, steel = 1.5 }

local seen = {}  -- train -> { to = metres already looked at, way, at = when, near = something is there, mass, took, tookAt, tookFor }
local gates = {} -- train -> { marker, x, y, z, name, keep, way = the end of the train it is for }
local ready = nil

local function works()
    if ready == nil then
        ready = type(GetTrainObstacles) == 'function' and type(DamageBlocksInRadius) == 'function'
        if not ready and C('Enabled') and C('ToBlocks') then RailsLog('This Day8Core cannot tell what stands on the track: trains go through blocks, as before.') end
    end
    return ready and C('Enabled') and C('ToBlocks')
end

--- Do trains break what stands on the track here (else they go through it)?
function RailsBreaksBlocks() return works() and true or false end

local function strength(b)
    local own = type(Config.Damage) == 'table' and type(Config.Damage.Hard) == 'table' and Config.Damage.Hard or HARD
    local material, k = tostring(b.material or ''):lower(), 1
    for name, v in pairs(own) do if material:find(name, 1, true) then k = max(k, tonumber(v) or 1) end end
    return max(1, b.health or 1) * k
end

-- What a train can break at this speed: heavier hits harder.
local function force(trainId, s, kmh)
    if not s.mass then local live = GetTrain(trainId) s.mass = live and live.mass or 20000 end
    return abs(kmh) * C('BlockDamagePerKmh') * max(0.3, min(2, math.sqrt(s.mass / 20000))) * (RailsPloughShare(trainId, kmh))
end

local function open(trainId)
    local g = gates[trainId]
    if g then gates[trainId] = nil RemoveTrackMarker(g.marker) end
end

-- The end of a train that goes this way: 1 its front, -1 its rear.
local function tip(trainId, way)
    local live = GetTrain(trainId)
    return live and (way < 0 and live.rear or live.front) or nil
end

-- What it broke a moment ago took a share of what it can break. The brakes take that off its speed (RailsHoldTrain): until
-- they did, it counts against what comes next. t: when it comes there.
local function spent(s, t)
    return s.took and s.took * max(0, min(1, 1 - (t - s.tookAt) / s.tookFor)) or 0
end

local function stop(trainId, b, keep, way)
    local g = gates[trainId]
    if g and g.x == b.x and g.y == b.y and g.z == b.z then return end
    open(trainId)
    local at = GetTrainLead(trainId, max(0.1, b.distance - 0.7))
    local marker = at and AddTrackMarker('gate', at, { name = 'obstacle', closed = true })
    if marker then gates[trainId] = { marker = marker, x = b.x, y = b.y, z = b.z, name = b.name, keep = keep, way = way, at = at, soft = (b.health or 1) / strength(b) } end
end

local function hit(x, y, z, amount)
    return DamageBlocksInRadius(x + 0.5, y + 0.5, z + 0.5, 0.5, max(1, floor(amount)), { respectProtection = C('RespectClaims') })
end

--- The block that holds this train, as it stands in front of it now: { x, y, z, name, keep = it may not be broken }, or nil.
function RailsObstacleAt(trainId)
    local g = gates[trainId]
    local at = g and tip(trainId, g.way)
    return at and RailsDist3(at, g.at) <= 2 and g or nil -- (else something else stopped it, before it came there)
end

--- The train ran into the gate in front of a block: the block takes the blow too. Which way the train went then (1: its
--- front first, -1: its rear), or false when there was no block; and whether that is one it may not break.
function RailsObstacleHit(trainId, kmh)
    local g = RailsObstacleAt(trainId)
    if not g then return false end
    local s = seen[trainId] or {}
    if not g.keep then hit(g.x, g.y, g.z, force(trainId, s, kmh * g.way) * (1 - spent(s, GetGameTimer())) * g.soft) end
    TriggerEvent('d8-rails:trainHitBlock', trainId, { x = g.x, y = g.y, z = g.z, name = g.name }, kmh, false)
    return g.way, g.keep
end

local bang = {}
-- Breaks what is there now. The share of the train's force it took.
local function smash(trainId, b, have, kmh)
    local need, tries = strength(b), 0
    -- a wreck comes apart in steps: whole, dented, a frame
    repeat
        tries = tries + 1
        hit(b.x, b.y, b.z, (b.health or 1) + 1)
        local now = GetBlock(b.x, b.y, b.z)
        local gone = not now or now.name == 'air' or now.name == ''
    until gone or tries >= 5
    TriggerEvent('d8-rails:trainHitBlock', trainId, b, kmh, true)
    if not b.solid then return 0 end
    local st, t = RailsState.trains[trainId], GetGameTimer()
    if t - (bang[trainId] or -1e9) > 500 then
        bang[trainId] = t
        TriggerClientEvent('d8-rails:smash', -1, { x = b.x + 0.5, y = b.y + 0.5, z = b.z + 0.5 }, min(1, 0.3 + kmh / 80))
    end
    local _, share = RailsPloughShare(trainId, D8Rails.Motion(trainId) or 0)
    RailsDamageTrain(trainId, need * 0.25 * share, { cause = 'block', by = st and st.driver, car = (D8Rails.Motion(trainId) or 0) < 0 and #(GetTrain(trainId) or { cars = {} }).cars or 1 })
    return min(1, need / max(1, have))
end

-- A plate that lies flat between the rails is lower than they are: players lay a crossing of their own with them. Turned any
-- other way, or a block higher, it stands in the way like everything else.
local flats, flatOf = {}, nil
local function flat(trainId, b)
    local shape = tostring(b.name):match(':(.+)$')
    local list = type(Config.Damage) == 'table' and Config.Damage.Flat
    if not shape or type(list) ~= 'table' or type(GetBlockState) ~= 'function' then return false end
    if flatOf ~= list then
        flatOf, flats = list, {}
        for _, name in ipairs(list) do flats[name] = true end
    end
    if not flats[shape] then return false end
    local rails, at = GetTrainLead(trainId, b.distance), GetBlockState(b.x, b.y, b.z)
    local turn = at and tonumber(at.rotation)
    return turn ~= nil and (turn < 4 or turn > 23) and rails ~= nil and b.y + 0.1 <= rails.y
end

-- Does a train do anything with it? Grass and crops it goes through, as everybody does, and rubbish it may not touch as well.
local function matters(trainId, b)
    if b.solid then return not flat(trainId, b) end
    return not b.plant and not (b.protected ~= nil and C('RespectClaims'))
end

-- One look for one train. True: something is near, look again soon.
local function look(trainId, kmh, t)
    local way, v = kmh < 0 and -1 or 1, abs(kmh) / 3.6
    local signed = kmh
    kmh = abs(kmh)
    local s = seen[trainId]
    if s and s.way ~= way then open(trainId) end -- it goes away from what stood in front of it
    if not s or s.way ~= way or t - s.at > 2000 then
        s = { way = way, to = 0, at = t, mass = nil }
        seen[trainId] = s
    end
    local far = 3 + v * AHEAD
    if not s.near then
        -- only the new metres; one more, for a train that went faster than it did at the last look
        local from = max(0, s.to - v * (t - s.at) / 1000 * 1.1 - 1)
        s.to, s.at = far, t
        if from >= far then return false end
        for _, b in ipairs(GetTrainObstacles(trainId, far, { from = from, plants = false }) or {}) do
            if matters(trainId, b) then s.near = true break end
        end
        if not s.near then return false end
    end
    s.at, s.to = t, 0
    local list = GetTrainObstacles(trainId, far, { plants = false }) or {}
    local have, taken, broken, any, held = force(trainId, s, signed), 0, 0, false, false
    if gates[trainId] then have = have * 0.97 end -- a gate goes when the train is clearly fast enough, and not to and fro
    for i = 1, #list do
        local b = list[i]
        -- a door or a gate over the track is no obstacle: nobody can tell from here whether it is open
        if matters(trainId, b) and not (type(IsDoorBlock) == 'function' and IsDoorBlock(b.x, b.y, b.z)) then
            any = true
            local keep = b.protected ~= nil and C('RespectClaims')
            if b.solid and (keep or strength(b) > have * (1 - spent(s, t + b.distance / max(v, 0.1) * 1000))) then
                stop(trainId, b, keep, way)
                held = true
                break
            elseif not keep and b.distance <= 0.6 + v * 0.1 and broken < MOST then
                broken = broken + 1
                local share = smash(trainId, b, have, kmh)
                if share > 0 then
                    taken = min(0.95, taken + share)
                    s.took = min(0.95, spent(s, t) + share)
                    s.tookAt, s.tookFor = t, 150 + 1500 * s.took
                end
            elseif b.solid then
                break -- the next one waits its turn
            end
        end
    end
    if not held then open(trainId) end -- what stands there gives way at this speed, or is gone
    if taken > 0 and RailsHoldTrain then RailsHoldTrain(trainId, min(1, 0.15 + taken), floor(150 + 1500 * taken)) end
    if not any then s.near = false s.to = far end
    return any
end

--- One round over the trains that roll: milliseconds until the next.
function RailsObstacleTick()
    if not works() then return 5000 end
    local t, soon = GetGameTimer(), false
    local rolling = GetTrains({ moving = true }) or {}
    for i = 1, #rolling do
        local kmh = GetTrainMotion(rolling[i])
        -- (whatever goes wrong with one of them, the others are looked at as ever, and so is this one the next time)
        if kmh and abs(kmh) > 0.5 and D8Rails.Try('what stands on the track', look, rolling[i], kmh, t) then soon = true end
    end
    -- a gate goes when the block is gone, or the train
    for trainId, g in pairs(gates) do
        if t - (g.looked or 0) > 500 then
            g.looked = t
            local at, now = tip(trainId, g.way), GetBlock(g.x, g.y, g.z)
            if not at or not now or now.name ~= g.name or RailsDist3(at, g.at) > 60 then open(trainId) end
        end
    end
    -- (a train of another resource counts as well: it is gone when the core does not know it any more)
    for trainId in pairs(seen) do if not GetTrainMotion(trainId) then seen[trainId], bang[trainId] = nil, nil open(trainId) end end
    return soon and 50 or LOOK
end

CreateThread(function()
    while true do Wait(D8Rails.Try('what stands on the track', RailsObstacleTick) or LOOK) end
end)
