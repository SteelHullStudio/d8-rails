-- d8-rails: where a drawn line joins the main line. Trains from either direction get onto it: two switches on the main line,
-- one for each, whose branches come together in a third on the line itself. Only thinks.
D8World = D8World or {}
local W = D8World
local sin, cos, rad, max, min, abs, sqrt = math.sin, math.cos, math.rad, math.max, math.min, math.abs, math.sqrt

local function along(p, d) return p.x + sin(rad(p.yaw)) * d, p.z + cos(rad(p.yaw)) * d end

--- How deep one of two tracks that come together lies in the bank or the cutting of the other, in metres; 0: nowhere.
--- Both have a bed of 6 m and sides of 1.5 to 1; where they lie side by side at one height they share it.
function W.Tangled(a, b)
    local worst, p, q = 0, a.places, b.places
    for i = 1, #p, 8 do
        local least, k = 900, nil
        for j = 1, #q, 8 do
            local dx, dz = q[j] - p[i], q[j + 2] - p[i + 2]
            local d = dx * dx + dz * dz
            if d < least then least, k = d, j end
        end
        if k then
            local apart, up = sqrt(least), abs(q[k + 1] - p[i + 1])
            if up > 0.2 and apart < 6 + 1.5 * up then worst = max(worst, min(up, (6 + 1.5 * up - apart) / 1.5)) end
        end
    end
    return worst
end

-- d: what W.Follow found: curves, joints, spots (the straights for switches on the main line) and its helpers.
function W.Join(w, net, d, set)
    local ahead = set.SwitchRadius * sin(rad(set.SwitchAngle))
    local function switch(x, y, z, yaw, hand) return { x = x, y = y, z = z, yaw = yaw % 360, hand = hand, radius = set.SwitchRadius, angle = set.SwitchAngle, length = ahead } end
    local function arrive(sw, branch) local p = d.leaves(sw, branch) p.yaw = (p.yaw + 180) % 360 return p end

    local function search(g, from, to, bends, free)
        local why, long
        for _, bend in ipairs(bends) do
            local line, no = W.Search(g, from, to, { Radius = bend.radius, Grade = bend.grade, Ease = bend.ease or set.Ease, Rounding = bend.rounding or set.Rounding, Free = free, Limit = set.Limit }, net.note)
            if line then
                line.radius = bend.radius
                if line.length < 1.7 * d.dist(from.x, from.z, to.x, to.z) then return line end
                if not long or line.length < long.length then long = line end
            end
            why = no
        end
        return long, why
    end
    local grade = set.Bends[#set.Bends].grade
    local tight = {}
    for _, f in ipairs({ 1, 0.8, 0.6 }) do tight[#tight + 1] = { radius = set.JoinRadius * f, grade = grade, ease = 30 * f, rounding = 60 } end

    -- the switch on the line itself, with a way to it from both sides; { sw, legs } or nil
    local function meet(j, joint)
        local c, on = d.curves[joint.line], {}
        for _, s in ipairs(d.spots) do if s.stop.joint == j then on[s.stop.k] = s end end
        if not on[1] and not on[2] then return nil, 'no room on the main line for a switch' end
        local ring = {}
        for k, s in pairs(on) do
            if k == 1 then local x, z = along(s.p, 6) ring[k] = { sw = switch(x, s.p.y, z, s.p.yaw, joint.hand), line = s.line, at = s.at + 6 }
            else local x, z = along(s.p, s.p.length - 6) ring[k] = { sw = switch(x, s.p.y, z, s.p.yaw + 180, -joint.hand), line = s.line, at = s.at + s.p.length - 6 } end
        end
        local tip = c.at(joint.e == 1 and 0 or c.length)
        local home = d.curves[1].at((d.curves[1].near(tip.x, tip.z)))
        local best, why = nil, 'no way from the main line'
        for _, more in ipairs({ 0, 120, 260 }) do
            local s = 0
            while s < c.length / 2 do local q = c.at(joint.e == 1 and s or c.length - s) if d.dist(q.x, q.z, home.x, home.z) >= joint.far + more then break end s = s + 16 end
            local g = W.LineGround(w, set, d.land)
            for _, l in ipairs(net.lines) do g:line(l, 12) end
            local found = d.places(w, g, c, joint.e == 1 and s or c.length - s, 50, { 50, 80, 16 }, set)
            for n = 1, min(3, #found) do
                local p = found[n]
                local inward = joint.e == 1 and { x = p.x, z = p.z, yaw = p.yaw } or { x = p.ox, z = p.oz, yaw = (p.yaw + 180) % 360 }
                local x, z = along(inward, 5 + ahead)
                local face = (inward.yaw + 180) % 360
                local function right(q) return q and (q.sw.x - x) * cos(rad(face)) - (q.sw.z - z) * sin(rad(face)) or 0 end
                local sw = switch(x, p.y, z, face, right(ring[2]) > right(ring[1]) and 1 or -1)
                local legs, got = {}, 0
                for k, r in pairs(ring) do
                    local line, no = search(g, d.leaves(r.sw, true), arrive(sw, k == 2), tight, 130)
                    if line then legs[k], got = line, got + 1 else why = no end
                end
                -- the two of them must not lie in each other's bank: then one goes round the other
                local tangle = got == 2 and W.Tangled(legs[1], legs[2]) or 0
                for k = 1, 2 do if tangle > 0.3 then
                    local g2 = W.LineGround(w, set, d.land)
                    for _, l in ipairs(net.lines) do g2:line(l, 12) end
                    g2:line(legs[3 - k], 14)
                    local line = search(g2, d.leaves(ring[k].sw, true), arrive(sw, k == 2), tight, 60)
                    local less = line and W.Tangled(line, legs[3 - k])
                    if less and less < tangle then legs[k], tangle = line, less end
                end end
                if got > 0 and (not best or got > best.got or got == best.got and tangle < best.tangle) then best = { sw = sw, legs = legs, got = got, ring = ring, cost = p.cost, tangle = tangle } end
                if best and best.got == 2 and best.tangle <= 0.3 then return best end
            end
        end
        return best, why
    end

    local function add(sw, line, at) net.junctions[#net.junctions + 1] = { sw = sw, line = line, at = at } return #net.junctions end
    local function put(line, from, to) line.id, line.link, line.begin, line.finish = #net.lines + 1, true, from, to line.crossings = {} net.lines[line.id] = line return line end

    for i = 2, #d.curves do
        local c, ends, ways = d.curves[i], {}, {}
        for j, joint in ipairs(d.joints) do if joint.line == i then
            local m, why = meet(j, joint)
            if m then ends[joint.e] = m
                if m.tangle > 0.3 then d.say('line %d: the two ways onto the main line lie %.1f m in each other\'s bank at %d, %d', i, m.tangle, math.floor(m.sw.x), math.floor(m.sw.z)) end
                if m.got < 2 then d.say('line %d joins the main line for one direction only: %s', i, tostring(why)) end
            else d.say('line %d does not join the main line: %s', i, tostring(why)) end
        end end
        local g = d.grids.get(set.Widths[1])
        -- 20 m of straight track behind the switch, then on to the stations of this line and to its other end
        local sites = {}
        local function site(m, first)
            local yaw = (m.sw.yaw + (first and 180 or 0)) % 360
            local p = { x = m.sw.x, y = m.sw.y, z = m.sw.z, yaw = yaw, length = 20, side = 1, cost = 0, stop = { switch = true } }
            if not first then p.x, p.z = along(p, -20) end
            p.ox, p.oz = along(p, 20) p.town = { x = p.x, z = p.z }
            return { p }
        end
        local function tip(s) local found = d.places(w, g, c, s, set.JoinStraight, { 160, 120, 20 }, set) for _, p in ipairs(found) do p.stop = { tip = true } end return found end
        sites[1] = ends[1] and site(ends[1], true) or tip(set.JoinStraight)
        table.sort(d.stops[i], function(a, b) return a.s < b.s end)
        for _, st in ipairs(d.stops[i]) do
            local found = d.places(w, g, c, st.s, set.StationLength, { 200, 120, 20 }, set, st.town)
            for _, p in ipairs(found) do p.stop = st end
            if #found > 0 then sites[#sites + 1] = found else d.say('no place for the station of %s', tostring(st.name)) end
        end
        sites[#sites + 1] = ends[2] and site(ends[2], false) or tip(c.length - set.JoinStraight)
        local whole, why = nil, 'no place to begin or end'
        if #sites[1] > 0 and #sites[#sites] > 0 then
            local one = W.Walk(w, d.grids, sites, false, set, net.note)
            if #one.left == 0 then
                local list = {}
                -- its stations and the track behind its switches stay level, whatever else is done to the line
                local fixed, gone = {}, 0
                for n, s in ipairs(one.stations) do
                    local track, on = d.straight(s), one.lines[n]
                    list[#list + 1] = track list[#list + 1] = on
                    fixed[n] = { from = gone, to = gone + s.length }
                    gone = gone + (#track.places / 4 - 1) * track.step + (on and (#on.places / 4 - 1) * on.step or 0)
                end
                whole = d.together(list)
                whole.fixed = fixed
                for _, s in ipairs(one.stations) do if not s.stop.switch and not s.stop.tip then
                    local id = #net.stations + 1
                    net.stations[id] = { id = id, x = s.x, y = s.y, z = s.z, yaw = s.yaw, side = s.side, length = s.length, places = s.places, name = s.stop.name, link = true }
                    net.towns[id] = { x = s.stop.town.x, z = s.stop.town.z, radius = set.TownRadius, station = id, own = true }
                end end
            else why = one.left[1] end
        end
        if whole then
            local at = {}
            for e = 1, 2 do if ends[e] then
                local m = ends[e]
                at[e] = add(m.sw)
                for k, leg in pairs(m.legs) do
                    local r = m.ring[k]
                    put(leg, { add(r.sw, r.line, r.at), 'Conn_C' }, { at[e], k == 2 and 'Conn_C' or 'Conn_B' })
                end
            end end
            put(whole, at[1] and { at[1], 'Conn_A' } or nil, at[2] and { at[2], 'Conn_A' } or nil)
            local most, x, z = d.beside(whole, c)
            d.say('line %d: %.1f km, at most %d m beside the drawing%s', i, whole.length / 1000, math.floor(most), x and (', at %d, %d'):format(math.floor(x), math.floor(z)) or '')
        else d.say('line %d is not laid: %s', i, tostring(why)) end
    end
end
