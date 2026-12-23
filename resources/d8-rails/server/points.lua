-- d8-rails interaction points (E at a switch or a barrier post). Day8Core takes 500 points of one resource and sends
-- a player all of them again when one changes, so only those with a player near are given to it.

local CELL, EVERY = 32.0, 500
local points, grid, shown = {}, {}, {} -- id -> point; cell -> { [id] = true }; id -> true
local where, players = {}, 0 -- source -> the cell that player was in at the last look; how many there were
local news = false -- a point came or went since then

local function key(cx, cz) return cx * 1048576 + cz end
local function cellOf(pos) return math.floor(pos.x / CELL), math.floor(pos.z / CELL) end

-- options as for AddInteraction: { pos, radius, text, cooldownMs }
function RailsAddPoint(id, options)
    RailsRemovePoint(id)
    local cell = key(cellOf(options.pos))
    points[id] = { options = options, cell = cell }
    grid[cell] = grid[cell] or {}
    grid[cell][id] = true
    news = true
end

function RailsRemovePoint(id)
    local p = points[id]
    if not p then return end
    points[id], news = nil, true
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

-- Every point in the cell of a player and the ones around it: at least 32 m each way. As long as every player is in the
-- cell they were in and no point came or went there is nothing to do.
function RailsUpdatePoints()
    if not news and next(points) == nil then return end
    local at, count = {}, 0
    for _, src in ipairs(GetPlayers() or {}) do
        local p = GetPlayer(src)
        if p and p.position then
            local cell = key(cellOf(p.position))
            at[src], count = cell, count + 1
            if where[src] ~= cell then news = true end
        end
    end
    if count ~= players then news = true end
    where, players = at, count
    if not news then return end
    news = false
    local want, cells = {}, {}
    for _, cell in pairs(at) do
        for x = -1, 1 do
            for z = -1, 1 do cells[cell + key(x, z)] = true end
        end
    end
    count = 0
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
    local other = false
    while true do
        Wait(EVERY)
        other = not other
        if news or other then RailsUpdatePoints() end
    end
end)
