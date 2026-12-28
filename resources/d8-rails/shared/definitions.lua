-- Shared catalog for d8-rails: maps prefabs in data/pieces.json to item names, icons, display labels,
-- footprint samples for ground checks, and rolling-stock dimensions.
D8Rails = D8Rails or {}

D8Rails.Bundles = {
    Track = 'data/d8rails_track.unity3d',
    Rolling = 'data/d8rails_rolling.unity3d',
    RollingExtra = 'data/d8rails_rolling_extra.unity3d',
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
        -- stops short of the high end: the block there carries the next piece (or the track the ramp comes down from)
        footprint = { { 0, 0 }, { 0, 2 }, { 0, 4 }, { 0, 5.4 } },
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

-- Connectors of every track piece (from data/pieces.json; tests/snap_chain_test.lua checks they match), sorted by
-- name as Day8Core's RegisterTrackPiece sorts them. yaw: the way the track leaves the piece at that end.
D8Rails.Connectors = {
    Track_Straight_2m = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 2, yaw = 0 },
    },
    Track_Straight_1m = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 1, yaw = 0 },
    },
    Track_Diagonal_Long = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 4.24264, yaw = 0 },
    },
    Track_Diagonal_Short = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 1.41421, yaw = 0 },
    },
    Track_Curve90_R6 = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 6, y = 0.2, z = 6, yaw = 90 },
    },
    Track_Curve45_R6_R = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 1.75736, y = 0.2, z = 4.24264, yaw = 45 },
    },
    Track_Curve45_R6_L = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = -1.75736, y = 0.2, z = 4.24264, yaw = -45 },
    },
    Track_Crossing = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 2, yaw = 0 },
        { name = 'Conn_C', x = -1, y = 0.2, z = 1, yaw = -90 },
        { name = 'Conn_D', x = 1, y = 0.2, z = 1, yaw = 90 },
    },
    Track_Ramp_1Block = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 1.2, z = 6, yaw = 0 },
    },
    Switch90_R = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 6, yaw = 0 },
        { name = 'Conn_C', x = 6, y = 0.2, z = 6, yaw = 90 },
    },
    Switch90_L = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 6, yaw = 0 },
        { name = 'Conn_C', x = -6, y = 0.2, z = 6, yaw = -90 },
    },
    Switch45_R = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 5, yaw = 0 },
        { name = 'Conn_C', x = 1.75736, y = 0.2, z = 4.24264, yaw = 45 },
    },
    Switch45_L = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 5, yaw = 0 },
        { name = 'Conn_C', x = -1.75736, y = 0.2, z = 4.24264, yaw = -45 },
    },
    Switch45_3Way = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 5, yaw = 0 },
        { name = 'Conn_C', x = -1.75736, y = 0.2, z = 4.24264, yaw = -45 },
        { name = 'Conn_D', x = 1.75736, y = 0.2, z = 4.24264, yaw = 45 },
    },
    Track_BufferStop = {
        { name = 'Conn_A', x = 0, y = 0.2, z = 0, yaw = -180 },
        { name = 'Conn_B', x = 0, y = 0.2, z = 1.25, yaw = 0 },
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
    LocoFreight = 'd8railLocoFreight',
    LocoDraisine = 'd8railLocoDraisine',
    WagonFlat = 'd8railWagonFlat',
    WagonBox = 'd8railWagonBox',
    WagonTank = 'd8railWagonTank',
    WagonPassenger = 'd8railWagonPassenger',
    WagonGun = 'd8railWagonGun',
    WagonCaboose = 'd8railWagonCaboose',
    WagonCannon = 'd8railWagonCannon',
    KitEngine = 'd8railKitEngine',
    KitRunningGear = 'd8railKitRunningGear',
    StationPlan = 'd8railStationPlan',
    Plough = 'd8railPlough',
}

-- Ordered rolling stock type keys (used for registration, build lists and /railspawn help).
D8Rails.CarOrder = {
    'shunter',
    'freightloco',
    'railcar',
    'minecart',
    'flatbed',
    'boxcar',
    'tanker',
    'passenger',
    'caboose',
    'gunwagon',
    'cannonwagon',
}

-- Rolling stock definitions (dimensions match data/pieces.json).
D8Rails.Cars = {
    shunter = {
        name = 'shunter',
        prefab = 'Loco_Shunter',
        item = D8Rails.Items.LocoShunter,
        bundle = D8Rails.Bundles.Rolling,
        label = 'Diesel Shunter Locomotive',
        icon = 'icons/Loco_Shunter.png',
        length = 8.2,
        bogie = 2.2,
        wheelRadius = 0.38,
        loco = true,
        mass = 32000,
        traction = 90000,
        power = 250000,
        brake = 120000,
        maxSpeedKmh = 80,
        maxFuel = 1000,
        startFuel = 250,
        lights = { 'Light_Head_F_Beam', 'Light_Head_R_Beam', 'Light_Cab_Beam' },
        lampMaterial = 'Lamp',
        seatChild = 'Seat_Driver',
        exitChildren = { 'Exit_L', 'Exit_R' },
        cabView = {
            eye = { x = 0.24, y = 0.05, z = 0.26, pitch = 2 },
            camera = { distance = 10, height = 1.6, pitch = 16, child = 'Cam_3P' },
        },
    },
    freightloco = {
        name = 'freightloco',
        prefab = 'Loco_Freight',
        item = D8Rails.Items.LocoFreight,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Heavy Freight Locomotive',
        icon = 'icons/Loco_Freight.png',
        length = 9.2,
        bogie = 2.6,
        wheelRadius = 0.40,
        loco = true,
        mass = 52000,
        traction = 165000,
        power = 480000,
        brake = 190000,
        maxSpeedKmh = 80,
        maxFuel = 1800,
        startFuel = 450,
        lights = { 'Light_Head_F_Beam', 'Light_Head_R_Beam', 'Light_Cab_Beam' },
        lampMaterial = 'Lamp',
        seatChild = 'Seat_Driver',
        passengerSeats = { 'Seat_Pass1' },
        exitChildren = { 'Exit_L', 'Exit_R' },
        cabView = {
            eye = { x = 0.0, y = 0.04, z = 0.22, pitch = 2 },
            camera = { distance = 12, height = 1.8, pitch = 16, child = 'Cam_3P' },
        },
    },
    railcar = {
        name = 'railcar',
        prefab = 'Loco_Draisine',
        item = D8Rails.Items.LocoDraisine,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Armored Motor Railbus',
        icon = 'icons/Loco_Draisine.png',
        length = 5.4,
        bogie = 1.45,
        wheelRadius = 0.32,
        loco = true,
        mass = 8500,
        traction = 38000,
        power = 140000,
        brake = 55000,
        maxSpeedKmh = 80,
        maxFuel = 500,
        startFuel = 150,
        storageChild = 'Storage',
        storageSlots = 12,
        lights = { 'Light_Head_F_Beam', 'Light_Head_R_Beam', 'Light_Cab_Beam' },
        lampMaterial = 'Lamp',
        seatChild = 'Seat_Driver',
        passengerSeats = { 'Seat_Pass1', 'Seat_Pass2', 'Seat_Pass3' },
        exitChildren = { 'Exit_L', 'Exit_R' },
        cabView = {
            eye = { x = 0.0, y = 0.05, z = 0.18, pitch = 1 },
            camera = { distance = 8.5, height = 1.5, pitch = 14, child = 'Cam_3P' },
        },
    },
    minecart = {
        name = 'minecart',
        prefab = 'Cart_Mine',
        item = D8Rails.Items.MineCart,
        bundle = D8Rails.Bundles.Rolling,
        label = 'Mine Cart',
        icon = 'icons/Cart_Mine.png',
        length = 3.56,
        bogie = 0.85,
        wheelRadius = 0.30,
        loco = false,
        mass = 3000,
        brake = 15000,
        maxSpeedKmh = 80,
        storageChild = 'Storage',
        storageSlots = 16,
        tippable = true,
    },
    flatbed = {
        name = 'flatbed',
        prefab = 'Wagon_Flat',
        item = D8Rails.Items.WagonFlat,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Flatbed Cargo Wagon',
        icon = 'icons/Wagon_Flat.png',
        length = 7.2,
        bogie = 2.05,
        wheelRadius = 0.34,
        loco = false,
        mass = 6500,
        brake = 28000,
        maxSpeedKmh = 80,
        storageChild = 'Storage',
        storageSlots = 36,
    },
    boxcar = {
        name = 'boxcar',
        prefab = 'Wagon_Box',
        item = D8Rails.Items.WagonBox,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Freight Boxcar',
        icon = 'icons/Wagon_Box.png',
        length = 8.2,
        bogie = 2.30,
        wheelRadius = 0.36,
        loco = false,
        mass = 9500,
        brake = 36000,
        maxSpeedKmh = 80,
        storageChild = 'Storage',
        storageSlots = 48,
        slidingDoors = true,
    },
    tanker = {
        name = 'tanker',
        prefab = 'Wagon_Tank',
        item = D8Rails.Items.WagonTank,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Fuel Tanker Wagon',
        icon = 'icons/Wagon_Tank.png',
        length = 7.6,
        bogie = 2.15,
        wheelRadius = 0.36,
        loco = false,
        mass = 10500,
        brake = 38000,
        maxSpeedKmh = 80,
        storageChild = 'Storage',
        storageSlots = 32,
        refuelSource = true,
    },
    passenger = {
        name = 'passenger',
        prefab = 'Wagon_Passenger',
        item = D8Rails.Items.WagonPassenger,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Armored Passenger Coach',
        icon = 'icons/Wagon_Passenger.png',
        length = 8.8,
        bogie = 2.50,
        wheelRadius = 0.36,
        loco = false,
        mass = 11500,
        brake = 42000,
        maxSpeedKmh = 80,
        storageChild = 'Storage',
        storageSlots = 12,
        passengerSeats = { 'Seat_Pass1', 'Seat_Pass2', 'Seat_Pass3', 'Seat_Pass4', 'Seat_Pass5', 'Seat_Pass6' },
        exitChildren = { 'Exit_L', 'Exit_R' },
        lights = { 'Light_Cab_Beam', 'Light_Cab2_Beam' },
        lampMaterial = 'Lamp',
        cabView = {
            eye = { x = 0.0, y = 0.04, z = 0.14, pitch = 0 },
            camera = { distance = 11.5, height = 1.8, pitch = 15, child = 'Cam_3P' },
        },
    },
    gunwagon = {
        name = 'gunwagon',
        prefab = 'Wagon_Gun',
        item = D8Rails.Items.WagonGun,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Armored Gun Wagon',
        icon = 'icons/Wagon_Gun.png',
        length = 7.6,
        bogie = 2.15,
        wheelRadius = 0.36,
        loco = false,
        turret = true,
        turretMode = 'mg',
        mass = 12500,
        brake = 44000,
        maxSpeedKmh = 80,
        storageChild = 'Storage',
        storageSlots = 24,
        gunnerSeat = 'Seat_Gunner',
        exitChildren = { 'Exit_L', 'Exit_R' },
        cabView = {
            eye = { x = 0.0, y = 0.02, z = 0.04, pitch = 0 },
            camera = { distance = 5.5, height = 1.4, pitch = 12, child = 'Cam_3P' },
        },
    },
    caboose = {
        name = 'caboose',
        prefab = 'Wagon_Caboose',
        item = D8Rails.Items.WagonCaboose,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Armored Observation Caboose',
        icon = 'icons/Wagon_Caboose.png',
        length = 8.4,
        bogie = 2.35,
        wheelRadius = 0.36,
        loco = false,
        mass = 11800,
        brake = 42000,
        maxSpeedKmh = 80,
        storageChild = 'Storage',
        storageSlots = 28,
        passengerSeats = { 'Seat_Pass1', 'Seat_Pass2', 'Seat_Pass3', 'Seat_Pass4' },
        exitChildren = { 'Exit_L', 'Exit_R' },
        lights = { 'Light_Cab_Beam', 'Light_Cupola_Beam', 'Light_Tail_Beam' },
        lampMaterial = 'Lamp',
        cabView = {
            eye = { x = 0.0, y = 0.04, z = 0.14, pitch = 0 },
            camera = { distance = 11.5, height = 2.1, pitch = 15, child = 'Cam_3P' },
        },
    },
    cannonwagon = {
        name = 'cannonwagon',
        prefab = 'Wagon_Cannon',
        item = D8Rails.Items.WagonCannon,
        bundle = D8Rails.Bundles.RollingExtra,
        label = 'Heavy Rail Cannon Wagon',
        icon = 'icons/Wagon_Cannon.png',
        length = 7.8,
        bogie = 2.20,
        wheelRadius = 0.36,
        loco = false,
        turret = true,
        turretMode = 'cannon',
        mass = 14800,
        brake = 48000,
        maxSpeedKmh = 80,
        storageChild = 'Storage',
        storageSlots = 20,
        gunnerSeat = 'Seat_Gunner',
        exitChildren = { 'Exit_L', 'Exit_R' },
        cabView = {
            eye = { x = 0.0, y = 0.02, z = 0.06, pitch = 0 },
            camera = { distance = 6.2, height = 1.6, pitch = 12, child = 'Cam_3P' },
        },
    },
}

function D8Rails.CarDef(carType)
    return carType and D8Rails.Cars[carType] or nil
end

function D8Rails.CarLabel(carType)
    local d = D8Rails.CarDef(carType)
    return (d and d.label) or tostring(carType or 'Rail Car')
end

function D8Rails.HasStorage(carType)
    local d = D8Rails.CarDef(carType)
    return d ~= nil and d.storageChild ~= nil
end

function D8Rails.StorageSlots(carType)
    local d = D8Rails.CarDef(carType)
    if not d or not d.storageChild then return 0 end
    if carType == 'minecart' and type(Config) == 'table' and Config.MineCart and tonumber(Config.MineCart.MaxSlots) then
        return tonumber(Config.MineCart.MaxSlots)
    end
    local wcfg = type(Config) == 'table' and type(Config.Wagons) == 'table' and Config.Wagons[carType]
    if type(wcfg) == 'table' and tonumber(wcfg.MaxSlots) then
        return tonumber(wcfg.MaxSlots)
    end
    return d.storageSlots or 16
end

function D8Rails.IsTippable(carType)
    local d = D8Rails.CarDef(carType)
    return d ~= nil and d.tippable == true
end

function D8Rails.PassengerSeats(carType)
    local d = D8Rails.CarDef(carType)
    return (d and type(d.passengerSeats) == 'table' and #d.passengerSeats > 0) and d.passengerSeats or nil
end

function D8Rails.IsTurretCar(carType)
    local d = D8Rails.CarDef(carType)
    return d ~= nil and d.turret == true
end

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

local failed, failures = {}, 0
--- Calls f(...) and gives back its first two answers. An error in it ends nothing: the answer is nil then, and the console
--- tells each error once. For what goes round for ever: a thread that stops on an error is gone until the next restart.
function D8Rails.Try(what, f, ...)
    local ok, a, b = pcall(f, ...)
    if ok then return a, b end
    local text = what .. ': ' .. tostring(a)
    if not failed[text] and failures < 50 then
        failed[text], failures = true, failures + 1
        print(text)
    end
    return nil
end

-- How a train is doing at this moment: km/h (negative: it rolls back), throttle, brake, cruise control in km/h (0: off),
-- reverse, handbrake, derailed, how many cars; nil when it is not there (or this Day8Core cannot tell). For whatever
-- looks more than once a second: GetTrain makes a table of everything, ten times the work.
function D8Rails.Motion(trainId)
    if GetTrainMotion then return GetTrainMotion(trainId) end
    local t = GetTrain and GetTrain(trainId)
    if not t then return nil end
    return t.speedKmh or 0, t.throttle or 0, t.brake or 0, tonumber(t.cruiseKmh or 0) or 0, t.reverse == true,
        t.handbrake == true, t.derailed == true, t.cars and #t.cars or 1
end

-- A number that stays the same as long as no car in this game came, went or got another number; on a Day8Core that
-- cannot tell, another one every time. (Client scripts.)
local asked = 0
function D8Rails.CarsVersion()
    if GetRailCarsVersion then return GetRailCarsVersion() end
    asked = asked + 1
    return asked
end

-- How hard the engine of a train works, 0..1. Cruise control drives without the throttle: the engine still works for it.
function D8Rails.EnginePower(throttle, cruiseKmh, kmh)
    if cruiseKmh > 0 then
        if kmh < 0 then kmh = -kmh end
        local power = kmh < cruiseKmh - 2 and 0.8 or 0.3
        if power > throttle then throttle = power end
    end
    return throttle > 1 and 1 or throttle > 0 and throttle or 0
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

-- Rail top: track connectors sit this far above the piece origin (pieces.json, Day8Core RailTop).
D8Rails.RailTop = 0.2

-- Where a new piece goes when it continues a free track end, exactly as Day8Core's AttachTrack puts it:
-- its Conn_A (local 0, RailTop, 0, facing backwards) lands on the joint. `e` is a free end as the server sends it:
-- { x, y = joint height - RailTop, z, yaw = GetFreeTrackEnds yaw }. That yaw points back INTO the existing piece,
-- so the new piece heads the other way: yaw + 180.
function D8Rails.AttachPose(e)
    local yaw = ((e.yaw or 0) + 180) % 360
    if yaw < 0 then yaw = yaw + 360 end
    return e.x, e.y, e.z, yaw
end

-- Which free end the player means. With a ground point under the crosshair: the end nearest to it within
-- snapRadius (height within 1.5 m). Without one (sky, or the crosshair on the track model itself): the end closest
-- to the line of sight within 20 degrees and reach. Returns the end or nil.
function D8Rails.PickSnapEnd(ends, aim, me, heading, snapRadius, reach)
    if type(ends) ~= 'table' or #ends == 0 then return nil end
    snapRadius = snapRadius or 2.5
    reach = reach or 13.0
    local best, bestScore = nil, nil
    if aim then
        for _, e in ipairs(ends) do
            local dx, dz, dy = e.x - aim.x, e.z - aim.z, math.abs(e.y - aim.y)
            local d = math.sqrt(dx * dx + dz * dz)
            if d <= snapRadius and dy <= 1.5 and (not bestScore or d < bestScore) then best, bestScore = e, d end
        end
        if best then return best end
    end
    if not me then return nil end
    local hx, hz = math.sin(math.rad(heading or 0)), math.cos(math.rad(heading or 0))
    for _, e in ipairs(ends) do
        local dx, dz = e.x - me.x, e.z - me.z
        local d = math.sqrt(dx * dx + dz * dz)
        if d <= reach and math.abs(e.y - me.y) <= 3.0 then
            local angle = 0
            if d > 0.75 then
                local c = math.max(-1, math.min(1, (dx * hx + dz * hz) / d))
                angle = math.deg(math.acos(c))
            end
            -- With a ground point beyond the end (looking past it along the line), a narrower cone still continues it.
            local limit, ok = 20, true
            if aim then
                local ax, az = aim.x - me.x, aim.z - me.z
                limit, ok = 10, d < math.sqrt(ax * ax + az * az)
            end
            if ok and angle <= limit then
                local score = angle + d * 0.5
                if not bestScore or score < bestScore then best, bestScore = e, score end
            end
        end
    end
    return best
end

-- Snaps a yaw angle to the nearest 45-degree step in [0, 360).
function D8Rails.SnapYaw45(yawDeg)
    local snapped = math.floor(((yawDeg or 0) + 22.5) / 45.0) * 45
    snapped = snapped % 360
    if snapped < 0 then snapped = snapped + 360 end
    return snapped
end

-- =============================================================================
-- Orientations at a snap point (R cycles them)
-- =============================================================================
local function rot(x, z, yawDeg)
    local r = math.rad(yawDeg)
    local c, sn = math.cos(r), math.sin(r)
    return x * c + z * sn, -x * sn + z * c
end

-- Every way a piece can continue a free end: one per connector of the piece that can sit on the joint, as Day8Core's
-- AttachTrack(prefab, pos, { connector = name }) places it. Attaching by the far connector reverses the piece: a right
-- curve then bends left, a ramp goes down, a switch is entered from its branch or main line. Poses that lay the
-- piece down the same way (a straight by either end) are listed once. `e` is a free end as the client gets it
-- ({ x, y = joint - RailTop, z, yaw = GetFreeTrackEnds yaw }). Returns { { connector, x, y, z, yaw }, ... }.
function D8Rails.AttachOptions(prefab, e)
    local conns = D8Rails.Connectors[prefab]
    if not conns then return {} end
    local jy = e.y + D8Rails.RailTop
    local meta = D8Rails.TrackByPrefab[prefab]
    -- straights, diagonals and crossings look the same from either end; a buffer stop, ramp or switch does not
    local symmetric = meta and (meta.kind == 'straight' or meta.kind == 'diagonal' or meta.kind == 'crossing')
    local out = {}
    for _, c in ipairs(conns) do
        local yaw = (e.yaw or 0) - c.yaw
        yaw = math.floor(yaw * 1000 + 0.5) / 1000
        local rx, rz = rot(c.x, c.z, yaw)
        local o = { connector = c.name, x = e.x - rx, y = jy - c.y, z = e.z - rz, yaw = yaw % 360 }
        -- the shape this pose lays down: where every connector ends up
        local key = {}
        for _, k in ipairs(conns) do
            local kx, kz = rot(k.x, k.z, o.yaw)
            key[#key + 1] = ('%.2f,%.2f,%.2f%s'):format(o.x + kx, o.y + k.y, o.z + kz, symmetric and '' or k.name)
        end
        table.sort(key)
        o.shape = table.concat(key, ';')
        local dup = false
        for _, prev in ipairs(out) do if prev.shape == o.shape then dup = true end end
        if not dup then out[#out + 1] = o end
    end
    return out
end

-- =============================================================================
-- Rolling stock placed from an item
-- =============================================================================
D8Rails.CarByItem = {}
D8Rails.ItemByCar = {}
for _, key in ipairs(D8Rails.CarOrder) do
    local def = D8Rails.Cars[key]
    if def and def.item then
        D8Rails.CarByItem[def.item] = key
        D8Rails.ItemByCar[key] = def.item
    end
end

-- Walks along the track from `start` heading `heading` (degrees) for `distance` metres. find(pos) returns the nearest
-- track point { position, heading } (FindTrack). Returns the points walked ({ d, x, y, z, h }) and the metres walked,
-- which is less than distance when the track ends.
function D8Rails.WalkTrack(find, start, heading, distance, step)
    step = step or 0.5
    local p = { x = start.x, y = start.y, z = start.z }
    local h = heading or 0
    local pts = { { d = 0, x = p.x, y = p.y, z = p.z, h = h } }
    local walked = 0
    for _ = 1, 400 do
        if walked >= distance - 1e-6 then break end
        local st = math.min(step, distance - walked)
        local gx, gz = p.x + math.sin(math.rad(h)) * st, p.z + math.cos(math.rad(h)) * st
        local t = find({ x = gx, y = p.y, z = gz })
        if not t or not t.position then break end
        local dx, dy, dz = t.position.x - p.x, t.position.y - p.y, t.position.z - p.z
        local moved = math.sqrt(dx * dx + dy * dy + dz * dz)
        if moved < st * 0.5 then break end -- the end of the line: the nearest point stays put
        local th = t.heading or h
        local diff = (th - h + 180) % 360 - 180
        if math.abs(diff) > 90 then th = (th + 180) % 360 end
        walked = walked + moved
        p = { x = t.position.x, y = t.position.y, z = t.position.z }
        h = th
        pts[#pts + 1] = { d = walked, x = p.x, y = p.y, z = p.z, h = h }
    end
    return pts, walked
end

local function pointAt(pts, d)
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        if b.d >= d then
            local t = (b.d - a.d) > 1e-6 and (d - a.d) / (b.d - a.d) or 0
            return { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t, z = a.z + (b.z - a.z) * t }
        end
    end
    local l = pts[#pts]
    return { x = l.x, y = l.y, z = l.z }
end

-- Where a car stands when its front is at pts[1] and the walk runs back along the train: the middle between its
-- two bogies (pivot: car centre at rail top), facing from the rear bogie to the front one.
function D8Rails.CarPose(pts, length, bogie)
    local f = pointAt(pts, length / 2 - bogie)
    local r = pointAt(pts, length / 2 + bogie)
    local atan2 = math.atan2 or math.atan
    local yaw = math.deg(atan2(f.x - r.x, f.z - r.z)) % 360
    return { x = (f.x + r.x) / 2, y = (f.y + r.y) / 2, z = (f.z + r.z) / 2, yaw = yaw }
end

-- =============================================================================
-- Look prompt text (the game's interaction prompt; {key} is the player's own use key)
-- =============================================================================
-- A key name as the prompt shows it: MOUSE_RIGHT -> RMB, f -> F.
function D8Rails.KeyLabel(key)
    local names = { MOUSE_LEFT = 'LMB', MOUSE_RIGHT = 'RMB', MOUSE_MIDDLE = 'MMB', SPACE = 'Space', RETURN = 'Enter', LMENU = 'Alt', LSHIFT = 'Shift' }
    local k = tostring(key or '?')
    return names[k:upper()] or k:upper()
end

--- What a worn engine makes of the driver's wish (Config.Damage): share is how much of its power the train has left, best
--- how much its best engine has, which is how fast it goes. The driver's own game works it out too, so the train does the
--- same there.
function D8Rails.WornControl(share, throttle, cruise, best)
    if share >= 1 then return throttle, cruise end
    if share <= 0 then return 0, false end
    local top = (Config.Locomotive and tonumber(Config.Locomotive.MaxSpeedKmh)) or 40
    best = best or share
    return throttle * share, cruise and best < 1 and math.min(cruise, top * best) or cruise
end

-- The prompt for a car from the server's look info. keys = { cab, couple, pickup } labels; canPickupHere: the
-- player's hand lets right-click pick up (empty, or a rail car item). Returns the text and what the use key does:
-- 'refuel', 'cab', 'storage' or nil.
-- tool: the player holds a repair tool.
function D8Rails.LookPrompt(info, keys, canPickupHere, tool)
    local parts, use = {}, nil
    keys = keys or {}
    local function add(s) parts[#parts + 1] = s end
    if info.derailed then
        -- where it lies it can be repaired too, with the tool in the hand
        local left = info.wreck and (info.loco and 'burnt out' or 'wrecked') or info.wear and info.wear .. '%' or nil
        if left and tool then return 'Derailed, ' .. left .. '  ·  [{key}] Repair' .. (info.wreck and ' (both repair kits)' or ''), 'repair' end
        return 'Derailed' .. (left and ', ' .. left or '') .. '  ·  [{key}] Put back on the track', 'rerail'
    end
    local label = D8Rails.CarLabel(info.kind)
    if info.canPlough then return label .. '  ·  [{key}] Fit the plough', 'plough' end
    -- what is in a wrecked wagon can still be taken out; with the tool in the hand it is repaired
    local cargo = info.storage and not info.loco and not info.storageReason and not tool
    if info.wreck and not cargo then return label .. (info.loco and ': burnt out' or ': wrecked') .. '  ·  [{key}] Repair (both repair kits)', 'repair' end
    if info.wear and tool then return label .. ': ' .. info.wear .. '%  ·  [{key}] Repair', 'repair' end
    if info.wear then add(info.wreck and 'wrecked' or info.wear .. '% whole') end
    if info.loco then
        if info.occupied then
            if (info.freeSeats or 0) > 0 then
                add('[' .. (keys.cab or 'F') .. '] Ride in ' .. label .. ' (' .. info.freeSeats .. '/' .. (info.totalSeats or info.freeSeats) .. ' free)')
                use = 'passenger'
            else
                add(label .. ': occupied')
            end
        elseif info.driveReason then
            if (info.freeSeats or 0) > 0 then
                add('[' .. (keys.cab or 'F') .. '] Ride as passenger (' .. info.freeSeats .. '/' .. (info.totalSeats or info.freeSeats) .. ' free)')
                use = 'passenger'
            else
                add(info.driveReason)
            end
        else
            local fuel, maxFuel = tonumber(info.fuel) or 0, tonumber(info.maxFuel) or 1000
            if fuel <= 0 then
                add('[' .. (keys.cab or 'F') .. '] Drive ' .. label .. ' (out of fuel)')
            else
                add('[' .. (keys.cab or 'F') .. '] Drive ' .. label)
            end
            if fuel < maxFuel * 0.95 then
                add('[{key}] Refuel (' .. math.floor(fuel / maxFuel * 100 + 0.5) .. '%)')
                use = 'refuel'
            elseif info.storage and not info.storageReason then
                add('[{key}] Open cargo')
                use = 'storage'
            else
                use = 'cab'
            end
        end
    else
        if info.turret then
            if info.turretOccupied then
                add(label .. ': turret manned')
            else
                add('[' .. (keys.cab or 'F') .. '] Man turret')
                use = 'turret'
            end
        elseif (info.totalSeats or 0) > 0 then
            if (info.freeSeats or 0) > 0 then
                add('[' .. (keys.cab or 'F') .. '] Sit in ' .. label .. ' (' .. info.freeSeats .. '/' .. info.totalSeats .. ' free)')
                use = 'passenger'
            else
                add(label .. ': all seats full')
            end
        end
        if info.storage then
            if info.storageReason then
                add(info.storageReason)
            else
                local what = info.turret and 'ammo locker' or ((info.totalSeats or 0) > 0 and 'luggage' or (label .. ' storage'))
                add('[{key}] Open ' .. what)
                use = 'storage'
            end
        end
    end
    if info.owner and not info.driveReason and not info.storageReason then add(info.mine and 'Yours' or ('Owner: ' .. tostring(info.owner))) end
    if info.canUncouple then add('[' .. (keys.couple or 'K') .. '] Uncouple') end
    if info.canCouple then add('[' .. (keys.couple or 'K') .. '] Couple') end
    if info.canPickup and canPickupHere then add('[' .. (keys.pickup or 'RMB') .. '] Pick up') end
    return table.concat(parts, '  ·  '), use
end
