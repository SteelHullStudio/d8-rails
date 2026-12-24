-- d8-rails stations in this game: the outline while the station plan is in hand, the question before it is built, and the
-- platform for who gets out of a cab. Where a station fits is worked out by the server; this script only asks when the aim
-- is at another block.

local S = D8Rails.Stations
local stations = {} -- as the server knows them: { id, name, x, y, z, turn, floors, ... }
local plan = nil -- while the plan is in hand: { kind, step, flip, at = what the server said, sig, sentAt }
local asking = false -- the question is on the screen
local drawn = 0

local GOOD, RAILS, BAD = { r = 143, g = 207, b = 60, a = 255 }, { r = 227, g = 86, b = 26, a = 255 }, { r = 214, g = 54, b = 42, a = 255 }

local function setting(name, default)
    local v = type(Config.Stations) == 'table' and tonumber(Config.Stations[name])
    return v or default
end

-- ---- the outline ----

local function draw(boxes, bad)
    local n = boxes and #boxes or 0
    for i = n + 1, drawn do RemoveOutlineBox('d8rails:st' .. i) end
    for i = 1, n do -- the last one is the room of the trains
        AddOutlineBox('d8rails:st' .. i, {
            min = boxes[i][1], max = boxes[i][2], width = 0.05, throughWalls = false,
            color = bad and BAD or i == n and RAILS or GOOD, fill = i == 1 and 40 or 0,
        })
    end
    drawn = n
end

-- What the build bar says while the plan is in hand; false: the bar is for something else.
function RailsStationBar()
    if not plan or RailsCabObject() then return false end
    local at = plan.at or {}
    RailsHudSetBuild({ mode = 'station', label = at.label or 'Station', length = at.length, reason = at.why, kinds = at.kinds })
    return true
end

-- The top of the block the crosshair is on, or a few metres ahead.
local function aim(me)
    local hit = type(GetAimTarget) == 'function' and GetAimTarget(math.min(setting('Reach', 16) - 1, 15)) or nil
    if type(hit) == 'table' and hit.kind == 'block' and type(hit.blockPos) == 'table' then
        local b = hit.blockPos
        return b.x + 0.5, D8Rails.IsNonSolidBlockName(hit.block) and b.y or b.y + 1, b.z + 0.5
    end
    local h = math.rad(GetEntityHeading(PlayerPedId()) or 0)
    return math.floor(me.x + math.sin(h) * 6) + 0.5, math.floor(me.y + 0.05), math.floor(me.z + math.cos(h) * 6) + 0.5
end

local function look()
    local me, now = GetEntityCoords(PlayerPedId()), GetGameTimer()
    if not me then return end
    if RailsCabObject() then if drawn > 0 then draw(nil) end return end
    if now - plan.sentAt < 250 then return end
    local x, y, z = aim(me)
    local yaw = GetEntityHeading(PlayerPedId()) or 0
    local sig = ('%.1f %d %.1f %d %s %d %d'):format(x, y, z, math.floor(yaw / 90 + 0.5) % 4, tostring(plan.flip), math.floor(me.x), math.floor(me.z))
    if sig == plan.sig and plan.step == 0 and now - plan.sentAt < 4000 then return end -- now and then again: somebody else may build there
    plan.sentAt = now
    TriggerServerEvent('d8-rails:stationLook', plan.kind, plan.step, x, y, z, yaw, plan.flip)
    plan.step, plan.sig = 0, sig
end

local function closeQuestion()
    if not asking then return end
    asking = false
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'stationAsk', visible = false })
end

-- The plan is taken in hand or put away (client/main.lua, at every change of the item in hand).
function RailsStationHold(held)
    if held == (plan ~= nil) then return end
    if not held then
        plan = nil
        closeQuestion()
        draw(nil)
        return
    end
    local mine = { kind = '', step = 0, flip = false, sig = '', sentAt = -1e9 }
    plan = mine
    CreateThread(function()
        while plan == mine do
            if not asking then look() end
            Wait(150)
        end
    end)
end

RegisterNetEvent('d8-rails:stationAt', function(at)
    if not plan or type(at) ~= 'table' then return end
    plan.at, plan.kind = at, at.kind or plan.kind
    if not RailsCabObject() then draw(at.boxes, at.why ~= nil) end
    RailsStationBar()
end)

-- The build keys while the plan is in hand. True: they were for the station.
function RailsStationKey(what)
    if not plan or RailsCabObject() then return false end
    if asking then return true end
    local at = plan.at or {}
    if what == 'place' then
        if at.why then Notify(('No station here: %s.'):format(at.why), { type = 'error', seconds = 5 })
        elseif at.boxes then TriggerServerEvent('d8-rails:stationAsk') end
    elseif what == 'turn' then
        plan.flip = not plan.flip
        look()
    elseif what == 'next' and (at.kinds or 1) > 1 then
        plan.step = plan.step + 1
        look()
    elseif what == 'remove' then
        Notify('Stand on a station and type /railstation remove to take it away.')
    end
    return true
end

-- ---- the question ----

RegisterNetEvent('d8-rails:stationQuote', function(quote)
    if not plan or type(quote) ~= 'table' or RailsHudIsStorageOpen() then return end
    asking = true
    SetNuiFocus(true, true)
    SendNUIMessage({ type = 'stationAsk', visible = true, data = quote })
end)

RegisterNUICallback('stationBuild', function(data, cb)
    if asking then
        closeQuestion()
        TriggerServerEvent('d8-rails:stationBuild', type(data) == 'table' and type(data.name) == 'string' and data.name:sub(1, 60) or '')
    end
    if cb then cb({ ok = true }) end
end)

RegisterNUICallback('stationCancel', function(_, cb)
    closeQuestion()
    if cb then cb({ ok = true }) end
end)

-- ---- the platforms ----

RegisterNetEvent('d8-rails:stations', function(list) if type(list) == 'table' then stations = list end end)
CreateThread(function() TriggerServerEvent('d8-rails:stationsHello') end)

-- On top of the platform, when this place is in it or right beside it; else nil.
local function onPlatform(pos)
    for _, st in ipairs(stations) do
        local x, y, z = S.Local(st, pos)
        for _, f in ipairs(st.floors or {}) do
            if x > f[1] - 0.8 and x < f[3] + 0.5 and z > f[2] - 0.5 and z < f[4] + 0.5 and y > -0.7 and y < f[5] + 0.5 then
                local at = S.Middle(st, math.max(x, f[1]), f[5], z)
                return { x = at.x, y = at.y + 0.05, z = at.z }
            end
        end
    end
    return nil
end

-- Where one gets out of a cab with these two doors: on the platform when there is one at a door, else at the left one.
function RailsStationExit(left, right)
    return left and onPlatform(left) or right and onPlatform(right) or left or right
end
