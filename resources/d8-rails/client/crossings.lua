-- d8-rails level crossings, client side: the lamps that blink and the bell. The server says once that a crossing begins to
-- warn and once that it stops (server/crossings.lua); what is far away costs one look a second.

local active = {} -- crossing id -> { handles, pos, bell }
local BELLS = 2 -- of the 16 sounds a resource may have at once
local OWN = { Range = 200, BlinkSeconds = 0.5, Glow = 1, BellRange = 70, BellVolume = 0.8 }
local awake = false

local function C(key)
    local own = Config.Crossings
    own = type(own) == 'table' and tonumber(own[key]) or nil
    return own or OWN[key]
end
local function bellOn()
    if (Config.Effects or {}).Sounds == false then return false end
    return not (type(Config.Crossings) == 'table' and Config.Crossings.Bell == false)
end

local function dist(a, b)
    local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(x * x + y * y + z * z)
end

local function silence(id, c)
    if c.bell then c.bell = false DestroyAudioStream('bell' .. id) end
end

local function glow(c, step)
    -- a crossing of the world: the two lamps of every post take turns (client/railside.lua)
    for _, t in ipairs(c.posts or {}) do
        if t.h and DoesObjectExist(t.h) then
            local on = C('Glow') * 2.5
            SetObjectEmission(t.h, 'LampA', step == 0 and on or 0)
            SetObjectEmission(t.h, 'LampB', step == 1 and on or 0)
        end
    end
    -- those on its arms burn as long as it warns
    for _, t in ipairs(c.arms or {}) do
        if t.h and t.lit ~= (step ~= nil) and DoesObjectExist(t.h) then
            t.lit = step ~= nil
            local on = t.lit and C('Glow') * 2.5 or 0
            SetObjectEmission(t.h, 'LampA', on)
            SetObjectEmission(t.h, 'LampB', on)
        end
    end
    for i, h in ipairs(c.handles) do
        -- the lamps of one post are one material, so the posts of a crossing take turns
        if DoesObjectExist(h) then SetObjectEmission(h, 'Lamp', step and ((i + step) % 2 == 0 and C('Glow') or 0) or 0) end
    end
end

local function run()
    if awake then return end
    awake = true
    CreateThread(function()
        local step = 0
        while next(active) do
            local at, close, bells = GetEntityCoords(PlayerPedId()), false, 0
            step = 1 - step
            for id, c in pairs(active) do
                local d = at and dist(at, c.pos) or 1e9
                if d <= C('Range') then close = true glow(c, step) end
                if d <= C('BellRange') and bellOn() and (c.bell or bells < BELLS) then
                    bells = bells + 1
                    if not c.bell then
                        c.bell = CreateAudioStream('bell' .. id, { url = 'audio/bell.ogg', loop = true, channel = 'ambient', range = C('BellRange'),
                            volume = math.max(0, math.min(1, C('BellVolume') * (tonumber((Config.Effects or {}).Volume) or 1))),
                            pos = { x = c.pos.x, y = c.pos.y + 2.4, z = c.pos.z } }) and true or false
                    end
                elseif c.bell then
                    silence(id, c)
                end
            end
            Wait(close and math.floor(math.max(0.1, C('BlinkSeconds')) * 1000) or 1000)
        end
        awake = false
    end)
end

local function news(id, on, handles, pos, posts, arms)
    local c = active[id]
    if c then silence(id, c) glow(c, nil) active[id] = nil end
    if on then active[id] = { handles = handles or {}, pos = pos, posts = posts, arms = arms } run() end
end

RegisterNetEvent('d8-rails:crossing', news)

-- One of the world: its lamps go on or off, and mask says which of its arms are down (1, 2, 4, ...).
local function worldNews(id, on, mask)
    local pos, posts, arms = nil, nil, nil
    if RailsideCrossing then pos, posts, arms = RailsideCrossing(id) end
    if not pos then return end
    RailsideArms(id, mask)
    if on ~= (active[id] ~= nil) then news(id, on, nil, pos, posts, arms) end
end
RegisterNetEvent('d8-rails:worldCrossing', worldNews)

local answered = false
RegisterNetEvent('d8-rails:crossings', function(list)
    answered = true
    for _, c in ipairs(type(list) == 'table' and list or {}) do
        if c.mask then worldNews(c.id, true, c.mask) else news(c.id, true, c.handles, c.pos) end
    end
end)

CreateThread(function()
    while not answered do
        TriggerServerEvent('d8-rails:crossingsHello')
        Wait(5000)
    end
end)
