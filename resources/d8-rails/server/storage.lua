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
local arriving = {} -- { sid, items }: taken from a player, not in the cart yet

local function bootTime() return os.time() - math.floor((GetGameTimer() or 0) / 1000) end

-- Items with quality are kept apart by it (quality 0: an item that has none).
local function same(e, name, quality) return e.name == name and (e.quality or 0) == (quality or 0) and e.save ~= false end

local function countOf(store, name, quality)
    local n = 0
    for _, e in ipairs(store.items) do if same(e, name, quality) then n = n + (tonumber(e.count) or 0) end end
    return n
end

local function takeOut(items, name, quality, count)
    for i = #items, 1, -1 do
        local e = items[i]
        if count > 0 and same(e, name, quality) then
            local n = math.min(count, tonumber(e.count) or 0)
            e.count, count = e.count - n, count - n
            if e.count <= 0 then table.remove(items, i) end
        end
    end
end

local function pendingKey(name, quality) return name .. '|' .. (quality or 0) end

local function putIn(store, item)
    for _, e in ipairs(store.items) do
        if same(e, item.name, item.quality) then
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
    for _, p in pairs(store.pending or {}) do
        pending = pending or {}
        pending[#pending + 1] = { name = p.name, quality = p.quality, count = math.min(p.count, countOf(store, p.name, p.quality)) }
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
                        takeOut(store.items, p.name, p.quality, tonumber(p.count) or 0)
                    else
                        store.pending = store.pending or {}
                        store.pending[pendingKey(p.name, p.quality)] = { name = p.name, quality = p.quality, count = p.count, at = GetGameTimer() }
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
    for _, a in ipairs(arriving) do a.arrive(a.items) end
    arriving = {}
end

-- The storage of a cart that is gone for good, when nothing is in it.
function RailsDropStore(sid)
    local store = sid and RailsState.cartStorage[sid]
    if not store or not sid:match('^cart_') or next(store.items or {}) ~= nil then return end
    for _, l in ipairs(leaving) do if l.sid == sid and not l.done then return end end
    for _, a in ipairs(arriving) do if a.sid == sid then return end end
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

-- The stacks of an item in the order the game takes them: the bag first, then the toolbelt, each from the first slot.
local function stacksOf(inv, name)
    local list = {}
    for _, it in ipairs(inv or {}) do
        if it and it.name == name and (it.count or 0) > 0 then list[#list + 1] = it end
    end
    table.sort(list, function(a, b)
        if a.where ~= b.where then return a.where == 'bag' end
        return (a.slot or 0) < (b.slot or 0)
    end)
    return list
end

-- The qualities of the first `count` of an item, one number each; empty when the item has no quality.
local function firstQualities(inv, name, count)
    local out = {}
    for _, it in ipairs(stacksOf(inv, name)) do
        if (it.quality or 0) > 0 then
            for _ = 1, it.count do if #out < count then out[#out + 1] = it.quality end end
        end
    end
    return out
end

-- TakeItem does not tell which ones it took: what is missing afterwards are those. (Not simply the first ones: the game
-- skips items with mods on them, and the list does not say which have them.) When it does not add up, because the player
-- dropped or picked one up meanwhile, the lower quality counts, so that nobody gets a better one out than went in.
local function takenQualities(before, after, name, count)
    local guess = firstQualities(before, name, count)
    if type(after) ~= 'table' or #guess == 0 then return guess end
    local left, gone = {}, {}
    for _, it in ipairs(stacksOf(after, name)) do left[it.quality or 0] = (left[it.quality or 0] or 0) + it.count end
    for _, it in ipairs(stacksOf(before, name)) do
        for _ = 1, it.count do
            local q = it.quality or 0
            if (left[q] or 0) > 0 then left[q] = left[q] - 1 else gone[#gone + 1] = q end
        end
    end
    table.sort(gone)
    if #gone == count then return gone end
    table.sort(guess)
    local out = {}
    for i = 1, #guess do out[i] = math.max(1, math.min(guess[i], gone[i] or guess[i])) end
    return out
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
                    if (it.quality or 0) > 0 then -- which goes first, and what there is
                        local shown, seen = {}, {}
                        for _, s in ipairs(stacksOf(inv, it.name)) do
                            if not seen[s.quality] then seen[s.quality] = true shown[#shown + 1] = s.quality end
                        end
                        byName[it.name].quality, byName[it.name].qualities = shown[1], shown
                    end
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

local depositing = {} -- source -> what waits until the deposit before it is done

local function depositDone(source)
    local queue = depositing[source]
    local nextOne = queue and queue[1]
    if nextOne then table.remove(queue, 1) end -- on an empty list it is an error in Day8
    if nextOne then nextOne() else depositing[source] = nil end
end
AddEventHandler('playerDropped', function(player)
    if type(player) == 'table' and player.source then depositing[player.source] = nil end
end)

local function deposit(source, trainId, carIndex, itemName, count, sid)
    local function fail(why)
        if GetPlayer(source) then Notify(source, why) end
        depositDone(source)
    end
    if not GetPlayer(source) then return depositDone(source) end
    GetInventory(source, function(before)
        if type(before) ~= 'table' then return fail('Deposit failed: your game did not answer, try again.') end
        local store = RailsState.cartStorage[sid] or { items = {} }
        -- a slot for each quality that is not in the cart yet
        local new, seen = 0, {}
        local qualities = firstQualities(before, itemName, count)
        for _, q in ipairs(#qualities > 0 and qualities or { 0 }) do
            if not seen[q] then
                seen[q] = true
                local there = false
                for _, e in ipairs(store.items) do if same(e, itemName, q) then there = true break end end
                if not there then new = new + 1 end
            end
        end
        if new > 0 and #store.items + new > ((Config.MineCart and Config.MineCart.MaxSlots) or 16) then
            return fail('Mine cart storage is full.')
        end
        TakeItem(source, itemName, count, function(ok, reason)
            if not ok then return fail('Deposit failed: ' .. tostring(reason)) end
            local one = { sid = sid, items = qualities }
            function one.arrive(list)
                -- the cart may have changed while the player's game answered
                local cart = RailsState.cartStorage[sid] or { items = {} }
                RailsState.cartStorage[sid] = cart
                cart.pending = cart.pending or {}
                local function add(quality, n)
                    putIn(cart, { name = itemName, count = n, quality = quality })
                    local key = pendingKey(itemName, quality)
                    local p = cart.pending[key]
                    cart.pending[key] = { name = itemName, quality = quality, count = (p and p.count or 0) + n, at = GetGameTimer() }
                end
                for _, q in ipairs(list) do add(q, 1) end
                if count > #list then add(0, count - #list) end
                RailsSaveStore(sid)
            end
            local function arrived(list)
                for i, a in ipairs(arriving) do
                    if a == one then
                        table.remove(arriving, i)
                        one.arrive(list)
                        break
                    end
                end
                if GetTrain(trainId) then RailsUpdateCartWeight(trainId, carIndex) end
                if GetPlayer(source) then sendCartState(source, trainId, carIndex, RailsState.cartStorage[sid]) end
                depositDone(source)
            end
            arriving[#arriving + 1] = one
            if #qualities == 0 or not GetPlayer(source) then return arrived(qualities) end
            GetInventory(source, function(after) arrived(takenQualities(before, after, itemName, count)) end)
        end)
    end)
end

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

    local queue = depositing[source]
    if queue and #queue >= 8 then return end
    local function start() deposit(source, trainId, carIndex, itemName, count, sid) end
    if queue then queue[#queue + 1] = start return end -- one after the other, or the qualities get mixed up
    depositing[source] = {}
    start()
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
    local p = store.pending and store.pending[pendingKey(entry.name, entry.quality)]
    if p then p.count = math.min(p.count, countOf(store, entry.name, entry.quality)) end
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
        -- items with quality do not stack: one by one
        local each = quality and 1 or out.item.count
        while out.item.count > 0 and GetPlayer(source) do
            ok, giveErr = GiveItem(source, out.item.name, each, quality)
            if not ok then break end
            out.item.count = out.item.count - each
        end
        if out.item.count <= 0 then return end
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
