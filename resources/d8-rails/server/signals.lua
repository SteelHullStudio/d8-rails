-- d8-rails signals of the world railway: red as long as a train is on the piece of line they guard (a station, a place where
-- lines join), green else. The world comes with the places (world/railside.lua). They tell, they do not stop a train. Looked at
-- once in Config.Signals.Tick seconds; one short message to the games per change, none while nothing changes.

local guards, busy = {}, {} -- { x, z, r2, y, spots, s2 }: a circle around all, and the small ones in it; number of a guard -> true
RailsSignalGuards = guards

local function C(key, standard)
    if type(Config.Signals) == 'table' and type(Config.Signals[key]) == type(standard) then return Config.Signals[key] end
    return standard
end

--- A guard as it is saved ({ y, radius, spots = { x, z, ... } }), ready to be looked at.
function RailsSignalGuard(g)
    local x, z, far, n = 0, 0, 0, #g.spots / 2
    for i = 1, #g.spots, 2 do x, z = x + g.spots[i] / n, z + g.spots[i + 1] / n end
    for i = 1, #g.spots, 2 do far = math.max(far, math.sqrt((g.spots[i] - x) ^ 2 + (g.spots[i + 1] - z) ^ 2)) end
    return { x = x, y = g.y, z = z, r2 = (far + g.radius) ^ 2, spots = g.spots, s2 = g.radius * g.radius }
end

local where, trains = {}, {} -- train -> the number of the guard it is in, 0: none; the numbers of the trains, used again every look

-- The guard a place is in, or 0. They lie apart: a train is in one at most. last: where it was, looked at first.
local function guardAt(p, last)
    local function inside(g)
        local dx, dz = p.x - g.x, p.z - g.z
        if dx * dx + dz * dz >= g.r2 or p.y - g.y > 12 or g.y - p.y > 12 then return false end
        local spots, s2 = g.spots, g.s2
        for n = 1, #spots, 2 do
            dx, dz = p.x - spots[n], p.z - spots[n + 1]
            if dx * dx + dz * dz < s2 then return true end
        end
        return false
    end
    if last and last > 0 and inside(guards[last]) then return last end
    for i = 1, #guards do if inside(guards[i]) then return i end end
    return 0
end

--- One look at all trains: the guards that changed, as { number, busy }. One that stands still is where it was. rest: called
--- after every four trains that had to be looked up, so that many of them never come in one round of the server.
function RailsSignalsLook(rest)
    local taken, changed, count, looked = {}, {}, 0, 0
    for train in pairs(RailsState.trains) do count = count + 1 trains[count] = train end
    for i = #trains, count + 1, -1 do trains[i] = nil end
    for i = 1, count do
        local train = trains[i]
        local kmh = GetTrainMotion(train)
        if where[train] == nil or kmh and kmh ~= 0 then
            local p = GetTrainLead(train)
            where[train] = p and guardAt(p, where[train]) or where[train] or 0
            looked = looked + 1
            if rest and looked % 4 == 0 then rest() end
        end
        taken[where[train]] = true
    end
    for train in pairs(where) do if RailsState.trains[train] == nil then where[train] = nil end end
    for i = 1, #guards do
        if (taken[i] or false) ~= (busy[i] or false) then
            busy[i] = taken[i]
            changed[#changed + 1] = { i, taken[i] == true }
        end
    end
    return changed
end

RegisterNetEvent('d8-rails:signalsHello', { rate = 1, burst = 3, maxBytes = 64 }, function()
    local list = {}
    for i = 1, #guards do if busy[i] then list[#list + 1] = i end end
    TriggerClientEvent('d8-rails:signals', source, list)
end)

-- The time for the clocks and lamps on the platforms: a game asks when it shows one, now and then.
RegisterNetEvent('d8-rails:clockAsk', { rate = 1, burst = 3, maxBytes = 64 }, function()
    local _, hour, minute = GetWorldTime()
    TriggerClientEvent('d8-rails:clock', source, hour * 60 + minute)
end)

CreateThread(function()
    local ok, file = pcall(GetWorldFile, 'railside')
    if not C('Enabled', true) or not ok or type(file) ~= 'table' or file.version ~= 1 then return end
    for i, g in ipairs(file.guards or {}) do guards[i] = RailsSignalGuard(g) end
    if #guards == 0 then return end
    while true do
        Wait(math.floor(math.max(0.25, C('Tick', 1)) * 1000))
        for _, n in ipairs(RailsSignalsLook(function() Wait(0) end)) do
            TriggerClientEvent('d8-rails:signal', -1, n[1], n[2])
            TriggerEvent('d8-rails:signalChanged', n[1], n[2])
        end
    end
end)
