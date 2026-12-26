-- d8-rails look prompt: what a player looking at a locomotive or mine cart can do with it, and why not.
-- The client shows it in the game's own interaction prompt; the rules are the same ones the actions use.

-- A framework can decide who may drive (a licence, a job): Config.DriveCheck = { resource, export } names an export
-- called as exports[resource][export](exports[resource], source, trainId) -> true, or false and the reason to show.
-- When that resource or export is not there, only the owner counts (owners.lua).
local function framework(source, trainId)
    local dc = Config.DriveCheck
    if type(dc) ~= 'table' or type(dc.resource) ~= 'string' or type(dc.export) ~= 'string' then return true end
    if type(GetResourceState) == 'function' and GetResourceState(dc.resource) ~= 'started' then return true end
    local ok, allowed, why = pcall(function()
        local e = exports[dc.resource]
        return e[dc.export](e, source, trainId)
    end)
    if not ok or allowed == nil then return true end
    if allowed == false then return false, why or dc.reason or 'You may not drive this train.' end
    return true
end

-- May this player drive the locomotive (carIndex; nil: the first) of a train? True, or false and why; then whose it is
-- (nil: nobody's) and whether it is the player's own.
function RailsDriveCheck(source, trainId, carIndex)
    local ok, why = framework(source, trainId)
    local live = GetTrain(trainId)
    local car = live and live.cars and carIndex and live.cars[carIndex]
    for _, c in ipairs(not car and live and live.cars or {}) do if c.loco then car = c break end end
    if not car or not RailsMayUse then return ok, why end
    local may, owner, mine = RailsMayUse(source, car, 'drive')
    if ok and not may then ok, why = false, 'This locomotive belongs to ' .. owner .. ': ask them to share it' end
    return ok, why, owner, mine
end

-- Everything the prompt needs for one car, for this player.
function RailsLookInfo(source, trainId, carIndex)
    local live = GetTrain(trainId)
    if not live or type(live.cars) ~= 'table' or not live.cars[carIndex] then return nil end
    local car = live.cars[carIndex]
    local st = RailsState.trains[trainId]
    local info = { trainId = trainId, carIndex = carIndex, kind = car.type, loco = car.loco == true }
    if info.loco then
        local driver = st and st.driver
        info.occupied = driver ~= nil and driver ~= source
        info.fuel = st and st.fuel or 0
        info.maxFuel = st and st.maxFuel or ((Config.Locomotive and Config.Locomotive.MaxFuel) or 1000)
        local okDrive, why, owner, mine = RailsDriveCheck(source, trainId, carIndex)
        info.owner, info.mine = owner, mine or nil
        info.canDrive = okDrive and not info.occupied
        info.driveReason = (not okDrive) and why or nil
    end
    info.storage = D8Rails.HasStorage(car.type)
    info.tippable = D8Rails.IsTippable(car.type) or nil
    if D8Rails.IsTurretCar(car.type) then
        info.turret = true
        local gunner = RailsHasGunner and RailsHasGunner(trainId, carIndex)
        info.turretOccupied = gunner ~= nil and gunner ~= source
    end
    if RailsSeatCount then
        local free, total = RailsSeatCount(trainId, carIndex)
        if total > 0 then
            info.freeSeats, info.totalSeats = free, total
        end
    end
    if info.storage and RailsCargoCheck then
        local may, why = RailsCargoCheck(source, car)
        info.storageReason = not may and why or nil
    end
    info.canPickup = RailsCanPickUp(trainId, carIndex, source) == true
    if not info.loco and RailsMayUse then
        local _, owner, mine = RailsMayUse(source, car, 'pickup')
        info.owner, info.mine = owner, mine or nil
    end
    info.derailed = live.derailed == true or nil
    info.wear, info.wreck = RailsWearInfo(trainId, carIndex)
    info.noPlough = info.loco and RailsPloughFits(trainId, carIndex) or nil
    local p = GetPlayer(source)
    -- at a coupling K takes it apart; next to a gap it joins the cars
    info.canUncouple = (p and p.position and RailsCouplingAt(p.position) ~= nil) or nil
    info.canCouple = not info.canUncouple and RailsCoupleCandidate(trainId) ~= nil
    return info
end

RegisterNetEvent('d8-rails:lookInfo', {
    rate = 4,
    burst = 8,
    maxBytes = 64,
    args = { 'integer', 'integer' },
}, function(trainId, carIndex)
    local source = source
    local p = GetPlayer(source)
    if not p or not p.position then return end
    -- The train may just have been picked up: GetTrainCarPosition raises an error for one that is gone.
    local live = GetTrain(trainId)
    if not live or not live.cars or not live.cars[carIndex] then return end
    local cp = GetTrainCarPosition(trainId, carIndex)
    if not cp or RailsDist3(cp, p.position) > 12.0 then return end
    local info = RailsLookInfo(source, trainId, carIndex)
    if info then TriggerClientEvent('d8-rails:lookInfo', source, info) end
end)
