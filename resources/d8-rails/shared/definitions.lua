-- Shared catalog for d8-rails: maps prefabs in data/pieces.json to item names, icons, display labels,
-- footprint samples for ground checks, and rolling-stock dimensions.
D8Rails = D8Rails or {}

D8Rails.Bundles = {
    Track = 'data/d8rails_track.unity3d',
    Rolling = 'data/d8rails_rolling.unity3d',
    Wrecks = 'data/d8rails_wrecks.unity3d',
}

-- Ordered list of buildable track pieces (matches data/pieces.json prefab names exactly).
D8Rails.TrackPieces = {
    {
        prefab = 'Track_Straight_2m',
        item = 'd8railTrackStraight2m',
        label = 'Straight Track (2m)',
        kind = 'straight',
        icon = 'icons/Track_Straight_2m.png',
        length = 2.0,
        footprint = { { 0, 0 }, { 0, 1 }, { 0, 2 } },
    },
    {
        prefab = 'Track_Straight_1m',
        item = 'd8railTrackStraight1m',
        label = 'Straight Track (1m)',
        kind = 'straight',
        icon = 'icons/Track_Straight_1m.png',
        length = 1.0,
        footprint = { { 0, 0 }, { 0, 1 } },
    },
    {
        prefab = 'Track_Diagonal_Long',
        item = 'd8railTrackDiagonalLong',
        label = 'Diagonal Track (Long)',
        kind = 'diagonal',
        icon = 'icons/Track_Diagonal_Long.png',
        length = 4.24264,
        footprint = { { 0, 0 }, { 0, 1.4 }, { 0, 2.8 }, { 0, 4.2 } },
    },
    {
        prefab = 'Track_Diagonal_Short',
        item = 'd8railTrackDiagonalShort',
        label = 'Diagonal Track (Short)',
        kind = 'diagonal',
        icon = 'icons/Track_Diagonal_Short.png',
        length = 1.41421,
        footprint = { { 0, 0 }, { 0, 1.4 } },
    },
    {
        prefab = 'Track_Curve90_R6',
        item = 'd8railTrackCurve90R6',
        label = '90° Curve Track (R6)',
        kind = 'curve',
        icon = 'icons/Track_Curve90_R6.png',
        radius = 6.0,
        angle = 90.0,
        dir = 'R',
        footprint = { { 0, 0 }, { 0.45, 2.3 }, { 1.76, 4.24 }, { 3.7, 5.55 }, { 6.0, 6.0 } },
    },
    {
        prefab = 'Track_Curve45_R6_R',
        item = 'd8railTrackCurve45R6R',
        label = '45° Curve Track Right (R6)',
        kind = 'curve',
        icon = 'icons/Track_Curve45_R6_R.png',
        radius = 6.0,
        angle = 45.0,
        dir = 'R',
        footprint = { { 0, 0 }, { 0.45, 2.3 }, { 1.76, 4.24 } },
    },
    {
        prefab = 'Track_Curve45_R6_L',
        item = 'd8railTrackCurve45R6L',
        label = '45° Curve Track Left (R6)',
        kind = 'curve',
        icon = 'icons/Track_Curve45_R6_L.png',
        radius = 6.0,
        angle = 45.0,
        dir = 'L',
        footprint = { { 0, 0 }, { -0.45, 2.3 }, { -1.76, 4.24 } },
    },
    {
        prefab = 'Track_Crossing',
        item = 'd8railTrackCrossing',
        label = 'Diamond Track Crossing',
        kind = 'crossing',
        icon = 'icons/Track_Crossing.png',
        length = 2.0,
        angle = 90.0,
        footprint = { { 0, 0 }, { 0, 1 }, { 0, 2 }, { -1, 1 }, { 1, 1 } },
    },
    {
        prefab = 'Track_Ramp_1Block',
        item = 'd8railTrackRamp1Block',
        label = 'Track Ramp (1-Block Rise)',
        kind = 'ramp',
        icon = 'icons/Track_Ramp_1Block.png',
        length = 6.0,
        rise = 1.0,
        footprint = { { 0, 0 }, { 0, 2 }, { 0, 4 }, { 0, 6 } },
    },
    {
        prefab = 'Switch90_R',
        item = 'd8railSwitch90R',
        label = '90° Switch Right',
        kind = 'switch',
        icon = 'icons/Switch90_R.png',
        length = 6.0,
        radius = 6.0,
        angle = 90.0,
        dir = 'R',
        branches = 2,
        footprint = { { 0, 0 }, { 0, 3 }, { 0, 6 }, { 1.76, 4.24 }, { 6.0, 6.0 } },
    },
    {
        prefab = 'Switch90_L',
        item = 'd8railSwitch90L',
        label = '90° Switch Left',
        kind = 'switch',
        icon = 'icons/Switch90_L.png',
        length = 6.0,
        radius = 6.0,
        angle = 90.0,
        dir = 'L',
        branches = 2,
        footprint = { { 0, 0 }, { 0, 3 }, { 0, 6 }, { -1.76, 4.24 }, { -6.0, 6.0 } },
    },
    {
        prefab = 'Switch45_R',
        item = 'd8railSwitch45R',
        label = '45° Switch Right',
        kind = 'switch',
        icon = 'icons/Switch45_R.png',
        length = 5.0,
        radius = 6.0,
        angle = 45.0,
        dir = 'R',
        branches = 2,
        footprint = { { 0, 0 }, { 0, 2.5 }, { 0, 5.0 }, { 1.76, 4.24 } },
    },
    {
        prefab = 'Switch45_L',
        item = 'd8railSwitch45L',
        label = '45° Switch Left',
        kind = 'switch',
        icon = 'icons/Switch45_L.png',
        length = 5.0,
        radius = 6.0,
        angle = 45.0,
        dir = 'L',
        branches = 2,
        footprint = { { 0, 0 }, { 0, 2.5 }, { 0, 5.0 }, { -1.76, 4.24 } },
    },
    {
        prefab = 'Switch45_3Way',
        item = 'd8railSwitch453Way',
        label = '45° 3-Way Switch',
        kind = 'switch3',
        icon = 'icons/Switch45_3Way.png',
        length = 5.0,
        radius = 6.0,
        angle = 45.0,
        branches = 3,
        footprint = { { 0, 0 }, { 0, 2.5 }, { 0, 5.0 }, { -1.76, 4.24 }, { 1.76, 4.24 } },
    },
    {
        prefab = 'Track_BufferStop',
        item = 'd8railTrackBufferStop',
        label = 'Buffer Stop',
        kind = 'bufferstop',
        icon = 'icons/Track_BufferStop.png',
        length = 2.0,
        stopAt = 1.25,
        footprint = { { 0, 0 }, { 0, 1.5 } },
    },
}

-- Lookup tables for fast access by prefab name or item name.
D8Rails.TrackByPrefab = {}
D8Rails.TrackByItem = {}
for _, piece in ipairs(D8Rails.TrackPieces) do
    D8Rails.TrackByPrefab[piece.prefab] = piece
    D8Rails.TrackByItem[piece.item] = piece
end

-- Special non-track items and prefabs.
D8Rails.Items = {
    Barrier = 'd8railCrossingBarrier',
    MineCart = 'd8railCartMine',
    LocoShunter = 'd8railLocoShunter',
    KitEngine = 'd8railKitEngine',
    KitRunningGear = 'd8railKitRunningGear',
}

-- Rolling stock definitions (exact dimensions from data/pieces.json).
D8Rails.Cars = {
    shunter = {
        name = 'shunter',
        prefab = 'Loco_Shunter',
        bundle = D8Rails.Bundles.Rolling,
        label = 'Diesel Shunter Locomotive',
        icon = 'icons/Loco_Shunter.png',
        length = 8.2,
        bogie = 2.2,
        wheelRadius = 0.38,
        loco = true,
        lights = { 'Light_Head_F_Beam', 'Light_Head_R_Beam', 'Light_Cab_Beam' },
        lampMaterial = 'Lamp',
        seatChild = 'Seat_Driver',
        exitChildren = { 'Exit_L', 'Exit_R' },
    },
    minecart = {
        name = 'minecart',
        prefab = 'Cart_Mine',
        bundle = D8Rails.Bundles.Rolling,
        label = 'Mine Cart',
        icon = 'icons/Cart_Mine.png',
        length = 3.56,
        bogie = 0.85,
        wheelRadius = 0.30,
        loco = false,
        storageChild = 'Storage',
    },
}

-- Wreck prefabs in data/d8rails_wrecks.unity3d.
D8Rails.WreckPrefabs = {
    Wreck_Loco_Rusted = { prefab = 'Wreck_Loco_Rusted', label = 'Rusted Locomotive Wreck', railTopOffset = 0.20 },
    Wreck_Loco_NoAxle = { prefab = 'Wreck_Loco_NoAxle', label = 'Axleless Locomotive Wreck', railTopOffset = 0.20 },
    Wreck_Loco_Derailed = { prefab = 'Wreck_Loco_Derailed', label = 'Derailed Locomotive Wreck', railTopOffset = 0.0 },
}

D8Rails.BarrierPrefab = 'Crossing_Barrier'

-- Block names that are not ground for track: air, water, grass, plants and loose debris.
-- Used by the server ground check and by the client to aim through grass at the ground below.
D8Rails.NonSolidPatterns = {
    '^air$',
    'water',
    'tallgrass',
    'grass',
    'plant',
    'flower',
    'mushroom',
    'cactus',
    'bush',
    'shrub',
    'vine',
    'trash',
    'debris',
    'paper',
    'leaves',
    'snowberry',
    'goldenrod',
    'cotton',
    'chrysanthemum',
    'yucca',
    'aloe',
}

function D8Rails.IsNonSolidBlockName(name)
    if not name or name == '' then return true end
    local lower = string.lower(name)
    for _, pat in ipairs(D8Rails.NonSolidPatterns) do
        if string.find(lower, pat) then return true end
    end
    return false
end

-- Rotates a local (lx, lz) offset by yaw degrees (0 = +Z, clockwise from above) around (px, pz).
function D8Rails.RotateXZ(px, pz, lx, lz, yawDeg)
    local rad = math.rad(yawDeg or 0)
    local s = math.sin(rad)
    local c = math.cos(rad)
    local wx = px + lx * c + lz * s
    local wz = pz - lx * s + lz * c
    return wx, wz
end

-- The game's block grid: the middle of the block that holds (x, z). Track placed by players starts there,
-- so straight runs go down one row of blocks instead of along the seam between two rows.
function D8Rails.BlockCentre(x, z)
    return math.floor(x) + 0.5, math.floor(z) + 0.5
end

-- Snaps a yaw angle to the nearest 45-degree step in [0, 360).
function D8Rails.SnapYaw45(yawDeg)
    local snapped = math.floor(((yawDeg or 0) + 22.5) / 45.0) * 45
    snapped = snapped % 360
    if snapped < 0 then snapped = snapped + 360 end
    return snapped
end
