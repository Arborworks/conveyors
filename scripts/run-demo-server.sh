#!/usr/bin/env bash
# Starts a local 26.3 server with Arbor, this mod and its resource pack, builds the Arbor Foundry
# (scripts/demo-foundry.sh) and keeps running until you type `stop` (the console is this terminal).
# Join it with an UNMODIFIED 26.3 client at localhost:<port> (default 25800); accept the server resource pack.
#   JAVA_HOME=<jdk 25> MC_SERVER_JAR=<official 26.3 server.jar> ARBOR_REPO=<arbor checkout> \
#     ARBOR_SERVER_DIR=<folder with your accepted eula.txt> scripts/run-demo-server.sh
# The server is bound to 127.0.0.1 and runs in offline mode (creative), so only this machine can join.
# The world is kept in ARBOR_SERVER_DIR; run with DEMO_FRESH=1 to start over.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${JAVA_HOME:?set JAVA_HOME to a JDK 25}"
: "${MC_SERVER_JAR:?set MC_SERVER_JAR to the official server jar}"
DIR="${ARBOR_SERVER_DIR:?set ARBOR_SERVER_DIR}"
PORT="${ARBOR_PORT:-25800}"
PACK_PORT="${ARBOR_PACK_PORT:-$((PORT + 1))}"
if [ -z "${ARBOR_REPO:-}" ]; then ARBOR_REPO=../arbor; [ -d "$ARBOR_REPO" ] || ARBOR_REPO=../mc-arbor; fi
ARBOR_REPO="$(cd "$ARBOR_REPO" && pwd)"
source "$ARBOR_REPO/scripts/test-server-lib.sh"
arbor_port_free "$PORT" || { echo "port $PORT is in use; set ARBOR_PORT" >&2; exit 1; }
arbor_port_free "$PACK_PORT" || { echo "port $PACK_PORT is in use; set ARBOR_PACK_PORT" >&2; exit 1; }
./gradlew --console=plain -q -ParborRepo="$ARBOR_REPO" jar
(cd "$ARBOR_REPO" && ./gradlew --console=plain -q jars)
python3 scripts/build_pack.py build/conveyors-pack.zip >/dev/null
FRESH=0
if [ "${DEMO_FRESH:-}" = 1 ] || [ ! -d "$DIR/world" ]; then FRESH=1; rm -rf "$DIR/world" "$DIR/arbor-data"; fi
arbor_prepare_dir "$DIR" "$PORT" 1
rm -f "$DIR"/mods/*.jar; cp build/libs/conveyors.jar "$DIR/mods/"
cp build/conveyors-pack.zip "$DIR/conveyors-pack.zip"
SHA1=$(sha1sum "$DIR/conveyors-pack.zip" | cut -d' ' -f1)
printf 'resource-pack=http\\://127.0.0.1\\:%s/pack.zip\nresource-pack-sha1=%s\nmax-players=8\nview-distance=10\nsimulation-distance=8\n' \
  "$PACK_PORT" "$SHA1" >> "$DIR/server.properties"
python3 -I "$ARBOR_REPO/scripts/test-resource-pack.py" serve "$DIR/conveyors-pack.zip" "$PACK_PORT" > "$DIR/pack-server.log" 2>&1 &
PACK_PID=$!
export ARBOR_AGENT="$ARBOR_REPO/build/jars/arbor-agent.jar"
HERE="$PWD"
cd "$DIR"
trap 'kill $PACK_PID 2>/dev/null || true; arbor_cleanup' EXIT
start_server console.log
wait_for 'Done (' 300
if [ "$FRESH" = 1 ]; then
  c() { echo "$*" >&3; }
  source "$HERE/scripts/demo-foundry.sh"
  foundry_build; foundry_items
  c "setworldspawn 18 -60 -6"
  echo "the Arbor Foundry is built"
fi
echo "join localhost:$PORT with a 26.3 client (accept the resource pack). Type console commands here; 'stop' ends it."
echo "  op <your name>     lets you use /conveyors give and /conveyors line in game"
echo "  /conveyors stats   tick cost      |   race again: scripts/demo-foundry.sh --print | grep 'summon item' (paste)"
tail -n 0 -f console.log &
TAIL_PID=$!
while IFS= read -r line; do echo "$line" >&3; [ "$line" = stop ] && break; done
wait_for 'Stopping server\|Saving worlds' 60 || true
for _ in $(seq 1 60); do kill -0 "$PID" 2>/dev/null || break; sleep 1; done
kill "$TAIL_PID" 2>/dev/null || true
