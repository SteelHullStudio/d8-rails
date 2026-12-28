-- d8-rails client weapon turrets: 1st/3rd person turret aiming via SetObjectChildRotation for both the
-- Armored Gun Wagon (twin 7.62mm HMG) and Heavy Rail Cannon Wagon (105mm HE artillery with hydraulic recoil,
-- blast flash, impact explosion particles, breech reload audio, camera shake and NUI gunner HUD / reticle).

local turretTrain = nil
local turretCar = nil
local turretObj = nil
local turretCarType = 'gunwagon'
local turretCfg = { mode = 'mg', badge = 'TWIN 7.62', ammo = -1, maxHeat = 32, fireRateMs = 150, maxRange = 100, heat = 0, overheated = false }
local turretFireHeld = false
local lastAimSentMs = 0
local lastAimYaw, lastAimPitch = 0, 0
local lastShotClientMs = 0
local reloadEndsAtMs = 0
local flashTimers = {} -- obj -> { child = name, untilMs = ms }
local blastParticle = false -- lazily resolved from GetGameParticles()

function RailsIsInTurret() return turretTrain ~= nil end
function RailsTurretCar() return turretTrain, turretCar, turretObj, turretCarType end

local function resolveBlastParticle()
    if blastParticle ~= false then return blastParticle end
    blastParticle = nil
    if type(GetGameParticles) ~= 'function' then return nil end
    local ok, list = pcall(GetGameParticles)
    if not ok or type(list) ~= 'table' then return nil end
    local preferred = { 'p_explosion', 'p_smoke_explosion', 'p_blockdestroy_stone', 'p_smokePlume' }
    local set = {}
    for _, n in ipairs(list) do set[n] = true end
    for _, p in ipairs(preferred) do
        if set[p] then blastParticle = p return p end
    end
    for _, n in ipairs(list) do
        if string.find(string.lower(n), 'explos', 1, true) then blastParticle = n return n end
    end
    return nil
end

local function spawnMuzzleSmoke(pos)
    if type(pos) ~= 'table' or not pos.x or type(CreateObject) ~= 'function' then return end
    local ok, obj = pcall(CreateObject, 'game:ParticleEffects/p_smokePlume.prefab', { x = pos.x, y = pos.y, z = pos.z })
    if ok and obj then
        CreateThread(function()
            Wait(1100)
            pcall(DeleteObject, obj)
        end)
    end
end

local function spawnImpactBlast(pos)
    if type(pos) ~= 'table' or not pos.x or type(CreateObject) ~= 'function' then return end
    local pname = resolveBlastParticle()
    if not pname then return end
    local ok, obj = pcall(CreateObject, 'game:ParticleEffects/' .. pname .. '.prefab', { x = pos.x, y = pos.y + 0.35, z = pos.z })
    if ok and obj then
        CreateThread(function()
            Wait(2600)
            pcall(DeleteObject, obj)
        end)
    end
end

local function sendTurretHud(visible)
    local heat = turretCfg.heat or 0
    local maxH = turretCfg.maxHeat or 32
    if turretCfg.mode == 'cannon' then
        local rem = math.max(0, reloadEndsAtMs - GetGameTimer())
        maxH = math.max(1, tonumber(turretCfg.fireRateMs) or 2200)
        heat = maxH - rem
    end
    SendNUIMessage({
        type = 'turretHud',
        visible = visible == true,
        data = visible and {
            mode = turretCfg.mode or 'mg',
            badge = turretCfg.badge or 'TWIN 7.62',
            ammo = turretCfg.ammo,
            requireAmmo = turretCfg.requireAmmo ~= false,
            heat = heat,
            maxHeat = maxH,
            overheated = turretCfg.overheated == true,
            reloading = turretCfg.mode == 'cannon' and (reloadEndsAtMs > GetGameTimer()),
        } or nil,
    })
end

function RailsLeaveTurretLocal(at)
    if not turretTrain then return end
    turretFireHeld = false
    reloadEndsAtMs = 0
    DetachPlayer(at and { at = at } or nil)
    turretTrain, turretCar, turretObj, turretCarType = nil, nil, nil, 'gunwagon'
    sendTurretHud(false)
end

-- Applies yaw (Y) and pitch (X) to a weapon wagon's turret hierarchy.
local function applyTurretRot(obj, yaw, pitch)
    if not obj or type(SetObjectChildRotation) ~= 'function' then return end
    SetObjectChildRotation(obj, 'Turret_Yaw', yaw)
    SetObjectChildRotation(obj, 'Turret_Pitch', { x = pitch, y = 0, z = 0 })
end

-- Flashes the firing barrel's 3D muzzle star + dynamic point light.
local function flashMuzzle(obj, barrel, mode)
    if not obj then return end
    local flashChild, dur
    if mode == 'cannon' or barrel == 'Main' then
        flashChild = 'Flash_Main'
        dur = 130
    else
        flashChild = barrel == 'L' and 'Flash_L' or 'Flash_R'
        local otherChild = barrel == 'L' and 'Flash_R' or 'Flash_L'
        SetObjectChildVisible(obj, otherChild, false)
        dur = 70
    end
    SetObjectChildVisible(obj, flashChild, true)
    SetObjectChildVisible(obj, 'Light_Muzzle_Beam', true)
    SetObjectEmission(obj, 'MuzzleFlash', 1.0)
    flashTimers[obj] = { child = flashChild, untilMs = GetGameTimer() + dur }
end

RegisterNetEvent('d8-rails:turretSeat', function(trainId, carIdx, cfg)
    if not trainId then
        RailsLeaveTurretLocal(turretTrain and RailsWreckExit(turretTrain, turretObj))
        return
    end
    turretTrain = trainId
    turretCar = tonumber(carIdx) or 1
    turretCfg = type(cfg) == 'table' and cfg or { mode = 'mg', badge = 'TWIN 7.62', ammo = -1, maxHeat = 32, fireRateMs = 150, maxRange = 100 }
    turretCarType = turretCfg.carType or 'gunwagon'
    turretCfg.heat = 0
    turretCfg.overheated = false
    reloadEndsAtMs = 0
    local obj = GetTrainCarObject(trainId, turretCar)
    local def = D8Rails.CarDef(turretCarType) or D8Rails.Cars.gunwagon
    local cv = def and def.cabView or {}
    local ok = false
    if obj then
        -- Default to 1st-person iron-sight view (V switches smoothly to 3rd-person over-turret view!)
        local called, res, err = pcall(AttachPlayerToObject, obj, 'Seat_Gunner', {
            thirdPerson = false,
            eye = cv.eye or { x = 0, y = 0.02, z = 0.04, pitch = 0 },
            camera = cv.camera or { distance = 5.5, height = 1.4, pitch = 12, child = 'Cam_3P' },
            hands = false,
        })
        ok = called and (res == true or err == 'no game')
        if ok and type(SetCameraView) == 'function' then SetCameraView('first') end
    end
    if not ok then
        turretTrain, turretCar, turretObj = nil, nil, nil
        Notify('Could not man the turret right now.', { type = 'error' })
        TriggerServerEvent('d8-rails:leaveTurret', nil, 'attach failed')
        return
    end
    turretObj = obj
    sendTurretHud(true)
    if turretCfg.mode == 'cannon' then
        Notify('Manned Heavy Rail Cannon. LMB: fire 105mm HE shell, V: 1st/3rd camera, F: exit.')
    else
        Notify('Manned Armored Gun Wagon turret. Hold LMB: fire, V: 1st/3rd camera, F: exit.')
    end
end)

RegisterNetEvent('d8-rails:turretState', function(st)
    if not turretTrain or type(st) ~= 'table' then return end
    turretCfg.ammo = st.ammo
    turretCfg.heat = st.heat or 0
    turretCfg.maxHeat = st.maxHeat or turretCfg.maxHeat or 32
    turretCfg.overheated = st.overheated == true
    if tonumber(st.reloadingMs) and tonumber(st.reloadingMs) > 0 then
        reloadEndsAtMs = GetGameTimer() + tonumber(st.reloadingMs)
    end
    if st.empty then
        if turretCfg.mode == 'cannon' then
            Notify('Cannon out of shells! Load HE/Frag rockets, slugs or AP rounds into the ammo bunker (E).', { type = 'error' })
        else
            Notify('Turret out of ammo! Load 7.62mm or 9mm rounds into the wagon ammo locker (E).', { type = 'error' })
        end
    end
    sendTurretHud(true)
end)

RegisterNetEvent('d8-rails:turretHit', function(killed)
    SendNUIMessage({ type = 'turretHit', killed = killed == true })
end)

RegisterNetEvent('d8-rails:turretAim', function(trainId, carIdx, yaw, pitch, gunnerSource)
    if turretTrain == trainId and turretCar == carIdx then return end -- local gunner updates at 40 Hz
    local obj = GetTrainCarObject(trainId, carIdx)
    if obj then applyTurretRot(obj, yaw, pitch) end
end)

RegisterNetEvent('d8-rails:turretShot', function(trainId, carIdx, barrel, yaw, pitch, hitPos, mode)
    local obj = GetTrainCarObject(trainId, carIdx)
    if not obj then return end
    if not (turretTrain == trainId and turretCar == carIdx) then
        applyTurretRot(obj, yaw, pitch)
    end
    if mode == 'cannon' or barrel == 'Main' then
        PlayModelAnimation(obj, 'Fire', { layer = 0 })
        flashMuzzle(obj, 'Main', 'cannon')
        local muz = GetObjectChildPosition(obj, 'Muzzle_Main') or GetObjectChildPosition(obj)
        if muz and RailsPlaySound then
            RailsPlaySound('cannon_fire', muz, 1.0)
            spawnMuzzleSmoke(muz)
            CreateThread(function()
                Wait(950)
                local cur = GetTrainCarObject(trainId, carIdx)
                local p = (cur and (GetObjectChildPosition(cur, 'Muzzle_Main') or GetObjectChildPosition(cur))) or muz
                if p and RailsPlaySound then RailsPlaySound('cannon_reload', p, 0.85) end
            end)
        end
        if hitPos then spawnImpactBlast(hitPos) end
    else
        PlayModelAnimation(obj, barrel == 'L' and 'Fire_L' or 'Fire_R', { layer = 0 })
        flashMuzzle(obj, barrel, 'mg')
        local muz = GetObjectChildPosition(obj, barrel == 'L' and 'Muzzle_L' or 'Muzzle_R') or GetObjectChildPosition(obj)
        if muz and RailsPlaySound then
            RailsPlaySound('gun_fire', muz, 1.0)
        end
    end
end)

-- Hold Left Mouse Button while in turret to fire!
RegisterCommand('+d8rail_turret_fire', function()
    if turretTrain then turretFireHeld = true end
end)
RegisterCommand('-d8rail_turret_fire', function()
    turretFireHeld = false
end)
RegisterKeyMapping('+d8rail_turret_fire', 'Railway: fire weapon wagon turret', 'mouse_button', 'MOUSE_LEFT')

-- Computes local turret yaw/pitch from the player's current look heading + GetAimTarget vector.
local function computeAim(obj, maxRange)
    local _, carYaw = GetObjectChildPosition(obj)
    local ped = PlayerPedId()
    local playerYaw = GetEntityHeading(ped) or 0
    local relYaw = (playerYaw - (carYaw or 0)) % 360

    local pitch = 0
    local hit = type(GetAimTarget) == 'function' and GetAimTarget(maxRange or 100.0) or nil
    local seatPos = GetObjectChildPosition(obj, 'Seat_Gunner')
    if hit and hit.pos and seatPos then
        local dx = hit.pos.x - seatPos.x
        local dy = hit.pos.y - seatPos.y
        local dz = hit.pos.z - seatPos.z
        local horiz = math.sqrt(dx * dx + dz * dz)
        if horiz > 0.5 then
            local atan2 = math.atan2 or math.atan
            -- Unity local X rotation: negative pitches nose UP, positive pitches nose DOWN
            pitch = -math.deg(atan2(dy, horiz))
            pitch = math.max(-38, math.min(18, pitch))
        end
    end
    return relYaw, pitch, hit
end

-- Fast loop: clear muzzle flashes, track turret aim locally, update reload bar, fire while LMB held.
CreateThread(function()
    local lastHudTickMs = 0
    while true do
        local now = GetGameTimer()
        local anyFlash = false
        for obj, f in pairs(flashTimers) do
            if now >= f.untilMs then
                SetObjectChildVisible(obj, f.child, false)
                SetObjectChildVisible(obj, 'Light_Muzzle_Beam', false)
                SetObjectEmission(obj, 'MuzzleFlash', 0.0)
                flashTimers[obj] = nil
            else
                anyFlash = true
            end
        end

        if turretTrain then
            local obj = GetTrainCarObject(turretTrain, turretCar)
            if obj and obj ~= turretObj then
                turretObj = obj
                local def = D8Rails.CarDef(turretCarType) or D8Rails.Cars.gunwagon
                local cv = def and def.cabView or {}
                pcall(AttachPlayerToObject, obj, 'Seat_Gunner', {
                    thirdPerson = (type(GetCameraView) == 'function' and GetCameraView() == 'third') or false,
                    eye = cv.eye,
                    camera = cv.camera,
                    hands = false,
                })
            end
            if obj then
                local yaw, pitch, hit = computeAim(obj, turretCfg.maxRange)
                applyTurretRot(obj, yaw, pitch)
                if now - lastAimSentMs >= 100 and (math.abs(yaw - lastAimYaw) > 1.0 or math.abs(pitch - lastAimPitch) > 0.8) then
                    lastAimSentMs, lastAimYaw, lastAimPitch = now, yaw, pitch
                    TriggerServerEvent('d8-rails:turretAim', yaw, pitch)
                end

                if turretCfg.mode == 'cannon' and reloadEndsAtMs > 0 and now - lastHudTickMs >= 75 then
                    lastHudTickMs = now
                    sendTurretHud(true)
                    if now >= reloadEndsAtMs then reloadEndsAtMs = 0 end
                end

                local rate = math.max(90, tonumber(turretCfg.fireRateMs) or 150)
                local ready = not turretCfg.overheated and (turretCfg.mode ~= 'cannon' or now >= reloadEndsAtMs)
                if turretFireHeld and ready and (now - lastShotClientMs) >= rate then
                    lastShotClientMs = now
                    if turretCfg.mode == 'cannon' then reloadEndsAtMs = now + rate end
                    local payload = nil
                    if hit then
                        payload = {
                            kind = hit.kind,
                            entityId = hit.entityId,
                            pos = hit.pos and { x = hit.pos.x, y = hit.pos.y, z = hit.pos.z } or nil,
                            blockPos = hit.blockPos and { x = hit.blockPos.x, y = hit.blockPos.y, z = hit.blockPos.z } or nil,
                        }
                    end
                    TriggerServerEvent('d8-rails:turretFire', yaw, pitch, payload)
                    if type(ShakeCamera) == 'function' then
                        if turretCfg.mode == 'cannon' then
                            ShakeCamera(1.15, 0.36, 18)
                        else
                            ShakeCamera(0.45, 0.13, 24)
                        end
                    end
                end
            end
            Wait(25)
        else
            Wait(anyFlash and 25 or 120)
        end
    end
end)
