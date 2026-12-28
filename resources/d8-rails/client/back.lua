-- d8-rails: what comes back to you, such as the cars and cargo of a towed train or your plough, goes into your bag. The
-- server keeps the list (server/tow.lua) and asks for a part of it; here goes in what fits, and the answer says how much
-- that was. The rest stays on the list: nothing falls on the ground.

local floor, max, min = math.floor, math.max, math.min
local last, answer = nil, nil -- the last one and what was said to it: asked again it gets the same answer, and nothing twice

-- rows: { { name, count, quality, worn }, ... }. How many of each went in; -1: this game does not know that item.
-- nil: not in the world yet.
local function putIn(rows)
    local holds, free, unsure, kept = {}, 0, 0, 0 -- item name -> the slots that have some of it, from the first on; empty slots
    local function look()
        local inv = GetLocalInventory()
        if not inv then return false end
        holds, free, unsure = {}, -kept, 0
        for i = 1, tonumber(inv.bagSize) or 0 do
            local s = (inv.bag or {})[tostring(i)]
            if s then
                holds[s.name] = holds[s.name] or {}
                table.insert(holds[s.name], s)
            else
                free = free + 1
            end
        end
        return true
    end
    -- Empty slots that are certain. What was meant for a slot that has some of it already may have taken an empty one after
    -- all (blocks with another paint, a server with smaller stacks): before the last one goes the bag is looked at again.
    local function room()
        if unsure > 0 and free - unsure < 1 then look() end
        return free - unsure
    end
    if not look() then return nil end
    local got = {}
    for i, row in ipairs(rows) do
        local info, left = GetItemInfo(row.name), row.count
        local stack = info and max(1, floor(tonumber(info.stack) or 1))
        if row.worn then
            -- the server lays it at our feet, as worn as it is: only as many as there is room for
            local n = min(left, info and room() or 0)
            left, free, kept = left - n, free - n, kept + n
        elseif info then
            for _, s in ipairs(stack > 1 and holds[info.name] or {}) do
                local n = min(left, stack - s.count)
                if n > 0 and room() > 0 then
                    if not AddLocalItem(row.name, n, row.quality) then break end
                    s.count, left, unsure = s.count + n, left - n, unsure + 1
                end
            end
            while left > 0 and room() > 0 do
                local n = min(left, stack)
                if not AddLocalItem(row.name, n, row.quality) then break end
                left, free = left - n, free - 1
            end
        end
        got[i] = info and row.count - left or -1
    end
    return got
end

RegisterNetEvent('d8-rails:back', function(number, rows)
    if number ~= last then
        local got = putIn(rows)
        if not got then return end -- it is asked again when we are there
        last, answer = number, got
    end
    TriggerServerEvent('d8-rails:gotBack', number, answer)
end)

CreateThread(function()
    while not GetLocalInventory() do Wait(1000) end
    TriggerServerEvent('d8-rails:backHello')
end)
