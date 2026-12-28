-- d8-rails: trains nobody comes back for. Staff take one off the track with /railtow: its owner gets every car and all
-- the cargo back, at once or when they next join; a burnt-out locomotive is put beside the track, or with /railtow away
-- its owner gets the scrap of it. A plough goes back to who put it on, whoever takes its locomotive away.
-- Config.Ownership.AwayDays gives the trains of owners who stay away to everybody.

local OWED = 'd8rails:owed:' -- .. steam id -> { { name, count, quality, durability, maxDurability }, ... }
local MOST = 10000           -- GiveItem gives at most this many at once
local SCRAP = { resourceScrapIron = 500, resourceMechanicalParts = 10 } -- Config.Damage.Scrap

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
    if #left < #list then
        local cars = false
        for _, it in ipairs(list) do cars = cars or it.name ~= D8Rails.Items.Plough end
        Notify(src, cars and 'Your train was towed off the track: you have its cars and cargo back.' or 'A locomotive with your plough on it was taken away: you have the plough back.', { type = 'info', seconds = 8 })
    end
    return true
end

--- What was taken off the track goes back to whose it is: { [steam id] = { { name, count, ... }, ... } }, at once or when they
--- next join. The train leaves the save together with what they get.
function RailsGiveBack(owed)
    for owner, list in pairs(owed) do
        if #list > 0 then
            local all = GetResourceKvp(OWED .. owner)
            all = type(all) == 'table' and all or {}
            for _, it in ipairs(list) do all[#all + 1] = it end
            SetResourceKvp(OWED .. owner, all)
        end
    end
    RailsSaveAll(false)
    for owner in pairs(owed) do deliver(owner) end
end

--- These ploughs were on locomotives that are gone (rec.plough of each): who put one on has it back. One that a script put
--- there was nobody's.
function RailsPloughsBack(ploughs)
    local owed = {}
    for _, who in ipairs(ploughs) do
        if RailsIsPlayerId(who) then
            owed[who] = owed[who] or {}
            table.insert(owed[who], { name = D8Rails.Items.Plough, count = 1 })
        end
    end
    if next(owed) then RailsGiveBack(owed) end
end

--- This resource stops. A train that is not saved, such as one of a depot, does not come back: the ploughs on it do.
function RailsReturnPloughs()
    if not Config.EnablePersistence then return end
    local ploughs = {}
    for trainId, st in pairs(RailsState.trains) do
        for _, c in ipairs((GetTrain(trainId) or {}).cars or {}) do
            local rec = c.id and RailsState.cars[c.id]
            if rec and rec.plough and not RailsCarPersists(c, st) then
                ploughs[#ploughs + 1] = rec.plough
                rec.plough = nil
            end
        end
    end
    if #ploughs > 0 then RailsPloughsBack(ploughs) end
end

-- A car is gone: what was in it comes on the list of its owner in owed (without one: of `taker`), and that list is returned.
local function unload(rec, taker, owed)
    local owner = RailsIsPlayerId(rec.owner) and rec.owner or taker
    local list = owed[owner] or {}
    owed[owner] = list
    local store = rec.storage and RailsState.cartStorage[rec.storage]
    if store then
        for _, e in ipairs(store.items or {}) do
            list[#list + 1] = { name = e.name, count = e.count, quality = e.quality, durability = e.durability, maxDurability = e.maxDurability }
        end
        RailsState.cartStorage[rec.storage] = nil
        RailsSaveStore(rec.storage)
    end
    return list
end

-- Takes the cars with these ids off the track, train by train; of a wreck only what is in it comes back, and the scrap of a
-- locomotive. Counts in n how many are whole, lost and scrap. True, or false and why.
local function takeCars(ids, wrecks, taker, owed, n)
    local done = {}
    for _, id in ipairs(ids) do
        local tid, _, live
        if not done[id] then tid, _, live = RailsFindCar(id) end
        if tid then
            local gone = {}
            for i, c in ipairs(live.cars) do
                gone[i] = { rec = RailsState.cars[c.id], loco = c.loco, item = not wrecks[c.id] and D8Rails.ItemByCar[c.type] }
                done[c.id] = true
            end
            if not RailsDeleteTrainInternal(tid) then return false, 'It could not be taken off the track.' end
            for _, g in ipairs(gone) do
                local list = unload(g.rec, taker, owed)
                if g.item then
                    n.whole = n.whole + 1
                    list[#list + 1] = { name = g.item, count = 1 }
                elseif g.loco then
                    n.scrap = n.scrap + 1
                    local own = type(Config.Damage) == 'table' and Config.Damage.Scrap
                    for name, count in pairs(type(own) == 'table' and own or SCRAP) do
                        count = math.floor(tonumber(count) or 0)
                        if count > 0 then list[#list + 1] = { name = name, count = count } end
                    end
                else
                    n.lost = n.lost + 1
                end
                if g.rec.plough == true then list[#list + 1] = { name = D8Rails.Items.Plough, count = 1 } end -- it came with the locomotive
            end
        end
    end
    return true
end

-- Takes a whole train off the track. What has no owner goes to `taker` (a player's steam id). Nobody gets a whole car for a
-- wreck: a burnt-out locomotive comes to stand beside the track, as it does by itself after Damage.WreckMinutes, and of a
-- wrecked wagon only the cargo is left. away: such a locomotive goes too, and only its scrap comes back. True and { whole =
-- how many cars came back, beside = how many locomotives stand beside the track, far = how many metres the furthest is away
-- when there was no room there, lost = how many wagons are gone, scrap = how many locomotives }; or false and why.
function RailsTow(trainId, taker, away)
    local live = GetTrain(trainId)
    if not live or not live.cars then return false, 'That train is gone.' end
    local st = RailsState.trains[trainId]
    if (st and st.driver) or live.driver then return false, 'Someone is driving it.' end
    if math.abs(tonumber(live.speed) or 0) > 0.3 then return false, 'It is still moving.' end
    local ids, burnt, wrecks = {}, {}, {}
    for i, c in ipairs(live.cars) do
        local rec = c.id and RailsState.cars[c.id]
        if not rec then return false, 'This train cannot be towed.' end
        if rec.storage and RailsStoreBusy(rec.storage) then return false, 'Someone is loading or unloading it.' end
        if rec.managed then return false, 'It belongs to a depot of another resource: bring it back there.' end
        if not D8Rails.ItemByCar[c.type] then return false, 'It has a car that is no item.' end
        if RailsOnFire(c.id) then return false, 'It is on fire: wait until it has burnt out.' end
        local _, wreck = RailsWearInfo(trainId, i)
        wrecks[c.id] = wreck == true or nil
        local list = wreck and c.loco and not away and burnt or ids
        list[#list + 1] = c.id
    end
    local owed, n, ok, why = {}, { whole = 0, beside = 0, lost = 0, scrap = 0 }, true, nil
    for _, id in ipairs(burnt) do
        local rec, far, full = RailsState.cars[id], nil, nil
        ok, far, full = RailsWreckAside(id, true)
        if full then ok, far, full = RailsWreckAway(id, true) end
        if not ok then
            why = ('The burnt-out locomotive stays where it is: %s.'):format(far) .. (full and ' /railtow away takes it away as well: its owner gets the scrap of it.' or '')
            break
        end
        unload(rec, taker, owed)
        n.beside = n.beside + 1
        n.far = far and math.max(far, n.far or 0) or n.far
    end
    if ok then ok, why = takeCars(ids, wrecks, taker, owed, n) end
    RailsGiveBack(owed) -- also when something went wrong halfway: what is off the track is theirs
    if not ok then return false, why end
    return true, n
end

-- /railtow [train] [away]: the train you stand beside, or the one with this number.
RegisterCommand('railtow', function(source, args)
    if source <= 0 then return end
    if not RailsIsStaff(source) then Notify(source, 'Only staff can tow a train.', { type = 'error' }) return end
    local number, away = tonumber(args[1]), false
    for _, word in ipairs(args) do away = away or tostring(word):lower() == 'away' end
    local best = number or RailsTrainBeside(source)
    if not best then Notify(source, 'Stand next to the train.', { type = 'error' }) return end
    local ok, n = RailsTow(best, GetPlayerSteamId(source), away)
    if not ok then Notify(source, n, { type = 'error', seconds = 8 }) return end
    local said = {}
    if n.whole > 0 then said[1] = ('Towed %d rail car(s). The owner has them back, or gets them when they join.'):format(n.whole) end
    if n.beside > 0 then
        said[#said + 1] = (n.beside == 1 and 'The burnt-out locomotive stands' or n.beside .. ' burnt-out locomotives stand')
            .. (n.far and (' on open ground now, %d m away.'):format(n.far) or ' beside the track now.')
    end
    if n.scrap > 0 then said[#said + 1] = ('Of %d burnt-out locomotive(s) the owner gets the scrap.'):format(n.scrap) end
    if n.lost > 0 then said[#said + 1] = ('Of %d wrecked wagon(s) only the cargo is back.'):format(n.lost) end
    Notify(source, table.concat(said, ' '), { type = 'success', seconds = 8 })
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
