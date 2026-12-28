-- d8-rails client NUI bridge: cab telemetry bar, build-mode indicator and mine cart storage modal.

local storageOpen = false
local activeCart = nil -- of which the page is open: { trainId, carIndex }, or { station = id }

-- The cab bar. What only the server knows (fuel, lights) comes from there; speed and controls are those of the train as
-- this game shows it, where Day8Core can tell (D8Rails.Motion), so the bar goes along with the train.
local told = nil
local toldLook = '' -- what of that shows
local last = {} -- what the bar was worked out from the last time
local shown, shownAt = {}, nil -- the numbers on the bar, and when the page got them; nil: no bar
local reverser = nil -- as the driver has set it
local REPEAT_MS = 5000 -- the same again now and then, for a page that was not there yet
-- From this speed on the bar warns: past the top speed of every engine, a second or two before the train leaves the rails; 0: never.
local TOO_FAST = (function()
    local ph = D8Rails.Config and D8Rails.Config.Physics or Config and Config.Physics or {}
    if ph.Derail == false then return 0 end
    local off = tonumber(ph.DerailKmh) or 81
    return off > 0 and off - 0.8 or 0
end)()

-- Brings the bar up to date (some times a second in a cab). The page only hears of it when it would look different: every
-- change makes it paint, and painting takes from the frame rate.
function RailsHudUpdateCab(reverse)
    if reverse ~= nil then reverser = reverse == true end
    if not told then return end
    if reverser ~= nil then reverse = reverser else reverse = told.reverse == true end
    local kmh, throttle, brake, cruise, _, handbrake, derailed = D8Rails.Motion(told.trainId)
    if derailed and RailsSlideKmh then kmh = RailsSlideKmh(told.trainId) or kmh end -- beside its rails it still goes
    if not kmh then
        kmh, throttle, brake, cruise, handbrake, derailed = told.speedKmh or 0, told.throttle or 0, told.brake or 0,
            tonumber(told.cruiseKmh or 0) or 0, told.handbrake == true, false
    end
    local now, l, s = GetGameTimer(), last, shown
    local again = not shownAt or now - shownAt >= REPEAT_MS
    if not again and kmh == l.kmh and throttle == l.throttle and brake == l.brake and reverse == s.reverse and s.look == toldLook
        and cruise == l.cruise and handbrake == s.handbrake and derailed == s.derailed then return end
    l.kmh, l.throttle, l.brake, l.cruise = kmh, throttle, brake, cruise
    if kmh < 0 then kmh = -kmh end
    -- as whole numbers on the bar
    local v, t, b, c = kmh + 0.5, throttle * 100 + 0.5, brake * 100 + 0.5, cruise + 0.5
    v, t, b, c = v - v % 1, t - t % 1, b - b % 1, c - c % 1
    -- faster than what comes allows (a number: how fast that is), or past what the engine can do: downhill, and close to
    -- leaving the rails
    local slow, fast = told.slow, false
    if derailed then fast = false elseif slow and kmh > slow then fast = slow elseif TOO_FAST > 0 and kmh >= TOO_FAST then fast = true end
    if not again and s.v == v and s.t == t and s.b == b and s.c == c and s.look == toldLook
        and s.reverse == reverse and s.handbrake == handbrake and s.derailed == derailed and s.fast == fast then return end
    s.fast, s.v, s.t, s.b, s.c, s.look, s.reverse, s.handbrake, s.derailed = fast, v, t, b, c, toldLook, reverse, handbrake, derailed
    shownAt = now
    SendNUIMessage({
        type = 'cabHud',
        visible = true,
        data = {
            trainId = told.trainId, speedKmh = kmh, throttle = throttle, brake = brake,
            reverse = reverse, handbrake = handbrake, cruiseKmh = cruise > 0 and cruise or false,
            fuel = told.fuel, maxFuel = told.maxFuel, fuelMinutes = told.fuelMinutes, lights = told.lights, health = told.health,
            derailed = derailed or told.derailed == true, tooFast = fast, cars = told.cars,
        },
    })
end

-- What the server says about the train driven here; nil: not in a cab any more.
function RailsHudShowCab(data)
    told = data
    if data then
        local lights = RailsExpected(data.trainId, 'l') -- the driver just switched them
        if lights ~= nil then data.lights = lights end
        local full = (told.maxFuel or 0) > 0 and (told.fuel or 0) / told.maxFuel or 0
        local minutes = tonumber(told.fuelMinutes)
        toldLook = ('%d|%.0f|%s|%s|%s|%s'):format(told.trainId or 0, full * 100,
            minutes and (minutes < 1 and '<1' or ('%.0f'):format(minutes)) or '-', tostring(told.lights) .. tostring(told.health), tostring(told.derailed), tostring(told.slow))
        return RailsHudUpdateCab()
    end
    shownAt, reverser = nil, nil
    SendNUIMessage({ type = 'cabHud', visible = false })
end

-- The lamps of the train driven here were switched.
function RailsHudLights(trainId, on)
    if not told or told.trainId ~= trainId or told.lights == on then return end
    told.lights = on
    RailsHudShowCab(told)
end

-- The tank of the train driven here is empty.
function RailsHudOutOfFuel() return told ~= nil and told.fuel ~= nil and told.fuel <= 0 end

local buildShown, buildSentAt = nil, 0

function RailsHudSetBuild(state)
    local parts = {}
    for k, v in pairs(state or {}) do parts[#parts + 1] = k .. '=' .. tostring(v) end
    table.sort(parts)
    local sig, now = state and table.concat(parts, '|') or 'off', GetGameTimer()
    if sig == buildShown and (not state or now - buildSentAt < REPEAT_MS) then return end
    buildShown, buildSentAt = sig, now
    SendNUIMessage({
        type = 'buildHud',
        visible = state ~= nil,
        data = state,
    })
end

function RailsHudCloseStorage()
    if not storageOpen then return end
    if activeCart and activeCart.station then TriggerServerEvent('d8-rails:stationClose') end
    if activeCart and activeCart.slidingDoors and activeCart.trainId and activeCart.carIndex then
        local obj = GetTrainCarObject(activeCart.trainId, activeCart.carIndex)
        if obj then
            PlayModelAnimation(obj, 'DoorL_Close', { layer = 1 })
            PlayModelAnimation(obj, 'DoorR_Close', { layer = 1 })
        end
    end
    storageOpen = false
    activeCart = nil
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'storage', visible = false })
end

function RailsHudIsStorageOpen()
    return storageOpen
end

RegisterNetEvent('d8-rails:hud', function(data)
    RailsHudShowCab(data)
end)

RegisterNetEvent('d8-rails:cartStorageData', function(payload)
    if type(payload) ~= 'table' then return end
    storageOpen = true
    local def = D8Rails.CarDef(payload.carType)
    local sliding = def ~= nil and def.slidingDoors == true
    activeCart = { trainId = payload.trainId, carIndex = payload.carIndex, slidingDoors = sliding }
    if sliding then
        local obj = GetTrainCarObject(payload.trainId, payload.carIndex)
        if obj then
            PlayModelAnimation(obj, 'DoorL_Open', { layer = 1 })
            PlayModelAnimation(obj, 'DoorR_Open', { layer = 1 })
        end
    end
    -- what this game shows is newer than the server's word when the player just pressed the button; where it does not know
    -- (a train of another resource) the server's word counts
    if payload.tippable == false then
        payload.tipped = false
    else
        local tipped = RailsTipped(payload.trainId, payload.carIndex)
        if tipped ~= nil then payload.tipped = tipped end
    end
    activeCart.tipped = payload.tipped
    SetNuiFocus(true, true)
    SendNUIMessage({
        type = 'storage',
        visible = true,
        data = payload,
    })
end)

-- The storage of a station: the same page. Without what the player carries it only brings an open page up to date.
RegisterNetEvent('d8-rails:stationData', function(payload)
    if type(payload) ~= 'table' then return end
    local open = storageOpen and activeCart and activeCart.station == payload.station
    if not open then
        if not payload.playerItems then return end
        storageOpen = true
        activeCart = { station = payload.station }
        SetNuiFocus(true, true)
    end
    SendNUIMessage({ type = 'storage', visible = true, data = payload })
end)

RegisterNUICallback('stationMove', function(data, cb)
    if activeCart and activeCart.station and type(data) == 'table' and tonumber(data.car) then
        TriggerServerEvent('d8-rails:stationMove', activeCart.station, math.floor(tonumber(data.car)), data.load == true)
    end
    if cb then cb({ ok = true }) end
end)

RegisterNUICallback('stationLever', function(data, cb)
    if activeCart and activeCart.station and type(data) == 'table' and type(data.mode) == 'string' then
        TriggerServerEvent('d8-rails:stationLever', activeCart.station, data.mode)
    end
    if cb then cb({ ok = true }) end
end)

-- A cart of this train was tipped or put back, by whoever: the button of the open page says the other thing now.
function RailsHudTipped(trainId)
    if not storageOpen or not activeCart or activeCart.trainId ~= trainId then return end
    local tipped = RailsTipped(trainId, activeCart.carIndex)
    if tipped == nil or tipped == activeCart.tipped then return end
    activeCart.tipped = tipped
    SendNUIMessage({ type = 'cartTipped', tipped = tipped })
end

RegisterNUICallback('closeStorage', function(_, cb)
    RailsHudCloseStorage()
    if cb then cb({ ok = true }) end
end)

RegisterNUICallback('deposit', function(data, cb)
    if activeCart and type(data) == 'table' and type(data.item) == 'string' then
        local count = math.floor(tonumber(data.count) or 1)
        if count > 0 and activeCart.station then
            TriggerServerEvent('d8-rails:stationDeposit', activeCart.station, data.item, count)
        elseif count > 0 then
            TriggerServerEvent('d8-rails:depositCartItem', activeCart.trainId, activeCart.carIndex, data.item, count)
        end
    end
    if cb then cb({ ok = true }) end
end)

RegisterNUICallback('withdraw', function(data, cb)
    if activeCart and type(data) == 'table' then
        local slot = math.floor(tonumber(data.slot) or 0)
        local count = math.floor(tonumber(data.count) or 1)
        if slot > 0 and count > 0 and activeCart.station then
            TriggerServerEvent('d8-rails:stationWithdraw', activeCart.station, slot, count)
        elseif slot > 0 and count > 0 then
            TriggerServerEvent('d8-rails:withdrawCartItem', activeCart.trainId, activeCart.carIndex, slot, count)
        end
    end
    if cb then cb({ ok = true }) end
end)

RegisterNUICallback('tipCart', function(data, cb)
    if activeCart and activeCart.trainId and type(data) == 'table' then
        TriggerServerEvent('d8-rails:tipCart', activeCart.trainId, activeCart.carIndex, data.tipped == true)
        RailsExpectTip(activeCart.trainId, activeCart.carIndex, data.tipped == true)
    end
    if cb then cb({ ok = true }) end
end)
