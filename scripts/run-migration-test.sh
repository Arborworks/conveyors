#!/usr/bin/env bash
# Proves the move of conveyors' own records onto Arbor's virtual blocks loses nothing, on a scratch world:
#  1. a world made by the OLD conveyors (the build before virtual blocks, CONVEYORS_OLD_JAR) holds belts and inserters;
#  2. in the plain game one belt is turned into air and one into stone (the records are now stale);
#  3. the NEW conveyors reads the old records ("migrated N"), Arbor judges them when the chunk loads (the two stale ones
#     are dropped, the block left alone), the other records are intact and the belts still move an item;
#  4. after a restart the records come from Arbor's files, and the old text is still in the data folder.
#
#   JAVA_HOME=<jdk 25> MC_SERVER_JAR=<official server.jar> ARBOR_REPO=<arbor checkout> CONVEYORS_OLD_JAR=<old conveyors.jar> \
#     ARBOR_SERVER_DIR=<empty folder with eula.txt> [ARBOR_PORT=n] scripts/run-migration-test.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
: "${JAVA_HOME:?}" "${MC_SERVER_JAR:?}" "${ARBOR_SERVER_DIR:?}" "${CONVEYORS_OLD_JAR:?}"
if [ -z "${ARBOR_REPO:-}" ]; then ARBOR_REPO="$HERE/../arbor"; fi
ARBOR_REPO="$(cd "$ARBOR_REPO" && pwd)"
DIR="$ARBOR_SERVER_DIR"; PORT="${ARBOR_PORT:-25801}"
source "$ARBOR_REPO/scripts/test-server-lib.sh"
arbor_port_free "$PORT" || { echo "port $PORT is in use" >&2; exit 1; }
arbor_prepare_dir "$DIR" "$PORT" 1
sed -i "/^pause-when-empty-seconds=/d" "$DIR/server.properties"; echo "pause-when-empty-seconds=-1" >> "$DIR/server.properties"
printf 'verify-period-ticks=40\n' > "$DIR/config/conveyors.properties"
export ARBOR_AGENT="$ARBOR_REPO/build/jars/arbor-agent.jar"
cd "$DIR"; trap arbor_cleanup EXIT
c() { echo "$*" >&3; }
mark() { wc -l < "$LOG"; }
since() { tail -n +"$(( $1 + 1 ))" "$LOG"; }
ask() { local m; m=$(mark); c "$1"; for _ in $(seq 1 $(( ${3:-20} * ${ARBOR_WAIT_SCALE:-3} ))); do since "$m" | grep -q -- "$2" && return 0; sleep 0.33; done; echo "no '$2' after: $1" >&2; since "$m" | tail -5 >&2; exit 1; }

echo "== 1. the old conveyors makes a world"
rm -f mods/*.jar; cp "$CONVEYORS_OLD_JAR" mods/conveyors.jar
start_server console1.log
wait_for 'identity records: 0 belt/inserter position(s) read' 60
wait_for 'Done (' 240
c "forceload add 0 0 31 31"; sleep 4   # nobody is online: keep the chunks loaded
ask "conveyors line belt 5 -60 10 east 10" "Placed 10 of 10" 10
ask "conveyors line express_belt 5 -60 14 east 4" "Placed 4 of 4" 10
ask "conveyors place inserter 5 -60 20 south" "Placed 1 of 1" 10
ask "conveyors place fast_belt 6 -60 20 west" "Placed 1 of 1" 10
c "save-all flush"; wait_for 'Saved the game' 60
stop_server
OLD=16
grep -q 'blocks.v1' arbor-data/conveyors/server.properties || { echo "the old conveyors wrote no records" >&2; exit 1; }
[ ! -d arbor-data/conveyors/blocks ] || { echo "old build wrote Arbor records?" >&2; exit 1; }
echo "proof: the old conveyors placed $OLD belts/inserters and kept its own records (blocks.v1)"

echo "== 2. plain game: one belt removed, one replaced"
rm -f mods/*.jar
start_server_vanilla console2.log
wait_for 'Done (' 240
sleep 4   # the forceloaded chunks load with the world
c "setblock 7 -60 10 minecraft:air"; c "setblock 9 -60 10 minecraft:stone"
c "save-all flush"; wait_for 'Saved the game' 60
stop_server

echo "== 3. the new conveyors"
cp "$HERE/build/libs/conveyors.jar" mods/
start_server console3.log
wait_for "migrated $OLD record(s) from the old conveyors records" 60
wait_for 'Done (' 240
c "forceload add 0 0 31 31"
for _ in $(seq 1 60); do grep -q 'dropped: the world holds' console3.log && break; sleep 1; done
for _ in $(seq 1 30); do [ "$(grep -c 'dropped: the world holds' console3.log)" = 2 ] && break; sleep 1; done
[ "$(grep -c 'dropped: the world holds' console3.log)" = 2 ] || { echo "expected exactly 2 stale records" >&2; grep 'virtual block' console3.log; exit 1; }
grep 'dropped: the world holds' console3.log
ask "execute if block 9 -60 10 minecraft:stone run say STONE-KEPT" 'STONE-KEPT' 10
ask "conveyors stats" "Conveyors: $((OLD - 3)) belt(s), 1 inserter(s)" 10
since 0 | grep 'Conveyors: ' | tail -1
c "summon item 5.5 -60 10.5 {Item:{id:\"minecraft:cobblestone\",count:1},PickupDelay:32767s}"
sleep 3
m=$(mark); c "data get entity @e[type=item,limit=1] Pos"; sleep 1
since "$m" | grep -o 'entity data: \[[^]]*\]' | tee pos.txt
python3 -I -c "
import re,sys;t=open('pos.txt').read();x=float(re.findall(r'(-?[0-9.]+)d',t)[0]);sys.exit(0 if x>5.8 else 1)" || { echo "the item did not move on a migrated belt" >&2; exit 1; }
echo "proof: $OLD old records migrated; the 2 stale ones were dropped by Arbor (stone left alone); an item moves on a migrated belt"
c "kill @e[type=item]"
c "save-all flush"; wait_for 'Saved the game' 60
sleep 2
stop_server
grep -q 'blocks.v1.migrated' arbor-data/conveyors/server.properties || { echo "migration was not marked" >&2; exit 1; }
grep -q 'blocks.v1=' arbor-data/conveyors/server.properties || { echo "the old text was removed" >&2; exit 1; }
cat arbor-data/conveyors/blocks/minecraft_overworld/r.0.0.json | head -12

echo "== 4. restart: records come from Arbor's files"
start_server console4.log
wait_for 'Done (' 240
grep -q "identity records: $((OLD - 2)) belt/inserter position(s) read" console4.log || { grep 'identity\|migrated' console4.log >&2; exit 1; }
! grep -q 'migrated' console4.log
echo "proof: after a restart $((OLD - 2)) records are read from Arbor's files, no second migration, the old text is still in arbor-data/conveyors/server.properties"
stop_server
trap - EXIT
echo "migration check: PASS"
