-- d8-rails and electricity. A barrier or a switch is connected when a power block stands beside it that is wired and gets
-- power: a relay, the Railway Switch Control Box, any block of any mod that the grid knows. Connected, it works by itself
-- and from a distance; without power it is worked by hand, on the spot. Settings: Config.Electric.
--
-- Nothing polls: power is asked for when a train comes near or somebody presses something, and kept for a moment.

local STANDARD = { Reach = 4, KeepSeconds = 2, RemoteNeedsPower = true, SwitchesByThemselves = true }

local function E(key)
    local own = Config.Electric
    if type(own) == 'table' and type(own[key]) == type(STANDARD[key]) then return own[key] end
    return STANDARD[key]
end

local SOURCE = { generator = true, solar = true, battery = true }
local kept, said = {}, {} -- key -> { at, on }; key -> what another resource says of it

-- Does power reach a wired block within reach? nil: this Day8Core cannot tell.
function RailsPowerNear(pos, reach)
    if type(GetPowerNodesNear) ~= 'function' then return nil end
    for _, n in ipairs(GetPowerNodesNear({ x = math.floor(pos.x), y = math.floor(pos.y), z = math.floor(pos.z) }, reach) or {}) do
        -- a generator that only stands there is no network
        if n.live and ((n.wires or 0) > 0 or not SOURCE[n.kind]) then return true end
    end
    return false
end

local function powered(key, pos)
    if said[key] ~= nil then return said[key] end
    local k, at = kept[key], GetGameTimer()
    if not k or at - k.at > E('KeepSeconds') * 1000 or at < k.at then
        k = { at = at, on = RailsPowerNear(pos, E('Reach')) }
        kept[key] = k
    end
    return k.on
end

function RailsBarrierPowered(b) return powered('b' .. b.id, b.pos) end

function RailsSwitchPowered(pieceId)
    local rec = RailsState.switches[pieceId]
    local live = rec and rec.pos or (GetTrackPiece(pieceId) or {}).position
    return live and powered('s' .. pieceId, live) or false
end

function RailsForgetPower(key) kept[key], said[key] = nil, nil end

-- May it be worked from the cab or a control box? box: the place of that box, which may have the power itself.
function RailsRemoteWorks(on, box)
    if not E('RemoteNeedsPower') or on == nil or on then return true end
    return box ~= nil and RailsPowerNear(box, 1) == true
end

RailsNoPowerText = 'No power here: work it by hand on the spot, or wire a power block within %d m of it.'
function RailsNoPower(source) Notify(source, RailsNoPowerText:format(math.floor(E('Reach'))), { type = 'error' }) end

--- For electricity that Day8 cannot see: a resource says whether this switch has power (nil: look for it again).
exports('SetSwitchPower', function(pieceId, on)
    pieceId = tonumber(pieceId)
    if not pieceId or not RailsState.switches[pieceId] then return false end
    if on == nil then said['s' .. pieceId] = nil else said['s' .. pieceId] = on == true end
    return true
end)

--- Has this switch power?
exports('IsSwitchPowered', function(pieceId) return RailsSwitchPowered(tonumber(pieceId) or 0) == true end)

-- Switches with power set themselves for a train that comes out of a branch. For a train that comes from the other side the
-- driver chooses, from the cab.
local around = {} -- train -> { at, list }
local function dist(a, b)
    local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(x * x + y * y + z * z)
end

local function look()
    for train in pairs(RailsState.trains) do
        local kmh = GetTrainMotion(train)
        local lead = kmh and math.abs(kmh) > 1 and GetTrainLead(train)
        if lead then
            local mine = around[train]
            if not mine or dist(mine.at, lead) > 60 then
                mine = { at = lead, list = {} }
                for id, rec in pairs(RailsState.switches) do
                    if rec.pos and dist(rec.pos, lead) < 120 then mine.list[#mine.list + 1] = { id = id, pos = rec.pos } end
                end
                around[train] = mine
            end
            local ahead = 8 + math.abs(kmh) / 3.6 * 0.5
            for _, s in ipairs(mine.list) do
                if RailsState.switches[s.id] and dist(s.pos, lead) < ahead + 12 and RailsSwitchPowered(s.id) then
                    for m = 2, ahead, 3 do
                        local p, heading = GetTrainLead(train, m)
                        local f = p and FindTrack(p, 0.6)
                        if f and f.piece == s.id then
                            -- against the direction of the path: out of the branch
                            if math.cos(math.rad(heading - f.heading)) < 0 and f.path ~= GetSwitch(s.id) then
                                if RailsSetSwitchInternal(s.id, f.path) then TriggerEvent('d8-rails:switchSetItself', s.id, f.path, train) end
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    for train in pairs(around) do if not RailsState.trains[train] then around[train] = nil end end
end

CreateThread(function()
    while true do
        Wait(500)
        if E('SwitchesByThemselves') and type(GetTrainLead) == 'function' and type(GetTrainMotion) == 'function' and next(RailsState.switches) then look() end
    end
end)
