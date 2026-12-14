# README screenshot: right-clicking a belt (a virtual block) with an empty hand, with the real 26.3 client, headless.
#   ARBOR_HELLO=0 ARBOR_PACK_ZIP=build/conveyors-pack.zip ARBOR_SERVER_MODS=build/libs/conveyors.jar \
#   ARBOR_CLIENT_STEPS=scripts/client-steps-vblocks.sh ARBOR_SHOTS=<folder> <arbor>/scripts/run-test-client.sh
c() { echo "$*" >&3; }
wait_client 'joined a world or server' 60
sleep 14
c "op ArborDev"; c "gamemode creative ArborDev"; c "time set noon"; c "weather clear"
c "conveyors line belt 2 -60 2 east 6"; c "conveyors line fast_belt 2 -60 4 east 6"; c "conveyors line express_belt 2 -60 6 east 6"
c "clear ArborDev"
for i in 0 1 2 3 4 5; do c "summon item $(echo "2.5 + $i * 1.0" | bc -l) -60 4.5 {Item:{id:\"minecraft:gold_ingot\",count:1},PickupDelay:32767s}"; done
c "tp ArborDev 3.5 -60 2.5 0 40"; sleep 3      # looking at the amber belt two blocks ahead
xdotool mousemove 512 320; sleep 1
xdotool click 3; sleep 1                         # the belt answers in the action bar; it never presses the button
client_shot belt-use
