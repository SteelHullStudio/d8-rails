-- d8-rails: trains nobody comes back for. Staff take one off the track with /railtow: its owner gets every car and all
-- the cargo back, at once or when they next join. Config.Ownership.AwayDays gives the trains of owners who stay away
-- to everybody.

local OWED = 'd8rails:owed:' -- .. steam id -> { { name, count, quality, durability, maxDurability }, ... }
local MOST = 10000           -- GiveItem gives at most this many at once

local function deliver(owner)
    local src = RailsOnline(owner)
    local list = src and GetResourceKvp(OWED .. owner)
    if type(list) ~= 'table' then return false end
    DeleteResourceKvp(OWED .. owner)
    local left = {}
    for _, it in ipairs(list) do
        local wear = (it.durability or it.maxDurability) and { durability = it.durability, maxDurability = it.maxDurability } or nil
        local count = tonumber(it.count) or 0
        while count > 0 do
            local n = math.min(count, MOST)
            if not GiveItem(src, it.name, n, (it.quality or 0) > 0 and it.quality or nil, wear) then break end
            count = count - n
        end
        if count > 0 then
            it.count = count
            left[#left + 1] = it
        end
    end
    if #left > 0 then SetResourceKvp(OWED .. owner, left) end
    if #left < #list then Notify(src, 'Your train was towed off the track: you have its cars and cargo back.', { type = 'info', seconds = 8 }) end
    return true
end

-- Takes a whole train off the track. What has no owner goes to `taker` (a player's steam id). True, or false and why.
function RailsTow(trainId, taker)
    local live = GetTrain(trainId)
    if not live or not live.cars then return false, 'That train is gone.' end
    local st = RailsState.trains[trainId]
    if (st and st.driver) or live.driver then return false, 'Someone is driving it.' end
    if math.abs(tonumber(live.speed) or 0) > 0.3 then return false, 'It is still moving.' end
    local owed, ids, stores, count = {}, {}, {}, 0
    for i, c in ipairs(live.cars) do
        local rec = c.id and RailsState.cars[c.id]
        if not rec then return false, 'This train cannot be towed.' end
        if rec.storage and RailsStoreBusy(rec.storage) then return false, 'Someone is loading or unloading it.' end
        if rec.managed then return false, 'It belongs to a depot of another resource: bring it back there.' end
        local item = D8Rails.ItemByCar[c.type]
        if not item then return false, 'It has a car that is no item.' end
        local owner = RailsIsPlayerId(rec.owner) and rec.owner or taker
        owed[owner] = owed[owner] or {}
        local list = owed[owner]
        list[#list + 1] = { name = item, count = 1 }
        for _, e in ipairs(RailsGetCartStorageItems(trainId, i) or {}) do
            list[#list + 1] = { name = e.name, count = e.count, quality = e.quality, durability = e.durability, maxDurability = e.maxDurability }
        end
        ids[i] = c.id
        if rec.storage then stores[#stores + 1] = rec.storage end
        count = count + 1
    end
    if not RailsDeleteTrainInternal(trainId) then return false, 'It could not be taken off the track.' end
    for _, sid in ipairs(stores) do
        RailsState.cartStorage[sid] = nil
        RailsSaveStore(sid)
    end
    for owner, list in pairs(owed) do
        local all = GetResourceKvp(OWED .. owner)
        all = type(all) == 'table' and all or {}
        for _, it in ipairs(list) do all[#all + 1] = it end
        SetResourceKvp(OWED .. owner, all)
    end
    RailsSaveAll(false) -- the train leaves the save together with what its owner gets
    for owner in pairs(owed) do deliver(owner) end
    return true, count
end

RegisterCommand('railtow', function(source)
    if source <= 0 then return end
    if not RailsIsStaff(source) then Notify(source, 'Only staff can tow a train.', { type = 'error' }) return end
    local best = RailsTrainBeside(source)
    if not best then Notify(source, 'Stand next to the train.', { type = 'error' }) return end
    local ok, n = RailsTow(best, GetPlayerSteamId(source))
    if not ok then Notify(source, n, { type = 'error' }) return end
    Notify(source, ('Towed %d rail car(s). The owner has them back, or gets them when they join.'):format(n), { type = 'success', seconds = 6 })
end, false)

AddEventHandler('playerSpawned', function(player)
    local id = type(player) == 'table' and player.source and GetPlayerSteamId(player.source)
    if not id then return end
    RailsState.people.seen[id] = os.time()
    RailsMarkDirty('people')
    deliver(id)
end)

-- ---- owners who stay away ----
-- Gives the cars of everybody who has not been here for Ownership.AwayDays to everybody. How many cars.
function RailsFreeAway()
    local people, now = RailsState.people, os.time()
    local days = tonumber((Config.Ownership or {}).AwayDays) or 0
    local freed, names = 0, {}
    for _, src in ipairs(GetPlayers() or {}) do
        local id = GetPlayerSteamId(src)
        if id then people.seen[id] = now end
    end
    for _, tid in ipairs(GetTrains() or {}) do
        local live, st = GetTrain(tid), RailsState.trains[tid]
        for _, c in ipairs(live and live.cars or {}) do
            local rec = RailsState.cars[c.id or 0]
            local owner = rec and not rec.managed and RailsIsPlayerId(rec.owner) and rec.owner
            if owner then
                if not people.seen[owner] then people.seen[owner] = now end -- from before this was kept: counts from now
                if days > 0 and now - people.seen[owner] > days * 86400 then
                    names[RailsOwnerName(owner)] = true
                    if st and st.owner == owner then st.owner = nil end
                    rec.owner = nil
                    freed = freed + 1
                end
            end
        end
    end
    RailsMarkDirty('people')
    if freed > 0 then
        RailsMarkDirty('trains')
        local list = {}
        for name in pairs(names) do list[#list + 1] = name end
        table.sort(list)
        RailsLog(('%d rail car(s) of %s are everybody\'s now: not here for %d days.'):format(freed, table.concat(list, ', '), days))
    end
    return freed
end

CreateThread(function()
    while not RailsState.ready do Wait(1000) end
    while true do
        RailsFreeAway()
        Wait(600000)
    end
end)
