-- d8-rails damage, client side: grey smoke, black smoke, fire, the blast and the bang of something hit. The server says only
-- which cars are how far gone (server/damage.lua); the smoke hangs on the car, so nothing happens here per frame.

-- what is seen at each stage: 1 worn, 2 badly damaged, 3 the engine is off, 4 on fire, 5 a burnt-out wreck
local LOOKS = {
    { 'p_smokePlume' }, { 'p_big_smoke' }, { 'p_big_smoke', 'p_electric_fence_sparks' },
    { 'p_big_smoke', 'p_barrelFire', 'p_campfire' }, { 'p_smokePlume' },
}
local RANGE = 180
local MOST = 6 -- cars with smoke at once: the nearest ones

local worn = {}   -- train -> { cars = { { number, stage, car id } }, share, best }
local shown = {}  -- car id -> { obj, stage, things }
local passing = {} -- { handle, until }: blasts and dust, gone after a while

--- How much of its power this train has left, and how much its best engine has, as the server last said.
function RailsWornShare(trainId)
    local w = trainId and worn[trainId]
    local share = w and tonumber(w.share) or 1
    return share, w and tonumber(w.best) or share
end

local function thing(name, pos)
    local ok, h = pcall(CreateObject, 'game:' .. name .. '.prefab', pos, 0, { collision = false })
    return ok and h or nil
end

local function clear(id)
    local s = shown[id]
    if not s then return end
    for _, h in ipairs(s.things) do DeleteObject(h) end
    shown[id] = nil
end

-- lies: the car lies still beside its rails, maybe on its side: { middle of it, the way it points (x, z) }. Smoke and fire go
-- up from there then, instead of along with the car.
local function show(id, obj, stage, plough, lies)
    local s = shown[id]
    if s and s.obj == obj and s.stage == stage and s.plough == plough and (s.lies ~= nil) == (lies ~= nil) then return end
    clear(id)
    -- the exhaust when it has one, else the middle of the car
    local child = GetObjectChildPosition(obj, 'Fx_Exhaust') and 'Fx_Exhaust' or nil
    local pos = GetObjectChildPosition(obj, child)
    if not pos then return end
    s = { obj = obj, stage = stage, plough = plough, lies = lies, things = {} }
    if plough then -- on its front, at the height of the buffers
        local ok, h = pcall(CreateObject, 'data/railside.glb?Plough', pos, 0, { collision = false })
        if ok and h then
            s.things[1] = h
            AttachObjectToObject(h, obj, nil, { x = 0, y = 0, z = plough })
        end
    end
    for i, name in ipairs(LOOKS[stage] or {}) do
        local at = pos
        if lies then
            local m, z = lies[1], i == 3 and 1.5 or 0
            at = i == 1 and child and vector3(pos.x, pos.y + 0.2, pos.z) or vector3(m.x + lies[2] * z, m.y, m.z + lies[3] * z)
        end
        local h = thing('ParticleEffects/' .. name, at)
        if h and lies then
            s.things[#s.things + 1] = h
        elseif h then
            s.things[#s.things + 1] = h
            AttachObjectToObject(h, obj, i == 1 and child or nil, { x = 0, y = i == 1 and (child and 0 or 1.5) or 1.4, z = i == 3 and 1.5 or 0 })
        end
    end
    shown[id] = s
end

-- Where the middle of a car is that lies still beside its rails, and the way it points; nil: it is on them, or on its way.
local function lying(trainId, index)
    if not GetTrainCarPosition then return nil end
    local _, _, _, _, _, _, derailed = D8Rails.Motion(trainId)
    if not derailed then return nil end
    local pos, heading, _, roll, kmh = GetTrainCarPosition(trainId, index)
    if not pos or not roll or (kmh or 0) > 0 then return nil end
    local h, r = math.rad(heading or 0), math.rad(roll)
    local side = math.sin(r) * 1.5
    return { vector3(pos.x + math.cos(h) * side, pos.y + math.max(0.6, math.cos(r) * 1.5), pos.z - math.sin(h) * side), math.sin(h), math.cos(h) }
end

local function look()
    for i = #passing, 1, -1 do
        if GetGameTimer() > passing[i][2] then DeleteObject(passing[i][1]) table.remove(passing, i) end
    end
    if next(worn) == nil and next(shown) == nil then return end
    local at, near = GetEntityCoords(PlayerPedId()), {}
    local smoke = (Config.Effects or {}).Smoke ~= false
    if at then
        for trainId, w in pairs(worn) do
            for _, c in ipairs(w.cars or {}) do
                local obj = GetTrainCarObject(trainId, c[1])
                local pos = obj and GetObjectChildPosition(obj)
                if pos and (smoke or c[4]) then
                    local x, z = pos.x - at.x, pos.z - at.z
                    local d = x * x + z * z
                    if d < RANGE * RANGE then near[#near + 1] = { c[3] or trainId * -100 - c[1], obj, smoke and c[2] or 0, d, c[4], lying(trainId, c[1]) } end
                end
            end
        end
        if #near > MOST then table.sort(near, function(a, b) return a[4] < b[4] end) end
    end
    local keep = {}
    for i = 1, math.min(MOST, #near) do
        keep[near[i][1]] = true
        show(near[i][1], near[i][2], near[i][3], near[i][5], near[i][6])
    end
    local gone = {}
    for id in pairs(shown) do if not keep[id] then gone[#gone + 1] = id end end
    for _, id in ipairs(gone) do clear(id) end
end

RegisterNetEvent('d8-rails:worn', function(trainId, w)
    worn[trainId] = type(w) == 'table' and w or nil
    look()
    if RailsControlAgain then RailsControlAgain(trainId) end
end)

local function near(pos, metres)
    local at = GetEntityCoords(PlayerPedId())
    if not at then return nil end
    local x, y, z = pos.x - at.x, pos.y - at.y, pos.z - at.z
    local d = math.sqrt(x * x + y * y + z * z)
    return d < metres and d or nil
end

RegisterNetEvent('d8-rails:blast', function(pos, radius)
    local d = near(pos, 300)
    if not d then return end
    local up = { x = pos.x, y = pos.y + 1.2, z = pos.z }
    local h = thing('Prefabs/prefabExplosion64', up)
    if h then passing[#passing + 1] = { h, GetGameTimer() + 9000 } end
    PlaySoundFromCoord(up.x, up.y, up.z, 'explosion1', { volume = 2, maxDist = 300 })
    if d < radius * 6 then ShakeCamera(math.max(0.5, 5 * (1 - d / (radius * 6))), 0.8) end
end)

RegisterNetEvent('d8-rails:smash', function(pos, force)
    if not near(pos, 120) then return end
    local h = thing('ParticleEffects/p_blockdestroy_metal', pos)
    if h then passing[#passing + 1] = { h, GetGameTimer() + 4000 } end
    if RailsPlaySound then RailsPlaySound('crash', pos, force) end
end)

CreateThread(function()
    TriggerServerEvent('d8-rails:wornHello')
    while true do Wait(500) look() end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for id in pairs(worn) do worn[id] = nil end
    look()
end)
