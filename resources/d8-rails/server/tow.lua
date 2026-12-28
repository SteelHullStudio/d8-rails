-- d8-rails: trains nobody comes back for. Staff take one off the track with /railtow: its owner gets every car and all
-- the cargo back, at once or when they next join; a burnt-out locomotive is put beside the track, or with /railtow away
-- its owner gets the scrap of it. A plough goes back to who put it on, whoever takes its locomotive away. All of that goes
-- into their bag (client/back.lua); what does not fit is kept for them, and /railback asks for it again.
-- Config.Ownership.AwayDays gives the trains of owners who stay away to everybody.

-- What is somebody's and not in their bag yet: { { name, count, quality, durability, maxDurability }, ... } under their
-- steam id, and in ':2', ':3' ... when it is long: Day8Core keeps at most 64 KB under one name.
local OWED = 'd8rails:owed:'
local LENT = 'd8rails:lent:' -- .. car id -> who put the plough on it, of cars that are not in the save
local ROWS = 200             -- so many under one name, and so many to a player's game at once
local MOST = 10000           -- GiveItem gives at most this many at once
local SCRAP = { resourceScrapIron = 500, resourceMechanicalParts = 10 } -- Config.Damage.Scrap

local here, dead = {}, {}    -- source -> true: their game can put it in the bag; they are dead, until they are back
local told = {}              -- source -> how many things they know to be kept for them
local ways = {}              -- steam id -> what is on its way to their bag: { src, number, rows, from, full, cars, laid, ... }
local number = math.floor(os.time()) -- of the last one that went: each has its own, also after a restart (os.time has a fraction here)
local lent = {}              -- car id -> what is kept of it under LENT

local function partOf(owner, n) return OWED .. owner .. (n > 1 and ':' .. n or '') end

local function waiting(owner)
    local list, n, part = {}, 1, GetResourceKvp(partOf(owner, 1))
    while type(part) == 'table' do
        for _, it in ipairs(part) do list[#list + 1] = it end
        n = n + 1
        part = GetResourceKvp(partOf(owner, n))
    end
    return list
end

local function keep(owner, list)
    local n = 1
    for from = 1, #list, ROWS do
        local part = {}
        for i = from, math.min(from + ROWS - 1, #list) do part[#part + 1] = list[i] end
        SetResourceKvp(partOf(owner, n), part)
        n = n + 1
    end
    while GetResourceKvp(partOf(owner, n)) ~= nil do
        DeleteResourceKvp(partOf(owner, n))
        n = n + 1
    end
end

local function onFoot(src)
    return not (GetPlayerVehicle(src) or RailsState.driverToTrain[src] or RailsState.passengers[src] or RailsState.gunners[src])
end

-- A game puts new things in its bag, but cannot say how worn one is: those lie at the feet of who they are for.
local function isWorn(it) return (tonumber(it.durability) or 1) < 1 or (tonumber(it.maxDurability) or 1) < 1 end

-- Lays so many of something at somebody's feet. How many lie there.
local function lay(src, it, count)
    local wear = (it.durability or it.maxDurability) and { durability = it.durability, maxDurability = it.maxDurability } or nil
    local done = 0
    while done < count do
        local n = isWorn(it) and 1 or math.min(count - done, MOST)
        if not GiveItem(src, it.name, n, (it.quality or 0) > 0 and it.quality or nil, wear) then break end
        done = done + n
    end
    return done
end

-- The next part of the list, to who it is for.
local function send(src, owner, way, list)
    number = number + 1
    way.number, way.rows = number, {}
    for i = way.from, math.min(way.from + ROWS - 1, #list) do
        local it = list[i]
        way.rows[#way.rows + 1] = { name = it.name, count = it.count, quality = it.quality or 0, worn = isWorn(it) or nil }
    end
    ways[owner] = way
    TriggerClientEvent('d8-rails:back', src, way.number, way.rows)
end

-- What waits for this player goes to their game, which puts in the bag what fits and answers how much that was
-- (d8-rails:gotBack). Only then it is off the list, so a full bag, a car they drive or a crash costs them nothing. asked:
-- they want to hear of it, also when nothing changed.
local function deliver(owner, asked)
    local src = RailsOnline(owner)
    if not src or not here[src] or dead[src] then return false end
    local way = ways[owner]
    if way then
        way.asked = way.asked or asked
        TriggerClientEvent('d8-rails:back', src, way.number, way.rows) -- not answered yet: the same one again
        return true
    end
    local list = waiting(owner)
    if #list > 0 then send(src, owner, { src = src, from = 1, full = 0, asked = asked }, list) end
    return #list > 0
end

-- All of it went by: what they hear.
local function tell(src, way)
    if not way.went and (way.full == 0 or way.full == told[src] and not way.asked) then return end
    told[src] = way.full
    local text = way.cars and 'Your train was towed off the track' or 'A locomotive with your plough on it was taken away'
    if way.full == 0 then
        text = text .. (way.cars and ': you have its cars and cargo back.' or ': you have the plough back.')
    else
        text = ('%s. %s kept for you: %s and type /railback.'):format(text, way.full == 1 and '1 thing is' or way.full .. ' things are', way.rides and 'get out, make room in your bag' or 'make room in your bag')
    end
    if way.laid then text = text .. ' What is worn lies at your feet.' end
    Notify(src, text, { type = way.full == 0 and 'info' or 'warning', seconds = way.full == 0 and 8 or 12 })
end

RegisterNetEvent('d8-rails:gotBack', { rate = 10, burst = 40, maxBytes = 4096, args = { 'integer', { type = 'table', max = ROWS } } }, function(which, got)
    local src = source
    local owner = GetPlayerSteamId(src)
    local way = owner and ways[owner]
    if not way or way.number ~= which then return end
    ways[owner] = nil
    local list, left, after, foot = waiting(owner), {}, 1, onFoot(src)
    for i, it in ipairs(list) do
        local row = way.rows[i - way.from + 1]
        if row then
            local said = tonumber(got[i - way.from + 1]) or 0
            local n = said >= 1 and math.floor(math.min(said, row.count)) or 0
            if row.worn and n > 0 then
                n, way.rides = foot and lay(src, it, n) or 0, way.rides or not foot
                way.laid = way.laid or n > 0
            end
            it.count = it.count - n
            way.went = way.went or n > 0
            way.cars = way.cars or it.name ~= D8Rails.Items.Plough
            if said >= 0 then way.full = way.full + it.count end -- less than 0: their game does not know it (any more)
        end
        if it.count > 0 then left[#left + 1] = it end
        if i == way.from + #way.rows - 1 then after = #left + 1 end
    end
    keep(owner, left)
    way.from = after -- what is before it has been tried
    if way.from <= #left then send(src, owner, way, left) else tell(src, way) end
end)

RegisterNetEvent('d8-rails:backHello', { rate = 1, burst = 3, maxBytes = 64 }, function()
    here[source] = true
    local owner = GetPlayerSteamId(source)
    if owner then deliver(owner) end
end)

-- /railback: what is kept for you.
RegisterCommand('railback', function(source)
    local owner = source > 0 and GetPlayerSteamId(source)
    if not owner then return end
    local list = waiting(owner)
    if #list == 0 then Notify(source, 'Nothing is kept for you.', { type = 'info' }) return end
    if here[source] then deliver(owner, true) return end
    -- a game without Day8 has nothing that puts it in the bag
    if not onFoot(source) then Notify(source, 'Get out first.', { type = 'error' }) return end
    local left = {}
    for _, it in ipairs(list) do
        it.count = it.count - lay(source, it, it.count)
        if it.count > 0 then left[#left + 1] = it end
    end
    keep(owner, left)
    Notify(source, 'It lies at your feet: pick it up within a minute.', { type = 'info', seconds = 8 })
end, false)

--- What was taken off the track goes back to whose it is: { [steam id] = { { name, count, ... }, ... } }, at once or when they
--- next join. The train leaves the save together with what they get.
function RailsGiveBack(owed)
    for owner, list in pairs(owed) do
        if #list > 0 then
            local all = waiting(owner)
            for _, it in ipairs(list) do all[#all + 1] = it end
            keep(owner, all)
        end
    end
    RailsSaveAll(false)
    -- A little later: when the server stops a depot may take its trains away first, and then nobody hears the answer.
    CreateThread(function()
        Wait(500)
        for owner, list in pairs(owed) do
            local src = #list > 0 and RailsOnline(owner)
            if src and not deliver(owner) and not here[src] then
                Notify(src, 'Something of yours was taken off the track and is kept for you: type /railback.', { type = 'info', seconds = 8 })
            end
        end
    end)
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

--- The plough on a car that is not saved, such as one of a depot, is kept by itself: after a stop or a crash there is no such
--- car any more, and who put it on has it back. rec, st: the record of this car and of its train; none: it is gone.
function RailsLend(carId, rec, st)
    local who = rec and rec.plough
    if who == nil and lent[carId] == nil then return end
    if not RailsIsPlayerId(who) or not Config.EnablePersistence or st and RailsCarPersists({ id = carId }, st) then who = nil end
    if lent[carId] == who then return end
    lent[carId] = who
    if who then SetResourceKvp(LENT .. carId, who) else DeleteResourceKvp(LENT .. carId) end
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
    dead[player.source] = nil
    deliver(id)
end)

AddEventHandler('playerDied', function(player) if type(player) == 'table' and player.source then dead[player.source] = true end end)

AddEventHandler('playerDropped', function(player)
    local src = type(player) == 'table' and player.source
    if not src then return end
    here[src], dead[src], told[src] = nil, nil, nil
    for owner, way in pairs(ways) do if way.src == src then ways[owner] = nil end end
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

-- The ploughs that were on such cars when the server stopped. Before anything else: the first cars of now may have their ids.
if Config.EnablePersistence then
    local ploughs = {}
    for _, key in ipairs(GetResourceKvpKeys(LENT) or {}) do
        ploughs[#ploughs + 1] = GetResourceKvp(key)
        DeleteResourceKvp(key)
    end
    RailsPloughsBack(ploughs)
end
