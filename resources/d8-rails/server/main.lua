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
    passengers = {},       -- source -> { trainId, carIndex, carId, seatIndex, seatChild, carType }
    gunners = {},          -- source -> { trainId, carIndex, carId, ... }
    cartStorage = {},      -- storageId -> { items = { { name, count, quality, durability?, maxDurability? }, ... } }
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

-- drove: only the tanks and the places of trains changed, as they do all the time while one drives.
function RailsMarkDirty(bucket, drove)
    if not Config.EnablePersistence then return end
    if drove then RailsState.drove = true else RailsState.dirty[bucket] = true end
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

-- How wide a car is, and how high it reaches above the rails (metres).
local function sizeOf(p)
    local b = p and p.bounds
    local box = b and b.center and b.size
    return p and p.width or box and b.size[1] or nil, p and p.height_above_rail or box and b.center[2] + b.size[2] / 2 or nil
end

local function registerAllRailCars(pieces)
    local locoCfg = Config.Locomotive or {}
    local locosCfg = type(Config.Locomotives) == 'table' and Config.Locomotives or {}
    local cartCfg = Config.MineCart or {}
    local wagonsCfg = type(Config.Wagons) == 'table' and Config.Wagons or {}
    local summary = {}

    for _, key in ipairs(D8Rails.CarOrder) do
        local meta = D8Rails.Cars[key]
        if meta then
            local p = pieces and pieces[meta.prefab]
            local ov = meta.loco and (key == 'shunter' and locoCfg or locosCfg[key] or {})
                or (key == 'minecart' and cartCfg or wagonsCfg[key] or {})
            local wide, high = sizeOf(p)
            local def = {
                model = (meta.bundle or D8Rails.Bundles.Rolling) .. '?' .. meta.prefab,
                length = (p and p.length) or meta.length,
                bogie = (p and p.bogie) or meta.bogie,
                wheelRadius = (p and p.wheelRadius) or meta.wheelRadius,
                -- a car that leaves the rails leans and falls over by its size (Day8Core 0.7.257)
                width = wide or meta.width,
                height = high or meta.height,
                mass = ov.Mass or meta.mass or (meta.loco and 32000 or 5000),
                traction = meta.loco and (ov.Traction or meta.traction or 90000) or 0,
                power = meta.loco and (ov.Power or meta.power or 250000) or 0,
                brake = ov.Brake or meta.brake or (meta.loco and 120000 or 20000),
                maxSpeedKmh = ov.MaxSpeedKmh or meta.maxSpeedKmh or 80,
                maxFuel = meta.loco and (ov.MaxFuel or meta.maxFuel or locoCfg.MaxFuel or 1000) or 0,
                startFuel = meta.loco and (ov.StartFuel or meta.startFuel or locoCfg.StartFuel or 250) or 0,
                loco = meta.loco == true,
            }
            RegisterRailCar(key, def)
            RailsState.registeredCars[key] = def
            summary[#summary + 1] = ('%s (L=%.2f)'):format(key, def.length)
        end
    end

    RailsLog(('Registered %d rail cars: %s.'):format(#summary, table.concat(summary, ', ')))
end

local function applyPhysicsSettings()
    local ph, off = Config.Physics or {}, Config.Derailment or {}
    SetRailSettings({
        derail = ph.Derail ~= false,
        derailAccel = ph.DerailAccel or 25.0,
        derailKmh = ph.Derail ~= false and (ph.DerailKmh or 81) or 0,
        derailSlide = off.Enabled ~= false and (off.SlideMetres or 50) or 0,
        railing = off.RailingKj or 45,
        coupleGap = ph.CoupleGap or 1.5,
        crashSpeedKmh = ph.CrashSpeedKmh or 10.8,
        rollingResistance = ph.RollingResistance or 0.002,
        barrierSeconds = ph.BarrierSeconds or 3.0,
    })
end

-- =============================================================================
-- KVP Persistence (tracks, switches, barriers, trains, fuel, cart storage, wrecks)
-- =============================================================================
local function saveWrecks()
    local repaired = {}
    for id, w in pairs(RailsState.wrecks) do
        if w.repairedAt and not w.first and not w.burnt then -- the first ones keep that themselves (firstwreck.lua)
            repaired[id] = w.repairedAt
        end
    end
    SetResourceKvp('d8rails:wrecks', repaired)
end

-- Each part by itself: one that cannot be saved (Day8Core refuses a value over 64 KB) is reported and does not keep the
-- others from being saved, now and later.
local reported = {}
-- pause: called in between when there is a lot to write; without it everything is written at once.
function RailsSaveAll(force, pause)
    if not Config.EnablePersistence then return end
    for _, part in ipairs({ { 'tracks', RailsSaveTracks }, { 'barriers', RailsSaveBarriers }, { 'trains', RailsSaveTrains }, { 'wear', RailsSaveWear }, { 'storage', RailsSaveStorage }, { 'people', RailsSavePeople }, { 'wrecks', saveWrecks }, { 'worldline', RailsSaveWorldSwitches } }) do
        local name, save = part[1], part[2]
        -- the start has not read all of the railway yet: what is saved stays as it is
        local early = RailsState.restoring and (name == 'tracks' or name == 'barriers' or name == 'trains' or name == 'worldline')
        if save and not early and (force or RailsState.dirty[name]) then
            RailsState.dirty[name] = nil
            if name == 'trains' then RailsState.drove = nil end
            local ok, why = pcall(save, pause and 2)
            while ok and why == true and pause do
                pause()
                ok, why = pcall(save, 2)
            end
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
-- A train that stood on a slope with a driver's foot on the brake: after a start nobody is in the cab, and it would roll away.
local function onSlope(t)
    if not t.rear or not t.front.y or not t.rear.y then return false end
    local across = math.sqrt((t.front.x - t.rear.x) ^ 2 + (t.front.z - t.rear.z) ^ 2)
    return across > 0.5 and math.abs(t.front.y - t.rear.y) / across > 0.002
end

local function restorePersistence()
    -- first the line of the world itself: trains of the save may stand on it
    if RailsLayWorld then RailsLayWorld(function() Wait(0) end) end
    if not Config.EnablePersistence then
        RailsState.restoring = false
        return
    end
    local Reuse = D8Rails.Reuse

    -- 1. Cart storage
    if RailsLoadStorage then RailsLoadStorage() end
    if RailsLoadPeople then RailsLoadPeople() end

    -- A long railway takes more than one tick: the server goes on in between (Day8Core also stops a script that does
    -- too much at once).
    local done = 0
    local function breathe(every)
        done = done + 1
        if done % every == 0 then Wait(0) end
    end

    -- 2. Track pieces & switches
    local trackCount, doubleTracks, lost = 0, 0, 0
    for n, rec in RailsReadSaved('tracks') do
        breathe(75)
        local id = nil
        -- a piece made to fit a gap is made again from its name
        if rec.prefab and rec.pos and RailsEnsureFitPiece(rec.prefab) then
            -- the same piece laid either way round is one piece
            local twin = RailsFindTrackPiece(rec.prefab, rec.pos, rec.yaw or 0)
            if twin then
                -- a piece another resource laid for a while (persist = false) now stands for the saved one too
                RailsSaveEnter('tracks', RailsState.tracks[twin], n)
                doubleTracks = doubleTracks + 1
                id = twin
            else
                id = PlaceTrack(rec.prefab, vector3(rec.pos.x, rec.pos.y, rec.pos.z), rec.yaw or 0, { snap = false })
                if id then
                    if rec.branch and rec.branch > 1 then SetSwitch(id, rec.branch) end
                    RailsSaveEnter('tracks', RailsAddTrack({
                        id = id,
                        prefab = rec.prefab,
                        pos = rec.pos,
                        yaw = rec.yaw or 0,
                        branch = rec.branch or 1,
                        owner = rec.owner,
                        gap = rec.gap,
                        gapPrefab = rec.gapPrefab,
                    }), n)
                    RailsRegisterTrackInteraction(id)
                    trackCount = trackCount + 1
                end
            end
        end
        if not id and rec.pos then
            RailsSaveKeep('tracks', rec, n)
            lost = lost + 1
        end
    end

    -- 3. Crossing barriers (RailsSpawnBarrier reuses the barrier already on that side of the crossing)
    local barrierCount = 0
    local dedupedBarriers = 0
    if RailsSpawnBarrier then
        if RailsLooseBarriers then RailsLooseBarriers(true) end
        for n, b in RailsReadSaved('barriers') do
            breathe(10)
            if b.pos then
                local bid, _, reusedExisting = RailsSpawnBarrier(b.pos, b.yaw or 0, {
                    kind = b.kind or 'gate',
                    name = b.name or 'Crossing',
                    closed = b.closed == true,
                    owner = b.owner,
                    electric = b.electric == nil and b.owner ~= nil or b.electric == true, -- those players placed
                    skipSave = true,
                })
                if bid then
                    RailsSaveEnter('barriers', RailsState.barriers[bid], n)
                    if reusedExisting then
                        dedupedBarriers = dedupedBarriers + 1
                    else
                        barrierCount = barrierCount + 1
                    end
                else
                    RailsSaveKeep('barriers', b, n)
                    lost = lost + 1
                end
            end
        end
        if RailsLooseBarriers then RailsLooseBarriers(false) end
    end
    if RailsCleanupOrphanBarriers then
        RailsCleanupOrphanBarriers()
    end

    -- 4. Trains (restored after tracks exist; RailsSpawnTrainInternal reuses the same train standing on that spot)
    local trainCount, doubleTrains = 0, 0
    if RailsSpawnTrainInternal then
        for _, t in ipairs(RailsReadTrains()) do
            breathe(10)
            if type(t.consist) == 'table' and #t.consist > 0 and t.front then
                local tp = FindTrack(vector3(t.front.x, t.front.y, t.front.z), 4.0)
                local tid, reused, _ = nil, nil, nil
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
                    tid, _, reused = RailsSpawnTrainInternal(t.consist, tp, {
                        fuel = t.fuel,
                        maxFuel = t.maxFuel,
                        lights = t.lights == true,
                        handbrake = t.handbrake == true or onSlope(t),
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
                if not tid then
                    RailsState.keptTrains[#RailsState.keptTrains + 1] = t
                    lost = lost + 1
                end
            end
        end
    end
    RailsSaveLoaded()
    if doubleTrains > 0 then
        RailsMarkDirty('trains')
    end

    if trackCount > 0 or barrierCount > 0 or trainCount > 0 then
        RailsLog(('Restored %d track pieces, %d barriers and %d trains from persistence.'):format(trackCount, barrierCount, trainCount))
    end
    if lost > 0 then
        RailsLog(('WARNING: %d saved pieces, barriers or trains could not be put back; they stay in the save for the next start.'):format(lost))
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
    if RailsInitFirstWrecks then RailsInitFirstWrecks() end
    if RailsInitStations then RailsInitStations() end
    RailsState.ready = true
    RailsLog('Ready.')

    local pass = 0
    while true do
        Wait(5000)
        pass = pass + 1
        if RailsState.drove and pass % 4 == 0 then RailsMarkDirty('trains') end
        if RailsSettleStorage then RailsSettleStorage() end
        if RailsSaveMoved then RailsSaveMoved() end
        RailsSaveAll(false, function() Wait(0) end)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= RES_NAME then return end
    if RailsReturnLeaving then RailsReturnLeaving() end
    if RailsReturnPloughs then RailsReturnPloughs() end
    RailsSaveAll(true)
end)

-- =============================================================================
-- Exports for frameworks (e.g. orp-railways)
-- =============================================================================
-- True when the start has put the whole railway back.
exports('IsReady', function() return RailsState.ready == true end)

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
