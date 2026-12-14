# Sourced by run-test-client.sh: the /conveyors help chat output and the crafting table with the recipes.
c() { echo "$*" >&3; }
items() { # item x z count dx dz: a few single items along a line, no pickup
  local n=$4 i; for i in $(seq 0 $((n - 1))); do
    c "summon item $(echo "$2 + $i * $5" | bc -l) -60 $(echo "$3 + $i * $6" | bc -l) {Item:{id:\"minecraft:$1\",count:1},PickupDelay:32767s}"
  done; }
c "time set noon"; c "gamemode creative ArborDev"; c "tp ArborDev 0.5 -60 0.5 0 0"; sleep 3
# the chat: /conveyors help typed in the client
c "gamemode creative ArborDev"; c "tp ArborDev 0.5 -60 0.5 0 0"; sleep 2
client_key slash; sleep 1; xdotool type --delay 80 "conveyors help"; sleep 1; xdotool key Return; sleep 2; client_shot help
# the crafting table with the recipe book: unlock the recipes, put a table in front, right-click it
c "gamemode survival ArborDev"; c "clear ArborDev"
for it in iron_ingot gold_ingot diamond redstone; do c "give ArborDev minecraft:$it 64"; done
c "recipe give ArborDev conveyors:belt"; c "recipe give ArborDev conveyors:fast_belt"; c "recipe give ArborDev conveyors:express_belt"; c "recipe give ArborDev conveyors:inserter"
c "setblock 0 -60 3 minecraft:crafting_table"; c "tp ArborDev 0.5 -60 1.5 0 30"; sleep 2
w=$(client_window); xdotool mousemove --window "$w" 427 240 click 3; sleep 3; client_shot crafting-table
xdotool mousemove --window "$w" 365 238 click 1; sleep 2; client_shot crafting-recipes
xdotool mousemove --window "$w" 250 190 click 1; sleep 2; client_shot crafting-recipe-selected
xdotool key Escape
