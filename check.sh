#!/usr/bin/env bash
# The one-command check for conveyors: builds conveyors.jar against an arbor checkout (composite build), builds
# arbor's agent, runs the unit tests (scripts/unit-test.sh), then proves the mod on a real 26.3 server on a fresh temporary world
# (scripts/run-conveyors-test.sh), deleted afterwards. Also checks the resource pack builds.
#
#   JAVA_HOME=<jdk 25> [ARBOR_REPO=<arbor checkout, default ../arbor, else ../mc-arbor>] ./check.sh
#
# Game files are never in this repo: MC_SERVER_JAR (default $ARBOR_DL/jar/server.jar,
# ARBOR_DL default /root/scratch/arbor-dl). EULA: the server only starts if eula=true is in
# $ARBOR_EULA_FILE (the maintainer's accepted file, default /root/scratch/arbor-server/eula.txt).
# ARBOR_SKIP_SERVER=1 stops after the build and the unit tests. ARBOR_PORT (default 25800).
set -euo pipefail
cd "$(dirname "$0")"
: "${JAVA_HOME:?set JAVA_HOME to a JDK 25}"
if [ -z "${ARBOR_REPO:-}" ]; then ARBOR_REPO=../arbor; [ -d "$ARBOR_REPO" ] || ARBOR_REPO=../mc-arbor; fi
export ARBOR_REPO="$(cd "$ARBOR_REPO" && pwd)"
DL="${ARBOR_DL:-/root/scratch/arbor-dl}"
export MC_SERVER_JAR="${MC_SERVER_JAR:-$DL/jar/server.jar}"

step() { printf '\n== %s\n' "$*"; }

step "resource pack (procedural CC0 textures, pack/ -> build/conveyors-pack.zip)"
mkdir -p build
"${PYTHON:-python3}" -I scripts/build_pack.py build/conveyors-pack.zip

step "build conveyors.jar (against $ARBOR_REPO) and the arbor agent"
./gradlew --console=plain -q -ParborRepo="$ARBOR_REPO" jar
(cd "$ARBOR_REPO" && ./gradlew --console=plain -q jars)
unzip -l build/libs/conveyors.jar | grep -q 'META-INF/services/dev.danielstephenson.arbor.api.ArborMod' \
  || { echo "conveyors.jar has no service file" >&2; exit 1; }

step "unit tests (fake world, no server)"
JAVA_HOME="$JAVA_HOME" scripts/unit-test.sh

if [ "${ARBOR_SKIP_SERVER:-}" = 1 ]; then
  step "real server skipped (ARBOR_SKIP_SERVER=1)"
  exit 0
fi

step "real 26.3 server with the bot (fresh world)"
[ -f "$MC_SERVER_JAR" ] || { echo "no server jar at $MC_SERVER_JAR" >&2; exit 1; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/conveyors-check.XXXXXX")"
trap '[ -n "${CONVEYORS_KEEP:-}" ] && echo "kept $WORK" || rm -rf "$WORK"' EXIT
EULA_FILE="${ARBOR_EULA_FILE:-/root/scratch/arbor-server/eula.txt}"
if grep -qs '^eula=true' "$EULA_FILE"; then cp "$EULA_FILE" "$WORK/eula.txt"; fi
ARBOR_SERVER_DIR="$WORK" scripts/run-conveyors-test.sh

step "check.sh: PASS"
