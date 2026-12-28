-- d8-rails client controller: locomotive cab seating & camera, keyboard + controller bindings,
-- light/horn/engine/tip animations, mine cart storage prompt and track build mode with ghost preview.

local seatedTrain = nil
local seatedCarIdx = 1
local seatedMode = nil -- 'driver' or 'passenger'
local seatedSeatChild = 'Seat_Driver'
local seatedCarType = 'shunter'
local seatHandle = nil -- the object of the car the player sits in
local entering = nil -- the cab the player sits in while the server has not said yes yet
local thirdPerson = true

function RailsCabObject() return seatedMode == 'driver' and seatHandle or nil end

-- The train and the car this player sits in: at the controls, as a passenger or at a gun; nil: in none.
function RailsSeat()
    if seatedTrain then return seatedTrain, seatedCarIdx end
    if RailsTurretCar then return RailsTurretCar() end
    return nil
end

-- How much of a long line this game shows (Config.World.Track.Detail).
do
    local world = type(Config.World) == 'table' and Config.World or {}
    local detail = type(world.Track) == 'table' and world.Track.Detail or nil
    if type(detail) == 'table' and type(SetTrackDetail) == 'function' then
        local ok, why = pcall(SetTrackDetail, { near = detail.Near, middle = detail.Middle, far = detail.Far, solid = detail.Solid, budget = detail.Budget })
        if not ok then print('[d8-rails] Config.World.Track.Detail is not used: ' .. tostring(why)) end
    end
end

-- The view that is really on: true from outside, false in first person, nil when Day8Core cannot say (before 0.7.196).
local function seenThirdPerson()
    local view = type(GetCameraView) == 'function' and GetCameraView() or nil
    if view == nil then return nil end
    return view == 'third'
end

-- What the seat shows (per-car defaults from definitions.lua, optionally overridden by Config.CabView for the shunter).
local function seatOptions(builtIn, carType)
    local def = D8Rails.CarDef(carType or seatedCarType)
    local cv = def and def.cabView or nil
    local c = not builtIn and type(Config.CabView) == 'table' and Config.CabView or {}
    local useOverride = (carType == nil or carType == 'shunter')
    local eye = (useOverride and c.Eye ~= nil) and c.Eye or (cv and cv.eye) or { x = 0.24, y = 0.05, z = 0.26, pitch = 2 }
    -- Camera = false: the game's own third person, in every car
    local camera = c.Camera ~= false and (useOverride and c.Camera or cv and cv.camera or { distance = 10, height = 1.6, pitch = 16, child = 'Cam_3P' }) or nil
    return { thirdPerson = thirdPerson, eye = eye or nil, camera = camera, hands = c.Hands == true }
end

-- Seats the player on the named seat child of a car. Returns true, or false and why.
local cabViewRefused = false
local function attachSeat(obj, seatChild, carType)
    local seat = seatChild or seatedSeatChild or D8Rails.Cars.shunter.seatChild
    local called, ok, err = pcall(AttachPlayerToObject, obj, seat, seatOptions(cabViewRefused, carType))
    if not called and not cabViewRefused then
        cabViewRefused = true
        print('[d8-rails] Config.CabView is not used, the built-in view is: ' .. tostring(ok))
        called, ok, err = pcall(AttachPlayerToObject, obj, seat, seatOptions(true, carType))
    end
    if not called then return false, ok end
    if not (ok or err == 'no game') then return false, err end
    if not thirdPerson and seenThirdPerson() and type(SetCameraView) == 'function' then SetCameraView('first') end
    return true
end
local ctl = { throttle = 0, brake = 0, reverse = false, handbrake = false, cruiseKmh = false }
local held = { throttle = false, brake = false }

-- Build state. Two ways in: holding a track item in the toolbelt (heldEntry) or B build mode (buildActive).
local buildActive = false
local heldEntry = nil -- buildList entry of the track item in hand, or nil
local heldCount = 0
local buildByItem = {} -- item name -> buildList index
local lastPlaceMs = 0
local lastAimHintMs = 0
local buildList = {}
local buildIndex = 1
local buildYaw = 0
local buildSnap = true
local ghostHandle = nil
local ghostModel = nil
local lastSnapEnds = {}
local lastSnapQuery = 0
-- Snapped to a free end: which of the piece's orientations there (R cycles them).
local snapKey, snapChoice, snapCount = nil, 1, 0
local lastSnapped = false
local hudSnapSig = nil
local closingGap, gapHint = false, nil -- the piece in hand closes a gap; or what to do first
-- Rolling stock preview: the server works out where the car would stand on the track.
local carPlacement = nil -- { ok, carType, x, y, z, yaw, reason }
local lastCarQuery, lastCarAim = 0, nil
local heldName = nil -- item in hand (any), nil when the hand is empty

-- Nearest mine cart interaction state
local nearbyCart = nil -- { trainId, carIndex } (kept for /railstorage)
-- Look prompt: the car in the line of sight, what the server says about it, the text shown
local look, lookInfo, lookText, lookAskedMs = nil, nil, nil, 0

-- Populate buildable list (all 15 track pieces + crossing barrier).
for _, piece in ipairs(D8Rails.TrackPieces) do
    buildList[#buildList + 1] = {
        kind = 'track',
        prefab = piece.prefab,
        label = piece.label,
        item = piece.item,
        model = D8Rails.Bundles.Track .. '?' .. piece.prefab,
    }
end
buildList[#buildList + 1] = {
    kind = 'barrier',
    prefab = D8Rails.BarrierPrefab,
    label = 'Rail Crossing Barrier',
    item = D8Rails.Items.Barrier,
    model = D8Rails.Bundles.Track .. '?' .. D8Rails.BarrierPrefab,
}
-- All rolling stock items: hold the item, aim at a track, left-click.
for _, key in ipairs(D8Rails.CarOrder) do
    local car = D8Rails.Cars[key]
    if car and car.item then
        buildList[#buildList + 1] = {
            kind = 'car',
            carType = key,
            prefab = car.prefab,
            label = car.label,
            item = car.item,
            model = (car.bundle or D8Rails.Bundles.Rolling) .. '?' .. car.prefab,
        }
    end
end
for i, entry in ipairs(buildList) do
    buildByItem[entry.item] = i
end

-- =============================================================================
-- Helpers: finding nearby locomotives & applying lights
-- =============================================================================
-- This game moves the driver's train itself, in the very next frame, and the server has the last word (Day8Core with
-- PredictTrainControl; with an older one the train waits for the server). What the server will not do is left out here
-- too: with an empty tank there is no throttle.
local heldUntil, heldBrake = 0, 0 -- just hit something: until then the train brakes, whatever the levers say
local function predictControl()
    if type(PredictTrainControl) ~= 'function' then return end
    local braked = GetGameTimer() < heldUntil
    local pulls = not braked and not RailsHudOutOfFuel()
    local share, best = RailsWornShare(seatedTrain)
    local throttle, cruise = D8Rails.WornControl(share, pulls and ctl.throttle or 0, pulls and ctl.cruiseKmh, best)
    PredictTrainControl(seatedTrain, {
        throttle = throttle, brake = braked and math.max(ctl.brake, heldBrake) or ctl.brake,
        reverse = ctl.reverse, handbrake = ctl.handbrake, cruiseKmh = cruise, car = seatedCarIdx,
    })
end

--- The engine of this train lost or won power: the train in this game follows at once.
function RailsControlAgain(trainId) if seatedTrain and trainId == seatedTrain then predictControl() end end

local function endPrediction()
    if seatedTrain and type(PredictTrainControl) == 'function' then PredictTrainControl(seatedTrain, nil) end
end

-- What the driver does with the controls: to the server, and to the train in this game.
local function sendControl()
    if not seatedTrain then return end
    TriggerServerEvent('d8-rails:control', ctl)
    predictControl()
end

-- The train hit something (Config.Collision): the server brakes for ms, and so does this game. Without this its train ran on
-- and rolled back when the server's word came in, metres when the driver kept pulling.
RegisterNetEvent('d8-rails:hold', function(trainId, brake, ms)
    if not seatedTrain or trainId ~= seatedTrain then return end
    heldUntil, heldBrake = GetGameTimer() + (tonumber(ms) or 0), tonumber(brake) or 1
    predictControl()
end)

-- One step of the levers while a key is down: ten times a second, and at once when the key goes down. What moved is said
-- straight away, and all of it again once a second. True: a lever is on its way.
local lastSend = 0
local levers = {} -- { obj, t, b }: how the levers of this cab stand
local function controlStep()
    if not seatedTrain then return end
    -- the braking after a hit is over: the levers count again, here and (with what is sent now) at the server
    local free = heldUntil > 0 and GetGameTimer() >= heldUntil
    if free then heldUntil = 0 end
    local moves = held.throttle and ctl.throttle < 1 or held.brake and ctl.brake < 1 or not held.brake and ctl.brake > 0
    if not free and not moves and levers.obj == seatHandle and levers.t == ctl.throttle and levers.b == ctl.brake and GetGameTimer() - lastSend <= 1000 then return end
    local throttle, brake, handbrake, cruise = ctl.throttle, ctl.brake, ctl.handbrake, ctl.cruiseKmh
    if held.throttle then
        ctl.throttle = math.min(1.0, ctl.throttle + 0.05)
        ctl.brake = 0
        if ctl.handbrake then ctl.handbrake = false end
    end
    if held.brake then
        ctl.brake = math.min(1.0, ctl.brake + 0.1)
        ctl.throttle = 0
        ctl.cruiseKmh = false
    elseif ctl.brake > 0 then
        ctl.brake = math.max(0.0, ctl.brake - 0.1)
    end

    if seatHandle and (levers.obj ~= seatHandle or levers.t ~= ctl.throttle or levers.b ~= ctl.brake) then
        levers.obj, levers.t, levers.b = seatHandle, ctl.throttle, ctl.brake
        SetModelAnimParam(seatHandle, 'Throttle', ctl.throttle)
        SetModelAnimParam(seatHandle, 'Brake', ctl.brake)
    end

    local now = GetGameTimer()
    if free or throttle ~= ctl.throttle or brake ~= ctl.brake or handbrake ~= ctl.handbrake or cruise ~= ctl.cruiseKmh
        or now - lastSend > 1000 then
        lastSend = now
        sendControl()
    end
    return moves
end

-- The lamps are switched by client/effects.lua.
local function applyTrainLights(trainId, on) RailsSetLights(trainId, on) end

local BESIDE = 3.0 -- a seat, a storage or a coupling is at most this far from the middle line of its car

-- The rail cars this game shows with their middle line within range metres of a point: { { train, car, object }, ... }.
-- A Day8Core without GetRailCars gives every car there is; the callers measure for themselves.
local function carsNear(pos, range)
    if type(GetRailCars) == 'function' then return GetRailCars(pos, range) end
    local list = {}
    for t = 1, 512 do
        for c = 1, 100 do
            local obj = GetTrainCarObject(t, c)
            if not obj then break end
            list[#list + 1] = { train = t, car = c, object = obj }
        end
    end
    return list
end

-- The locomotive whose cab seat is nearest to the player, wherever it is in its train: train, car number, object;
-- nil when none is within maxRange (default Config.Locomotive.EnterRange).
local function findNearestLoco(maxRange)
    local me = GetEntityCoords(PlayerPedId())
    if not me then return nil end
    local best, bestDist = nil, maxRange or (Config.Locomotive and Config.Locomotive.EnterRange) or 6.0
    for _, r in ipairs(carsNear(me, bestDist + BESIDE)) do
        local seatPos = r.object and GetObjectChildPosition(r.object, 'Seat_Driver')
        local d = seatPos and #(seatPos - me)
        if d and d < bestDist then best, bestDist = r, d end
    end
    if not best then return nil end
    return best.train, best.car, best.object
end

local function findNearestPassengerCar(maxRange)
    local me = GetEntityCoords(PlayerPedId())
    if not me then return nil end
    local best, bestDist = nil, maxRange or 6.0
    for _, r in ipairs(carsNear(me, bestDist + BESIDE)) do
        local seatPos = r.object and GetObjectChildPosition(r.object, 'Seat_Pass1')
        local d = seatPos and #(seatPos - me)
        if d and d < bestDist then best, bestDist = r, d end
    end
    if not best then return nil end
    return best.train, best.car, best.object
end

local function findNearestTurret(maxRange)
    local me = GetEntityCoords(PlayerPedId())
    if not me then return nil end
    local best, bestDist = nil, maxRange or 6.5
    for _, r in ipairs(carsNear(me, bestDist + BESIDE)) do
        local seatPos = r.object and GetObjectChildPosition(r.object, 'Seat_Gunner')
        local d = seatPos and #(seatPos - me)
        if d and d < bestDist then best, bestDist = r, d end
    end
    if not best then return nil end
    return best.train, best.car, best.object
end

local function findNearestMineCart()
    local me = GetEntityCoords(PlayerPedId())
    if not me then return nil end
    local best, bestD = nil, (Config.MineCart and Config.MineCart.InteractRange) or 4.5
    for _, r in ipairs(carsNear(me, bestD + BESIDE)) do
        local storagePos = r.object and GetObjectChildPosition(r.object, 'Storage')
        local d = storagePos and #(storagePos - me)
        if d and d < bestD then best, bestD = { trainId = r.train, carIndex = r.car, pos = storagePos }, d end
    end
    return best
end

-- =============================================================================
-- Build mode ghost preview
-- =============================================================================
local function clearGhost()
    if ghostHandle then
        DeleteObject(ghostHandle)
        ghostHandle = nil
        ghostModel = nil
    end
end

-- Auto-complete preview: the ways the server found, the one shown, and its pieces in the world.
local complete = nil -- { options, choice, ghosts, atMs, pos }

local function clearCompleteGhosts()
    for _, h in ipairs(complete and complete.ghosts or {}) do DeleteObject(h) end
    if complete then complete.ghosts = {} end
end

local function showComplete()
    clearCompleteGhosts()
    local o = complete.options[complete.choice]
    for _, p in ipairs(o.poses) do
        complete.ghosts[#complete.ghosts + 1] = CreateObject(D8Rails.Bundles.Track .. '?' .. p.m, vector3(p.x, p.y, p.z), p.yaw, { collision = false })
    end
    clearGhost()
    RailsHudSetBuild({ mode = 'complete', length = o.length, cost = o.cost, missing = o.missing, take = o.take,
        way = complete.choice, ways = #complete.options })
end

local function endComplete(tellServer)
    if not complete then return end
    clearCompleteGhosts()
    complete = nil
    if tellServer then TriggerServerEvent('d8-rails:completeCancel') end
end

local function currentBuildEntry()
    return buildList[buildIndex] or buildList[1]
end

-- The piece being previewed: the track item in hand first, else the B build mode selection.
-- Nothing while seated in a cab.
local function activeEntry()
    if seatedTrain then return nil end
    if heldEntry then return heldEntry end
    if buildActive then return currentBuildEntry() end
    return nil
end

local function updateBuildHud()
    if complete or RailsStationBar() then return end -- the bar shows the auto-complete preview, or where a station goes
    local entry = activeEntry()
    if not entry then
        RailsHudSetBuild(nil)
        return
    end
    local held = heldEntry ~= nil
    RailsHudSetBuild({
        label = entry.label,
        prefab = entry.prefab,
        index = buildIndex,
        total = #buildList,
        yaw = buildYaw,
        snap = buildSnap,
        kind = entry.kind,
        mode = held and 'held' or 'build',
        count = held and heldCount or nil,
        snapped = lastSnapped and entry.kind == 'track' or nil,
        closes = (closingGap and entry.kind == 'track') or nil,
        hint = entry.kind == 'track' and gapHint or nil,
        way = (lastSnapped and snapCount > 1) and snapChoice or nil,
        ways = (lastSnapped and snapCount > 1) and snapCount or nil,
        reason = (entry.kind == 'car' and carPlacement and not carPlacement.ok) and carPlacement.reason or nil,
    })
end

-- Where the crosshair meets the ground: the block looked at, the piece goes on top of it
-- (or in its place when it is grass or another plant). nil when looking at the sky, an entity or too far.
local function aimGroundTarget()
    if type(GetAimTarget) ~= 'function' then return nil end
    local range = math.min((Config.BuildRange or 14.0) - 1.0, 12.0)
    local hit = GetAimTarget(range)
    if type(hit) ~= 'table' or hit.kind ~= 'block' or type(hit.blockPos) ~= 'table' or type(hit.pos) ~= 'table' then
        return nil
    end
    local by = hit.blockPos.y + 1
    if D8Rails.IsNonSolidBlockName(hit.block) then by = hit.blockPos.y end
    local cx, cz = D8Rails.BlockCentre(hit.blockPos.x, hit.blockPos.z)
    return cx, by, cz
end

local function getBuildTargetPos(entry)
    entry = entry or activeEntry() or currentBuildEntry()
    local ped = PlayerPedId()
    local me = GetEntityCoords(ped)
    local hdg = GetEntityHeading(ped) or 0
    if not me then return nil, 0 end

    local tx, ty, tz = aimGroundTarget()
    local aimed = tx ~= nil
    if not aimed then
        -- Looking at the sky or out of reach: 4 m ahead of the feet, as before.
        local rad = math.rad(hdg)
        local ahead = 4.0
        tx, tz = D8Rails.BlockCentre(me.x + math.sin(rad) * ahead, me.z + math.cos(rad) * ahead)
        ty = math.floor(me.y + 0.05)
    end
    local yaw = buildYaw
    local snapped = false
    local connector = nil
    local endPos = nil -- the free end snapped to (the server finds it from this point)

    -- Continue a free track end: the piece goes exactly where Day8Core's AttachTrack will put it.
    if buildSnap and entry.kind == 'track' and #lastSnapEnds > 0 then
        local aimPoint = aimed and { x = tx, y = ty, z = tz } or nil
        local best = D8Rails.PickSnapEnd(lastSnapEnds, aimPoint, me, hdg, (Config.SnapRadius or 2.5) + 0.5,
            math.min((Config.BuildRange or 14.0) - 1.0, 13.0))
        if best then
            local opts = D8Rails.AttachOptions(entry.prefab, best)
            gapHint = nil
            if D8Rails.Gap.Fits(entry.prefab) then
                local plan, hint = D8Rails.Gap.Find(best, lastSnapEnds)
                if plan then
                    -- a small gap: closing it comes first; a long one: after the normal way
                    local o = { connector = D8Rails.Gap.Connector, x = best.x, y = best.y, z = best.z, yaw = plan.yaw }
                    if plan.length <= 4.3 then table.insert(opts, 1, o) else opts[#opts + 1] = o end
                else
                    gapHint = hint
                end
            end
            if #opts > 0 then
                local key = ('%.2f,%.2f,%.2f,%s'):format(best.x, best.y, best.z, entry.prefab)
                if key ~= snapKey then snapKey, snapChoice = key, 1 end
                snapCount = #opts
                if snapChoice > #opts then snapChoice = 1 end
                local o = opts[snapChoice]
                tx, ty, tz, yaw = o.x, o.y, o.z, o.yaw
                aimed, snapped = true, true
                connector = o.connector
                endPos = vector3(best.x, best.y, best.z)
            end
        end
    end
    lastSnapped = snapped
    closingGap = snapped and connector == D8Rails.Gap.Connector
    if not snapped then gapHint = nil end

    return vector3(tx, ty, tz), yaw, aimed, snapped, connector, endPos
end

local function toggleBuildMode(forceOff)
    if forceOff or buildActive then
        buildActive = false
        if not activeEntry() then clearGhost() end
        updateBuildHud()
        return
    end
    if seatedTrain then
        Notify('Exit the cab before entering railway build mode.')
        return
    end
    buildActive = true
    if not heldEntry then
        buildYaw = D8Rails.SnapYaw45(GetEntityHeading(PlayerPedId()) or 0)
    end
    updateBuildHud()
    Notify('Railway build mode ON: left-click (or /railplace) to place, R to rotate, /railnext to cycle, B to exit.')
end

-- Called with GetActiveItemState() / the activeItemChanged payload (nil when the hand is empty).
local heldHintShown = false
local function setHeldItem(state)
    local name = type(state) == 'table' and state.name or nil
    heldName = name
    RailsStationHold(name == D8Rails.Items.StationPlan)
    local idx = name and buildByItem[name] or nil
    local entry = idx and buildList[idx] or nil
    heldCount = entry and (tonumber(state.count) or 1) or 0
    if entry == heldEntry then
        updateBuildHud()
        return
    end
    local had = heldEntry ~= nil
    heldEntry = entry
    carPlacement, lastCarAim = nil, nil
    lastSnapped, snapKey = false, nil
    if entry then
        if not had and not buildActive then
            buildYaw = D8Rails.SnapYaw45(GetEntityHeading(PlayerPedId()) or 0)
        end
        buildIndex = idx
        if not heldHintShown and not seatedTrain then
            heldHintShown = true
            Notify('Railway: aim at the ground and left-click to place, R rotates 45°, right-click removes the track you aim at.')
        end
    end
    if not activeEntry() then clearGhost() end
    updateBuildHud()
end

-- The point a car goes to: the crosshair on the ground, else 5 m ahead along the line of sight at foot height.
local function carAimPoint()
    local hit = type(GetAimTarget) == 'function' and GetAimTarget(math.min((Config.BuildRange or 14.0) - 1.0, 12.0)) or nil
    if type(hit) == 'table' and type(hit.pos) == 'table' then return { x = hit.pos.x, y = hit.pos.y, z = hit.pos.z } end
    local me = GetEntityCoords(PlayerPedId())
    if not me then return nil end
    local h = math.rad(GetEntityHeading(PlayerPedId()) or 0)
    return { x = me.x + math.sin(h) * 5.0, y = me.y, z = me.z + math.cos(h) * 5.0 }
end

local function confirmBuildPlacement()
    local entry = activeEntry()
    if not entry then return end
    local now = GetGameTimer()
    if now - lastPlaceMs < 300 then return end
    lastPlaceMs = now
    if entry.kind == 'car' then
        local aim = carAimPoint()
        if not aim then return end
        TriggerServerEvent('d8-rails:placeCar', entry.carType, aim.x, aim.y, aim.z, GetEntityHeading(PlayerPedId()) or 0)
        return
    end
    local pos, yaw, _, snapped, connector, endPos = getBuildTargetPos(entry)
    if not pos then return end
    if snapped and endPos then pos = endPos end -- attach: the server places the piece on this end itself
    if entry.kind == 'barrier' then
        TriggerServerEvent('d8-rails:placeBarrier', pos.x, pos.y, pos.z, yaw, false)
    else
        -- attach only when the preview snapped onto a free end; otherwise the piece goes where the preview shows it
        TriggerServerEvent('d8-rails:placeTrack', entry.prefab, pos.x, pos.y, pos.z, yaw, snapped == true, snapped and connector or nil)
    end
end

-- Right-click while holding a track item: take up the piece (or barrier) nearest the crosshair.
local function removeAimedPiece()
    local entry = heldEntry
    if not entry or seatedTrain then return end
    local now = GetGameTimer()
    if now - lastPlaceMs < 300 then return end
    lastPlaceMs = now
    local probe
    local hit = type(GetAimTarget) == 'function' and GetAimTarget(math.min((Config.BuildRange or 14.0) - 1.0, 12.0)) or nil
    if type(hit) == 'table' and type(hit.pos) == 'table' then
        probe = hit.pos
    else
        probe = GetEntityCoords(PlayerPedId())
    end
    if not probe then return end
    if entry.kind == 'car' then
        TriggerServerEvent('d8-rails:pickupCar', probe.x, probe.y, probe.z, false)
    elseif entry.kind == 'barrier' then
        TriggerServerEvent('d8-rails:removeNearestBarrier', probe.x, probe.y, probe.z)
    else
        TriggerServerEvent('d8-rails:removeNearestTrack', probe.x, probe.y, probe.z)
    end
end

-- A locomotive or mine cart within range (so K only talks to the server when there is something to couple).
local function anyRailCarNear(range)
    local me = GetEntityCoords(PlayerPedId())
    if not me then return false end
    for _, r in ipairs(carsNear(me, range + BESIDE)) do
        local p = r.object and (GetObjectChildPosition(r.object, D8Rails.Cars.shunter.seatChild)
            or GetObjectChildPosition(r.object, D8Rails.Cars.minecart.storageChild))
        if p and #(p - me) <= range then return true end
    end
    return false
end

-- =============================================================================
-- Commands & Key Mappings (keyboard + controller)
-- =============================================================================
local keys = Config.Keys or {}

-- Getting in and out shows in the same frame, and the server still decides who drives (Day8Core with AfterServer; with an
-- older one the player waits for the answer). Until it has handled every key press, what it says may be about an earlier
-- one: only its last word counts. When it says nothing it refused, and the player is back where they stood.
local asked, told = 0, nil -- key presses the server still has to handle; what it said last meanwhile
local cabKeyAt = -1e9
local seatSays -- (trainId, carIdx, initial), further down
local enteringTrain -- the train the player got into, shown before the server said so

local function seatLog(msg) print('[d8-rails] cab seat: ' .. msg) end

local function handled()
    asked = asked - 1
    if asked > 0 then return end
    local say = told or entering and {}
    told = nil
    if say then seatSays(say[1], say[2], say[3]) end
end

-- True: the server's answer to what is asked in this frame will be known.
local function willHear()
    if type(AfterServer) ~= 'function' or not AfterServer(handled) then return false end
    asked = asked + 1
    return true
end

-- at: where the player gets out; nil: at the seat, the server moves them.
local function leaveSeat(at)
    if seatedTrain then seatLog('left ' .. tostring(seatedMode or 'seat')) end
    endPrediction()
    DetachPlayer(at and { at = at } or nil)
    seatHandle, levers.obj, entering = nil, nil, nil
    seatedTrain, seatedMode, heldUntil = nil, nil, 0
    seatedSeatChild, seatedCarType = 'Seat_Driver', 'shunter'
    ctl.throttle = 0
    ctl.brake = 0
    RailsHudShowCab(nil)
    updateBuildHud()
end

local function enterCab(trainId, carIdx)
    TriggerServerEvent('d8-rails:enterCab', trainId, carIdx)
    -- not into a cab this game knows is refused: others would see the player hop in and out
    if RailsSomeoneDrives(trainId) then return end
    local info = lookInfo
    if info and info.trainId == trainId and info.carIndex == carIdx and info.canDrive == false then return end
    local obj = GetTrainCarObject(trainId, carIdx)
    local ct = info and info.trainId == trainId and info.carIndex == carIdx and info.kind or 'shunter'
    if obj and willHear() and attachSeat(obj, 'Seat_Driver', ct) then
        entering, enteringTrain = obj, trainId
        local known = info and info.trainId == trainId and info.fuel ~= nil
        RailsExpectDriver(trainId, carIdx, known and info.fuel > 0 and not info.derailed or nil)
    end
end

-- Where the player gets out of a car: on the platform or beside the door, and where they can stand when it lies on its side.
local function wayOut(trainId, obj)
    return RailsWreckExit(trainId, obj) or RailsStationExit(GetObjectChildPosition(obj, 'Exit_L'), GetObjectChildPosition(obj, 'Exit_R'))
end

RegisterCommand('d8rail_cab', function()
    if RailsHudIsStorageOpen() then return end
    local now = GetGameTimer()
    if now - cabKeyAt < 300 and type(AfterServer) == 'function' then return end
    cabKeyAt = now
    if RailsIsInTurret and RailsIsInTurret() then
        local gunTrain, _, tobj = RailsTurretCar()
        local p = tobj and wayOut(gunTrain, tobj)
        local exitPos = p and { x = p.x, y = p.y, z = p.z } or nil
        -- who gets out here at once needs no moving by the server (which knows the ground, not the deck of a bridge)
        local out = exitPos and willHear() and RailsLeaveTurretLocal
        TriggerServerEvent('d8-rails:leaveTurret', not out and exitPos or nil)
        if out then RailsLeaveTurretLocal(exitPos) end
        return
    end
    if seatedTrain or entering then
        local obj = seatedTrain and GetTrainCarObject(seatedTrain, seatedCarIdx) or entering
        local p = obj and wayOut(seatedTrain or enteringTrain, obj)
        local exitPos = p and { x = p.x, y = p.y, z = p.z } or nil
        if seatedMode == 'passenger' then
            local out = exitPos and willHear()
            TriggerServerEvent('d8-rails:leavePassenger', not out and exitPos or nil)
            if out then leaveSeat(exitPos) end
            return
        end
        if exitPos and willHear() then
            TriggerServerEvent('d8-rails:leaveCab', nil)
            RailsExpectDriver(seatedTrain or enteringTrain, nil, false)
            leaveSeat(exitPos)
        else
            TriggerServerEvent('d8-rails:leaveCab', exitPos)
        end
        return
    end
    -- Check the looked-at car first: gun turret, passenger coach, occupied loco with free passenger seat, or free locomotive cab.
    if look then
        if look.kind == 'turret' then
            if buildActive then toggleBuildMode(true) end
            TriggerServerEvent('d8-rails:enterTurret', look.trainId, look.carIndex)
            return
        elseif look.use == 'passenger' or (look.kind == 'passenger') then
            if buildActive then toggleBuildMode(true) end
            TriggerServerEvent('d8-rails:enterPassenger', look.trainId, look.carIndex)
            return
        elseif look.kind == 'loco' then
            if buildActive then toggleBuildMode(true) end
            enterCab(look.trainId, look.carIndex)
            return
        end
    end
    local gt, gc = findNearestTurret()
    if gt then
        if buildActive then toggleBuildMode(true) end
        TriggerServerEvent('d8-rails:enterTurret', gt, gc)
        return
    end
    local t, c = findNearestLoco()
    if t then
        if buildActive then toggleBuildMode(true) end
        enterCab(t, c)
        return
    end
    local pt, pc = findNearestPassengerCar()
    if pt then
        if buildActive then toggleBuildMode(true) end
        TriggerServerEvent('d8-rails:enterPassenger', pt, pc)
    end
end)
RegisterKeyMapping('d8rail_cab', 'Railway: enter or leave locomotive cab', 'keyboard', keys.EnterCab or 'F')
RegisterKeyMapping('d8rail_cab', 'Railway: enter or leave locomotive cab', 'pad_digitalbutton', 'y')

RegisterCommand('+d8rail_throttle', function() if seatedMode == 'driver' then held.throttle = true controlStep() end end)
RegisterCommand('-d8rail_throttle', function() held.throttle = false end)
RegisterKeyMapping('+d8rail_throttle', 'Railway: throttle', 'keyboard', keys.Throttle or 'W')
RegisterKeyMapping('+d8rail_throttle', 'Railway: throttle', 'pad_analogbutton', 'rt')

RegisterCommand('+d8rail_brake', function() if seatedMode == 'driver' then held.brake = true controlStep() end end)
RegisterCommand('-d8rail_brake', function() held.brake = false end)
RegisterKeyMapping('+d8rail_brake', 'Railway: brake', 'keyboard', keys.Brake or 'S')
RegisterKeyMapping('+d8rail_brake', 'Railway: brake', 'pad_analogbutton', 'lt')

local pauseOpen, containerOpen = false, false
AddEventHandler('pauseMenuOpened', function() pauseOpen = true end)
AddEventHandler('pauseMenuClosed', function() pauseOpen = false end)
AddEventHandler('containerOpened', function() containerOpen = true end)
AddEventHandler('containerClosed', function() containerOpen = false end)
local function nuiFocused()
    if pauseOpen or containerOpen then return true end
    if type(IsNuiFocused) == 'function' and IsNuiFocused() == true then return true end
    -- Day8Core 0.7.192+: the backpack, map, crafting or radial menu is open
    return type(IsGameMenuOpen) == 'function' and IsGameMenuOpen() == true
end
RegisterNetEvent('d8-rails:completePreview', function(options)
    if type(options) ~= 'table' or #options == 0 or seatedTrain then return end
    endComplete(false)
    complete = { options = options, choice = 1, ghosts = {}, atMs = GetGameTimer(), pos = GetEntityCoords(PlayerPedId()) }
    showComplete()
end)

local function startComplete()
    if seatedTrain or complete then return end
    local entry = activeEntry()
    if not entry or entry.kind ~= 'track' then
        Notify('Hold a track piece and aim at an open end of a track to auto-complete.')
        return
    end
    local _, _, _, snapped, _, endPos = getBuildTargetPos(entry)
    if not snapped or not endPos then
        Notify('Auto-complete: aim at an open end of a track.', { type = 'error' })
        return
    end
    TriggerServerEvent('d8-rails:complete', endPos.x, endPos.y, endPos.z)
end

RegisterCommand('d8rail_complete', function()
    if RailsHudIsStorageOpen() or nuiFocused() or RailsStationKey('next') or not activeEntry() then return end
    startComplete()
end)
RegisterKeyMapping('d8rail_complete', 'Railway: auto-complete the track from the end aimed at', 'mouse_button', keys.Complete or 'MOUSE_MIDDLE')
RegisterCommand('railcomplete', startComplete)

RegisterCommand('d8rail_reverse', function()
    if not nuiFocused() and RailsStationKey('turn') then return end
    if complete then
        if #complete.options > 1 then
            complete.choice = complete.choice % #complete.options + 1
            showComplete()
        end
        return
    end
    local entry = activeEntry()
    if entry then
        if lastSnapped and entry.kind == 'track' then
            -- snapped onto an end: the next way the piece can continue it (a curve bends the other way, ...)
            if snapCount > 1 then snapChoice = snapChoice % snapCount + 1 end
        elseif entry.kind ~= 'car' then
            buildYaw = (buildYaw + 45) % 360
        end
        updateBuildHud()
        return
    end
    if not seatedTrain then return end
    if seatedMode == 'passenger' then
        TriggerServerEvent('d8-rails:switchSeat')
        return
    end
    ctl.reverse = not ctl.reverse
    sendControl()
    RailsHudUpdateCab(ctl.reverse)
    Notify(ctl.reverse and 'Reverser: REVERSE' or 'Reverser: FORWARD')
end)
RegisterKeyMapping('d8rail_reverse', 'Railway: reverse / rotate piece / switch passenger seat', 'keyboard', keys.Reverse or 'R')
RegisterKeyMapping('d8rail_reverse', 'Railway: reverse', 'pad_digitalbutton', 'dpad_down')

RegisterCommand('d8rail_handbrake', function()
    if not seatedTrain or seatedMode ~= 'driver' then return end
    ctl.handbrake = not ctl.handbrake
    if ctl.handbrake then
        ctl.throttle = 0
        ctl.cruiseKmh = false
    end
    sendControl()
    Notify(ctl.handbrake and 'Handbrake: ENGAGED' or 'Handbrake: RELEASED')
end)
RegisterKeyMapping('d8rail_handbrake', 'Railway: toggle handbrake', 'keyboard', keys.Handbrake or 'Space')
RegisterKeyMapping('d8rail_handbrake', 'Railway: toggle handbrake', 'pad_digitalbutton', 'rb')

RegisterCommand('d8rail_cruise', function()
    if not seatedTrain or seatedMode ~= 'driver' then return end
    local defaultCruise = (Config.Locomotive and Config.Locomotive.DefaultCruiseKmh) or 15
    ctl.cruiseKmh = (not ctl.cruiseKmh) and defaultCruise or false
    if ctl.cruiseKmh then ctl.handbrake = false end
    sendControl()
    Notify(ctl.cruiseKmh and ('Cruise control: %d km/h'):format(ctl.cruiseKmh) or 'Cruise control: OFF')
end)
RegisterKeyMapping('d8rail_cruise', 'Railway: toggle cruise control', 'keyboard', keys.Cruise or 'C')
RegisterKeyMapping('d8rail_cruise', 'Railway: toggle cruise control', 'pad_digitalbutton', 'lb')

RegisterCommand('d8rail_horn', function()
    if not seatedTrain or seatedMode ~= 'driver' then return end
    local here = RailsHorn(seatedTrain, seatedCarIdx)
    if here ~= false then TriggerServerEvent('d8-rails:horn', here == true) end
end)
RegisterKeyMapping('d8rail_horn', 'Railway: sound horn', 'keyboard', keys.Horn or 'H')
RegisterKeyMapping('d8rail_horn', 'Railway: sound horn', 'pad_digitalbutton', 'ls')

RegisterCommand('d8rail_lights', function()
    if not seatedTrain or seatedMode ~= 'driver' then return end
    local on = RailsLightsOn(seatedTrain)
    if on ~= nil then on = not on end
    -- where it cannot be shown before the answer, a second press would ask for the same: there the server turns it round
    if on ~= nil and not RailsExpect(seatedTrain, 'l', on) then on = nil end
    TriggerServerEvent('d8-rails:toggleLights', on)
end)
RegisterKeyMapping('d8rail_lights', 'Railway: toggle locomotive lights', 'keyboard', keys.Lights or 'L')
RegisterKeyMapping('d8rail_lights', 'Railway: toggle locomotive lights', 'pad_digitalbutton', 'dpad_up')

RegisterCommand('d8rail_barrier', function()
    if not seatedTrain or seatedMode ~= 'driver' then return end
    TriggerServerEvent('d8-rails:toggleCabBarrier')
end)
RegisterKeyMapping('d8rail_barrier', 'Railway: toggle crossing barrier (within 25 m)', 'keyboard', keys.Barrier or 'G')
RegisterKeyMapping('d8rail_barrier', 'Railway: toggle crossing barrier', 'pad_digitalbutton', 'dpad_right')

RegisterCommand('d8rail_camera', function()
    local inTurret = RailsIsInTurret and RailsIsInTurret()
    if not seatedTrain and not inTurret then return end
    local seen = seenThirdPerson()
    if seen == nil then
        thirdPerson = not thirdPerson
        if inTurret then
            local _, _, tobj, ttype = RailsTurretCar()
            if tobj then attachSeat(tobj, 'Seat_Gunner', ttype or 'gunwagon') end
        else
            local obj = GetTrainCarObject(seatedTrain, seatedCarIdx)
            if obj then attachSeat(obj, seatedSeatChild, seatedCarType) end
        end
    else
        local ok, why = SetCameraView(seen and 'first' or 'third')
        if not ok then
            Notify('The view stays as it is: ' .. tostring(why), { type = 'error' })
            return
        end
        thirdPerson = not seen
    end
    Notify(thirdPerson and 'Train camera: Third-person' or 'Train camera: First-person')
end)
RegisterKeyMapping('d8rail_camera', 'Railway: toggle cab camera view', 'keyboard', keys.Camera or 'V')
RegisterKeyMapping('d8rail_camera', 'Railway: toggle cab camera view', 'pad_digitalbutton', 'rs')

RegisterCommand('d8rail_couple', function()
    if RailsHudIsStorageOpen() then return end
    -- The same key can open other things (a phone, a menu): only couple when a rail car is close by.
    if not anyRailCarNear(15.0) then return end
    TriggerServerEvent('d8-rails:couple')
end)
RegisterKeyMapping('d8rail_couple', 'Railway: couple adjacent rail cars', 'keyboard', keys.Couple or 'K')
RegisterKeyMapping('d8rail_couple', 'Railway: couple adjacent rail cars', 'pad_digitalbutton', 'dpad_left')

RegisterCommand('d8rail_build', function()
    if RailsHudIsStorageOpen() then return end
    toggleBuildMode(false)
end)
RegisterKeyMapping('d8rail_build', 'Railway: toggle track build mode', 'keyboard', keys.BuildMode or 'B')

-- Left mouse: place the previewed piece (held track item or build mode). Right mouse: remove the piece aimed at
-- (only while a track item is in hand). Key mappings already skip text input and focused NUI pages.
RegisterCommand('d8rail_place', function()
    if RailsHudIsStorageOpen() or nuiFocused() or RailsStationKey('place') then return end
    if complete then
        local o = complete.options[complete.choice]
        if o.missing then
            Notify('Auto-complete: you still need ' .. o.missing .. '.', { type = 'error' })
            return
        end
        TriggerServerEvent('d8-rails:completeConfirm', complete.choice)
        lastPlaceMs = GetGameTimer()
        endComplete(false)
        updateBuildHud()
        return
    end
    confirmBuildPlacement()
end)
RegisterKeyMapping('d8rail_place', 'Railway: place the track piece in hand', 'mouse_button', keys.Place or 'MOUSE_LEFT')

RegisterCommand('d8rail_remove', function()
    if RailsHudIsStorageOpen() or nuiFocused() or RailsStationKey('remove') then return end
    if complete then
        endComplete(true)
        updateBuildHud()
        lastPlaceMs = GetGameTimer()
        return
    end
    if heldEntry then
        removeAimedPiece()
        return
    end
    -- Empty hand next to a rail car: pick up the car aimed at (says nothing when none is aimed at).
    if heldName == nil and not seatedTrain and not buildActive and anyRailCarNear(8.0) then
        local now = GetGameTimer()
        if now - lastPlaceMs < 300 then return end
        lastPlaceMs = now
        local aim = carAimPoint()
        if look then
            -- the car of the look prompt
            TriggerServerEvent('d8-rails:pickupCar', look.pos.x, look.pos.y, look.pos.z, true, look.trainId, look.carIndex)
        elseif aim then
            TriggerServerEvent('d8-rails:pickupCar', aim.x, aim.y, aim.z, true)
        end
    end
end)
RegisterKeyMapping('d8rail_remove', 'Railway: remove the track piece aimed at (track item in hand)', 'mouse_button', keys.Remove or 'MOUSE_RIGHT')

-- Convenience slash commands for building & operations
RegisterCommand('railbuild', function(_, args)
    if args and args[1] then
        local needle = string.lower(args[1])
        for i, entry in ipairs(buildList) do
            if string.find(string.lower(entry.prefab), needle, 1, true) then
                buildIndex = i
                break
            end
        end
        if not buildActive then toggleBuildMode(false) else updateBuildHud() end
    else
        toggleBuildMode(false)
    end
end)

RegisterCommand('railplace', function()
    confirmBuildPlacement()
end)

RegisterCommand('railnext', function()
    if not buildActive or heldEntry then return end
    buildIndex = (buildIndex % #buildList) + 1
    updateBuildHud()
end)

RegisterCommand('railprev', function()
    if not buildActive or heldEntry then return end
    buildIndex = ((buildIndex - 2) % #buildList) + 1
    updateBuildHud()
end)

RegisterCommand('railrot', function()
    if not activeEntry() then return end
    buildYaw = (buildYaw + 45) % 360
    updateBuildHud()
end)

RegisterCommand('railsnap', function()
    buildSnap = not buildSnap
    updateBuildHud()
    Notify(buildSnap and 'Track snapping: ON' or 'Track snapping: OFF')
end)

RegisterCommand('railremove', function()
    local me = GetEntityCoords(PlayerPedId())
    if not me then return end
    local entry = activeEntry()
    if entry and entry.kind == 'barrier' then
        TriggerServerEvent('d8-rails:removeNearestBarrier', me.x, me.y, me.z)
    else
        TriggerServerEvent('d8-rails:removeNearestTrack', me.x, me.y, me.z)
    end
end)

RegisterCommand('railstorage', function()
    local cart = findNearestMineCart()
    if not cart then
        Notify('Stand next to a mine cart to open its storage.')
        return
    end
    TriggerServerEvent('d8-rails:openCartStorage', cart.trainId, cart.carIndex)
end)

-- =============================================================================
-- Server -> Client event handlers
-- =============================================================================
-- The cab seat: Day8's AttachPlayerToObject keeps the player at Seat_Driver. A watchdog (seatCheck: when a car in this
-- game changed, and twice a second) seats the player again when the seat is lost (the car object was made again, or the
-- player drifted off it) and writes why to Player.log, so a lost seat never leaves a driver walking around while the
-- server still thinks they drive.
-- Coupling and uncoupling make every car again and give cars other numbers, or put them in another train: the driver
-- stays in the cab they sit in, which is the seat nearest to where they are (the next cab is metres away).
-- A Day8Core that keeps the objects of the cars gives them only other numbers: then the driver just stays seated.
local SEAT_RANGE = 4.0
local seatRetries, seatRetryWindow, seatMissingSince = 0, 0, nil
local seatVersion, seatSeenAt = nil, -1e9 -- of the cars when the seat was last where it should be, and when that was

-- The train and car number the cab object the player sits in has now, and the object; nil: it is not here any more.
local function sameCab()
    local me = seatHandle and GetEntityCoords(PlayerPedId())
    for _, r in ipairs(me and carsNear(me, SEAT_RANGE + BESIDE) or {}) do
        if r.object == seatHandle then return r.train, r.car, r.object end
    end
    return nil
end

local function seatCheck()
    if not seatedTrain then return end
    local now, version = GetGameTimer(), D8Rails.CarsVersion()
    if version == seatVersion and now - seatSeenAt < 500 then return end
    seatVersion = nil
    local obj = GetTrainCarObject(seatedTrain, seatedCarIdx)
    local reason
    if not obj or obj ~= seatHandle then
        local t, c, here = sameCab()
        if not here then
            if seatedMode == 'passenger' then t, c, here = findNearestPassengerCar(SEAT_RANGE)
            else t, c, here = findNearestLoco(SEAT_RANGE) end
        end
        if here then
            if t ~= seatedTrain or c ~= seatedCarIdx then
                seatLog(('cars were coupled or uncoupled: train %d car %d is train %d car %d now'):format(seatedTrain, seatedCarIdx, t, c))
                endPrediction()
                seatedTrain, seatedCarIdx = t, c
                if seatedMode == 'passenger' then
                    TriggerServerEvent('d8-rails:passengerCar', t, c)
                else
                    TriggerServerEvent('d8-rails:seatCar', t, c)
                    sendControl()
                end
            end
            obj = here
        else
            seatMissingSince = seatMissingSince or now
            if not obj then
                if now - seatMissingSince > 3000 then
                    seatLog(('train %d car %d is not shown here any more; leaving the seat'):format(seatedTrain, seatedCarIdx))
                    seatMissingSince = nil
                    if seatedMode == 'passenger' then
                        TriggerServerEvent('d8-rails:leavePassenger', nil, 'train not shown')
                    else
                        TriggerServerEvent('d8-rails:leaveCab', nil, 'train not shown')
                    end
                end
                return
            end
            if now - seatMissingSince < 500 then return end
        end
        if obj ~= seatHandle then reason = ('the car object changed (%s -> %s)'):format(tostring(seatHandle), tostring(obj)) end
    end
    seatMissingSince = nil
    if not reason then
        local seat = GetObjectChildPosition(obj, seatedSeatChild or 'Seat_Driver')
        local me = GetEntityCoords(PlayerPedId())
        if seat and me then
            local x, y, z = seat.x - me.x, seat.y - me.y, seat.z - me.z
            local d = x * x + y * y + z * z
            if d > 9 then reason = ('the player is %.1f m from the seat'):format(math.sqrt(d)) end
        end
    end
    if not reason then
        local seen = seenThirdPerson()
        if seen ~= nil then thirdPerson = seen end
        seatVersion, seatSeenAt = version, now
        return
    end
    if now - seatRetryWindow > 10000 then seatRetryWindow, seatRetries = now, 0 end
    seatRetries = seatRetries + 1
    if seatRetries > 5 then
        seatLog(reason .. '; seated again 5 times in 10 s, giving up')
        Notify('The train seat could not hold you. Press F at the car to try again.', { type = 'error' })
        if seatedMode == 'passenger' then
            TriggerServerEvent('d8-rails:leavePassenger', nil, 'seat lost: ' .. reason)
        else
            TriggerServerEvent('d8-rails:leaveCab', nil, 'seat lost: ' .. reason)
        end
        return
    end
    seatLog(reason .. '; seating again')
    local ok, err = attachSeat(obj, seatedSeatChild, seatedCarType)
    if ok then seatHandle = obj else seatLog('AttachPlayerToObject failed: ' .. tostring(err)) end
end

RegisterNetEvent('d8-rails:seat', function(trainId, carIdx, initial)
    if asked > 0 then told = { trainId, carIdx, initial } else seatSays(trainId, carIdx, initial) end
end)

function seatSays(trainId, carIdx, initial)
    if trainId then
        seatedCarIdx = tonumber(carIdx) or 1
        seatedMode = 'driver'
        seatedSeatChild = 'Seat_Driver'
        seatedCarType = (initial and initial.carType) or 'shunter'
        local obj = GetTrainCarObject(trainId, seatedCarIdx)
        local attached, attachErr = false, 'the locomotive is not shown here yet'
        if obj then attached, attachErr = attachSeat(obj, seatedSeatChild, seatedCarType) end
        if not attached and entering then DetachPlayer({ back = true }) end
        entering = nil
        if attached then
            seatHandle = obj
            seatRetries, seatRetryWindow, seatMissingSince = 0, GetGameTimer(), nil
            seatLog(('seated in train %d car %d (%s, object %s)'):format(trainId, seatedCarIdx, seatedCarType, tostring(obj)))
            if seatedTrain ~= trainId then endPrediction() end
            seatedTrain = trainId
            clearGhost()
            RailsHudSetBuild(nil)
            ctl.throttle = 0
            ctl.brake = 0
            ctl.reverse = initial and initial.reverse == true or false
            ctl.handbrake = initial and initial.handbrake == true or false
            ctl.cruiseKmh = initial and initial.cruiseKmh or false
            if initial and initial.lights ~= nil then
                applyTrainLights(trainId, initial.lights == true)
            end
            Notify('Entered ' .. D8Rails.CarLabel(seatedCarType) .. ' cab. W/S: throttle/brake, R: reverse, Space: handbrake, C: cruise, L: lights, H: horn, G: barrier, V: camera, F: exit.')
        else
            seatLog('could not seat: ' .. tostring(attachErr))
            Notify('Could not get into the cab: ' .. tostring(attachErr), { type = 'error' })
            seatedMode = nil
            TriggerServerEvent('d8-rails:leaveCab', nil, 'attach failed: ' .. tostring(attachErr))
        end
    else
        if entering then DetachPlayer({ back = true }) end
        leaveSeat(seatedTrain and RailsWreckExit(seatedTrain, GetTrainCarObject(seatedTrain, seatedCarIdx)))
    end
end

RegisterNetEvent('d8-rails:passengerSeat', function(trainId, carIdx, seatIndex, seatChild, carType)
    if not trainId then
        if seatedMode == 'passenger' then leaveSeat(RailsWreckExit(seatedTrain, GetTrainCarObject(seatedTrain, seatedCarIdx))) end
        return
    end
    seatedCarIdx = tonumber(carIdx) or 1
    seatedMode = 'passenger'
    seatedSeatChild = seatChild or 'Seat_Pass1'
    seatedCarType = carType or 'passenger'
    local obj = GetTrainCarObject(trainId, seatedCarIdx)
    local attached, attachErr = false, 'the rail car is not shown here yet'
    if obj then attached, attachErr = attachSeat(obj, seatedSeatChild, seatedCarType) end
    if attached then
        seatHandle = obj
        seatRetries, seatRetryWindow, seatMissingSince = 0, GetGameTimer(), nil
        seatedTrain = trainId
        clearGhost()
        RailsHudSetBuild(nil)
        RailsHudShowCab(nil)
        Notify(('Seated in %s (Seat %d). V: 1st/3rd person view, R: switch seat, F: exit.'):format(D8Rails.CarLabel(seatedCarType), tonumber(seatIndex) or 1))
    else
        seatedMode = nil
        Notify('Could not take a seat: ' .. tostring(attachErr), { type = 'error' })
        TriggerServerEvent('d8-rails:leavePassenger', nil, 'attach failed: ' .. tostring(attachErr))
    end
end)

-- (cars without ids: a server with an older Day8Core)
RegisterNetEvent('d8-rails:cartTip', function(trainId, carIdx, tipped)
    local obj = GetTrainCarObject(trainId, carIdx)
    if obj then
        PlayModelAnimation(obj, tipped and 'Tip' or 'Untip', { layer = 0 })
    end
end)

RegisterNetEvent('d8-rails:carPlacement', function(result)
    if type(result) ~= 'table' then return end
    carPlacement = result
    updateBuildHud()
end)

RegisterNetEvent('d8-rails:snapEnds', function(ends)
    if type(ends) == 'table' then
        lastSnapEnds = ends
    end
end)

-- Holding a track item shows its preview; anything else in hand hides it.
AddEventHandler('activeItemChanged', function(state)
    setHeldItem(state)
end)

-- Client interaction for mine cart storage.
-- The use key at the look prompt: open the cart, refuel, or enter the cab (as the prompt says).
AddEventHandler('interactionPressed', function(id)
    if id ~= 'd8rails:look' or not look then return end
    if look.use == 'storage' then
        TriggerServerEvent('d8-rails:openCartStorage', look.trainId, look.carIndex)
    elseif look.use == 'refuel' then
        TriggerServerEvent('d8-rails:refuel')
    elseif look.use == 'cab' then
        if not entering then enterCab(look.trainId, look.carIndex) end
    elseif look.use == 'passenger' then
        TriggerServerEvent('d8-rails:enterPassenger', look.trainId, look.carIndex)
    elseif look.use == 'rerail' then
        TriggerServerEvent('d8-rails:rerail', look.trainId)
    elseif look.use == 'plough' then
        TriggerServerEvent('d8-rails:plough', look.trainId, look.carIndex)
        lookAskedMs = GetGameTimer() - 1000
    elseif look.use == 'repair' then
        TriggerServerEvent('d8-rails:repair', look.trainId, look.carIndex)
        lookAskedMs = GetGameTimer() - 1000 -- and see how it is now
    end
end)

RegisterNetEvent('d8-rails:lookInfo', function(info)
    if type(info) == 'table' then
        lookInfo = info
        lookAskedMs = math.min(lookAskedMs, GetGameTimer() - 1300) -- the prompt updates on the next pass
    end
end)

-- =============================================================================
-- Main loops: throttle/brake smoothing, light sync, mine cart prompt, build ghost
-- =============================================================================
CreateThread(function()
    local moves = false
    while true do
        -- in a cab with every lever at rest half as often (not when the cars themselves have to be watched)
        Wait(seatedTrain and not moves and GetRailCarsVersion and 200 or 100)
        moves = false
        if seatedTrain then
            seatCheck()
            if seatedMode == 'driver' then
                moves = controlStep()
                RailsHudUpdateCab(ctl.reverse)
            end
        end

        -- Ghost preview of the held track item or the build mode selection.
        local entry = activeEntry()
        if complete then
            local at = GetEntityCoords(PlayerPedId())
            if not entry or GetGameTimer() - complete.atMs > 110000 or (at and #(at - complete.pos) > 60) then
                endComplete(true)
                updateBuildHud()
            end
        elseif not entry then
            if ghostHandle then clearGhost() end
        elseif entry.kind == 'car' then
            -- ask the server where the car would stand; show it there, or say why not
            local aim = carAimPoint()
            local now = GetGameTimer()
            local hdg = GetEntityHeading(PlayerPedId()) or 0
            if aim and (now - lastCarQuery) >= 250 then
                local moved = not lastCarAim or math.abs(aim.x - lastCarAim.x) + math.abs(aim.z - lastCarAim.z) > 0.25
                    or math.abs(((hdg - lastCarAim.h + 180) % 360) - 180) > 5 or lastCarAim.carType ~= entry.carType
                if moved then
                    lastCarQuery = now
                    lastCarAim = { x = aim.x, z = aim.z, h = hdg, carType = entry.carType }
                    TriggerServerEvent('d8-rails:queryCarPlacement', entry.carType, aim.x, aim.y, aim.z, hdg)
                end
            end
            local cp = carPlacement
            if cp and cp.ok and cp.carType == entry.carType then
                local pos = vector3(cp.x, cp.y, cp.z)
                if not ghostHandle or ghostModel ~= entry.model then
                    clearGhost()
                    ghostHandle = CreateObject(entry.model, pos, cp.yaw, { collision = false })
                    ghostModel = entry.model
                else
                    SetObjectPosition(ghostHandle, pos, cp.yaw)
                end
            elseif ghostHandle then
                clearGhost()
            end
        else
            local pos, yaw = getBuildTargetPos(entry)
            -- keep the build bar's ON END / WAY n of m current as the preview snaps and unsnaps
            local sig = tostring(lastSnapped) .. ':' .. snapChoice .. ':' .. snapCount .. ':' .. tostring(closingGap) .. ':' .. tostring(gapHint)
            if sig ~= hudSnapSig then
                hudSnapSig = sig
                updateBuildHud()
            end
            if pos then
                local now = GetGameTimer()
                if buildSnap and entry.kind == 'track' and (now - lastSnapQuery) >= 350 then
                    lastSnapQuery = now
                    -- free ends around the player (the server returns those within reach)
                    local me = GetEntityCoords(PlayerPedId()) or pos
                    TriggerServerEvent('d8-rails:querySnapEnds', me.x, me.y, me.z)
                end
                if not ghostHandle or ghostModel ~= entry.model then
                    clearGhost()
                    ghostHandle = CreateObject(entry.model, pos, yaw, { collision = false })
                    ghostModel = entry.model
                else
                    SetObjectPosition(ghostHandle, pos, yaw)
                end
            end
        end
    end
end)

-- Periodic check (2 Hz) for nearby mine cart storage prompt and the held item.
CreateThread(function()
    local heldPoll = 2
    while true do
        Wait(500)
        -- Fallback for the held item (the activeItemChanged event is the fast path): once a second.
        heldPoll = heldPoll + 1
        if heldPoll >= 2 and type(GetActiveItemState) == 'function' then
            heldPoll = 0
            setHeldItem(GetActiveItemState())
        end

    end
end)

-- =============================================================================
-- Look prompt: looking at a locomotive or mine cart shows what can be done with it (the game's own prompt)
-- =============================================================================
local COUPLERS = { 'Coupler_F', 'Coupler_R' }

-- The car in the line of sight within 5.5 m (its cab seat or storage point), or the one right next to the player.
-- At a coupling, up to 2 m from it, the car it belongs to: the seat of a locomotive is too far away there.
-- As long as the player stands still and every train does, it is the one it was (looked for again after ten seconds).
-- The second value: is there a car around at all?
local searched = { at = -1e9 }
local STANDS_MS = 10000
function RailsFindLookedCar()
    local ped = PlayerPedId()
    local me = GetEntityCoords(ped)
    if not me then return nil, false end
    local heading, now, was, version = GetEntityHeading(ped) or 0, GetGameTimer(), searched, D8Rails.CarsVersion()
    if version ~= was.version then was.version, was.since = version, now end
    -- (a car that only just came may not have its model yet)
    if now - was.at < STANDS_MS and now - was.since > 5000 and RailsAllStand and RailsAllStand() then
        local dx, dy, dz, turned = me.x - was.x, me.y - was.y, me.z - was.z, (heading - was.heading) % 360
        if dx * dx + dy * dy + dz * dz < 0.02 and (turned < 3 or turned > 357) then return was.car, was.any end
    end
    was.at, was.x, was.y, was.z, was.heading = now, me.x, me.y, me.z, heading
    local h = math.rad(heading)
    local hx, hz = math.sin(h), math.cos(h)
    local best, bestScore = nil, nil
    -- how far a point is, and how many degrees beside the line of sight
    local function seen(p)
        local dx, dz = p.x - me.x, p.z - me.z
        local d = math.sqrt(dx * dx + dz * dz)
        return d, d > 0.3 and math.deg(math.acos(math.max(-1, math.min(1, (dx * hx + dz * hz) / d)))) or 0
    end
    local around = carsNear(me, 5.5 + BESIDE)
    for _, r in ipairs(around) do
        local obj = r.object
        local kind = 'loco'
        local p = obj and GetObjectChildPosition(obj, 'Seat_Driver')
        if obj and not p then
            p = GetObjectChildPosition(obj, 'Seat_Gunner')
            if p then
                kind = 'turret'
            else
                p = GetObjectChildPosition(obj, 'Seat_Pass1')
                if p then
                    kind = 'passenger'
                else
                    kind = 'cargo'
                    p = GetObjectChildPosition(obj, 'Storage')
                end
            end
        end
        if p and math.abs(p.y - me.y) <= 3.0 then
            local d, angle = seen(p)
            local score = angle + d * 4
            if d <= 5.5 and (d < 1.8 or angle <= 35) and (not bestScore or score < bestScore) then
                best, bestScore = { trainId = r.train, carIndex = r.car, pos = p, kind = kind }, score
            end
        end
        for _, child in ipairs(COUPLERS) do
            local q = obj and GetObjectChildPosition(obj, child)
            if q and math.abs(q.y - me.y) <= 2.5 then
                local d, angle = seen(q)
                local score = 40 + angle + d * 4
                if d <= 2.0 and angle <= 60 and (not bestScore or score < bestScore) then
                    best, bestScore = { trainId = r.train, carIndex = r.car, pos = q, kind = kind }, score
                end
            end
        end
    end
    was.car, was.any = best, #around > 0
    return best, was.any
end

-- The key bound to a command, as the prompt shows it (Day8Core with GetKeyMapping reads the player's own binding).
local function boundKey(command, default)
    if type(GetKeyMapping) == 'function' then
        local ok, k = pcall(GetKeyMapping, command)
        if ok and type(k) == 'string' and k ~= '' then return D8Rails.KeyLabel(k) end
    end
    return D8Rails.KeyLabel(default)
end

local function hideLook()
    if lookText then RemoveInteraction('d8rails:look') end
    look, lookInfo, lookText = nil, nil, nil
end

-- Returns true when there is no car around: then the next look can wait a little longer.
function RailsUpdateLook()
    local entry = activeEntry()
    if seatedTrain or (RailsIsInTurret and RailsIsInTurret()) or RailsHudIsStorageOpen() or (entry and entry.kind ~= 'car') then
        hideLook()
        return
    end
    local target, any = RailsFindLookedCar()
    if not target then
        hideLook()
        return not any
    end
    local now = GetGameTimer()
    if not look or look.trainId ~= target.trainId or look.carIndex ~= target.carIndex then
        if lookText then RemoveInteraction('d8rails:look') end
        look, lookInfo, lookText, lookAskedMs = target, nil, nil, -1e9
    else
        look.pos = target.pos
    end
    nearbyCart = (target.kind == 'cargo' or target.kind == 'passenger' or target.kind == 'turret') and { trainId = target.trainId, carIndex = target.carIndex, pos = target.pos } or nil
    if now - lookAskedMs >= 1500 then
        lookAskedMs = now
        TriggerServerEvent('d8-rails:lookInfo', look.trainId, look.carIndex)
    end
    if not lookInfo or lookInfo.trainId ~= look.trainId or lookInfo.carIndex ~= look.carIndex then return end
    local canPickHere = heldName == nil or (heldEntry ~= nil and heldEntry.kind == 'car')
    local tool = heldName == D8Rails.Items.Plough and heldName or heldName ~= nil and heldName:find('^meleeToolRepair') ~= nil
    if look.info ~= lookInfo or look.pick ~= canPickHere or look.tool ~= tool then
        look.info, look.pick, look.tool = lookInfo, canPickHere, tool
        lookInfo.canPlough = lookInfo.noPlough and heldName == D8Rails.Items.Plough or nil
        look.text, look.use = D8Rails.LookPrompt(lookInfo, {
            cab = boundKey('d8rail_cab', keys.EnterCab or 'F'),
            couple = boundKey('d8rail_couple', keys.Couple or 'K'),
            pickup = boundKey('d8rail_remove', keys.Remove or 'MOUSE_RIGHT'),
        }, canPickHere, tool == true)
    end
    local text = look.text
    if text == '' then
        if lookText then RemoveInteraction('d8rails:look') end
        lookText = nil
        return
    end
    if text ~= lookText or not look.shownAt or math.abs(look.shownAt.x - look.pos.x) + math.abs(look.shownAt.z - look.pos.z) > 0.5 then
        AddInteraction('d8rails:look', {
            pos = { x = look.pos.x, y = look.pos.y, z = look.pos.z },
            radius = 6.0,
            text = text,
            cooldownMs = 500,
        })
        lookText = text
        look.shownAt = { x = look.pos.x, z = look.pos.z }
    end
end

CreateThread(function()
    local nothing = false
    while true do
        Wait(nothing and 500 or 200)
        nothing = RailsUpdateLook()
    end
end)

-- =============================================================================
-- Other drivers: held in their cab in this game too
-- =============================================================================
local drivers, seatedOthers = {}, {} -- entityId -> { train, car }; entityId -> the object they are held in
local moving = {} -- entityId -> another object, seen once
local seat = {}
local seatOthersAt, seatedVersion = 0, nil -- when to look again; the cars in this game at the last look

RegisterNetEvent('d8-rails:drivers', function(list)
    local me = PlayerPedId()
    drivers = {}
    for _, d in ipairs(type(list) == 'table' and list or {}) do
        if d[1] ~= me then drivers[d[1]] = { train = d[2], car = d[3], seatChild = d[4] or 'Seat_Driver' } end
    end
    seatOthersAt = 0
end)

function RailsSomeoneDrives(trainId)
    for _, d in pairs(drivers) do if d.train == trainId then return true end end
    return false
end

-- At once when someone gets in or out or a car in this game changed, else once a second: Day8Core lets go when the car
-- object or the player was gone for a moment.
function RailsSeatOthers()
    if type(SeatPlayerOnObject) ~= 'function' or not (next(drivers) or next(seatedOthers)) then return end
    local now, version = GetGameTimer(), D8Rails.CarsVersion()
    if now < seatOthersAt and version == seatedVersion then return end
    seatOthersAt, seatedVersion = now + 1000, version
    -- the same hands for everyone who watches as for the driver (Day8Core up to 0.7.217 shows the item)
    seat.hands = type(Config.CabView) == 'table' and Config.CabView.Hands == true
    for id in pairs(seatedOthers) do
        if not drivers[id] then
            SeatPlayerOnObject(id, nil)
            seatedOthers[id] = nil
        end
    end
    for id, d in pairs(drivers) do
        local obj = GetTrainCarObject(d.train, d.car)
        -- when cars are coupled or uncoupled, who drives where and which car has which number are not known in the same
        -- moment: another cab counts when it is still that one at the next look
        local before = seatedOthers[id]
        if obj and before and obj ~= before and moving[id] ~= obj then
            moving[id], obj, seatOthersAt = obj, nil, 0
        else
            moving[id] = nil
        end
        if obj then
            -- not held (the player is not here yet, or the model): again at the next look
            if SeatPlayerOnObject(id, obj, d.seatChild or 'Seat_Driver', seat) then seatedOthers[id] = obj else seatOthersAt = 0 end
        end
    end
end

CreateThread(function()
    while true do
        Wait(250)
        RailsSeatOthers()
    end
end)
