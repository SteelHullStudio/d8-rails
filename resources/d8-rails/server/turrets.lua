-- d8-rails weapon wagon turrets: supports both the Armored Gun Wagon (rapid-fire twin 7.62mm HMG with heat)
-- and the Heavy Rail Cannon Wagon (105mm high-explosive artillery with hydraulic recoil, AoE splash damage,
-- block blast damage and camera shake).

RailsState.gunners = RailsState.gunners or {} -- source -> { trainId, carIndex, carId, carType, lastShotMs, barrel, heat, heatAt, overheatedUntil, yaw, pitch }

local DEFAULT_MG_AMMO = { 'ammo762mmBulletBall', 'ammo762mmBulletAP', 'ammo762mmBulletHP', 'ammo9mmBulletBall' }
local DEFAULT_CANNON_AMMO = { 'ammoRocketHE', 'ammoRocketFrag', 'ammoShotgunSlug', 'ammo762mmBulletAP' }

local function turretSpec(carType)
    local def = D8Rails.CarDef(carType)
    if (def and def.turretMode == 'cannon') or carType == 'cannonwagon' then
        local c = type(Config.CannonWagon) == 'table' and Config.CannonWagon or {}
        return {
            mode = 'cannon',
            badge = '105MM HE',
            cfg = c,
            ammo = (type(c.AmmoItems) == 'table' and #c.AmmoItems > 0) and c.AmmoItems or DEFAULT_CANNON_AMMO,
            fireRateMs = math.max(500, tonumber(c.FireRateMs) or 2200),
            maxRange = math.min(180, tonumber(c.MaxRange) or 135),
            requireAmmo = c.RequireAmmo ~= false,
        }
    end
    local c = type(Config.GunWagon) == 'table' and Config.GunWagon or {}
    return {
        mode = 'mg',
        badge = 'TWIN 7.62',
        cfg = c,
        ammo = (type(c.AmmoItems) == 'table' and #c.AmmoItems > 0) and c.AmmoItems or DEFAULT_MG_AMMO,
        fireRateMs = math.max(80, tonumber(c.FireRateMs) or 150),
        maxRange = math.min(120, tonumber(c.MaxRange) or 100),
        requireAmmo = c.RequireAmmo ~= false,
    }
end

local function isTurretCar(trainId, carIndex)
    local live = GetTrain(trainId)
    local car = live and live.cars and live.cars[carIndex]
    return car ~= nil and D8Rails.IsTurretCar(car.type), car, live
end

function RailsHasGunner(trainId, carIndex)
    local live = GetTrain(trainId)
    local car = carIndex and live and live.cars and live.cars[carIndex]
    for src, rec in pairs(RailsState.gunners) do
        if rec.trainId == trainId then
            if not carIndex then return src end
            if (car and car.id and rec.carId == car.id) or rec.carIndex == carIndex then return src end
        end
    end
    return nil
end

local function countTurretAmmo(trainId, carIndex, spec)
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    local store = sid and RailsState.cartStorage[sid]
    if not store or type(store.items) ~= 'table' then return 0 end
    local allowed = {}
    for _, name in ipairs(spec.ammo) do allowed[name] = true end
    local total = 0
    for _, e in ipairs(store.items) do
        if e.save ~= false and allowed[e.name] then
            total = total + (tonumber(e.count) or 0)
        end
    end
    return total
end

local function consumeOneRound(trainId, carIndex, spec)
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    if not sid and RailsBindCartStorage then sid = RailsBindCartStorage(trainId, carIndex, nil) end
    if not sid or not RailsStoreTake then return nil end
    for _, name in ipairs(spec.ammo) do
        if RailsStoreTake(sid, name, 1) > 0 then
            if RailsUpdateCartWeight then RailsUpdateCartWeight(trainId, carIndex) end
            return name
        end
    end
    return nil
end

local function decayHeat(rec, now, c)
    local cool = math.max(1.0, tonumber(c.CooldownSeconds) or 3.5)
    local maxH = math.max(4, tonumber(c.OverheatShots) or 32)
    local dt = math.max(0, (now - (rec.heatAt or now)) / 1000.0)
    rec.heat = math.max(0, (rec.heat or 0) - dt * (maxH / cool))
    rec.heatAt = now
    if rec.overheatedUntil and now >= rec.overheatedUntil then
        rec.overheatedUntil = nil
        rec.heat = 0
    end
end

function RailsUnseatGunner(source, exitPos, why)
    local rec = RailsState.gunners[source]
    if not rec then return false end
    RailsState.gunners[source] = nil
    local trainId, carIndex = rec.trainId, rec.carIndex
    local who = GetPlayer(source)
    RailsLog(('%s left weapon turret (%s) of train #%d (%s).'):format(
        who and who.name or ('player ' .. tostring(source)), tostring(rec.carType or 'turret'), trainId, why or 'left'))
    TriggerClientEvent('d8-rails:turretSeat', source, false)

    if type(exitPos) == 'table' and exitPos.x and exitPos.y and exitPos.z then
        local live = GetTrain(trainId)
        local ref = (live and GetTrainCarPosition(trainId, carIndex)) or (live and live.front)
        if ref and RailsDist3(ref, exitPos) <= 8.0 then
            SetPlayerPosition(source, { x = exitPos.x, y = exitPos.y + 0.1, z = exitPos.z })
        end
    end

    if RailsSendDrivers then RailsSendDrivers() end
    TriggerEvent('d8-rails:gunnerExited', source, trainId, carIndex)
    return true
end

function RailsUnseatTrainGunners(trainId)
    local list = {}
    for src, rec in pairs(RailsState.gunners) do
        if rec.trainId == trainId then list[#list + 1] = src end
    end
    for _, src in ipairs(list) do
        RailsUnseatGunner(src, nil, 'train removed')
    end
end

function RailsRebindGunners(trainA, trainB)
    local liveA = trainA and GetTrain(trainA)
    local liveB = trainB and GetTrain(trainB)
    local function locate(carId)
        if not carId then return nil end
        for _, pair in ipairs({ { trainA, liveA }, { trainB, liveB } }) do
            local tid, live = pair[1], pair[2]
            for i, c in ipairs(live and live.cars or {}) do
                if c.id == carId then return tid, i end
            end
        end
        return nil
    end
    for src, rec in pairs(RailsState.gunners) do
        if rec.trainId == trainA or rec.trainId == trainB then
            local nt, ni = locate(rec.carId)
            if nt and ni then
                rec.trainId, rec.carIndex = nt, ni
            end
        end
    end
    if RailsSendDrivers then RailsSendDrivers() end
end

local function boardTurret(source, trainId, carIndex)
    local okCar, car = isTurretCar(trainId, carIndex)
    if not okCar then
        Notify(source, 'This rail car has no weapon turret.')
        return
    end
    if type(IsPlayerDowned) == 'function' and IsPlayerDowned(source) then return end
    local existing = RailsHasGunner(trainId, carIndex)
    if existing and existing ~= source then
        Notify(source, 'Someone is already manning this turret.')
        return
    end

    local p = GetPlayer(source)
    if not p or not p.position then return end
    local cp = GetTrainCarPosition(trainId, carIndex)
    if cp and RailsDist3(p.position, cp) > 9.0 then
        Notify(source, ('Move closer to the %s.'):format(D8Rails.CarLabel(car.type)))
        return
    end

    if RailsState.driverToTrain[source] and RailsUnseatDriver then
        RailsUnseatDriver(source, nil, 'manned weapon turret')
    end
    if RailsState.passengers and RailsState.passengers[source] and RailsUnseatPassenger then
        RailsUnseatPassenger(source, nil, 'manned weapon turret')
    end
    if RailsState.gunners[source] then
        RailsState.gunners[source] = nil
    end

    local spec = turretSpec(car.type)
    local now = GetGameTimer()
    RailsState.gunners[source] = {
        trainId = trainId,
        carIndex = carIndex,
        carId = car.id,
        carType = car.type,
        lastShotMs = 0,
        barrel = 'L',
        heat = 0,
        heatAt = now,
        yaw = 0,
        pitch = 0,
    }
    local ammo = spec.requireAmmo and countTurretAmmo(trainId, carIndex, spec) or -1
    TriggerClientEvent('d8-rails:turretSeat', source, trainId, carIndex, {
        carType = car.type,
        label = D8Rails.CarLabel(car.type),
        mode = spec.mode,
        badge = spec.badge,
        ammo = ammo,
        requireAmmo = spec.requireAmmo,
        maxHeat = spec.mode == 'cannon' and spec.fireRateMs or (tonumber(spec.cfg.OverheatShots) or 32),
        fireRateMs = spec.fireRateMs,
        maxRange = spec.maxRange,
    })
    if RailsSendDrivers then RailsSendDrivers() end
    TriggerEvent('d8-rails:gunnerEntered', source, trainId, carIndex)
end

RegisterNetEvent('d8-rails:enterTurret', {
    rate = 3,
    burst = 5,
    maxBytes = 128,
    args = { 'integer', 'integer' },
}, function(trainId, carIndex)
    local source = source
    boardTurret(source, trainId, carIndex)
end)

RegisterNetEvent('d8-rails:leaveTurret', {
    rate = 3,
    burst = 5,
    maxBytes = 256,
    args = { 'table?', 'string?' },
}, function(exitPos, why)
    local source = source
    RailsUnseatGunner(source, exitPos, why and ('client: ' .. why:sub(1, 120)) or 'pressed F')
end)

RegisterNetEvent('d8-rails:turretCar', {
    rate = 5,
    burst = 10,
    maxBytes = 64,
    args = { 'integer', 'integer' },
}, function(trainId, carIndex)
    local source = source
    local rec = RailsState.gunners[source]
    if not rec then return end
    local okCar, car = isTurretCar(trainId, carIndex)
    if not okCar or not rec.carId or car.id ~= rec.carId then return end -- the same wagon in another train, never another wagon
    rec.trainId, rec.carIndex, rec.carId, rec.carType = trainId, carIndex, car.id, car.type
    if RailsSendDrivers then RailsSendDrivers() end
end)

RegisterNetEvent('d8-rails:turretAim', {
    rate = 14,
    burst = 20,
    maxBytes = 96,
    args = { 'number', 'number' },
}, function(yaw, pitch)
    local source = source
    local rec = RailsState.gunners[source]
    if not rec then return end
    pitch = math.max(-38, math.min(18, pitch))
    rec.yaw, rec.pitch = yaw % 360, pitch
    TriggerClientEvent('d8-rails:turretAim', -1, rec.trainId, rec.carIndex, rec.yaw, rec.pitch, source)
end)

-- What a player's game says it hit counts only when it can be true: a real place within reach of the wagon, and an entity
-- that is there. nil: a shot into the air.
local function checkedHit(rec, spec, hit)
    local car = GetTrainCarPosition(rec.trainId, rec.carIndex)
    if not car or type(hit) ~= 'table' or type(hit.pos) ~= 'table' then return nil end
    local function place(p)
        local x, y, z = tonumber(p.x or p[1]), tonumber(p.y or p[2]), tonumber(p.z or p[3])
        if not x or not y or not z or x ~= x or y ~= y or z ~= z then return nil end
        return { x = x, y = y, z = z }
    end
    local pos = place(hit.pos)
    if not pos or RailsDist3(car, pos) > spec.maxRange + 12.0 then return nil end
    local good = { pos = pos }
    if hit.kind == 'entity' and tonumber(hit.entityId) then
        local id = math.floor(tonumber(hit.entityId))
        local ok, there = pcall(GetEntityCoords, id)
        -- it may have run on while the shot was on its way
        if ok and there and RailsDist3(there, pos) <= 8.0 then good.kind, good.entityId = 'entity', id end
    elseif hit.kind == 'block' and type(hit.blockPos) == 'table' then
        local block = place(hit.blockPos)
        if block and RailsDist3(block, pos) <= 3.0 then good.kind, good.blockPos = 'block', block end
    end
    return good
end

local function fireCannon(source, rec, spec, yaw, pitch, hit, now)
    local c = spec.cfg
    local ammoType = 'ammoRocketHE'
    if spec.requireAmmo then
        ammoType = consumeOneRound(rec.trainId, rec.carIndex, spec)
        if not ammoType then
            rec.lastShotMs = now
            local cp = GetTrainCarPosition(rec.trainId, rec.carIndex)
            if cp then TriggerClientEvent('d8-rails:sound', -1, 'gun_empty', { x = cp.x, y = cp.y + 2.6, z = cp.z }, 0.8) end
            TriggerClientEvent('d8-rails:turretState', source, {
                mode = 'cannon', ammo = 0, heat = 0, maxHeat = spec.fireRateMs, overheated = false, empty = true,
            })
            return
        end
    end

    rec.lastShotMs = now
    pitch = math.max(-38, math.min(18, pitch))
    rec.yaw, rec.pitch = yaw % 360, pitch

    local directDmg = tonumber(c.DirectDamage) or 420
    local splashDmg = tonumber(c.SplashDamage) or 280
    local blastRadius = math.max(2.0, math.min(18.0, tonumber(c.BlastRadius) or 7.5))
    local push = tonumber(c.Knockback) or 18.0
    if ammoType == 'ammoRocketFrag' then
        splashDmg = math.floor(splashDmg * 1.25)
        blastRadius = blastRadius + 1.5
    elseif ammoType == 'ammoShotgunSlug' then
        directDmg = math.floor(directDmg * 0.72)
        splashDmg = math.floor(splashDmg * 0.60)
        blastRadius = math.max(3.5, blastRadius * 0.65)
    elseif ammoType == 'ammo762mmBulletAP' then
        directDmg = math.floor(directDmg * 0.62)
        splashDmg = math.floor(splashDmg * 0.50)
        blastRadius = math.max(3.0, blastRadius * 0.55)
    end

    local carPos = GetTrainCarPosition(rec.trainId, rec.carIndex)
    if carPos and type(TriggerCameraShake) == 'function' then
        pcall(TriggerCameraShake, carPos.x, carPos.y + 2.6, carPos.z, 32.0, 1.35, 0.48, 16)
    end

    local hitPos = type(hit) == 'table' and type(hit.pos) == 'table' and hit.pos or nil
    if carPos and hitPos and RailsDist3(carPos, hitPos) <= spec.maxRange + 12.0 then
        local anyHit, anyKill = false, false
        local directId = nil

        -- Direct entity hit (full impact damage + heavy ragdoll throw)
        if hit.kind == 'entity' and tonumber(hit.entityId) and type(DamageEntity) == 'function' then
            directId = math.floor(tonumber(hit.entityId))
            local dist = math.max(0.5, RailsDist3(carPos, hitPos))
            local vel = vector3((hitPos.x - carPos.x) / dist * push, 5.5, (hitPos.z - carPos.z) / dist * push)
            local ok, killed = DamageEntity(directId, directDmg, {
                type = 'explosive',
                velocity = vel,
                ragdoll = 3.2,
                dismember = 3,
                blood = true,
                by = source,
                xp = 1,
            })
            if ok then
                anyHit = true
                if killed == true then anyKill = true end
            end
        end

        -- Explosive AoE blast across all zombies/animals in BlastRadius
        if type(GetEntitiesInArea) == 'function' and type(DamageEntity) == 'function' then
            local okList, list = pcall(GetEntitiesInArea, hitPos, blastRadius, { 'zombie', 'animal' })
            if okList and type(list) == 'table' then
                for _, ent in ipairs(list) do
                    if ent.id and ent.id ~= directId then
                        local d = tonumber(ent.distance) or 0
                        local scale = math.max(0.25, 1.0 - (d / blastRadius))
                        local dmg = math.max(15, math.floor(splashDmg * scale))
                        local ep = ent.pos
                        local vel = nil
                        if ep then
                            local dx, dz = ep.x - hitPos.x, ep.z - hitPos.z
                            local hlen = math.max(0.4, math.sqrt(dx * dx + dz * dz))
                            local spd = push * scale
                            vel = vector3((dx / hlen) * spd, 2.5 + 4.0 * scale, (dz / hlen) * spd)
                        end
                        local ok, killed = DamageEntity(ent.id, dmg, {
                            type = 'explosive',
                            velocity = vel,
                            ragdoll = 2.8,
                            dismember = scale >= 0.55 and 2 or 1,
                            blood = true,
                            by = source,
                            xp = 1,
                        })
                        if ok then
                            anyHit = true
                            if killed == true then anyKill = true end
                        end
                    end
                end
            end
        end

        if anyHit then
            TriggerClientEvent('d8-rails:turretHit', source, anyKill)
        end

        -- Explosive area block damage (respects land claims / protected areas)
        if c.DamageBlocks ~= false and type(DamageBlocksInRadius) == 'function' then
            local bRad = math.max(1.0, math.min(8.0, tonumber(c.BlockRadius) or 3.5))
            local bDmg = tonumber(c.BlockDamage) or 180
            pcall(DamageBlocksInRadius, hitPos.x, hitPos.y, hitPos.z, bRad, bDmg, { respectProtection = true })
        end

        if type(TriggerCameraShake) == 'function' then
            pcall(TriggerCameraShake, hitPos.x, hitPos.y, hitPos.z, blastRadius * 4.5, 2.2, 0.72, 14)
        end
    end

    TriggerClientEvent('d8-rails:turretShot', -1, rec.trainId, rec.carIndex, 'Main', rec.yaw, rec.pitch, hitPos, 'cannon')
    local leftAmmo = spec.requireAmmo and countTurretAmmo(rec.trainId, rec.carIndex, spec) or -1
    TriggerClientEvent('d8-rails:turretState', source, {
        mode = 'cannon',
        ammo = leftAmmo,
        heat = spec.fireRateMs,
        maxHeat = spec.fireRateMs,
        overheated = false,
        empty = false,
        reloadingMs = spec.fireRateMs,
    })
end

RegisterNetEvent('d8-rails:turretFire', {
    rate = 12,
    burst = 18,
    maxBytes = 320,
    args = { 'number', 'number', 'table?' },
}, function(yaw, pitch, hit)
    local source = source
    local rec = RailsState.gunners[source]
    if not rec then return end
    local now = GetGameTimer()
    local spec = turretSpec(rec.carType)
    if now - (rec.lastShotMs or 0) < (spec.fireRateMs - 25) then return end
    hit = checkedHit(rec, spec, hit)

    if spec.mode == 'cannon' then
        fireCannon(source, rec, spec, yaw, pitch, hit, now)
        return
    end

    local c = spec.cfg
    decayHeat(rec, now, c)
    local maxHeat = math.max(4, tonumber(c.OverheatShots) or 32)
    if rec.overheatedUntil and now < rec.overheatedUntil then
        TriggerClientEvent('d8-rails:turretState', source, {
            mode = 'mg',
            ammo = spec.requireAmmo and countTurretAmmo(rec.trainId, rec.carIndex, spec) or -1,
            heat = maxHeat,
            maxHeat = maxHeat,
            overheated = true,
            empty = false,
        })
        return
    end

    local ammoType = 'ammo762mmBulletBall'
    if spec.requireAmmo then
        ammoType = consumeOneRound(rec.trainId, rec.carIndex, spec)
        if not ammoType then
            rec.lastShotMs = now
            local cp = GetTrainCarPosition(rec.trainId, rec.carIndex)
            if cp then TriggerClientEvent('d8-rails:sound', -1, 'gun_empty', { x = cp.x, y = cp.y + 2.5, z = cp.z }, 0.7) end
            TriggerClientEvent('d8-rails:turretState', source, {
                mode = 'mg', ammo = 0, heat = rec.heat, maxHeat = maxHeat, overheated = false, empty = true,
            })
            return
        end
    end

    rec.lastShotMs = now
    local barrel = rec.barrel == 'L' and 'R' or 'L'
    rec.barrel = barrel
    pitch = math.max(-38, math.min(18, pitch))
    rec.yaw, rec.pitch = yaw % 360, pitch
    rec.heat = (rec.heat or 0) + 1
    if rec.heat >= maxHeat then
        rec.overheatedUntil = now + math.floor((tonumber(c.CooldownSeconds) or 3.5) * 1000)
    end

    local baseDmg = tonumber(c.Damage) or 85
    if ammoType == 'ammo762mmBulletAP' then baseDmg = math.floor(baseDmg * 1.25)
    elseif ammoType == 'ammo762mmBulletHP' then baseDmg = math.floor(baseDmg * 1.15)
    elseif ammoType == 'ammo9mmBulletBall' then baseDmg = math.floor(baseDmg * 0.75) end

    local carPos = GetTrainCarPosition(rec.trainId, rec.carIndex)
    local hitPos = type(hit) == 'table' and type(hit.pos) == 'table' and hit.pos or nil
    if carPos and type(hit) == 'table' then
        if hit.kind == 'entity' and tonumber(hit.entityId) then
            local eid = math.floor(tonumber(hit.entityId))
            local dist = hitPos and RailsDist3(carPos, hitPos) or 0
            if dist <= spec.maxRange + 8.0 and type(DamageEntity) == 'function' then
                local push = tonumber(c.Knockback) or 7.5
                local vel = nil
                if hitPos and dist > 0.5 then
                    local nx = (hitPos.x - carPos.x) / dist
                    local nz = (hitPos.z - carPos.z) / dist
                    vel = vector3(nx * push, 1.4, nz * push)
                end
                local dismember = (math.random() < (tonumber(c.CritDismemberChance) or 0.28)) and 1 or 0
                local ok, killed = DamageEntity(eid, baseDmg, {
                    type = 'piercing',
                    velocity = vel,
                    ragdoll = 1.4,
                    dismember = dismember,
                    blood = true,
                    by = source,
                    xp = 1,
                })
                if ok and killed == true then
                    TriggerClientEvent('d8-rails:turretHit', source, true)
                elseif ok then
                    TriggerClientEvent('d8-rails:turretHit', source, false)
                end
            end
        elseif hit.kind == 'block' and c.DamageBlocks ~= false and type(hit.blockPos) == 'table' then
            local bx, by, bz = math.floor(tonumber(hit.blockPos.x) or 0), math.floor(tonumber(hit.blockPos.y) or 0), math.floor(tonumber(hit.blockPos.z) or 0)
            local dist = RailsDist3(carPos, { x = bx, y = by, z = bz })
            if dist <= spec.maxRange + 4.0 and type(DamageBlocksInRadius) == 'function' then
                local b = GetBlock and GetBlock(bx, by, bz)
                if b and not D8Rails.IsNonSolidBlockName(b.name) then
                    -- leaves land claims, trader areas and protected areas alone
                    pcall(DamageBlocksInRadius, bx + 0.5, by + 0.5, bz + 0.5, 0.6, tonumber(c.BlockDamage) or 25, { respectProtection = true })
                end
            end
        end
    end

    TriggerClientEvent('d8-rails:turretShot', -1, rec.trainId, rec.carIndex, barrel, rec.yaw, rec.pitch, hitPos, 'mg')
    local leftAmmo = spec.requireAmmo and countTurretAmmo(rec.trainId, rec.carIndex, spec) or -1
    TriggerClientEvent('d8-rails:turretState', source, {
        mode = 'mg',
        ammo = leftAmmo,
        heat = rec.heat,
        maxHeat = maxHeat,
        overheated = rec.overheatedUntil ~= nil,
        empty = false,
    })
end)

RegisterCommand('railturret', function(source)
    if RailsState.gunners[source] then
        RailsUnseatGunner(source, nil, '/railturret')
        return
    end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    local bestT, bestC, bestD = nil, nil, 8.0
    for _, tid in ipairs(GetTrains() or {}) do
        local live = GetTrain(tid)
        for i, c in ipairs(live and live.cars or {}) do
            if D8Rails.IsTurretCar(c.type) then
                local cp = GetTrainCarPosition(tid, i)
                local d = cp and RailsDist3(cp, p.position)
                if d and d < bestD then bestT, bestC, bestD = tid, i, d end
            end
        end
    end
    if not bestT then
        Notify(source, 'Stand next to an Armored Gun Wagon or Rail Cannon Wagon to man the turret.')
        return
    end
    boardTurret(source, bestT, bestC)
end, false)

AddEventHandler('playerDowned', function(player)
    if player and player.source then RailsUnseatGunner(player.source, nil, 'went down') end
end)

AddEventHandler('playerDied', function(player)
    if player and player.source then RailsUnseatGunner(player.source, nil, 'died') end
end)

AddEventHandler('playerDropped', function(player)
    if player and player.source then RailsUnseatGunner(player.source, nil, 'disconnected') end
end)
