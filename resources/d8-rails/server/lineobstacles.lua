-- d8-rails: things that lie on the line of a new world on purpose (Config.World.Obstacles: 'none', 'few' or 'many'): a car
-- wreck, rubbish, now and then a boulder. Never on a bridge or in a tunnel, never near a station, a road or a switch, and
-- never two close together. The places are worked out once; a thing is put there when that piece of the world is loaded and
-- nobody is near enough to see it come. Once it is gone it stays gone for AgainHours.

local floor, max = math.floor, math.max
local EVERY = { few = 3000, many = 1000 } -- metres of line for each
local AWAY_STATION, AWAY_ROAD, SEEN, REACH = 200, 80, 70, 260

local spots, done = {}, {} -- { key, x, y, z, name, x and z of its cell }; key -> os.time() when it was put there

local function set()
    local own = type(Config.World) == 'table' and Config.World.Obstacles or nil
    if type(own) == 'string' then own = { How = own } end
    own = type(own) == 'table' and own or {}
    return { every = tonumber(own.Every) or EVERY[own.How or 'none'], hours = tonumber(own.AgainHours) or 24,
        blocks = type(own.Blocks) == 'table' and own.Blocks[1] and own.Blocks or { 'cntCar03SedanDamage2v01', 'cntPickupTruck01Brown', 'cntCar03SedanDamage1v04', 'cntTrashPile01', 'cntShoppingCartTippedGrey' },
        hard = type(own.Hard) == 'table' and own.Hard or own.How == 'many' and { 'oreIronBoulder' } or {} }
end

-- The same number for the same place, on every start.
local function chance(a, b) local v = math.sin(a * 12.9898 + b * 78.233) * 43758.5453 return v - floor(v) end

--- The places on a plan (day8_rails.json), without looking at the world. every: metres between them on average.
function RailsObstacleSpots(plan, every, blocks, hard)
    local out = {}
    local function near(x, z, list, metres)
        for _, p in ipairs(list) do
            local px, pz = p.x, p.z
            if px and (px - x) ^ 2 + (pz - z) ^ 2 < metres * metres then return true end
        end
        return false
    end
    for l, line in ipairs(plan.lines or {}) do
        local p, step = line.places, line.step or 2
        local length = p and (#p / 4 - 1) * step or 0
        for n = 1, floor(length / every) do
            local at = (n - 1 + 0.2 + 0.6 * chance(l, n)) * every
            local i = floor(at / step) * 4
            local x, y, z = p[i + 1], p[i + 2], p[i + 3]
            local ok = at > AWAY_STATION and at < length - 40 and not near(x, z, plan.stations or {}, AWAY_STATION) and not near(x, z, line.crossings or {}, AWAY_ROAD)
            for _, s in ipairs(line.stretches or {}) do for _, roof in ipairs(s.roofs or {}) do if at > roof.from - 60 and at < roof.to + 60 then ok = false end end end
            for _, s in ipairs(ok and out or {}) do if (s.x - x) ^ 2 + (s.z - z) ^ 2 < (every * 0.35) ^ 2 then ok = false end end
            if ok then
                local list = hard[1] and chance(n, l + 7) > 0.8 and hard or blocks
                out[#out + 1] = { key = ('%d,%d'):format(floor(x), floor(z)), x = floor(x), y = y, z = floor(z), name = list[1 + floor(chance(n + 3, l) * #list) % #list] }
            end
        end
    end
    return out
end

-- Puts one there: true when it lies there or can never lie there; nil: later.
local function put(s)
    local ground = GetTerrainHeight(s.x + 0.5, s.z + 0.5)
    local first = GetBlock(s.x, floor(s.y), s.z)
    if not first or not ground then return nil end
    if math.abs(ground - s.y) > 1.5 then return true end -- a bridge, a bank or a tunnel
    local y = floor(s.y)
    if not D8Rails.IsNonSolidBlockName(first.name) then y = y + 1 end
    for up = 0, 1 do
        local b = GetBlock(s.x, y + up, s.z)
        if not b or not D8Rails.IsNonSolidBlockName(b.name) then return b and true or nil end
    end
    if GetBlockOwner and GetBlockOwner(s.x, y, s.z) then return true end
    if SetBlock(s.x, y, s.z, s.name, { rotation = floor(chance(s.x, s.z) * 4) }) then
        TriggerEvent('d8-rails:obstaclePlaced', { x = s.x, y = y, z = s.z }, s.name)
    end
    return true
end

--- One look: what may lie somewhere now is put there. How many were.
function RailsObstaclesLook(now, hours)
    local players, count = {}, 0
    for _, src in ipairs(GetPlayers() or {}) do local p = GetPlayer(src) if p and p.position then players[#players + 1] = p.position end end
    if not players[1] then return 0 end
    for _, s in ipairs(spots) do
        local at = done[s.key]
        if not at or hours > 0 and now - at > hours * 3600 then
            local nearest = 1e9
            for _, p in ipairs(players) do nearest = math.min(nearest, (p.x - s.x) ^ 2 + (p.z - s.z) ^ 2) end
            if nearest > SEEN * SEEN and nearest < REACH * REACH and put(s) then done[s.key], count = now, count + 1 end
        end
    end
    if count > 0 and Config.EnablePersistence then SetResourceKvp('d8rails:lineobstacles', done) end
    return count
end

--- The places chosen for this world: { { x, y, z, name }, ... }.
exports('GetLineObstacles', function() return spots end)

AddEventHandler('d8-rails:worldRailwayReady', function() CreateThread(function()
    local s = set()
    if not s.every or type(SetBlock) ~= 'function' then return end
    if not RailsBreaksBlocks() then
        RailsLog('World.Obstacles: nothing is laid on the line, because trains go through blocks here (Damage.Enabled and Damage.ToBlocks).')
        return
    end
    local ok, plan = pcall(GetWorldFile, 'rails')
    if not ok or type(plan) ~= 'table' or type(plan.lines) ~= 'table' then return end
    spots = RailsObstacleSpots(plan, max(200, s.every), s.blocks, s.hard)
    done = Config.EnablePersistence and GetResourceKvp('d8rails:lineobstacles') or {}
    if type(done) ~= 'table' then done = {} end
    RailsLog(('The railway of this world: %d places where something lies on the track.'):format(#spots))
    while spots[1] do Wait(5000) RailsObstaclesLook(os.time(), s.hours) end
end) end)
