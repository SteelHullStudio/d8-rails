-- d8-rails: how every level crossing of a new world is laid out. The road comes up to the rails and lies level with them, and it
-- is worked out where the arms, lamps, stop lines, fences and warning signs stand, for a road at any angle to the track. Saved
-- with the world as 'railcrossings'; server/roadcross.lua lays the road and works the arms, client/railside.lua shows the rest.
--
-- Everything is thought of from the road: s metres along it from the middle of the crossing, t metres to the right of it.
D8World = D8World or {}
local W = D8World
local sin, cos, rad, deg, abs, max, min, floor, ceil, sqrt = math.sin, math.cos, math.rad, math.deg, math.abs, math.max, math.min, math.floor, math.ceil, math.sqrt
local atan2 = math.atan2 or math.atan

W.LevelCrossings = {
    Enabled = true,
    Clear = 3.2,                        -- metres an arm, a post or a fence stays away from the middle of the track
    Level = 6, Ramp = 12,               -- metres of road on both sides level with the rails, and the metres it takes to get there
    Steep = 0.08, Longest = 60,         -- a road of the generator gets a longer ramp where it would climb more than so much a metre, up to so many metres
    Lift = 0.13,                        -- the ground of the road over the foot of the track (the rails are 0.2 high)
    Even = 0.05, Run = 110,             -- metres the rails may lie higher or lower at the edge of the road than at its middle, and the metres in which the line gets back to its own height. Even = false: it stays as it was
    ExitArms = 5.5,                     -- lanes together at least so wide get arms on both halves; 0: never, only in front of who comes
    Slant = 35,                         -- a road that crosses at less than so many degrees gets signs, no arms
    Signs = { 80, 160 },                -- metres before the crossing where a warning sign stands
    Fence = 6,                          -- metres of fence beside the outermost posts; 0: none
    Dirt = 4.9,                         -- a game road of gravel up to this width is a dirt track: signs only
    -- The roads that are drawn (w:road), from left to right along their points. A kind that is not here is one road of lanes.
    Profiles = {
        highway = { { 'shoulder', 3 }, { 'lane', 4 }, { 'lane', 4 }, { 'verge', 4 }, { 'lane', 4 }, { 'lane', 4 }, { 'shoulder', 3 } },
        provincial = { { 'cycle', 4 }, { 'verge', 4 }, { 'lane', 3 }, { 'lane', 3 }, { 'verge', 3 } },
        village = { { 'pavement', 2 }, { 'cycle', 2 }, { 'lane', 4 }, { 'cycle', 2 }, { 'pavement', 2 } },
    },
}

-- The mast with the lamps stands beside the drive that turns its arm, so many metres further from the road.
local ASIDE, BACK = 0.67, 0.42 -- and so many nearer to the track (client/railside.lua has the same number)

local function short(v) return floor(v * 100 + 0.5) / 100 end

--- The bands of a road as { surface, from, to }, metres from its middle. near: how far it has narrowed to the street of a town, 0 to 1.
function W.RoadBands(profile, near)
    local width, lanes, before, any = 0, 0, 0, false
    for _, p in ipairs(profile) do width = width + p[2] if p[1] == 'lane' then lanes = lanes + p[2] end end
    local function kept(p) return p[1] == 'lane' and p[2] * 9 / lanes or (p[1] == 'cycle' or p[1] == 'pavement') and min(p[2], 3) or 0 end
    if lanes == 0 then near = 0 end
    for _, p in ipairs(profile) do if p[1] == 'lane' then any = true end if not any and lanes > 0 then before = before + kept(p) end end
    local out, at, to = {}, -width / 2, -4.5 - before
    for _, p in ipairs(profile) do
        local wide = near > 0 and kept(p) or 0
        local a, b = at + (to - at) * near, at + p[2] + (to + wide - at - p[2]) * near
        if b - a > 0.3 then out[#out + 1] = { p[1], a, b } end
        at, to = at + p[2], to + wide
    end
    return out
end

--- What gets an arm of its own: { kind = 'lanes' | 'cycle' | 'pavement', from, to }. Cycle lanes and shoulders right beside the lanes go with them.
function W.RoadGroups(bands)
    local out, i = {}, 1
    while i <= #bands do
        local kind = bands[i][1]
        if kind == 'verge' then i = i + 1
        elseif kind == 'pavement' then out[#out + 1] = { kind = 'pavement', from = bands[i][2], to = bands[i][3] } i = i + 1
        else
            local j, lane = i, false
            while bands[j] and bands[j][1] ~= 'verge' and bands[j][1] ~= 'pavement' do lane = lane or bands[j][1] ~= 'cycle' j = j + 1 end
            out[#out + 1] = { kind = lane and 'lanes' or 'cycle', from = bands[i][2], to = bands[j - 1][3] }
            i = j
        end
    end
    return out
end

-- Where on a line (stride numbers a point, z at the last) a place lies: the number of its first number, how far to the next, metres away.
local function nearest(q, stride, x, z)
    local best, at, part = 1e18, 1, 0
    for i = 1, #q - stride, stride do
        local ax, az = q[i], q[i + stride - 1]
        local dx, dz = q[i + stride] - ax, q[i + stride * 2 - 1] - az
        local t = max(0, min(1, ((x - ax) * dx + (z - az) * dz) / max(1e-9, dx * dx + dz * dz)))
        local d = (ax + dx * t - x) ^ 2 + (az + dz * t - z) ^ 2
        if d < best then best, at, part = d, i, t end
    end
    return at, part, sqrt(best)
end

-- Along a road from a place on it: way 1 or -1. Gives a function of metres: x, z, how much further the road does not go, and the
-- height of a road that has one of its own.
local function walker(q, stride, at, part, way)
    local px, pz = q[at] + (q[at + stride] - q[at]) * part, q[at + stride - 1] + (q[at + stride * 2 - 1] - q[at + stride - 1]) * part
    local py = stride > 2 and q[at + 1] + (q[at + stride + 1] - q[at + 1]) * part or 0
    local function go(metres)
        local x, y, z, i = px, py, pz, way > 0 and at + stride or at
        while metres > 1e-9 and q[i] do
            local dx, dz, high = q[i] - x, q[i + stride - 1] - z, stride > 2 and q[i + 1] or 0
            local d = sqrt(dx * dx + dz * dz)
            if d >= metres then return x + dx / d * metres, z + dz / d * metres, 0, y + (high - y) * metres / d end
            metres, x, y, z, i = metres - d, q[i], high, q[i + stride - 1], i + way * stride
        end
        return x, z, metres, y
    end
    return go
end

--- Lays out one crossing. c: an entry of line.crossings; road: { line = numbers, stride, bands, dirt }; track: { x, z, x, z, ... } of
--- all rails near it; height(x, z): the ground. Gives what is saved, without heights where height is nil, and the line the ground
--- under the road gets. road.room(x, z): may the ground of the road be changed there? Without it: everywhere.
function W.LayCrossing(c, road, track, set, height)
    local at, part = nearest(road.line, road.stride, c.x, c.z)
    local on, back = walker(road.line, road.stride, at, part, 1), walker(road.line, road.stride, at, part, -1)
    local ax, az = back(10)
    local bx, bz = on(10)
    local dx, dz = bx - ax, bz - az
    local l = sqrt(dx * dx + dz * dz)
    if l < 1 then return nil end
    dx, dz = dx / l, dz / l
    local rx, rz, h = dz, -dx, rad(c.yaw)
    local ux, uz = sin(h), cos(h)
    local along, across = ux * dx + uz * dz, ux * rx + uz * rz
    local back_ = across < 0
    if back_ then ux, uz, along, across = -ux, -uz, -along, -across end -- the way of the track that goes to the right of the road
    local k = along / max(0.05, across)                                    -- the track is at s = k * t
    local function P(s, t) return c.x + dx * s + rx * t, c.z + dz * s + rz * t end
    local function clear(x, z)
        local least = 1e18
        for i = 1, #track, 2 do local d = (track[i] - x) ^ 2 + (track[i + 1] - z) ^ 2 if d < least then least = d end end
        return sqrt(least)
    end
    local function free(s, t) return clear(P(s, t)) end
    -- as near to the track as it may come, on the side way (-1: where who goes along the road comes from), clear of it from a to b
    local function stand(way, a, b, clear)
        local s = 0
        while s < 60 do
            local good = true
            for i = 0, 16 do if free(way * s, a + (b - a) * i / 16) < clear then good = false break end end
            -- on its own side of the rails for all of its length
            if good and (way * s - k * a) * way > 0 and (way * s - k * b) * way > 0 then return way * s end
            s = s + 0.25
        end
        return way * s
    end
    local function ground(x, z, or_) return height and height(x, z) or or_ or c.y end
    local yaw = deg(atan2(dx, dz)) % 360
    local left, right = road.bands[1][2], road.bands[#road.bands][3]
    local groups = W.RoadGroups(road.bands)
    local slant = deg(math.asin(min(1, across)))
    local arms, things, stops, lanes = {}, {}, {}, nil
    for _, g in ipairs(groups) do if g.kind == 'lanes' then lanes = lanes or g if g.to - g.from > lanes.to - lanes.from then lanes = g end end end
    local out = { x = short(c.x), y = short(c.y), z = short(c.z), yaw = short(c.yaw), heading = short(yaw), angle = short(slant), kind = road.kind, dirt = road.dirt or nil, k = short(k), across = short(across), back = back_ or nil, left = short(left), right = short(right), arms = arms, things = things, stops = stops }

    -- the road in the length: level beside the rails, then down or up to where it was, and it goes on there the way it went
    local flat, drawn = set.Level / max(0.2, across) + abs(k) * max(-left, right), road.stride > 2
    out.level, out.ramp = short(flat), set.Ramp
    local function own(go, s) local x, z, more, y = go(s) return drawn and y or ground(x, z), more, x, z end
    -- a ramp bends up or down over the first metres, goes on evenly, and bends into the way the road goes there (lean). m: metres along it
    local function high(r, m)
        local y, b, up = c.y + set.Lift, r.bend, r.up
        if m <= b then return y + up * m * m / b / 2 end
        local n = max(0, m - r.long + b)
        return y + up * (m - b / 2) + (r.lean - up) * n * n / b / 2
    end
    -- a drawn road is level here already: only its last bit up to the rails. One of the generator goes as it lies, over hill and dale
    local function ramp(go)
        local best = nil
        for long = set.Ramp, drawn and set.Ramp or max(set.Ramp, set.Longest), 4 do
            local far, more, x, z = own(go, flat + long)
            if best and (more > 0.01 or road.room and not road.room(x, z)) then break end
            local on, over = own(go, flat + long + 4)
            local lean, bend = over > 0.01 and 0 or max(-0.3, min(0.3, (on - far) / 4)), min(10, long * 0.4)
            local up = (far - c.y - set.Lift - lean * bend / 2) / (long - bend)
            if not best or abs(up) < best.steep - 0.004 then best = { long = long, lean = lean, bend = bend, up = up, steep = abs(up) } end
            if best.steep <= set.Steep then break end
        end
        return best
    end
    local profile, near = {}, {}
    for _, way in ipairs({ -1, 1 }) do
        local go, list = way < 0 and back or on, {}
        local r = ramp(go)
        for i = 0, ceil((flat + r.long) / 2 - 0.2) do
            local s = min(i * 2, flat + r.long)
            local x, z, more = go(s)
            if more > 0.01 then break end
            local q = #list
            list[q + 1], list[q + 2], list[q + 3] = x, high(r, max(0, s - flat)), z
            if s <= flat + set.Ramp + 0.01 then near[way] = q + 3 end
        end
        profile[way] = list
    end
    -- the piece that is laid, and all of the ground under it
    local function joined(back_, on_)
        local t = {}
        for i = back_ - 2, 4, -3 do local q = #t t[q + 1], t[q + 2], t[q + 3] = profile[-1][i], profile[-1][i + 1], profile[-1][i + 2] end
        local middle = #t / 3                                           -- so many points before the middle
        for i = 1, on_ do t[#t + 1] = profile[1][i] end
        return t, middle
    end
    out.road, out.middle = joined(near[-1], near[1])
    local base = joined(#profile[-1], #profile[1])

    local function thing(model, s, t, turn, scale) local x, z = P(s, t) things[#things + 1] = { model, x, z, (yaw + (turn or 0)) % 360, scale } end
    -- from one place to another, but not into a mast or a drive of that side of the crossing
    local function fence(x1, z1, x2, z2, posts)
        local d = sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
        local dx, dz = (x2 - x1) / max(0.01, d), (z2 - z1) / max(0.01, d)
        local function free(at)
            local x, z = x1 + dx * at, z1 + dz * at
            for _, a in ipairs(posts) do
                local bx, bz = a.x + sin(rad(a.yaw)) * BACK, a.z + cos(rad(a.yaw)) * BACK
                if (a.mx - x) ^ 2 + (a.mz - z) ^ 2 < 0.3 ^ 2 or (bx - x) ^ 2 + (bz - z) ^ 2 < 0.4 ^ 2 then return false end
            end
            return true
        end
        local from, to = 0, d
        while from < to and not free(from) do from = from + 0.05 end
        while to > from and not free(to) do to = to - 0.05 end
        x1, z1, x2, z2, d = x1 + dx * from, z1 + dz * from, x1 + dx * to, z1 + dz * to, to - from
        if d < 0.6 then return end
        local n = max(1, floor(d / 2 + 0.5))
        for i = 0, n - 1 do things[#things + 1] = { 'Fence', x1 + (x2 - x1) * i / n, z1 + (z2 - z1) * i / n, deg(atan2(x2 - x1, z2 - z1)) - 90, d / n / 2 } end
    end
    -- beside the edge of a group, on that side: metres to the arm, and how much further the mast stands; 0 is right before the drive
    local function beside(edge, side)
        for i, b in ipairs(road.bands) do
            if abs((side > 0 and b[2] or b[3]) - edge) < 0.01 then
                if b[1] ~= 'verge' then return 0.35, 0 end
                local last = i == 1 or i == #road.bands
                return 0.8, (last or b[3] - b[2] >= 3.6) and ASIDE or 0
            end
        end
        return 0.8, ASIDE
    end
    -- how far a drive at t on that side of a group reaches with its mast
    local function reach(group, side, t)
        local _, aside = beside(side > 0 and groups[group].to or groups[group].from, side)
        return t + side * (aside > 0 and aside + 0.35 or 0), aside
    end
    if road.dirt or slant < set.Slant or not lanes then
        -- a cross for who comes, on the right
        for _, way in ipairs({ -1, 1 }) do local t = way < 0 and right + 0.7 or left - 0.7 thing('Cross', stand(way, t, t, set.Clear), t, way < 0 and 0 or 180) end
    else
        for _, way in ipairs({ -1, 1 }) do
            local posts, turn = {}, way < 0 and 0 or 180
            -- to: where the arm begins, the side of the road it stands on; side: 1 the right of the road, -1 the left
            local function arm(kind, group, side, from, to, s, exit, length)
                local x, z = P(s, from)
                local _, aside = reach(group, side, from)
                local mx, mz = P(s, from + side * aside)
                local a = { x = x, z = z, yaw = (yaw + turn) % 360, arm = (yaw + (side > 0 and 180 or 0)) % 360, length = length or max(1, min(8, floor(abs(from - to) * 2 + 0.25) / 2)),
                    post = kind == 'lanes' and 'Mast' or 'Post', mx = mx, mz = mz, aside = aside, kind = kind, group = group, way = way, s = s, t = from, exit = exit or nil }
                arms[#arms + 1], posts[#posts + 1] = a, a
                return a
            end
            for i, g in ipairs(groups) do
                local wide = g.to - g.from
                if g.kind == 'lanes' then
                    local a, b, mine = g.from - beside(g.from, -1), g.to + beside(g.to, 1), way < 0 and 1 or -1 -- mine: the half of who comes from here
                    if wide >= set.ExitArms and set.ExitArms > 0 then
                        local s, mid = stand(way, reach(i, -1, a), reach(i, 1, b), set.Clear), (g.from + g.to) / 2
                        arm('lanes', i, 1, b, mid + 0.1, s, mine < 0)
                        arm('lanes', i, -1, a, mid - 0.1, s, mine > 0)
                        stops[#stops + 1] = { s = short(s + way * 1.2), from = short(mine > 0 and mid + 0.15 or g.from + 0.15), to = short(mine > 0 and g.to - 0.15 or mid - 0.15) }
                    else
                        local to = wide >= 5.5 and (g.from + g.to) / 2 or mine > 0 and g.from or g.to
                        local s = stand(way, reach(i, mine, mine > 0 and b or a), to, set.Clear)
                        arm('lanes', i, mine, mine > 0 and b or a, to, s)
                        stops[#stops + 1] = { s = short(s + way * 1.2), from = short(g.from + 0.15), to = short(g.to - 0.15) }
                    end
                else
                    -- from its outer side: away from the lanes
                    local side = (g.from + g.to) > (lanes.from + lanes.to) and 1 or -1
                    local from, to = side > 0 and g.to + 0.35 or g.from - 0.35, side > 0 and g.from or g.to
                    if g.kind == 'pavement' then to = to + side * 0.6 end -- the big post stands on its inner edge
                    local long = g.kind == 'cycle' and min(8, ceil(wide * 2) / 2 + 0.5) or nil
                    local s = stand(way, reach(i, side, from), long and from - side * long or to, set.Clear)
                    arm(g.kind, i, side, from, to, s, nil, long)
                    if g.kind == 'cycle' then stops[#stops + 1] = { s = short(s + way * 0.8), from = short(g.from + 0.1), to = short(g.to - 0.1), thin = true } end
                end
            end
            -- fences: between the post of one arm and the end of the next where nobody belongs, and beside the outermost
            table.sort(posts, function(a, b) return a.t < b.t end)
            local spans = {}
            for i, a in ipairs(posts) do
                local toRight = abs((a.arm - yaw + 540) % 360 - 180) < 1
                local mast = a.aside > 0 and a.aside + 0.35 or 0     -- the mast stands in the row too, on the other side than the arm
                spans[i] = { a.s, toRight and a.t - mast or a.t - a.length, toRight and a.t + a.length or a.t + mast, mast }
            end
            for i = 1, #spans - 1 do
                local a, b = spans[i], spans[i + 1]
                if b[2] - a[3] > 1.2 or (abs(a[1] - b[1]) > 1.2 and posts[i].group ~= posts[i + 1].group) then
                    local x1, z1 = P(a[1], a[3])
                    local x2, z2 = P(b[1], b[2])
                    fence(x1, z1, x2, z2, posts)
                end
            end
            if set.Fence > 0 then
                for _, side in ipairs({ -1, 1 }) do
                    local a = spans[side < 0 and 1 or #spans]
                    local x, z = P(a[1], a[side < 0 and 2 or 3])
                    local on = a[4] > 0 and 0.1 or 0.5
                    x, z = x + ux * side * on, z + uz * side * on
                    -- along the track, and turned away from it where the track bends towards it
                    local best, bx, bz = -1, nil, nil
                    for turned = 0, 60 do
                        local e = rad(ceil(turned / 2) * 3 * (turned % 2 == 0 and 1 or -1))
                        local ex, ez = (ux * cos(e) + uz * sin(e)) * side * set.Fence, (uz * cos(e) - ux * sin(e)) * side * set.Fence
                        local room = min(clear(x + ex / 2, z + ez / 2), clear(x + ex, z + ez))
                        if room > best + 0.01 then best, bx, bz = room, ex, ez end
                        if room >= set.Clear - 0.05 then break end
                    end
                    if best > set.Clear - 0.3 then fence(x, z, x + bx, z + bz, posts) end
                end
            end
        end
        -- the cabinet, on the right and behind the fence
        local t = right + 3.2
        thing('Relay', stand(-1, t - 0.7, t + 0.7, set.Clear + 1), t, 0)
    end

    -- the signs before it, for who comes from here
    for _, way in ipairs({ -1, 1 }) do
        local go, side = way < 0 and back or on, way < 0 and 1 or -1        -- side of the road (seen along its points) that is their right
        local edge = side > 0 and right or left
        if lanes then
            for _, b in ipairs(road.bands) do
                if b[1] == 'verge' and b[3] - b[2] >= 1.5 and abs((side > 0 and b[2] or b[3]) - (side > 0 and lanes.to or lanes.from)) < 0.01 then edge = (side > 0 and lanes.to or lanes.from) + side * 0.5 end
            end
        end
        for i, metres in ipairs(set.Signs) do
            if i < 3 and (not road.dirt or i == 1) then
                for more = 0, 25, 5 do
                    local x, z, over = go(metres + more)
                    if over > 0.01 then break end
                    local nx, nz = go(metres + more - 2)
                    local tx, tz = nx - x, nz - z                       -- the way who comes goes
                    local n = max(1e-6, sqrt(tx * tx + tz * tz))
                    tx, tz = tx / n, tz / n
                    local off = abs(edge) + 0.6
                    local sx, sz = x + tz * off, z - tx * off
                    if not road.open or road.open(sx, sz) then
                        things[#things + 1] = { 'Warn_' .. i, sx, sz, deg(atan2(tx, tz)) % 360 }
                        break
                    end
                end
            end
        end
    end
    return out, base
end

--- Every drawn road and gravel road, cut into short pieces with the box around each: looking through all of them takes long.
function W.CutRoads(laid, roads)
    local pieces = {}
    local function cut(r, q, stride, half)
        for from = 1, #q - stride, stride * 16 do
            local p = { road = r, line = {}, stride = stride, half = half, x0 = 1e9, x1 = -1e9, z0 = 1e9, z1 = -1e9 }
            for i = from, min(#q, from + stride * 17 - 1) do p.line[#p.line + 1] = q[i] end
            for i = 1, #p.line, stride do
                local x, z = p.line[i], p.line[i + stride - 1]
                p.x0, p.x1, p.z0, p.z1 = min(p.x0, x), max(p.x1, x), min(p.z0, z), max(p.z1, z)
            end
            pieces[#pieces + 1] = p
        end
    end
    for _, r in ipairs(laid) do cut(r, r.line, 3, r.width / 2) end
    for _, r in ipairs(roads) do if r.kind == 'gravel' or #laid == 0 then cut(r, r.points, 2, min(r.width, 26) / 2) end end
    return pieces
end

--- Those of a list of pieces that come within reach metres of a place.
function W.Around(x, z, reach, list)
    local out = {}
    for _, p in ipairs(list) do if x > p.x0 - reach and x < p.x1 + reach and z > p.z0 - reach and z < p.z1 + reach then out[#out + 1] = p end end
    return out
end

--- Metres from a place to the nearest edge of a road out of a list of pieces.
function W.ToRoad(x, z, list)
    local best = 1e9
    for _, p in ipairs(W.Around(x, z, 30, list)) do local _, _, d = nearest(p.line, p.stride, x, z) best = min(best, d - p.half) end
    return best
end

AddWorldStep('ground', function(w)
    local settings = type(Config) == 'table' and type(Config.World) == 'table' and Config.World or {}
    if settings.Enabled ~= true then return end
    local set = {} for k, v in pairs(W.LevelCrossings) do set[k] = v end
    for k, v in pairs(type(settings.LevelCrossings) == 'table' and settings.LevelCrossings or {}) do set[k] = v end
    local plan = w:load('rails')
    if not set.Enabled or type(plan) ~= 'table' then return end
    local laid, roads, towns = w.laid and w:laid() or {}, w:roads(), w:towns()

    local function inTown(x, z, reach)
        for _, t in ipairs(towns) do for i = 1, #t.tiles, 2 do
            if x > t.tiles[i] - reach and x < t.tiles[i] + 150 + reach and z > t.tiles[i + 1] - reach and z < t.tiles[i + 1] + 150 + reach then return true end
        end end
        return false
    end
    -- how far a drawn road has narrowed there: over its last 70 m before a town
    local function near(q, at)
        local most = 0
        for _, e in ipairs({ { 1, at }, { #q - 2, #q - 2 - at } }) do
            local t = 1 - e[2] / 3 * 4 / 70 -- a point every 4 m
            if t > most and inTown(q[e[1]], q[e[1] + 2], 12) then most = t end
        end
        return most * most * (3 - 2 * most)
    end
    local rails, cell = {}, 64
    for _, line in ipairs(plan.lines) do for i = 1, #line.places, 4 do
        local key = floor(line.places[i] / cell) * 65536 + floor(line.places[i + 2] / cell)
        rails[key] = rails[key] or {}
        local q = #rails[key]
        rails[key][q + 1], rails[key][q + 2] = line.places[i], line.places[i + 2]
    end end
    local function trackNear(x, z)
        local out = {}
        for a = -1, 1 do for b = -1, 1 do
            for _, v in ipairs(rails[(floor(x / cell) + a) * 65536 + floor(z / cell) + b] or {}) do out[#out + 1] = v end
        end end
        return out
    end
    local pieces, around = W.CutRoads(laid, roads), W.Around

    local out, armed, signed = { version = 1, crossings = {} }, 0, 0
    for _, line in ipairs(plan.lines) do for _, c in ipairs(line.crossings) do
        if c.level then
            local road, best, ways = nil, 9, around(c.x, c.z, 260, pieces)
            for _, p in ipairs(around(c.x, c.z, 9, ways)) do
                local r, _, _, d = p.road, nearest(p.line, p.stride, c.x, c.z)
                if d < best and p.stride == 3 then
                    local at = nearest(r.line, 3, c.x, c.z)
                    best, road = d, { line = r.line, own = r, stride = 3, kind = r.kind, bands = W.RoadBands(set.Profiles[r.kind] or { { 'lane', r.width } }, near(r.line, at)) }
                end
            end
            if not road then
                for _, p in ipairs(around(c.x, c.z, 9, ways)) do
                    local r, _, _, d = p.road, nearest(p.line, p.stride, c.x, c.z)
                    if d < best and p.stride == 2 and r.kind == c.kind then best, road = d, { line = r.points, own = r, stride = 2, kind = r.kind, dirt = r.kind == 'gravel' and r.width <= set.Dirt or nil, bands = { { 'lane', -min(r.width, 14) / 2, min(r.width, 14) / 2 } } } end
                end
                if road and road.kind == 'gravel' then road.gravel = true end
            end
            if road then
                local track = trackNear(c.x, c.z)
                road.open = function(x, z)
                    if inTown(x, z, 0) then return false end
                    for i = 1, #track, 2 do if (track[i] - x) ^ 2 + (track[i + 1] - z) ^ 2 < 25 then return false end end
                    for _, p in ipairs(around(x, z, 20, ways)) do if p.road ~= road.own then local _, _, d = nearest(p.line, p.stride, x, z) if d < p.half + 0.8 then return false end end end
                    return w:water(x, z) == nil or w:water(x, z) < w:height(x, z)
                end
                -- a longer ramp stops before a town, another road, water and the bank of a line
                local half = (road.bands[#road.bands][3] - road.bands[1][2]) / 2
                road.room = function(x, z)
                    if inTown(x, z, half + 6) or w:water(x, z) and w:water(x, z) > w:height(x, z) - 0.3 then return false end
                    local lines = trackNear(x, z)
                    for i = 1, #lines, 2 do if (lines[i] - x) ^ 2 + (lines[i + 1] - z) ^ 2 < (half + 10) ^ 2 then return false end end
                    for _, p in ipairs(around(x, z, half + 24, ways)) do if p.road ~= road.own then local _, _, d = nearest(p.line, p.stride, x, z) if d < p.half + half + 3 then return false end end end
                    return true
                end
                local one, base = W.LayCrossing(c, road, track, set, function(x, z) return w:height(x, z) end)
                if one and #one.road >= 6 then
                    local wide = one.right - one.left
                    -- the masts beside it stand level with it. Square ends: a round one would level the road behind it as well, half its width far
                    W.Newer(w, 'shape', { line = base, bed = wide + 3, side = 2, blend = 2 }, 'ends', 'flat')
                    W.KeepClear(w, base, wide + 4, 3)
                    for _, a in ipairs(one.arms) do
                        a.y, a.my, a.aside = short(w:height(a.x, a.z)), short(w:height(a.mx, a.mz)), nil
                        for _, k in ipairs({ 'x', 'z', 'mx', 'mz', 'yaw', 'arm', 's', 't' }) do a[k] = short(a[k]) end
                    end
                    local list = {}
                    for i, t in ipairs(one.things) do
                        local y = w:height(t[2], t[3])
                        list[i] = { t[1], short(t[2]), short(y), short(t[3]), short(t[4]), t[5] and short(t[5]) or nil }
                        if t[1] == 'Fence' then                     -- goes up and down with the ground
                            local long, h = t[5] * 2, rad(t[4])
                            list[i][7] = short(deg(atan2(w:height(t[2] + cos(h) * long, t[3] - sin(h) * long) - y, long)))
                        end
                    end
                    for i, v in ipairs(one.road) do one.road[i] = short(v) end
                    one.things, one.line, one.at, one.gravel = list, line.id, c.at, road.gravel
                    -- the piece of track under the planks
                    local reach = (max(-one.left, one.right) + abs(one.k) * 2) / max(0.2, one.across) + 4
                    local first = max(0, floor((c.at - reach) / line.step))
                    one.track, one.begin = {}, short(c.at - first * line.step)
                    for q = first * 4 + 1, min(#line.places, (ceil((c.at + reach) / line.step) + 1) * 4) do one.track[#one.track + 1] = line.places[q] end
                    one.bands = {}
                    for i, b in ipairs(road.bands) do one.bands[i] = { b[1], short(b[2]), short(b[3]) } end
                    out.crossings[#out.crossings + 1] = one
                    if #one.arms > 0 then armed = armed + 1 else signed = signed + 1 end
                end
            end
        end
    end end
    w:save('railcrossings', out)
    print(('railway: %d level crossings with arms, %d with signs'):format(armed, signed))
end)
