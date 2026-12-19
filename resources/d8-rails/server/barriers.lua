-- d8-rails crossing barriers: physical Crossing_Barrier prop synced via CreateObject,
-- linked to a track gate/road marker, animated on railBarrierChanged, and switchable
-- on foot or from inside a locomotive cab within Config.BarrierRange (default 25 m).

local STATE_TO_ANIM = {
    open = 'Open',
    closing = 'Closing',
    closed = 'Closed',
    opening = 'Opening',
}

local function applyBarrierVisuals(barrier, state)
    if not barrier or not barrier.objectHandle then return end
    local anim = STATE_TO_ANIM[state] or 'Open'
    PlayModelAnimation(barrier.objectHandle, anim)
    local lit = (state == 'closed' or state == 'closing' or state == 'opening')
    SetObjectEmission(barrier.objectHandle, 'Lamp', lit and 1.0 or 0.0)
    if barrier.id then
        local prompt = (state == 'closed' or state == 'closing')
            and 'Press {key} to raise crossing barrier'
            or 'Press {key} to lower crossing barrier'
        SetInteractionText('d8rails:bar:' .. tostring(barrier.id), prompt)
    end
end

function RailsSpawnBarrier(pos, yaw, options)
    options = options or {}
    local p = RailsVecTable(pos)
    local vpos = vector3(p.x, p.y, p.z)
    local tp = FindTrack(vpos, 8.0)
    if not tp then
        return nil, 'must be placed within 8 m of a railway track'
    end

    local kind = (options.kind == 'road') and 'road' or 'gate'
    local closed = options.closed == true
    local name = options.name or ('Crossing #' .. tostring(RailsState.nextBarrierId))
    local markerId, err = AddTrackMarker(kind, tp, {
        name = name,
        closed = closed,
        radius = options.radius or Config.RoadCrossingRadius or 30.0,
    })
    if not markerId then
        return nil, err or 'failed to create barrier marker'
    end

    local handle = CreateObject(D8Rails.Bundles.Track .. '?' .. D8Rails.BarrierPrefab, vpos, yaw or 0, {
        collision = true,
    })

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
    }
    RailsState.barriers[id] = barrier
    RailsState.barrierByMarker[markerId] = id

    local initialState = closed and 'closed' or 'open'
    AddInteraction('d8rails:bar:' .. tostring(id), {
        pos = { x = p.x, y = p.y + 1.0, z = p.z },
        radius = 3.0,
        text = closed and 'Press {key} to raise crossing barrier' or 'Press {key} to lower crossing barrier',
        cooldownMs = 800,
    })
    applyBarrierVisuals(barrier, initialState)

    if not options.skipSave then
        RailsMarkDirty('barriers')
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
    RemoveInteraction('d8rails:bar:' .. tostring(barrierId))
    RailsState.barriers[barrierId] = nil
    RailsMarkDirty('barriers')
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
    local ok = SetRailBarrier(b.markerId, wantClosed)
    if ok then
        b.closed = wantClosed
        RailsMarkDirty('barriers')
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
    RailsMarkDirty('barriers')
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
    local toggled = 0
    for bid, b in pairs(RailsState.barriers) do
        local m = b.markerId and GetTrackMarker(b.markerId)
        local refPos = (m and m.position) or b.pos
        if RailsDist3(refPos, train.front) <= range then
            if RailsToggleBarrier(bid, nil) then
                toggled = toggled + 1
            end
        end
    end

    if toggled > 0 then
        Notify(source, toggled == 1 and 'Toggled crossing barrier.' or ('Toggled %d crossing barriers.'):format(toggled))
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
        Notify(source, 'Too far away to place a crossing barrier.')
        return
    end
    if not FindTrack(pos, 8.0) then
        Notify(source, 'Place crossing barriers within 8 m of a railway track.')
        return
    end

    TakeItem(source, D8Rails.Items.Barrier, 1, function(taken, reason)
        if not taken then
            Notify(source, 'You need a Rail Crossing Barrier.' .. (reason and (' (' .. tostring(reason) .. ')') or ''))
            return
        end
        local bid, err = RailsSpawnBarrier(pos, D8Rails.SnapYaw45(yaw), {
            kind = autoRoad and 'road' or 'gate',
            owner = GetPlayerSteamId(source),
        })
        if not bid then
            GiveItem(source, D8Rails.Items.Barrier, 1)
            Notify(source, 'Cannot place barrier: ' .. tostring(err))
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
