-- d8-rails client NUI bridge: cab telemetry bar, build-mode indicator and mine cart storage modal.

local storageOpen = false
local activeCart = nil

-- The cab bar. What only the server knows (fuel, lights) comes from there; speed and controls are those of the train as
-- this game shows it, where Day8Core can tell (GetTrain in client scripts), so the bar goes along with the train.
local told = nil
local cabShown, cabSentAt = nil, 0
local reverser = nil -- as the driver has set it
local REPEAT_MS = 5000 -- the same again now and then, for a page that was not there yet

local function whole(v) return math.floor((tonumber(v) or 0) + 0.5) end

-- Brings the bar up to date (ten times a second in a cab). The page only hears of it when it would look different: every
-- change makes it paint, and painting takes from the frame rate.
function RailsHudUpdateCab(reverse)
    if reverse ~= nil then reverser = reverse == true end
    if not told then return end
    if reverser ~= nil then reverse = reverser else reverse = told.reverse == true end
    local live = type(GetTrain) == 'function' and GetTrain(told.trainId) or nil
    local d = live or told
    local kmh, cruise = math.abs(d.speedKmh or 0), (tonumber(d.cruiseKmh or 0) or 0) > 0 and d.cruiseKmh or false
    local full = (told.maxFuel or 0) > 0 and (told.fuel or 0) / told.maxFuel or 0
    local minutes = tonumber(told.fuelMinutes)
    local sig = ('%d|%d|%d|%d|%s|%s|%s|%s|%s|%s|%s'):format(told.trainId or 0, whole(kmh), whole((d.throttle or 0) * 100),
        whole((d.brake or 0) * 100), tostring(reverse), tostring(d.handbrake), cruise and whole(cruise) or '-',
        whole(full * 100), minutes and (minutes < 1 and '<1' or whole(minutes)) or '-', tostring(told.lights),
        tostring(d.derailed or told.derailed))
    local now = GetGameTimer()
    if sig == cabShown and now - cabSentAt < REPEAT_MS then return end
    cabShown, cabSentAt = sig, now
    SendNUIMessage({
        type = 'cabHud',
        visible = true,
        data = {
            trainId = told.trainId, speedKmh = kmh, throttle = d.throttle or 0, brake = d.brake or 0,
            reverse = reverse, handbrake = d.handbrake == true, cruiseKmh = cruise,
            fuel = told.fuel, maxFuel = told.maxFuel, fuelMinutes = told.fuelMinutes, lights = told.lights,
            derailed = d.derailed == true or told.derailed == true, cars = told.cars,
        },
    })
end

-- What the server says about the train driven here; nil: not in a cab any more.
function RailsHudShowCab(data)
    told = data
    if data then return RailsHudUpdateCab() end
    cabShown, reverser = nil, nil
    SendNUIMessage({ type = 'cabHud', visible = false })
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
    activeCart = { trainId = payload.trainId, carIndex = payload.carIndex }
    SetNuiFocus(true, true)
    SendNUIMessage({
        type = 'storage',
        visible = true,
        data = payload,
    })
end)

RegisterNUICallback('closeStorage', function(_, cb)
    RailsHudCloseStorage()
    if cb then cb({ ok = true }) end
end)

RegisterNUICallback('deposit', function(data, cb)
    if activeCart and type(data) == 'table' and type(data.item) == 'string' then
        local count = math.floor(tonumber(data.count) or 1)
        if count > 0 then
            TriggerServerEvent('d8-rails:depositCartItem', activeCart.trainId, activeCart.carIndex, data.item, count)
        end
    end
    if cb then cb({ ok = true }) end
end)

RegisterNUICallback('withdraw', function(data, cb)
    if activeCart and type(data) == 'table' then
        local slot = math.floor(tonumber(data.slot) or 0)
        local count = math.floor(tonumber(data.count) or 1)
        if slot > 0 and count > 0 then
            TriggerServerEvent('d8-rails:withdrawCartItem', activeCart.trainId, activeCart.carIndex, slot, count)
        end
    end
    if cb then cb({ ok = true }) end
end)

RegisterNUICallback('tipCart', function(data, cb)
    if activeCart and type(data) == 'table' then
        TriggerServerEvent('d8-rails:tipCart', activeCart.trainId, activeCart.carIndex, data.tipped == true)
    end
    if cb then cb({ ok = true }) end
end)
