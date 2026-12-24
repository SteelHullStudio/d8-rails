-- d8-rails freight at a station: which carts stand there, loading and unloading them at once or by the lever, and the page of
-- the storage. Goods go in steps of a second; between two steps nothing is on its way, so a cart that leaves, is taken up or
-- coupled only ends the loading. What a cart weighs is told to the train once, when its loading ends: SetTrainCargo sends the
-- train to every game near it.

local S = D8Rails.Stations
local here = {} -- station id -> { [train id] = true }: what stopped there
local work = {} -- station id -> { done = { [car id] = true }, car, moved, what, carts, items }: the lever is at work
local viewers = {} -- source -> id of the station whose page is open
local running = false

local function setting(name, default)
    local v = type(Config.Stations) == 'table' and tonumber(Config.Stations[name])
    return v or default
end

local function atRest(train)
    local kmh, _, _, _, _, _, derailed = D8Rails.Motion(train)
    return kmh ~= nil and math.abs(kmh) < 0.3 and not derailed
end

-- The cars of these trains that stand along the platform, in order: { train, index, car, z }.
local function carsAt(st, trains)
    local plan, out = S.Plan(st.kind), {}
    if not plan then return out end
    local mid = S.Middle(st, 0, 0, plan.length / 2)
    for train in pairs(trains) do
        -- far away by its first car (at most 9 m each): no need to look at all of them
        local first = GetTrainCarPosition(train, 1)
        local near = first and RailsDist3(first, mid) < plan.length + 9 * (select(8, D8Rails.Motion(train)) or 1)
        local live = near and GetTrain(train) or nil
        for i, car in ipairs(live and live.cars or {}) do
            local pos = GetTrainCarPosition(train, i)
            if pos then
                local x, y, z = S.Local(st, pos)
                if math.abs(x) < 1.2 and math.abs(y - D8Rails.RailTop) < 1.5 and z > -0.5 and z < plan.length - 0.5 then
                    out[#out + 1] = { train = train, index = i, car = car, z = z }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.z < b.z end)
    return out
end

-- Is there a car of any train along this platform?
function RailsTrainsAt(st)
    local all = {}
    for _, train in ipairs(GetTrains() or {}) do all[train] = true end
    return #carsAt(st, all) > 0
end

local function storeOf(c)
    local map = RailsState.carStorageMap[c.train]
    return map and map[c.index] or (D8Rails.HasStorage(c.car.type) and RailsBindCartStorage(c.train, c.index, nil)) or nil
end

local function cartSlots(carType) return D8Rails.StorageSlots(carType or 'minecart') end

-- The cargo cars of the platform for the page.
local function cartList(source, st)
    local out = {}
    for _, c in ipairs(carsAt(st, here[st.id] or {})) do
        if D8Rails.HasStorage(c.car.type) and atRest(c.train) then
            local items, kinds = RailsStoreSize(storeOf(c))
            out[#out + 1] = { id = c.car.id, items = items, kinds = kinds, slots = cartSlots(c.car.type), may = RailsCargoCheck(source, c.car) == true }
        end
    end
    return out
end

local function showGoods(source, st, inv)
    local store = RailsState.cartStorage[RailsStationStore(st)] or { items = {} }
    TriggerClientEvent('d8-rails:stationData', source, {
        station = st.id, name = st.name, lever = st.mode, maxSlots = RailsStationSlots(st), cartItems = store.items,
        playerItems = inv and RailsPlayerItems(inv) or nil, carts = cartList(source, st),
    })
end

-- Everybody who has the page of this station open sees the new goods (but: the one who gets them anyway).
local function refresh(st, but)
    for src, id in pairs(viewers) do if id == st.id and src ~= but then showGoods(src, st) end end
end

local function weigh(c) RailsUpdateCartWeight(c.train, c.index) end

local function whereIs(carId)
    for _, train in ipairs(GetTrains() or {}) do
        local live = GetTrain(train)
        for i, car in ipairs(live and live.cars or {}) do if car.id == carId then return { train = train, index = i, car = car } end end
    end
    return nil
end

-- The lever is done with a cart, or the cart is gone from the platform.
local function finish(st, w)
    if not w.car then return end
    local id, c = w.car, whereIs(w.car)
    w.done[id], w.car = true, nil
    if w.moved <= 0 then return end
    if c then weigh(c) end
    w.carts, w.items = w.carts + 1, w.items + w.moved
    TriggerEvent('d8-rails:goodsMoved', st.id, id, st.mode, w.moved, w.what)
    w.moved, w.what = 0, {}
end

local function finished(st, w)
    finish(st, w)
    work[st.id] = nil
    if w.items <= 0 then return end
    local text = ('%s: %d items %s %d cart%s.'):format(st.name, w.items, w.mode == 'load' and 'loaded into' or 'unloaded from', w.carts, w.carts == 1 and '' or 's')
    local told = {}
    for train in pairs(here[st.id] or {}) do
        local driver = RailsState.trains[train] and RailsState.trains[train].driver
        if driver and GetPlayer(driver) then told[driver] = true end
    end
    local by = RailsOnline(st.by)
    local p = by and GetPlayer(by)
    if p and p.position and RailsDist3(p.position, S.Middle(st, 0, 0, 7)) < 60 then told[by] = true end
    for src in pairs(told) do Notify(src, text, { type = 'success', seconds = 5 }) end
end

-- So many seconds of loading at one station.
local function step(st, seconds)
    local w = work[st.id]
    if st.mode == 'off' then return finished(st, w) end
    local sid, left = RailsStationStore(st), math.max(1, math.floor(setting('ItemsPerSecond', 25) * seconds + 0.5))
    local cars, inHand = carsAt(st, here[st.id] or {}), false
    for _, c in ipairs(cars) do if c.car.id == w.car and atRest(c.train) then inHand = true end end
    if w.car and not inHand then finish(st, w) end
    local moved = false
    for _, c in ipairs(cars) do
        if left <= 0 then break end
        if D8Rails.HasStorage(c.car.type) and c.car.id and not w.done[c.car.id] and (w.car == nil or w.car == c.car.id) and atRest(c.train) then
            local cart = storeOf(c)
            local n, what = 0, {}
            if cart and RailsCargoCheckFor(st.by, c.car) then
                if st.mode == 'load' then
                    local most, room = setting('MaxPerCart', 1000), left
                    if most > 0 then room = math.min(left, most - (RailsStoreSize(cart))) end
                    if room > 0 then n, what = RailsMoveGoods(sid, cart, room, cartSlots(c.car.type)) end
                else
                    n, what = RailsMoveGoods(cart, sid, left, RailsStationSlots(st))
                end
            end
            w.car = c.car.id
            if n > 0 then
                moved, left, w.moved = true, left - n, w.moved + n
                for name, k in pairs(what) do w.what[name] = (w.what[name] or 0) + k end
            end
            if left > 0 then finish(st, w) end -- nothing more goes: the next cart
        end
    end
    if moved then refresh(st) else finished(st, w) end
end

local run

-- The lever may have something to do here: a train stopped, somebody threw it, goods came.
local function begin(st)
    if st.mode == 'off' or not here[st.id] then return end
    if work[st.id] and work[st.id].mode ~= st.mode then finished(st, work[st.id]) end
    work[st.id] = work[st.id] or { done = {}, mode = st.mode, moved = 0, what = {}, carts = 0, items = 0 }
    work[st.id].done = {}
    run()
end

local function arrive(st, train)
    if here[st.id] and here[st.id][train] then return end
    here[st.id] = here[st.id] or {}
    here[st.id][train] = true
    TriggerEvent('d8-rails:trainAtStation', train, st.id)
end

local function leave(st, train)
    here[st.id][train] = nil
    if next(here[st.id]) == nil then here[st.id] = nil end
    TriggerEvent('d8-rails:trainLeftStation', train, st.id)
end

-- Runs only while a train stands at a station.
run = function()
    if running then return end
    running = true
    CreateThread(function()
        local last = GetGameTimer()
        while next(here) ~= nil or next(work) ~= nil do
            Wait(next(work) ~= nil and 1000 or 3000)
            local now, ids = GetGameTimer(), {}
            for id in pairs(work) do ids[#ids + 1] = id end
            for _, id in ipairs(ids) do
                local st = RailsState.stations[id]
                if st then step(st, math.min(3, (now - last) / 1000)) else work[id] = nil end
            end
            last = now
            ids = {}
            for id in pairs(here) do ids[#ids + 1] = id end
            for _, id in ipairs(ids) do
                local st, gone = RailsState.stations[id], {}
                for train in pairs(here[id]) do
                    if not st or not atRest(train) and #carsAt(st, { [train] = true }) == 0 then gone[#gone + 1] = train end
                end
                for _, train in ipairs(gone) do if st then leave(st, train) elseif here[id] then here[id] = nil end end
            end
        end
        running = false
    end)
end

local function lookAt(st, train)
    if #carsAt(st, { [train] = true }) == 0 then return end
    arrive(st, train)
    begin(st)
    run()
end

-- Every train there is at this station, or at all of them: after the start, and when somebody asks for it.
function RailsFreightLook(st)
    for _, train in ipairs(GetTrains() or {}) do if atRest(train) then lookAt(st, train) end end
    begin(st)
end

function RailsFreightLookAll()
    if next(RailsState.stations) == nil then return end
    for _, train in ipairs(GetTrains() or {}) do
        if atRest(train) then for _, st in pairs(RailsState.stations) do lookAt(st, train) end end
    end
end

AddEventHandler('trainStopped', function(train)
    if next(RailsState.stations) == nil then return end
    for _, st in pairs(RailsState.stations) do lookAt(st, train) end
end)

exports('GetStationCarts', function(id)
    local st, out = RailsState.stations[tonumber(id)], {}
    for i, c in ipairs(st and carsAt(st, here[st.id] or {}) or {}) do
        out[i] = { train = c.train, car = c.index, id = c.car.id, type = c.car.type, items = c.car.type == 'minecart' and (RailsStoreSize(storeOf(c))) or nil }
    end
    return out
end)

-- ---- the lever and the page ------------------------------------------------------------------------------------------

-- The station a player may use now: near enough and allowed. Or nil, and it was told to them why.
local function allowed(source, id, what)
    local st = RailsState.stations[id]
    local p, plan = GetPlayer(source), st and S.Plan(st.kind)
    local at = plan and plan.points[what]
    if not st or not p or not p.position or not at then return nil end
    if RailsDist3(p.position, S.Middle(st, at[1], at[2], at[3])) > 5 then Notify(source, 'Move closer.', { type = 'error' }) return nil end
    local may, why = RailsStationCheck(source, st)
    if not may then Notify(source, why, { type = 'error', seconds = 6 }) return nil end
    return st
end

local function open(source, st)
    viewers[source] = st.id
    if RailsFreightLook then RailsFreightLook(st) end
    GetInventory(source, function(inv) if viewers[source] == st.id then showGoods(source, st, inv or {}) end end)
end

local NEXT = { off = 'load', load = 'unload', unload = 'off' }
local SAYS = { off = 'The lever is off.', load = 'The lever loads the carts that stand here.', unload = 'The lever unloads the carts that stand here.' }

AddEventHandler('interactionPressed', function(player, id)
    local n, what = tostring(id):match('^d8rails:st:(%d+):(%a+)$')
    if not n then return end
    local st = allowed(player.source, tonumber(n), what)
    if not st then return end
    if what == 'storage' then return open(player.source, st) end
    RailsSetLever(st, NEXT[st.mode] or 'off', GetPlayerSteamId(player.source))
    Notify(player.source, SAYS[st.mode], { seconds = 3 })
end)

-- The storage of a station as a place to load and unload by hand.
local function placeOf(st)
    return {
        sid = RailsStationStore(st), slots = RailsStationSlots(st), full = 'The storage of the station is full.',
        changed = function() if RailsState.stations[st.id] then begin(st) end end,
        show = function(source)
            refresh(st, source)
            if viewers[source] == st.id then GetInventory(source, function(inv) showGoods(source, st, inv or {}) end) end
        end,
    }
end

RegisterNetEvent('d8-rails:stationDeposit', { rate = 5, burst = 8, maxBytes = 256, args = { 'integer', 'string', { type = 'integer', min = 1, max = 10000 } } }, function(id, item, count)
    local source = source
    local st = allowed(source, id, 'storage')
    if st then RailsDeposit(source, placeOf(st), item, count) end
end)

RegisterNetEvent('d8-rails:stationWithdraw', { rate = 5, burst = 8, maxBytes = 256, args = { 'integer', { type = 'integer', min = 1, max = 64 }, { type = 'integer', min = 1, max = 10000 } } }, function(id, slot, count)
    local source = source
    local st = allowed(source, id, 'storage')
    if st then RailsWithdraw(source, placeOf(st), slot, count) end
end)

-- By hand, everything at once: between the storage and one cart that stands here.
RegisterNetEvent('d8-rails:stationMove', { rate = 3, burst = 5, maxBytes = 128, args = { 'integer', 'integer', 'boolean' } }, function(id, carId, load)
    local source = source
    local st = allowed(source, id, 'storage')
    if not st then return end
    local cart = nil
    for _, c in ipairs(carsAt(st, here[st.id] or {})) do if c.car.id == carId and c.car.type == 'minecart' and atRest(c.train) then cart = c end end
    if not cart then
        Notify(source, 'That cart does not stand here any more.', { type = 'error' })
        return refresh(st)
    end
    local may, why = RailsCargoCheck(source, cart.car)
    if not may then return Notify(source, why, { type = 'error', seconds = 6 }) end
    local sid, cartSid = RailsStationStore(st), storeOf(cart)
    local n, what
    if load then n, what = RailsMoveGoods(sid, cartSid, math.huge, cartSlots()) else n, what = RailsMoveGoods(cartSid, sid, math.huge, RailsStationSlots(st)) end
    if n > 0 then
        RailsSaveMoved()
        weigh(cart)
        TriggerEvent('d8-rails:goodsMoved', st.id, carId, load and 'load' or 'unload', n, what)
    end
    Notify(source, n > 0 and ('%d items %s.'):format(n, load and 'loaded' or 'unloaded') or (load and 'Nothing goes into this cart: the storage is empty or the cart is full.' or 'Nothing comes out of this cart: it is empty or the storage is full.'), { seconds = 4 })
    refresh(st)
end)

RegisterNetEvent('d8-rails:stationLever', { rate = 2, burst = 4, maxBytes = 64, args = { 'integer', 'string' } }, function(id, mode)
    local source = source
    local st = allowed(source, id, 'storage')
    if not st or not RailsSetLever(st, mode, GetPlayerSteamId(source)) then return end
    refresh(st)
end)

RegisterNetEvent('d8-rails:stationClose', { rate = 2, burst = 4, maxBytes = 32 }, function() viewers[source] = nil end)

AddEventHandler('playerDropped', function(player)
    local src = type(player) == 'table' and player.source or player
    if src then viewers[src] = nil end
end)
