-- d8-rails: what a driver has to slow down for. A curve holds a train up to a speed (Physics.DerailAccel: 44 km/h in the
-- curves of 6 m that players lay), and running into the end of the track costs health. The bar in the cab says TOO FAST
-- with the speed to go down to, in time to brake for it (Physics.WarnSeconds). It only tells: the driver brakes.
-- Day8Core says how the track runs ahead (GetTrainLead). On an easy line only the metres nobody looked at yet are looked
-- at, about ten places a second for a train at full speed; for one that stands or walks nothing is.

local max, min, floor, abs, sqrt = math.max, math.min, math.floor, math.abs, math.sqrt

local STEP = 2      -- metres between two places: in the shortest curve there are two of them
local FAR = 100     -- as far as GetTrainLead looks
local SPARE = 0.8   -- the share of its brakes it is taken to have: a slope down takes some

-- trainId -> { way, at = when, to = metres looked at with nothing found, near = there is something, brake, braked = when, limit }
local seen = {}

-- As a sign along the line has it: km/h in steps of 5.
local function sign(metres) return max(5, floor((metres * 3.6 + 0.01) / 5) * 5) end

-- How hard its brakes slow it down (m/s2), by what it weighs now, cargo included.
local function brakes(trainId)
    local live, force = GetTrain(trainId), 0
    for _, c in ipairs(live and live.cars or {}) do
        force = force + ((RailsState.registeredCars and RailsState.registeredCars[c.type] or {}).brake or 20000)
    end
    return max(0.5, min(6, force / max(1000, live and live.mass or 40000)))
end

-- One look for one train. True: look again soon.
local function look(trainId, t)
    local ph = Config.Physics or {}
    local seconds = tonumber(ph.WarnSeconds) or 2.5
    local kmh, _, _, _, _, _, derailed = D8Rails.Motion(trainId)
    local s = seen[trainId]
    -- what the end of the track asks: a bump that costs nothing (nil: it never costs anything)
    local bump = RailsDamageSet and RailsDamageSet('Enabled') and RailsDamageSet('ToTrain') and max(5, RailsDamageSet('SafeKmh')) or nil
    local bends = ph.Derail ~= false and (tonumber(ph.DerailAccel) or 25) or nil
    if not kmh or derailed or seconds <= 0 or not (bump or bends) or abs(kmh) <= (bump or 15) then
        seen[trainId] = nil
        return false
    end
    local v, way = abs(kmh) / 3.6, kmh < 0 and -1 or 1
    if not s or s.way ~= way or t - s.at > 3000 then
        s = { way = way, at = t, to = 0 }
        seen[trainId] = s
    end
    if not s.brake or t - s.braked > 5000 then s.brake, s.braked = brakes(trainId) * SPARE, t end
    local far = min(FAR, v * seconds + v * v / (2 * s.brake))
    -- (one step back, for a train that went faster than it did at the last look)
    local from = s.near and 0 or max(0, s.to - v * (t - s.at) / 1000 * 1.1 - STEP)
    s.at, s.limit = t, nil
    if from + STEP > far then
        s.to = min(s.to, far)
        return true
    end
    local at, was = GetTrainLead(trainId, from)
    if not at then return false end
    local top, found = (tonumber(ph.DerailKmh) or 81) / 3.6, false
    if top <= 0 then top = 1e9 end
    local x, z = at.x, at.z
    for m = from + STEP, far, STEP do
        local p, heading = GetTrainLead(trainId, m)
        local dx, dz = p.x - x, p.z - z
        local ends = dx * dx + dz * dz < 0.01
        local most = nil
        if ends then
            most = bump and bump / 3.6
        elseif bends then
            local turn = abs((heading - was + 180) % 360 - 180)
            if turn > 0.5 then
                most = sqrt(bends * STEP / math.rad(turn))
                most = most < top and sign(most) / 3.6 or nil
            end
        end
        if most then
            found = true
            -- as fast as it may go here to be slow enough there
            local room = max(0, m - STEP - v * seconds)
            if v > most and v * v > most * most + 2 * s.brake * room then s.limit = min(s.limit or 1e9, floor(most * 3.6 + 0.5)) end
        end
        if ends then break end
        x, z, was = p.x, p.z, heading
    end
    s.near = found
    s.to = found and 0 or far
    return true
end

--- The speed (km/h) this train has to go down to, now, for what comes: a curve that does not hold it, or the end of the
--- track. nil: nothing asks for that.
function RailsSlowTo(trainId)
    local s = seen[trainId]
    return s and s.limit
end

--- One round over the trains somebody drives: milliseconds until the next.
function RailsAheadTick()
    if type(GetTrainLead) ~= 'function' then return 60000 end
    local t, soon, driven = GetGameTimer(), false, {}
    for source, trainId in pairs(RailsState.driverToTrain) do
        driven[trainId] = true
        local was = RailsSlowTo(trainId)
        if D8Rails.Try('what lies ahead of a train', look, trainId, t) then soon = true end
        if RailsSlowTo(trainId) ~= was and RailsTellHud then RailsTellHud(source, trainId) end
    end
    for trainId in pairs(seen) do if not driven[trainId] then seen[trainId] = nil end end
    return soon and 250 or 1000
end

CreateThread(function()
    while true do Wait(D8Rails.Try('what lies ahead of a train', RailsAheadTick) or 1000) end
end)
