-- d8-rails owners: who may drive a player's locomotive and take up their rail cars (Config.Ownership). The owner, the
-- friends they named with /railshare, and staff. A car without an owner is everybody's. A framework can let more
-- people in (Config.OwnerCheck). Day8Core has no access to the game's own friend list, so the list is kept here.

-- names[steam id]; friends[owner's steam id] = { [steam id] = true }; seen[steam id] = when they were last here
RailsState.people = { names = {}, friends = {}, seen = {} }

local function people() return RailsState.people end

-- Only a player owns a car; another resource may put any word there ('showcase'), which keeps nobody out.
local function isPlayerId(id)
    return type(id) == 'string' and (id:match('^Steam_%d+$') or id:match('^EOS_%w+$') or id:match('^XBL_%w+$') or id:match('^PSN_%w+$')) ~= nil
end

RailsIsPlayerId = isPlayerId

local function online(steam)
    for _, src in ipairs(GetPlayers() or {}) do
        if GetPlayerSteamId(src) == steam then return src end
    end
    return nil
end

RailsOnline = online

local function remember(steam, src)
    local p = src and GetPlayer(src)
    if p and p.name and people().names[steam] ~= p.name then
        people().names[steam] = p.name
        RailsMarkDirty('people')
    end
end

-- The name of a player by their id, also when they are away.
function RailsOwnerName(steam)
    if not isPlayerId(steam) then return nil end
    remember(steam, online(steam))
    return people().names[steam] or 'another player'
end

function RailsIsStaff(source)
    if type(IsPlayerAdmin) == 'function' and IsPlayerAdmin(source) == true then return true end
    return type(IsPlayerAceAllowed) == 'function' and IsPlayerAceAllowed(source, 'd8-rails.staff') == true
end

-- Config.Cargo.Access in one of its three words. A config.lua from before this setting has none: everybody, as it was.
-- A word we do not know was meant as a lock, so it is one.
function RailsCargoAccess()
    local access = type(Config.Cargo) == 'table' and Config.Cargo.Access
    if access == nil or access == false then return 'everyone' end
    access = tostring(access):lower()
    return (access == 'everyone' or access == 'party') and access or 'owner', access
end

do
    local access, word = RailsCargoAccess()
    if word and word ~= access then
        print(("[d8-rails] Config.Cargo.Access = '%s' is not 'everyone', 'owner' or 'party': mine carts open for their owner only."):format(word))
    elseif access == 'party' and type(GetPlayerRelation) ~= 'function' then
        print("[d8-rails] Config.Cargo.Access = 'party' needs Day8Core 0.7.223 or newer: until then it works as 'owner' (with /railshare for friends).")
    end
end

-- Who may use a player's station: Config.Stations.Access in the same three words, or the rule for carts when it is not set.
function RailsStationAccess()
    local access = type(Config.Stations) == 'table' and Config.Stations.Access
    if access == nil or access == false then return (RailsCargoAccess()) end
    access = tostring(access):lower()
    return (access == 'everyone' or access == 'party') and access or 'owner'
end

-- In the owner's party or an ally in the game's own player list.
local function together(source, owner)
    return type(GetPlayerRelation) == 'function' and GetPlayerRelation(source, owner) ~= nil
end

-- May this player use what that player owns: it is theirs, shared with them, or they are staff.
function RailsSharesWith(source, owner, action)
    local me = GetPlayerSteamId(source)
    local rule
    if action == 'cargo' then rule = RailsCargoAccess() elseif action == 'station' then rule = RailsStationAccess() else rule = (Config.Ownership or {})[action == 'drive' and 'Drive' or 'PickUp'] end
    return me == owner or rule == 'everyone' or (rule == 'party' and together(source, owner)) or (people().friends[owner] or {})[me] == true or RailsIsStaff(source)
end

-- What a framework says of it: true (may), nil (its rules say nothing: ours count), and the owner's name as it knows it.
local function framework(source, car, action)
    local oc = Config.OwnerCheck
    if type(oc) ~= 'table' or type(oc.resource) ~= 'string' or type(oc.export) ~= 'string' then return nil end
    if type(GetResourceState) == 'function' and GetResourceState(oc.resource) ~= 'started' then return nil end
    local ok, may, name = pcall(function()
        local e = exports[oc.resource]
        return e[oc.export](e, source, car, action)
    end)
    if not ok then return nil end
    return may == true or nil, type(name) == 'string' and name or nil
end

-- May this player use this car ('drive', 'pickup' or 'cargo')? True or false, the owner's name (nil: nobody's), whether it is theirs.
function RailsMayUse(source, car, action)
    local rec = car and car.id and RailsState.cars[car.id] or nil
    local owner = rec and rec.owner
    if not isPlayerId(owner) then return true, nil, false end
    local me = GetPlayerSteamId(source)
    local may, name = framework(source, { id = car.id, type = car.type, owner = owner, managed = rec.managed == true, meta = rec.meta }, action)
    name = name or RailsOwnerName(owner)
    if me == owner then return true, name, true end
    if may or RailsSharesWith(source, owner, action) then return true, name, false end
    return false, name, false
end

-- May this player open this mine cart? True, or false and what to tell them.
function RailsCargoCheck(source, car)
    if RailsCargoAccess() == 'everyone' then return true end
    local may, owner = RailsMayUse(source, car, 'cargo')
    if may then return true end
    return false, 'This mine cart belongs to ' .. owner .. ': ask them to share it'
end

-- The same for someone who may be away: a lever keeps loading for the one who set it.
function RailsCargoCheckFor(steam, car)
    local src = steam and online(steam)
    if src then return RailsCargoCheck(src, car) == true end
    if RailsCargoAccess() == 'everyone' then return true end
    local rec = car and car.id and RailsState.cars[car.id]
    local owner = rec and rec.owner
    return not isPlayerId(owner) or owner == steam or (people().friends[owner] or {})[steam] == true
end

-- ---- friends ----
local function find(text)
    local src = tonumber(text)
    if src and GetPlayer(src) then return GetPlayerSteamId(src), GetPlayer(src).name end
    local want, hit, many = tostring(text):lower(), nil, false
    for _, s in ipairs(GetPlayers() or {}) do
        local p = GetPlayer(s)
        local name = p and p.name and p.name:lower()
        if name == want then return GetPlayerSteamId(s), p.name end
        if name and name:find(want, 1, true) then many = hit ~= nil hit = s end
    end
    if hit and not many then return GetPlayerSteamId(hit), GetPlayer(hit).name end
    return nil, many and 'More than one player has that in their name.' or 'No such player here now.'
end

local function friendNames(me)
    local names = {}
    for id in pairs(people().friends[me] or {}) do names[#names + 1] = people().names[id] or id end
    table.sort(names)
    return names
end

RegisterCommand('railshare', function(source, args)
    if source <= 0 then return end
    local me = GetPlayerSteamId(source)
    if not me then return end
    local text = table.concat(args or {}, ' ')
    if text == '' then
        local names = friendNames(me)
        Notify(source, #names == 0 and 'You share your trains and carts with nobody. /railshare <player> lets a friend drive them and pick them up.'
            or ('You share your trains and carts with: %s. /railunshare <player> ends it.'):format(table.concat(names, ', ')), { seconds = 7 })
        return
    end
    local id, name = find(text)
    if not id then Notify(source, name, { type = 'error' }) return end
    if id == me then Notify(source, 'They are yours already.') return end
    people().friends[me] = people().friends[me] or {}
    people().friends[me][id] = true
    people().names[id] = name
    remember(me, source)
    RailsMarkDirty('people')
    Notify(source, name .. ' may now drive your trains and pick up your carts.', { type = 'success' })
    local them = online(id)
    if them then Notify(them, (people().names[me] or 'Someone') .. ' shares their trains and carts with you.', { type = 'success' }) end
end, false)

RegisterCommand('railunshare', function(source, args)
    if source <= 0 then return end
    local me = GetPlayerSteamId(source)
    local text = table.concat(args or {}, ' '):lower()
    local mine = people().friends[me or ''] or {}
    local hit, many = nil, false
    for id in pairs(mine) do
        local name = (people().names[id] or id):lower()
        if name == text then hit, many = id, false break end
        if text ~= '' and name:find(text, 1, true) then many = hit ~= nil hit = id end
    end
    if not hit or many then
        Notify(source, many and 'More than one friend has that in their name.' or 'Usage: /railunshare <player>. You share with: ' .. (next(mine) and table.concat(friendNames(me), ', ') or 'nobody') .. '.', { type = 'error', seconds = 6 })
        return
    end
    mine[hit] = nil
    if next(mine) == nil then people().friends[me] = nil end
    RailsMarkDirty('people')
    Notify(source, (people().names[hit] or 'That player') .. ' no longer uses your trains and carts.', { type = 'success' })
end, false)

-- The train a player stands next to (within 8 m of one of its cars), or nil.
function RailsTrainBeside(source)
    local p = source > 0 and GetPlayer(source)
    if not p or not p.position then return nil end
    local best, bestD = nil, 8.0
    for _, tid in ipairs(GetTrains() or {}) do
        local live = GetTrain(tid)
        for i in ipairs(live and live.cars or {}) do
            local at = GetTrainCarPosition(tid, i)
            local d = at and RailsDist3(at, p.position)
            if d and d < bestD then best, bestD = tid, d end
        end
    end
    return best
end

-- Gives the nearest train to everybody: the owner their own cars, staff any car no other resource manages.
RegisterCommand('railfree', function(source)
    if source <= 0 then return end
    local best = RailsTrainBeside(source)
    if not best then Notify(source, 'Stand next to the train.', { type = 'error' }) return end
    local me, staff, freed = GetPlayerSteamId(source), RailsIsStaff(source), 0
    for _, c in ipairs(GetTrain(best).cars) do
        local rec = RailsState.cars[c.id or 0]
        if rec and rec.owner and not rec.managed and (rec.owner == me or staff) then
            rec.owner = nil
            freed = freed + 1
        end
    end
    if freed == 0 then Notify(source, 'Nothing here is yours to give away.', { type = 'error' }) return end
    local st = RailsState.trains[best]
    if st then st.owner = nil end
    RailsMarkDirty('trains')
    Notify(source, ('%d rail car(s) belong to nobody now: everyone may use them.'):format(freed), { type = 'success' })
end, false)

function RailsSavePeople()
    -- names only of players who still matter: who owns a car, shares, or is shared with
    local keep = {}
    for _, rec in pairs(RailsState.cars) do if rec.owner then keep[rec.owner] = true end end
    for owner, list in pairs(people().friends) do
        keep[owner] = true
        for id in pairs(list) do keep[id] = true end
    end
    local names, seen = {}, {}
    for id, name in pairs(people().names) do if keep[id] then names[id] = name end end
    for id, at in pairs(people().seen) do if keep[id] then seen[id] = at end end
    SetResourceKvp('d8rails:people', { names = names, friends = people().friends, seen = seen })
end

function RailsLoadPeople()
    local saved = GetResourceKvp('d8rails:people')
    if type(saved) ~= 'table' then return end
    people().names = type(saved.names) == 'table' and saved.names or {}
    people().friends = type(saved.friends) == 'table' and saved.friends or {}
    people().seen = type(saved.seen) == 'table' and saved.seen or {}
end

AddEventHandler('playerSpawned', function(player)
    local src = type(player) == 'table' and player.source
    local id = src and GetPlayerSteamId(src)
    if id and people().names[id] then remember(id, src) end
end)
