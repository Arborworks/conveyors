#!/usr/bin/env bash
# The Arbor Foundry: a demonstration factory built with server console commands (the mod's own `/conveyors line`
# and `/conveyors place`, plus vanilla commands), on a flat world, south-east of spawn.
#
#   source scripts/demo-foundry.sh; foundry_build      # needs c() that sends one console command (e.g. to fd 3)
#   foundry_items                                       # (re)loads the belt-tier race and tops up the ore chests
#   scripts/demo-foundry.sh --print                     # prints the commands instead, for pasting into a console
#
# Layout (y -60 is the floor of a flat world; x grows east, z grows south):
#   Smelters   three rows (raw iron, raw gold, raw copper) at z 2, 6, 10: ore chest -> inserter -> amber belt ->
#              inserter -> furnace -> inserter -> crimson belt, which side-loads onto ...
#   Collector  a cobalt express belt along x 14, south; it turns east at z 16, climbs two steps onto a stone
#              bridge (y -58), drops off its end onto a belt, and an inserter fills the Vault chest at x 36.
#   Race       the three belt tiers side by side (1.5, 3 and 4.5 blocks per second), z 22 / 24 / 26.
#   Pig Express a fenced ring of amber belts (z 30..37) that carries pigs round and round.
# Everything is plain vanilla blocks plus Arbor virtual-block records: remove the mod and it is buttons and crafters.

FOUNDRY_ORES=(raw_iron raw_gold raw_copper)
FOUNDRY_INGOTS=(iron_ingot gold_ingot copper_ingot)
FOUNDRY_ROWS=(2 6 10)

foundry_label() { # x y z text color [scale]
  local s=${6:-1.6}
  c "summon text_display $1 $2 $3 {Tags:[\"foundry\"],billboard:\"center\",see_through:0b,shadow:1b,background:1073741824,text:{text:\"$4\",color:\"$5\",bold:1b},transformation:{left_rotation:[0f,0f,0f,1f],right_rotation:[0f,0f,0f,1f],translation:[0f,0f,0f],scale:[${s}f,${s}f,${s}f]}}"
}

foundry_build() {
  c "gamerule advance_time false"; c "time set 6000"; c "gamerule advance_weather false"; c "weather clear"
  c "gamerule spawn_mobs false"; c "gamerule spawn_monsters false"; c "difficulty peaceful"
  c "gamerule send_command_feedback false"
  c "kill @e[type=!player,type=!item]"
  c "forceload add -4 -4 40 42"
  # a stone floor so the factory reads well from above
  c "fill -2 -61 -1 38 -61 28 minecraft:smooth_stone"
  c "fill -3 -61 29 14 -61 39 minecraft:grass_block"

  # ---- Smelters ----
  local i z
  for i in 0 1 2; do
    z=${FOUNDRY_ROWS[$i]}
    c "setblock 0 -60 $z minecraft:chest[facing=east]"
    foundry_fill_chest "$i"
    c "conveyors place inserter 1 -60 $z east"
    c "conveyors line belt 2 -60 $z east 4"
    c "conveyors place inserter 6 -60 $z east"
    c "setblock 7 -60 $z minecraft:furnace[facing=south]"
    # a warm start: fuel, ore and some finished ingots already in the furnace, so output flows at once
    c "item replace block 7 -60 $z container.0 with minecraft:${FOUNDRY_ORES[$i]} 16"
    c "item replace block 7 -60 $z container.1 with minecraft:coal 16"
    c "item replace block 7 -60 $z container.2 with minecraft:${FOUNDRY_INGOTS[$i]} 48"
    c "conveyors place inserter 8 -60 $z east"
    c "conveyors line fast_belt 9 -60 $z east 5"
  done

  # ---- Collector: south along x 14, east at z 16, a two-step climb, a bridge, a drop, the Vault ----
  c "conveyors line express_belt 14 -60 0 south 16"
  c "conveyors line express_belt 14 -60 16 east 6"
  c "fill 20 -60 16 20 -60 16 minecraft:stone_bricks"
  c "conveyors place express_belt 20 -59 16 east"
  c "fill 21 -60 16 29 -59 16 minecraft:stone_bricks"
  c "conveyors line express_belt 21 -58 16 east 9"
  c "conveyors line express_belt 30 -60 16 east 5"
  c "conveyors place inserter 35 -60 16 east"
  c "setblock 36 -60 16 minecraft:chest[facing=west]"
  c "setblock 37 -60 16 minecraft:gold_block"; c "setblock 37 -59 16 minecraft:gold_block"
  # lamps along the bridge
  c "setblock 21 -60 15 minecraft:sea_lantern"; c "setblock 25 -60 15 minecraft:sea_lantern"; c "setblock 29 -60 15 minecraft:sea_lantern"
  c "setblock 21 -60 17 minecraft:sea_lantern"; c "setblock 25 -60 17 minecraft:sea_lantern"; c "setblock 29 -60 17 minecraft:sea_lantern"

  # ---- Race: the three tiers side by side ----
  c "conveyors line belt 0 -60 22 east 23"
  c "conveyors line fast_belt 0 -60 24 east 23"
  c "conveyors line express_belt 0 -60 26 east 23"
  c "setblock 24 -60 22 minecraft:chest[facing=east]"
  c "setblock 24 -60 24 minecraft:chest[facing=east]"
  c "setblock 24 -60 26 minecraft:chest[facing=east]"
  c "conveyors place inserter 23 -60 22 east"; c "conveyors place inserter 23 -60 24 east"; c "conveyors place inserter 23 -60 26 east"
  # each inserter takes from the belt cell behind it (x 22) into its tier's chest

  # ---- Pig Express: a fenced ring ----
  foundry_rect -1 29 12 38 minecraft:oak_fence
  foundry_rect 1 31 10 36 minecraft:oak_fence
  c "fill 2 -60 32 9 -60 35 minecraft:flowering_azalea_leaves"
  c "conveyors line belt 0 -60 30 east 11"
  c "conveyors line belt 11 -60 30 south 7"
  c "conveyors line belt 11 -60 37 west 11"
  c "conveyors line belt 0 -60 37 north 7"
  c "summon pig 3.5 -60 30.5 {Tags:[\"foundry\"],CustomName:{text:\"Bacon\",color:\"light_purple\"},CustomNameVisible:1b,PersistenceRequired:1b}"
  c "summon pig 11.5 -60 33.5 {Tags:[\"foundry\"],CustomName:{text:\"Truffle\",color:\"light_purple\"},CustomNameVisible:1b,PersistenceRequired:1b}"
  c "summon pig 7.5 -60 37.5 {Tags:[\"foundry\"],CustomName:{text:\"Porkchop\",color:\"light_purple\"},CustomNameVisible:1b,PersistenceRequired:1b}"
  c "summon chicken 0.5 -60 34.5 {Tags:[\"foundry\"],CustomName:{text:\"Nugget\",color:\"yellow\"},CustomNameVisible:1b,PersistenceRequired:1b}"

  # ---- Labels ----
  foundry_label 4 -57 6 "SMELTERS" gold 3.0
  foundry_label 2 -58.4 2 "raw iron" white 1.4
  foundry_label 2 -58.4 6 "raw gold" yellow 1.4
  foundry_label 2 -58.4 10 "raw copper" "#e08a5a" 1.4
  foundry_label 15.5 -57 8 "COLLECTOR" aqua 2.4
  foundry_label 25 -56 16 "THE CLIMB" aqua 2.4
  foundry_label 36.5 -57.5 16.5 "VAULT" gold 2.6
  foundry_label 12 -58 20.5 "BELT TIERS: 1.5 / 3 / 4.5 blocks per second" white 1.8
  foundry_label 5.5 -57.5 33.5 "PIG EXPRESS" light_purple 2.6
}

foundry_rect() { # x1 z1 x2 z2 block: the outline of a rectangle on the floor (fill hollow fills a 1-high box solid)
  c "fill $1 -60 $2 $3 -60 $2 $5"; c "fill $1 -60 $4 $3 -60 $4 $5"
  c "fill $1 -60 $2 $1 -60 $4 $5"; c "fill $3 -60 $2 $3 -60 $4 $5"
}

foundry_fill_chest() { # row: a few coal first (it goes to the furnace's fuel slot), then ore, then more coal and ore
  local z=${FOUNDRY_ROWS[$1]} ore=${FOUNDRY_ORES[$1]}
  c "item replace block 0 -60 $z container.0 with minecraft:coal 4"
  c "item replace block 0 -60 $z container.1 with minecraft:$ore 64"
  c "item replace block 0 -60 $z container.2 with minecraft:coal 8"
  c "item replace block 0 -60 $z container.3 with minecraft:$ore 64"
  c "item replace block 0 -60 $z container.4 with minecraft:$ore 64"
}

foundry_items() { # the race: six items on each tier, released together; ore chests topped up
  local i x
  c "kill @e[type=item,x=-1,y=-62,z=21,dx=26,dy=4,dz=6]"
  for i in 0 1 2 3 4 5; do
    x=$(awk "BEGIN{print 0.5 + $i * 0.9}")
    c "summon item $x -60 22.5 {Item:{id:\"minecraft:iron_ingot\",count:1},PickupDelay:32767s}"
    c "summon item $x -60 24.5 {Item:{id:\"minecraft:gold_ingot\",count:1},PickupDelay:32767s}"
    c "summon item $x -60 26.5 {Item:{id:\"minecraft:diamond\",count:1},PickupDelay:32767s}"
  done
  for i in 0 1 2; do foundry_fill_chest "$i"; done
}

if [ "${1:-}" = --print ]; then
  c() { echo "$*"; }
  foundry_build
  foundry_items
fi
