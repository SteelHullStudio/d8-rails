-- d8-rails look prompt: what a player looking at a locomotive or mine cart can do with it, and why not.
-- The client shows it in the game's own interaction prompt; the rules are the same ones the actions use.

-- A framework can decide who may drive (a licence, a job): Config.DriveCheck = { resource, export } names an export
-- called as exports[resource][export](exports[resource], source, trainId) -> true, or false and the reason to show.
-- When that resource or export is not there, everyone may drive.
function RailsDriveCheck(source, trainId)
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
        local okDrive, why = RailsDriveCheck(source, trainId)
        info.canDrive = okDrive and not info.occupied
        info.driveReason = (not okDrive) and why or nil
    end
    info.storage = car.type == 'minecart'
    info.canPickup = RailsCanPickUp(trainId, carIndex) == true
    info.derailed = live.derailed == true or nil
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
