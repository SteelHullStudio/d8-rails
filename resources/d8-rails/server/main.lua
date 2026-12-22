-- d8-rails server core: loads data/pieces.json, registers track pieces and rail cars,
-- manages KVP persistence, and exposes exports for frameworks such as orp-railways.

local RES_NAME = GetCurrentResourceName()

RailsState = {
    piecesJson = nil,
    registeredTracks = {}, -- prefab -> definition
    registeredCars = {},   -- carType -> definition

    -- Persistent world records (keyed by runtime id or persistent uuid)
    tracks = {},           -- pieceId -> { id, prefab, pos = {x,y,z}, yaw, branch, owner }
    barriers = {},         -- barrierId -> { id, markerId, objectHandle, pos = {x,y,z}, yaw, kind, name, closed, owner }
    barrierByMarker = {},  -- markerId -> barrierId
    trains = {},           -- trainId -> { id, consist, fuel, maxFuel, lights, driver, persist, owner, meta }
    driverToTrain = {},    -- source -> trainId
    cartStorage = {},      -- storageId -> { items = { { name, count, quality }, ... } }
    carStorageMap = {},    -- trainId -> { [carIndex] = storageId }
    wrecks = {},           -- wreckId -> { id, model, pos = {x,y,z}, yaw, handle, repairedAt }
    stationBlocks = {},    -- "x,y,z" -> { markerId, name }

    nextBarrierId = 1,
    nextStorageId = 1,
    dirty = {},            -- key -> true (debounced KVP save)
    ready = false,
}

-- =============================================================================
-- Logging & utility helpers
-- =============================================================================
function RailsLog(msg)
    print('[d8-rails] ' .. tostring(msg))
end

function RailsMarkDirty(bucket)
    if not Config.EnablePersistence then return end
    RailsState.dirty[bucket] = true
end

function RailsDist3(a, b)
    local ax = a.x or a[1] or 0
    local ay = a.y or a[2] or 0
    local az = a.z or a[3] or 0
    local bx = b.x or b[1] or 0
    local by = b.y or b[2] or 0
    local bz = b.z or b[3] or 0
    local dx, dy, dz = ax - bx, ay - by, az - bz
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function RailsVecTable(v)
    return { x = v.x or v[1] or 0, y = v.y or v[2] or 0, z = v.z or v[3] or 0 }
end

-- =============================================================================
-- Load data/pieces.json and register track pieces + rail cars
-- =============================================================================
local function loadPiecesJson()
    local raw = LoadResourceFile(RES_NAME, 'data/pieces.json')
    if not raw or raw == '' then
        RailsLog('Warning: data/pieces.json not found; falling back to built-in track shapes.')
        return nil
    end
    local ok, decoded = pcall(json.decode, raw)
    if not ok or type(decoded) ~= 'table' then
        RailsLog('Warning: failed to decode data/pieces.json; falling back to built-in track shapes.')
        return nil
    end
    return decoded
end

local function registerAllTrackPieces(pieces)
    for _, meta in ipairs(D8Rails.TrackPieces) do
        local p = pieces and pieces[meta.prefab]
        local def = {
            kind = (p and p.kind) or meta.kind,
            model = D8Rails.Bundles.Track .. '?' .. meta.prefab,
        }

        if p and type(p.connectors) == 'table' then
            local conns = {}
            local count = 0
            for cname, c in pairs(p.connectors) do
                if type(c) == 'table' and type(c.pos) == 'table' then
                    conns[cname] = {
                        x = c.pos[1],
                        y = c.pos[2],
                        z = c.pos[3],
                        yaw = c.yaw or 0,
                    }
                    count = count + 1
                end
            end

            -- RailNetwork requires at least 2 connectors per track piece.
            -- Track_BufferStop defines only Conn_A plus stop_at (1.25 m) in pieces.json.
            if count < 2 then
                local stopZ = (p.stop_at or meta.stopAt or meta.length or 1.25)
                conns.Conn_B = { x = 0.0, y = 0.2, z = stopZ, yaw = 0.0 }
                count = count + 1
            end

            def.connectors = conns
            if def.kind == 'crossing' then
                def.crossing = true
            end
        else
            def.length = meta.length
            def.radius = meta.radius
            def.angle = meta.angle
            def.dir = meta.dir
            def.rise = meta.rise
        end

        RegisterTrackPiece(meta.prefab, def)
        RailsState.registeredTracks[meta.prefab] = {
            prefab = meta.prefab,
            item = meta.item,
            label = meta.label,
            kind = def.kind,
            model = def.model,
            branches = meta.branches or 1,
            length = (p and p.length) or meta.length,
        }
    end
    RailsLog(('Registered %d track pieces from data/pieces.json.'):format(#D8Rails.TrackPieces))
end

local function registerAllRailCars(pieces)
    local locoJson = pieces and pieces.Loco_Shunter
    local locoCfg = Config.Locomotive or {}
    local locoDef = {
        model = D8Rails.Bundles.Rolling .. '?Loco_Shunter',
        length = (locoJson and locoJson.length) or D8Rails.Cars.shunter.length,
        bogie = (locoJson and locoJson.bogie) or D8Rails.Cars.shunter.bogie,
        wheelRadius = (locoJson and locoJson.wheelRadius) or D8Rails.Cars.shunter.wheelRadius,
        mass = locoCfg.Mass or 32000,
        traction = locoCfg.Traction or 90000,
        power = locoCfg.Power or 250000,
        brake = locoCfg.Brake or 120000,
        maxSpeedKmh = locoCfg.MaxSpeedKmh or 40,
        loco = true,
    }
    RegisterRailCar('shunter', locoDef)
    RailsState.registeredCars.shunter = locoDef

    local cartJson = pieces and pieces.Cart_Mine
    local cartCfg = Config.MineCart or {}
    local cartDef = {
        model = D8Rails.Bundles.Rolling .. '?Cart_Mine',
        length = (cartJson and cartJson.length) or D8Rails.Cars.minecart.length,
        bogie = (cartJson and cartJson.bogie) or D8Rails.Cars.minecart.bogie,
        wheelRadius = (cartJson and cartJson.wheelRadius) or D8Rails.Cars.minecart.wheelRadius,
        mass = cartCfg.Mass or 3000,
        traction = 0,
        power = 0,
        brake = cartCfg.Brake or 15000,
        maxSpeedKmh = cartCfg.MaxSpeedKmh or 40,
        loco = false,
    }
    RegisterRailCar('minecart', cartDef)
    RailsState.registeredCars.minecart = cartDef

    RailsLog(('Registered rail cars: shunter (L=%.2f, B=%.2f, W=%.2f) and minecart (L=%.2f, B=%.2f, W=%.2f).'):format(
        locoDef.length, locoDef.bogie, locoDef.wheelRadius,
        cartDef.length, cartDef.bogie, cartDef.wheelRadius
    ))
end

local function applyPhysicsSettings()
    local ph = Config.Physics or {}
    SetRailSettings({
        derail = ph.Derail ~= false,
        derailAccel = ph.DerailAccel or 25.0,
        coupleGap = ph.CoupleGap or 1.5,
        crashSpeedKmh = ph.CrashSpeedKmh or 10.8,
        rollingResistance = ph.RollingResistance or 0.002,
        barrierSeconds = ph.BarrierSeconds or 3.0,
    })
end

-- =============================================================================
-- KVP Persistence (tracks, switches, barriers, trains, fuel, cart storage, wrecks)
-- =============================================================================
local function saveTracks()
    local list = {}
    for id, rec in pairs(RailsState.tracks) do
        local live = GetTrackPiece(id)
        -- persist = false: laid by another resource for a while (PlaceManagedTrack), not brought back after a restart
        if live and rec.persist ~= false then
            list[#list + 1] = {
                prefab = rec.prefab,
                pos = RailsVecTable(live.position),
                yaw = live.yaw or rec.yaw or 0,
                branch = GetSwitch(id) or rec.branch or 1,
                owner = rec.owner,
                gap = rec.gap,
                gapPrefab = rec.gapPrefab,
            }
        end
    end
    SetResourceKvp('d8rails:tracks', list)
end

local function saveBarriers()
    local list = {}
    for _, b in pairs(RailsState.barriers) do
        if b.persist ~= false then
            local m = b.markerId and GetTrackMarker(b.markerId)
            list[#list + 1] = {
                pos = b.pos,
                yaw = b.yaw or 0,
                kind = b.kind or 'gate',
                name = b.name or 'Crossing',
                closed = m and (m.state == 'closed' or m.state == 'closing') or (b.closed == true),
                owner = b.owner,
            }
        end
    end
    SetResourceKvp('d8rails:barriers', list)
end

local function saveTrains()
    local list = {}
    for id, st in pairs(RailsState.trains) do
        for _, part in ipairs(RailsSavedParts(id, st)) do list[#list + 1] = part end
    end
    SetResourceKvp('d8rails:trains', list)
end

local function saveWrecks()
    local repaired = {}
    for id, w in pairs(RailsState.wrecks) do
        if w.repairedAt then
            repaired[id] = w.repairedAt
        end
    end
    SetResourceKvp('d8rails:wrecks', repaired)
end

-- Each part by itself: one that cannot be saved (Day8Core refuses a value over 64 KB) is reported and does not keep the
-- others from being saved, now and later.
local reported = {}
function RailsSaveAll(force)
    if not Config.EnablePersistence then return end
    for _, part in ipairs({ { 'tracks', saveTracks }, { 'barriers', saveBarriers }, { 'trains', saveTrains }, { 'storage', RailsSaveStorage }, { 'people', RailsSavePeople }, { 'wrecks', saveWrecks } }) do
        local name, save = part[1], part[2]
        if save and (force or RailsState.dirty[name]) then
            RailsState.dirty[name] = nil
            local ok, why = pcall(save)
            if not ok and not reported[name] then
                reported[name] = true
                RailsLog(('WARNING: the %s could not be saved: %s. The last save stays.'):format(name, tostring(why)))
            end
        end
    end
end

-- A saved train whose carts hold items is never taken for a double: nobody loses what is in a cart.
local function holdsItems(t)
    for _, sid in pairs(type(t.storageIds) == 'table' and t.storageIds or {}) do
        local store = sid and RailsState.cartStorage[sid]
        if type(store) == 'table' and type(store.items) == 'table' and next(store.items) ~= nil then return true end
    end
    return false
end

-- The start builds the railway from the save. Day8Core keeps none of it over a restart, so after a crash this is the
-- only copy; what the save holds twice (a railway laid again over the one a crash left behind) or what is already
-- there (laid through the exports before this ran) is used once, and the save is written again without the doubles.
local function restorePersistence()
    if not Config.EnablePersistence then return end
    local Reuse = D8Rails.Reuse

    -- 1. Cart storage
    if RailsLoadStorage then RailsLoadStorage() end
    if RailsLoadPeople then RailsLoadPeople() end

    -- 2. Track pieces & switches
    local savedTracks = GetResourceKvp('d8rails:tracks')
    local trackCount, doubleTracks = 0, 0
    if type(savedTracks) == 'table' then
        -- every piece by the middle of its rail ends: the same piece laid either way round has the same middle
        local placed = Reuse.NewIndex()
        for _, rec in pairs(RailsState.tracks) do
            local _, mid = Reuse.TrackEnds(rec.prefab, rec.pos, rec.yaw)
            if mid then placed:Add(mid, rec) end
        end
        for _, rec in ipairs(savedTracks) do
            -- a piece made to fit a gap is made again from its name
            if rec.prefab and rec.pos and RailsEnsureFitPiece(rec.prefab) then
                local want = { prefab = rec.prefab, pos = rec.pos, yaw = rec.yaw or 0 }
                local _, mid = Reuse.TrackEnds(want.prefab, want.pos, want.yaw)
                local twin = mid and placed:Find(mid, Reuse.TrackTolerance, function(other) return Reuse.SameTrack(other, want) end)
                if twin then
                    -- a piece another resource laid for a while (persist = false) now stands for the saved one too
                    if twin.persist == false then twin.persist = nil end
                    doubleTracks = doubleTracks + 1
                else
                    local id = PlaceTrack(rec.prefab, vector3(rec.pos.x, rec.pos.y, rec.pos.z), rec.yaw or 0, { snap = false })
                    if id then
                        if rec.branch and rec.branch > 1 then
                            SetSwitch(id, rec.branch)
                        end
                        RailsState.tracks[id] = {
                            id = id,
                            prefab = rec.prefab,
                            pos = rec.pos,
                            yaw = rec.yaw or 0,
                            branch = rec.branch or 1,
                            owner = rec.owner,
                            gap = rec.gap,
                            gapPrefab = rec.gapPrefab,
                        }
                        if mid then placed:Add(mid, RailsState.tracks[id]) end
                        if RailsRegisterTrackInteraction then
                            RailsRegisterTrackInteraction(id)
                        end
                        trackCount = trackCount + 1
                    end
                end
            end
        end
    end
    if doubleTracks > 0 then
        RailsMarkDirty('tracks')
    end

    -- 3. Crossing barriers (RailsSpawnBarrier reuses the barrier already on that side of the crossing)
    local savedBarriers = GetResourceKvp('d8rails:barriers')
    local barrierCount = 0
    local dedupedBarriers = 0
    if type(savedBarriers) == 'table' and RailsSpawnBarrier then
        for _, b in ipairs(savedBarriers) do
            if b.pos then
                local bid, _, reusedExisting = RailsSpawnBarrier(b.pos, b.yaw or 0, {
                    kind = b.kind or 'gate',
                    name = b.name or 'Crossing',
                    closed = b.closed == true,
                    owner = b.owner,
                    skipSave = true,
                })
                if bid then
                    if reusedExisting then
                        local there = RailsState.barriers[bid]
                        if there and there.persist == false then there.persist = nil end
                        dedupedBarriers = dedupedBarriers + 1
                    else
                        barrierCount = barrierCount + 1
                    end
                end
            end
        end
    end
    if RailsCleanupOrphanBarriers then
        RailsCleanupOrphanBarriers()
    end
    if dedupedBarriers > 0 then
        RailsMarkDirty('barriers')
    end

    -- 4. Trains (restored after tracks exist; RailsSpawnTrainInternal reuses the same train standing on that spot)
    local savedTrains = GetResourceKvp('d8rails:trains')
    local trainCount, doubleTrains = 0, 0
    if type(savedTrains) == 'table' and RailsSpawnTrainInternal then
        for _, t in ipairs(savedTrains) do
            if type(t.consist) == 'table' and #t.consist > 0 and t.front then
                local tp = FindTrack(vector3(t.front.x, t.front.y, t.front.z), 4.0)
                if tp then
                    -- the way it faced: FindTrack gives the direction of the track, not of the train
                    if t.rear and tp.heading then
                        local h = math.rad(tp.heading)
                        local along = (t.front.x - t.rear.x) * math.sin(h) + (t.front.z - t.rear.z) * math.cos(h)
                        tp.dir = along < 0 and -1 or 1
                    end
                    local keep = holdsItems(t)
                    if keep and RailsFindTrain and RailsFindTrain(t.consist, tp) then
                        RailsLog(('A saved train (%s) stands on another one at %.1f %.1f %.1f; kept because its carts hold items.')
                            :format(Reuse.ConsistKey(t.consist), t.front.x or 0, t.front.y or 0, t.front.z or 0))
                    end
                    local tid, _, reused = RailsSpawnTrainInternal(t.consist, tp, {
                        fuel = t.fuel,
                        maxFuel = t.maxFuel,
                        lights = t.lights == true,
                        handbrake = t.handbrake == true,
                        owner = t.owner,
                        storageIds = t.storageIds,
                        carInfo = t.carInfo,
                        meta = t.meta,
                        persist = true,
                        skipSave = true,
                        reuse = not keep,
                    })
                    if tid then
                        if reused then
                            local there = RailsState.trains[tid]
                            if there and there.persist == false then there.persist = true end
                            doubleTrains = doubleTrains + 1
                        else
                            trainCount = trainCount + 1
                        end
                    end
                end
            end
        end
    end
    if doubleTrains > 0 then
        RailsMarkDirty('trains')
    end

    if trackCount > 0 or barrierCount > 0 or trainCount > 0 then
        RailsLog(('Restored %d track pieces, %d barriers and %d trains from persistence.'):format(trackCount, barrierCount, trainCount))
    end
    if doubleTracks > 0 or dedupedBarriers > 0 or doubleTrains > 0 then
        RailsLog(('The save held %d track pieces, %d crossing barriers and %d trains that were already there: each is used once and the save is written again without them.')
            :format(doubleTracks, dedupedBarriers, doubleTrains))
    end
end

-- =============================================================================
-- Startup & periodic save thread
-- =============================================================================
RailsState.piecesJson = loadPiecesJson()
registerAllTrackPieces(RailsState.piecesJson)
registerAllRailCars(RailsState.piecesJson)
applyPhysicsSettings()

CreateThread(function()
    -- Wait one tick so all server/*.lua modules have registered their internal helpers.
    Wait(50)
    restorePersistence()
    if RailsInitEconomy then RailsInitEconomy() end
    if RailsInitWrecks then RailsInitWrecks() end
    RailsState.ready = true
    RailsLog('Ready.')

    while true do
        Wait(5000)
        if RailsSettleStorage then RailsSettleStorage() end
        RailsSaveAll(false)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= RES_NAME then return end
    if RailsReturnLeaving then RailsReturnLeaving() end
    RailsSaveAll(true)
end)

-- =============================================================================
-- Exports for frameworks (e.g. orp-railways)
-- =============================================================================
exports('GetTrackDefinitions', function()
    return RailsState.registeredTracks
end)

exports('GetCarDefinitions', function()
    return RailsState.registeredCars
end)

exports('GetPiecesData', function()
    return RailsState.piecesJson
end)

exports('SpawnManagedTrain', function(consist, trackPos, options)
    if not RailsSpawnTrainInternal then return nil, 'train system not initialized' end
    -- it belongs to the resource that spawns it: players cannot take it up as an item (managed = false: they can)
    local o = {}
    for k, v in pairs(type(options) == 'table' and options or {}) do o[k] = v end
    o.managed = o.managed ~= false
    return RailsSpawnTrainInternal(consist, trackPos, o)
end)

exports('GetTrainCars', function(trainId) return RailsTrainCars(trainId) end)
exports('SetCarInfo', function(carId, info) return RailsSetCarInfo(carId, info) end)
exports('RemoveManagedCars', function(carIds) return RailsRemoveCars(carIds) end)

exports('DeleteManagedTrain', function(trainId)
    if not RailsDeleteTrainInternal then return false end
    return RailsDeleteTrainInternal(trainId)
end)

exports('GetTrainState', function(trainId)
    local live = GetTrain(trainId)
    if not live then return nil end
    local st = RailsState.trains[trainId] or {}
    live.fuel = st.fuel or 0
    live.maxFuel = st.maxFuel or (Config.Locomotive and Config.Locomotive.MaxFuel or 1000)
    live.lights = st.lights == true
    live.driver = st.driver
    live.meta = st.meta
    return live
end)

exports('SetTrainFuel', function(trainId, amount)
    local st = RailsState.trains[trainId]
    if not st then return false end
    local maxF = st.maxFuel or (Config.Locomotive and Config.Locomotive.MaxFuel or 1000)
    st.fuel = math.max(0, math.min(maxF, tonumber(amount) or 0))
    RailsMarkDirty('trains')
    return true
end)

exports('GetTrainFuel', function(trainId)
    local st = RailsState.trains[trainId]
    if not st then return nil end
    return st.fuel or 0, st.maxFuel or (Config.Locomotive and Config.Locomotive.MaxFuel or 1000)
end)

exports('GetTrainDriver', function(trainId)
    local st = RailsState.trains[trainId]
    return st and st.driver or nil
end)

exports('GetCartStorage', function(trainId, carIndex)
    if not RailsGetCartStorageItems then return nil end
    return RailsGetCartStorageItems(trainId, carIndex)
end)

-- The storage a train gets with options.storageKeys, also while that train is away.
exports('GetStorageByKey', function(key)
    local store = RailsState.cartStorage['key:' .. tostring(key)]
    return store and store.items or {}
end)

exports('SetCartStorage', function(trainId, carIndex, items)
    if not RailsSetCartStorageItems then return false end
    return RailsSetCartStorageItems(trainId, carIndex, items)
end)

exports('PlaceManagedTrack', function(prefab, pos, yaw, options)
    if not RailsPlaceTrackInternal then return nil, 'building system not initialized' end
    return RailsPlaceTrackInternal(prefab, pos, yaw, options)
end)

exports('RemoveManagedTrack', function(pieceId)
    if not RailsRemoveTrackInternal then return false, 'building system not initialized' end
    return RailsRemoveTrackInternal(pieceId)
end)

exports('CloseTrackGap', function(pos, options)
    return RailsCloseGapAt(pos, options)
end)

exports('CompleteTrack', function(from, to, options)
    return RailsCompleteBetween(from, to, options)
end)

exports('SetManagedSwitch', function(pieceId, branch)
    if not RailsSetSwitchInternal then return false end
    return RailsSetSwitchInternal(pieceId, branch)
end)

exports('SpawnManagedBarrier', function(pos, yaw, options)
    if not RailsSpawnBarrier then return nil, 'barrier system not initialized' end
    return RailsSpawnBarrier(pos, yaw, options)
end)

exports('RemoveManagedBarrier', function(barrierId)
    if not RailsRemoveBarrier then return false end
    return RailsRemoveBarrier(barrierId)
end)

exports('ToggleBarrier', function(barrierId, closed)
    if not RailsToggleBarrier then return false end
    return RailsToggleBarrier(barrierId, closed)
end)

exports('SpawnWreck', function(wreckDef)
    if not RailsSpawnWreck then return nil, 'wreck system not initialized' end
    return RailsSpawnWreck(wreckDef)
end)

exports('RemoveWreck', function(wreckId)
    if not RailsRemoveWreck then return false end
    return RailsRemoveWreck(wreckId)
end)

exports('SaveAll', function()
    RailsSaveAll(true)
    return true
end)
