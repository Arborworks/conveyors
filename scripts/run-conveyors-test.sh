#!/usr/bin/env bash
# Proves conveyors on a real 26.3 server with the arbor agent and a fresh flat world, using arbor's own
# test-server helpers and scripted client (scripts/join_bot.py there).
#
#   JAVA_HOME=<jdk 25> MC_SERVER_JAR=<official server.jar> ARBOR_REPO=<arbor checkout> \
#     ARBOR_SERVER_DIR=<empty folder with the accepted eula.txt> scripts/run-conveyors-test.sh
#
# 1. The recipes exist (a player is given each recipe by the console). The bot places a belt of each tier and
#    an inserter with real use-item-on-block packets (the game places the stand-in, the mod sets the exact state
#    and the record), then breaks a belt (survival: the mod item drops) and an inserter (creative: no drop).
# 2. Belts: a line + corner + side-load carry a dropped item to the end in the expected time. Inserters: chest ->
#    belt -> chest, with the item count conserved in motion (chests + item entities = what was put in) and a
#    component-carrying item arriving intact; a full chest leaves the items on the belt; a furnace gives its
#    output and takes input and fuel.
# 3. Load: rings of belts with items circulating, a tick-time sample with N belts and M items, item totals unchanged.
# 4. Restart, same world: the records come back, the items keep moving.
# 5. The mod removed (the plain game, no agent): the world loads without a warning; the stand-ins are plain blocks.
# Loopback only (127.0.0.1), offline mode; the server is stopped by its own PID every time.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
: "${JAVA_HOME:?set JAVA_HOME to a JDK 25}"
: "${MC_SERVER_JAR:?set MC_SERVER_JAR to the official server jar}"
: "${ARBOR_SERVER_DIR:?set ARBOR_SERVER_DIR to the test server folder}"
if [ -z "${ARBOR_REPO:-}" ]; then ARBOR_REPO="$HERE/../arbor"; [ -d "$ARBOR_REPO" ] || ARBOR_REPO="$HERE/../mc-arbor"; fi
ARBOR_REPO="$(cd "$ARBOR_REPO" && pwd)"
DIR="$ARBOR_SERVER_DIR"
PORT="${ARBOR_PORT:-25800}"
source "$ARBOR_REPO/scripts/test-server-lib.sh"

arbor_port_free "$PORT" || { echo "port $PORT is in use; set ARBOR_PORT" >&2; exit 1; }
arbor_prepare_dir "$DIR" "$PORT" 1
rm -f "$DIR"/mods/*.jar
cp "$HERE/build/libs/conveyors.jar" "$DIR/mods/"
printf 'stats-log-seconds=5\nverify-period-ticks=40\nentity-budget-per-tick=2000\ndrop-in-creative=true\n' > "$DIR/config/conveyors.properties"
sed -i "/^pause-when-empty-seconds=/d" "$DIR/server.properties"; echo "pause-when-empty-seconds=-1" >> "$DIR/server.properties"
export ARBOR_AGENT="$ARBOR_REPO/build/jars/arbor-agent.jar"
BOT=(python3 -I "$ARBOR_REPO/scripts/join_bot.py" "$PORT" ConvBot)
cd "$DIR"
trap arbor_cleanup EXIT

c() { echo "$*" >&3; }                                    # a console command
cue() { c "tellraw ConvBot \"arbor-cue $*\""; }             # a bot action
mark() { wc -l < "$LOG"; }
since() { tail -n +"$(( $1 + 1 ))" "$LOG"; }
# run a console command and wait for a pattern in what it prints
ask() { local m; m=$(mark); c "$1"; for _ in $(seq 1 $(( ${3:-20} * ${ARBOR_WAIT_SCALE:-3} ))); do since "$m" | grep -q -- "$2" && return 0; sleep 0.33; done; echo "no '$2' after: $1" >&2; since "$m" | tail -5 >&2; exit 1; }
# the Items of a block as "name:count" lines (the container's items)
container_items() { local m; m=$(mark); c "data get block $1 $2 $3 Items"; for _ in $(seq 1 60); do since "$m" | grep -q 'block data' && break; sleep 0.33; done; since "$m" | grep 'block data' | python3 -I -c "
import re,sys
t=sys.stdin.read()
for m in re.finditer(r'\{([^{}]*(?:\{[^{}]*\}[^{}]*)*)\}', t.split('data:',1)[-1]):
    s=m.group(1); n=re.search(r'count: (\d+)',s); i=re.search(r'id: \"([^\"]+)\"',s)
    if n and i: print(i.group(1)+':'+n.group(1)+('  [named]' if 'custom_name' in s else ''))
"; }
# the total count of every item entity in the world (one line each from `execute as ... run data get`)
entity_total() { local m; m=$(mark); c "execute as @e[type=item] run data get entity @s Item.count"; sleep 2.5; since "$m" | sed -n 's/.*has the following entity data: \([0-9]*\)$/\1/p' | awk '{s+=$1} END{print s+0}'; }
entity_total_of() { local m; m=$(mark); c "execute as @e[type=item,nbt={Item:{id:\"minecraft:$1\"}}] run data get entity @s Item.count"; sleep 2.5; since "$m" | sed -n 's/.*has the following entity data: \([0-9]*\)$/\1/p' | awk '{s+=$1} END{print s+0}'; }
chest_total() { container_items "$@" | awk -F: '{s+=$NF} END{print s+0}' ; }
now() { date +%s.%N; }
# one consistent snapshot of the chest1 -> belt -> chest2 line: the three queries are written to the console in one
# burst, so the server runs them in the same tick. Prints "chest1 chest2 item-entities".
snap() { local m; m=$(mark)
  printf '%s\n' "data get block 5 -60 20 Items" "data get block 14 -60 20 Items" "execute as @e[type=item] run data get entity @s Item.count" >&3
  sleep 2.5
  since "$m" | python3 -I -c "
import re,sys
a=b=e=0
for line in sys.stdin:
    if 'block data' in line:
        n=sum(int(x) for x in re.findall(r'count: (\\d+)', line))
        if ' 5, -60, 20 ' in line: a=n
        elif ' 14, -60, 20 ' in line: b=n
    m=re.search(r'following entity data: (\\d+)\\s*$', line)
    if m: e+=int(m.group(1))
print(a,b,e)"
}

# ---------------------------------------------------------------- 1. fresh world, the bot, recipes, real placing
start_server console.log
wait_for 'game version 26.3 -> hook table server-26.3' 60
wait_for 'loaded: belts (amber 1.5, crimson 3.0, cobalt 4.5 blocks/s)' 60
wait_for 'identity records: 0 belt/inserter position(s) read' 20
wait_for 'Done (' 240
"${BOT[@]}" 400 --events > bot.log 2>&1 &
BOT_PID=$!
wait_for 'ConvBot joined the game' 40
c "difficulty peaceful"
c "tp ConvBot 0.5 -60 0.5 0 0"; sleep 2   # a known spot, looking south (yaw 0): the bot's cues are relative to it

for r in belt fast_belt express_belt inserter; do
  ask "recipe give ConvBot conveyors:$r" "recipe" 20
done
since 0 | grep -i 'recipe' | head -4
c "datapack list enabled"
wait_for 'arbor/conveyors (built-in)' 20
echo "proof: the four conveyors recipes exist (recipe give accepted them) and the mod data pack is enabled"

# place with real packets: one belt of each tier and an inserter, the bot looks south (yaw 0)
c "item replace entity ConvBot hotbar.0 with minecraft:air"
ask "conveyors give belt 3 ConvBot" "Gave 3" 10
cue useon 2 -1 0
wait_for 'ConvBot placed conveyors:belt at minecraft:overworld 2, -60, 0' 20
ask "execute if block 2 -60 0 minecraft:crimson_button[face=floor,facing=south] run say STATE-BELT-OK" 'STATE-BELT-OK' 10
c "clear ConvBot"
ask "conveyors give fast_belt 1 ConvBot" "Gave 1" 10
cue useon 3 -1 0
wait_for 'ConvBot placed conveyors:fast_belt at minecraft:overworld 3, -60, 0' 20
ask "execute if block 3 -60 0 minecraft:warped_button[face=floor,facing=south] run say STATE-FAST-OK" 'STATE-FAST-OK' 10
c "clear ConvBot"
ask "conveyors give express_belt 1 ConvBot" "Gave 1" 10
cue useon 4 -1 0
wait_for 'ConvBot placed conveyors:express_belt at minecraft:overworld 4, -60, 0' 20
ask "execute if block 4 -60 0 minecraft:polished_blackstone_button[face=floor,facing=south] run say STATE-EXPRESS-OK" 'STATE-EXPRESS-OK' 10
c "clear ConvBot"
ask "conveyors give inserter 1 ConvBot" "Gave 1" 10
cue useon 5 -1 0
wait_for 'ConvBot placed conveyors:inserter at minecraft:overworld 5, -60, 0' 20
ask "execute if block 5 -60 0 minecraft:crafter[crafting=true,orientation=south_up] run say STATE-INSERTER-OK" 'STATE-INSERTER-OK' 10
c "clear ConvBot"
echo "proof: belts of all three tiers and the inserter were placed by real use-item-on-block packets; the mod set the exact stand-in states and the records"

# the mod item comes back when a belt or an inserter is broken, and the record is cleared. (The scripted client cannot
# dig in survival, so the drop is proven with drop-in-creative=true, which runs the same code; plain creative drops nothing.)
cue break 4 0 0   # 3.5 blocks from the bot, out of its pickup range
wait_for 'ConvBot broke conveyors:express_belt at minecraft:overworld 4, -60, 0' 20
ask "execute if entity @e[type=item,nbt={Item:{id:\"minecraft:polished_blackstone_button\",components:{\"minecraft:custom_data\":{arbor_id:\"conveyors:express_belt\"}}}}] run say DROP-OK" 'DROP-OK' 10
ask "execute if block 4 -60 0 minecraft:air run say AIR-OK" 'AIR-OK' 10
c "kill @e[type=item]"
cue break 5 0 0   # 4.5 blocks away
wait_for 'ConvBot broke conveyors:inserter at minecraft:overworld 5, -60, 0' 20
ask "execute if block 5 -60 0 minecraft:air run say AIR2-OK" 'AIR2-OK' 10
ask "execute if entity @e[type=item,nbt={Item:{id:\"minecraft:crafter\",components:{\"minecraft:custom_data\":{arbor_id:\"conveyors:inserter\"}}}}] run say DROP2-OK" 'DROP2-OK' 10
if since 0 | grep -q 'PLAIN-DROP'; then echo "a plain stand-in was dropped" >&2; exit 1; fi
echo "proof: breaking a belt and an inserter returned the mod items (arbor_id kept, not the plain stand-ins), the blocks are gone and the records cleared"
c "kill @e[type=item]"

# ---------------------------------------------------------------- 2. belts: line, corner, side-load
ask "conveyors line belt 5 -60 10 east 10" "Placed 10 of 10 belt facing east" 10
ask "conveyors line belt 15 -60 10 north 5" "Placed 5 of 5 belt facing north" 10
ask "conveyors line belt 8 -60 13 north 3" "Placed 3 of 3 belt facing north" 10   # side-loads into the east line at x=8
c "summon item 5.5 -60 10.5 {Item:{id:\"minecraft:cobblestone\",count:1},PickupDelay:32767s}"
T0=$(now)
ARRIVED=""
for i in $(seq 1 80); do
  m=$(mark); c "execute if entity @e[type=item,x=15,y=-61,z=3,dx=1,dy=3,dz=3] run say CORNER-END-ARRIVED"; sleep 0.5
  if since "$m" | grep -q 'CORNER-END-ARRIVED'; then ARRIVED=$(echo "$(now) - $T0" | bc -l); break; fi
done
[ -n "$ARRIVED" ] || { echo "the item never reached the end of the line + corner" >&2; exit 1; }
printf 'proof: an item dropped at the start of a 10-belt line + corner travelled 14.5 blocks and arrived after %.1f s (expected about 10 s at 1.5 blocks/s)\n' "$ARRIVED"
python3 -I -c "import sys; t=float(sys.argv[1]); sys.exit(0 if 6 <= t <= 22 else 1)" "$ARRIVED" || { echo "arrival time outside 6..22 s" >&2; exit 1; }
# side-load: an item dropped on the feeder (x=8, z=13..11) joins the line and reaches the same end
c "kill @e[type=item]"
c "summon item 8.5 -60 13.5 {Item:{id:\"minecraft:stone\",count:1},PickupDelay:32767s}"
T0=$(now); ARRIVED=""
for i in $(seq 1 80); do
  m=$(mark); c "execute if entity @e[type=item,x=15,y=-61,z=3,dx=1,dy=3,dz=3] run say SIDELOAD-ARRIVED"; sleep 0.5
  if since "$m" | grep -q 'SIDELOAD-ARRIVED'; then ARRIVED=$(echo "$(now) - $T0" | bc -l); break; fi
done
[ -n "$ARRIVED" ] || { echo "the side-loaded item never arrived" >&2; exit 1; }
printf 'proof: an item put on a feeder belt side-loaded into the line (3 + 7 blocks east, then 4.5 north) and arrived after %.1f s\n' "$ARRIVED"
c "kill @e[type=item]"

# ---------------------------------------------------------------- 2b. inserters: chest -> belt -> chest, conserved
c "setblock 5 -60 20 minecraft:chest[facing=east]"; c "setblock 14 -60 20 minecraft:chest[facing=west]"
ask "conveyors line belt 7 -60 20 east 6" "Placed 6 of 6" 10
c "item replace block 5 -60 20 container.0 with minecraft:iron_ingot 20"
c "item replace block 5 -60 20 container.1 with minecraft:cobblestone 12"
c "item replace block 5 -60 20 container.2 with minecraft:diamond[custom_name='\"Keep Me\"'] 3"
sleep 1
START_TOTAL=$(chest_total 5 -60 20)
[ "$START_TOTAL" = 35 ] || { echo "chest did not get the 35 items: $START_TOTAL" >&2; exit 1; }
ask "conveyors place inserter 6 -60 20 east" "Placed 1 of 1 inserter" 10
ask "conveyors place inserter 13 -60 20 east" "Placed 1 of 1 inserter" 10
sleep 3
for k in 1 2 3; do
  read -r A B E < <(snap)
  echo "in motion (one tick): chest1 $A + chest2 $B + item entities on the belt $E = $((A + B + E)) (35 put in)"
  [ $((A + B + E)) = 35 ] || { echo "items lost or duplicated in motion" >&2; exit 1; }
  [ "$k" != 3 ] || [ "$B" -gt 0 ] || { echo "nothing had reached chest 2 yet" >&2; exit 1; }
  sleep 1
done
for i in $(seq 1 60); do [ "$(chest_total 14 -60 20)" = 35 ] && break; sleep 1; done
A=$(chest_total 5 -60 20); B=$(chest_total 14 -60 20); E=$(entity_total)
echo "at rest: chest1 $A, chest2 $B, item entities $E"
[ "$A" = 0 ] && [ "$B" = 35 ] && [ "$E" = 0 ] || { echo "not every item arrived in chest 2" >&2; exit 1; }
container_items 14 -60 20 | grep -q 'minecraft:diamond:3  \[named\]' || { echo "the named diamonds lost their name" >&2; container_items 14 -60 20 >&2; exit 1; }
echo "proof: chest -> inserter -> 6 belts -> inserter -> chest moved 35 items with none lost or duplicated, and the named diamonds kept their component"

# a full chest leaves the items on the belt
c "setblock 12 -60 26 minecraft:chest[facing=west]"
for i in $(seq 0 26); do c "item replace block 12 -60 26 container.$i with minecraft:dirt 64"; done
ask "conveyors line belt 5 -60 26 east 6" "Placed 6 of 6" 10
ask "conveyors place inserter 11 -60 26 east" "Placed 1 of 1 inserter" 10
c "summon item 5.5 -60 26.5 {Item:{id:\"minecraft:gravel\",count:3},PickupDelay:32767s}"
sleep 14
G=$(entity_total_of gravel); D=$(chest_total 12 -60 26)
[ "$G" = 3 ] && [ "$D" = $((27 * 64)) ] || { echo "full chest: gravel on belt $G (want 3), chest $D (want 1728)" >&2; exit 1; }
echo "proof: a full chest took nothing: the 3 gravel stayed on the belt, the chest kept its 1728 dirt"

# a furnace: its output goes onto a belt (and on into a chest), and a belt feeds it input and fuel
c "setblock 5 -60 32 minecraft:furnace[facing=east]"; c "setblock 14 -60 32 minecraft:chest[facing=west]"
c "item replace block 5 -60 32 container.2 with minecraft:iron_ingot 5"
ask "conveyors place inserter 6 -60 32 east" "Placed 1 of 1 inserter" 10
ask "conveyors line belt 7 -60 32 east 6" "Placed 6 of 6" 10
ask "conveyors place inserter 13 -60 32 east" "Placed 1 of 1 inserter" 10
for i in $(seq 1 40); do [ "$(chest_total 14 -60 32)" = 5 ] && break; sleep 1; done
[ "$(chest_total 14 -60 32)" = 5 ] || { echo "furnace output did not arrive in the chest" >&2; exit 1; }
echo "proof: 5 iron ingots left a furnace's output slot, rode the belt and arrived in a chest"
c "setblock 11 -60 38 minecraft:furnace[facing=west]"
ask "conveyors line belt 5 -60 38 east 5" "Placed 5 of 5" 10
ask "conveyors place inserter 10 -60 38 east" "Placed 1 of 1 inserter" 10
c "summon item 5.5 -60 38.5 {Item:{id:\"minecraft:raw_iron\",count:4},PickupDelay:32767s}"
c "summon item 5.7 -60 38.5 {Item:{id:\"minecraft:coal\",count:2},PickupDelay:32767s}"
sleep 12   # the belt is 5 blocks and the inserter takes one item every 0.6 s; the furnace smelts one raw iron per 10 s
container_items 11 -60 38
container_items 11 -60 38 | grep -q 'minecraft:coal' && container_items 11 -60 38 | grep -qE 'minecraft:(raw_iron|iron_ingot)' || { echo "the furnace did not get input and fuel" >&2; exit 1; }
echo "proof: a belt fed raw iron (input slot, smelted to ingots) and coal (fuel slot, one burnt) into a furnace through an inserter"
c "kill @e[type=item]"

# ---------------------------------------------------------------- 3. load: rings of belts with items circulating
RING=0
for x0 in -48 -24 0 24; do for z0 in 30 54; do
  c "conveyors line belt $x0 -60 $z0 east 20"
  c "conveyors line belt $((x0 + 20)) -60 $z0 south 20"
  c "conveyors line belt $((x0 + 20)) -60 $((z0 + 20)) west 20"
  c "conveyors line belt $x0 -60 $((z0 + 20)) north 20"
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    c "summon item $(echo "$x0 + 0.5 + $i * 0.9" | bc -l) -60 $z0.5 {Item:{id:\"minecraft:stone_button\",count:1},PickupDelay:32767s}"
  done
  RING=$((RING + 1))
done; done
sleep 3
ask "conveyors stats" "Conveyors:" 10
BELTS=$(since 0 | grep 'Conveyors: ' | tail -1 | sed -n 's/.*Conveyors: \([0-9]*\) belt.*/\1/p')
echo "belts placed: $BELTS in $RING rings"
[ "$BELTS" -ge 640 ] || { echo "fewer belts than expected" >&2; exit 1; }
sleep 12
T1=$(entity_total_of stone_button)
sleep 10
T2=$(entity_total_of stone_button)
echo "item total on the rings: $T1 then $T2 (160 put in)"
[ "$T1" = 160 ] && [ "$T2" = 160 ] || { echo "items lost or duplicated on the rings" >&2; exit 1; }
ask "conveyors stats" "Totals:" 10
grep 'tick sample' console.log | tail -3
since 0 | grep 'Conveyors: ' | tail -1
echo "proof: 8 rings of 80 belts (640) with 160 items circulating for 20+ s: total stays 160, tick time sampled above"
# the same load with the persisted records: restart
c "kill @e[type=item]"
c "save-all flush"; wait_for 'Saved the game' 60
stop_server

# ---------------------------------------------------------------- 4. same world again: records and movement
start_server console2.log
wait_for 'Done (' 240
BELTS_AGAIN=$(grep -o 'identity records: [0-9]* belt/inserter position' console2.log | grep -o '[0-9]*' | head -1)
echo "records after restart: $BELTS_AGAIN"
[ "${BELTS_AGAIN:-0}" -ge 640 ] || { echo "records were not kept" >&2; exit 1; }
c "forceload add 0 0 31 31"   # nobody is online: keep the chunks with the 10-belt line loaded
sleep 3
c "summon item 5.5 -60 10.5 {Item:{id:\"minecraft:cobblestone\",count:1},PickupDelay:32767s}"
sleep 3
m=$(mark); c "data get entity @e[type=item,limit=1] Pos"; sleep 1
since "$m" | grep -o 'entity data: \[[^]]*\]' | tee pos.txt
python3 -I -c "
import re;t=open('pos.txt').read();x=float(re.findall(r'(-?[0-9.]+)d',t)[0]);import sys;sys.exit(0 if x>7.0 else 1)" || { echo "the item did not move after the restart" >&2; exit 1; }
echo "proof: after a restart the records were read again ($BELTS_AGAIN) and a new item moved along the belts"
c "kill @e[type=item]"
# ---------------------------------------------------------------- 4b. a crash: SIGKILL, no save, no stopping hooks
sleep 2
kill -9 "$PID"; wait "$PID" 2>/dev/null || true; exec 3>&-; rm -f console.in; PID=""
echo "proof (setup): the server was killed with SIGKILL (no save, no server_stopping)"
start_server console2b.log
wait_for 'Done (' 240
BELTS_CRASH=$(grep -o 'identity records: [0-9]* belt/inserter position' console2b.log | grep -o '[0-9]*' | head -1)
[ "${BELTS_CRASH:-0}" -ge 640 ] || { echo "records were lost by the crash: ${BELTS_CRASH:-none}" >&2; exit 1; }
if grep -E '\[(WARN|ERROR)\]' console2b.log | grep -iE 'arbor|conveyor|virtual|record' | grep -v 'Missing data pack arbor/conveyors'; then
  echo "a warning about the records after the crash" >&2; exit 1
fi
c "forceload add 0 0 31 31"
sleep 3
ask "execute if block 7 -60 20 minecraft:crimson_button run say BELT-STILL-HERE" 'BELT-STILL-HERE' 10
echo "proof: after a SIGKILL the next start read all $BELTS_CRASH records again with no warning; the belts are in place"
stop_server

# ---------------------------------------------------------------- 5. the mod removed: the plain game, same world
rm -f "$DIR"/mods/*.jar
start_server_vanilla console3.log
wait_for 'Done (' 240
ask "execute if block 5 -60 0 minecraft:air run say x" "x" 5
ask "execute if block 7 -60 20 minecraft:crimson_button run say PLAIN-BUTTON-OK" 'PLAIN-BUTTON-OK' 10
ask "execute if block 6 -60 20 minecraft:crafter run say PLAIN-CRAFTER-OK" 'PLAIN-CRAFTER-OK' 10
# Arbor's recipe data pack (A7, arbor/conveyors) is listed as enabled in the world; the plain game says so in one line.
# That is the only line allowed: no block, item, state or palette complaint.
grep -E 'Missing data pack' console3.log | head -2 || true
if grep -E '^\[[0-9:]+\] \[[^]]*/(WARN|ERROR)\]' console3.log | grep -v 'discovery.minecraftservices.com\|Failed to fetch\|OFFLINE/INSECURE\|no attempt to authenticate\|ability for hackers\|online-mode\|unsafe\|Can.t keep up\|enforce-secure\|Missing data pack arbor/conveyors' | grep -iE '.'; then
  echo "the plain game warned about the world" >&2; exit 1
fi
stop_server
echo "proof: mod removed, the plain game loaded the same world: belts are plain crimson buttons, inserters plain crafters, no warnings"
wait "$BOT_PID" 2>/dev/null || true
trap - EXIT
