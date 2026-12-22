-- d8-rails interaction points (E at a switch or a barrier post). Day8Core takes 500 points of one resource and sends
-- a player all of them again when one changes, so only those with a player near are given to it.

local CELL, EVERY = 32.0, 500
local points, grid, shown = {}, {}, {} -- id -> point; cell -> { [id] = true }; id -> true

local function key(cx, cz) return cx * 1048576 + cz end
local function cellOf(pos) return math.floor(pos.x / CELL), math.floor(pos.z / CELL) end

-- options as for AddInteraction: { pos, radius, text, cooldownMs }
function RailsAddPoint(id, options)
    RailsRemovePoint(id)
    local cell = key(cellOf(options.pos))
    points[id] = { options = options, cell = cell }
    grid[cell] = grid[cell] or {}
    grid[cell][id] = true
end

function RailsRemovePoint(id)
    local p = points[id]
    if not p then return end
    points[id] = nil
    grid[p.cell][id] = nil
    if next(grid[p.cell]) == nil then grid[p.cell] = nil end
    if shown[id] then shown[id] = nil RemoveInteraction(id) end
end

function RailsSetPointText(id, text)
    local p = points[id]
    if not p or p.options.text == text then return end
    p.options.text = text
    if shown[id] then SetInteractionText(id, text) end
end

-- Every point in the cell of a player and the ones around it: at least 32 m each way.
function RailsUpdatePoints()
    local want, cells = {}, {}
    for _, src in ipairs(GetPlayers() or {}) do
        local p = GetPlayer(src)
        if p and p.position then
            local cx, cz = cellOf(p.position)
            for x = cx - 1, cx + 1 do
                for z = cz - 1, cz + 1 do cells[key(x, z)] = true end
            end
        end
    end
    local count = 0
    for cell in pairs(cells) do
        for id in pairs(grid[cell] or {}) do
            if count < 450 then want[id] = true count = count + 1 end
        end
    end
    for id in pairs(shown) do
        if not want[id] then shown[id] = nil RemoveInteraction(id) end
    end
    for id in pairs(want) do
        if not shown[id] then shown[id] = true AddInteraction(id, points[id].options) end
    end
end

CreateThread(function()
    while true do
        Wait(EVERY)
        RailsUpdatePoints()
    end
end)
