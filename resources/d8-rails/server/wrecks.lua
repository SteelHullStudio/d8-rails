-- d8-rails locomotive wrecks: static wreck props spawned via CreateObject,
-- repairable with an Engine Repair Kit + Running-Gear Repair Kit into a usable locomotive.

local REPAIRING = {} -- wreckId -> true (in-flight lock during async TakeItem)

function RailsSpawnWreck(def)
    if type(def) ~= 'table' or not def.id or not def.pos then
        return nil, 'wreck requires id and pos'
    end
    local modelName = def.model or 'Wreck_Loco_Rusted'
    if not D8Rails.WreckPrefabs[modelName] then
        return nil, 'unknown wreck prefab: ' .. tostring(modelName)
    end

    if RailsState.wrecks[def.id] and RailsState.wrecks[def.id].handle then
        RailsRemoveWreck(def.id)
    end

    local p = RailsVecTable(def.pos)
    local yaw = tonumber(def.yaw) or 0
    local handle = CreateObject(D8Rails.Bundles.Wrecks .. '?' .. modelName, vector3(p.x, p.y, p.z), yaw, {
        collision = true,
    })

    RailsState.wrecks[def.id] = {
        id = def.id,
        model = modelName,
        pos = p,
        yaw = yaw,
        handle = handle,
        repairedAt = nil,
        owner = def.owner, -- a player's first wreck: only for them, their friends and staff
        first = def.first,
        car = def.car, -- the locomotive it was, when a train was destroyed (damage.lua)
        burnt = def.burnt,
        plough = def.plough, -- it has one on, and keeps it when it is repaired
    }

    RailsAddPoint('d8rails:wreck:' .. tostring(def.id), {
        pos = { x = p.x, y = p.y + 1.4, z = p.z },
        radius = 4.5,
        text = 'Hold {key} to repair locomotive (Engine + Running-Gear Kit)',
        holdMs = 3000,
        cooldownMs = 1500,
    })

    return def.id
end

function RailsRemoveWreck(wreckId)
    local w = RailsState.wrecks[wreckId]
    if not w then return false end
    if w.handle and DoesObjectExist(w.handle) then
        DeleteObject(w.handle)
    end
    w.handle = nil
    RailsRemovePoint('d8rails:wreck:' .. tostring(wreckId))
    return true
end

local function ensureTrackForWreck(wreck)
    local vpos = vector3(wreck.pos.x, wreck.pos.y, wreck.pos.z)
    local searchRadius = Config.WreckTrackSearchRadius or 18.0
    local tp = FindTrack(vpos, searchRadius)
    if tp then return tp end

    if not Config.WreckAutoPlaceStarterTrack then
        return nil, ('no railway track within %d m to place the repaired locomotive'):format(math.floor(searchRadius))
    end

    -- Lay a short straight siding centred on the wreck so the 8.2 m locomotive can spawn immediately.
    local count = math.max(5, Config.WreckStarterTrackPieces or 6)
    local yaw = D8Rails.SnapYaw45(wreck.yaw or 0)
    local halfLen = count -- each piece is 2 m, so half length = count m
    local startX, startZ = D8Rails.RotateXZ(wreck.pos.x, wreck.pos.z, 0, -halfLen, yaw)
    local first = RailsPlaceTrackInternal('Track_Straight_2m', vector3(startX, wreck.pos.y, startZ), yaw, {
        snap = true,
        checkGround = false,
    })
    if not first then
        return nil, 'could not lay starter track for repaired locomotive'
    end

    local lastId = first
    for _ = 2, count do
        local lp = GetTrackPiece(lastId)
        if not lp or not lp.connectors or not lp.connectors[2] then break end
        local nextId = RailsPlaceTrackInternal('Track_Straight_2m', lp.connectors[2].position, yaw, {
            attach = true,
            checkGround = false,
        })
        if not nextId then break end
        lastId = nextId
    end

    local endPiece = GetTrackPiece(lastId)
    local frontPos = endPiece and endPiece.position or vpos
    local found = FindTrack(frontPos, 4.0)
    if not found then
        return nil, 'starter track created, but locomotive track position could not be resolved'
    end
    return found
end

local function repairWreck(source, wreckId)
    local w = RailsState.wrecks[wreckId]
    if not w or not w.handle or REPAIRING[wreckId] then return end
    if w.owner and RailsSharesWith and not RailsSharesWith(source, w.owner, 'drive') then
        Notify(source, ('%s found this wreck: ask them to share it (/railshare).'):format(RailsOwnerName(w.owner) or 'Another player'), { type = 'error' })
        return
    end
    REPAIRING[wreckId] = true

    local engineItem = D8Rails.Items.KitEngine
    local gearItem = D8Rails.Items.KitRunningGear

    GetItemCount(source, engineItem, function(engineCount)
        if (tonumber(engineCount) or 0) < 1 then
            REPAIRING[wreckId] = nil
            Notify(source, 'You need a Locomotive Engine Repair Kit and a Running-Gear Repair Kit.'
                .. (Config.EnableRecipes and ' Both are made at the workbench.' or ''), { seconds = 6 })
            return
        end
        GetItemCount(source, gearItem, function(gearCount)
            if (tonumber(gearCount) or 0) < 1 then
                REPAIRING[wreckId] = nil
                Notify(source, 'You need a Locomotive Running-Gear Repair Kit as well.')
                return
            end

            -- Verify track availability before consuming items.
            local tp, trackErr = ensureTrackForWreck(w)
            if not tp then
                REPAIRING[wreckId] = nil
                Notify(source, 'Repair failed: ' .. tostring(trackErr))
                return
            end

            TakeItem(source, engineItem, 1, function(okEng, errEng)
                if not okEng then
                    REPAIRING[wreckId] = nil
                    Notify(source, 'Repair failed: ' .. tostring(errEng))
                    return
                end
                TakeItem(source, gearItem, 1, function(okGear, errGear)
                    if not okGear then
                        GiveItem(source, engineItem, 1)
                        REPAIRING[wreckId] = nil
                        Notify(source, 'Repair failed: ' .. tostring(errGear))
                        return
                    end

                    RailsRemoveWreck(wreckId)
                    -- the kits pay for a new locomotive, even when an older one stands on the same spot
                    -- one that burnt out stays of who lost it, also when a friend or staff repairs it
                    local owner = w.burnt and w.owner or GetPlayerSteamId(source)
                    local trainId, spawnErr = RailsSpawnTrainInternal({ w.car and D8Rails.CarDef(w.car) and w.car or 'shunter' }, tp, {
                        owner = owner,
                        persist = true,
                        reuse = false,
                        carInfo = w.plough and { { owner = owner, plough = w.plough } } or nil,
                    })
                    if not trainId then
                        -- Restore wreck and refund both kits if SpawnTrain failed (e.g. track too short).
                        GiveItem(source, engineItem, 1)
                        GiveItem(source, gearItem, 1)
                        RailsSpawnWreck(w)
                        REPAIRING[wreckId] = nil
                        Notify(source, 'Could not place repaired locomotive on track: ' .. tostring(spawnErr))
                        return
                    end

                    w.repairedAt = os.time()
                    RailsMarkDirty('wrecks')
                    if w.burnt then RailsBurntDone(wreckId) end
                    if w.first then RailsFirstWreckDone(w.owner) end
                    if w.first or w.burnt then RailsSaveAll(false) end -- the locomotive is in the save when the wreck leaves it
                    REPAIRING[wreckId] = nil
                    TriggerEvent('d8-rails:wreckRepaired', source, wreckId, trainId)
                    Notify(source, ('Locomotive restored (train #%d)! Press F near the cab to drive.'):format(trainId))
                end)
            end)
        end)
    end)
end

AddEventHandler('interactionPressed', function(player, id)
    if type(id) ~= 'string' then return end
    local wreckId = string.match(id, '^d8rails:wreck:(.+)$')
    if not wreckId then return end
    repairWreck(player.source, wreckId)
end)

function RailsInitWrecks()
    if not Config.EnableWrecks or type(Config.Wrecks) ~= 'table' then return end
    local saved = (Config.EnablePersistence and GetResourceKvp('d8rails:wrecks')) or {}
    if type(saved) ~= 'table' then saved = {} end

    local respawnSec = (Config.WreckRespawnMinutes or 0) * 60
    local now = os.time()
    local spawned = 0

    for _, def in ipairs(Config.Wrecks) do
        if def.id and def.pos then
            local repAt = saved[def.id]
            local canSpawn = (repAt == nil) or (respawnSec > 0 and (now - repAt) >= respawnSec)
            if canSpawn then
                if RailsSpawnWreck(def) then spawned = spawned + 1 end
            else
                RailsState.wrecks[def.id] = {
                    id = def.id,
                    model = def.model or 'Wreck_Loco_Rusted',
                    pos = RailsVecTable(def.pos),
                    yaw = def.yaw or 0,
                    handle = nil,
                    repairedAt = repAt,
                }
            end
        end
    end

    if spawned > 0 then
        RailsLog(('Spawned %d locomotive wreck(s).'):format(spawned))
    end
end

-- Admin command to spawn a locomotive wreck at the player's current position.
RegisterCommand('railwreck', function(source, args)
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local kind = string.lower(args[1] or 'rusted')
    if kind == 'remove' then
        local best, bestD = nil, 10.0
        for id, w in pairs(RailsState.wrecks) do
            local d = w.handle and not REPAIRING[id] and RailsDist3(w.pos, p.position)
            if d and d < bestD then best, bestD = w, d end
        end
        if not best then SendChatMessage(source, 'railwreck: no wreck within 10 m.') return end
        RailsRemoveWreck(best.id)
        if best.first then RailsFirstWreckDone(best.owner) end
        if best.burnt then RailsBurntDone(best.id) end
        if best.plough then RailsPloughsBack({ best.plough }) end
        SendChatMessage(source, 'Wreck removed.' .. ((best.first or best.burnt) and '' or ' One from Config.Wrecks is back after a restart; take it out of the list too.'))
        return
    end
    local modelMap = {
        rusted = 'Wreck_Loco_Rusted',
        noaxle = 'Wreck_Loco_NoAxle',
        derailed = 'Wreck_Loco_Derailed',
    }
    local model = modelMap[kind] or 'Wreck_Loco_Rusted'
    local id = 'wreck_cmd_' .. tostring(os.time()) .. '_' .. tostring(math.random(100, 999))
    local okId, err = RailsSpawnWreck({
        id = id,
        model = model,
        pos = { x = p.position.x, y = p.position.y, z = p.position.z },
        yaw = 0,
    })
    if not okId then
        SendChatMessage(source, 'railwreck: ' .. tostring(err))
        return
    end
    SendChatMessage(source, ('Spawned %s (%s). Repair with Engine Kit + Running-Gear Kit.'):format(model, id))
end, true)
