-- d8-rails mine cart storage: persistent item storage per mine cart car,
-- cargo mass syncing via SetTrainCargo, and deposit/withdraw net events for the NUI panel.

local function ensureStorage(storageId)
    local id = storageId
    if not id or not RailsState.cartStorage[id] then
        id = 'cart_' .. tostring(RailsState.nextStorageId)
        RailsState.nextStorageId = RailsState.nextStorageId + 1
        RailsState.cartStorage[id] = { items = {} }
        RailsMarkDirty('storage')
    end
    return id, RailsState.cartStorage[id]
end

function RailsUpdateCartWeight(trainId, carIndex)
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    local store = sid and RailsState.cartStorage[sid]
    local kgPerItem = (Config.MineCart and Config.MineCart.KgPerItem) or 2.0
    local totalUnits = 0
    if store and type(store.items) == 'table' then
        for _, entry in ipairs(store.items) do
            totalUnits = totalUnits + (tonumber(entry.count) or 0)
        end
    end
    SetTrainCargo(trainId, carIndex, totalUnits * kgPerItem)
end

function RailsBindCartStorage(trainId, carIndex, existingStorageId)
    local sid = ensureStorage(existingStorageId)
    RailsState.carStorageMap[trainId] = RailsState.carStorageMap[trainId] or {}
    RailsState.carStorageMap[trainId][carIndex] = sid
    local live = RailsCar and GetTrain(trainId)
    local rec = live and live.cars and RailsCar(live.cars[carIndex])
    if rec then rec.storage = sid end
    RailsUpdateCartWeight(trainId, carIndex)
    return sid
end

function RailsGetCartStorageItems(trainId, carIndex)
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    local store = sid and RailsState.cartStorage[sid]
    return store and store.items or nil
end

function RailsSetCartStorageItems(trainId, carIndex, items)
    if type(items) ~= 'table' then return false end
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    if not sid then
        sid = RailsBindCartStorage(trainId, carIndex, nil)
    end
    RailsState.cartStorage[sid] = { items = items }
    RailsUpdateCartWeight(trainId, carIndex)
    RailsMarkDirty('storage')
    return true
end

local function validateCartAccess(source, trainId, carIndex)
    local live = GetTrain(trainId)
    if not live or not live.cars or not live.cars[carIndex] then
        return nil, 'mine cart not found'
    end
    if live.cars[carIndex].type ~= 'minecart' then
        return nil, 'this rail car has no cargo storage'
    end
    local p = GetPlayer(source)
    if not p or not p.position then return nil, 'player not found' end
    local pos = GetTrainCarPosition(trainId, carIndex)
    local range = (Config.MineCart and Config.MineCart.InteractRange) or 4.0
    if not pos or RailsDist3(p.position, pos) > (range + 1.5) then
        return nil, 'move closer to the mine cart'
    end
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    if not sid then
        sid = RailsBindCartStorage(trainId, carIndex, nil)
    end
    return RailsState.cartStorage[sid]
end

local function sendCartState(source, trainId, carIndex, store)
    GetInventory(source, function(inv)
        -- Aggregate player inventory by item name for clean deposit selection.
        local byName = {}
        local playerItems = {}
        for _, it in ipairs(inv or {}) do
            if it and it.name and (it.count or 0) > 0 then
                if not byName[it.name] then
                    byName[it.name] = { name = it.name, count = it.count, quality = it.quality or 0 }
                    playerItems[#playerItems + 1] = byName[it.name]
                else
                    byName[it.name].count = byName[it.name].count + it.count
                end
            end
        end
        table.sort(playerItems, function(a, b) return a.name < b.name end)

        TriggerClientEvent('d8-rails:cartStorageData', source, {
            trainId = trainId,
            carIndex = carIndex,
            maxSlots = (Config.MineCart and Config.MineCart.MaxSlots) or 16,
            cartItems = store.items or {},
            playerItems = playerItems,
        })
    end)
end

RegisterNetEvent('d8-rails:openCartStorage', {
    rate = 3,
    burst = 5,
    maxBytes = 128,
    args = { 'integer', 'integer' },
}, function(trainId, carIndex)
    local source = source
    local store, err = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err))
        return
    end
    sendCartState(source, trainId, carIndex, store)
end)

RegisterNetEvent('d8-rails:depositCartItem', {
    rate = 5,
    burst = 8,
    maxBytes = 256,
    args = { 'integer', 'integer', 'string', { type = 'integer', min = 1, max = 10000 } },
}, function(trainId, carIndex, itemName, count)
    local source = source
    local store, err = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err))
        return
    end

    local maxSlots = (Config.MineCart and Config.MineCart.MaxSlots) or 16
    local existingIdx = nil
    for i, entry in ipairs(store.items) do
        if entry.name == itemName then existingIdx = i; break end
    end
    if not existingIdx and #store.items >= maxSlots then
        Notify(source, 'Mine cart storage is full.')
        return
    end

    TakeItem(source, itemName, count, function(ok, reason)
        if not ok then
            Notify(source, 'Deposit failed: ' .. tostring(reason))
            return
        end
        if existingIdx then
            store.items[existingIdx].count = store.items[existingIdx].count + count
        else
            store.items[#store.items + 1] = { name = itemName, count = count, quality = 0 }
        end
        RailsUpdateCartWeight(trainId, carIndex)
        RailsMarkDirty('storage')
        sendCartState(source, trainId, carIndex, store)
    end)
end)

RegisterNetEvent('d8-rails:withdrawCartItem', {
    rate = 5,
    burst = 8,
    maxBytes = 256,
    args = { 'integer', 'integer', { type = 'integer', min = 1, max = 64 }, { type = 'integer', min = 1, max = 10000 } },
}, function(trainId, carIndex, slotIndex, count)
    local source = source
    local store, err = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err))
        return
    end

    local entry = store.items[slotIndex]
    if not entry then
        Notify(source, 'Storage slot is empty.')
        return
    end

    local take = math.min(count, entry.count)
    local ok, giveErr = GiveItem(source, entry.name, take, (entry.quality and entry.quality > 0) and entry.quality or nil)
    if not ok then
        Notify(source, 'Withdraw failed: ' .. tostring(giveErr))
        return
    end

    entry.count = entry.count - take
    if entry.count <= 0 then
        table.remove(store.items, slotIndex)
    end
    RailsUpdateCartWeight(trainId, carIndex)
    RailsMarkDirty('storage')
    sendCartState(source, trainId, carIndex, store)
end)

RegisterNetEvent('d8-rails:tipCart', {
    rate = 2,
    burst = 4,
    maxBytes = 128,
    args = { 'integer', 'integer', 'boolean' },
}, function(trainId, carIndex, tipped)
    local source = source
    local store, err = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err))
        return
    end
    TriggerClientEvent('d8-rails:cartTip', -1, trainId, carIndex, tipped == true)
end)
