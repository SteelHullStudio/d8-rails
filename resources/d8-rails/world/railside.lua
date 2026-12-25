-- d8-rails: what stands along the line of a new world, worked out once and saved with it as 'railside': a list per kind of
-- numbers. client/railside.lua shows what is near the player. Here: the portals at both ends of every tunnel.
D8World = D8World or {}
local W = D8World
local floor = math.floor

local function short(v) return floor(v * 100 + 0.5) / 100 end

--- A list of things under construction: add(kind, x, y, z, yaw, scale), and what is saved: { kinds = { [kind] = { x, y, z, yaw, ... } } }.
function W.Things()
    local kinds, count = {}, 0
    local function add(kind, x, y, z, yaw)
        local list = kinds[kind]
        if not list then list = {} kinds[kind] = list end
        local q = #list
        list[q + 1], list[q + 2], list[q + 3], list[q + 4] = short(x), short(y), short(z), short(yaw % 360)
        count = count + 1
    end
    return add, kinds, function() return count end
end

--- A portal at both ends of every roof, with walls along the cutting before it unless the next tunnel begins there.
function W.Portals(lines, add)
    local count = 0
    for _, line in ipairs(lines) do
        local all = {}
        for _, s in ipairs(line.stretches) do for _, r in ipairs(s.roofs or {}) do all[#all + 1] = r end end
        table.sort(all, function(a, b) return a.from < b.from end)
        for i, r in ipairs(all) do
            for _, e in ipairs({ { r.first, i > 1 and r.from - all[i - 1].to or 99 }, { r.last, all[i + 1] and all[i + 1].from - r.to or 99 } }) do
                local p = e[1]
                add('Portal', p.x, p.y, p.z, p.yaw)
                if e[2] > 22 then add('Wings', p.x, p.y, p.z, p.yaw) end
                count = count + 1
            end
        end
    end
    return count
end

AddWorldStep('ground', function(w)
    local settings = type(Config) == 'table' and type(Config.World) == 'table' and Config.World or {}
    local plan = settings.Enabled == true and w:load('rails')
    if type(plan) ~= 'table' then return end
    local add, kinds = W.Things()
    local own = type(settings.Track) == 'table' and settings.Track.Tunnels
    if own ~= false and not (type(own) == 'table' and own.Portals == false) then
        local n = W.Portals(plan.lines, add)
        if n > 0 then print(('railway: %d tunnel portals'):format(n)) end
    end
    w:save('railside', { version = 1, kinds = kinds })
end)
