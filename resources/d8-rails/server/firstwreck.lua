-- d8-rails first wreck: the first real line a player lays passes an old locomotive (Config.FirstWreck). One for each
-- player, ever. Repairing it takes both repair kits, so it is a start and no gift; the wreck itself is what a player
-- could not make or find on a server where nobody placed any.

local KEY = 'd8rails:firstwreck:' -- .. steam id -> { done } or { pos, yaw, model }: where theirs lies
local LOOK = 60                   -- pieces of the line that are looked at
local waitUntil, told = {}, {}    -- per player: no new search for a place before; has heard why there is none yet
local on = false
local atan2 = math.atan2 or math.atan

local function cfg() return type(Config.FirstWreck) == 'table' and Config.FirstWreck or {} end

local function hasLoco(owner)
    for _, tid in ipairs(GetTrains() or {}) do
        local live = GetTrain(tid)
        for _, c in ipairs(live and live.cars or {}) do
            if c.loco and (not owner or (RailsState.cars[c.id or 0] or {}).owner == owner) then return true end
        end
    end
    return false
end

-- A roleplay resource that hands out trains itself.
local function trainsFromFramework()
    local dc = Config.DriveCheck
    return type(dc) == 'table' and type(dc.resource) == 'string' and type(GetResourceState) == 'function' and GetResourceState(dc.resource) == 'started'
end

local function wanted()
    local e = cfg().Enabled
    if not Config.EnableWrecks or e == false then return false end
    if e == true then return true end
    return on and not (type(Config.Wrecks) == 'table' and #Config.Wrecks > 0) and not trainsFromFramework()
end

-- The pieces that hang together with this one, nearest first, and how many metres of them this player laid.
local function lineFrom(pieceId, owner)
    local first = RailsState.tracks[pieceId]
    if not first then return {}, 0 end
    local list, seen, metres, at = { first }, { [first] = true }, 0, 1
    while list[at] do
        local rec = list[at]
        at = at + 1
        local ends = D8Rails.Reuse.TrackEnds(rec.prefab, rec.pos, rec.yaw) or {}
        if rec.owner == owner and ends[1] and ends[2] then metres = metres + D8Rails.Reuse.Distance(ends[1], ends[2]) end
        for _, e in ipairs(ends) do
            for _, other in ipairs(#list < LOOK and RailsTracksNear(e.x, e.z, D8Rails.Reuse.MaxPieceReach) or {}) do
                if not seen[other] and #list < LOOK then
                    for _, o in ipairs(D8Rails.Reuse.TrackEnds(other.prefab, other.pos, other.yaw) or {}) do
                        if D8Rails.Reuse.Distance(e, o) <= 0.35 then
                            seen[other] = true
                            list[#list + 1] = other
                            break
                        end
                    end
                end
            end
        end
    end
    return list, metres
end

-- A point as seen from the wreck: metres to the right of its middle and in front of it.
local function fromWreck(p, x, z, yaw) return D8Rails.RotateXZ(0, 0, p.x - x, p.z - z, -yaw) end

-- Whether a wreck (3 x 9 m) can lie here: flat ground, nothing in the way, no track, player or other wreck.
local function isFree(x, y, z, yaw)
    local checked = {}
    for lz = -4.8, 4.8, 0.8 do
        for lx = -1.6, 1.6, 0.8 do
            local wx, wz = D8Rails.RotateXZ(x, z, lx, lz, yaw)
            local bx, bz = math.floor(wx), math.floor(wz)
            local key = bx .. ':' .. bz
            if not checked[key] then
                checked[key] = true
                local below = GetBlock(bx, y - 1, bz)
                if not below or D8Rails.IsNonSolidBlockName(below.name) then return false end
                for h = 0, 3 do
                    local b = GetBlock(bx, y + h, bz)
                    if not b or not D8Rails.IsNonSolidBlockName(b.name) or tostring(b.name):lower():find('water', 1, true) then return false end
                end
            end
        end
    end
    for _, rec in ipairs(RailsTracksNear(x, z, 6 + D8Rails.Reuse.MaxPieceReach)) do
        local points = { rec.mid }
        for _, e in ipairs(D8Rails.Reuse.TrackEnds(rec.prefab, rec.pos, rec.yaw) or {}) do points[#points + 1] = e end
        for _, p in ipairs(points) do
            local lx, lz = fromWreck(p, x, z, yaw)
            if math.abs(lx) < 2.8 and math.abs(lz) < 6 then return false end
        end
    end
    for _, src in ipairs(GetPlayers() or {}) do
        local p = GetPlayer(src)
        if p and p.position then
            local lx, lz = fromWreck(p.position, x, z, yaw)
            if math.abs(lx) < 2.6 and math.abs(lz) < 5.8 then return false end
        end
    end
    return true
end

-- The best place beside the line, near its middle: position and heading, or nil.
local function placeBeside(line)
    local mx, mz = 0, 0
    for _, rec in ipairs(line) do mx, mz = mx + rec.mid.x / #line, mz + rec.mid.z / #line end
    local order = {}
    for i, rec in ipairs(line) do order[i] = { rec = rec, d = (rec.mid.x - mx) ^ 2 + (rec.mid.z - mz) ^ 2 } end
    table.sort(order, function(a, b) return a.d < b.d end)
    for i = 1, math.min(12, #order) do
        local rec = order[i].rec
        local ends = D8Rails.Reuse.TrackEnds(rec.prefab, rec.pos, rec.yaw)
        local yaw = D8Rails.SnapYaw45(math.deg(atan2(ends[2].x - ends[1].x, ends[2].z - ends[1].z)))
        local base = math.floor(rec.pos.y + 0.05)
        for _, side in ipairs({ 5, -5, 7, -7 }) do
            local x, z = D8Rails.RotateXZ(rec.mid.x, rec.mid.z, side, 0, yaw)
            for _, up in ipairs({ 0, -1, 1, -2, 2 }) do
                if isFree(x, base + up, z, yaw) then return { x = x, y = base + up, z = z }, yaw end
            end
        end
    end
    return nil
end

local function spawn(owner, rec)
    return RailsSpawnWreck({ id = 'first_' .. owner, model = rec.model, pos = rec.pos, yaw = rec.yaw, owner = owner, first = true })
end

-- Nothing more to come for this player: the wreck is repaired or taken away.
function RailsFirstWreckDone(owner)
    if Config.EnablePersistence then SetResourceKvp(KEY .. owner, { done = true }) end
    told[owner], waitUntil[owner] = 'done', nil
end

-- A player laid a piece: does an old locomotive turn up beside the line? The wreck's id, or nil.
function RailsFirstWreck(source, pieceId)
    if not wanted() then return nil end
    local me = GetPlayerSteamId(source)
    if not me or told[me] == 'done' or GetGameTimer() < (waitUntil[me] or 0) then return nil end
    if GetResourceKvp(KEY .. me) ~= nil then told[me] = 'done' return nil end
    local line, metres = lineFrom(pieceId, me)
    if metres < (tonumber(cfg().TrackMetres) or 24) - 0.05 then return nil end
    if hasLoco(me) then RailsFirstWreckDone(me) return nil end
    -- one at a time: the next player on the same line gets theirs when this one drives again
    for _, w in pairs(RailsState.wrecks) do
        if w.handle and RailsDist3(w.pos, line[1].pos) < 60 then return nil end
    end
    local pos, yaw = placeBeside(line)
    if not pos then
        waitUntil[me] = GetGameTimer() + 10000
        if not told[me] then
            told[me] = 'why'
            Notify(source, 'An old locomotive turns up beside your track once it passes a flat, open spot of about 4 by 10 metres.', { type = 'info', seconds = 8 })
        end
        return nil
    end
    local rec = { pos = pos, yaw = yaw, model = D8Rails.WreckPrefabs[cfg().Model or ''] and cfg().Model or 'Wreck_Loco_Rusted' }
    local id = spawn(me, rec)
    if not id then return nil end
    if Config.EnablePersistence then SetResourceKvp(KEY .. me, rec) end
    told[me] = 'done'
    Notify(source, 'An old locomotive lies beside your track. With an Engine Repair Kit and a Running-Gear Repair Kit you get it running, and it is yours.', { type = 'success', seconds = 10 })
    return id
end

AddEventHandler('d8-rails:trackPlaced', function(source, pieceId) RailsFirstWreck(source, pieceId) end)

-- At the start, when the railway is back: whether this server takes part, decided once, and the wrecks that lie there.
function RailsInitFirstWrecks()
    if not Config.EnableWrecks then return end
    local saved = Config.EnablePersistence and GetResourceKvp('d8rails:firstwreck')
    if type(saved) ~= 'table' then
        local repaired = Config.EnablePersistence and GetResourceKvp('d8rails:wrecks')
        saved = { on = not (hasLoco() or (type(repaired) == 'table' and next(repaired) ~= nil)) }
        for _, t in ipairs(RailsState.keptTrains or {}) do
            if D8Rails.Reuse.ConsistKey(t.consist):find('shunter', 1, true) then saved.on = false end
        end
        if Config.EnablePersistence then SetResourceKvp('d8rails:firstwreck', saved) end
    end
    on = saved.on == true
    if not Config.EnablePersistence then return end
    for _, key in ipairs(GetResourceKvpKeys(KEY) or {}) do
        local rec = GetResourceKvp(key)
        if type(rec) == 'table' and not rec.done and rec.pos then spawn(key:sub(#KEY + 1), rec) end
    end
end
