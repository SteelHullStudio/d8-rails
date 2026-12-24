-- d8-rails client gun turret: 1st/3rd person turret aiming via SetObjectChildRotation, full-auto firing with
-- GetAimTarget raycast, alternating barrel recoil animations, glowing 3D muzzle flash + dynamic light, camera shake,
-- 3D gunfire sound and NUI gunner HUD / reticle.

local turretTrain = nil
local turretCar = nil
local turretObj = nil
local turretCfg = { ammo = -1, maxHeat = 32, fireRateMs = 150, heat = 0, overheated = false }
local turretFireHeld = false
local lastAimSentMs = 0
local lastAimYaw, lastAimPitch = 0, 0
local localYaw, localPitch = 0, 0
local lastShotClientMs = 0
local flashTimers = {} -- obj -> { child = expiresAtMs }

function RailsIsInTurret() return turretTrain ~= nil end
function RailsTurretCar() return turretTrain, turretCar, turretObj end

local function sendTurretHud(visible)
    SendNUIMessage({
        type = 'turretHud',
        visible = visible == true,
        data = visible and {
            ammo = turretCfg.ammo,
            requireAmmo = turretCfg.requireAmmo ~= false,
            heat = turretCfg.heat or 0,
            maxHeat = turretCfg.maxHeat or 32,
            overheated = turretCfg.overheated == true,
        } or nil,
    })
end

function RailsLeaveTurretLocal(at)
    if not turretTrain then return end
    turretFireHeld = false
    DetachPlayer(at and { at = at } or nil)
    turretTrain, turretCar, turretObj = nil, nil, nil
    sendTurretHud(false)
end

-- Applies yaw (Y) and pitch (X) to a gun wagon's turret hierarchy.
local function applyTurretRot(obj, yaw, pitch)
    if not obj or type(SetObjectChildRotation) ~= 'function' then return end
    SetObjectChildRotation(obj, 'Turret_Yaw', yaw)
    SetObjectChildRotation(obj, 'Turret_Pitch', { x = pitch, y = 0, z = 0 })
end

-- Flashes the firing barrel's 3D muzzle star + tracer + dynamic point light for 65 ms.
local function flashMuzzle(obj, barrel)
    if not obj then return end
    local flashChild = barrel == 'L' and 'Flash_L' or 'Flash_R'
    local otherChild = barrel == 'L' and 'Flash_R' or 'Flash_L'
    SetObjectChildVisible(obj, otherChild, false)
    SetObjectChildVisible(obj, flashChild, true)
    SetObjectChildVisible(obj, 'Light_Muzzle_Beam', true)
    SetObjectEmission(obj, 'Lamp', 1.0)
    flashTimers[obj] = { child = flashChild, untilMs = GetGameTimer() + 70 }
end

RegisterNetEvent('d8-rails:turretSeat', function(trainId, carIdx, cfg)
    if not trainId then
        RailsLeaveTurretLocal()
        return
    end
    turretTrain = trainId
    turretCar = tonumber(carIdx) or 1
    turretCfg = type(cfg) == 'table' and cfg or { ammo = -1, maxHeat = 32, fireRateMs = 150 }
    turretCfg.heat = 0
    turretCfg.overheated = false
    local obj = GetTrainCarObject(trainId, turretCar)
    local def = D8Rails.Cars.gunwagon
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
    Notify('Manned Armored Gun Wagon turret. Hold LMB: fire, V: 1st/3rd camera, F: exit.')
end)

RegisterNetEvent('d8-rails:turretState', function(st)
    if not turretTrain or type(st) ~= 'table' then return end
    turretCfg.ammo = st.ammo
    turretCfg.heat = st.heat or 0
    turretCfg.maxHeat = st.maxHeat or turretCfg.maxHeat or 32
    turretCfg.overheated = st.overheated == true
    if st.empty then Notify('Turret out of ammo! Load 7.62mm or 9mm rounds into the wagon ammo locker (E).', { type = 'error' }) end
    sendTurretHud(true)
end)

RegisterNetEvent('d8-rails:turretHit', function(killed)
    SendNUIMessage({ type = 'turretHit', killed = killed == true })
end)

RegisterNetEvent('d8-rails:turretAim', function(trainId, carIdx, yaw, pitch, gunnerSource)
    if turretTrain == trainId and turretCar == carIdx then return end -- local gunner updates at 60 Hz
    local obj = GetTrainCarObject(trainId, carIdx)
    if obj then applyTurretRot(obj, yaw, pitch) end
end)

RegisterNetEvent('d8-rails:turretShot', function(trainId, carIdx, barrel, yaw, pitch, hitPos)
    local obj = GetTrainCarObject(trainId, carIdx)
    if not obj then return end
    if not (turretTrain == trainId and turretCar == carIdx) then
        applyTurretRot(obj, yaw, pitch)
    end
    PlayModelAnimation(obj, barrel == 'L' and 'Fire_L' or 'Fire_R', { layer = 0 })
    flashMuzzle(obj, barrel)
    local muz = GetObjectChildPosition(obj, barrel == 'L' and 'Muzzle_L' or 'Muzzle_R') or GetObjectChildPosition(obj)
    if muz and RailsPlaySound then
        RailsPlaySound('gun_fire', muz, 1.0)
    end
end)

-- Hold Left Mouse Button while in turret to fire!
RegisterCommand('+d8rail_turret_fire', function()
    if turretTrain then turretFireHeld = true end
end)
RegisterCommand('-d8rail_turret_fire', function()
    turretFireHeld = false
end)
RegisterKeyMapping('+d8rail_turret_fire', 'Railway: fire gun wagon turret', 'mouse_button', 'MOUSE_LEFT')

-- Computes local turret yaw/pitch from the player's current look heading + GetAimTarget vector.
local function computeAim(obj)
    local _, carYaw = GetObjectChildPosition(obj)
    local ped = PlayerPedId()
    local playerYaw = GetEntityHeading(ped) or 0
    local relYaw = (playerYaw - (carYaw or 0)) % 360

    local pitch = 0
    local hit = type(GetAimTarget) == 'function' and GetAimTarget(100.0) or nil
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

-- Fast loop: clear muzzle flashes, track turret aim locally, fire bursts while LMB held.
CreateThread(function()
    while true do
        local now = GetGameTimer()
        local anyFlash = false
        for obj, f in pairs(flashTimers) do
            if now >= f.untilMs then
                SetObjectChildVisible(obj, f.child, false)
                SetObjectChildVisible(obj, 'Light_Muzzle_Beam', false)
                SetObjectEmission(obj, 'Lamp', 0.0)
                flashTimers[obj] = nil
            else
                anyFlash = true
            end
        end

        if turretTrain then
            local obj = GetTrainCarObject(turretTrain, turretCar)
            if obj and obj ~= turretObj then
                turretObj = obj
                local def = D8Rails.Cars.gunwagon
                local cv = def and def.cabView or {}
                pcall(AttachPlayerToObject, obj, 'Seat_Gunner', {
                    thirdPerson = (type(GetCameraView) == 'function' and GetCameraView() == 'third') or false,
                    eye = cv.eye,
                    camera = cv.camera,
                    hands = false,
                })
            end
            if obj then
                local yaw, pitch, hit = computeAim(obj)
                localYaw, localPitch = yaw, pitch
                applyTurretRot(obj, yaw, pitch)
                if now - lastAimSentMs >= 100 and (math.abs(yaw - lastAimYaw) > 1.0 or math.abs(pitch - lastAimPitch) > 0.8) then
                    lastAimSentMs, lastAimYaw, lastAimPitch = now, yaw, pitch
                    TriggerServerEvent('d8-rails:turretAim', yaw, pitch)
                end

                local rate = math.max(90, tonumber(turretCfg.fireRateMs) or 150)
                if turretFireHeld and not turretCfg.overheated and (now - lastShotClientMs) >= rate then
                    lastShotClientMs = now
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
                        ShakeCamera(0.45, 0.13, 24)
                    end
                end
            end
            Wait(25)
        else
            Wait(anyFlash and 25 or 120)
        end
    end
end)
