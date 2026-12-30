-- d8-rails: default configuration.
-- Server owners: put what you want to change in config.lua, for example  Config.Locomotive.MaxSpeedKmh = 40
-- That file is yours: updates never touch it. Everything that is not in it is as it stands here.
-- Roleplay frameworks (such as orp-railways) can disable vanilla recipes, loot, traders or wrecks here while
-- reusing the track/car registrations, bundles and exports of d8-rails.

Config = {
    -- =========================================================================
    -- Feature toggles (disable individual vanilla gameplay layers if a framework replaces them)
    -- =========================================================================
    -- Register crafting recipes for tracks, switches, barriers, mine cart and repair kits via the direct layer.
    EnableRecipes = true,
    -- Add locomotive repair kits to vanilla loot groups via the direct layer.
    EnableLoot = true,
    -- Add locomotive repair kits to vanilla trader stock groups via the direct layer.
    EnableTraders = true,
    -- Spawn configurable locomotive wrecks in the world that players can repair into usable locomotives.
    EnableWrecks = true,
    -- Allow players to place and remove track pieces / barriers / mine carts using items.
    EnableBuilding = true,
    -- Persist placed tracks, switches, barriers, trains, fuel and cart storage across restarts (KVP).
    EnablePersistence = true,

    -- =========================================================================
    -- Track building & ground check
    -- =========================================================================
    -- Require solid, level ground underneath placed track pieces and clear space above them.
    RequireLevelGround = true,
    -- Pieces that continue the end of existing track may go over air: stack ramps, build bridges and viaducts.
    -- false: they need solid ground below as well.
    AllowRaisedTrack = true,
    -- Auto-complete (middle mouse at an open track end, or /railcomplete): the whole way to another open end is shown
    -- with what it costs, and laid when the player confirms. MaxLength in metres.
    AutoComplete = { Enabled = true, MaxLength = 60, RequireItems = true },
    -- Maximum distance (metres) from the player at which a track piece or barrier may be placed or removed.
    BuildRange = 14.0,
    -- Snap radius (metres) when attaching a new track piece to an existing free track end.
    SnapRadius = 2.5,
    -- Refund the track/barrier item to the player when they remove a placed piece.
    RefundOnRemove = true,

    -- =========================================================================
    -- Railway physics (passed to SetRailSettings)
    -- =========================================================================
    Physics = {
        -- Whether trains derail when taking curves faster than DerailAccel allows.
        Derail = true,
        -- Maximum lateral acceleration (m/s^2) before a train derails in a curve.
        -- In the 6 m curves: 6 = 21 km/h, 14 = 33 km/h, 25 = 44 km/h. A curve of 20 m or wider holds a train at 80 km/h.
        DerailAccel = 25.0,
        -- The bar in the cab says TOO FAST, with the speed to go down to, before a curve that does not hold the train and before
        -- the end of the track: so many seconds before the driver has to brake. 0: not.
        WarnSeconds = 2.5,
        -- A train that goes this fast (km/h) leaves the rails, on a straight as well. Its engine never gets it there: MaxSpeedKmh
        -- is what that can do. A slope does, when nobody brakes. 0: never, and then no train goes over MaxSpeedKmh.
        -- (Day8Core 0.7.256 or newer; before that it works as 0.)
        DerailKmh = 81,
        -- Maximum distance (metres) between couplers when coupling two trains.
        CoupleGap = 1.5,
        -- Rail cars that bump into each other at or below AutoCoupleKmh couple by themselves.
        AutoCouple = true,
        AutoCoupleKmh = 8,
        -- Speed (km/h) above which hitting a buffer stop, closed barrier or train counts as a crash.
        CrashSpeedKmh = 10.8,
        -- Base rolling resistance coefficient.
        RollingResistance = 0.002,
        -- Seconds a crossing barrier takes to open or close.
        BarrierSeconds = 3.0,
    },

    -- What happens to a train that comes off its rails (Physics.Derail): its cars slide on beside the track, zigzag, lean
    -- over, now and then fall on their side or off a bridge, and come to rest. Every player sees them go and lie in the same
    -- places, also who comes later. Put back on the track (use key or /rerail) it drives again.
    -- (Day8Core 0.7.257 or newer. Before that, and with Enabled = false, the train stands still at once where it derailed.)
    Derailment = {
        Enabled = true,
        -- How far (metres, at most 150) a car slides that comes off its rails at 80 km/h. At 40 km/h it is a quarter of that.
        SlideMetres = 50,
        -- What the railing of a bridge holds (kJ): a car that comes at it harder goes through it and falls. 0: it holds nothing.
        RailingKj = 45,
        -- Who sits in the train is thrown about: so much damage for every km/h over HurtFromKmh (0.8: 48 at 80 km/h), and the
        -- same once more for every blow their own car gets that is harder than that (a fall off a bridge). At most MaxHurt
        -- together, so somebody in good health lives. HurtPerKmh = 0: nobody gets hurt. Safe and held players never are.
        HurtPerKmh = 0.8,
        HurtFromKmh = 20,
        MaxHurt = 90,
        -- The sliding cars hit zombies, animals, players and vehicles in their way as a moving train does (Collision).
        Hits = true,
        -- What one hears and sees of it: grinding and blows (with Effects.Sounds), sparks at the wheels, dust, and splinters at
        -- a hard blow. Another effect of the game can be named here, such as Dust = 'p_treefall'; false: none.
        Sounds = true,
        Sparks = true,
        Dust = true,
        Splinters = true,
        -- How much the view shakes of who sits in it or stands near (1: as it is, 0: not at all).
        Shake = 1,
    },

    -- =========================================================================
    -- Locomotive & mine cart tuning
    -- =========================================================================
    Locomotive = {
        -- Top speed of the diesel shunter in km/h.
        MaxSpeedKmh = 80,
        -- Vehicle mass (kg), tractive effort (N), engine power (W) and braking force (N).
        Mass = 32000,
        Traction = 90000,
        Power = 250000,
        Brake = 120000,
        -- Default cruise control target speed (km/h) when toggled in the cab.
        DefaultCruiseKmh = 15,
        -- Maximum distance (metres) from the cab to enter the locomotive.
        EnterRange = 6.0,
        -- Fuel tank capacity (in units of ammoGasCan; 1000 = 1000 gas cans).
        MaxFuel = 1000,
        -- Starting fuel for newly spawned or repaired locomotives.
        StartFuel = 250,
        -- How many minutes a full tank (MaxFuel) lasts at normal speed: rolling along at top speed, or on cruise
        -- control. 90 gives the StartFuel of a new locomotive about 22 minutes. Pulling away at full throttle burns
        -- 1.6 times as much, idling a tenth. 0: use the two values below instead.
        TankMinutes = 90,
        -- Only with TankMinutes = 0: units per second while idling, and on top of that at full throttle.
        FuelIdlePerSec = 0.05,
        FuelThrottlePerSec = 0.85,
        -- Vanilla item used to refuel the locomotive.
        FuelItem = 'ammoGasCan',
        -- Amount of fuel added per refuel action (consumes up to this many FuelItem from inventory).
        RefuelBatch = 100,
    },

    MineCart = {
        -- Empty mass (kg), braking force (N) and top speed (km/h).
        Mass = 3000,
        Brake = 15000,
        MaxSpeedKmh = 80,
        -- Maximum number of distinct item stacks stored in one mine cart.
        MaxSlots = 16,
        -- Estimated weight (kg) added to SetTrainCargo per stored item unit.
        KgPerItem = 2.0,
        -- Maximum distance (metres) from a cargo car to open its storage.
        InteractRange = 4.5,
    },

    -- Optional per-car tuning overrides for the additional locomotives and wagons.
    Locomotives = {
        freightloco = { Mass = 52000, Traction = 165000, Power = 480000, Brake = 190000, MaxSpeedKmh = 80, MaxFuel = 1800, StartFuel = 450 },
        railcar = { Mass = 8500, Traction = 38000, Power = 140000, Brake = 55000, MaxSpeedKmh = 80, MaxFuel = 500, StartFuel = 150 },
    },

    Wagons = {
        flatbed = { Mass = 6500, Brake = 28000, MaxSpeedKmh = 80, MaxSlots = 36 },
        boxcar = { Mass = 9500, Brake = 36000, MaxSpeedKmh = 80, MaxSlots = 48 },
        tanker = { Mass = 10500, Brake = 38000, MaxSpeedKmh = 80, MaxSlots = 32 },
        passenger = { Mass = 11500, Brake = 42000, MaxSpeedKmh = 80, MaxSlots = 12 },
        caboose = { Mass = 11800, Brake = 42000, MaxSpeedKmh = 80, MaxSlots = 28 },
        gunwagon = { Mass = 12500, Brake = 44000, MaxSpeedKmh = 80, MaxSlots = 24 },
        cannonwagon = { Mass = 14800, Brake = 48000, MaxSpeedKmh = 80, MaxSlots = 20 },
        railcar = { MaxSlots = 12 },
    },

    -- Armored Gun Wagon turret combat tuning.
    GunWagon = {
        -- Milliseconds between shots (150 ms = ~400 RPM alternating twin barrels).
        FireRateMs = 150,
        -- Base damage per 7.62mm round (AP rounds +25%, HP +15%, 9mm -25%).
        Damage = 85,
        -- Probability (0..1) of dismembering a zombie on hit.
        CritDismemberChance = 0.28,
        -- Horizontal knockback velocity (m/s) applied to hit zombies/animals.
        Knockback = 7.5,
        -- Maximum firing range in metres.
        MaxRange = 100.0,
        -- Consume ammunition from the gun wagon's ammo locker (false = unlimited ammo).
        RequireAmmo = true,
        -- Vanilla ammo items accepted in the gun wagon locker (consumed in order).
        AmmoItems = { 'ammo762mmBulletBall', 'ammo762mmBulletAP', 'ammo762mmBulletHP', 'ammo9mmBulletBall' },
        -- Apply light chip damage to blocks hit by turret fire.
        DamageBlocks = true,
        BlockDamage = 25,
        -- Consecutive shots before barrels overheat, and cooldown duration in seconds.
        OverheatShots = 32,
        CooldownSeconds = 3.5,
    },

    -- Heavy Rail Cannon Wagon explosive artillery tuning.
    CannonWagon = {
        -- Milliseconds between cannon shells (includes hydraulic recoil + breech reload).
        FireRateMs = 2200,
        -- Direct hit damage + AoE splash damage at blast centre (linear falloff to BlastRadius).
        DirectDamage = 420,
        SplashDamage = 280,
        BlastRadius = 7.5,
        -- Radial ragdoll blast throw velocity (m/s) applied to entities in the blast.
        Knockback = 18.0,
        -- Maximum cannon aiming range in metres.
        MaxRange = 135.0,
        -- Consume shells from the cannon wagon's ammo bunker (false = unlimited shells).
        RequireAmmo = true,
        -- Vanilla ammo items accepted in the cannon bunker (consumed in order).
        AmmoItems = { 'ammoRocketHE', 'ammoRocketFrag', 'ammoShotgunSlug', 'ammo762mmBulletAP' },
        -- Apply explosive area damage to blocks around impact (respects protected areas).
        DamageBlocks = true,
        BlockRadius = 3.5,
        BlockDamage = 180,
    },

    -- =========================================================================
    -- Crossing barriers
    -- =========================================================================
    -- Maximum distance (metres) from the locomotive front to toggle a crossing barrier from inside the cab.
    BarrierRange = 25.0,
    -- Kept with a road crossing; since Crossings below the seconds count, not this distance (metres).
    RoadCrossingRadius = 30.0,
    -- Electricity: a barrier players placed and a switch work by themselves while a wired power block with power stands
    -- beside them (relay, Railway Switch Control Box, any block of a mod that is on the grid). Without it: by hand.
    Electric = {
        Reach = 4,                   -- metres from the barrier or switch to that block
        KeepSeconds = 2,             -- how long an answer is used again
        RemoteNeedsPower = true,     -- from the cab (more than 8 m away) and with a control box only with power
        SwitchesByThemselves = true, -- a switch with power sets itself for a train that comes out of a branch
    },
    -- Level crossings: barriers of kind 'road' work by themselves, at the speed the train really has.
    Crossings = {
        Enabled = true,      -- false: road barriers follow Day8Core's own rule (RoadCrossingRadius)
        Power = true,        -- false: no power. Arms up, lamps dark, no bell: look for yourself
        Warn = 20,           -- seconds before the train the lamps and the bell begin
        WarnMetres = 60,     -- and at least this many metres before it
        Arm = 5,             -- seconds after that the arms come down
        Closed = 8,          -- seconds before the train they are down at the latest (a train that leaves near by: at once)
        Open = 3,            -- seconds after the last wagon they go up
        Together = 14,       -- metres: barriers this near to each other are one crossing
        ArmLength = 4.3,     -- metres of arm that wait for who stands under it
        ArmFree = 1.0,       -- metres an arm stays away from a player
        VehicleFree = 2.6,   -- metres an arm stays away from the middle of a vehicle
        Rails = 3.5,         -- metres beside the middle of the track where a vehicle is let out
        Tick = 0.25,         -- seconds between two looks of the server
        Range = 200,         -- metres within which a game makes the lamps blink
        BlinkSeconds = 0.5, Glow = 1,
        Bell = true, BellRange = 70, BellVolume = 0.8,
    },

    -- =========================================================================
    -- Loot & trader groups (direct layer, skipped safely if a group does not exist)
    -- =========================================================================
    -- prob: how often, next to the other things in the group. A group that gives everything in it (count="all" in the
    -- game's loot.xml, as groupGarage) needs force_prob = true: then prob is the chance per box; without it the kits are
    -- in every box.
    RepairKitLootGroups = {
        { group = 'groupWorkingStiffs01', prob = 0.06 },
        { group = 'groupAutomotive', prob = 0.08 },
        { group = 'groupGarage', prob = 0.05, force_prob = true },
    },
    RepairKitTraderGroups = {
        { group = 'groupVehicles', prob = 0.35 },
        { group = 'generalResources', prob = 0.12 },
    },

    -- =========================================================================
    -- Locomotive wrecks
    -- =========================================================================
    -- Maximum distance (metres) to look for existing track when repairing a wreck into a locomotive.
    WreckTrackSearchRadius = 18.0,
    -- If no track exists near a repaired wreck, automatically lay a short starter siding under the wreck.
    WreckAutoPlaceStarterTrack = true,
    -- Number of 2 m straight pieces laid when WreckAutoPlaceStarterTrack is true (minimum 5 for an 8.2 m loco).
    WreckStarterTrackPieces = 6,
    -- Respawn a repaired wreck after this many minutes (0 = never respawn once repaired).
    WreckRespawnMinutes = 0,
    -- The first locomotive on a server where nobody placed wrecks: when a player has laid TrackMetres of connected track
    -- themselves, an old locomotive lies beside it. Once per player; repairing it takes both repair kits, and only they,
    -- their friends (/railshare) and staff can.
    -- Enabled: 'new'  = only when the server had no locomotive yet when d8-rails first started with this setting, the
    --                   list Wrecks below is empty and no roleplay resource hands out trains (DriveCheck);
    --          true   = always, false = never.
    -- Model: 'Wreck_Loco_Rusted', 'Wreck_Loco_NoAxle' or 'Wreck_Loco_Derailed'.
    FirstWreck = { Enabled = 'new', TrackMetres = 24, Model = 'Wreck_Loco_Rusted' },
    -- World wreck spawns: { id = unique string, model = 'Wreck_Loco_Rusted'|'Wreck_Loco_NoAxle'|'Wreck_Loco_Derailed', pos = { x, y, z }, yaw = degrees }.
    -- Coordinates depend on your world/map; add entries for your map or spawn via /railwreck.
    Wrecks = {
        -- Example (uncomment and adjust to match your map terrain):
        -- { id = 'wreck_yard_1', model = 'Wreck_Loco_Rusted', pos = { x = 0, y = 62, z = 0 }, yaw = 0 },
    },

    -- =========================================================================
    -- Who may drive: an export of a framework resource that answers (source, trainId) -> true, or false and the
    -- reason shown in the look prompt and when entering the cab. Not running or no such export: everyone may drive.
    -- =========================================================================
    DriveCheck = { resource = 'orp-railways', export = 'CanDriveTrain' },

    -- Whose it is: who may drive a player's locomotive and take up their locomotives and carts.
    -- 'owner': the owner, the friends they named with /railshare, and staff (admins and the ace d8-rails.staff).
    -- 'everyone': anybody. Trains without an owner (/railspawn free, /railfree) are always everybody's.
    -- AwayDays: the trains and carts of an owner who was not here for this many days become everybody's (0: never).
    -- One train in the way now: staff stand beside it and type /railtow; the owner gets the cars and the cargo back.
    Ownership = { Drive = 'owner', PickUp = 'owner', AwayDays = 0 },
    -- Whose cargo it is: who may open a player's mine cart, load and unload it, and tip it.
    -- 'everyone': anybody who stands beside it. 'owner': the owner, the friends they named with /railshare, and staff.
    -- 'party': those, and whoever is in the owner's party or an ally of theirs in the game's own player list
    --          (Day8Core 0.7.223 or newer; before that it works as 'owner').
    -- On a public server we recommend 'owner' or 'party'. A cart without an owner is always everybody's.
    Cargo = { Access = 'everyone' },
    -- An export of a framework resource that can let more people in: (source, car, 'drive' | 'pickup' | 'cargo') -> true or nil,
    -- and the owner's name to show. car = { id, type, owner, managed, meta }.
    OwnerCheck = { resource = 'orp-railways', export = 'CanUseRailCar' },

    -- =========================================================================
    -- Stations: a platform along the track with a storage that loads and unloads the carts standing at it
    -- =========================================================================
    Stations = {
        Enabled = true,
        -- Who may build one with the station plan in hand: 'everyone' or 'staff' (admins and the ace d8-rails.staff).
        Build = 'everyone',
        -- Who may open the storage and set the lever of a player's station: 'everyone', 'owner' or 'party', as Cargo.Access
        -- above; nil: the same as Cargo.Access. A cart keeps its own rule: nobody empties somebody else's cart with a station.
        Access = nil,
        -- true: the builder pays what the kind of station costs. What was paid comes back when it is taken away.
        Cost = true,
        -- For so many minutes /railstation undo takes the last station away again, with the track that was laid for it.
        UndoMinutes = 10,
        -- How far (metres) from the builder the middle of a station may be.
        Reach = 16,
        -- What a builder may be asked about at most: so many blocks of ground dug away, so many other blocks replaced, and so
        -- many blocks filled in under a floor where the ground is lower. More than that: choose a flatter place.
        MaxGround = 150, MaxReplace = 60, Foundation = 4,
        -- The lever: so many items a second go between the storage and the cart, and so many at most into one cart
        -- (0: as many as there are). By hand everything goes at once.
        ItemsPerSecond = 25, MaxPerCart = 1000,
        -- Stations on the map (every map that shows the server's marks, such as d8-map and d8-minimap) and on the compass.
        Map = { Show = true, Compass = false, Icon = 'ui_game_symbol_map_trader', Color = { r = 227, g = 86, b = 26 } },
        -- Kinds of stations of your own, and false for one you do not want: Kinds = { freight_stop = false, my_halt = { ... } }.
        -- The README shows how to make one.
        Kinds = {},
    },

    -- =========================================================================
    -- A railway in the world itself, for servers that make their own world: one long line over the land, through mountains
    -- and over rivers, with stations, and towns beside them. It is planned while the world is made and saved with it, so
    -- this does nothing in a world that is there already. Needs a Day8Core with world scripts. Track below is for a
    -- world that has such a railway: it is laid again at every start.
    -- =========================================================================
    World = {
        Enabled = false,
        -- Everything below may be left out. The full lists with what each means are at the top of the files in world/.
        MainLine = {
            Every = 1900, Least = 4, Most = 12, -- metres between two stations (about), and how many there are
            Place = 0.62, -- where the loop lies: 0 is the middle of the land, 1 its shore
            Edge = 450, Coast = 330, -- metres from the edge of the world, and inland on an island
            MaxCut = 12, Tunnel = 4, -- a cutting deeper than this becomes a tunnel; Tunnel = 0: no tunnels
            LongTunnel = 300, TunnelWish = 1500, -- how much longer or dearer the line may get for one tunnel of so many metres
            TownRadius = 500, -- how far from its place beside the station a town may begin
            Work = 2000000, Seconds = 80, -- looks at so many places in all, then the best line so far stays; the same after so many
            -- seconds on a slow machine (a world step may take day8_worldStepSeconds, 120)
        },
        -- A railway along lines you draw, instead of one that looks for its own way: metres in the world, the first line is the
        -- main line, every other one joins it with switches for trains from both directions. nil: none drawn. See the README.
        -- Lines = {
        --     lines = { { closed = true, points = { { -3500, 0 }, { 0, -2900 }, { 3700, 500 }, { 250, 3250 } } },
        --               { points = { { 600, 3500 }, { -130, 0 }, { 800, -3100 } } } },
        --     stations = { { name = 'Harbour', x = 250, z = 2830 }, { name = 'Capital', x = -120, z = -2890 } },
        -- },
        Lines = nil,
        -- Widths: metres the line may lie beside the drawing, the narrowest that can be ridden is taken, piece by piece.
        -- MaxBridge: the highest bridge. Reach: how far a station, or the end of another line, may lie from a line.
        -- Away: a drawn road comes no nearer than this to the straight of a station, the station moves along the line. Ramp: when the line can
        -- not come over a drawn highway, it is planned once more with stations and switches so many metres from it. false: never.
        Drawing = { Widths = { 160, 320, 640 }, MaxBridge = 52, Reach = 700, Away = 40, Ramp = 280, SwitchRadius = 150, SwitchAngle = 6 },
        -- The second track at a station, with a switch at both ends.
        Siding = { Enabled = true, Away = 5, Radius = 60 },
        -- Fences on both sides; Hole: the share that is gone in the wild, Town: so near to a town they are whole.
        Fences = { Enabled = true, Away = 4, Hole = 0.35, Town = 420 },
        -- Metres kept free of buildings along the line and at a station, and between two roads that cross it on the level.
        -- Clear: nothing grows on so wide a strip along the rails, and Trees metres beside it are without trees and wrecks.
        -- Surface: the ground under the track, 'concrete' (grey like the ballast), 'gravel' (sandy) or 'asphalt'. Floor: of a tunnel, 'stone', 'gravel' or 'asphalt'.
        -- Rough: the banks go up and down like land (0 = straight slopes, at most 0.6). Cover: stones on ground steeper than 1 : steep on slopes higher
        -- than high metres, bare earth on a part of the rest, mud along water wide metres wide; false: only grass. Banks go 1 up in 1.5 at most.
        Ground = { Strip = 14, StationStrip = 44, RoadsEvery = 300, Clear = 8, Trees = 4, Surface = 'concrete', Floor = 'stone',
            Rough = 0.35, Cover = { stones = 0.4, steep = 1.75, high = 4, bare = 0.12, wet = 'dirt', wide = 2.5 } },
        -- Roads under the line: about every so many metres it climbs a low bank with an opening, Rise metres over the road,
        -- and within Reach metres of one no road crosses on the level. Enabled = false: roads cross on the level everywhere.
        -- Over a highway the line always goes on a viaduct, or under it: Steep is how steep its ramps may get when nothing flatter fits.
        -- Where the foot of a bank would lie on a highway beside it there is a bridge instead when the rails are Low metres or more over the
        -- land; lower the bank gets steeper, at most Wall metres sideways for one metre up.
        -- Pillars: where a road has a bridge of its own over the line, the line moves aside until its middle is so many metres from the
        -- middle of a pillar (false: it stays).
        Underpasses = { Enabled = true, Every = 800, Rise = 6.5, Reach = 900, Steep = 0.04, Low = 3, Wall = 0.15, Pillars = 3.4 },
        -- Something on the track on purpose, a car wreck or rubbish: 'none', 'few' (about every 3 km) or 'many' (every km, and
        -- some boulders). Never on a bridge, in a tunnel, near a station or a road. Or { Every = metres, AgainHours = 24,
        -- Blocks = { block names }, Hard = { block names that stop a train } }; AgainHours: when a cleared one may be back, 0: never.
        -- Only where trains break blocks (Damage.Enabled and Damage.ToBlocks): elsewhere they would go through it.
        Obstacles = 'none',
        -- Where a road crosses on the level: the road comes up to the rails, with planks between them, stop lines, arms with
        -- lamps, fences beside them and warning signs. Asphalt roads get all of it, a dirt track a cross and a sign.
        -- When they close is under Crossings. Enabled = false: a bare crossing.
        LevelCrossings = {
            Enabled = true,
            Clear = 3.2,            -- metres that arms, posts and fences stay away from the middle of the track
            Level = 6, Ramp = 12,   -- metres of road level with the rails on both sides, and metres it takes to get there
            Steep = 0.08, Longest = 60, -- a gravel road that would climb more than so much a metre gets a longer ramp, up to so many metres
            -- the line hardly climbs where a road crosses: Even metres at most from the middle of the road to its edge, and Run metres to
            -- get back to its own height before and behind it. Even = false: the line stays as it was planned
            Even = 0.05, Run = 110,
            ExitArms = 5.5,         -- lanes together at least so wide get arms on both halves (0: only in front of who comes)
            Slant = 35,             -- a road at a smaller angle than this gets signs only
            Signs = { 80, 160 },    -- metres before it where a warning sign stands
            Fence = 6,              -- metres of fence beside the outermost posts; 0: none
            -- the planks are 'wood', 'concrete' or 'asphalt'; Deck: worn baulks with bolts on those of wood, for who is near.
            -- Road = false: no asphalt over the ground. Look = false: none of it
            Look = { Planks = 'wood', Edge = 'concrete', Road = true, Deck = true },
        },
        -- What stands along the line, worked out when the world is made. Dressing = false: nothing.
        Dressing = {
            Enabled = true,
            Clear = 3.2,            -- metres everything stays away from the middle of any track
            KmPosts = 200,          -- metres between two posts with the distance; 0: none
            Poles = 50, PoleSide = -1, PoleAway = 7.5, -- telegraph: metres between poles (0: none), left -1 or right 1, metres away
            Whistle = 200,          -- metres before a level crossing where a board says: sound the horn; 0: none
            Signals = 70,           -- metres before a station or a switch where a signal stands; 0: none
            Relays = true, Buffers = true, Sleepers = true, Fences = true,
            -- Lamps: metres between two. Platforms = false: none.
            Platforms = { Enabled = true, Length = 100, Width = 4, Height = 0.95, Lamps = 16, Clock = true, Shelter = true },
        },
        -- Bridges over rivers. Price: what a metre over water costs beside a metre of flat line; more makes the line look further
        -- for a narrow place. Beside: what a metre costs more within Band metres of water, so that it goes over it square and
        -- not along it; a crossing under Square degrees is tried again elsewhere, Again times. Free: dry metres between the
        -- water and the bank. Longest: metres a bridge goes on past the water.
        Rivers = { Price = 24, Beside = 4, Band = 56, Square = 65, Again = 3, Free = 2, Longest = 60 },
        -- The track of the world's railway. Enabled = false: the line stays bare ground. Sidings: lay the second track at
        -- the stations. Throw = false: players cannot throw its switches on foot (scripts and /railswitch still can).
        -- Tolerance: metres the track may pass from the plan. Model: one straight of track that is bent along the line
        -- (nil: the track of d8-rails). Nobody can take this track up.
        -- Detail is for the players' games: metres up to where the finest and the middle shape show, metres from
        -- where a bridge is shown without its railings and the track in its lightest shape, metres around the
        -- player where the track can be stood on, and the milliseconds a frame may take at most to bring new track on.
        Track = {
            Enabled = true, Sidings = true, Throw = true, Tolerance = 0.02, Model = nil,
            Detail = { Near = 18, Middle = 60, Far = 240, Solid = 24, Budget = 0.5 },
            -- What stands where the line hangs over a road, a valley or water; metres. Bridges = false: nothing.
            -- Girders, Railing, Span = 0: none. Span: at most so far between two pillars. Clear: so far a pillar stays from the
            -- edge of a road (over a wide road the span is longer). Roads: how wide roads are that a script drew, by their kind.
            -- Deck and Steel are 'concrete', 'metal' or 'wood'. Range: from so far a player sees a bridge with all its parts, at
            -- most 1200. Seen: up to so far its deck, girders and pillars in one plain shape, at most 3000 (more than the game's
            -- camera sees), 0: none, so a bridge ends at Range. Seen needs Day8Core 0.7.257.
            Bridges = {
                Enabled = true, Width = 4.2, Thick = 0.5, Girders = 1.1, Railing = 1.0, Posts = 2,
                Span = 24, Pillar = 1.2, Clear = 1.5, Deck = 'concrete', Steel = 'metal', Range = 1200, Seen = 3000,
            },
            -- The inside of a tunnel. Tunnels = false: bare rock, no portals. Room: metres between the rock and the inside of
            -- the walls. Ribs: metres between two ribs around it, 0: none. Portals = false: none (when the world is made).
            Tunnels = { Enabled = true, Portals = true, Room = 0.5, Lining = 'concrete', Ribs = 12, Cables = true },
        },
    },

    -- =========================================================================
    -- The driver's view in the cab (V switches between outside and first person). Without this section, or with a value
    -- Day8 does not take, the values below are used. A Day8Core older than these views ignores Eye, Camera and Hands.
    -- =========================================================================
    CabView = {
        -- First person: where the eyes are, in metres right (x), up (y) and forward (z) of the driver's place, and how
        -- many degrees down they look at the start. These look out over the engine, past the window frame.
        Eye = { x = 0.24, y = 0.05, z = 0.26, pitch = 2 },
        -- From outside: a camera that turns around the locomotive. distance and height (above the middle) in metres,
        -- pitch in degrees down, child = the point of the model it turns around. false: the game's own third person, in every car.
        Camera = { distance = 10, height = 1.6, pitch = 16, child = 'Cam_3P' },
        -- false: the driver's hands are on the controls, so nothing in hand, no crosshair and no attacks. true: they
        -- keep what they hold.
        Hands = false,
        -- The driver stands at the controls with both hands on the levers, for everyone who looks (Day8Core with the
        -- clip day8:train.json#train_drive; without it the driver just stands there).
        DriverPose = true,
    },

    -- What stands along the railway of a world (arms, lamps, signs, fences) exists in a player's game only near that
    -- player. Far: metres, at most; small things are gone sooner. PerFrame: new things a frame, Squares: pieces of the
    -- map looked at a frame; lower is lighter and slower to appear. From Day8Core 0.7.255 the game itself shows what only
    -- stands there, and these two are for what lights up or moves. Enabled = false: nothing of it (arms and lamps too).
    -- Lamps: how many lamps on platforms may burn at once near a player, Night: from which hour to which.
    -- Broken: which part of the posts, arms, signs, fences and poles stands there broken, 0 to 1.
    Railside = { Enabled = true, Far = 300, PerFrame = 3, Squares = 6, Lamps = 12, Night = { 19, 6 }, Broken = 0.15 },

    -- The signals of the world's railway: red while a train is on the piece they guard. Tick: seconds between two looks.
    Signals = { Enabled = true, Tick = 1 },

    -- What everyone near a train hears and sees. Volume 0..1, on top of the player's own ambient volume.
    -- LitCars: with the lights of a train on, every lamp of it glows, and the head lamps at both ends light up what is in
    -- front of them. Of so many cars nearest to a player all lamps light up what is around them, those inside too. Every
    -- lamp that does costs that player frames, so keep this low; 0: only the head lamps at both ends.
    Effects = { Sounds = true, Volume = 1, Smoke = true, LitCars = 3 },

    -- =========================================================================
    -- Damage: trains break what stands on the track, wear, break down, burn and can be repaired
    -- =========================================================================
    -- A number, true, false or a text can also stand in day8.cfg, as d8-rails.Damage.<name>.
    Damage = {
        -- false: nothing of this runs, trains go through blocks and never wear. There is no recipe for the plough then, and
        -- World.Obstacles lays nothing on the line.
        Enabled = true,
        -- the train breaks what stands on the track, and stops against what is too strong for it (needs a Day8Core with
        -- GetTrainObstacles; with an older one trains go through blocks as before)
        ToBlocks = true,
        -- the train has health and can break down
        ToTrain = true,
        -- false: at 0 % it only stops, without fire or explosion
        Explode = true,
        -- the time to get away before the explosion
        FireSeconds = 15,
        -- health of a locomotive and of any other car; per kind: PerModel = { minecart = 400 }
        MaxHealth = 5000,
        CarHealth = 2500,
        PerModel = { minecart = 800 },
        -- what a train of 20 t breaks for every km/h (a heavier one more): at 60 km/h blocks up to 2400 health
        BlockDamagePerKmh = 40,
        -- how much stronger than its health a block is, by a part of the name of its material
        Hard = { boulder = 8, stone = 4, concrete = 2, ore = 6, steel = 1.5 },
        -- shapes that are lower than the rails when they lie flat between them, such as the plates of a crossing players make:
        -- trains go over those and leave them whole
        Flat = { 'plate', 'catwalkPlate', 'catwalkV2' },
        -- what a train loses itself for every km/h over SafeKmh when it runs into a train, into the end of the track or into a
        -- block it cannot break (a car or bike on the track: half of it): at 60 km/h a fifth of a locomotive
        TrainDamagePerKmh = 20,
        -- everything a train suffers times this; up to SafeKmh a bump does nothing
        TrainDamageScale = 1.0,
        SafeKmh = 10,
        -- land claims, protected areas and traders stay whole: the train stops in front of what stands on the track there, and
        -- takes no damage from it either (else one block in somebody's own land claim wrecks every train that comes by)
        RespectClaims = true,
        -- true: a parked train that is run into is damaged too (parked: it stands still and nobody drives it)
        WhenParked = false,
        -- a train that leaves its rails: how much of its health (%) every car loses for each km/h over SafeKmh it went, and
        -- a car on its own for each km/h over it of a hard blow on its way (it falls over, off a bridge, against a wall).
        -- At 81 km/h a locomotive keeps about half; one that falls from a high bridge burns. 0: none.
        Derailment = { Percent = 0.6, BlowPercent = 0.8 },
        -- with a full tank; an empty one only burns out. FuelScale: how much the fuel counts.
        Explosion = { Radius = 6, BlockDamage = 500, EntityDamage = 200, FuelScale = 1.0 },
        -- true: the cars beside it can catch fire from the explosion as well
        Chain = false,
        -- then a wreck is put beside the track, or on open ground within 300 m where there is no room along it (a wagon is taken
        -- away, once nothing is in it any more); 0: never
        WreckMinutes = 60,
        -- what the owner of a burnt-out locomotive gets when staff take it away for good (/railtow away)
        Scrap = { resourceScrapIron = 500, resourceMechanicalParts = 10 },
        -- with a repair tool in hand: Count of Item (0: for nothing) for Percent of health, up to ToolMaxPercent; the rest takes an engine
        -- repair kit (wagons: a running-gear kit), a wreck both. A car that is at least PickupPercent whole can be picked up, and
        -- comes out of the bag as new (100: only a whole one).
        Repair = { Tool = true, ToolMaxPercent = 60, Item = 'resourceForgedIron', Count = 1, Percent = 5, Kit = true,
            AtStation = 2, -- so many times as much at a station
            PickupPercent = 90 },
        -- a plough on the front (item d8railPlough): breaks blocks so much harder, and lets through this share of the damage from
        -- what stands on the track: blocks, zombies, animals and vehicles, not another train
        Plough = { Force = 1.5, Damage = 0.3 },
    },
    -- Another resource may change or stop a blow: DamageCheck = { resource = 'my-server', export = 'TrainBlow' }, called with
    -- (trainId, car, amount, cause, driver); it returns false (no damage) or another amount.
    DamageCheck = false,

    -- =========================================================================
    -- Collisions: a moving train or cart hits what stands on the track in front of it
    -- =========================================================================
    Collision = {
        -- false: trains pass through everything (as before 0.1.8)
        Enabled = true,
        -- what can be hit
        Zombies = true,
        Animals = true,
        Players = true,
        Vehicles = true,
        -- slower than this nothing is hit (a train creeping up just stops against it)
        MinSpeedKmh = 3,
        -- damage = speed (km/h) x DamagePerKmh, at most MaxDamage (30 km/h: 120)
        DamagePerKmh = 4,
        MaxDamage = 1000,
        -- zombies and animals take this multiple of it (30 km/h: 240). This and what follows needs a Day8Core with
        -- DamageEntity (0.7.246); before it they are only pushed aside.
        ZombieDamageScale = 2.0,
        -- from RagdollKmh up they are thrown as a ragdoll: these shares of the train's speed ahead, aside and up. One that
        -- lives lies there for RagdollSeconds.
        ThrowForward = 1.1,
        ThrowAside = 0.35,
        ThrowUp = 0.15,
        RagdollSeconds = 3,
        -- blood, and from GoreKmh up limbs come off: one, and one more for every 15 km/h on top, at most GoreLimbs (0 to 5)
        Gore = true,
        GoreKmh = 25,
        GoreLimbs = 3,
        -- the share of the experience the driver gets for a kill (0: none)
        KillXp = 0.5,
        -- players take this share of it (30 km/h: 60) and are knocked over from RagdollKmh up. Safe or held players
        -- (SetPlayerSafe / SetPlayerHeld) are never hit; with RespectPvP and the game's Player Killing set to
        -- "No Killing" they are only pushed off the track, not hurt.
        PlayerDamageScale = 0.5,
        RagdollKmh = 8,
        RespectPvP = true,
        -- vehicles take this multiple of it and stop the train (StopOnVehicle) for VehicleStopMs
        VehicleDamageScale = 2.0,
        StopOnVehicle = true,
        VehicleStopMs = 2500,
        -- how hard everything is thrown or pushed off the track (0: not at all)
        Knockback = 1.0,
        -- One zombie, animal or player does not slow a train down, a crowd does: from SlowFrom of them within SlowWithinMs
        -- on it brakes for HitBrakeMs at every next one, softly at first and this hard (SlowOnHit) at twice as many.
        -- SlowFrom 1: at every single one. 0: never.
        SlowFrom = 12,
        SlowWithinMs = 4000,
        SlowOnHit = 0.6,
        HitBrakeMs = 400,
        -- half the width of the swept track (metres from the centre line) and how often trains look ahead
        HalfWidth = 1.6,
        TickMs = 100,
        HitCooldownMs = 1500,
    },

    -- =========================================================================
    -- Keybindings (players can rebind in Day8 key settings)
    -- =========================================================================
    Keys = {
        EnterCab = 'F',
        Throttle = 'W',
        Brake = 'S',
        Reverse = 'R',
        Handbrake = 'Space',
        Cruise = 'C',
        Horn = 'H',
        Lights = 'L',
        Barrier = 'G',
        Camera = 'V',
        BuildMode = 'B',
        Couple = 'K', -- only acts within 15 m of a rail car, so a phone or menu on the same key is unaffected
        -- Mouse buttons (mouse_button names: MOUSE_LEFT, MOUSE_RIGHT, MOUSE_MIDDLE, MOUSE_EXTRABTN1, MOUSE_EXTRABTN2)
        Place = 'MOUSE_LEFT', -- place the track item in hand (or the build mode piece)
        Complete = 'MOUSE_MIDDLE', -- auto-complete from the track end aimed at
        Remove = 'MOUSE_RIGHT', -- remove the track piece aimed at while a track item is in hand
    },
}
