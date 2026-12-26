-- Content API definitions for d8-rails.
-- Runs once at server start to register all track items, rolling stock items, repair kits,
-- icons and placeable rail infrastructure blocks into the game's config and icon atlas.
-- Recipes, loot and trader entries are registered at runtime via the direct layer (server/economy.lua)
-- so server owners and frameworks can toggle them live via config.lua.

-- =============================================================================
-- Track piece items (15 pieces matching data/pieces.json)
-- =============================================================================
local TRACK_ITEMS = {
    {
        id = 'd8railTrackStraight2m',
        name = 'Straight Rail Track (2m)',
        desc = 'A 2-metre straight metre-gauge railway track section. Hold it in the toolbelt, aim at level solid ground and left-click to place; R rotates, right-click takes a piece back up.',
        icon = 'icons/Track_Straight_2m.png',
        stack = 50,
        value = 45,
    },
    {
        id = 'd8railTrackStraight1m',
        name = 'Straight Rail Track (1m)',
        desc = 'A 1-metre straight metre-gauge railway track section for fine alignment.',
        icon = 'icons/Track_Straight_1m.png',
        stack = 50,
        value = 25,
    },
    {
        id = 'd8railTrackDiagonalLong',
        name = 'Diagonal Rail Track (Long)',
        desc = 'A long diagonal rail section spanning 3x3 blocks at a 45-degree heading.',
        icon = 'icons/Track_Diagonal_Long.png',
        stack = 50,
        value = 90,
    },
    {
        id = 'd8railTrackDiagonalShort',
        name = 'Diagonal Rail Track (Short)',
        desc = 'A short diagonal rail section spanning 1x1 block at a 45-degree heading.',
        icon = 'icons/Track_Diagonal_Short.png',
        stack = 50,
        value = 35,
    },
    {
        id = 'd8railTrackCurve90R6',
        name = '90-Degree Curve Track (R6)',
        desc = 'A 90-degree metre-gauge railway curve with a 6-metre radius.',
        icon = 'icons/Track_Curve90_R6.png',
        stack = 25,
        value = 140,
    },
    {
        id = 'd8railTrackCurve45R6R',
        name = '45-Degree Curve Track Right (R6)',
        desc = 'A 45-degree right-turning curve with a 6-metre radius.',
        icon = 'icons/Track_Curve45_R6_R.png',
        stack = 25,
        value = 80,
    },
    {
        id = 'd8railTrackCurve45R6L',
        name = '45-Degree Curve Track Left (R6)',
        desc = 'A 45-degree left-turning curve with a 6-metre radius.',
        icon = 'icons/Track_Curve45_R6_L.png',
        stack = 25,
        value = 80,
    },
    {
        id = 'd8railTrackCrossing',
        name = 'Diamond Track Crossing',
        desc = 'A 90-degree diamond crossing allowing two railway lines to intersect.',
        icon = 'icons/Track_Crossing.png',
        stack = 20,
        value = 120,
    },
    {
        id = 'd8railTrackRamp1Block',
        name = 'Track Ramp (1-Block Rise)',
        desc = 'A 6-metre concrete-embankment ramp rising one full block in elevation.',
        icon = 'icons/Track_Ramp_1Block.png',
        stack = 20,
        value = 150,
    },
    {
        id = 'd8railSwitch90R',
        name = '90-Degree Rail Switch Right',
        desc = 'A railway turnout branching 90 degrees to the right. Interact with the switch stand to throw the blades.',
        icon = 'icons/Switch90_R.png',
        stack = 10,
        value = 220,
    },
    {
        id = 'd8railSwitch90L',
        name = '90-Degree Rail Switch Left',
        desc = 'A railway turnout branching 90 degrees to the left. Interact with the switch stand to throw the blades.',
        icon = 'icons/Switch90_L.png',
        stack = 10,
        value = 220,
    },
    {
        id = 'd8railSwitch45R',
        name = '45-Degree Rail Switch Right',
        desc = 'A railway turnout branching 45 degrees to the right.',
        icon = 'icons/Switch45_R.png',
        stack = 10,
        value = 190,
    },
    {
        id = 'd8railSwitch45L',
        name = '45-Degree Rail Switch Left',
        desc = 'A railway turnout branching 45 degrees to the left.',
        icon = 'icons/Switch45_L.png',
        stack = 10,
        value = 190,
    },
    {
        id = 'd8railSwitch453Way',
        name = '45-Degree 3-Way Rail Switch',
        desc = 'A three-way turnout routing straight, 45 degrees left, or 45 degrees right.',
        icon = 'icons/Switch45_3Way.png',
        stack = 10,
        value = 280,
    },
    {
        id = 'd8railTrackBufferStop',
        name = 'Rail Buffer Stop',
        desc = 'A heavy timber and steel end-of-line buffer stop.',
        icon = 'icons/Track_BufferStop.png',
        stack = 20,
        value = 85,
    },
}

for _, t in ipairs(TRACK_ITEMS) do
    Item(t.id, {
        extends = 'resourceForgedIron',
        name = t.name,
        description = t.desc,
        icon = t.icon,
        tags = 'd8rail,d8railTrack',
        properties = {
            Stacknumber = t.stack,
            EconomicValue = t.value,
            SellableToTrader = true,
        },
    })
end

-- =============================================================================
-- Station plan, crossing barrier, mine cart, locomotive & repair kits
-- =============================================================================
Item('d8railStationPlan', {
    extends = 'resourceForgedIron',
    name = 'Station Plan',
    description = 'The drawing of a railway station with a loading platform. Hold it in the toolbelt, aim at straight track (or flat ground) and left-click: it shows what it costs before anything is built. R puts it on the other side, middle-click takes the next kind. The plan is not used up.',
    icon = 'icons/Station_Plan.png',
    tags = 'd8rail,d8railStation',
    properties = {
        Stacknumber = 1,
        EconomicValue = 60,
        SellableToTrader = true,
    },
})

Item('d8railCrossingBarrier', {
    extends = 'resourceForgedIron',
    name = 'Rail Crossing Barrier',
    description = 'A mechanical railway crossing gate with warning lamps. Hold it in the toolbelt and left-click beside a track to place; operate it from inside a locomotive within 25 m.',
    icon = 'icons/Crossing_Barrier.png',
    tags = 'd8rail,d8railBarrier',
    properties = {
        Stacknumber = 10,
        EconomicValue = 260,
        SellableToTrader = true,
    },
})

Item('d8railCartMine', {
    extends = 'resourceForgedIron',
    name = 'Mine Cart',
    description = 'A side-tipping metre-gauge mine cart with cargo storage. Hold it in the toolbelt, aim at a track and left-click to put it on the rails; right-click picks it up again. Push it against a locomotive to couple.',
    icon = 'icons/Cart_Mine.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 650,
        SellableToTrader = true,
    },
})

Item('d8railLocoShunter', {
    extends = 'resourceForgedIron',
    name = 'Diesel Shunter Locomotive',
    description = 'A metre-gauge diesel shunting locomotive. Hold it in the toolbelt, aim at a track with at least 8.2 m of rail and left-click to put it on; F enters the cab. Also restored by repairing a locomotive wreck with an Engine Kit and a Running-Gear Kit.',
    icon = 'icons/Loco_Shunter.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 4500,
        SellableToTrader = false,
    },
})

Item('d8railLocoFreight', {
    extends = 'resourceForgedIron',
    name = 'Heavy Freight Locomotive',
    description = 'A heavy-duty armored road diesel locomotive with a front zombie plow, high tractive effort, 1800-unit fuel tank and a co-driver seat. Aim at at least 9.2 m of track and left-click to place; F enters the cab.',
    icon = 'icons/Loco_Freight.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 8500,
        SellableToTrader = false,
    },
})

Item('d8railLocoDraisine', {
    extends = 'resourceForgedIron',
    name = 'Armored Motor Railbus',
    description = 'A fast, lightweight motorized wasteland railbus seating a driver and 3 passengers with a 12-slot rear cargo crate. Aim at at least 5.4 m of track and left-click to place; F drives or rides.',
    icon = 'icons/Loco_Draisine.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 2800,
        SellableToTrader = true,
    },
})

Item('d8railWagonFlat', {
    extends = 'resourceForgedIron',
    name = 'Flatbed Cargo Wagon',
    description = 'A heavy timber-deck flatbed rail wagon with steel side stakes and 36 slots of product storage. Aim at at least 7.2 m of track and left-click to place; couple behind any locomotive.',
    icon = 'icons/Wagon_Flat.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 1400,
        SellableToTrader = true,
    },
})

Item('d8railWagonBox', {
    extends = 'resourceForgedIron',
    name = 'Freight Boxcar',
    description = 'An enclosed corrugated-steel freight boxcar with animated sliding doors and 48 slots of bulk product storage. Aim at at least 8.2 m of track and left-click to place.',
    icon = 'icons/Wagon_Box.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 2200,
        SellableToTrader = true,
    },
})

Item('d8railWagonTank', {
    extends = 'resourceForgedIron',
    name = 'Fuel Tanker Wagon',
    description = 'A riveted industrial tank wagon with 32 storage slots. Gasoline cans stored inside a coupled tanker can refuel the train directly via /railrefuel.',
    icon = 'icons/Wagon_Tank.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 2400,
        SellableToTrader = true,
    },
})

Item('d8railWagonPassenger', {
    extends = 'resourceForgedIron',
    name = 'Armored Passenger Coach',
    description = 'A survivor commuter coach with 6 panoramic window seats, open boarding vestibules, interior cabin lights and a 12-slot luggage chest. Supports 1st- and 3rd-person camera views (V) and seat switching (R).',
    icon = 'icons/Wagon_Passenger.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 2600,
        SellableToTrader = true,
    },
})

Item('d8railWagonGun', {
    extends = 'resourceForgedSteel',
    name = 'Armored Gun Wagon',
    description = 'A fortified armored rail car mounting a 360-degree twin-barrel heavy machine gun turret and a 24-slot ammo locker. Press F to man the turret, hold left-click to fire 7.62mm or 9mm rounds from the locker, V toggles 1st/3rd person view.',
    icon = 'icons/Wagon_Gun.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 5200,
        SellableToTrader = false,
    },
})

Item('d8railWagonCaboose', {
    extends = 'resourceForgedIron',
    name = 'Armored Observation Caboose',
    description = 'An iconic survivor tail caboose with an elevated 360-degree observation cupola, 4 seats (2 cupola lookout seats + 2 cabin benches), wood stove, cabin/cupola/red tail lights and a 28-slot outpost supply chest. Press F to ride, R to switch seats, V for 1st/3rd person view.',
    icon = 'icons/Wagon_Caboose.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 3200,
        SellableToTrader = true,
    },
})

Item('d8railWagonCannon', {
    extends = 'resourceForgedSteel',
    name = 'Heavy Rail Cannon Wagon',
    description = 'A heavy armored artillery flatcar mounting a 360-degree high-explosive rail cannon with hydraulic recoil and a 20-slot ammo bunker. Press F to man the cannon, left-click to fire HE rockets or heavy rounds with area blast damage, V toggles 1st/3rd person view.',
    icon = 'icons/Wagon_Cannon.png',
    tags = 'd8rail,d8railRolling',
    properties = {
        Stacknumber = 1,
        EconomicValue = 7400,
        SellableToTrader = false,
    },
})

Item('d8railKitEngine', {
    extends = 'resourceMechanicalParts',
    name = 'Locomotive Engine Repair Kit',
    description = 'A heavy crate containing a diesel cylinder head, pistons, injection pump and drive gear. Combine with a Running-Gear Repair Kit to restore a locomotive wreck.',
    icon = 'icons/Prop_Kit_Engine.png',
    tags = 'd8rail,d8railKit',
    properties = {
        Stacknumber = 5,
        EconomicValue = 1800,
        SellableToTrader = true,
    },
})

Item('d8railKitRunningGear', {
    extends = 'resourceMechanicalParts',
    name = 'Locomotive Running-Gear Repair Kit',
    description = 'A pallet holding a steel wheel set, leaf springs and brake blocks. Combine with an Engine Repair Kit to restore a locomotive wreck.',
    icon = 'icons/Prop_Kit_RunningGear.png',
    tags = 'd8rail,d8railKit',
    properties = {
        Stacknumber = 5,
        EconomicValue = 1600,
        SellableToTrader = true,
    },
})

Item('d8railPlough', {
    extends = 'resourceForgedSteel',
    name = 'Locomotive Plough',
    description = 'Two worn steel blades for the front of a locomotive. It pushes harder through what lies on the track, and the locomotive suffers far less from it. Hold it and press Use at a locomotive to fit it; /railplough takes it off again.',
    icon = 'icons/Plough.png',
    tags = 'd8rail',
    properties = {
        Stacknumber = 1,
        EconomicValue = 1400,
        SellableToTrader = true,
    },
})

-- =============================================================================
-- Placeable rail infrastructure blocks (activatable via blockActivated)
-- =============================================================================
Block('d8railStationPost', {
    extends = 'playerSignWood1x3',
    name = 'Railway Station Post',
    description = 'Place beside a track and activate it to register or rename a railway station stop.',
    icon = 'icons/Track_Straight_2m.png',
    tags = 'd8rail,d8railBlock',
    properties = {
        MaxDamage = 1500,
        Stacknumber = 10,
        EconomicValue = 120,
        CanPickup = true,
    },
})

Block('d8railSwitchControlBox', {
    extends = 'switch',
    name = 'Railway Switch Control Box',
    description = 'Place near a railway switch and activate it to remotely throw the nearest switch.',
    icon = 'icons/Switch45_R.png',
    tags = 'd8rail,d8railBlock',
    properties = {
        MaxDamage = 1500,
        Stacknumber = 10,
        EconomicValue = 180,
        CanPickup = true,
    },
})

-- Register wreck icons in the atlas for UI/admin previews.
Icon('d8railWreckRusted', 'icons/Wreck_Loco_Rusted.png')
Icon('d8railWreckNoAxle', 'icons/Wreck_Loco_NoAxle.png')
Icon('d8railWreckDerailed', 'icons/Wreck_Loco_Derailed.png')
