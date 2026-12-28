# d8-rails assets

Models for the Day8 railway: track, a diesel shunting locomotive, a mine cart, wrecks, a crossing barrier and two
repair kit props. Unity 2022.3.62f3, Built-in pipeline, linear colour, StandaloneWindows64, ChunkBasedCompression,
Unity Standard (metallic) shader. Prefab name = asset name; names are unique across the bundles.

| File | Holds |
|---|---|
| `data/d8rails_track.unity3d` | track pieces, switches, buffer stop, `Crossing_Barrier` |
| `data/d8rails_rolling.unity3d` | `Loco_Shunter`, `Cart_Mine`, `Prop_Kit_Engine`, `Prop_Kit_RunningGear` |
| `data/d8rails_rolling_extra.unity3d` | `Loco_Freight`, `Loco_Draisine`, `Wagon_Flat`, `Wagon_Box`, `Wagon_Tank`, `Wagon_Passenger`, `Wagon_Caboose`, `Wagon_Gun`, `Wagon_Cannon` |
| `data/d8rails_wrecks.unity3d` | `Wreck_Loco_Rusted`, `Wreck_Loco_NoAxle`, `Wreck_Loco_Derailed` |
| `data/d8rails_side.unity3d` | what stands along the railway of a world: level crossings, signs, signals, fences, telegraph poles |
| `data/pieces.json` | per prefab: kind, connectors, length, bogie, wheelRadius, bounds, tris, routes and more |
| `data/validate_report.txt` | result of the bundle check (every prefab loaded back from the built bundles) |
| `data/testloop_report.txt` | result of the test loop: joints of a snapped layout, locomotive and cart run over it on their bogies |
| `audio/*.ogg` | sounds made for this resource from sines and noise: engine (start, idle, load, stop), wheels, brakes, horn, coupling, crash, derailment, a car that grinds over the ground (`scrape`), bell of a level crossing. The five loops join without a click |
| `icons/<Prefab>.png`, `icons/<Prefab>_512.png` | 160 px item icon and 512 px preview, transparent background |

Units are metres, Y up, +Z forward. All scales are 1. Every prefab has a `LODGroup` (LOD0, LOD1, LOD2, then culled)
and a child `Colliders` holding only BoxColliders.

## pieces.json
`{ "<Prefab>": { "kind", "connectors": { "Conn_A": { "pos": [x, y, z], "yaw": deg }, ... }, ... } }`, yaw outward,
0 = +Z, clockwise seen from above, y = 0.20 (rail top; 1.20 at the top of the ramp). Extra keys per prefab:

- `bounds` (centre and size of LOD0 in the prefab's space), `tris` (LOD0, LOD1, LOD2).
- `routes`: for each path its two connectors, its length and `points` sampled every 0.25 m as
  `[x, y, z, yaw, pitch]` on the centre line at rail-top height. The rail engine does not need them (it builds a line
  or arc between the connectors); they are there for checks and for tools.
- Track: `length`, and where it applies `radius`, `angle`, `rise`, `grade`, `states`, `blades`.
- Rolling stock: `length` (coupler face to coupler face), `bogie` (centre to bogie centre), `wheelRadius`, `couplers`,
  `wheels`, `states`, `parameters`.

## Track (d8rails_track)
Metre gauge (1.000 m between the inner edges of the rail heads), rail top 0.20 m above the pivot. The pivot is on
the centre line at the bottom of the ballast, at the `Conn_A` end; the piece runs from there towards +Z. `Conn_A`
sits at (0, 0.2, 0) with yaw 180. Connectors are empties, always level.

| Prefab | kind | Connectors (x, z; yaw) | Notes |
|---|---|---|---|
| `Track_Straight_2m` | straight | A (0, 0; 180), B (0, 2; 0) | |
| `Track_Straight_1m` | straight | A, B (0, 1; 0) | |
| `Track_Diagonal_Long` | diagonal | A, B (0, 4.243; 0) | a straight of 3·√2; place it at 45° |
| `Track_Diagonal_Short` | diagonal | A, B (0, 1.414; 0) | a straight of √2; place it at 45° |
| `Track_Curve90_R6` | curve | A, B (6, 6; 90) | turns right from A; enter at B for a left turn |
| `Track_Curve45_R6_R` | curve | A, B (1.757, 4.243; 45) | plain arc, r = 6; the end is off the grid by nature |
| `Track_Curve45_R6_L` | curve | A, B (-1.757, 4.243; -45) | |
| `Track_Crossing` | crossing | A (0, 0; 180), B (0, 2; 0), C (-1, 1; -90), D (1, 1; 90) | 2 × 2 m diamond, paths A-B and C-D |
| `Track_Ramp_1Block` | ramp | A (0, 0; 180), B (0, 6; 0) at y = 1.2 | constant grade 1 in 6 on its own concrete embankment |
| `Switch90_R` / `Switch90_L` | switch | A, B (0, 6; 0), C (±6, 6; ±90) | straight 6 m, branch = 90° arc r = 6 |
| `Switch45_R` / `Switch45_L` | switch | A, B (0, 5; 0), C (±1.757, 4.243; ±45) | straight 5 m, branch = 45° arc r = 6 |
| `Switch45_3Way` | switch3 | A, B (0, 5; 0), C (-1.757, 4.243; -45), D (1.757, 4.243; 45) | C = left, D = right |
| `Track_BufferStop` | bufferstop | A | 2 m long; the buffer beam stands 1.4 m from A (`stop_at` 1.25) |

Switch connectors: `Conn_A` = the common end, `Conn_B` = straight on, `Conn_C` = diverging (three-way: C left, D
right).

### Switch children and animation
- `Blade_L`, `Blade_R`: the two tongue rails, each with its pivot at its heel, turning around Y. `Blade_L` is always
  the blade on the left (-X) side, `Blade_R` the one on the right. Open = 4.07° (toe 0.11 m off its stock rail).
- `Lever`: the hand lever on its stand beside the toe (on the side away from the branch), turning around Z.
- Animator, layer 0. Two-way: `Idle` (default, the straight position), `Straight`, `Diverge`. `Straight` and
  `Diverge` are 0.6 s clips that throw the blades and the lever from the other position and hold.
  Three-way: `Idle`, `Straight` (a held pose), `Diverge_L`, `Diverge_R` (0.6 s, from straight), plus
  `Straight_FromL` and `Straight_FromR` (0.6 s back to straight) if you want the throw back to be animated too.
  `Diverge_L` leads to `Conn_C`, `Diverge_R` to `Conn_D`.

### Crossing_Barrier
A gate for beside the track, not a track piece (`kind` "barrier" in pieces.json). Pivot at the foot of the post on the
ground. Closed, the 4.3 m arm lies along +X at 1.05 m height.
- `Arm` (pivot on the axle, turns around Z; 0° = closed, 84° = open), `Post`, `Lamps` (the two lamps, material `Lamp`).
- Empties `Snd_Bell` (at the bell on top) and `Light_Warn` (at the lamps, facing -Z).
- Animator states `Open` (default), `Closing` (3 s, then goes to `Closed` by itself), `Closed`, `Opening` (3 s, then
  `Open`).
- The lamps share the `Lamp` material, so they light warm white. If they must be red, give the word and they get their
  own material name.

## Loco_Shunter (d8rails_rolling)
A small diesel shunter: long engine hood in front, cab, short hood behind. 8.2 m over the coupler faces, 2.6 m wide,
3.62 m above the rail (cab roof 3.47, horns on top). Pivot: the middle of the locomotive on the centre line at rail-top height.

| Child | What |
|---|---|
| `Body` | frame, hoods, cab, interior, underframe. Everything that shakes with the engine hangs under it |
| `Body/Door_L`, `Body/Door_R` | cab doors, pivot on the hinge line, turn around Y (open: L +100°, R -100°) |
| `Body/Throttle_Lever`, `Body/Brake_Lever`, `Body/Horn_Cord` | on the control stand (right side) and under the roof |
| `Body/Lamp_Head_F`, `Body/Lamp_Head_R`, `Body/Lamp_Cab` | the lamp lenses: renderers with the material `Lamp` |
| `Body/Light_Head_F`, `Body/Light_Head_R`, `Body/Light_Cab` | empties at the lamps (+Z along the beam). Each has an inactive child `<name>_Beam` with a Light (spot, spot, point) |
| `Body/Seat_Driver` | the eyes of a standing driver, 1.60 m above the cab floor at the control stand; the floor there is clear, 1.92 m of head room |
| `Body/Fx_Exhaust`, `Body/Snd_Engine`, `Body/Snd_Horn` | exhaust stack top, engine room, horns on the cab roof |
| `Bogie_F` (+2.2 on Z), `Bogie_R` (-2.2) | bogies, pivot at the bogie centre at rail-top height, rest rotation zero |
| `Bogie_F/Wheel_F1`, `Wheel_F2`, `Bogie_R/Wheel_R1`, `Wheel_R2` | wheel sets (both wheels and the axle), pivot on the axle, axle along X, radius 0.38, 0.65 m either side of the bogie centre |
| `Coupler_F`, `Coupler_R` | empties at the coupler faces (0, 0.8, ±4.1), +Z outward |
| `Exit_L`, `Exit_R` | on the ground beside the cab doors |
| `Cam_3P`, `Snd_Brakes` | third-person look point; under the frame |
| `Colliders` | frame, hoods, tank, bogies, cab floor, roof and walls with the doorways left open |

Light switching: `SetObjectChildVisible(car, 'Light_Head_F_Beam', true)` for the real light and `SetObjectEmission`
on `Lamp` for the lenses. All three lamp lenses share the one `Lamp` material, as the loader contract asks; if front,
rear and cab must glow separately they need separate material names.

Animator (no clip touches a bogie or a wheel; every state has Write Defaults off):
- Layer 0 `Engine`: `Idle`, `EngineStart` (2 s shake, then `EngineRun`), `EngineRun` (looping vibration, blended by
  `Throttle` between a light and a strong clip), `EngineStop` (1.6 s, then `Idle`).
- Layer 1 `Doors`: `DoorsClosed` (default), `DoorL_Open`, `DoorL_Close`, `DoorR_Open`, `DoorR_Close`. A door keeps its
  position while the other one moves.
- Layer 2 `Throttle`: the throttle lever follows `Throttle` (0..1). Layer 3 `Brake`: the brake handle follows `Brake`.
- Layer 4 `Horn`: the trigger `Horn` pulls the cord once (0.7 s).
- Parameters: `Throttle` (float), `Brake` (float), `Horn` (trigger).

## Cart_Mine (d8rails_rolling)
A side-tipping mine cart, 3.56 m over the coupler faces. Same pivot rule as the locomotive.
- `Body` (frame and cradles), `Body/Body_Tip` (the tub; pivot on its trunnions, turns around Z, -52° = tipped to
  the right), `Body/Storage` (empty above the tub).
- `Bogie_F` (+0.85) with `Wheel_F1`, `Bogie_R` (-0.85) with `Wheel_R1`: one axle each, wheel radius 0.30. Named as
  bogies so the same code drives every car.
- `Coupler_F`, `Coupler_R` at (0, 0.8, ±1.78), `Cam_3P`.
- Animator layer 0: `Idle`, `Tip` (1.6 s), `Untip` (1.4 s).

## Additional rolling stock (d8rails_rolling)
All rolling stock shares the same metre-gauge track height (`y = 0.20`), coupler height (`0.80 m`) and bogie/wheel naming so every vehicle couples cleanly and runs on the same Day8Core rail physics.

| Prefab | Type | Length | Bogie | Wheel R | Highlights |
|---|---|---|---|---|---|
| `Loco_Freight` | locomotive (`freightloco`) | 9.20 m | 2.60 m | 0.40 m | Heavy road diesel with armored front plow, dual exhausts, panoramic cab, `Seat_Driver` + `Seat_Pass1`, `Door_L`/`Door_R`, front/ditch/rear/cab lights |
| `Loco_Draisine` | locomotive (`railcar`) | 5.40 m | 1.45 m | 0.32 m | Armored open-frame motor railbus, `Seat_Driver` + `Seat_Pass1..3`, rear `Storage` crate, swing half-doors, headlights + cab lamp |
| `Wagon_Flat` | wagon (`flatbed`) | 7.20 m | 2.05 m | 0.34 m | Heavy timber-deck flatbed with side stakes, headboard, tie-down rings, handbrake wheel, `Storage` (36 slots) |
| `Wagon_Box` | wagon (`boxcar`) | 8.20 m | 2.30 m | 0.36 m | Corrugated steel boxcar with timber interior, roof catwalk, animated sliding `Door_L`/`Door_R`, `Storage` (48 slots) |
| `Wagon_Tank` | wagon (`tanker`) | 7.60 m | 2.15 m | 0.36 m | Riveted pressure tank car with fill dome, side catwalks, access ladder, drain valves, `Storage` (32 slots, refuel source) |
| `Wagon_Passenger` | passenger (`passenger`) | 8.80 m | 2.50 m | 0.36 m | Armored survivor coach with open boarding vestibules, 4 panoramic side windows per side, 6 upholstered seats (`Seat_Pass1..6`), `Light_Cab`/`Light_Cab2`, `Door_L`/`Door_R`, `Storage` (12 slots) |
| `Wagon_Gun` | gunwagon (`gunwagon`) | 7.60 m | 2.15 m | 0.36 m | Fortified armored gun wagon with 360° rotating `Turret_Yaw`, elevating `Turret_Pitch`, alternating recoiling twin barrels (`Fire_L`/`Fire_R`), glowing muzzle flash + tracer (`Flash_L`/`Flash_R`), dynamic `Light_Muzzle_Beam`, `Seat_Gunner`, `Storage` (24-slot ammo locker) |
| `Wagon_Caboose` | caboose (`caboose`) | 8.40 m | 2.35 m | 0.36 m | Armored observation caboose with elevated 360° cupola (`Seat_Pass1`–`Seat_Pass2` cupola lookout, `Seat_Pass3`–`Seat_Pass4` cabin benches), wood stove + `Fx_Chimney`, hinged doors (`DoorL_Open`/`DoorR_Open`), cabin/cupola/red tail lights (`Light_Cab_Beam`, `Light_Cupola_Beam`, `Light_Tail_Beam`), `Storage` (28-slot outpost locker) |
| `Wagon_Cannon` | cannonwagon (`cannonwagon`) | 7.80 m | 2.20 m | 0.36 m | Heavy rail cannon wagon with 360° rotating `Turret_Yaw`, elevating `Turret_Pitch`, rifled cannon `Barrel` with 38 cm hydraulic recoil (`Fire`), muzzle-brake blast + tracer (`Flash_Main`), dynamic `Light_Muzzle_Beam`, `Seat_Gunner`, stabilizer outriggers, upright shell racks, `Storage` (20-slot ammo bunker) |

## Repair kits (d8rails_rolling)
Static props with the pivot on the ground under the middle, for the world and for icons:
`Prop_Kit_Engine` (a crate with a cylinder head, pistons, a gear and an injection pump) and `Prop_Kit_RunningGear`
(a wheel set chocked on a pallet with a spring and brake blocks).

## Wrecks (d8rails_wrecks)
The locomotive's meshes with rust materials and cracked glass, as static props (no Animator).
- `Wreck_Loco_Rusted`: complete; left door hanging open, side and door glass gone. Pivot as the locomotive.
- `Wreck_Loco_NoAxle`: front wheel set out, that bogie end resting on timbers, the wheel set lying beside it. Pivot
  as the locomotive.
- `Wreck_Loco_Derailed`: lying on its right side. Pivot on the ground under the middle (children hang under `Wreck`).

Placed straight on the ground (no track under them) the first two stand with their wheel treads on the ground; on
track pieces put them 0.20 m up, like a car.

## Beside the track (d8rails_side)
What stands along the railway of a world, whole and worn; most of it also broken (`..._Broken`: run into, bent, shot at, wires hanging down).
`shared/crossings.lua` and `client/railside.lua` put it in the world. The pivot is on the ground, the front looks to -Z.

| Prefab | What |
|---|---|
| `Mast`, `Post` | mast of a level crossing with a cross, two lamps under hoods and a bell; a short one for a cycle path or a pavement |
| `Drive`, `Arm_10` ... `Arm_80` | the drive that turns an arm, with its axle at 1.05 m; arms of 1 to 8 m (the number is decimetres) with a counterweight, along +X, the axle in the pivot. Broken arms: 30, 40, 50, 60, 80 |
| `Deck_A`, `Deck_B` | baulks with bolts between and beside the rails, 2 m along the track, top in the pivot |
| `Cross`, `Warn_1`, `Warn_2` | cross without lamps, warning signs with their striped boards |
| `Fence`, `FenceWire`, `FenceOld` | railing of 2 m; concrete posts with wire and wooden posts with sagging wire, 8 m. Along +X, stretched to the next one |
| `Signal`, `KmPost` with `D0` ... `D9`, `Whistle` | signal with a ladder and a cabinet, post with the distance, whistle board |
| `Pole`, `Wire` | telegraph pole; one metre of its wires, stretched to the next pole |
| `Buffer`, `Sleepers` | buffer stop, a stack of old sleepers |

Every prefab has three LODs that change at 25 and 60 m whatever its size, and is gone at 60 to 300 m. Near by 300 to 3,600 triangles, from 60 m
8 to 200 (a digit: 34 and 6). All of them share two sheets of 2048 (`D8_crossing`, `D8_trackside`: colour, normal; metallic/smoothness 1024), so they are drawn
together. A lamp is a material of its own (`LampA`, `LampB` red, `LampG` green) that is dark until `SetObjectEmission` lights it.
The cabinets beside a crossing and a signal are the game's own (`utilityElectricalBox_01Prefab`).

## At a station and a tunnel (data/railside.glb)
Made by a script out of boxes and round bars, with one small picture for all colours. `Portal` and `Wings` (the walls along the cutting before it)
stand at the place where the ground closes over the line, looking out of the tunnel, for a hole of 6 by 6 m. On a platform, with the floor at 0:
`Lamp` (`LampW` white), `Bench`, `Shelter`, `Clock` with its hands `HandH` and `HandM`.

## Materials
| Material | Kind | Used on |
|---|---|---|
| `Game:metalBlackTiling` | game material, stand-in in the bundle | rails, tie plates, spikes, lever stands, wheels, bogies, couplers |
| `Game:woodPlanksOld` | game material | sleepers, buffer beam, wreck timbers, kit crate and pallet |
| `Game:rubbleConcreteTile` | game material | ballast |
| `Game:concreteChippedTiling` | game material | ramp embankment, barrier foot |
| `Game:WoodDusty` | game material | cab floor |
| `Game:StoreGlass` | game material (transparent) | cab windows |
| `Game:glassCracked` | game material (transparent) | wreck windows |
| `D8LocoA`, `D8LocoB` | own atlases 2048 (albedo, normal; metallic/smoothness 1024) | locomotive: frame and hood / cab |
| `D8LocoA_Rust`, `D8LocoB_Rust` | own, same UVs and normal maps | wrecks |
| `D8Cart` | own atlas 2048 | cart and both kits |
| `D8Barrier` | own atlas 1024 | barrier |
| `Lamp` | own, emission enabled with the lit colour | lamp lenses |
| `D8_crossing`, `D8_trackside` | own sheets 2048 (albedo, normal; metallic/smoothness 1024), with a fine normal map over it for who is near | everything in `d8rails_side` |
| `LampA`, `LampB`, `LampG`, `LensDead` | own, a lens with a pattern; dark until it is lit, `LensDead` never burns | lamps of masts, arms and signals |

`Game:<name>` is the exact name of a material in the game (all on the game's `Game/Entity Tint Mask` shader, except
the two glass ones on `Game/Transparent`). Where they live in the game's addressables
(`Assets/AssetBundles/Automatic/Entities/...`): `metalBlackTiling`, `WoodDusty` and `StoreGlass` in
`Commercial/Materials`, `woodPlanksOld` in `OutdoorDecor/Materials`, `rubbleConcreteTile` in `Debris/Materials`,
`concreteChippedTiling` in `Doors/Materials`, `glassCracked` in `Vehicles/AbandonedVehicles`. They are tiling
materials, so the meshes are mapped in world scale (metal 1.2 m, ballast 1.5 m, concrete 2 m per tile; sleepers
1.6 m along the grain). The stand-ins are plain colours close to the game material. A game material only exists
once the game has loaded something that uses it; the loader retries on the next spawn.

Track pieces use the same three materials on every prefab (GPU instancing is on), so pieces batch per material.
That is three materials on LOD0 where the brief asked for one or two: the price of using the game's own textures.

## Numbers
Triangle counts per LOD are in `data/pieces.json` (`tris`) and in `data/validate_report.txt`.
