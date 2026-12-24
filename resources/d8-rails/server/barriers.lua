-- d8-rails crossing barriers: physical Crossing_Barrier prop synced via CreateObject,
-- linked to a track gate/road marker, animated on railBarrierChanged, and switchable
-- on foot or from inside a locomotive cab within Config.BarrierRange (default 25 m).

local STATE_TO_ANIM = {
    open = 'Open',
    closing = 'Closing',
    closed = 'Closed',
    opening = 'Opening',
}

local BARRIER_DEDUP_TOLERANCE = 1.5

local function barrierModelId()
    return D8Rails.Bundles.Track .. '?' .. D8Rails.BarrierPrefab
end

local function isBarrierModel(model)
    if type(model) ~= 'string' then return false end
    if model == barrierModelId() then return true end
    local suffix = '?' .. D8Rails.BarrierPrefab
    return model:sub(-#suffix) == suffix
end

local function getDedupTolerance()
    return (Config and tonumber(Config.BarrierDedupTolerance)) or BARRIER_DEDUP_TOLERANCE
end

local function claimedBarrierHandles()
    local claimed = {}
    for _, b in pairs(RailsState.barriers) do
        if b.objectHandle then
            claimed[b.objectHandle] = true
        end
    end
    return claimed
end

-- Find an already-tracked barrier on the same side of a crossing within tolerance.
function RailsFindExistingBarrier(pos, tol)
    local limit = tol or getDedupTolerance()
    local bestId, bestDist = nil, limit
    for bid, b in pairs(RailsState.barriers) do
        if b.pos then
            local d = RailsDist3(b.pos, pos)
            if d <= bestDist then
                bestId = bid
                bestDist = d
            end
        end
    end
    return bestId
end

-- While the start puts all barriers back: the objects that were there before it, instead of all of them every time.
local loose = nil
function RailsLooseBarriers(on)
    local getObjects = rawget(_G, 'GetObjects')
    loose = on and getObjects and getObjects(GetCurrentResourceName()) or nil
end

-- Find unclaimed barrier objects already in the world near pos.
-- When deleteAll is true, deletes all matching unclaimed objects; otherwise reuses the closest one
-- and deletes any extra duplicates within tolerance.
local function claimOrCleanWorldBarrierObject(pos, yaw, tol, deleteAll)
    local getObjects = rawget(_G, 'GetObjects')
    local getObject = rawget(_G, 'GetObject')
    if not getObjects or not getObject then return nil, 0 end

    -- only this resource's objects: never touch props another resource placed
    local handles = loose or getObjects(GetCurrentResourceName())
    if type(handles) ~= 'table' or #handles == 0 then return nil, 0 end

    local limit = tol or getDedupTolerance()
    local claimed = claimedBarrierHandles()
    local matches = {}

    for _, h in ipairs(handles) do
        if not claimed[h] then
            local obj = getObject(h) -- nil: taken away in the meantime
            if obj and isBarrierModel(obj.model) and obj.position then
                local d = RailsDist3(obj.position, pos)
                if d <= limit then
                    matches[#matches + 1] = { handle = h, dist = d }
                end
            end
        end
    end

    if #matches == 0 then return nil, 0 end
    table.sort(matches, function(a, b) return a.dist < b.dist end)

    if deleteAll then
        local removed = 0
        for i = 1, #matches do
            if DeleteObject(matches[i].handle) then
                removed = removed + 1
            end
        end
        return nil, removed
    end

    local keep = matches[1].handle
    local setPos = rawget(_G, 'SetObjectPosition')
    local setRot = rawget(_G, 'SetObjectRotation')
    if setPos then setPos(keep, vector3(pos.x, pos.y, pos.z)) end
    if setRot then setRot(keep, vector3(0, yaw or 0, 0)) end

    local removed = 0
    for i = 2, #matches do
        if DeleteObject(matches[i].handle) then
            removed = removed + 1
        end
    end
    return keep, removed
end

-- Remove any leftover world barrier objects that are not tracked in RailsState.barriers.
function RailsCleanupOrphanBarriers()
    local getObjects = rawget(_G, 'GetObjects')
    local getObject = rawget(_G, 'GetObject')
    if not getObjects or not getObject then return 0 end

    -- only this resource's objects: never touch props another resource placed
    local handles = getObjects(GetCurrentResourceName())
    if type(handles) ~= 'table' or #handles == 0 then return 0 end

    local claimed = claimedBarrierHandles()
    local removed = 0
    for _, h in ipairs(handles) do
        if not claimed[h] then
            local obj = getObject(h)
            if obj and isBarrierModel(obj.model) then
                if DeleteObject(h) then
                    removed = removed + 1
                end
            end
        end
    end
    if removed > 0 then
        RailsLog(('Removed %d orphan crossing barrier object(s) left in the world.'):format(removed))
    end
    return removed
end

-- Barriers on their way, and which way. One that turns back halfway slows down and comes back from where it is: its
-- movement starts at the other end, so it takes over little by little, for as long as it lasts (3 s).
local moving = setmetatable({}, { __mode = 'k' })
local TURN = { blend = 2.9 }

local function applyBarrierVisuals(barrier, state)
    if not barrier or not barrier.objectHandle then return end
    local anim = STATE_TO_ANIM[state] or 'Open'
    local was = moving[barrier]
    moving[barrier] = (state == 'closing' or state == 'opening') and state or nil
    if was and moving[barrier] and was ~= state then
        PlayModelAnimation(barrier.objectHandle, anim, TURN)
    else
        PlayModelAnimation(barrier.objectHandle, anim)
    end
    local lit = (state == 'closed' or state == 'closing' or state == 'opening')
    if barrier.auto then lit = barrier.warns == true end -- its lamps go by the crossing (crossings.lua)
    SetObjectEmission(barrier.objectHandle, 'Lamp', lit and 1.0 or 0.0)
    if barrier.id then
        local prompt = (state == 'closed' or state == 'closing')
            and 'Press {key} to raise crossing barrier'
            or 'Press {key} to lower crossing barrier'
        RailsSetPointText('d8rails:bar:' .. tostring(barrier.id), prompt)
    end
end

function RailsSpawnBarrier(pos, yaw, options)
    options = options or {}
    local p = RailsVecTable(pos)
    local vpos = vector3(p.x, p.y, p.z)
    local tol = options.dedupTolerance or getDedupTolerance()

    -- Reuse an existing tracked barrier on this side of the crossing instead of doubling it.
    local existingId = RailsFindExistingBarrier(p, tol)
    if existingId then
        local existing = RailsState.barriers[existingId]
        if existing then
            if not existing.objectHandle or not DoesObjectExist(existing.objectHandle) then
                local reused = claimOrCleanWorldBarrierObject(p, existing.yaw or yaw or 0, tol)
                existing.objectHandle = reused or CreateObject(barrierModelId(), vpos, existing.yaw or yaw or 0, {
                    collision = true,
                })
            else
                -- Remove any unclaimed duplicate world objects sitting on top of the tracked one.
                local _, extra = claimOrCleanWorldBarrierObject(p, existing.yaw or yaw or 0, tol, true)
                if extra > 0 then
                    RailsLog(('Removed %d duplicate barrier object(s) at crossing #%d.'):format(extra, existingId))
                end
            end
            applyBarrierVisuals(existing, existing.closed and 'closed' or 'open')
            return existingId, nil, true
        end
    end

    local tp = FindTrack(vpos, 8.0)
    if not tp then
        return nil, 'must be placed within 8 m of a railway track'
    end

    local kind = (options.kind == 'road') and 'road' or 'gate'
    -- a road crossing follows the trains: it begins open
    local closed = options.closed == true and kind ~= 'road'
    local name = options.name or ('Crossing #' .. tostring(RailsState.nextBarrierId))
    local markerId, err = AddTrackMarker(kind, tp, {
        name = name,
        closed = closed,
        radius = options.radius or Config.RoadCrossingRadius or 30.0,
    })
    if not markerId then
        return nil, err or 'failed to create barrier marker'
    end

    local handle, removedExtra = claimOrCleanWorldBarrierObject(p, yaw or 0, tol)
    if not handle then
        handle = CreateObject(barrierModelId(), vpos, yaw or 0, {
            collision = true,
        })
    elseif removedExtra > 0 then
        RailsLog(('Reused existing barrier object and removed %d duplicate(s) at %s.'):format(removedExtra, name))
    end

    local id = RailsState.nextBarrierId
    RailsState.nextBarrierId = id + 1

    local barrier = {
        id = id,
        markerId = markerId,
        objectHandle = handle,
        pos = p,
        yaw = yaw or 0,
        kind = kind,
        name = name,
        closed = closed,
        owner = options.owner,
        electric = kind == 'gate' and options.electric == true or nil, -- works by itself while it is connected to power
    }
    -- options.persist = false: kept out of the save (a barrier another resource puts up for a while)
    if options.persist == false then barrier.persist = false end
    RailsState.barriers[id] = barrier
    RailsState.barrierByMarker[markerId] = id
    if RailsCrossingsChanged then RailsCrossingsChanged() end

    local initialState = closed and 'closed' or 'open'
    RailsAddPoint('d8rails:bar:' .. tostring(id), {
        pos = { x = p.x, y = p.y + 1.0, z = p.z },
        radius = 3.0,
        text = closed and 'Press {key} to raise crossing barrier' or 'Press {key} to lower crossing barrier',
        cooldownMs = 800,
    })
    applyBarrierVisuals(barrier, initialState)

    if not options.skipSave then
        -- one from the save whose track was not there at the start: this is that barrier, not a second one
        if barrier.persist ~= false then
            RailsSaveReplace('barriers', function(b) return b.pos ~= nil and RailsDist3(b.pos, p) <= tol end)
        end
        RailsSaveAdd('barriers', barrier)
    end
    return id
end

function RailsRemoveBarrier(barrierId)
    local b = RailsState.barriers[barrierId]
    if not b then return false end
    if b.markerId then
        RemoveTrackMarker(b.markerId)
        RailsState.barrierByMarker[b.markerId] = nil
    end
    if b.objectHandle and DoesObjectExist(b.objectHandle) then
        DeleteObject(b.objectHandle)
    end
    RailsRemovePoint('d8rails:bar:' .. tostring(barrierId))
    RailsState.barriers[barrierId] = nil
    if RailsForgetPower then RailsForgetPower('b' .. barrierId) end
    if RailsCrossingsChanged then RailsCrossingsChanged() end
    RailsSaveDrop('barriers', b)
    return true
end

-- A barrier that players placed is a gate (shut, it stops trains) and with power a road barrier (shut, it stops the road).
function RailsBarrierWorks(b, itself)
    local kind = itself and 'road' or 'gate'
    if not b.electric or (b.mark or 'gate') == kind then return true end
    local old = GetTrackMarker(b.markerId)
    local at = FindTrack(old and vector3(old.position.x, old.position.y, old.position.z) or vector3(b.pos.x, b.pos.y, b.pos.z), 8.0)
    local marker = at and AddTrackMarker(kind, at, { name = b.name, closed = b.closed == true, radius = Config.RoadCrossingRadius or 30.0 })
    if not marker then return false end
    RemoveTrackMarker(b.markerId)
    RailsState.barrierByMarker[b.markerId] = nil
    RailsState.barrierByMarker[marker] = b.id
    b.markerId, b.mark, b.auto, b.byHand, b.warns = marker, kind, itself or nil, nil, false
    b.down = itself and b.closed == true or false
    if itself then SetRailBarrier(marker, b.down) end -- a road marker always begins open
    return true
end

function RailsToggleBarrier(barrierId, closed)
    local b = RailsState.barriers[barrierId]
    if not b or not b.markerId then return false end
    local m = GetTrackMarker(b.markerId)
    local wantClosed = closed
    if wantClosed == nil then
        wantClosed = not (m and (m.state == 'closed' or m.state == 'closing'))
    end
    if b.electric then RailsBarrierWorks(b, RailsCrossingPowered(b)) end
    local ok = SetRailBarrier(b.markerId, wantClosed)
    if ok then
        b.closed = wantClosed
        -- worked by hand: it stays so until the crossing has opened again
        if b.auto then b.byHand, b.down = true, wantClosed end
        RailsSaveTouch('barriers', b)
    end
    return ok
end

-- Drive Crossing_Barrier animation and lamp glow whenever the rail engine changes barrier state.
AddEventHandler('railBarrierChanged', function(markerId, state)
    local bid = RailsState.barrierByMarker[markerId]
    if not bid then return end
    local b = RailsState.barriers[bid]
    if not b then return end
    b.closed = (state == 'closed' or state == 'closing')
    applyBarrierVisuals(b, state)
    -- a road crossing follows the trains by itself: nothing to remember
    if b.kind ~= 'road' and not b.auto then RailsSaveTouch('barriers', b) end
end)

-- On-foot interaction at the barrier post.
AddEventHandler('interactionPressed', function(player, id)
    if type(id) ~= 'string' then return end
    local bidStr = string.match(id, '^d8rails:bar:(%d+)$')
    if not bidStr then return end
    local bid = tonumber(bidStr)
    local b = RailsState.barriers[bid]
    if not b then return end
    local ok = RailsToggleBarrier(bid, nil)
    if ok then
        Notify(player.source, b.closed and 'Closing crossing barrier.' or 'Opening crossing barrier.')
    end
end)

-- Cab keybind (G): toggle all crossing barriers within Config.BarrierRange (default 25 m) of the locomotive.
RegisterNetEvent('d8-rails:toggleCabBarrier', {
    rate = 4,
    burst = 6,
    maxBytes = 64,
}, function()
    local source = source
    local trainId = RailsState.driverToTrain[source]
    if not trainId then return end
    local train = GetTrain(trainId)
    if not train or not train.front then return end

    local range = Config.BarrierRange or 25.0
    local toggled, dead = 0, false
    for bid, b in pairs(RailsState.barriers) do
        local m = b.markerId and GetTrackMarker(b.markerId)
        local refPos = (m and m.position) or b.pos
        if RailsDist3(refPos, train.front) <= range then
            if b.electric and not RailsRemoteWorks(RailsCrossingPowered(b)) then
                dead = true
            elseif RailsToggleBarrier(bid, nil) then
                toggled = toggled + 1
            end
        end
    end

    if toggled > 0 then
        Notify(source, toggled == 1 and 'Toggled crossing barrier.' or ('Toggled %d crossing barriers.'):format(toggled))
    elseif dead then
        RailsNoPower(source)
    else
        Notify(source, ('No crossing barrier within %d m.'):format(math.floor(range)))
    end
end)

-- Player places a crossing barrier item.
RegisterNetEvent('d8-rails:placeBarrier', {
    rate = 2,
    burst = 4,
    maxBytes = 256,
    args = { 'number', 'number', 'number', 'number', 'boolean?' },
}, function(x, y, z, yaw, autoRoad)
    local source = source
    if not Config.EnableBuilding then
        Notify(source, 'Building is disabled on this server.')
        return
    end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local pos = vector3(x, y, z)
    if RailsDist3(p.position, pos) > (Config.BuildRange or 14.0) then
        Notify(source, 'Too far away to place a crossing barrier.', { type = 'error' })
        return
    end
    if not FindTrack(pos, 8.0) then
        Notify(source, 'Place crossing barriers within 8 m of a railway track.', { type = 'error' })
        return
    end

    TakeItem(source, D8Rails.Items.Barrier, 1, function(taken, reason)
        if not taken then
            Notify(source, 'You need a Rail Crossing Barrier.' .. (reason and (' (' .. tostring(reason) .. ')') or ''), { type = 'error' })
            return
        end
        local bid, err, reusedExisting = RailsSpawnBarrier(pos, D8Rails.SnapYaw45(yaw), {
            kind = autoRoad and 'road' or 'gate',
            electric = true,
            owner = GetPlayerSteamId(source),
        })
        if not bid then
            GiveItem(source, D8Rails.Items.Barrier, 1)
            Notify(source, 'Cannot place barrier: ' .. tostring(err), { type = 'error' })
            return
        end
        if reusedExisting then
            GiveItem(source, D8Rails.Items.Barrier, 1)
            Notify(source, 'A crossing barrier already exists on this side (#' .. bid .. ').')
            return
        end
        Notify(source, 'Placed crossing barrier #' .. bid .. '.')
    end)
end)

RegisterNetEvent('d8-rails:removeNearestBarrier', {
    rate = 2,
    burst = 4,
    maxBytes = 128,
    args = { 'number', 'number', 'number' },
}, function(x, y, z)
    local source = source
    if not Config.EnableBuilding then return end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local probe = vector3(x, y, z)
    if RailsDist3(p.position, probe) > (Config.BuildRange or 14.0) then
        probe = p.position
    end
    local bestId, bestD = nil, 6.0
    for bid, b in pairs(RailsState.barriers) do
        local d = RailsDist3(b.pos, probe)
        if d < bestD then bestId, bestD = bid, d end
    end
    if not bestId then
        Notify(source, 'No crossing barrier nearby.')
        return
    end
    if RailsRemoveBarrier(bestId) then
        if Config.RefundOnRemove then
            GiveItem(source, D8Rails.Items.Barrier, 1)
        end
        Notify(source, 'Removed crossing barrier #' .. bestId .. '.')
    end
end)
