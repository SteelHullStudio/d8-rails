# d8-rails

Railways for 7 Days to Die servers that run [Day8](https://day8.steelhullstudio.nl/): track and switches you build yourself, level crossings, stations, three locomotives to drive, and wagons for cargo, for people and with guns on them. A server that makes its own world can have a whole railway laid into it.

**More about it:** https://day8.steelhullstudio.nl/resources/r/6-d8-rails-railways

**Watch the trailer:** https://youtu.be/ZR8yayeo56k

**Download:** [Nexus Mods, on the Day8 Addons page](https://www.nexusmods.com/7daystodie/mods/3126) · [CurseForge](https://www.curseforge.com/sdtd/mods/day8-railways) · [GitHub releases](https://github.com/SteelHullStudio/d8-rails/releases)

**Needs:** 7 Days to Die 3.5 and **Day8Core 0.7.258 or newer**. Damage to trains needs Day8Core 0.7.258: on an older one a train that waits where two tracks cross is damaged again and again.

**Coming from 0.4.1?** Trains are up to twice as fast now, and they break things and wear: see *Updating from 0.4.1* below.

Questions, bugs and ideas: [issues](https://github.com/SteelHullStudio/d8-rails/issues) or the [Day8 forum](https://day8.steelhullstudio.nl/forum/).

Includes custom metre-gauge track pieces, 2-way and 3-way switches, crossing barriers, three drivable locomotives (Diesel Shunter, Heavy Freight Locomotive, Armored Motor Railbus), four cargo wagons (Mine Cart, Flatbed Cargo Wagon, Freight Boxcar, Fuel Tanker Wagon), two crew/passenger wagons (Armored Passenger Coach, Armored Observation Caboose), two armed wagons (Armored Gun Wagon, Heavy Rail Cannon Wagon), and repairable locomotive wrecks.

## Rolling stock

| Type | Item | Length | Role & highlights |
|---|---|---|---|
| `shunter` | `d8railLocoShunter` | 8.2 m | Diesel Shunter Locomotive: 80 km/h, 1000-unit fuel tank, cab view (1st & 3rd person) |
| `freightloco` | `d8railLocoFreight` | 9.2 m | Heavy Freight Locomotive: 80 km/h, high traction/power, front plow, 1800-unit tank, co-driver seat |
| `railcar` | `d8railLocoDraisine` | 5.4 m | Armored Motor Railbus: 80 km/h, nimble scout/commuter car, driver + 3 passenger seats, 12-slot cargo crate |
| `minecart` | `d8railCartMine` | 3.56 m | Side-tipping Mine Cart: 16 storage slots |
| `flatbed` | `d8railWagonFlat` | 7.2 m | Flatbed Cargo Wagon: heavy timber deck with stakes, 36 storage slots |
| `boxcar` | `d8railWagonBox` | 8.2 m | Freight Boxcar: enclosed steel wagon with animated sliding doors, 48 storage slots |
| `tanker` | `d8railWagonTank` | 7.6 m | Fuel Tanker Wagon: 32 storage slots; gasoline cans inside a coupled tanker can refuel the train directly |
| `passenger` | `d8railWagonPassenger` | 8.8 m | Armored Passenger Coach: 6 panoramic window seats (`V` toggles 1st/3rd person, `R` switches seats, `F` enters/exits), interior cabin lights synced with train lights, 12-slot luggage chest |
| `caboose` | `d8railWagonCaboose` | 8.4 m | Armored Observation Caboose: elevated 360° cupola with 2 lookout seats + 2 cabin seats (`F`/`R`/`V`), wood stove & chimney, cabin/cupola/red tail lights synced with train lights, 28-slot outpost supply chest |
| `gunwagon` | `d8railWagonGun` | 7.6 m | Armored Gun Wagon: 360° manned twin-barrel heavy machine gun turret (`F` or `/railturret` to man, hold `LMB` to fire 7.62mm/9mm rounds from the 24-slot ammo locker, `V` toggles 1st/3rd person gunner view) |
| `cannonwagon` | `d8railWagonCannon` | 7.8 m | Heavy Rail Cannon Wagon: 360° manned 105mm high-explosive rail cannon with hydraulic recoil (`F` or `/railturret` to man, `LMB` fires HE/Frag rockets, slugs or AP shells from the 20-slot ammo bunker with area-of-effect blast damage, `V` toggles 1st/3rd person gunner view) |

Admins can spawn any consist with `/railspawn <car1> [car2 ...]`, e.g. `/railspawn freightloco boxcar flatbed tanker passenger caboose gunwagon cannonwagon`. Players can craft all wagons and locomotives at the workbench (or repair wrecks for a shunter), board passenger cars and cabooses with `F` or `/railride` (`/railseat` switches seats), and man weapon wagons with `F` or `/railturret`.

## Installation

1. Copy `resources/d8-rails` from the download into your server's `resources/` folder.
2. Add `ensure d8-rails` to your `day8.cfg`.
3. Start the server. On the first start Day8 makes `resources/d8-rails/config.lua` for your own settings: a short file, in which you only put what you want to change. Everything else is as in `config.default.lua`. Updates never touch your `config.lua`.
4. Players install nothing: the Day8 Launcher gets the models, sounds, icons and pages when they join (about 100 MB, once).

## Updating from 0.4.1

Update Day8Core to 0.7.258 or newer first, then put the new `d8-rails` over the old one. Everything players have stays: track, switches, barriers, stations, trains with their owners, cargo and fuel. So does your `config.lua`; no setting has another name. This is different:

- **Every train does 80 km/h.** It was 40 for the shunter, 58 and 65 for the other two. The curves of 6 m that players lay hold a train up to 44 km/h; one that takes them faster leaves the rails. The bar in the cab says TOO FAST in time, with the speed to go down to. As slow as it was:

```lua
Config.Locomotive.MaxSpeedKmh = 40
Config.Locomotives.freightloco.MaxSpeedKmh = 58
Config.Locomotives.railcar.MaxSpeedKmh = 65
Config.MineCart.MaxSpeedKmh = 45
```

- **Trains break what stands on the track, and wear.** Before, they went through blocks. Now a block across the line is broken, or it stops the train: in a land claim always. Look along your lines once. Plates that lie flat between the rails are not in the way. Running into the end of the track, another train or a wall costs health, and a locomotive that has none left burns and explodes. `Config.Damage.Enabled = false` switches all of it off.
- **A damaged car is repaired before it can be picked up**: 90 % of its health has to be there (`Damage.Repair.PickupPercent`).
- **From 81 km/h a train leaves the rails**, on a straight as well. That only happens downhill, when nobody brakes. `Config.Physics.DerailKmh = 0`: never.
- **A `config.lua` with the whole list of settings in it**, as Day8Core made it before 0.7.190, keeps its old speeds. Take the `MaxSpeedKmh` lines out of it for 80 km/h.
- **A railway in the world itself stays as it was made.** The level crossings with arms, the signals, the viaducts over highways and the grey bed come with a new world.
- Players get about 23 MB of new models, once.

## Configuration (`config.lua`)

Put what you want to change in `config.lua`, for example `Config.Damage.Explode = false`; a number, `true`, `false` or a text can also stand in `day8.cfg`, as `d8-rails.Damage.Explode false`. `config.default.lua` says of every setting what it does.

All gameplay layers can be tuned or individually disabled so roleplay frameworks (such as `orp-railways`) can depend on `d8-rails` for bundles, track/car registrations, and train mechanics while replacing vanilla recipes, loot, traders, or wrecks:

- `EnableRecipes` (`true`): registers workbench recipes for tracks, switches, barriers, mine cart, and repair kits via the direct layer.
- `EnableLoot` (`true`): adds `d8railKitEngine` and `d8railKitRunningGear` to `RepairKitLootGroups`.
- `EnableTraders` (`true`): adds the repair kits to `RepairKitTraderGroups`.
- `EnableWrecks` (`true`): spawns configured locomotive wrecks from `Config.Wrecks`. `false` also switches off the first wreck below.
- `EnableBuilding` (`true`): allows players to place/remove tracks, barriers, and mine carts using items.
- `EnablePersistence` (`true`): saves placed tracks, switches, barriers, trains, fuel, cart storage, and repaired wrecks to Day8 KVP storage. Day8Core keeps none of the railway over a restart, so after a crash the start builds it again from this save. Nothing is placed twice: a track piece, train or barrier the save holds twice, or that is already there (laid again through the exports, such as a showcase railway over the one a crash left behind), is used once, and the save is written again without the doubles (the server log says how many). A saved train whose carts hold items is always kept.
  The railway is saved in groups of pieces, each in a value of its own, so its length is not limited by Day8's 64 KB per value: 5,000 pieces take about 120 KB. A save from an older version is taken over at the first start. A piece or train that cannot be put back stays in the save and is tried again at the next start. A long railway comes back over a few seconds; `exports['d8-rails']:IsReady()` is `true` when all of it is there.
- `RequireLevelGround` (`true`): enforces solid, level ground underneath placed track pieces.
- `AllowRaisedTrack` (`true`): pieces that continue the end of existing track need no ground below, so ramps stack and lines run over bridges and viaducts. A block in the way still refuses the piece. `false`: they need solid ground too.
- `BarrierRange` (`25.0`): distance (metres) from the locomotive front to toggle crossing barriers from the cab.
- `Crossings`: level crossings that work by themselves (barriers of kind `road`). Lamps and bell `Warn` (`20`) seconds before the train at its real speed and at least `WarnMetres` (`60`) before it, arms down after `Arm` (`5`) seconds, down at the latest `Closed` (`8`) seconds before the train, up `Open` (`3`) seconds after the last wagon. An arm waits for a player or a vehicle under it, and goes up again for a vehicle on the rails. `Power = false`: dead and silent.
- `Electric`: barriers players place and switches work by themselves while they are connected to electricity, else by hand. Connected: a wired power block with power within `Reach` (`4`) metres, such as an electric wire relay or the Railway Switch Control Box. It works with the game's own power, Day8's grid and blocks of mods on either. With power a barrier follows the trains, a switch sets itself for a train that comes out of a branch, and both can be worked from the cab or a control box. Without it a barrier shut by hand stops trains, and the driver has to get out (`RemoteNeedsPower = false`: not).
- `Locomotive` (the shunter) / `Locomotives` (the other two) / `MineCart` / `Wagons` / `Physics`: speeds, mass, traction, braking, fuel consumption (`ammoGasCan`), derailment, and coupling gap. A train goes as fast as the slowest car in it.
- `GunWagon` / `CannonWagon`: how fast and how far they shoot, what a hit does, which ammo they take, and whether they damage blocks.
- `Physics.DerailAccel` (`25.0`): how hard a train may be pushed sideways in a curve before it derails. In the 6 m curves 6 is 21 km/h, 14 is 33 km/h and 25 is 44 km/h. `Physics.Derail = false`: never.
- `Physics.WarnSeconds` (`2.5`): the bar in the cab says TOO FAST with the speed to go down to, before a curve that does not hold the train (40 km/h for the 6 m curves) and before the end of the track, so many seconds before the driver has to brake for it. `0`: not.
- `Derailment`: what happens to a train that leaves the rails. See *When a train leaves the rails*.
- `Physics.DerailKmh` (`81`): a train that goes this fast leaves the rails, on a straight as well. The engine stops pushing at `MaxSpeedKmh` (`80` for every train), so it only happens downhill when nobody brakes; the cab shows TOO FAST just before. Cruise control brakes in time. `0`: never, and no train goes over its top speed. Needs Day8Core 0.7.256; before that it works as `0`.

- `Ownership` (`{ Drive = 'owner', PickUp = 'owner' }`): who may drive a player's locomotive and take up their locomotives and carts. See *Whose train is it*. `'everyone'` turns a check off.

- `Cargo.Access` (`'everyone'`): who may open a player's mine cart, load and unload it, and tip it.
  - `'everyone'`: anybody who stands beside it, as it has always been.
  - `'owner'`: the owner, the friends they named with `/railshare`, and staff.
  - `'party'`: those, and whoever is in the owner's party or an ally of theirs in the game's player list. Allies count while the owner is away too. Needs Day8Core 0.7.223; on an older one it works as `'owner'` and the log says so.

  **On a public server we recommend `'owner'` or `'party'`:** with `'everyone'` any passer-by can empty a cart. A server that already runs keeps its own `config.lua`: add `Cargo = { Access = 'owner' },` to it. Whoever may not open a cart sees whose it is.

## Whose train is it

A locomotive or cart belongs to the player who put it on the track. (Who may open a cart and take its cargo is `Cargo.Access` above.) Only the owner, the friends they share with and staff (admins, and the ace `d8-rails.staff`) can drive it or pick it up; the prompt at the cab door and at the cart says whose it is.

- `/railshare <player>`: that friend may use all your trains and carts, also when you are away. `/railshare` alone lists them, `/railunshare <player>` ends it.
- `/railfree`: the train next to you belongs to nobody from now on (staff: anybody's train). `/railspawn free [cars]` spawns one that is everybody's.

### A train in the way, or an owner who stays away

- **A train across a crossing or on your line:** any player can couple their own locomotive to it and pull it away. Staff stand beside it and type `/railtow`: the whole train leaves the track and its owner gets every car and all cargo back in their bag, at once or when they next join. What does not fit is kept for them: they are told how much that is, and get it with `/railback` once there is room, or when they next join. Only worn tools and weapons are laid at their feet, when they are on foot and have room for them. A burnt-out locomotive is not given back as a whole one: it comes to stand beside the track, where it can be repaired. Where there is no room, as on a line that is all under ground, it comes to stand on open ground within 300 m, and its owner is told where. When there is no such place either, `/railtow` says so and leaves the train as it is; `/railtow away` then takes all of it, and for a burnt-out locomotive the owner gets scrap (`Damage.Scrap`). Of a wrecked wagon only the cargo comes back. `/railtow 12`, or `/railtow 12 away`, tows the train with that number. The fuel in the tank is lost, as when picking a locomotive up. A train without an owner goes to the bag of whoever tows it. Not while somebody drives, loads or unloads it, and not a train of another resource.
- **An owner who does not come back:** `Ownership.AwayDays` (`0`: never) makes the trains and carts of owners who were not on the server for that many days everybody's. The server log names them. The days are counted from the first start with this version. For one train now: `/railfree` beside it.
- `Config.OwnerCheck = { resource, export }` lets a framework let more people in: `exports[resource][export](source, car, 'drive', 'pickup' or 'cargo')` returns `true` or `nil`, and the owner's name to show. The default points at `orp-railways`: railway staff on duty, and whoever the owner lent a depot train to with `/raillend <player>` (`/railunlend` takes it back).

## Building track

Put a track piece (or a Rail Crossing Barrier) in the toolbelt and select it:

- A preview of the piece appears where you aim. It follows the normal block grid: it starts in the middle of the block under the crosshair, on top of it (grass is ignored), and runs down that row of blocks in 45° steps, so a straight run needs one row of flat ground.
- To continue a line, aim at (or just past) its open end, or at the track itself: the preview snaps onto that end, lined up and turned the way the line runs, exactly where the piece will go. Curves, diagonals, ramps and both ends of a switch work the same way. Aiming at open ground away from any end places a free piece on the grid.
- **Left-click** places it and uses up one item. **R** rotates it 45°. **Right-click** takes up the piece you aim at and gives the item back (`RefundOnRemove`).
- Switching to another item hides the preview. Nothing happens while a container, the pause menu or any NUI page is open, or while you sit in a cab. With Day8Core 0.7.192 or newer, clicks in the backpack, map, crafting or radial menu are ignored too.
- A refused placement says why on screen (no solid ground, a named block in the way at its coordinates, too far, missing item).
- **Close a gap** no piece fits (a loop that comes back a few centimetres beside itself): hold a straight or diagonal piece and aim at one of the two open ends. The build bar says CLOSES THE GAP and one piece fills it with a gentle S-bend that joins both ends, up to 9 m long (R switches to the normal way). When the ends overlap or the gap is too short for the sideways step, the bar says to take up a piece first. Taking up the closed gap gives that one piece back.
- **Auto-complete**: aim at an open end with a track piece in hand and press the middle mouse button (or `/railcomplete`). The whole way to another open end within `AutoComplete.MaxLength` (60 m) appears in the world, with what it costs or what you still need. **Left-click confirms**, **right-click cancels**, **R** shows the other ways. It uses curves, straights (the last bit cut to measure) and ramps for a difference in height, goes round blocks and other track where it can, and takes up overlapping pieces at that end when the two ends run past each other. Nothing is laid or used before you confirm.
- Build up by continuing a line: a ramp on the end of a ramp climbs another block, and a straight or curve on its top end runs on at that height, also over air (`AllowRaisedTrack`).

**While a piece sits on a track end, R turns it the other ways it can continue that end** (the build bar shows WAY 1/2): a right curve bends left, a ramp goes down instead of up, a switch is entered from its main line or its branch, a buffer stop faces either way. Straights, diagonals and crossings have one way. A diagonal is a straight piece for 45° headings; to turn 45° use a 45° curve.

## Stations

A station is a platform along straight, level track with a storage that loads and unloads the mine carts standing at it.

1. Craft a **Station Plan** (workbench: 10 paper, 2 forged iron) and hold it. Aim at your track: the outline shows where the station comes, on the side where you stand. `R` puts it on the other side, middle-click takes the next kind. Red: it does not fit, the bar says why.
2. Left-click shows what it costs and what is in the way. Nothing is built before you say **Build**. The plan is not used up. Missing track is laid at the open ends of yours (it is on the list); on flat ground without track all of it is.
3. `/railstation undo` takes your last station away again within 10 minutes, with the track that was laid for it. `/railstation remove` (stand on it) leaves the track. Both put back what stood there and return what was paid; only trees and other things of several blocks do not come back. Land claims count, and a station with goods in it stays.

- **Storage**: `E` at the crates. Put things in and take them out, or load and unload a whole cart at once.
- **Lever**: `E` switches it to load, unload or off. It moves 25 items a second while a train stands there, at most 1000 into each cart, and goes on when you are away. It only touches carts that the player who set it may open (`Cargo.Access`).
- **Name**: `/railstation name <text>`. Stations are on every map that shows the server's marks. `/railstation list` names them.
- The goods are kept by d8-rails, not in the crates: they stay when the crates are broken.
- The lamps and the name on the sign need a Day8Core with `SetLight` and `SetSignText`; without them the lamps stay dark and the sign is blank.

All numbers are in `Config.Stations`.

### A station of your own

In `config.lua`, a small halt with a bench wall:

```lua
Stations = {
    Kinds = {
        my_halt = {
            label = 'Halt', length = 9, slots = 16,
            cost = { { 'resourceWood', 80 }, { 'resourceConcreteMix', 30 } },
            parts = {
                { 'platform', x = 2, width = 3, from = 1, to = 7 },
                { 'ramp', x = 3, width = 2, z = 0, up = 'ahead' },
                { 'ramp', x = 3, width = 2, z = 8, up = 'back' },
                { 'wall', x = 4, from = 3, to = 5, height = 2 },
                { 'sign', x = 3, y = 2, z = 4, at = 'away' },
                { 'storage', x = 3, z = 6, length = 1 },
            },
        },
    },
},
```

`x` is metres to the right of the track (the platform starts at 2; -1 to 1 is for the trains), `y` blocks above the ground, `z` metres along the track from 0. Parts: `platform`, `ramp`, `wall`, `roof` (with `posts = { { x, z } }`), `storage`, `lever`, `crane`, `lamp`, `sign`, `place` (keeps room for something of yours, such as a hopper: `{ 'place', name = 'hopper', x = -5, z = 5, width = 4, length = 5, height = 9 }`), and `blocks` for anything else, drawn in letters:

```lua
{ 'blocks', x = 4, y = 1, z = 1, layers = { { '#.', '##' }, { '#', '#' } }, legend = { ['#'] = 'woodShapes:cube' } }
```

Each layer is a list of rows along the track, each letter one block away from it. `block = '...'` in a part takes another block. A station that is in the way of trains or has loose blocks is refused, and the server log says which part. `freight_stop = false` takes the built-in one away. Another resource does the same with `RegisterStationKind('my_halt', { ... })`.

## A railway in the world itself

On a server that makes its own world, d8-rails can lay a railway into it. It is off by default. In `config.lua`, before the world is made:

```lua
Config.World.Enabled = true
```

One long loop is planned over the bare land: gentle slopes, wide bends, bridges over rivers, tunnels through mountains. The generator then keeps the strip free, lets roads cross it, and puts towns beside the stations. It takes ten seconds to a minute of the time a world needs, a drawn line the least, and nothing while people play. A world that is there already never changes. Everything can be set: how far apart the stations are, how deep a cutting may be, how wide the strip is, how many roads go under the line instead of over it, how many holes the fences have in the wild (`Config.World`, and the lists at the top of the files in `world/`).

Nothing grows on the bed of the rails, and trees, boulders and wrecks stay a few metres away from it, from the platforms and from the level crossings. No tree comes up through a bridge either. `Config.World.Ground` sets it: `Clear = 8` is how wide the bare strip is, `Trees = 4` how many metres beside it are without trees. This needs Day8Core 0.7.255; on an older one only the strip itself is without trees and wrecks.

The ground under the track is grey, like the ballast on it, from near by and from so far away that only the ground is seen. `Surface = 'concrete'` is that grey; `'gravel'` is the sandy gravel of the game, `'asphalt'` is dark. `Floor = 'stone'` is the floor of a tunnel, `'gravel'` and `'asphalt'` are possible too. Both stand in `Config.World.Ground`, count when a world is made, and need Day8Core 0.7.255; an older one lays gravel.

No train crosses a drawn highway on the level, one that a world script lays with `w:road` as kind `highway`. The line comes over it on a viaduct, or goes under it where the road lies high. (The roads of the game's own generator cross on the level, or go under a bridge in a bank.) Where a highway runs so close beside the line that the foot of its bank would lie on the road, the line goes on over a bridge, or the bank gets a steeper side. `Config.World.Underpasses` sets it: `Steep = 0.04` is how steep a ramp may get when nothing flatter fits. A place where nothing fits stands in the log while the world is made: `no room for a viaduct over the highway at x, z`.

Where a road goes over the line on a bridge of its own, the line keeps away from the pillars: `Pillars = 3.4` in the same setting is how many metres lie at least between the middle of the track and the middle of a pillar. The line moves aside for it in an easy bend, a few metres at most; `false` leaves it where it is. Day8Core says where the pillars stand from version 0.7.255 on.

Where a road has cut itself into the land over a tunnel, the tunnel goes so much deeper under it that it keeps its roof, else there would be a hole in the road. Where there is no room for that, the log says so: `no roof on the tunnel under the road at x, z`.

Where a smaller road crosses on the level the rails hardly climb, so the road goes over them without a hump. `Config.World.LevelCrossings.Even = 0.05` is how many metres they may rise or fall between the middle of the road and its edge, `Run = 110` how many metres before and behind it the line takes to be at its own height again. `Even = false` leaves the line as it was planned.

Rivers are crossed at a narrow place and as square as it goes, on a bridge from bank to bank, so the slopes under its ends stay out of the water. `Config.World.Rivers` sets how much the line cares: `Price = 40` finds narrower places and goes further round for them.

### Along lines you draw

The railway can follow your own drawing instead: points in metres, joined to one flowing curve. The first line is the main line, closed or open. Every other line joins it where one of its ends comes near, with three switches in a triangle, so trains get onto it from both directions and leave it to both sides. Stations have a name and a place, and stand at the line they are nearest to.

```lua
Config.World.Lines = {
    lines = {
        { closed = true, points = { { -3500, 0 }, { 0, -2900 }, { 3700, 500 }, { 250, 3250 } } },
        { points = { { 600, 3500 }, { -130, 0 }, { 800, -3100 } } },
    },
    stations = { { name = 'Harbour', x = 250, z = 2830 }, { name = 'Capital', x = -120, z = -2890 } },
}
```

A resource that makes the land can hand them over itself, in a step before `first` (or in `first`, when it starts before d8-rails):

```lua
AddWorldStep('land', function(w)
    w:save('raillines', { lines = { ... }, stations = { ... } })   -- the same form; Config.World.Lines goes before it
end)
```

The line keeps its own bends, slopes, cuttings, tunnels and bridges (`Config.World.MainLine`). Where the drawing cannot be ridden it goes beside it, as little as possible: `Config.World.Drawing.Widths` says how far it may, and the log says how far it went and where. A station gives way to a switch and to a drawn road, so it can stand some hundred metres further along: `Drawing.Away = 40` is how many metres such a road stays from its straight. When a switch or a station stands where the line has to climb over a drawn highway, the line is planned once more with both of them `Drawing.Ramp = 280` metres away from it (`false`: never). No towns are asked for at the stations you name: a drawing has its own. Without `stations` there is one about every `Drawing.Every` metres.

On very large worlds the search stops after `MainLine.Work` places, with the best line so far.

The plan is saved with the world. Any resource can read it, on the server and on the client:

```lua
local rails = GetWorldFile('rails')                 -- nil in a world without a railway
for _, s in ipairs(rails and rails.stations or {}) do print(s.id, s.x, s.y, s.z, s.yaw, s.town) end
```

- `stations`: `{ id, x, y, z, yaw, length, side, town, siding }`. `side` is where the platform goes, 1 right or -1 left of the track; `siding` is the passing loop with its two `switches`. A station that was drawn has its `name`; one on a line that joins the main line has `link = true`.
- `lines`: `{ from, to, length, step, places, stretches, crossings, fences }`. A line that joins the main line has `link = true` instead of the two stations, with the switches it runs between: `begin` and `finish` = `{ junction, connector }`. `places` is `x, y, z, yaw, ...`, one every `step` metres. `stretches` says where it is `ground`, `cutting`, `bank`, `bridge` or `tunnel`. A `bridge` with `water = true` goes over a river or a lake, one with `road = true` is an opening in a low bank, made for a road to go under the line: near one, roads do not cross on the level (`Config.World.Underpasses`). `crossings` are the roads it meets, `fences` the pieces of fence on both sides.
- A stretch of kind `tunnel` has `roofs`: where the ground closes over the line, `{ from, to, first = { x, y, z, yaw }, last = { x, y, z, yaw } }` in metres along the line, for a portal or a lining. The tunnels are dug by Day8Core 0.7.250 and later (`w:dig`).
- `junctions`, with drawn lines: the switches where one line joins another, `{ x, y, z, yaw, hand, radius, angle, line, at }`; `line` and `at` say on which line of the main line and how many metres along it.

At every start the line is laid from that plan as real track: trains ride it, `FindTrack` finds it, and at a station with a passing loop there is a switch at both ends (`E` beside it, the lever block and `/railswitch` throw it; how it lies is kept over a restart). Nobody can take the track up. A player's game only gets the part around them and draws it with less detail further away. This needs a Day8Core with `PlaceTrackLine`; on an older one the line stays bare ground and the log says so. `Config.World.Track` sets it:

```lua
Config.World.Track.Sidings = false                        -- one track everywhere, no switches
Config.World.Track.Throw = false                          -- only scripts and staff throw its switches
Config.World.Track.Detail = { Near = 12, Middle = 40, Far = 160, Solid = 24, Budget = 0.3 } -- for slower computers
Config.World.Track.Bridges.Span = 32                      -- fewer pillars; 0: none
Config.World.Track.Bridges.Clear = 3                      -- metres between a pillar and the edge of a road
Config.World.Track.Bridges.Range = 700                    -- all parts of a bridge from 700 m instead of 1200 m
Config.World.Track.Bridges.Seen = 0                       -- no outlines far away: a bridge ends at Range metres
Config.World.Track.Bridges = false                        -- nothing under the line where it hangs in the air
```

Where the line hangs over a road, a valley or water stands a bridge: a deck with girders, railings and pillars, which keep clear of the road underneath. Players can walk on it. `Config.World.Track.Bridges` has every size and what it is made of; this needs a Day8Core whose `PlaceTrackLine` takes `build`, on an older one the bridges are not there.

A bridge is seen as far as the camera of the game sees: with all its parts from `Range = 1200` metres, and up to `Seen = 3000` metres as one plain shape of its deck, its girders and its pillars. A player gets those shapes of all bridges in the world once, some 80 bytes for 64 m, and together they are two draws. `Seen` needs Day8Core 0.7.257; before that a bridge ends at `Range`.

Where a road crosses the line on the level there is a whole crossing: the road comes up to the rails, baulks lie between them, and there are stop lines, masts with a cross, two red lamps and a bell, arms with their drive and counterweight, a short fence on both sides and warning signs at 80 and 160 metres. All of it has stood outside for years: rust, chipped paint, dirt, and here and there an arm that is torn off, a mast that was run into, a sign with holes. Which ones is up to the place where they stand, so every player sees the same. The lanes, a cycle path and a pavement each have an arm of their own length. It fits a road at any angle: every arm stands square to its road and `Clear` metres from the track. On a road of two lanes the arm in front of you comes down first; the one behind the rails, where you drive off, comes down last and never while a car is still between them. A dirt track gets a cross and one sign. A road that is drawn keeps the ground it has: only its last metres come up to the rails. A gravel road over hills gets a ramp that is long enough to climb no more than `Steep = 0.08` a metre, at most `Longest = 60` metres long; it stops before a town, another road, water and the bank of a line. `Config.World.LevelCrossings` has the sizes, `Config.Crossings` the seconds:

```lua
Config.World.LevelCrossings.Signs = { 100 }               -- one sign, at 100 m
Config.World.LevelCrossings.Look.Planks = 'concrete'
Config.World.LevelCrossings.ExitArms = 0                  -- arms only in front of who comes
Config.Railside.Far = 160                                 -- for slower computers: things beside the track are gone sooner
Config.Railside.Broken = 0                                -- everything whole; 0.15: about one in seven is broken
```

The layout is saved with the world as `railcrossings`, for other resources: `GetWorldFile('railcrossings').crossings` has for each `{ x, y, z, yaw, heading, angle, kind, arms, things, stops, road }`. `yaw` is the direction of the track, `heading` that of the road, `road` its middle line up to the rails (`x, y, z, ...`), `arms` the place and length of every arm (`mx, my, mz` is where its mast stands), `stops` the stop lines in metres along and beside the road. The kinds of `w:road` that are known are `provincial`, `village` and `highway`; add your own in `W.LevelCrossings.Profiles` at the top of `world/roadcross.lua`.

Along the line stand signals, posts with the distance, boards before level crossings, telegraph poles with wires, relay cabinets, buffer stops and the fences. Every station has a platform with lamps, benches, a shelter and a clock that shows the time of the world. `Config.World.Dressing` sets each of them and is read when the world is made; `Config.Railside` says how much a game shows. From Day8Core 0.7.255 the game itself puts down what only stands there (`PlaceProps`), so riding past thousands of posts and fences costs next to nothing; with an older one the script does it. A signal is red while a train is in the station or on the switches behind it; it tells, it does not stop a train. Your own script hears of it:

```lua
AddEventHandler('d8-rails:signalChanged', function(guard, red)
    print('signal group ' .. guard .. ' is ' .. (red and 'red' or 'green'))
end)
```

A tunnel has a concrete portal at both ends, with walls along the cutting in front of it, and a smooth lining inside that bends with the track. `Config.World.Track.Tunnels` sets it: `Ribs = 0` leaves the ribs out, `Tunnels = false` leaves bare rock.

For other resources, on the server:

```lua
AddEventHandler('d8-rails:worldRailwayReady', function(metres, stations) print(metres, stations) end)
local line = exports['d8-rails']:GetWorldRailway()        -- nil as long as there is none
for _, s in ipairs(line.stations) do print(s.id, s.position, s.yaw, s.length, #s.switches) end
exports['d8-rails']:SetManagedSwitch(line.switches[1].id, 2) -- 1 straight on, 2 into the loop
print(exports['d8-rails']:IsWorldTrack(pieceId))
```

Stations that were drawn have their `name` here too, and the switches where two lines join have `junction`, their number in the plan's `junctions`.

## Locomotive and mine cart

Hold the **Diesel Shunter Locomotive** or **Mine Cart** item and aim at a placed track. A preview shows where it stands: its front at the crosshair, facing the way you look along the track, the rest of it behind toward you. Left-click puts it on the rails and uses up the item; the build bar says why when it does not fit (a locomotive needs 8.2 m of track behind the aim point, a mine cart 3.6 m). Right-click on a standing, unmanned car (with the item or an empty hand) picks it up again; a loaded mine cart has to be emptied first, coupled cars uncoupled first. `/railpickup` does the same for the nearest car.

Then `F` at the cab enters the locomotive, `Space` releases the handbrake and `W`/`S` drive. Cars that bump into each other at walking pace (up to `Physics.AutoCoupleKmh`, 8 km/h) couple by themselves; `/railcouple` (or `K`) couples them by hand. Stand at a coupling and press `K` to take the train apart there; the part nobody drives gets the handbrake. Coupled locomotives share their fuel, and each takes an equal share along when they part. A train cannot run off the end of the line: it stops at the last bit of track ("End of the track").

### In the cab

The bar at the bottom shows speed, throttle, brake, fuel and how much of the locomotive is whole. When the train is too fast for what comes, a narrow curve or the end of the track, it says TOO FAST with the speed to go down to, in time to brake for it (`Physics.WarnSeconds`).

`V` switches between the camera outside, which turns around the locomotive, and first person at the driver's place. In a bend the view turns along with the train and you can look around freely. The driver stands at the controls with both hands on the levers, for everyone near, so there is nothing in hand and no crosshair while driving. `Config.CabView` sets it:

- `Eye` (`{ x = 0.24, y = 0.05, z = 0.26, pitch = 2 }`): the eyes in first person, in metres right, up and forward of the driver's place, and how many degrees down they look at the start.
- `Camera` (`{ distance = 10, height = 1.6, pitch = 16, child = 'Cam_3P' }`): the camera outside. `false`: the game's own third person camera.
- `Hands` (`false`): `true` lets the driver keep and use what they hold. The players around see the same: nothing in hand, or the item.
- `DriverPose` (`true`): the driver's hands on the levers. An emote takes its place, and when that is over the hands go back.

A `config.lua` without this section uses these values, and so does one with a value that cannot be used (the player's log says which). A Day8Core from before these views (up to 0.7.216) keeps its own camera in the cab, and without the clip `day8:train.json#train_drive` the driver just stands there. With Day8Core 0.7.217 other players still see the item in the driver's hand, and after an emote the pose comes back the next time the driver gets in.

### Looking at a train

Look at a locomotive or mine cart within about 5 m and the game's own interaction prompt says what you can do with it, with your keys: `[F] Drive Diesel Shunter Locomotive` (with `out of fuel` when the tank is empty), `[E] Refuel (40%)` when it is not full, `[E] Open Mine Cart storage`, `[F] Sit in Armored Passenger Coach (6/6 free)`, `[F] Man turret`, `[K] Uncouple` when you stand at the coupling between two cars, `[K] Couple` when another car stands close enough, `[E] Put back on the track` at a derailed train, `[RMB] Pick up` when it may be picked up and your hand can (empty, or a rail car item). When you cannot drive it, it says why: `occupied`, or the reason the drive check gives.

`Config.DriveCheck = { resource, export }` lets a framework decide who may drive (a licence, a job): d8-rails calls `exports[resource][export](source, trainId)`, which returns `true`, or `false` and the reason. It is asked for the prompt and again when entering the cab. The default points at `orp-railways`' `CanDriveTrain`; while that resource or export is not there, everyone may drive.

### Collisions (`Config.Collision`)

On by default. A moving train or cart (from `MinSpeedKmh`, 3 km/h) hits what stands on the track in front of its leading end, within `HalfWidth` (1.6 m) of the centre line:

- **Zombies and animals** are run over: `speed x DamagePerKmh x ZombieDamageScale` (30 km/h = 240), thrown ahead and off the track as a ragdoll from `RagdollKmh` (`ThrowForward`, `ThrowAside`, `ThrowUp`), and from `GoreKmh` (25 km/h) they lose limbs, at most `GoreLimbs`. `Gore = false` keeps them whole and without blood. The driver gets the kill, with `KillXp` of the experience. This needs Day8Core 0.7.246 (`DamageEntity`); on older cores they are only pushed aside.
- **Players** take `PlayerDamageScale` of it (30 km/h = 60) as bashing damage, are knocked over from `RagdollKmh` (8 km/h) and pushed aside. Players kept safe or held by a resource (`SetPlayerSafe`, `SetPlayerHeld`) are never hit; with `RespectPvP` and the game's Player Killing set to No Killing they are pushed but not hurt. The driver and the hit player are told.
- **Vehicles** take `VehicleDamageScale` of it (health never below 1), are pushed, and stop the train for `VehicleStopMs` (`StopOnVehicle`).

One zombie, animal or player on the track does not slow a train down, a crowd does: from `SlowFrom` of them within `SlowWithinMs` on it brakes, harder the more there are (`SlowOnHit` at most, for `HitBrakeMs`; `SlowFrom = 0`: never). A vehicle stops it (`StopOnVehicle`), whatever the driver does. Other resources hear `d8-rails:trainHit(trainId, kind, id, kmh, damage, died, car)` (`died` for zombies and animals; `car`: which car did it, when it slides beside its rails). `Collision.Enabled = false` (or `Zombies`/`Animals`/`Players`/`Vehicles = false`) turns it off.

### When a train leaves the rails (`Config.Derailment`)

From `Physics.DerailKmh` (81 km/h, downhill when nobody brakes), or too fast through a curve, the cars leave the track. They slide on beside it with sparks, dust and a lot of noise, to the outside of a curve, zigzag, lean over and come to rest: some 50 m further from 80 km/h, a quarter of that from 40. Now and then one falls on its side. On a bridge the railing holds a car that brushes along it; one that comes at it hard goes through and falls. Everybody sees the cars go and lie in the same places, also who comes later, and they stay there until somebody puts the train back: `[E] Put back on the track` at any of its cars, or `/rerail`.

- `SlideMetres` (`50`): how far a car slides from 80 km/h, at most 150. `RailingKj` (`45`): what the railing of a bridge holds.
- **Who sits or stands on it** is thrown about: `HurtPerKmh` (`0.8`) damage for every km/h over `HurtFromKmh` (`20`), so 48 at 80 km/h, and again for every blow to their own car that is harder than that, such as a fall off a bridge. Never more than `MaxHurt` (`90`) together. `HurtPerKmh = 0`: nobody gets hurt. Players kept safe or held by a resource never are.
- **Who is in the way** is hit as by any moving train (*Collisions*), and the car that hits them is the one that wears. `Hits = false`: not.
- `F` gets you out where you can stand: at the door, next to the car, or on top of it when it lies on its side. The same happens to somebody who goes down inside.
- `Sounds`, `Sparks`, `Dust`, `Splinters` and `Shake` (how much the view shakes) can each be off (`false`, `0`). `Sparks`, `Dust` and `Splinters` also take the name of another effect of the game (`GetGameParticles()` lists them).

This needs Day8Core 0.7.257. Before that, and with `Derailment.Enabled = false`, the train stands still at once where it left the rails. It costs nothing while no train slides, and a wreck at rest costs nothing either. After a restart of the server or of this resource the train stands on its rails again.

Other resources hear the core's `trainDerailed(trainId, kmh)`, then `d8-rails:derailHurt(trainId, source, damage, kmh)` for everybody who got hurt, and `d8-rails:derailedAtRest(trainId)` when it lies still. Day8Core tells where the cars are:

```lua
-- a call for the rescue team, with the place of the wreck
AddEventHandler('d8-rails:derailedAtRest', function(trainId)
    local pos, heading, pitch, roll = GetTrainCarPosition(trainId, 1)
    local down = math.abs(roll) > 60 and ', the engine lies on its side' or ''
    SendChatMessage(-1, ('A train lies beside the track near %d, %d%s.'):format(pos.x, pos.z, down))
end)
```

`B` build mode still works for admins and testing: it cycles through every piece (`/railnext`, `/railprev`) and places with left-click or `/railplace`.

Holding a piece needs Day8Core with `GetActiveItemState` / `activeItemChanged` and `GetAimTarget` (0.7.190 has them). On older cores, use `B` build mode.

Weapons, tools and other items with quality keep it in a mine cart: each quality has its own slot, and the list shows it (`Q3`). Items with mods on them are never loaded. With Day8Core 0.7.218 or newer (server and player) wear is kept as well, what repairs took of the maximum included: the list shows what is left (`Q3 · 41%`), and items with different wear do not share a slot. With an older one an item comes out undamaged.

Cargo in a mine cart survives a restart or a crash and is never doubled by one. The game saves what players carry only every 30 seconds, so what was loaded in the last half minute before a crash is not in the cart afterwards, and unloading takes two seconds: the cargo leaves the save before the player gets it.

### Damage, breakdowns and repairs (`Config.Damage`)

On by default; `Damage.Enabled = false` switches all of it off, and then nothing of it runs: there is no recipe for the plough either (who has one keeps it), and nothing is laid on the line of a new world.

Damage to trains needs Day8Core 0.7.258: on an older one a train that waits where two tracks cross is damaged again and again. Update the core first, or set `Damage.ToTrain = false` until then. The log of the server says so as well.

**What stands on the track.** A train breaks what it can: `speed x BlockDamagePerKmh` for a train of 20 t, more for a heavy one. A car wreck, a fence or a tree flies apart and slows the train down a little; a boulder, a wall of concrete or steel stops it hard (`Hard` says how much stronger than its health a material is). A plate that lies flat between the rails is lower than they are, so trains go over it and leave it whole: lay a crossing of your own with them (`Flat` names the shapes). It goes through grass, bushes and crops as everybody does: they stay, and an overgrown track costs the server no more than a clean one. What it breaks takes a share of its force until it has slowed down, so a wall several blocks thick holds a train that a single one would not. What stands in a land claim, a protected area or at a trader stays whole: the train stops in front of it, without damage (`RespectClaims`). The track itself, its bed, bridges, tunnels and platforms are never damaged, and a door or gate over the track is left alone. This needs a Day8Core with `GetTrainObstacles`; with an older one trains go through blocks, as before.

**Health.** Every car has its own (`MaxHealth` for locomotives, `CarHealth` for the others, `PerModel` per kind), and keeps it when trains are coupled or parted and over a restart. Running into another train, the end of the track or a block that holds costs `TrainDamagePerKmh` (`20`) for each km/h over `SafeKmh`, a vehicle half of that; what it breaks costs a quarter of what that block can take. Derailing costs health too. Only a locomotive smokes and burns.

| Health of the locomotive | What happens |
|---|---|
| 60 % and more | nothing |
| below 60 % | grey smoke, 80 % of its power |
| below 30 % | black smoke, half its power, and the engine stalls now and then |
| below 10 % | the engine is off |
| 0 % | fire for `FireSeconds`, then it explodes: the more fuel, the bigger. With an empty tank it only burns out. |

**A derailment** (*When a train leaves the rails*) wears every car: `Derailment.Percent` (`0.6`) of its health for each km/h over `SafeKmh` it went, and `Derailment.BlowPercent` (`0.8`) for each km/h over it of a hard blow to that one car, such as falling over or hitting a wall. At 81 km/h a locomotive keeps about half and needs repairs; one that falls off a high bridge is nearly lost, or burns and explodes where it lies. It can be repaired there, with the tool in the hand, and put back with empty hands. `0` for both: a derailment costs nothing.

A burnt-out car stays where it is, and on the track it can still be pushed and towed. What was in a wrecked wagon can be taken out. After `WreckMinutes` a locomotive is put beside the track, at the nearest place with room for it: not on a bridge, in a cutting, at a station, on another track or on the road of a level crossing. When there is none along the whole line, it is the nearest open ground within 300 m, while somebody is near: not on a road, in somebody's land claim or against a house. One that left its rails stays where it lies, unless that is on such a road. Both repair kits bring it back there, and it stays of its owner, also when somebody else repairs it. A wagon is taken away once it is empty. All of this waits while the train moves, is driven or is being loaded. The locomotive of a depot of another resource (`managed`) is only taken off the track: its depot has it again. On a server without player killing the explosion does not hurt players. A parked train, one that stands still with nobody at the controls, takes no damage unless `WhenParked = true`.

**Repairs.** Hold a repair tool and press Use at the car: each time one forged iron for 5 % of its health, up to `ToolMaxPercent` (60). The rest takes a **Locomotive Engine Repair Kit** (wagons: a **Running-Gear Repair Kit**), a burnt-out car both. At a station each iron does twice as much (`Repair.AtStation`). `Repair.Count = 0`: repairs with the tool cost nothing. When somebody else was first, what you gave for it comes back. A car can be picked up when at least `Repair.PickupPercent` (90) of its health is left, and comes out of the bag as new; with `Repair.Kit = false` what the tool can reach is enough. A wreck never can. The bar in the cab and the prompt at the car show how much of it is whole.

**The plough** (`d8railPlough`, workbench). Hold it and press Use at a locomotive to fit it on its front; `/railplough` beside the locomotive takes it off again. When the locomotive is towed, or its depot takes it away, the plough goes back to who put it on, at once or when they next join (`/railback` when their bag was full). So does the plough on a locomotive that is not saved, such as one of a depot, when the server restarts or crashes. A burnt-out locomotive that is put beside the track keeps its plough until it is repaired. With its front ahead a train then breaks blocks harder (`Plough.Force`, 1.5) and takes less of the damage (`Plough.Damage`, 0.3) from what stands on the track: blocks, zombies, animals and vehicles. It does not help against another train.

**Things on the line of a new world.** `World.Obstacles = 'few'` or `'many'` leaves a car wreck, rubbish or (many) a boulder on the track now and then, never on a bridge, in a tunnel or near a station or a road. `'none'` is the standard.

**From another resource.** `Config.DamageCheck = { resource = 'my-server', export = 'TrainBlow' }` names an export that is asked about every blow:

```lua
-- no damage at our own depot, half of it for everybody else
exports('TrainBlow', function(trainId, car, amount, cause, driver)
    if isAtDepot(trainId) then return false end
    return amount / 2
end)

-- a mechanic repairs 1000 health
exports['d8-rails']:RepairTrain(trainId, 1000)

AddEventHandler('d8-rails:trainDisabled', function(trainId, car)
    -- call for help
end)
```

## What you hear and see

Everyone near a train gets the same, also who comes later: the engine starts, idles, works harder with the throttle and stops when the driver leaves or the tank is empty; the wheels roll, the brakes squeal, the horn, couplings, crashes and derailments sound where they happen, and a car that slides beside its rails grinds over the ground. The exhaust smokes, thicker under load. `L` switches the lamps of the whole train: all of them glow, the head lamps at both ends light up the track, and of the cars nearest to a player (`Config.Effects.LitCars`, 3) every lamp lights up what is around it, inside too. The sounds are made for this resource and follow the player's ambient volume; `Config.Effects` turns sounds or smoke off or down.

## Controls

All bindings can be rebound in the Day8 key settings (keyboard + controller supported):

| Action | Keyboard | Controller |
|---|---|---|
| Enter / exit locomotive cab | `F` | `Y` |
| Throttle | `W` | `RT` |
| Brake | `S` | `LT` |
| Reverse (or rotate the piece being placed 45°) | `R` | `D-Pad Down` |
| Handbrake | `Space` | `RB` |
| Cruise control (15 km/h default) | `C` | `LB` |
| Horn | `H` | `LS` |
| Headlights & cab lamp | `L` | `D-Pad Up` |
| Toggle crossing barrier (within 25 m) | `G` | `D-Pad Right` |
| Toggle cab camera (3rd / 1st person) | `V` | `RS` |
| Couple adjacent rail cars (only within 15 m of a rail car) | `K` | `D-Pad Left` |
| Place the track piece in hand / build mode piece | `Left mouse` | — |
| Remove the track piece aimed at (track item in hand) | `Right mouse` | — |
| Toggle track build mode | `B` | — |

### Commands

- **Trains**: `/railcart` (puts a mine cart on the track), `/railcouple`, `/railuncouple [afterCar]`, `/railrefuel`, `/railstorage`, `/railpickup`, `/railride` and `/railseat` (get in as a passenger, another seat), `/railturret` (man the turret of a weapon wagon), `/railplough` (fits a plough or takes it off), `/rerail` (puts a train back on the track)
- **What is yours**: `/railshare [player]`, `/railunshare <player>`, `/railfree`, `/railback`
- **Track**: `/railcomplete`, `/railbuild [prefab]`, `/railplace`, `/railnext`, `/railprev`, `/railrot`, `/railsnap`, `/railremove`
- **Stations**: `/railstation undo|remove|name <text>|list`
- **Staff (admins and the ace `d8-rails.staff`)**: `/railtow [train] [away]`
- **Admin (restricted)**: `/railspawn [shunter] [minecart]`, `/railswitch <pieceId> [branch]`, `/railcrossing <number|near|all> [seconds]` (closes a level crossing without a train), `/railderail [train]` (the train you drive, or the one with this number, leaves its rails as it goes now; Day8Core 0.7.257), `/railwreck [rusted|noaxle|derailed]`, `/railwreck remove` (the nearest wreck within 10 m)

## Crafting & Locomotive Wrecks

- **Track pieces, switches, crossing barrier, buffer stop, station post, switch box, mine cart, and repair kits** are crafted at the **Workbench** in progression order (forged iron + wood -> mechanical/electrical parts -> forged steel).
- **Locomotive wrecks** (`Wreck_Loco_Rusted`, `Wreck_Loco_NoAxle`, `Wreck_Loco_Derailed`) can be placed via `Config.Wrecks` or `/railwreck`. Hold Use (`E`) at a wreck while carrying both a **Locomotive Engine Repair Kit** (`d8railKitEngine`) and a **Locomotive Running-Gear Repair Kit** (`d8railKitRunningGear`) to restore it into a drivable diesel shunter.
- **The first locomotive** needs no admin: once a player has laid 24 metres of connected track themselves, an old locomotive lies beside it, on a flat, open spot of about 4 by 10 metres near the middle of the line. Once per player. Both repair kits get it running; only that player, the friends they share with and staff can repair it. `FirstWreck = { Enabled = 'new', TrackMetres = 24, Model = 'Wreck_Loco_Rusted' }`: `'new'` is only for servers that had no locomotive when this version first started, with an empty `Wrecks` list and without `orp-railways`; `true` is always, `false` never.
- **Fuel**: `Locomotive.TankMinutes` (`90`) is how many minutes a full tank lasts at normal speed; the starting fuel of a new locomotive (a quarter tank) is about 22 minutes. The panel in the cab shows the time left at your pace. A `config.lua` from before this setting gets it by itself.
- **Refueling**: Use `/railrefuel` in the cab or beside a locomotive with `ammoGasCan` in your inventory.
- **Mine cart storage**: Walk up to a mine cart and press Use (`E`) or run `/railstorage` to deposit/withdraw items. Who may is up to `Cargo.Access`. Stored cargo weight is applied to the train physics via `SetTrainCargo`.

## Exports for Frameworks (e.g. `orp-railways`)

Other resources can call `exports['d8-rails']:<Name>(...)`:

| Export | Description |
|---|---|
| `GetTrackDefinitions()` | Returns registered track piece definitions (`prefab`, `item`, `label`, `kind`, `model`, `branches`, `length`). |
| `GetCarDefinitions()` | Returns the registered rail car definitions, by type (`shunter`, `minecart`, ...). |
| `GetPiecesData()` | Returns decoded `data/pieces.json` table. |
| `SpawnManagedTrain(consist, trackPos, options)` | Spawns a train, initializes fuel & mine cart storage, and persists it (unless `options.persist == false`). Returns `trainId, err`. When a train with the same cars already stands with its front there, returns that one: `trainId, nil, true` (`options.reuse = false` always spawns a new one). Players cannot pick its cars up as items, also not after coupling and uncoupling, unless `options.managed = false`. |
| `DeleteManagedTrain(trainId)` | Unseats any driver, cleans up state, and removes the train. |
| `GetTrainState(trainId)` | Returns `GetTrain(trainId)` enriched with `fuel`, `maxFuel`, `lights`, `driver`, and `meta`. |
| `SetTrainFuel(trainId, amount)` / `GetTrainFuel(trainId)` | Sets or reads locomotive fuel (`fuel, maxFuel`). |
| `GetTrainHealth(trainId, car)` | Health and most health of a car; without `car` the first locomotive. |
| `SetTrainHealth(trainId, health, car)` | Sets it; `0` destroys the car. `true`, or `false`. |
| `SetTrainPlough(trainId, fitted, car)` | Puts a plough on a locomotive or takes it off, without the item. |
| `IsTrainDamageOn()` | Whether trains have health here (`Damage.Enabled` and `Damage.ToTrain`). |
| `GetLineObstacles()` | The places on the line of the world where something lies on purpose: `{ x, y, z, name }`. |
| `DamageTrain(trainId, amount, { cause, by, car })` / `RepairTrain(trainId, amount, car, source)` | Hurts or repairs a car (without `amount`: makes it whole). The health after it, or `nil, reason`. |
| `GetTrainDriver(trainId)` | Returns the current driver's server `source` or `nil`. |
| `GetCartStorage(trainId, carIndex)` / `SetCartStorage(trainId, carIndex, items)` | Reads or replaces a mine cart's stored item list and updates `SetTrainCargo`. |
| `PlaceManagedTrack(prefab, pos, yaw, options)` / `RemoveManagedTrack(pieceId)` | Places or removes a persisted track piece (with optional ground check and snapping). When the same piece already lies there (or, with `attach`, is already joined to that end), returns that one: `pieceId, nil, true`. `options.persist = false` keeps the piece out of the save (track laid for a while, gone after a restart). |
| `GetStorageByKey(key)` | What is in the storage a cart got with `options.storageKeys` of `SpawnManagedTrain` (`{ false, 'my-resource:7:2' }`: a fixed name per car, `false` for a car without one). The cargo waits under that name while the train is away, also over a restart: spawn the train again with the same names and it is in the carts. Items with `save = false` (`SetCartStorage`) are not kept over a restart and players cannot unload them. |
| `CloseTrackGap(pos, options)` | Closes the gap at the open track end nearest to `pos` (within 1 m) with pieces made to measure, as a player does with a straight piece. `options`: `persist` (`false`: not saved), `owner`, `checkGround` (`false`: do not look for blocks in the way). Returns the piece ids, or `nil, reason`. |
| `CompleteTrack(from, to, options)` | Lays the whole way from the open end nearest to `from` to the one nearest to `to` (within 1.5 m; `nil`: the best open end within reach): curves, straights, ramps. No player, no items. `options`: as above, plus `maxLength` (metres, `AutoComplete.MaxLength`) and `takeUp` (`true`: may take up overlapping pieces at `from`). Returns the piece ids and `{ length }`, or `nil, reason`; nothing stays when it fails. Take the pieces of both exports up again with `RemoveManagedTrack(id)` for each id. |
| `GetTrainCars(trainId)` | The cars front to rear: `{ id, index, type, loco, owner, persist, managed, meta }`. The `id` stays with the car when trains join and split; `meta` is what it was spawned with. |
| `SetCarInfo(carId, info)` | Changes `owner`, `persist`, `managed` or `meta` (`false` clears it) of one car. |
| `RemoveManagedCars(carIds)` | Takes these cars out of the world, whatever train they are in; the cars they were coupled to stay, on the handbrake. A plough that a player put on one goes back to them; so it does with `DeleteManagedTrain`. |
| `SetManagedSwitch(pieceId, branch)` | Throws a switch and updates persistence & interaction prompts. |
| `SpawnManagedBarrier(pos, yaw, options)` / `RemoveManagedBarrier(barrierId)` / `ToggleBarrier(barrierId, closed)` | Manages crossing barriers and their track markers. A barrier already on that side of the crossing is returned instead: `barrierId, nil, true`. `options.persist = false` keeps it out of the save. |
| `GetCrossings()` | The level crossings: `{ { id, name, position, state, seconds, power, barriers } }`. `state` is `open`, `warning`, `closing` or `closed`; `seconds` is how long until the next train, `nil` when none comes. A crossing of the world itself has an `id` below 0, no `barriers`, and `arms` and `down`: how many it has and how many are down. |
| `SetCrossingPower(id, on)` | Says whether a crossing has power; `nil` looks at the network again. Kept until the resource restarts. |
| `CloseCrossing(id, seconds)` | Closes a level crossing without a train: lamps and bell, then the arms, never on somebody who is under one. `0` opens it again. `false` when there is no such crossing. |
| `SetSwitchPower(pieceId, on)` / `IsSwitchPowered(pieceId)` | The same for a switch. For electricity Day8 cannot see: `true` or `false` says so, `nil` looks at the network again. |
| `SpawnWreck(wreckDef)` / `RemoveWreck(wreckId)` | Spawns or removes a repairable locomotive wreck. |
| `SaveAll()` | Immediately flushes all dirty KVP persistence buckets. |

Stations:

| Export | Description |
|---|---|
| `GetStations()` / `GetStation(id)` / `GetStationAt(pos, reach)` | `{ id, name, kind, label, owner, lever, pos, yaw, length, places, ... }` of all, one, or the one at a place. `places.hopper = { from, to }`: the corners of the room the freight stop keeps for a hopper, across the track. |
| `GetStationKinds()` / `RegisterStationKind(name, def)` | The kinds there are; adds one (`true`, or `false, reason`). |
| `BuildStation(kind, pos, yaw, { name, owner, by, tag })` | Starts building with its middle at `pos` and the platform on the right. `true`, or `false, reason`; then `stationBuilt` or `stationRefused` comes with your `tag`. `by`: the player whose land claims count. |
| `RemoveStation(id)` / `SetStationName(id, name)` / `SetStationLever(id, 'off'/'load'/'unload')` | `true`, or `false, reason`. |
| `GetStationGoods(id)` / `AddStationGoods(id, { name, count })` / `TakeStationGoods(id, name, count)` | What lies there; the last two return how many went. |
| `GetStationCarts(id)` | The cars at the platform now: `{ train, car, id, type, items }`. |

### Server Events Emitted

- `d8-rails:stationBuilt(id, station, source, tag)`, `d8-rails:stationRefused(reason, tag)`, `d8-rails:stationRemoved(id, name, source)`, `d8-rails:stationRenamed(id, name)`, `d8-rails:stationLever(id, mode)`
- `d8-rails:trainAtStation(trainId, id)`, `d8-rails:trainLeftStation(trainId, id)`
- `d8-rails:goodsMoved(id, carId, 'load'/'unload', count, { [item] = count })`

- `d8-rails:crossingClosing(id, seconds, trainId)`: a level crossing begins to warn, the train is there in `seconds`; `d8-rails:crossingOpened(id)`: it is free again
- `d8-rails:switchSetItself(pieceId, branch, trainId)`: a switch with power set itself for a train
- `d8-rails:trainSpawned(trainId, consist, options)`
- `d8-rails:trainDeleted(trainId)`
- `d8-rails:driverEntered(source, trainId)`
- `d8-rails:driverExited(source, trainId)`
- `d8-rails:passengerEntered(source, trainId, carIndex, seat)` and `d8-rails:passengerExited(source, trainId, carIndex)`; the same for who mans a turret: `d8-rails:gunnerEntered(source, trainId, carIndex)`, `d8-rails:gunnerExited(source, trainId, carIndex)`
- `d8-rails:trainDamaged(trainId, car, amount, health, maxHealth, cause, driver)`: `cause` is `block`, `train`, `track`, `derailed`, `vehicle`, `zombie`, `animal`, `explosion` or what a script said
- `d8-rails:trainDisabled(trainId, car)`: the engine gave out; `d8-rails:trainDestroyed(trainId, car, driver)`; `d8-rails:trainRepaired(trainId, car, health, maxHealth, source, gained)`: `source` is the player who did it, if one did
- `d8-rails:obstaclePlaced(pos, name)`: something was laid on the line on purpose (`World.Obstacles`)
- `d8-rails:trainHitBlock(trainId, block, kmh, broken)`: `block` has `x`, `y`, `z` and `name`
- `d8-rails:wreckRepaired(source, wreckId, trainId)`
- `d8-rails:trackPlaced(source, pieceId, prefab, pos, yaw)`
- `d8-rails:trackRemoved(source, pieceId, prefab)`
- `d8-rails:trainHit(trainId, kind, id, kmh, damage, died, car)`: a train hit somebody; `car`: the number of the car that did it when it slides beside its rails, `nil` for a train on its rails (the car that goes first)
- `d8-rails:derailHurt(trainId, source, damage, kmh)`: somebody in or on a train that left the rails got hurt; `d8-rails:derailedAtRest(trainId)`: it lies still

## Assets & Licence

See [resources/d8-rails/ASSETS.md](resources/d8-rails/ASSETS.md), [resources/d8-rails/CREDITS.md](resources/d8-rails/CREDITS.md), and [LICENSE](LICENSE).
