-- d8-rails building, ground validation, switch throwing and rail infrastructure blocks.

-- Grass, plants, water and loose debris do not count as ground (list in shared/definitions.lua).
local isNonSolidBlockName = D8Rails.IsNonSolidBlockName

local function isClearAbove(block)
    if not block then return false end
    return isNonSolidBlockName(block.name)
end

local function isSolidGround(block)
    if not block then return false end
    return not isNonSolidBlockName(block.name)
end

-- Validates that every sampled point under a track piece rests on level solid ground
-- and has clear space at track height.
-- raised: the piece continues existing track, which carries it: no ground needed below, only free space.
function RailsCheckLevelGround(prefab, pos, yaw, raised)
    if not Config.RequireLevelGround then return true end
    local meta = D8Rails.TrackByPrefab[prefab]
    if not meta then return false, 'unknown track piece' end

    local px = pos.x or pos[1] or 0
    local py = pos.y or pos[2] or 0
    local pz = pos.z or pos[3] or 0
    -- 0.05 m tolerance: an end height of 39.99999 is the top of block 39, not block 38
    local by = math.floor(py + 0.05)

    local checked = {}
    local samples = meta.footprint or { { 0, 0 } }
    for _, pt in ipairs(samples) do
        local lx, lz = pt[1], pt[2]
        -- Check centre line and +/- 0.45 m across the ballast width.
        for _, side in ipairs({ 0, -0.45, 0.45 }) do
            local wx, wz = D8Rails.RotateXZ(px, pz, lx + side, lz, yaw)
            local bx, bz = math.floor(wx), math.floor(wz)
            local key = bx .. ':' .. bz
            if not checked[key] then
                checked[key] = true
                local below = GetBlock(bx, by - 1, bz)
                if not below then
                    return false, 'the ground here is not loaded yet, try again in a moment'
                end
                if not raised and not isSolidGround(below) then
                    return false, ('no solid ground under the track at %d %d %d (%s). Start on flat, solid ground, or continue the end of existing track to build up')
                        :format(bx, by - 1, bz, (below.name and below.name ~= '') and below.name or 'air')
                end
                local at = GetBlock(bx, by, bz)
                if at and not isClearAbove(at) then
                    return false, ('the ground is not level: %s is in the way at %d %d %d. Clear it or aim one block higher')
                        :format(tostring(at.name), bx, by, bz)
                end
            end
        end
    end

    return true
end

local function switchBranchLabel(prefab, branch)
    local meta = D8Rails.TrackByPrefab[prefab] or RailsState.registeredTracks[prefab]
    if not meta or (meta.branches or 1) < 2 then return 'Straight' end
    if branch == 1 then return 'Straight' end
    if meta.branches == 3 then
        return branch == 2 and 'Diverge Left' or 'Diverge Right'
    end
    return 'Diverge'
end

function RailsRegisterTrackInteraction(pieceId)
    local rec = RailsState.tracks[pieceId] or RailsState.switches[pieceId]
    if not rec then return end
    local meta = D8Rails.TrackByPrefab[rec.prefab] or RailsState.registeredTracks[rec.prefab]
    if not meta or (meta.branches or 1) < 2 then return end

    local live = GetTrackPiece(pieceId)
    local pos = (live and live.position) or rec.pos
    local branch = GetSwitch(pieceId) or rec.branch or 1
    local label = switchBranchLabel(rec.prefab, branch)
    RailsAddPoint('d8rails:sw:' .. tostring(pieceId), {
        pos = { x = pos.x, y = pos.y + 0.5, z = pos.z },
        radius = 3.0,
        text = ('Press {key} to throw switch (%s)'):format(label),
        cooldownMs = 600,
    })
end

function RailsSetSwitchInternal(pieceId, branch)
    local rec = RailsState.tracks[pieceId] or RailsState.switches[pieceId]
    local meta = rec and D8Rails.TrackByPrefab[rec.prefab]
    local live = GetTrackPiece(pieceId)
    if not live then return false, 'unknown switch' end

    local branches = (meta and meta.branches) or live.branches or 2
    if branches < 2 then return false, 'piece is not a switch' end

    local target = tonumber(branch)
    if not target then
        local cur = GetSwitch(pieceId) or 1
        target = (cur % branches) + 1
    end
    if target < 1 or target > branches then
        return false, 'branch out of range'
    end

    local ok = SetSwitch(pieceId, target)
    if not ok then return false, 'failed to throw switch' end

    if rec then
        rec.branch = target
        RailsSetPointText('d8rails:sw:' .. tostring(pieceId),
            ('Press {key} to throw switch (%s)'):format(switchBranchLabel(rec.prefab, target)))
    end
    if rec and rec.world then RailsMarkDirty('worldline') elseif rec then RailsSaveTouch('tracks', rec) end
    return true, target
end

-- The free end nearest to a point given at track base height (joint height - RailTop), within radius, or nil.
local function nearestFreeEnd(pos, radius)
    local probe = vector3(pos.x, pos.y + D8Rails.RailTop, pos.z)
    local ends = GetFreeTrackEnds(probe, radius)
    if type(ends) ~= 'table' then return nil, probe end
    local best, bestD = nil, nil
    for _, e in ipairs(ends) do
        local d = RailsDist3(e.position, probe)
        if not bestD or d < bestD then best, bestD = e, d end
    end
    return best, probe
end

-- Origin and heading of a piece attached at a free end (Day8Core GetFreeTrackEnds shape) by one of its connectors
-- (default Conn_A), as AttachTrack places it. Returns pos, yaw, connector name (nil when the piece has no such one).
local function attachedPose(e, prefab, connector)
    local ce = { x = e.position.x, y = e.position.y - D8Rails.RailTop, z = e.position.z, yaw = e.yaw }
    if prefab and D8Rails.Connectors[prefab] then
        local want = connector or D8Rails.Connectors[prefab][1].name
        for _, c in ipairs(D8Rails.Connectors[prefab]) do
            if c.name == want then
                for _, o in ipairs(D8Rails.AttachOptions(prefab, ce)) do
                    if o.connector == want then return vector3(o.x, o.y, o.z), o.yaw, want end
                end
                -- a duplicate shape of an earlier connector: same pose math, computed directly
                local yaw = math.floor(((e.yaw or 0) - c.yaw) * 1000 + 0.5) / 1000
                local wx, wz = D8Rails.RotateXZ(0, 0, c.x, c.z, yaw)
                return vector3(ce.x - wx, ce.y + D8Rails.RailTop - c.y, ce.z - wz), yaw % 360, want
            end
        end
        return nil
    end
    local x, y, z, yaw = D8Rails.AttachPose(ce)
    return vector3(x, y, z), yaw
end

-- A piece of this kind that already lies with its rail ends on the same spots (the same piece laid again, either way
-- round): its id, or nil.
function RailsFindTrackPiece(prefab, pos, yaw)
    local want = { prefab = prefab, pos = pos, yaw = yaw }
    local tol = D8Rails.Reuse.TrackTolerance
    local _, mid = D8Rails.Reuse.TrackEnds(prefab, pos, yaw) -- ends on the same spots: the same middle
    if not mid then return nil end
    for _, rec in ipairs(RailsTracksNear(mid.x, mid.z, tol)) do
        if rec.prefab == prefab and RailsDist3(rec.mid, mid) <= tol and D8Rails.Reuse.SameTrack(rec, want) then
            return rec.id
        end
    end
    return nil
end

-- Two joint positions as the exports and GetTrackPiece give them (joint height, or the end as the client sends it,
-- RailTop lower) mean the same joint.
local function sameJoint(a, b)
    local dx, dz = (a.x or 0) - (b.x or 0), (a.z or 0) - (b.z or 0)
    return math.sqrt(dx * dx + dz * dz) <= 0.35 and math.abs((a.y or 0) - (b.y or 0)) <= 0.75
end

-- A railway laid again over the one that is there asks to continue an end that is no longer free. The piece of this
-- kind already joined there by the connector the new piece would use (Conn_A unless another is named) is that piece.
-- When two pieces fit (nose to nose), the one with the asked heading; otherwise none.
local function joinedPieceAt(prefab, pos, connector, yaw)
    local conns = D8Rails.Connectors[prefab]
    local want = connector or (conns and conns[1] and conns[1].name) or 'Conn_A'
    local reach = D8Rails.Reuse.MaxPieceReach + 1.0
    local found = {}
    for _, rec in ipairs(RailsTracksNear(pos.x, pos.z, reach + D8Rails.Reuse.MaxPieceReach)) do
        local id = rec.id
        if rec.prefab == prefab and rec.pos and RailsDist3(rec.pos, pos) <= reach then
            local live = GetTrackPiece(id)
            for _, c in ipairs(live and live.connectors or {}) do
                if c.name == want and c.free ~= true and c.position and sameJoint(c.position, pos) then
                    found[#found + 1] = { id = id, yaw = (live.yaw or rec.yaw or 0) }
                    break
                end
            end
        end
    end
    if #found == 1 then return found[1].id end
    if #found > 1 and yaw then
        local pick = nil
        for _, f in ipairs(found) do
            local d = (f.yaw - yaw) % 360
            if d < 0.5 or d > 359.5 then
                if pick then return nil end
                pick = f.id
            end
        end
        return pick
    end
    return nil
end

-- Places a piece, or finds the same piece already lying there (laid again after a restart, a showcase railway over
-- the one a crash left behind) and returns that one: pieceId, nil, true. options: attach, connector, snap, grid,
-- snapRadius, checkGround, owner, persist = false (kept out of the save: gone after a restart).
function RailsPlaceTrackInternal(prefab, pos, yaw, options)
    options = options or {}
    local meta = D8Rails.TrackByPrefab[prefab]
    if not meta then return nil, 'unknown track piece' end

    local vpos = vector3(pos.x or pos[1] or 0, pos.y or pos[2] or 0, pos.z or pos[3] or 0)
    local checkPos = vpos
    local checkYaw = yaw or 0
    local snap = options.grid ~= true and options.snap ~= false

    -- If attaching to an existing free end, inspect the nearest free end first so ground validation
    -- checks the exact snapped coordinates.
    local useAttach = options.attach == true
    local attachProbe = vpos
    if useAttach then
        local best, probe = nearestFreeEnd(vpos, options.snapRadius or Config.SnapRadius or 2.5)
        if not (best and best.position and sameJoint(best.position, vpos)) then
            -- the end asked for is taken: by this very piece when the railway is laid again
            local again = joinedPieceAt(prefab, vpos, options.connector, yaw)
            if again then return again, nil, true end
        end
        if best then
            checkPos, checkYaw = attachedPose(best, prefab, options.connector)
            attachProbe = probe
        else
            useAttach = false
        end
    end

    if checkPos then
        local px, py, pz, pyaw = checkPos.x, checkPos.y, checkPos.z, checkYaw
        if not useAttach then px, py, pz, pyaw = D8Rails.Reuse.PlacedPose(checkPos, checkYaw, snap) end
        local same = px and RailsFindTrackPiece(prefab, { x = px, y = py, z = pz }, pyaw)
        if same then return same, nil, true end
    end

    if options.checkGround ~= false then
        local okGround, groundErr = RailsCheckLevelGround(prefab, checkPos, checkYaw, useAttach and options.raised == true)
        if not okGround then return nil, groundErr end
    end

    local pieceId, err
    if useAttach then
        pieceId, err = AttachTrack(prefab, attachProbe, { radius = options.snapRadius or Config.SnapRadius or 2.5, connector = options.connector })
    else
        -- options.grid: x/z are already on block centres (players); otherwise Day8Core rounds to whole numbers.
        pieceId, err = PlaceTrack(prefab, vpos, checkYaw, { snap = snap })
    end
    if not pieceId then
        return nil, err or 'cannot place track here'
    end

    local live = GetTrackPiece(pieceId)
    RailsAddTrack({
        id = pieceId,
        prefab = prefab,
        pos = RailsVecTable(live and live.position or vpos),
        yaw = (live and live.yaw) or checkYaw,
        branch = 1,
        owner = options.owner,
    }, options.persist)
    RailsRegisterTrackInteraction(pieceId)
    return pieceId
end

-- Registers a Fit_ piece (shared/closegap.lua) with Day8Core the first time it is needed. True for every other piece.
local fitRegistered = {}
function RailsEnsureFitPiece(prefab)
    if type(prefab) ~= 'string' or prefab:sub(1, 4) ~= 'Fit_' or fitRegistered[prefab] then return true end
    local meta = D8Rails.Gap.Piece(prefab)
    if not meta then return false end
    local conns = {}
    for _, c in ipairs(D8Rails.Connectors[prefab]) do conns[c.name] = { x = c.x, y = c.y, z = c.z, yaw = c.yaw } end
    RegisterTrackPiece(prefab, { kind = 'straight', model = D8Rails.Bundles.Track .. '?' .. meta.model, connectors = conns })
    fitRegistered[prefab] = true
    return true
end

local function clientEnd(e)
    return { x = e.position.x, y = e.position.y - D8Rails.RailTop, z = e.position.z, yaw = e.yaw or 0 }
end

-- What closes the gap at the free end nearest to pos: plan, end, facing end; or nil and why.
function RailsGapAt(pos)
    local first = nearestFreeEnd(pos, 1.0)
    if not first then return nil, 'that track end is no longer free' end
    local ends = {}
    for _, e in ipairs(GetFreeTrackEnds(first.position, D8Rails.Gap.MaxLength + 1.0) or {}) do ends[#ends + 1] = clientEnd(e) end
    local e = clientEnd(first)
    local plan, other = D8Rails.Gap.Find(e, ends)
    if not plan then return nil, other or 'no open track end across from this one' end
    return plan, e, other
end

-- Lays the pieces of a plan from both ends. Nothing stays when they do not join. Returns the ids, or nil and why.
local function closeGapOnce(plan, a, b, heldPrefab, owner, options)
    local ids = {}
    local function undo(why)
        for i = #ids, 1, -1 do RemoveTrack(ids[i]) end
        return nil, why
    end
    local last = {}
    for _, half in ipairs({ { list = plan.a, e = a }, { list = plan.b, e = b } }) do
        local x, y, z = half.e.x, half.e.y + D8Rails.RailTop, half.e.z
        for _, name in ipairs(half.list) do
            if not RailsEnsureFitPiece(name) then return undo('unknown track piece') end
            local id, err = AttachTrack(name, vector3(x, y, z), { radius = 0.1, connector = 'Conn_A' })
            if not id then return undo(err) end
            ids[#ids + 1] = id
            last[#last + 1] = id
            local live = GetTrackPiece(id)
            for _, c in ipairs(live and live.connectors or {}) do
                if c.name == 'Conn_B' then x, y, z = c.position.x, c.position.y, c.position.z end
            end
        end
    end
    for _, id in ipairs(ids) do
        for _, c in ipairs((GetTrackPiece(id) or {}).connectors or {}) do
            if c.free then return undo('the ends did not join') end
        end
    end
    local key = ('%d-%d'):format(ids[1], math.floor(plan.length * 1000) + math.floor(a.x * 10) + math.floor(a.z * 10) * 7)
    for i, id in ipairs(ids) do
        local live = GetTrackPiece(id)
        RailsAddTrack({
            id = id, prefab = live.name or plan.poses[i].prefab, pos = RailsVecTable(live.position), yaw = live.yaw, branch = 1,
            owner = owner, gap = heldPrefab and key or nil, gapPrefab = heldPrefab,
        }, options and options.persist)
    end
    return ids
end

-- heldPrefab: the piece whose item it cost, given back when any part of it is taken up (then all of it goes).
-- nil: laid by a script; every piece is taken up by itself. options.persist = false keeps it out of the save.
function RailsCloseGap(plan, a, b, heldPrefab, owner, options)
    local ids, why = closeGapOnce(plan, a, b, heldPrefab, owner, options)
    if ids then return ids end
    local again = D8Rails.Gap.Plan(a, b, 2)
    if not again then return nil, why end
    return closeGapOnce(again, a, b, heldPrefab, owner, options)
end

-- The export: closes the gap at the open end nearest to pos. options: persist, owner, checkGround.
-- Returns the piece ids, or nil and why.
function RailsCloseGapAt(pos, options)
    options = type(options) == 'table' and options or {}
    local x, y, z = D8Rails.Reuse.XYZ(pos)
    if not x then return nil, 'give a position' end
    local plan, a, b = RailsGapAt({ x = x, y = y, z = z })
    if not plan then return nil, a end
    if options.checkGround ~= false then
        for _, o in ipairs(plan.poses) do
            D8Rails.Gap.Piece(o.prefab)
            local ok, why = RailsCheckLevelGround(o.prefab, o, o.yaw, true)
            if not ok then return nil, why end
        end
    end
    return RailsCloseGap(plan, a, b, nil, options.owner, options)
end

-- The other pieces that close the same gap go with one of them. The item comes back once, with the last of them.
local function removeGap(rec)
    for id, other in pairs(RailsState.tracks) do
        if other.gap == rec.gap then
            if not RemoveTrack(id) then return nil end -- a train stands on it: it stays, and gives the item back later
            RailsDropTrack(id)
        end
    end
    return rec.gapPrefab
end

function RailsRemoveTrackInternal(pieceId)
    if RailsIsWorldTrack and RailsIsWorldTrack(pieceId) then return false, 'this line belongs to the world' end
    local rec = RailsState.tracks[pieceId]
    local ok, err = RemoveTrack(pieceId)
    if not ok then
        return false, err or 'cannot remove track piece'
    end
    RailsRemovePoint('d8rails:sw:' .. tostring(pieceId))
    local prefab = rec and rec.prefab or nil
    RailsDropTrack(pieceId)
    if rec and rec.gap then prefab = removeGap(rec) end
    return true, prefab
end

-- =============================================================================
-- On-foot switch interaction & rail infrastructure blocks
-- =============================================================================
AddEventHandler('interactionPressed', function(player, id)
    if type(id) ~= 'string' then return end
    local swId = string.match(id, '^d8rails:sw:(%d+)$')
    if not swId then return end
    local pieceId = tonumber(swId)
    local ok, branchOrErr = RailsSetSwitchInternal(pieceId, nil)
    if ok then
        local rec = RailsState.switches[pieceId]
        Notify(player.source, 'Switch set to ' .. switchBranchLabel(rec and rec.prefab, branchOrErr))
    else
        Notify(player.source, tostring(branchOrErr))
    end
end)

AddEventHandler('blockActivated', function(player, block)
    if not block or not block.name then return end
    local source = player.source

    if block.name == 'd8railSwitchControlBox' then
        local bpos = vector3(block.x, block.y, block.z)
        local bestId, bestD = nil, 20.0
        for id, rec in pairs(RailsState.switches) do
            local d = RailsDist3(rec.pos, bpos)
            if d < bestD then bestId, bestD = id, d end
        end
        if not bestId then
            Notify(source, 'No railway switch within 20 m.')
            return true
        end
        if not RailsRemoteWorks(RailsSwitchPowered(bestId), bpos) then
            RailsNoPower(source)
            return true
        end
        local ok, branchOrErr = RailsSetSwitchInternal(bestId, nil)
        if ok then
            local rec = RailsState.switches[bestId]
            Notify(source, 'Switch #' .. bestId .. ' set to ' .. switchBranchLabel(rec and rec.prefab, branchOrErr))
        else
            Notify(source, tostring(branchOrErr))
        end
        return true
    end

    if block.name == 'd8railStationPost' then
        local key = ('%d,%d,%d'):format(block.x, block.y, block.z)
        local existing = RailsState.stationBlocks[key]
        if existing and existing.markerId then
            RemoveTrackMarker(existing.markerId)
            RailsState.stationBlocks[key] = nil
            Notify(source, 'Removed station marker "' .. existing.name .. '".')
            return true
        end
        local tp = FindTrack(vector3(block.x, block.y, block.z), 8.0)
        if not tp then
            Notify(source, 'No railway track within 8 m of this station post.')
            return true
        end
        local name = ('Station (%d, %d)'):format(block.x, block.z)
        local mid, err = AddTrackMarker('station', tp, { name = name, radius = 6.0 })
        if not mid then
            Notify(source, 'Station marker failed: ' .. tostring(err))
            return true
        end
        RailsState.stationBlocks[key] = { markerId = mid, name = name }
        Notify(source, 'Registered railway station "' .. name .. '".')
        return true
    end
end)

-- =============================================================================
-- Net events for player track building, removal and switch throwing
-- =============================================================================
-- Closes the gap at the end the player aims at, for one straight piece.
local function placeGap(source, p, meta, pos)
    local function refuse(why)
        Notify(source, 'Cannot close the gap: ' .. tostring(why) .. '.', { type = 'error', seconds = 6 })
    end
    if not D8Rails.Gap.Fits(meta.prefab) then return refuse('hold a straight or diagonal piece') end
    if RailsDist3(p.position, pos) > (Config.BuildRange or 14.0) then return refuse('too far away') end
    local plan, a = RailsGapAt(pos)
    if not plan then return refuse(a) end
    for _, o in ipairs(plan.poses) do
        D8Rails.Gap.Piece(o.prefab)
        local ok, why = RailsCheckLevelGround(o.prefab, o, o.yaw, Config.AllowRaisedTrack ~= false)
        if not ok then return refuse(why) end
    end
    TakeItem(source, meta.item, 1, function(taken, reason)
        if not taken then
            Notify(source, 'You need a ' .. meta.label .. ' in your inventory' .. (reason and (' (' .. tostring(reason) .. ')') or '') .. '.', { type = 'error' })
            return
        end
        -- the ends may have changed while the item was taken
        local now, from, to = RailsGapAt(pos)
        local ids, err = nil, from
        if now then ids, err = RailsCloseGap(now, from, to, meta.prefab, GetPlayerSteamId(source)) end
        if not ids then
            GiveItem(source, meta.item, 1)
            return refuse(err)
        end
        for _, id in ipairs(ids) do
            local rec = RailsState.tracks[id]
            TriggerEvent('d8-rails:trackPlaced', source, id, rec.prefab, rec.pos, rec.yaw)
        end
        Notify(source, ('Gap closed: %.2f m, %d cm to the side.'):format(now.length, math.floor(math.abs(now.side) * 100 + 0.5)), { type = 'success', seconds = 3 })
    end)
end

RegisterNetEvent('d8-rails:placeTrack', {
    rate = 4,
    burst = 8,
    maxBytes = 512,
    args = { 'string', 'number', 'number', 'number', 'number', 'boolean?', 'string?' },
}, function(prefab, x, y, z, yaw, attach, connector)
    local source = source
    if not Config.EnableBuilding then
        Notify(source, 'Track building is disabled on this server.')
        return
    end
    local meta = D8Rails.TrackByPrefab[prefab]
    if not meta then
        Notify(source, 'Unknown track piece.')
        return
    end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    if attach and connector == D8Rails.Gap.Connector then
        placeGap(source, p, meta, vector3(x, y, z))
        return
    end
    -- Continuing a free end: the exact end the preview snapped to. Otherwise the normal block grid:
    -- the middle of the block, standing on top of the block below.
    local targetPos
    if attach then
        targetPos = vector3(x, y, z)
    else
        local gx, gz = D8Rails.BlockCentre(x, z)
        targetPos = vector3(gx, math.floor(y + 0.05), gz)
    end
    if RailsDist3(p.position, targetPos) > (Config.BuildRange or 14.0) then
        Notify(source, 'Too far away to place track: aim at ground within ' .. math.floor(Config.BuildRange or 14.0) .. ' m.', { type = 'error' })
        return
    end

    -- Pre-validate ground before taking the item so failed builds do not touch inventory.
    local snappedYaw = D8Rails.SnapYaw45(yaw)
    local checkPos = targetPos
    local checkYaw = snappedYaw
    if attach then
        -- the client sends the end itself; 1 m covers rounding, and keeps the two ends of a switch apart
        local best = nearestFreeEnd(targetPos, 1.0)
        if not best then
            Notify(source, 'That track end is no longer free. Aim at the end of the track again.', { type = 'error' })
            return
        end
        checkPos, checkYaw, connector = attachedPose(best, prefab, connector)
        if not checkPos then
            Notify(source, meta.label .. ' cannot be turned that way.', { type = 'error' })
            return
        end
    end
    local raised = attach == true and Config.AllowRaisedTrack ~= false
    local okGround, groundErr = RailsCheckLevelGround(prefab, checkPos, checkYaw, raised)
    if not okGround then
        Notify(source, 'Cannot place ' .. meta.label .. ': ' .. tostring(groundErr), { type = 'error', seconds = 6 })
        return
    end

    TakeItem(source, meta.item, 1, function(taken, reason)
        if not taken then
            Notify(source, 'You need a ' .. meta.label .. ' in your inventory' .. (reason and (' (' .. tostring(reason) .. ')') or '') .. '.', { type = 'error' })
            return
        end
        local pieceId, err, reused = RailsPlaceTrackInternal(prefab, targetPos, snappedYaw, {
            attach = attach == true,
            snapRadius = attach and 1.0 or nil,
            connector = attach and connector or nil,
            grid = true,
            checkGround = true,
            raised = raised,
            owner = GetPlayerSteamId(source),
        })
        if not pieceId then
            GiveItem(source, meta.item, 1)
            Notify(source, 'Cannot place ' .. meta.label .. ': ' .. tostring(err), { type = 'error', seconds = 6 })
            return
        end
        if reused then
            GiveItem(source, meta.item, 1)
            Notify(source, 'This ' .. meta.label .. ' is already there (#' .. pieceId .. ').', { type = 'error' })
            return
        end
        local rec = RailsState.tracks[pieceId]
        TriggerEvent('d8-rails:trackPlaced', source, pieceId, prefab, rec.pos, rec.yaw)
        Notify(source, 'Placed ' .. meta.label .. ' (#' .. pieceId .. ').', { type = 'success', seconds = 2 })
    end)
end)

RegisterNetEvent('d8-rails:removeTrack', {
    rate = 4,
    burst = 8,
    maxBytes = 128,
    args = { 'integer' },
}, function(pieceId)
    local source = source
    if not Config.EnableBuilding then
        Notify(source, 'Track removal is disabled on this server.')
        return
    end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local live = GetTrackPiece(pieceId)
    if not live then
        Notify(source, 'Track piece not found.')
        return
    end
    if RailsDist3(p.position, live.position) > (Config.BuildRange or 14.0) then
        Notify(source, 'Move closer to remove this track piece.')
        return
    end
    local ok, prefabOrErr = RailsRemoveTrackInternal(pieceId)
    if not ok then
        Notify(source, 'Cannot remove track: ' .. tostring(prefabOrErr))
        return
    end
    local meta = prefabOrErr and D8Rails.TrackByPrefab[prefabOrErr]
    if Config.RefundOnRemove and meta and meta.item then
        GiveItem(source, meta.item, 1)
    end
    TriggerEvent('d8-rails:trackRemoved', source, pieceId, prefabOrErr)
    Notify(source, 'Removed ' .. (meta and meta.label or 'track piece') .. '.')
end)

RegisterNetEvent('d8-rails:removeNearestTrack', {
    rate = 4,
    burst = 6,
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
    local tp = FindTrack(probe, 5.0)
    if not tp or not tp.piece then
        Notify(source, 'No track piece found nearby.')
        return
    end
    local ok, prefabOrErr = RailsRemoveTrackInternal(tp.piece)
    if not ok then
        Notify(source, 'Cannot remove track: ' .. tostring(prefabOrErr))
        return
    end
    local meta = prefabOrErr and D8Rails.TrackByPrefab[prefabOrErr]
    if Config.RefundOnRemove and meta and meta.item then
        GiveItem(source, meta.item, 1)
    end
    TriggerEvent('d8-rails:trackRemoved', source, tp.piece, prefabOrErr)
    Notify(source, 'Removed ' .. (meta and meta.label or 'track piece') .. '.')
end)

RegisterNetEvent('d8-rails:toggleSwitch', {
    rate = 5,
    burst = 8,
    maxBytes = 128,
    args = { 'integer?' },
}, function(pieceId)
    local source = source
    local p = GetPlayer(source)
    if not p or not p.position then return end

    local targetId = pieceId
    if not targetId then
        -- Find nearest switch to player or to player's locomotive front.
        local refPos = p.position
        local maxRange = 8.0
        local trainId = RailsState.driverToTrain[source]
        if trainId then
            local t = GetTrain(trainId)
            if t and t.front then
                refPos = t.front
                maxRange = Config.BarrierRange or 25.0
            end
        end
        local bestD = maxRange
        for id, rec in pairs(RailsState.switches) do
            local d = RailsDist3(rec.pos, refPos)
            if d < bestD then targetId, bestD = id, d end
        end
    end

    if not targetId then
        Notify(source, 'No switch in range.')
        return
    end

    local rec = RailsState.switches[targetId]
    if rec and rec.pos and RailsDist3(rec.pos, p.position) > 8.0 and not RailsRemoteWorks(RailsSwitchPowered(targetId)) then
        RailsNoPower(source)
        return
    end
    local ok, branchOrErr = RailsSetSwitchInternal(targetId, nil)
    if ok then
        local rec = RailsState.switches[targetId]
        Notify(source, 'Switch set to ' .. switchBranchLabel(rec and rec.prefab, branchOrErr))
    else
        Notify(source, tostring(branchOrErr))
    end
end)

RegisterNetEvent('d8-rails:querySnapEnds', {
    rate = 10,
    burst = 15,
    maxBytes = 128,
    args = { 'number', 'number', 'number' },
}, function(x, y, z)
    local source = source
    -- Free ends around the player within reach, nearest first (the client picks the one aimed at).
    local centre = vector3(x, y, z)
    local p = GetPlayer(source)
    if p and p.position and RailsDist3(p.position, centre) > 4.0 then centre = p.position end
    local ends = GetFreeTrackEnds(centre, math.min((Config.BuildRange or 14.0) + 2.0, 24.0))
    local out = {}
    if type(ends) == 'table' then
        table.sort(ends, function(a, b) return RailsDist3(a.position, centre) < RailsDist3(b.position, centre) end)
        for i = 1, math.min(#ends, 16) do
            local e = ends[i]
            out[i] = {
                x = e.position.x,
                y = e.position.y - D8Rails.RailTop,
                z = e.position.z,
                yaw = e.yaw or 0,
            }
        end
    end
    TriggerClientEvent('d8-rails:snapEnds', source, out)
end)

-- Admin command to throw any switch by id.
RegisterCommand('railswitch', function(source, args)
    local id = tonumber(args[1])
    local branch = tonumber(args[2])
    if not id then
        SendChatMessage(source, 'Usage: /railswitch <pieceId> [branch]')
        return
    end
    local ok, res = RailsSetSwitchInternal(id, branch)
    if ok then
        local rec = RailsState.switches[id]
        SendChatMessage(source, ('Switch %d set to %s (branch %d).'):format(id, switchBranchLabel(rec and rec.prefab, res), res))
    else
        SendChatMessage(source, 'railswitch: ' .. tostring(res))
    end
end, true)
