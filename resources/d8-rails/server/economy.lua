-- d8-rails economy layer: recipes, loot and trader entries via the Day8 A30 direct layer.
-- Everything here is toggleable in config.lua so frameworks (e.g. orp-railways) can disable
-- vanilla crafting/loot/trader entries without touching the core track/train resource.

local RECIPES = {
    -- Tier 1: Basic track sections (forged iron + wood at workbench)
    {
        item = 'd8railTrackStraight2m',
        count = 2,
        craft_area = 'workbench',
        craft_time = 10,
        ingredients = { resourceForgedIron = 6, resourceWood = 8 },
    },
    {
        item = 'd8railTrackStraight1m',
        count = 2,
        craft_area = 'workbench',
        craft_time = 6,
        ingredients = { resourceForgedIron = 3, resourceWood = 4 },
    },
    {
        item = 'd8railTrackDiagonalShort',
        count = 2,
        craft_area = 'workbench',
        craft_time = 8,
        ingredients = { resourceForgedIron = 4, resourceWood = 6 },
    },
    {
        item = 'd8railTrackDiagonalLong',
        count = 1,
        craft_area = 'workbench',
        craft_time = 12,
        ingredients = { resourceForgedIron = 6, resourceWood = 8 },
    },

    -- Tier 2: Curves, crossing, ramp, buffer stop & infrastructure blocks
    {
        item = 'd8railTrackCurve45R6R',
        count = 1,
        craft_area = 'workbench',
        craft_time = 14,
        ingredients = { resourceForgedIron = 8, resourceWood = 10 },
    },
    {
        item = 'd8railTrackCurve45R6L',
        count = 1,
        craft_area = 'workbench',
        craft_time = 14,
        ingredients = { resourceForgedIron = 8, resourceWood = 10 },
    },
    {
        item = 'd8railTrackCurve90R6',
        count = 1,
        craft_area = 'workbench',
        craft_time = 20,
        ingredients = { resourceForgedIron = 14, resourceWood = 18 },
    },
    {
        item = 'd8railTrackCrossing',
        count = 1,
        craft_area = 'workbench',
        craft_time = 18,
        ingredients = { resourceForgedIron = 12, resourceWood = 12, resourceMechanicalParts = 2 },
    },
    {
        item = 'd8railTrackRamp1Block',
        count = 1,
        craft_area = 'workbench',
        craft_time = 24,
        ingredients = { resourceForgedIron = 10, resourceConcreteMix = 25, resourceWood = 10 },
    },
    {
        item = 'd8railTrackBufferStop',
        count = 1,
        craft_area = 'workbench',
        craft_time = 15,
        ingredients = { resourceForgedIron = 10, resourceWood = 16 },
    },
    {
        item = 'd8railStationPost',
        count = 1,
        craft_area = 'workbench',
        craft_time = 10,
        ingredients = { resourceForgedIron = 4, resourceWood = 10 },
    },
    {
        item = 'd8railStationPlan',
        count = 1,
        craft_area = 'workbench',
        craft_time = 10,
        ingredients = { resourcePaper = 10, resourceForgedIron = 2 },
    },
    {
        item = 'd8railSwitchControlBox',
        count = 1,
        craft_area = 'workbench',
        craft_time = 16,
        ingredients = { resourceForgedIron = 6, resourceElectricParts = 4, resourceMechanicalParts = 2 },
    },

    -- Tier 3: Switches and crossing barrier (forged iron + mechanical/electrical parts)
    {
        item = 'd8railSwitch45R',
        count = 1,
        craft_area = 'workbench',
        craft_time = 25,
        ingredients = { resourceForgedIron = 16, resourceWood = 16, resourceMechanicalParts = 6, resourceSpring = 2 },
    },
    {
        item = 'd8railSwitch45L',
        count = 1,
        craft_area = 'workbench',
        craft_time = 25,
        ingredients = { resourceForgedIron = 16, resourceWood = 16, resourceMechanicalParts = 6, resourceSpring = 2 },
    },
    {
        item = 'd8railSwitch90R',
        count = 1,
        craft_area = 'workbench',
        craft_time = 30,
        ingredients = { resourceForgedIron = 20, resourceWood = 20, resourceMechanicalParts = 8, resourceSpring = 2 },
    },
    {
        item = 'd8railSwitch90L',
        count = 1,
        craft_area = 'workbench',
        craft_time = 30,
        ingredients = { resourceForgedIron = 20, resourceWood = 20, resourceMechanicalParts = 8, resourceSpring = 2 },
    },
    {
        item = 'd8railSwitch453Way',
        count = 1,
        craft_area = 'workbench',
        craft_time = 38,
        ingredients = { resourceForgedIron = 26, resourceWood = 24, resourceMechanicalParts = 12, resourceSpring = 4 },
    },
    {
        item = 'd8railCrossingBarrier',
        count = 1,
        craft_area = 'workbench',
        craft_time = 30,
        ingredients = { resourceForgedIron = 16, resourceMechanicalParts = 8, resourceElectricParts = 6, resourceSpring = 2 },
    },

    -- Tier 4: Rolling stock wagons & locomotive repair kits
    {
        item = 'd8railCartMine',
        count = 1,
        craft_area = 'workbench',
        craft_time = 45,
        ingredients = { resourceForgedIron = 40, resourceMechanicalParts = 12, resourceSpring = 4, resourceWood = 10 },
    },
    {
        item = 'd8railWagonFlat',
        count = 1,
        craft_area = 'workbench',
        craft_time = 65,
        ingredients = { resourceForgedIron = 75, resourceWood = 80, resourceMechanicalParts = 18, resourceSpring = 8 },
    },
    {
        item = 'd8railWagonBox',
        count = 1,
        craft_area = 'workbench',
        craft_time = 85,
        ingredients = { resourceForgedIron = 95, resourceForgedSteel = 20, resourceWood = 60, resourceMechanicalParts = 22, resourceSpring = 8 },
    },
    {
        item = 'd8railWagonTank',
        count = 1,
        craft_area = 'workbench',
        craft_time = 90,
        ingredients = { resourceForgedSteel = 45, resourceForgedIron = 60, resourceMechanicalParts = 24, resourceSpring = 8, resourceOil = 6 },
    },
    {
        item = 'd8railWagonPassenger',
        count = 1,
        craft_area = 'workbench',
        craft_time = 95,
        ingredients = { resourceForgedSteel = 30, resourceForgedIron = 85, resourceWood = 70, resourceLeather = 30, resourceElectricParts = 14, resourceMechanicalParts = 20, resourceSpring = 8 },
    },
    {
        item = 'd8railWagonCaboose',
        count = 1,
        craft_area = 'workbench',
        craft_time = 105,
        ingredients = { resourceForgedSteel = 36, resourceForgedIron = 95, resourceWood = 80, resourceLeather = 24, resourceElectricParts = 18, resourceMechanicalParts = 22, resourceSpring = 8 },
    },
    {
        item = 'd8railWagonGun',
        count = 1,
        craft_area = 'workbench',
        craft_time = 135,
        ingredients = { resourceForgedSteel = 85, resourceForgedIron = 110, resourceMechanicalParts = 40, resourceElectricParts = 16, resourceSpring = 16, resourceOil = 8 },
    },
    {
        item = 'd8railWagonCannon',
        count = 1,
        craft_area = 'workbench',
        craft_time = 165,
        ingredients = { resourceForgedSteel = 125, resourceForgedIron = 130, resourceMechanicalParts = 52, resourceElectricParts = 18, resourceSpring = 22, resourceOil = 12 },
    },
    {
        item = 'd8railLocoDraisine',
        count = 1,
        craft_area = 'workbench',
        craft_time = 110,
        ingredients = { resourceForgedSteel = 35, resourceForgedIron = 65, resourceWood = 30, resourceMechanicalParts = 28, resourceElectricParts = 18, resourceSpring = 8, resourceOil = 6 },
    },
    {
        item = 'd8railLocoFreight',
        count = 1,
        craft_area = 'workbench',
        craft_time = 180,
        ingredients = { resourceForgedSteel = 120, resourceForgedIron = 140, resourceMechanicalParts = 55, resourceElectricParts = 35, resourceSpring = 20, resourceOil = 12, d8railKitEngine = 1, d8railKitRunningGear = 1 },
    },
    {
        item = 'd8railKitEngine',
        count = 1,
        craft_area = 'workbench',
        craft_time = 90,
        ingredients = { resourceForgedSteel = 25, resourceMechanicalParts = 24, resourceElectricParts = 16, resourceOil = 6, resourceDuctTape = 6 },
    },
    {
        item = 'd8railPlough',
        count = 1,
        craft_area = 'workbench',
        craft_time = 60,
        ingredients = { resourceForgedSteel = 20, resourceForgedIron = 30, resourceMechanicalParts = 6 },
    },
    {
        item = 'd8railKitRunningGear',
        count = 1,
        craft_area = 'workbench',
        craft_time = 90,
        ingredients = { resourceForgedSteel = 35, resourceMechanicalParts = 18, resourceSpring = 12, resourceOil = 4 },
    },
}

function RailsInitEconomy()
    if Config.EnableRecipes then
        local okCount, all = 0, 0
        for _, r in ipairs(RECIPES) do
            -- nobody makes a plough for nothing (who has one keeps it: the item stays)
            if r.item ~= D8Rails.Items.Plough or RailsPloughOfUse() then
                all = all + 1
                local ok, err = RegisterRecipe(r.item, {
                    count = r.count,
                    craft_area = r.craft_area,
                    craft_time = r.craft_time,
                    ingredients = r.ingredients,
                })
                if ok then
                    okCount = okCount + 1
                else
                    RailsLog(('Recipe skipped for %s: %s'):format(r.item, tostring(err)))
                end
            end
        end
        RailsLog(('Registered %d/%d crafting recipes.'):format(okCount, all))
    end

    if Config.EnableLoot and type(Config.RepairKitLootGroups) == 'table' then
        local added = 0
        for _, entry in ipairs(Config.RepairKitLootGroups) do
            -- A config.lua from before 0.1.27: garages were called groupGarageStorage there (the game has no such group), and
            -- groupGarage gives everything in it, so without force_prob every box would hold every part.
            local group, force = entry.group, entry.force_prob
            if group == 'groupGarageStorage' then group = 'groupGarage' end
            if group == 'groupGarage' and force == nil then force = true end
            local ok, err = EditLootGroup(group, {
                items = {
                    { item = D8Rails.Items.KitEngine, count = '1', prob = entry.prob or 0.06, force_prob = force },
                    { item = D8Rails.Items.KitRunningGear, count = '1', prob = entry.prob or 0.06, force_prob = force },
                },
            })
            if ok then
                added = added + 1
            else
                RailsLog(('Loot group %s skipped: %s'):format(tostring(entry.group), tostring(err)))
            end
        end
        RailsLog(('Added locomotive repair kits to %d loot groups.'):format(added))
    end

    if Config.EnableTraders and type(Config.RepairKitTraderGroups) == 'table' then
        local added = 0
        for _, entry in ipairs(Config.RepairKitTraderGroups) do
            local ok, err = EditTraderItemGroup(entry.group, {
                items = {
                    { item = D8Rails.Items.KitEngine, count = '1', prob = entry.prob or 0.25 },
                    { item = D8Rails.Items.KitRunningGear, count = '1', prob = entry.prob or 0.25 },
                },
            })
            if ok then
                added = added + 1
            else
                RailsLog(('Trader group %s skipped: %s'):format(tostring(entry.group), tostring(err)))
            end
        end
        RailsLog(('Added locomotive repair kits to %d trader item groups.'):format(added))
    end
end
