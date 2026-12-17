# Sourced by arbor's scripts/run-test-client.sh (ARBOR_CLIENT_STEPS): builds the Arbor Foundry (scripts/demo-foundry.sh),
# lets it run, takes the hero screenshots and the frames of a camera flyover with the real 26.3 client (Xvfb).
#   ARBOR_HELLO=0 ARBOR_PACK_ZIP=build/conveyors-pack.zip ARBOR_SERVER_MODS=build/libs/conveyors.jar \
#   ARBOR_CLIENT_STEPS=scripts/client-steps-demo.sh ARBOR_SHOTS=<folder> <arbor>/scripts/run-test-client.sh
# then scripts/make-demo-video.sh <folder> turns the frames into docs/media/foundry.webm and foundry.gif.
c() { echo "$*" >&3; }
DEMO_DIR="$(dirname "${BASH_SOURCE[0]}")"
source "$DEMO_DIR/demo-foundry.sh"
sleep 4
c "op ArborDev"; c "gamemode spectator ArborDev"
c "tp ArborDev 18 -40 -8 0 50"
foundry_build
foundry_items
echo "demo: foundry built; warming up"
sleep 45                      # ingots leave the furnaces, ride the collector, climb, reach the Vault

client_key F1; sleep 2         # hide the HUD (hotbar, chat) for the shots and the flyover
shot() { # name x y z yaw pitch settle-seconds
  c "tp ArborDev $2 $3 $4 $5 $6"; sleep "${7:-4}"; client_shot "$1"
}
shot foundry-overview 18 -44 -6 0 52 10
shot foundry-smelters 3 -56.5 -1.5 -20 38
shot foundry-climb 17.5 -57 12.5 -60 22
foundry_items; sleep 1
shot foundry-race -2 -57.5 20 -60 28 2
shot foundry-pigs 5.5 -53 25.5 0 52

# ---- the flyover: keyframes (x y z yaw pitch seconds-to-next), eased; the camera moves at 20 updates a second on a
# clock, and a separate loop grabs frames as fast as the machine allows, named by their time, so the video plays in
# real time whatever the capture rate.
KEYS='18 -40 -8 0 50 5
4 -55 -3 -10 42 4
5 -57 3.5 -90 30 5
17.5 -56 6 90 30 4
18.5 -56.5 12.5 -60 22 5
25 -55.5 13 -60 26 4
33 -56 13 -40 30 5
12 -52 17 0 48 4
-2 -57.5 20 -60 28 5
5.5 -50 25 0 52 5
18 -32 -14 0 45 0'
RATE=20
mkdir -p "$SHOTS/flyover"; rm -f "$SHOTS/flyover"/*
python3 -I - "$RATE" "$KEYS" > "$SHOTS/flyover/path.txt" <<'PY'
import sys
fps = int(sys.argv[1]); keys = [list(map(float, l.split())) for l in sys.argv[2].strip().splitlines()]
def ease(t): return t * t * (3 - 2 * t)
for a, b in zip(keys, keys[1:]):
    n = max(1, int(a[5] * fps))
    dyaw = ((b[3] - a[3] + 180) % 360) - 180
    for i in range(n):
        t = ease(i / n)
        p = [a[j] + (b[j] - a[j]) * t for j in range(3)]
        print("%.3f %.3f %.3f %.2f %.2f" % (p[0], p[1], p[2], a[3] + dyaw * t, a[4] + (b[4] - a[4]) * t))
k = keys[-1]; print("%.3f %.3f %.3f %.2f %.2f" % tuple(k[:5]))
PY
c "tp ArborDev 18 -40 -8 0 50"; sleep 3
( while [ ! -e "$SHOTS/flyover/stop" ]; do
    import -window root -crop 854x480+85+80 +repage "ppm:$SHOTS/flyover/$(date +%s%3N).ppm"
  done ) &
GRAB_PID=$!
python3 -I - "$RATE" "$SHOTS/flyover/path.txt" 3>&3 <<'PY'
import os, sys, time
rate = int(sys.argv[1]); lines = open(sys.argv[2]).read().split("\n")
out = os.fdopen(3, "w", buffering=1)
t0 = time.monotonic(); race = int(rate * 33)      # release the race as the camera turns to it
for i, l in enumerate(x for x in lines if x):
    while time.monotonic() < t0 + i / rate: time.sleep(0.002)
    out.write("tp ArborDev %s\n" % l)
    if i == race:
        out.write("kill @e[type=item,x=-1,y=-62,z=21,dx=26,dy=4,dz=6]\n")
        for k in range(6):
            x = 0.5 + k * 0.9
            for z, item in ((22.5, "iron_ingot"), (24.5, "gold_ingot"), (26.5, "diamond")):
                out.write('summon item %.1f -60 %.1f {Item:{id:"minecraft:%s",count:1},PickupDelay:32767s}\n' % (x, z, item))
PY
sleep 2; touch "$SHOTS/flyover/stop"; wait "$GRAB_PID" 2>/dev/null
client_key F1
echo "demo: $(ls "$SHOTS/flyover"/*.ppm | wc -l) flyover frames in $SHOTS/flyover"
