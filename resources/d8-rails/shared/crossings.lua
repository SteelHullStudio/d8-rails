-- d8-rails: the way over the rails at a level crossing of the world. The server lays planks there that carry who goes over them,
-- every player's game puts the baulks on top. Both ask here where that is.

local abs, ceil, max, sqrt = math.abs, math.ceil, math.max, math.sqrt
local SURFACE = { lane = true, shoulder = true, cycle = true, pavement = true }
local HALF, LONG = 1.22, 2 -- metres from the middle of the track to the edge of the baulks; how long one piece is

--- The surfaces of a road that lie together, as { from, to } metres beside its middle.
function RailsCrossingBands(bands)
    local out = {}
    for _, b in ipairs(bands) do
        if SURFACE[b[1]] then
            local last = out[#out]
            if last and b[2] - last[2] < 0.6 then last[2] = b[3] else out[#out + 1] = { b[2], b[3] } end
        end
    end
    return out
end

--- Where the baulks lie: { { from, pieces }, ... }, metres along c.track and pieces of two metres. Their ends are square to the
--- track, so they come out far enough on both sides for a road that crosses slantwise.
function RailsCrossingDecks(c)
    local spans, out, more = {}, {}, abs(c.k) * HALF
    for i, g in ipairs(RailsCrossingBands(c.bands)) do
        local a, b = g[1] / c.across, g[2] / c.across
        if c.back then a, b = -b, -a end
        spans[i] = { c.begin + a - more, c.begin + b + more }
    end
    table.sort(spans, function(a, b) return a[1] < b[1] end)
    local function whole(a, b) local n = max(1, ceil((b - a) / LONG - 0.1)) return (a + b) / 2 - n * LONG / 2, n end
    for _, s in ipairs(spans) do
        local from, n = whole(s[1], s[2])
        local last = out[#out]
        if last and from < last[1] + last[2] * LONG + 0.3 then
            last.to = max(last.to, s[2])
            last[1], last[2] = whole(last.from, last.to)
        else
            out[#out + 1] = { from, n, from = s[1], to = s[2] }
        end
    end
    return out
end

--- The pieces of those: calls put(number, x, y, z, yaw, pitch) for each; its middle, on the foot of the track, for a model along +x.
function RailsCrossingBaulks(c, put)
    local p, step = c.track, 0
    if #p < 8 then return end
    step = sqrt((p[5] - p[1]) ^ 2 + (p[6] - p[2]) ^ 2 + (p[7] - p[3]) ^ 2)
    local last, n = #p / 4 - 2, 0
    local function at(metres)
        local i = math.floor(metres / step)
        if i < 0 or i > last then return nil end
        local q, k = i * 4, metres / step - i
        return p[q + 1] + (p[q + 5] - p[q + 1]) * k, p[q + 2] + (p[q + 6] - p[q + 2]) * k, p[q + 3] + (p[q + 7] - p[q + 3]) * k
    end
    for _, d in ipairs(RailsCrossingDecks(c)) do
        for i = 0, d[2] - 1 do
            local ax, ay, az = at(d[1] + i * LONG)
            local bx, by, bz = at(d[1] + (i + 1) * LONG)
            if ax and bx then
                n = n + 1
                local dx, dy, dz = bx - ax, by - ay, bz - az
                local atan2 = math.atan2 or math.atan
                put(n, (ax + bx) / 2, (ay + by) / 2, (az + bz) / 2, math.deg(atan2(dx, dz)) - 90, math.deg(atan2(dy, sqrt(dx * dx + dz * dz))))
            end
        end
    end
end
