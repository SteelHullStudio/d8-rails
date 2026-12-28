-- d8-rails mine cart storage: persistent item storage per mine cart car,
-- cargo mass syncing via SetTrainCargo, and deposit/withdraw net events for the NUI panel.

-- What is in a cart is kept in one place, under the id of its storage, each storage in a stored value of its own. A
-- resource that spawns its trains again after a restart gives fixed names (options.storageKeys): the cargo waits under
-- that name while the train is away, and nothing refers to it that could be lost or saved twice.
--
-- The game writes what a player carries only every 30 seconds, so a restart can bring a player back as they were half a
-- minute ago. What was loaded in that time is marked (pending) and is not in the cart after such a restart: the player
-- may still have it. A player who leaves has it no longer: their game tells what they carry when it goes. What is unloaded
-- leaves the save first and reaches the player when that is on the disk. So a crash of the server at any moment never
-- doubles anything; at worst the last half minute of loading is gone.
local SETTLE_S = 35
local WRITE_MS = 2200 -- Day8Core writes stored values at most every 2 s
local KEY = 'd8rails:cart:'
local leaving = {} -- { sid, item }: on the way to a player
local arriving = {} -- { sid, kinds }: taken from a player, not in the cart yet

local function bootTime() return os.time() - math.floor((GetGameTimer() or 0) / 1000) end

-- Items are kept apart by quality (0: an item that has none) and by wear: durability is what is left before it breaks,
-- maxDurability what repairs left of the maximum, both 0-1 as Day8 tells them; nil: not known, or it does not wear.
local function kindKey(e)
    return ('%s|%d|%s|%s'):format(e.name, e.quality or 0, tostring(e.durability), tostring(e.maxDurability))
end

-- What waits is kept apart by who loaded it too.
local function waitKey(item, who) return kindKey(item) .. '|' .. tostring(who or '') end

local function same(e, item) return e.save ~= false and e.name == item.name and kindKey(e) == kindKey(item) end

local function newItem(name, count, like)
    return { name = name, count = count, quality = like.quality or 0, durability = like.durability, maxDurability = like.maxDurability }
end

local function countOf(store, item)
    local n = 0
    for _, e in ipairs(store.items) do if same(e, item) then n = n + (tonumber(e.count) or 0) end end
    return n
end

local function takeOut(items, item, count)
    for i = #items, 1, -1 do
        local e = items[i]
        if count > 0 and same(e, item) then
            local n = math.min(count, tonumber(e.count) or 0)
            e.count, count = e.count - n, count - n
            if e.count <= 0 then table.remove(items, i) end
        end
    end
end

local function putIn(store, item)
    for _, e in ipairs(store.items) do
        if same(e, item) then
            e.count = e.count + item.count
            return
        end
    end
    store.items[#store.items + 1] = newItem(item.name, item.count, item)
end

-- Writes one storage. Items marked save = false are left out.
local function writeStore(sid)
    local store = RailsState.cartStorage[sid]
    if type(store) ~= 'table' or type(store.items) ~= 'table' then
        DeleteResourceKvp(KEY .. sid)
        return
    end
    local items, pending = {}, nil
    for _, e in ipairs(store.items) do if e.save ~= false then items[#items + 1] = e end end
    for _, p in pairs(store.pending or {}) do
        pending = pending or {}
        pending[#pending + 1] = newItem(p.name, math.min(p.count, countOf(store, p)), p)
        pending[#pending].by = p.by
    end
    if #items == 0 then DeleteResourceKvp(KEY .. sid) return end
    SetResourceKvp(KEY .. sid, { items = items, pending = pending, boot = pending and bootTime() or nil })
end

-- Storages that goods went between since they were last written (RailsMoveGoods). They are written together: Day8Core puts
-- everything of this resource on the disk in one go, so after a crash all of them are from the same moment. One of them
-- alone would show goods in both, or in neither.
local linked = {}

-- Writes one storage now (Day8Core puts it on the disk within 2 s), and with it what goods went between.
function RailsSaveStore(sid)
    if not Config.EnablePersistence then linked = {} return end
    local list = linked
    linked = {}
    list[sid] = true
    for id in pairs(list) do writeStore(id) end
end

-- Writes what goods went between, if there is anything.
function RailsSaveMoved()
    local sid = next(linked)
    if sid then RailsSaveStore(sid) end
end

local function hasKind(store, item)
    for _, e in ipairs(store.items) do if same(e, item) then return true end end
    return false
end

-- What a player loaded so short ago that they may have it again after a crash (pending) keeps that mark where it goes.
-- total: how many there were before n of them left.
local function carryPending(from, to, item, n, total)
    local open = 0
    for _, p in pairs(from.pending or {}) do if kindKey(p) == kindKey(item) then open = open + p.count end end
    local rest = n - math.max(0, total - open) -- what is settled goes first
    if rest <= 0 then return end
    for k, p in pairs(from.pending) do
        if rest > 0 and kindKey(p) == kindKey(item) then
            local m = math.min(rest, p.count)
            p.count, rest = p.count - m, rest - m
            if p.count <= 0 then from.pending[k] = nil end
            to.pending = to.pending or {}
            local q = to.pending[k]
            local waiting = newItem(p.name, (q and q.count or 0) + m, p)
            waiting.at, waiting.by = math.max(p.at, q and q.at or p.at), p.by
            to.pending[k] = waiting
        end
    end
    if next(from.pending) == nil then from.pending = nil end
end

-- Moves at most `count` items from one storage to another that has room for `slots` kinds: at once, nothing is on its way
-- in between. Freight of another resource (save = false) stays. Returns how many went, and of what: { [name] = count }.
function RailsMoveGoods(from, to, count, slots)
    local a, b = RailsState.cartStorage[from], RailsState.cartStorage[to]
    local moved, what = 0, {}
    if from == to or not a or not b then return moved, what end
    local i = 1
    while i <= #a.items and moved < count do
        local e = a.items[i]
        local n = e.save ~= false and math.min(count - moved, tonumber(e.count) or 0) or 0
        if n > 0 and (hasKind(b, e) or #b.items < slots) then
            local total = countOf(a, e)
            e.count = e.count - n
            putIn(b, newItem(e.name, n, e))
            carryPending(a, b, e, n, total)
            moved, what[e.name] = moved + n, (what[e.name] or 0) + n
        end
        if e.save ~= false and (tonumber(e.count) or 0) <= 0 then table.remove(a.items, i) else i = i + 1 end
    end
    if moved > 0 then linked[from], linked[to] = true, true end
    return moved, what
end

-- For scripts: puts items into a storage with room for `slots` kinds, and takes them out by name. Both return how many.
function RailsStoreAdd(sid, item, slots)
    local store = RailsState.cartStorage[sid]
    local count = math.floor(tonumber(item.count) or 0)
    if not store or count < 1 or type(item.name) ~= 'string' then return 0 end
    if not hasKind(store, item) and #store.items >= slots then return 0 end
    putIn(store, newItem(item.name, count, item))
    RailsSaveStore(sid)
    return count
end

function RailsStoreTake(sid, name, count)
    local store, taken = RailsState.cartStorage[sid], 0
    for i = #(store and store.items or {}), 1, -1 do
        local e = store.items[i]
        if e.name == name and e.save ~= false and taken < count then
            local n = math.min(count - taken, tonumber(e.count) or 0)
            taken = taken + n
            takeOut(store.items, e, n)
        end
    end
    if taken > 0 then RailsSaveStore(sid) end
    return taken
end

-- How many items lie in a storage, and how many kinds.
function RailsStoreSize(sid)
    local store, n = RailsState.cartStorage[sid], 0
    for _, e in ipairs(store and store.items or {}) do n = n + (tonumber(e.count) or 0) end
    return n, store and #store.items or 0
end

function RailsSaveStorage()
    linked = {}
    SetResourceKvp('d8rails:storage', { nextId = RailsState.nextStorageId })
    for sid in pairs(RailsState.cartStorage) do writeStore(sid) end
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
                        takeOut(store.items, p, tonumber(p.count) or 0)
                    else
                        store.pending = store.pending or {}
                        local again = newItem(p.name, p.count, p)
                        again.at, again.by = GetGameTimer(), p.by
                        store.pending[waitKey(p, p.by)] = again
                    end
                end
            end
            RailsState.cartStorage[key:sub(#KEY + 1)] = store
        end
    end
    if type(old) == 'table' and old.carts then RailsSaveStorage() end
end

-- What was loaded long enough ago is saved with the player by now, and so is all that player `who` loaded.
function RailsSettleStorage(who)
    local now = GetGameTimer()
    for sid, store in pairs(RailsState.cartStorage) do
        local settled = false
        if store.pending then
            for name, p in pairs(store.pending) do
                if (who and p.by == who) or now - p.at >= SETTLE_S * 1000 then
                    store.pending[name] = nil
                    settled = true
                end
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
    for _, a in ipairs(arriving) do a.arrive(a.kinds) end
    arriving = {}
end

-- Items are on their way between this storage and a player at this moment.
function RailsStoreBusy(sid)
    for _, l in ipairs(leaving) do if l.sid == sid and not l.done then return true end end
    for _, a in ipairs(arriving) do if a.sid == sid then return true end end
    return false
end

--- Is there anything in this storage?
function RailsStoreHolds(sid)
    local store = sid and RailsState.cartStorage[sid]
    return store ~= nil and next(store.items or {}) ~= nil
end

-- The storage of a cart that is gone for good, when nothing is in it.
function RailsDropStore(sid)
    local store = sid and RailsState.cartStorage[sid]
    if not store or not sid:match('^cart_') or next(store.items or {}) ~= nil then return end
    if RailsStoreBusy(sid) then return end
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
        return nil, 'rail car not found'
    end
    local car = live.cars[carIndex]
    if not D8Rails.HasStorage(car.type) then
        return nil, 'this rail car has no cargo storage'
    end
    local p = GetPlayer(source)
    if not p or not p.position then return nil, 'player not found' end
    local pos = GetTrainCarPosition(trainId, carIndex)
    local range = (Config.MineCart and Config.MineCart.InteractRange) or 4.5
    local extra = math.max(1.5, ((D8Rails.CarDef(car.type) or {}).length or 4) * 0.45)
    if not pos or RailsDist3(p.position, pos) > (range + extra) then
        return nil, 'move closer to the ' .. D8Rails.CarLabel(car.type)
    end
    if RailsCargoCheck then
        local may, why = RailsCargoCheck(source, car)
        if not may then return nil, why end
    end
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    if not sid then
        sid = RailsBindCartStorage(trainId, carIndex, nil)
    end
    return RailsState.cartStorage[sid], nil, sid, car.type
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
        if (it.quality or 0) > 0 and not it.mods then
            for _ = 1, it.count do if #out < count then out[#out + 1] = it.quality end end
        end
    end
    return out
end

-- For a Day8Core whose TakeItem does not tell which ones it took: what is missing afterwards are those. (Not simply the first ones: the game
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

-- What `count` of an item will probably be, to see whether it fits: one entry for each that has quality or wear.
local function firstKinds(inv, name, count)
    local out = {}
    for _, it in ipairs(stacksOf(inv, name)) do
        if not it.mods and ((it.quality or 0) > 0 or it.durability) then
            for _ = 1, it.count do if #out < count then out[#out + 1] = newItem(name, 1, it) end end
        end
    end
    return out
end

-- What a player carries, one line for each item, as the page shows it.
function RailsPlayerItems(inv)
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
                byName[it.name].durability = it.durability
            else
                byName[it.name].count = byName[it.name].count + it.count
                byName[it.name].durability = nil -- several: not one number
            end
        end
    end
    table.sort(playerItems, function(a, b) return a.name < b.name end)
    return playerItems
end

local function sendCartState(source, trainId, carIndex, store)
    GetInventory(source, function(inv)
        local live = GetTrain(trainId)
        local car = live and live.cars and live.cars[carIndex]
        local carType = car and car.type or 'minecart'
        local rec = RailsCar and RailsCar(car)
        local playerItems = RailsPlayerItems(inv)

        TriggerClientEvent('d8-rails:cartStorageData', source, {
            trainId = trainId,
            carIndex = carIndex,
            carType = carType,
            title = string.upper(D8Rails.CarLabel(carType)) .. ' STORAGE',
            tippable = D8Rails.IsTippable(carType),
            maxSlots = D8Rails.StorageSlots(carType),
            cartItems = store.items or {},
            playerItems = playerItems,
            tipped = D8Rails.IsTippable(carType) and rec and rec.tipped == true or false,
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
        Notify(source, tostring(err), { type = 'error' })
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

-- The server may stop right after somebody left (a world of your own does so 20 seconds after you quit): what they loaded
-- stays in the cart then. When it is the server that goes down first, they may come back as they were half a minute ago.
AddEventHandler('playerDropped', function(player, reason)
    if type(player) ~= 'table' or not player.source then return end
    depositing[player.source] = nil
    if reason ~= 'shutdown' then RailsSettleStorage(player.source) end
end)

-- A cart as a place to load and unload: its storage, its room, and what has to be done when that changed.
local function cartPlace(trainId, carIndex, sid, carType)
    local label = D8Rails.CarLabel(carType)
    return {
        sid = sid,
        slots = D8Rails.StorageSlots(carType),
        full = label .. ' storage is full.',
        changed = function() if GetTrain(trainId) then RailsUpdateCartWeight(trainId, carIndex) end end,
        show = function(source) sendCartState(source, trainId, carIndex, RailsState.cartStorage[sid]) end,
    }
end

local function deposit(source, place, itemName, count)
    local sid = place.sid
    local function fail(why)
        if GetPlayer(source) then Notify(source, why) end
        depositDone(source)
    end
    if not GetPlayer(source) then return depositDone(source) end
    GetInventory(source, function(before)
        if type(before) ~= 'table' then return fail('Deposit failed: your game did not answer, try again.') end
        local store = RailsState.cartStorage[sid] or { items = {} }
        -- a slot for each quality and wear that is not in the cart yet
        local new, seen = 0, {}
        local kinds = firstKinds(before, itemName, count)
        for _, k in ipairs(#kinds > 0 and kinds or { newItem(itemName, 1, {}) }) do
            if not seen[kindKey(k)] then
                seen[kindKey(k)] = true
                local there = false
                for _, e in ipairs(store.items) do if same(e, k) then there = true break end end
                if not there then new = new + 1 end
            end
        end
        if new > 0 and #store.items + new > place.slots then return fail(place.full) end
        TakeItem(source, itemName, count, function(ok, reason, taken)
            if not ok then return fail('Deposit failed: ' .. tostring(reason)) end
            local one = { sid = sid, kinds = kinds }
            function one.arrive(list)
                -- the cart may have changed while the player's game answered
                local cart = RailsState.cartStorage[sid] or { items = {} }
                RailsState.cartStorage[sid] = cart
                cart.pending = cart.pending or {}
                local rest = count
                local function add(item)
                    putIn(cart, item)
                    local key = waitKey(item, source)
                    local p = cart.pending[key]
                    local waiting = newItem(itemName, (p and p.count or 0) + item.count, item)
                    waiting.at, waiting.by = GetGameTimer(), source
                    cart.pending[key] = waiting
                    rest = rest - item.count
                end
                for _, k in ipairs(list) do add(newItem(itemName, k.count, k)) end
                if rest > 0 then add(newItem(itemName, rest, {})) end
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
                place.changed()
                if GetPlayer(source) then place.show(source) end
                depositDone(source)
            end
            arriving[#arriving + 1] = one
            if type(taken) == 'table' then return arrived(taken) end -- Day8Core told what it took
            if #kinds == 0 or not GetPlayer(source) then return arrived(kinds) end
            GetInventory(source, function(after)
                local list = {}
                for i, q in ipairs(takenQualities(before, after, itemName, count)) do list[i] = newItem(itemName, 1, { quality = q }) end
                arrived(list)
            end)
        end)
    end)
end

-- Takes items from a player and puts them in a storage. One after the other for each player, or the qualities get mixed up.
function RailsDeposit(source, place, itemName, count)
    local queue = depositing[source]
    if queue and #queue >= 8 then return end
    local function start() deposit(source, place, itemName, count) end
    if queue then queue[#queue + 1] = start return end
    depositing[source] = {}
    start()
end

RegisterNetEvent('d8-rails:depositCartItem', {
    rate = 5,
    burst = 8,
    maxBytes = 256,
    args = { 'integer', 'integer', 'string', { type = 'integer', min = 1, max = 10000 } },
}, function(trainId, carIndex, itemName, count)
    local source = source
    local store, err, sid, carType = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err), { type = 'error' })
        return
    end
    RailsDeposit(source, cartPlace(trainId, carIndex, sid, carType), itemName, count)
end)

-- Gives a player items out of a storage.
function RailsWithdraw(source, place, slotIndex, count)
    local sid = place.sid
    local store = RailsState.cartStorage[sid]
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
    local out = { sid = sid, item = newItem(entry.name, take, entry) }
    entry.count = entry.count - take
    if entry.count <= 0 then
        table.remove(store.items, slotIndex)
    end
    for _, p in pairs(store.pending or {}) do
        if same(entry, p) then p.count = math.min(p.count, countOf(store, entry)) end
    end
    leaving[#leaving + 1] = out
    RailsSaveStore(sid)
    place.changed()
    place.show(source)

    CreateThread(function()
        if Config.EnablePersistence then Wait(WRITE_MS) end
        if out.done then return end
        out.done = true
        for i, l in ipairs(leaving) do if l == out then table.remove(leaving, i) break end end
        local quality = out.item.quality > 0 and out.item.quality or nil
        local ok, giveErr = false, 'you left'
        local wear = nil
        if out.item.durability or out.item.maxDurability then
            wear = { durability = out.item.durability, maxDurability = out.item.maxDurability }
        end
        -- items with quality or wear do not stack: one by one
        local each = (quality or wear) and 1 or out.item.count
        while out.item.count > 0 and GetPlayer(source) do
            ok, giveErr = GiveItem(source, out.item.name, each, quality, wear)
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
end

RegisterNetEvent('d8-rails:withdrawCartItem', {
    rate = 5,
    burst = 8,
    maxBytes = 256,
    args = { 'integer', 'integer', { type = 'integer', min = 1, max = 64 }, { type = 'integer', min = 1, max = 10000 } },
}, function(trainId, carIndex, slotIndex, count)
    local source = source
    local store, err, sid, carType = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err), { type = 'error' })
        return
    end
    RailsWithdraw(source, cartPlace(trainId, carIndex, sid, carType), slotIndex, count)
end)

RegisterNetEvent('d8-rails:tipCart', {
    rate = 2,
    burst = 4,
    maxBytes = 128,
    args = { 'integer', 'integer', 'boolean' },
}, function(trainId, carIndex, tipped)
    local source = source
    local store, err, _, carType = validateCartAccess(source, trainId, carIndex)
    if not store then
        Notify(source, tostring(err), { type = 'error' })
        return
    end
    if not D8Rails.IsTippable(carType) then return end
    -- kept with the car: who comes later sees it so too
    local live = GetTrain(trainId)
    local rec = RailsCar and RailsCar(live and live.cars and live.cars[carIndex])
    if not rec or not RailsFxNow then
        TriggerClientEvent('d8-rails:cartTip', -1, trainId, carIndex, tipped == true)
        return
    end
    if (rec.tipped == true) == tipped then return end
    rec.tipped = tipped or nil
    if RailsState.trains[trainId] then
        RailsFxNow(trainId)
    else -- a train another resource made: its state goes to nobody
        TriggerClientEvent('d8-rails:cartTip', -1, trainId, carIndex, tipped)
    end
    RailsMarkDirty('trains')
end)
