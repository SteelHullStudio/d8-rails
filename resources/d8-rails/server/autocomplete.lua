-- d8-rails auto-complete: works out the way from the open end a player aims at to other open ends, shows it on the
-- player's screen and lays it only after they confirm.

local pending = {} -- source -> { options, atMs }
local MAX_PIECES = 80

local function cfg() return Config.AutoComplete or {} end
local function clientEnd(e)
    return { x = e.position.x, y = e.position.y - D8Rails.RailTop, z = e.position.z, yaw = e.yaw or 0 }
end
local function flatDist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function itemOf(prefab) return D8Rails.TrackByPrefab[prefab].item end

-- The pieces at the end of a line that can be taken up, last one first: { { id, prefab, e = the end that opens }, ... }
local function tail(e, count)
    local out, at, used = {}, e, {}
    for _ = 1, count do
        local hit = nil
        for id, rec in pairs(RailsState.tracks) do
            if rec.pos and RailsDist3(rec.pos, at) <= 10 and not used[id] then
                local live = GetTrackPiece(id)
                local cs = live and live.connectors or {}
                if #cs == 2 and not rec.gap then
                    for i, c in ipairs(cs) do
                        if RailsDist3(c.position, { x = at.x, y = at.y + D8Rails.RailTop, z = at.z }) < 0.02
                            and math.abs((c.yaw + 180 - at.yaw + 180) % 360 - 180) < 1 then
                            local o = cs[3 - i]
                            hit = { id = id, prefab = rec.prefab, free = o.free,
                                e = { x = o.position.x, y = o.position.y - D8Rails.RailTop, z = o.position.z, yaw = o.yaw % 360 } }
                        end
                    end
                end
            end
            if hit then break end
        end
        if not hit or hit.free then break end -- nothing behind it: taking it up would leave no end
        out[#out + 1] = hit
        used[hit.id] = true
        at = hit.e
    end
    return out
end

-- Blocks in the way, missing ground, or other track crossed on the way.
local function blocked(poses, a, b, taken)
    for _, p in ipairs(poses) do
        D8Rails.Gap.Piece(p.prefab)
        local ok, why = RailsCheckLevelGround(p.prefab, p, p.yaw, Config.AllowRaisedTrack ~= false)
        if not ok then return why end
        for _, f in ipairs(D8Rails.TrackByPrefab[p.prefab].footprint) do
            local x, z = D8Rails.RotateXZ(p.x, p.z, f[1], f[2], p.yaw)
            local pt = { x = x, y = p.y, z = z }
            if flatDist(pt, a) > 3.0 and flatDist(pt, b) > 3.0 then
                local t = FindTrack(vector3(x, p.y + D8Rails.RailTop, z), 1.5)
                if t and t.piece and not taken[t.piece] then return 'other track is in the way' end
            end
        end
    end
    return nil
end

-- One way worked out: { a, b (the ends), pieces, plan (what closes the last gap), take = ids, poses, need, length }
local function withRoute(a, b, route, stock)
    local pieces = D8Rails.Route.Pieces(route, stock)
    local poses, ends = {}, {}
    for _, half in ipairs({ { pieces.a, a }, { pieces.b, b } }) do
        local at = half[2]
        for _, pc in ipairs(half[1]) do
            local pose, nextEnd = D8Rails.Route.Pose(pc.prefab, pc.connector, at)
            if not pose then return nil end
            poses[#poses + 1] = pose
            at = nextEnd
        end
        ends[#ends + 1] = at
    end
    local plan = D8Rails.Gap.Plan(ends[1], ends[2])
    if not plan then return nil end
    for _, p in ipairs(plan.poses) do poses[#poses + 1] = p end
    if #poses > MAX_PIECES then return nil end
    return { a = a, b = b, pieces = pieces, last = pieces.last, poses = poses, need = pieces.need, take = {}, length = route.length }
end

local function withGap(a, b, taken, stock)
    local plan = D8Rails.Gap.Plan(a, b)
    if not plan then return nil end
    local last = 'Track_Straight_1m'
    for _, prefab in ipairs({ 'Track_Diagonal_Long', 'Track_Straight_2m', 'Track_Diagonal_Short', 'Track_Straight_1m' }) do
        if (stock[prefab] or 0) > 0 then last = prefab end
    end
    -- a piece taken up can be the one that is laid again
    for _, t in ipairs(taken) do if (stock[last] or 0) <= 0 and D8Rails.Gap.Fits(t.prefab) then last = t.prefab end end
    return { a = a, b = b, pieces = { a = {}, b = {} }, last = last, poses = plan.poses, need = { [last] = 1 }, take = taken, length = plan.length }
end

-- Every way from the free end nearest to pos, best first (one per other end, at most 6). nil and why when none.
-- pause: called between ends, to spread the work over ticks.
-- limits: to (only towards the open end nearest to that point), takeUp = false (never take up a piece),
-- maxLength, ends (how many other ends are tried, 8), checkGround = false.
function RailsAutoComplete(pos, stock, pause, limits)
    limits = limits or {}
    local best = nil
    for _, e in ipairs(GetFreeTrackEnds(vector3(pos.x, pos.y + D8Rails.RailTop, pos.z), 1.0) or {}) do
        local d = RailsDist3(e.position, { x = pos.x, y = pos.y + D8Rails.RailTop, z = pos.z })
        if not best or d < best.d then best = { d = d, e = e } end
    end
    if not best then return nil, 'aim at an open end of a track' end
    local a = clientEnd(best.e)
    local maxLength = tonumber(limits.maxLength) or cfg().MaxLength or 60
    local others = {}
    for _, e in ipairs(GetFreeTrackEnds(best.e.position, maxLength) or {}) do
        local b = clientEnd(e)
        if flatDist(a, b) + math.abs(a.y - b.y) > 0.001 then others[#others + 1] = b end
    end
    if limits.to then
        local only, onlyD = nil, 1.5
        for _, b in ipairs(others) do
            local d = RailsDist3(b, limits.to)
            if d < onlyD then only, onlyD = b, d end
        end
        others = { only }
        if not only then return nil, 'no open track end at the place to go to' end
    end
    if #others == 0 then return nil, ('no other open track end within %d m'):format(maxLength) end
    table.sort(others, function(p, q) return flatDist(p, a) < flatDist(q, a) end)
    local options, reason = {}, nil
    local line = tail(a, 4)
    for i = 1, math.min(#others, limits.ends or 8) do
        local b, found = others[i], nil
        if pause then pause() end
        local function accept(o)
            if not o then return false end
            local taken = {}
            for _, t in ipairs(o.take) do taken[t.id] = true end
            local why = limits.checkGround ~= false and blocked(o.poses, o.a, o.b, taken) or nil
            if why then reason = reason or why return false end
            found = o
            return true
        end
        if not accept(withGap(a, b, {}, stock)) then
            -- the ends overlap or lie too close for the bend: take up the last piece or pieces first
            local len, side = D8Rails.Gap.Measure(a, b)
            if limits.takeUp ~= false and len and len > -6 and len < 5 and math.abs(side) < 1.5 and math.abs(side) > 0.003 then
                local taken = {}
                for _, t in ipairs(line) do
                    taken[#taken + 1] = t
                    local copy = {}
                    for k, v in ipairs(taken) do copy[k] = v end
                    if accept(withGap(t.e, b, copy, stock)) then break end
                end
            end
        end
        if not found then
            for n, route in ipairs(D8Rails.Route.Solve(a, b, maxLength, 12)) do
                if pause and n % 3 == 1 then pause() end
                if accept(withRoute(a, b, route, stock)) then break end
            end
        end
        if found then options[#options + 1] = found end
    end
    if #options == 0 then return nil, reason or 'no way to another open end fits here' end
    table.sort(options, function(p, q) return p.length + #p.poses < q.length + #q.poses end)
    while #options > 6 do options[#options] = nil end
    return options
end

-- What it costs in words, and what is missing.
local function cost(o, stock)
    local have = {}
    for k, v in pairs(stock) do have[k] = v end
    if Config.RefundOnRemove then for _, t in ipairs(o.take) do have[t.prefab] = (have[t.prefab] or 0) + 1 end end
    local parts, missing = {}, {}
    for _, prefab in ipairs(D8Rails.Route.Prefabs) do
        local n = o.need[prefab]
        if n then
            local label = D8Rails.TrackByPrefab[prefab].label
            parts[#parts + 1] = n .. 'x ' .. label
            if (have[prefab] or 0) < n then missing[#missing + 1] = (n - (have[prefab] or 0)) .. 'x ' .. label end
        end
    end
    return table.concat(parts, ', '), #missing > 0 and table.concat(missing, ', ') or nil
end

local function countStock(source, done)
    local stock, i = {}, 0
    local function nextOne()
        i = i + 1
        local prefab = D8Rails.Route.Prefabs[i]
        if not prefab then return done(stock) end
        GetItemCount(source, itemOf(prefab), function(n)
            stock[prefab] = tonumber(n) or 0
            nextOne()
        end)
    end
    nextOne()
end

local function begin(source, pos)
    local function refuse(why) Notify(source, 'Auto-complete: ' .. tostring(why) .. '.', { type = 'error', seconds = 6 }) end
    if not Config.EnableBuilding or cfg().Enabled == false then return refuse('switched off on this server') end
    local p = GetPlayer(source)
    if not p or not p.position then return end
    if RailsDist3(p.position, pos) > (Config.BuildRange or 14.0) then return refuse('too far away') end
    pending[source] = nil
    countStock(source, function(stock) CreateThread(function()
        local options, why = RailsAutoComplete(pos, stock, function() Wait(0) end)
        if not options then return refuse(why) end
        pending[source] = { options = options, atMs = GetGameTimer() }
        local out = {}
        for i, o in ipairs(options) do
            local text, missing = cost(o, stock)
            if cfg().RequireItems == false then text, missing = 'free', nil end
            local poses = {}
            for k, q in ipairs(o.poses) do
                local meta = D8Rails.TrackByPrefab[q.prefab]
                poses[k] = { m = meta.model or q.prefab, x = q.x, y = q.y, z = q.z, yaw = q.yaw }
            end
            out[i] = { poses = poses, length = o.length, cost = text, missing = missing, take = #o.take }
        end
        TriggerClientEvent('d8-rails:completePreview', source, out)
    end) end)
end

-- Takes all items or none.
local function takeAll(source, need, done)
    local list, got = {}, {}
    for prefab, n in pairs(need) do list[#list + 1] = { item = itemOf(prefab), n = n, prefab = prefab } end
    local function back() for _, g in ipairs(got) do GiveItem(source, g.item, g.n) end end
    local i = 0
    local function nextOne()
        i = i + 1
        local w = list[i]
        if not w then return done(true, back) end
        TakeItem(source, w.item, w.n, function(ok)
            if not ok then back() return done(false, nil, D8Rails.TrackByPrefab[w.prefab].label) end
            got[#got + 1] = w
            nextOne()
        end)
    end
    nextOne()
end

-- Lays an option. Nothing stays when a part fails. Returns the ids, or nil and why.
-- options: persist = false keeps it out of the save; script = true: no items were paid, so no piece gives any back
-- and every piece is taken up by itself.
function RailsLayComplete(o, owner, options)
    options = options or {}
    local ids, taken = {}, {}
    local function undo(why)
        for i = #ids, 1, -1 do RemoveTrack(ids[i]) RailsState.tracks[ids[i]] = nil end
        for i = #taken, 1, -1 do -- put back what was taken up, exactly where it lay
            local rec = taken[i]
            local id = PlaceTrack(rec.prefab, vector3(rec.pos.x, rec.pos.y, rec.pos.z), rec.yaw, { snap = false })
            if id then rec.id = id RailsState.tracks[id] = rec end
        end
        RailsMarkDirty('tracks')
        return nil, why
    end
    for _, t in ipairs(o.take) do
        local rec = RailsState.tracks[t.id]
        if not rec or not RemoveTrack(t.id) then return undo('a train stands on a piece that has to be taken up') end
        RailsState.tracks[t.id] = nil
        taken[#taken + 1] = rec
    end
    local ends = {}
    for _, half in ipairs({ { o.pieces.a, o.a }, { o.pieces.b, o.b } }) do
        local at = { x = half[2].x, y = half[2].y + D8Rails.RailTop, z = half[2].z, yaw = half[2].yaw }
        for _, pc in ipairs(half[1]) do
            if not RailsEnsureFitPiece(pc.prefab) then return undo('unknown track piece') end
            local id, err = AttachTrack(pc.prefab, vector3(at.x, at.y, at.z), { radius = 0.1, connector = pc.connector })
            if not id then return undo(err) end
            ids[#ids + 1] = id
            local live = GetTrackPiece(id)
            local fit = pc.prefab ~= pc.pay and not options.script
            RailsState.tracks[id] = { id = id, prefab = pc.prefab, pos = RailsVecTable(live.position), yaw = live.yaw, branch = 1, owner = owner,
                gap = fit and ('auto-%d-%.2f-%.2f'):format(id, live.position.x, live.position.z) or nil, gapPrefab = fit and pc.pay or nil }
            if options.persist == false then RailsState.tracks[id].persist = false end
            for _, c in ipairs(live.connectors) do
                if c.name ~= pc.connector then at = { x = c.position.x, y = c.position.y, z = c.position.z, yaw = (c.yaw + 180) % 360 } end
            end
        end
        ends[#ends + 1] = { x = at.x, y = at.y - D8Rails.RailTop, z = at.z, yaw = at.yaw }
    end
    local plan = D8Rails.Gap.Plan(ends[1], ends[2])
    if not plan then return undo('the ends do not meet') end
    local closing, err = RailsCloseGap(plan, ends[1], ends[2], not options.script and o.last or nil, owner, options)
    if not closing then return undo(err) end
    for _, id in ipairs(closing) do ids[#ids + 1] = id end
    RailsMarkDirty('tracks')
    return ids, taken
end

-- The export: lays the way from the open end nearest to `from` to the one nearest to `to` (nil: the best one within
-- reach), without a player and without items. options: persist, owner, maxLength, takeUp, checkGround.
-- Returns the piece ids and { length = metres }, or nil and why.
function RailsCompleteBetween(from, to, options)
    options = type(options) == 'table' and options or {}
    local x, y, z = D8Rails.Reuse.XYZ(from)
    if not x then return nil, 'give a position' end
    local tx, ty, tz = nil, nil, nil
    if to ~= nil then
        tx, ty, tz = D8Rails.Reuse.XYZ(to)
        if not tx then return nil, 'the place to go to is not a position' end
    end
    local stock = {}
    for _, prefab in ipairs(D8Rails.Route.Prefabs) do stock[prefab] = 1000 end
    local found, why = RailsAutoComplete({ x = x, y = y, z = z }, stock, nil, { to = tx and { x = tx, y = ty, z = tz } or nil,
        takeUp = options.takeUp == true, maxLength = options.maxLength, ends = 3, checkGround = options.checkGround })
    if not found then return nil, why end
    local ids, err = RailsLayComplete(found[1], options.owner, { persist = options.persist, script = true })
    if not ids then return nil, err end
    return ids, { length = found[1].length }
end

RegisterNetEvent('d8-rails:complete', { rate = 1, burst = 3, maxBytes = 128, args = { 'number', 'number', 'number' } }, function(x, y, z)
    begin(source, vector3(x, y, z))
end)

RegisterNetEvent('d8-rails:completeCancel', { rate = 2, burst = 4, maxBytes = 32 }, function()
    pending[source] = nil
end)

RegisterNetEvent('d8-rails:completeConfirm', { rate = 1, burst = 3, maxBytes = 32, args = { 'integer' } }, function(index)
    local source = source
    local function refuse(why) Notify(source, 'Auto-complete: ' .. tostring(why) .. '.', { type = 'error', seconds = 6 }) end
    local wait = pending[source]
    pending[source] = nil
    local o = wait and wait.options[index]
    if not o or GetGameTimer() - wait.atMs > 120000 then return refuse('the preview is too old, start it again') end
    if not Config.EnableBuilding or cfg().Enabled == false then return refuse('switched off on this server') end
    local function lay(back)
        local ids, info = RailsLayComplete(o, GetPlayerSteamId(source))
        if not ids then
            if back then back() end
            refuse(info)
            return false
        end
        if Config.RefundOnRemove and cfg().RequireItems ~= false then
            for _, rec in ipairs(info) do GiveItem(source, itemOf(rec.prefab), 1) end
        end
        for _, id in ipairs(ids) do
            local rec = RailsState.tracks[id]
            TriggerEvent('d8-rails:trackPlaced', source, id, rec.prefab, rec.pos, rec.yaw)
        end
        Notify(source, ('Track completed: %d pieces, %.1f m.'):format(#ids, o.length), { type = 'success', seconds = 4 })
        return true
    end
    if cfg().RequireItems == false then return lay() end
    -- a piece that is taken up may be the one that is needed again: hand those out of the bill
    local need, reuse = {}, {}
    for prefab, n in pairs(o.need) do need[prefab] = n end
    if Config.RefundOnRemove then
        for _, t in ipairs(o.take) do
            if (need[t.prefab] or 0) > 0 then
                need[t.prefab] = need[t.prefab] - 1
                reuse[t.prefab] = (reuse[t.prefab] or 0) + 1
                if need[t.prefab] == 0 then need[t.prefab] = nil end
            end
        end
    end
    takeAll(source, need, function(ok, back, label)
        if not ok then return refuse('you need more ' .. tostring(label)) end
        -- the ones used again came back with the rest: take them now that they are there
        if lay(back) then for prefab, n in pairs(reuse) do TakeItem(source, itemOf(prefab), n, function() end) end end
    end)
end)

AddEventHandler('playerDropped', function(player) if player and player.source then pending[player.source] = nil end end)
