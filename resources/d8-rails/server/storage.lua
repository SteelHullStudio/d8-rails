-- d8-rails mine cart storage: persistent item storage per mine cart car,
-- cargo mass syncing via SetTrainCargo, and deposit/withdraw net events for the NUI panel.

-- What is in a cart is kept in one place, under the id of its storage, each storage in a stored value of its own. A
-- resource that spawns its trains again after a restart gives fixed names (options.storageKeys): the cargo waits under
-- that name while the train is away, and nothing refers to it that could be lost or saved twice.
--
-- The game writes what a player carries only every 30 seconds, so a restart can bring a player back as they were half a
-- minute ago. What was loaded in that time is marked (pending) and is not in the cart after such a restart: the player
-- may still have it. What is unloaded leaves the save first and reaches the player when that is on the disk. So a crash
-- at any moment never doubles anything; at worst the last half minute of loading is gone.
local SETTLE_S = 35
local WRITE_MS = 2200 -- Day8Core writes stored values at most every 2 s
local KEY = 'd8rails:cart:'
local leaving = {} -- { sid, item }: on the way to a player

local function bootTime() return os.time() - math.floor((GetGameTimer() or 0) / 1000) end

local function countOf(store, name)
    local n = 0
    for _, e in ipairs(store.items) do if e.name == name and e.save ~= false then n = n + (tonumber(e.count) or 0) end end
    return n
end

local function takeOut(items, name, count)
    for i = #items, 1, -1 do
        local e = items[i]
        if count > 0 and e.name == name and e.save ~= false then
            local n = math.min(count, tonumber(e.count) or 0)
            e.count, count = e.count - n, count - n
            if e.count <= 0 then table.remove(items, i) end
        end
    end
end

local function putIn(store, item)
    for _, e in ipairs(store.items) do
        if e.name == item.name and (e.quality or 0) == (item.quality or 0) and e.save ~= false then
            e.count = e.count + item.count
            return
        end
    end
    store.items[#store.items + 1] = { name = item.name, count = item.count, quality = item.quality or 0 }
end

-- Writes one storage now (Day8Core puts it on the disk within 2 s). Items marked save = false are left out.
function RailsSaveStore(sid)
    if not Config.EnablePersistence then return end
    local store = RailsState.cartStorage[sid]
    if type(store) ~= 'table' or type(store.items) ~= 'table' then
        DeleteResourceKvp(KEY .. sid)
        return
    end
    local items, pending = {}, nil
    for _, e in ipairs(store.items) do if e.save ~= false then items[#items + 1] = e end end
    for name, p in pairs(store.pending or {}) do
        pending = pending or {}
        pending[#pending + 1] = { name = name, count = math.min(p.count, countOf(store, name)) }
    end
    if #items == 0 then DeleteResourceKvp(KEY .. sid) return end
    SetResourceKvp(KEY .. sid, { items = items, pending = pending, boot = pending and bootTime() or nil })
end

function RailsSaveStorage()
    SetResourceKvp('d8rails:storage', { nextId = RailsState.nextStorageId })
    for sid in pairs(RailsState.cartStorage) do RailsSaveStore(sid) end
end

function RailsLoadStorage()
    local old = GetResourceKvp('d8rails:storage')
    if type(old) == 'table' then
        RailsState.nextStorageId = tonumber(old.nextId) or 1
        -- until 0.1.19 all carts were in one value
        for sid, store in pairs(type(old.carts) == 'table' and old.carts or {}) do
            if type(store) == 'table' and type(store.items) == 'table' then RailsState.cartStorage[sid] = { items = store.items } end
        end
    end
    for _, key in ipairs(GetResourceKvpKeys(KEY) or {}) do
        local saved = GetResourceKvp(key)
        if type(saved) == 'table' and type(saved.items) == 'table' then
            local store = { items = saved.items }
            if type(saved.pending) == 'table' then
                -- the same server run (only this resource was started again): the players still are as they were
                local restarted = math.abs((tonumber(saved.boot) or 0) - bootTime()) > 10
                for _, p in ipairs(saved.pending) do
                    if restarted then
                        takeOut(store.items, p.name, tonumber(p.count) or 0)
                    else
                        store.pending = store.pending or {}
                        store.pending[p.name] = { count = p.count, at = GetGameTimer() }
                    end
                end
            end
            RailsState.cartStorage[key:sub(#KEY + 1)] = store
        end
    end
    if type(old) == 'table' and old.carts then RailsSaveStorage() end
end

-- What was loaded long enough ago is saved with the player by now.
function RailsSettleStorage()
    local now = GetGameTimer()
    for sid, store in pairs(RailsState.cartStorage) do
        local settled = false
        for name, p in pairs(store.pending or {}) do
            if now - p.at >= SETTLE_S * 1000 then
                store.pending[name] = nil
                settled = true
            end
        end
        if settled then
            if next(store.pending) == nil then store.pending = nil end
            RailsSaveStore(sid)
        end
    end
end

-- Whatever is on its way to a player goes back (the resource stops).
function RailsReturnLeaving()
    for _, l in ipairs(leaving) do
        local store = not l.done and RailsState.cartStorage[l.sid]
        if store then putIn(store, l.item) end
        l.done = true
    end
    leaving = {}
end

-- The storage of a cart that is gone for good, when nothing is in it.
function RailsDropStore(sid)
    local store = sid and RailsState.cartStorage[sid]
    if not store or not sid:match('^cart_') or next(store.items or {}) ~= nil then return end
    for _, l in ipairs(leaving) do if l.sid == sid and not l.done then return end end
    RailsState.cartStorage[sid] = nil
    RailsSaveStore(sid)
end

local function ensureStorage(storageId, named)
    local id = storageId
    if not id or (not RailsState.cartStorage[id] and not named) then
        id = 'cart_' .. tostring(RailsState.nextStorageId)
        RailsState.nextStorageId = RailsState.nextStorageId + 1
        RailsMarkDirty('storage')
    end
    RailsState.cartStorage[id] = RailsState.cartStorage[id] or { items = {} }
    return id, RailsState.cartStorage[id]
end

-- The storage id for a name another resource gave, or nil when a cart that is out there has it already.
function RailsStorageKey(name)
    if type(name) ~= 'string' or name == '' or #name > 80 then return nil end
    local sid = 'key:' .. name
    for id, rec in pairs(RailsState.cars or {}) do
        if rec.storage == sid and RailsCarExists(id) then
            RailsLog(('Two carts ask for the storage "%s"; the second gets an empty one.'):format(name))
            return nil
        end
    end
    return sid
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

function RailsBindCartStorage(trainId, carIndex, existingStorageId, named)
    local sid = ensureStorage(existingStorageId, named)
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
    RailsState.cartStorage[sid] = { items = items, pending = (RailsState.cartStorage[sid] or {}).pending }
    RailsUpdateCartWeight(trainId, carIndex)
    RailsSaveStore(sid)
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
    return RailsState.cartStorage[sid], nil, sid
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
    local store, err, sid = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err))
        return
    end

    local maxSlots = (Config.MineCart and Config.MineCart.MaxSlots) or 16
    local existingIdx = nil
    for i, entry in ipairs(store.items) do
        if entry.name == itemName and entry.save ~= false then existingIdx = i; break end
    end
    if not existingIdx and #store.items >= maxSlots then
        Notify(source, 'Mine cart storage is full.')
        return
    end

    TakeItem(source, itemName, count, function(ok, reason)
        -- the cart may have changed while the player's game answered
        store = RailsState.cartStorage[sid] or store
        RailsState.cartStorage[sid] = store
        if not ok then
            Notify(source, 'Deposit failed: ' .. tostring(reason))
            return
        end
        putIn(store, { name = itemName, count = count, quality = 0 })
        store.pending = store.pending or {}
        local p = store.pending[itemName]
        store.pending[itemName] = { count = (p and p.count or 0) + count, at = GetGameTimer() }
        RailsSaveStore(sid)
        if GetTrain(trainId) then RailsUpdateCartWeight(trainId, carIndex) end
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
    local store, err, sid = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err))
        return
    end

    local entry = store.items[slotIndex]
    if not entry then
        Notify(source, 'Storage slot is empty.')
        return
    end
    if entry.save == false then
        Notify(source, 'This is freight: it is unloaded where it has to go.', { type = 'error' })
        return
    end

    -- out of the cart and out of the save first, then to the player
    local take = math.min(count, entry.count)
    local out = { sid = sid, item = { name = entry.name, count = take, quality = entry.quality or 0 } }
    entry.count = entry.count - take
    if entry.count <= 0 then
        table.remove(store.items, slotIndex)
    end
    local p = store.pending and store.pending[entry.name]
    if p then p.count = math.min(p.count, countOf(store, entry.name)) end
    leaving[#leaving + 1] = out
    RailsSaveStore(sid)
    RailsUpdateCartWeight(trainId, carIndex)
    sendCartState(source, trainId, carIndex, store)

    CreateThread(function()
        if Config.EnablePersistence then Wait(WRITE_MS) end
        if out.done then return end
        out.done = true
        for i, l in ipairs(leaving) do if l == out then table.remove(leaving, i) break end end
        local quality = out.item.quality > 0 and out.item.quality or nil
        local ok, giveErr = false, 'you left'
        if GetPlayer(source) then ok, giveErr = GiveItem(source, out.item.name, out.item.count, quality) end
        if ok then return end
        RailsState.cartStorage[sid] = RailsState.cartStorage[sid] or { items = {} }
        putIn(RailsState.cartStorage[sid], out.item)
        RailsSaveStore(sid)
        for tid, smap in pairs(RailsState.carStorageMap) do
            for i, id in pairs(smap) do if id == sid and GetTrain(tid) then RailsUpdateCartWeight(tid, i) end end
        end
        if GetPlayer(source) then Notify(source, 'Withdraw failed: ' .. tostring(giveErr)) end
    end)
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
