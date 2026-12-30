-- d8-rails: standalone buildable railway resource for 7 Days to Die 3.5 on Day8Core (0.7.258+)
name 'd8-rails'
version '0.7.2'
author 'Steel Hull Studio'
description 'Buildable railway with locomotives, cargo wagons, passenger coaches, observation caboose, weapon wagons, switches, crossing barriers and repairable wrecks'
game_version '3.5'

config 'config.lua'
ui_page 'html/index.html'

files {
    'data/*.unity3d',
    'data/pieces.json',
    'data/railside.glb',
    'icons/*.png',
    'audio/*.ogg',
    'html/index.html',
    'html/style.css',
    'html/app.js',
}

content_scripts { 'content/*.lua' }
shared_scripts { 'shared/*.lua' }
server_scripts {
    'server/main.lua',
    'server/save.lua',
    'server/points.lua',
    'server/economy.lua',
    'server/building.lua',
    'server/bridges.lua',
    'server/worldline.lua',
    'server/roadcross.lua',
    'server/tunnels.lua',
    'server/platforms.lua',
    'server/signals.lua',
    'server/autocomplete.lua',
    'server/barriers.lua',
    'server/power.lua',
    'server/crossings.lua',
    'server/trains.lua',
    'server/storage.lua',
    'server/stations.lua',
    'server/freight.lua',
    'server/cars.lua',
    'server/owners.lua',
    'server/wrecks.lua',
    'server/firstwreck.lua',
    'server/tow.lua',
    'server/collision.lua',
    'server/damage.lua',
    'server/obstacles.lua',
    'server/lineobstacles.lua',
    'server/derail.lua',
    'server/ahead.lua',
    'server/look.lua',
    'server/passengers.lua',
    'server/turrets.lua',
    'server/drivers.lua',
    'server/fx.lua',
}
-- a railway in worlds the server makes itself (Config.World); needs a Day8Core that knows world scripts, others skip it
world_scripts {
    'world/network.lua',
    'world/mainline.lua',
    'world/drawn.lua',
    'world/joins.lua',
    'world/sidings.lua',
    'world/rivers.lua',
    'world/underpasses.lua',
    'world/pillars.lua',
    'world/fences.lua',
    'world/crossings.lua',
    'world/rails.lua',
    'world/roadcross.lua',
    'world/railside.lua',
}

-- Its card on the World generator tab of the Day8 Launcher: switched on there, the world gets its railway
-- (d8-rails.World.Enabled true in day8.cfg). A Day8Core that does not know world_generator keeps it as metadata.
world_generator {
    title = 'd8-rails',
    about = 'Lays a railway through the world, with stations and towns beside them, bridges and tunnels.',
    switch = 'World.Enabled',
    kind = 'railway',
    options = {
        { set = 'World.MainLine.Every', label = 'Metres between stations', number = 1900, min = 800, max = 4000 },
        { set = 'World.MainLine.Place', label = 'Middle (0) or near the shore (1)', number = 0.62, min = 0, max = 1 },
        { set = 'World.Siding.Enabled', label = 'Second track at stations', switch = true },
        { set = 'World.Underpasses.Enabled', label = 'Roads under the line', switch = true },
        { set = 'World.Fences.Enabled', label = 'Fences along the line', switch = true },
        { set = 'World.Track.Throw', label = 'Players can throw switches', switch = true },
        { set = 'World.Track.Bridges.Deck', label = 'Bridge deck', choice = { 'concrete', 'metal', 'wood' }, value = 'concrete' },
    },
}
client_scripts {
    'client/hud.lua',
    'client/effects.lua',
    'client/derail.lua',
    'client/crossings.lua',
    'client/railside.lua',
    'client/damage.lua',
    'client/stations.lua',
    'client/turrets.lua',
    'client/back.lua',
    'client/main.lua',
}
