-- d8-rails: standalone buildable railway resource for 7 Days to Die 3.5 on Day8Core (0.7.152+)
name 'd8-rails'
version '0.1.29'
author 'Steel Hull Studio'
description 'Buildable railway with a diesel shunting locomotive, mine cart storage, switches, crossing barriers and repairable wrecks'
game_version '3.5'

config 'config.lua'
ui_page 'html/index.html'

files {
    'data/*.unity3d',
    'data/pieces.json',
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
    'server/autocomplete.lua',
    'server/barriers.lua',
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
    'server/look.lua',
    'server/drivers.lua',
    'server/fx.lua',
}
-- a railway in worlds the server makes itself (Config.World); needs a Day8Core that knows world scripts, others skip it
world_scripts {
    'world/network.lua',
    'world/mainline.lua',
    'world/sidings.lua',
    'world/rivers.lua',
    'world/underpasses.lua',
    'world/fences.lua',
    'world/crossings.lua',
    'world/rails.lua',
}
client_scripts {
    'client/hud.lua',
    'client/effects.lua',
    'client/stations.lua',
    'client/main.lua',
}
