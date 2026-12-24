-- d8-rails: the fences along a line, on both sides. Only thinks: gives back from where to where a fence stands, of which kind,
-- and how far from the track. Open at crossings, bridges and tunnels; whole near a town, old and full of holes in the wild.
D8World = D8World or {}
local W = D8World
local abs, floor, max, min = math.abs, math.floor, math.max, math.min

W.Fences = {
    Enabled = true,
    Away = 4,                           -- metres from the middle of the track, on flat ground
    Beyond = 1.5,                       -- metres past the edge of a cutting or the foot of a bank
    Farthest = 26,                      -- further away than this there is no fence
    Every = 8,                          -- metres between two places where its distance is given
    Lean = 1.5,                         -- metres it may go aside from one of those to the next
    Crossing = 4, Bridge = 3, Tunnel = 6, -- metres open past the edge of a road, a bridge and a tunnel
    Town = 420,                         -- so near to a town the fence is whole
    Hole = 0.35,                        -- in the wild: the share of pieces that are gone
    Piece = { 30, 110 }, Gap = { 8, 60 }, -- how long a piece stands, and how long a hole is
    Shortest = 8,                       -- a shorter piece is not worth it
}

--- Where another line lies within so many metres: line.open = { { from, to }, ... }. Between two tracks stands no fence.
function W.Together(lines, near)
    local any = false
    for _, l in ipairs(lines) do any = any or l.link end
    if not any then return end
    local cells = {}
    local function key(x, z) return floor(x / near) * 65536 + floor(z / near) end
    for i, l in ipairs(lines) do for k = 1, #l.places, 8 do
        local c = key(l.places[k], l.places[k + 2])
        cells[c] = cells[c] or {}
        cells[c][#cells[c] + 1] = { l.places[k], l.places[k + 2], i, l.link }
    end end
    for i, l in ipairs(lines) do
        l.open = {}
        for k = 0, #l.places / 4 - 1, 2 do
            local x, z, found = l.places[k * 4 + 1], l.places[k * 4 + 3], false
            for a = -near, near, near do for b = -near, near, near do
                for _, p in ipairs(cells[key(x + a, z + b)] or {}) do if p[3] ~= i and (p[4] or l.link) and (p[1] - x) ^ 2 + (p[2] - z) ^ 2 < near * near then found = true end end
            end end
            if found then
                local at, last = k * l.step, l.open[#l.open]
                if last and at - last.to < 12 then last.to = at else l.open[#l.open + 1] = { from = at, to = at } end
            end
        end
    end
end

--- line: { places, step, length, stretches, crossings, beside = { [-1] = height of the ground over the rails on the left, every
--- Every metres, [1] = on the right } }. near(x, z): is a town near? Gives { { side, kind = 'wire' | 'old', from, to, away = { ... } }, ... }.
function W.FenceLine(line, near, settings, bed, slope)
    local set = {} for k, v in pairs(W.Fences) do set[k] = v end
    for k, v in pairs(settings or {}) do set[k] = v end
    local out = {}
    if not set.Enabled then return out end
    local n, p, on = floor(line.length / set.Every), line.places, {}
    -- where it is open, on both sides
    local function open(from, to) for i = max(0, math.ceil(from / set.Every)), min(n, floor(to / set.Every)) do on[i] = 'open' end end
    for i = 0, n do on[i] = false end
    for _, s in ipairs(line.stretches) do
        if s.kind == 'bridge' then open(s.from - set.Bridge, s.to + set.Bridge) elseif s.kind == 'tunnel' then open(s.from - set.Tunnel, s.to + set.Tunnel) end
    end
    for _, s in ipairs(line.open or {}) do open(s.from - set.Every, s.to + set.Every) end
    for _, c in ipairs(line.crossings or {}) do if c.level then
        local half = (c.width or 10) / 2 / math.sin(math.rad(max(30, c.angle or 90))) + set.Crossing
        open(c.at - half - set.Every / 2, c.at + half + set.Every / 2)
    end end
    for i = 0, n do
        if not on[i] then local k = min(floor(i * set.Every / line.step + 0.5), #p / 4 - 1) * 4 on[i] = near(p[k + 1], p[k + 3]) and 'wire' or 'old' end
    end
    for _, side in ipairs({ -1, 1 }) do
        local away, beside = {}, line.beside[side]
        for i = 0, n do away[i] = max(set.Away, bed / 2 + abs(beside[i + 1] or 0) * slope + set.Beyond) end
        -- it goes aside in time: no corners
        for i = 1, n do away[i] = max(away[i], away[i - 1] - set.Lean) end
        for i = n - 1, 0, -1 do away[i] = max(away[i], away[i + 1] - set.Lean) end
        local run, left, gap = nil, 0, false
        local function close(i) if run then run.to = i * set.Every if run.to - run.from >= set.Shortest then out[#out + 1] = run end run = nil end end
        for i = 0, n do
            local kind = on[i]
            if kind == 'open' or away[i] > set.Farthest then kind = nil end
            if kind == 'old' then
                if left <= 0 then
                    gap = math.random() < set.Hole
                    local t = gap and set.Gap or set.Piece
                    left = t[1] + math.random() * (t[2] - t[1])
                end
                left = left - set.Every
                if gap then kind = nil end
            else left = 0 end
            if run and run.kind ~= kind then
                -- one kind goes on where the other ends
                if kind then run.away[#run.away + 1] = floor(away[i] * 10 + 0.5) / 10 close(i) else close(i - 1) end
            end
            if kind then
                run = run or { side = side, kind = kind, from = i * set.Every, away = {} }
                run.away[#run.away + 1] = floor(away[i] * 10 + 0.5) / 10
            end
        end
        close(n)
    end
    return out
end
