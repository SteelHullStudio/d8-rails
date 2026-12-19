-- d8-rails client NUI bridge: cab telemetry bar, build-mode indicator and mine cart storage modal.

local storageOpen = false
local activeCart = nil

function RailsHudShowCab(data)
    SendNUIMessage({
        type = 'cabHud',
        visible = data ~= nil,
        data = data,
    })
end

function RailsHudSetBuild(state)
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
