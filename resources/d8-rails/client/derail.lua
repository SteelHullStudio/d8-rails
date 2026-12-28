-- d8-rails derailments, client side (Config.Derailment): what a train that comes off its rails looks and sounds like
-- besides its cars, which Day8Core moves: grinding, blows, sparks, dust, and a view that shakes. This game knows all of
-- it from the moment it happens (GetTrainWreck), so the server sends nothing for it, and everybody near sees and hears the
-- same. It is looked at ten times a second as long as something slides; when all lies still, everything of it is gone.

local LOOK_MS = 100
local SOUND_FAR, DUST_FAR, SPARKS_FAR, SHAKE_FAR = 160, 140, 90, 45 -- metres
local MOST_DUST, DUST_MS = 8, 4300 -- the game's own dust goes on for five seconds
local SPARKS_SECONDS = 1.6 -- as long as the wheels are among the stones and the rails
local LOUD = 0.9

local slides = {} -- trainId -> { since, began, total, hits, at, dust = { [car] = until }, sparks, kmh, heardAt }
local things = {} -- the effects of the game that are in the world for it: { h, till, dust }
local running = false
local loop = nil -- { obj, volume }: the grinding that sounds

local function D() return Config.Derailment or {} end
local function num(v, d) return type(v) == 'number' and v or d end

-- The name of an effect of the game; false in the config: none.
local function effect(key, otherwise)
    local v = D()[key]
    if v == false then return nil end
    return type(v) == 'string' and v or otherwise
end

-- One of the game's effects at a place, or on an object (at: a place on it), for so many ms.
local function put(name, ms, now, pos, obj, at)
    local ok, h = pcall(CreateObject, 'game:ParticleEffects/' .. name .. '.prefab', pos, 0, { collision = false })
    if not ok or not h then return nil end
    if obj then AttachObjectToObject(h, obj, nil, at) end
    local thing = { h = h, till = now + ms }
    things[#things + 1] = thing
    return thing
end

local function tidy(now)
    for i = #things, 1, -1 do
        if not now or now >= things[i].till then
            pcall(DeleteObject, things[i].h)
            table.remove(things, i)
        end
    end
end

local function dusty()
    local n = 0
    for i = 1, #things do if things[i].dust then n = n + 1 end end
    return n
end

local function sounds() return D().Sounds ~= false and (Config.Effects or {}).Sounds ~= false end

-- The grinding of the car that is nearest, as loud as it is fast. nil: silence.
local function grind(obj, kmh)
    local volume = obj and kmh > 3 and sounds() and LOUD * math.max(0, math.min(1, num((Config.Effects or {}).Volume, 1))) * (0.25 + 0.75 * math.min(1, kmh / 60)) or 0
    if volume <= 0 then
        if loop then DestroyAudioStream('scrape') loop = nil end
    elseif not loop then
        if CreateAudioStream('scrape', { url = 'audio/scrape.ogg', object = obj, volume = volume, range = SOUND_FAR, loop = true, channel = 'ambient' }) then
            loop = { obj = obj, volume = volume }
        end
    else
        if loop.obj ~= obj then loop.obj = obj SetAudioStreamPosition('scrape', { object = obj }) end
        if math.abs(loop.volume - volume) > 0.02 then loop.volume = volume SetAudioStreamVolume('scrape', volume) end
    end
end

-- far: metres to it; 0 for who sits in it.
local function shake(strength, far, seconds)
    local k = strength * num(D().Shake, 1) * (1 - far / SHAKE_FAR)
    if k > 0.05 then ShakeCamera(math.min(10, k), seconds, 14) end
end

-- A car gets a blow: from the ground, another car, a railing or a wall.
local function blow(s, hit, now, me, mine)
    local pos = GetTrainCarPosition(s.id, hit.car)
    if not pos then return end
    local far = #(pos - me)
    if hit.kmh >= 5 and far < SOUND_FAR and now - s.heardAt > 120 and sounds() then
        s.heardAt = now
        RailsPlaySound('crash', pos, math.min(1, 0.2 + hit.kmh / 45))
    end
    shake(math.min(3, hit.kmh / 9), mine == hit.car and 0 or far, 0.5)
    if hit.kmh < 12 or far > SPARKS_FAR then return end
    local splinters = effect('Splinters', 'p_blockdestroy_metal')
    if splinters then put(splinters, 2500, now, vector3(pos.x, pos.y + 0.8, pos.z)) end
    local dust = hit.kmh >= 25 and effect('Dust', 'p_treefall')
    if dust then put(dust, 5500, now, pos) end
end

-- One look at a train that slides. Returns the object and the speed of its car nearest to the player, and how far that is;
-- nil: it lies still, or it is not here any more.
local function look(s, now, me)
    local _, _, _, _, _, _, derailed, count = D8Rails.Motion(s.id)
    local seconds = s.began + (now - s.since) / 1000
    if not derailed or seconds > s.total then return nil end
    local train, car = nil, nil
    if RailsSeat then train, car = RailsSeat() end
    local mine = train == s.id and car or nil
    while s.hits[s.at] and s.hits[s.at].seconds <= seconds do
        blow(s, s.hits[s.at], now, me, mine)
        s.at = s.at + 1
    end
    local best, bestFar, bestKmh, dustCar, dustFar = nil, 1e9, 0, nil, DUST_FAR
    local fast, fastFar = nil, SPARKS_FAR -- the car near enough for sparks
    for i = 1, count do
        local pos, _, _, _, kmh = GetTrainCarPosition(s.id, i)
        local far = pos and #(pos - me)
        if far then
            if far < bestFar then best, bestFar, bestKmh = i, far, kmh or 0 end
            if (kmh or 0) > 10 and far < dustFar and now >= (s.dust[i] or 0) then dustCar, dustFar = i, far end
            if (kmh or 0) > 25 and far < fastFar then fast, fastFar = i, far end
        end
    end
    s.kmh = bestKmh
    local dust = dustCar and effect('Dust', 'p_treefall')
    if dust and dusty() < MOST_DUST then
        local obj = GetTrainCarObject(s.id, dustCar)
        local pos = obj and GetTrainCarPosition(s.id, dustCar)
        local cloud = pos and put(dust, DUST_MS + 700, now, pos, obj, vector3(0, 0, 0))
        if cloud then cloud.dust, s.dust[dustCar] = true, now + DUST_MS end
    end
    -- two at its wheels, that go with it: nothing is made again and again in the moment that has enough to do already
    if fast and not s.sparks and seconds < SPARKS_SECONDS then
        local sparks = effect('Sparks', 'p_electric_fence_sparks')
        local obj = sparks and GetTrainCarObject(s.id, fast)
        local pos = obj and GetTrainCarPosition(s.id, fast)
        s.sparks = pos ~= nil or not sparks
        if pos then
            local ms = (SPARKS_SECONDS - seconds) * 1000
            put(sparks, ms, now, pos, obj, vector3(-0.75, 0.05, -1.8))
            put(sparks, ms, now, pos, obj, vector3(0.75, 0.05, 1.8))
        end
    end
    return best and GetTrainCarObject(s.id, best) or false, bestKmh, bestFar
end

-- One look at everything that slides. False: nothing does, and nothing of it is left.
function RailsSlideStep(now)
    local me = GetEntityCoords(PlayerPedId())
    local obj, kmh, far = nil, 0, 1e9
    for id, s in pairs(slides) do
        local o, v, d
        if me then o, v, d = look(s, now, me) end
        if o == nil then
            slides[id] = nil
        elseif o and d < far then
            obj, kmh, far = o, v, d
        end
    end
    grind(far < SOUND_FAR and obj or nil, kmh)
    tidy(now)
    return next(slides) ~= nil or #things > 0
end

local function run()
    if running then return end
    running = true
    CreateThread(function()
        while true do
            local ok, more = pcall(RailsSlideStep, GetGameTimer())
            if not ok then
                print('[d8-rails] derailment: ' .. tostring(more))
                slides = {}
                pcall(grind, nil, 0)
                pcall(tidy, nil)
            end
            if not ok or not more then break end
            Wait(LOOK_MS)
        end
        running = false
    end)
end

-- How fast (km/h) the nearest car of a train slides beside its rails; nil: it does not.
function RailsSlideKmh(trainId) return slides[trainId] and slides[trainId].kmh end

-- Day8Core says so when this game sees a train leave its rails, or comes near one that still slides.
AddEventHandler('trainDerailed', function(trainId, kmh)
    local wreck = type(GetTrainWreck) == 'function' and GetTrainWreck(trainId) or nil
    if not wreck or not wreck.sliding then return end
    local now, me = GetGameTimer(), GetEntityCoords(PlayerPedId())
    local s = { id = trainId, since = now, began = wreck.seconds, total = wreck.total, hits = wreck.hits, at = 1, dust = {}, kmh = kmh or 0, heardAt = -1e9 }
    while s.hits[s.at] and s.hits[s.at].seconds < s.began - 0.2 do s.at = s.at + 1 end -- over before this game saw it
    slides[trainId] = s
    local near, far = nil, 1e9
    for i = 1, me and (select(8, D8Rails.Motion(trainId)) or 1) or 0 do
        local pos = GetTrainCarPosition(trainId, i)
        local d = pos and #(pos - me)
        if d and d < far then near, far = pos, d end
    end
    if near and wreck.seconds < 1.5 then
        if sounds() then RailsPlaySound('derail', near, 1) end
        local train = nil
        if RailsSeat then train = RailsSeat() end
        shake(math.min(2, (kmh or 0) / 45), train == trainId and 0 or far, 1.6)
    end
    run()
end)

-- Where somebody gets out of a car that lies beside its rails: at a door, when they can stand there, else as near to it as
-- they can: next to the car, or on top of it. nil: this train is on its rails (client/stations.lua knows the way out).
function RailsWreckExit(trainId, obj)
    if type(FindStandingPlace) ~= 'function' or type(GetTrainWreck) ~= 'function' or not obj or not GetTrainWreck(trainId) then return nil end
    local best, bestFar = nil, 1e9
    for _, name in ipairs({ 'Exit_L', 'Exit_R' }) do
        local door = GetObjectChildPosition(obj, name)
        local at = door and FindStandingPlace(door, { around = 3, up = 2.5, down = 4 })
        local far = at and #(at - door)
        if far and far < bestFar then best, bestFar = at, far end
    end
    if best then return best end
    local middle = GetObjectChildPosition(obj)
    return middle and FindStandingPlace(vector3(middle.x, middle.y + 3, middle.z), { around = 4, up = 2, down = 8 }) or nil
end
