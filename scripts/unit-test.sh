#!/usr/bin/env bash
# Plain-Java unit tests for the engine (fake world, no server, no framework).
#   JAVA_HOME=<jdk 25> [ARBOR_REPO=<arbor checkout>] scripts/unit-test.sh
set -euo pipefail
cd "$(dirname "$0")/.."
: "${JAVA_HOME:?set JAVA_HOME to a JDK 25}"
if [ -z "${ARBOR_REPO:-}" ]; then ARBOR_REPO=../arbor; [ -d "$ARBOR_REPO" ] || ARBOR_REPO=../mc-arbor; fi
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
"$JAVA_HOME/bin/javac" --release 21 -Xlint:all -Werror -d "$OUT" \
  $(find "$ARBOR_REPO/api/src" -name '*.java') $(find src test -name '*.java')
"$JAVA_HOME/bin/java" -cp "$OUT" dev.danielstephenson.arbor.conveyors.EngineTest
