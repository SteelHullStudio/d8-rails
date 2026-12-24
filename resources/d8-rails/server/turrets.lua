-- d8-rails armored gun wagon turret: manning, 360-deg aim sync, ammo consumption from the wagon locker,
-- overheating, real entity & block damage via DamageEntity / SetBlockDamage, and synchronized shot effects.

RailsState.gunners = RailsState.gunners or {} -- source -> { trainId, carIndex, carId, lastShotMs, barrel, heat, heatAt, overheatedUntil, yaw, pitch }

local DEFAULT_AMMO = { 'ammo762mmBulletBall', 'ammo762mmBulletAP', 'ammo762mmBulletHP', 'ammo9mmBulletBall' }

local function gcfg() return type(Config.GunWagon) == 'table' and Config.GunWagon or {} end

local function ammoList()
    local c = gcfg()
    return (type(c.AmmoItems) == 'table' and #c.AmmoItems > 0) and c.AmmoItems or DEFAULT_AMMO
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

local function countTurretAmmo(trainId, carIndex)
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    local store = sid and RailsState.cartStorage[sid]
    if not store or type(store.items) ~= 'table' then return 0 end
    local allowed = {}
    for _, name in ipairs(ammoList()) do allowed[name] = true end
    local total = 0
    for _, e in ipairs(store.items) do
        if e.save ~= false and allowed[e.name] then
            total = total + (tonumber(e.count) or 0)
        end
    end
    return total
end

local function consumeOneRound(trainId, carIndex)
    local smap = RailsState.carStorageMap[trainId]
    local sid = smap and smap[carIndex]
    if not sid and RailsBindCartStorage then sid = RailsBindCartStorage(trainId, carIndex, nil) end
    if not sid or not RailsStoreTake then return nil end
    for _, name in ipairs(ammoList()) do
        if RailsStoreTake(sid, name, 1) > 0 then
            if RailsUpdateCartWeight then RailsUpdateCartWeight(trainId, carIndex) end
            return name
        end
    end
    return nil
end

local function decayHeat(rec, now)
    local c = gcfg()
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
    RailsLog(('%s left gun turret of train #%d (%s).'):format(
        who and who.name or ('player ' .. tostring(source)), trainId, why or 'left'))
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
        Notify(source, 'Move closer to the Armored Gun Wagon.')
        return
    end

    if RailsState.driverToTrain[source] and RailsUnseatDriver then
        RailsUnseatDriver(source, nil, 'manned gun turret')
    end
    if RailsState.passengers and RailsState.passengers[source] and RailsUnseatPassenger then
        RailsUnseatPassenger(source, nil, 'manned gun turret')
    end
    if RailsState.gunners[source] then
        RailsState.gunners[source] = nil
    end

    local now = GetGameTimer()
    RailsState.gunners[source] = {
        trainId = trainId,
        carIndex = carIndex,
        carId = car.id,
        lastShotMs = 0,
        barrel = 'L',
        heat = 0,
        heatAt = now,
        yaw = 0,
        pitch = 0,
    }
    local requireAmmo = gcfg().RequireAmmo ~= false
    local ammo = requireAmmo and countTurretAmmo(trainId, carIndex) or -1
    TriggerClientEvent('d8-rails:turretSeat', source, trainId, carIndex, {
        ammo = ammo,
        requireAmmo = requireAmmo,
        maxHeat = tonumber(gcfg().OverheatShots) or 32,
        fireRateMs = tonumber(gcfg().FireRateMs) or 150,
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
    if not okCar then return end
    rec.trainId, rec.carIndex, rec.carId = trainId, carIndex, car.id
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
    local c = gcfg()
    local rateMs = math.max(80, tonumber(c.FireRateMs) or 150)
    if now - (rec.lastShotMs or 0) < (rateMs - 20) then return end

    decayHeat(rec, now)
    local maxHeat = math.max(4, tonumber(c.OverheatShots) or 32)
    if rec.overheatedUntil and now < rec.overheatedUntil then
        TriggerClientEvent('d8-rails:turretState', source, {
            ammo = c.RequireAmmo ~= false and countTurretAmmo(rec.trainId, rec.carIndex) or -1,
            heat = maxHeat,
            maxHeat = maxHeat,
            overheated = true,
            empty = false,
        })
        return
    end

    local requireAmmo = c.RequireAmmo ~= false
    local ammoType = 'ammo762mmBulletBall'
    if requireAmmo then
        ammoType = consumeOneRound(rec.trainId, rec.carIndex)
        if not ammoType then
            rec.lastShotMs = now
            local cp = GetTrainCarPosition(rec.trainId, rec.carIndex)
            if cp then TriggerClientEvent('d8-rails:sound', -1, 'gun_empty', { x = cp.x, y = cp.y + 2.5, z = cp.z }, 0.7) end
            TriggerClientEvent('d8-rails:turretState', source, { ammo = 0, heat = rec.heat, maxHeat = maxHeat, overheated = false, empty = true })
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

    -- Apply real damage to entities or blocks validated within turret range.
    local maxRange = math.min(120, tonumber(c.MaxRange) or 100)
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
            if dist <= maxRange + 8.0 and type(DamageEntity) == 'function' then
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
            if dist <= maxRange + 4.0 and type(SetBlockDamage) == 'function' then
                local b = GetBlock and GetBlock(bx, by, bz)
                if b and not D8Rails.IsNonSolidBlockName(b.name) then
                    local cur = tonumber(b.damage) or 0
                    pcall(SetBlockDamage, bx, by, bz, cur + (tonumber(c.BlockDamage) or 25))
                end
            end
        end
    end

    TriggerClientEvent('d8-rails:turretShot', -1, rec.trainId, rec.carIndex, barrel, rec.yaw, rec.pitch, hitPos)
    local leftAmmo = requireAmmo and countTurretAmmo(rec.trainId, rec.carIndex) or -1
    TriggerClientEvent('d8-rails:turretState', source, {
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
        Notify(source, 'Stand next to an Armored Gun Wagon to man the turret.')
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
