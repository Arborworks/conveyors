# Sourced by arbor's scripts/run-test-client.sh (ARBOR_CLIENT_STEPS): builds a small factory next to spawn and
# takes the README screenshots (and the frames of the GIF) with the real client.
#   ARBOR_HELLO=0 ARBOR_PACK_ZIP=build/conveyors-pack.zip ARBOR_SERVER_MODS=build/libs/conveyors.jar \
#   ARBOR_CLIENT_STEPS=scripts/client-steps-shots.sh ARBOR_SHOTS=docs/media <arbor>/scripts/run-test-client.sh
c() { echo "$*" >&3; }
items() { # item x z count dx dz: a few single items along a line, no pickup
  local n=$4 i; for i in $(seq 0 $((n - 1))); do
    c "summon item $(echo "$2 + $i * $5" | bc -l) -60 $(echo "$3 + $i * $6" | bc -l) {Item:{id:\"minecraft:$1\",count:1},PickupDelay:32767s}"
  done; }
c "time set noon"; c "weather clear"; c "gamemode creative ArborDev"; c "tp ArborDev 0.5 -60 0.5 0 0"
sleep 2
# the ring of amber belts, a chest -> inserter -> cobalt belts -> inserter -> chest line, a climb
c "conveyors line belt 4 -60 -3 east 8"; c "conveyors line belt 12 -60 -3 south 6"
c "conveyors line belt 12 -60 3 west 8"; c "conveyors line belt 4 -60 3 north 6"
c "setblock 4 -60 8 minecraft:chest[facing=east]"; c "setblock 14 -60 8 minecraft:chest[facing=west]"
c "conveyors place inserter 5 -60 8 east"; c "conveyors line express_belt 6 -60 8 east 7"; c "conveyors place inserter 13 -60 8 east"
c "item replace block 4 -60 8 container.0 with minecraft:iron_ingot 64"
c "item replace block 4 -60 8 container.1 with minecraft:gold_ingot 64"
c "item replace block 4 -60 8 container.2 with minecraft:redstone 64"
c "item replace block 4 -60 8 container.3 with minecraft:diamond 20"
c "setblock 9 -61 14 minecraft:stone"; c "setblock 9 -60 14 minecraft:stone"
c "conveyors line fast_belt 4 -60 14 east 5"; c "conveyors place fast_belt 9 -59 14 east"; c "conveyors line fast_belt 10 -59 14 east 3"
# three tiers side by side, a corner and a side-load
c "conveyors line belt 4 -60 18 east 10"; c "conveyors line fast_belt 4 -60 20 east 10"; c "conveyors line express_belt 4 -60 22 east 10"
c "conveyors line belt 4 -60 26 east 10"; c "conveyors line belt 9 -60 32 north 6"
for i in $(seq 0 11); do
  c "summon item $(echo "4.5 + $i * 0.6" | bc -l) -60 -2.5 {Item:{id:\"minecraft:iron_ingot\",count:1},PickupDelay:32767s}"
  c "summon item 12.5 -60 $(echo "-2.5 + $i * 0.4" | bc -l) {Item:{id:\"minecraft:gold_ingot\",count:1},PickupDelay:32767s}"
done
sleep 5
c "gamemode spectator ArborDev"
c "tp ArborDev 8.5 -52 11 180 58"; sleep 14; client_shot belts-overview
c "tp ArborDev 10.8 -57.6 -0.5 150 38"; sleep 5; client_shot belts-corner
c "tp ArborDev 9.5 -57.8 11.2 180 40"; sleep 4; client_shot inserters
c "tp ArborDev 8.0 -57.3 17.2 165 28"; sleep 4; client_shot climb
# a straight line carrying items, and the GIF frames (a close, steady camera)
items iron_ingot 4.5 18.5 6 1.2 0; items gold_ingot 4.7 20.5 6 1.2 0; items diamond 4.9 22.5 6 1.2 0
c "tp ArborDev 2.0 -57.6 20.5 -90 34"; sleep 2; client_shot three-tiers
items coal 4.5 26.5 4 0.8 0; items copper_ingot 9.5 31.9 3 0 -0.8
c "tp ArborDev 6.8 -58.3 29.5 -150 40"; sleep 2; client_shot side-load
c "tp ArborDev 7.5 -58.9 17.5 180 45"; items iron_ingot 4.5 18.5 3 1.5 0; sleep 1
mkdir -p "$SHOTS/frames"
for f in $(seq -w 1 24); do import -window root "$SHOTS/frames/f$f.png"; done
echo "frames: $SHOTS/frames"
