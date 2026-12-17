# Conveyors

Factorio-inspired conveyor belts and inserters for [Arbor](https://github.com/Arborworks/arbor), the Java-agent mod loader for Minecraft 26.3 (no Mixin, no registry changes). A server mod: players join with a **vanilla client** (the optional resource pack makes it pretty).

![Belts carrying items, and a chest, inserter, belt, inserter, chest line](docs/media/inserters.png)

* **Belts**, three tiers (amber, crimson, cobalt) of 1.5, 3 and 4.5 blocks per second. Flat, walkable, directional. Dropped items on a belt slide the way it points, from belt to belt, around corners, side-loading into another belt, and up one block.
* **Inserters** move one item per swing from the block behind them (chest, barrel, furnace output...) onto the belt in front, or from the belt behind them into the container in front.
* Players and mobs standing on a belt are carried, gently.
* Crafted: three belt recipes (iron, gold, diamond, all with redstone) and the inserter. `/conveyors` has help, `give`, `stats`.
* Removing the mod leaves a **plain vanilla world**: the blocks are ordinary buttons and crafters.

## Install

1. Arbor 0.8.0 or later on the server.
2. Put `conveyors.jar` in the server's `mods/` folder (build it with `./gradlew -ParborRepo=<arbor checkout> jar`, or `./check.sh`).
3. Optional, recommended: the resource pack, so belts and inserters look like belts and inserters. Build it with `python3 scripts/build_pack.py conveyors-pack.zip` (needs Pillow), host the zip anywhere, and point `server.properties` at it:

   ```properties
   resource-pack=https://example.org/conveyors-pack.zip
   resource-pack-sha1=<sha1 of the zip>
   ```

   Without the pack a belt is a crimson, warped or polished blackstone button lying on the floor and an inserter is a crafter; everything still works.

## Recipes

Shaped crafting-table recipes, added through Arbor's recipe API (they show up in the recipe book).

| Item | Recipe (I iron ingot, G gold ingot, D diamond, R redstone) | Makes |
|------|-------------------------------------------------------------|-------|
| Amber Conveyor Belt (1.5 blocks/s) | `III` / `RRR` | 6 |
| Crimson Fast Conveyor Belt (3 blocks/s) | `GGG` / `RIR` | 6 |
| Cobalt Express Conveyor Belt (4.5 blocks/s) | `DDD` / `RGR` | 6 |
| Inserter | `IRI` / ` I ` | 1 |

The cost rises with the tier. Recipes cannot ask for "the previous belt" (the game matches ingredients by item, and a belt is a button underneath), so a tier is not an upgrade of the one below; see the limits.

## Using it

* **Belts** go on the floor. A belt moves things the way **you were looking** when you placed it (north, east, south or west by your yaw). Placing one on a wall or ceiling gives the item back.
* **Inserters** also face the way you looked: they take from the block **behind** them and put it in the block **in front**. Two jobs:
  * container behind, belt in front: one item from the first non-empty slot the container offers (a furnace offers its output, `down` face like a hopper below it) is put down in the middle of the belt;
  * belt behind, container in front: one item lying on the belt cell is inserted with the game's hopper rules (a furnace takes fuel through its sides and anything smeltable through the top). If the container is full, the item stays on the belt.
* Right-clicking a belt or inserter shows what it is and its direction (it never presses the button or opens the crafter); sneak-click to build against it. Breaking one drops the mod item and clears its record.
* **Climbing**: a belt that ends in front of a block with a belt on top of it hops items up one block. Items falling off the end of a belt onto a lower belt simply land on it. Longer climbs need a belt on each step.
* **Corners and side-loads** need no special pieces: an item that enters a belt cell is pushed along that cell's direction and nudged to one of its two lanes (a side lane, chosen per item).

Commands (`/conveyors`):

| | |
|-|-|
| `help` | the list |
| `stats` | belts, inserters, loaded chunks, the last tick's cost and the average |
| `give <belt\|fast_belt\|express_belt\|inserter> [count] [player]` | operators |
| `place <kind> <x> <y> <z> <north\|east\|south\|west>` and `line <kind> <x> <y> <z> <dir> <length>` | operators: builders' shortcuts (need a free spot with a floor) |
| `remove <x> <y> <z>` | operators: removes a belt or inserter without dropping it |

## Configuration (`config/conveyors.properties`)

| Key | Default | |
|-----|---------|-|
| `speed-basic`, `speed-fast`, `speed-express` | 1.5, 3.0, 4.5 | blocks per second |
| `inserter-period-ticks` | 12 | ticks between two swings of one inserter |
| `entity-budget-per-tick` | 256 | entities looked at per tick over all belts; chunks are served round-robin, so a huge factory slows down gently instead of lagging the server |
| `carry-players`, `carry-mobs` | true, true | whether belts push players / other entities |
| `carry-strength` | 0.25 | the push, as a fraction of the belt speed added per tick |
| `lane-offset` | 0.18 | distance of an item's lane from the belt's middle |
| `keep-items-alive` | true | items on belts do not despawn (their despawn timer is pushed out every second) |
| `drop-in-creative` | false | creative players get the item back too when they break a belt (off, as in vanilla; the check turns it on) |
| `stats-log-seconds` | 0 | print a tick-time line every n seconds |
| `verify-period-ticks` | 100 | how old a vanilla stand-in drop may be to be swapped for the mod item after Arbor drops a stale record (Arbor itself judges every record within about 100 ticks) |

## How it works, and why saves stay vanilla

Belts and inserters are **virtual blocks** (Arbor's design A0): the world holds an ordinary vanilla block state and Arbor keeps the identity record of which positions are belts or inserters (Arbor's `Content.virtualBlock`, [Virtual blocks](https://github.com/Arborworks/arbor/blob/main/docs/hooks.md)), in `arbor-data/conveyors/blocks/` beside the world (never inside it), written atomically within about a second of a change and checked against the world: a record whose block was changed by anything else is dropped, never applied. The stand-ins were picked so that nothing a player normally builds is mistaken for one, and so the resource pack can restyle them without touching vanilla blocks:

* **Belts**: floor-mounted `crimson_button`, `warped_button` and `polished_blackstone_button` (`face=floor`, `facing` = the way items move). Nobody mounts these buttons on floors in normal play; a button has four facings, no collision (so a belt is flat and walkable and items rest on the floor beneath it), and a vanilla item the game itself knows how to place. The three materials are the three tiers.
* **Inserters**: `crafter[crafting=true,orientation=<way>_up]`. In vanilla `crafting=true` is a six-tick pulse and never a resting state, so no crafter in the wild is mistaken for an inserter, and the crafter is a normal, survival-placeable block.

The pack only overrides those variants (`face=floor,facing=*` on the three buttons, `crafting=true` on the crafter); every other button and crafter keeps its vanilla model.

If the mod is removed, the buttons and crafters stay as plain blocks and the item stacks keep their vanilla stand-in item with a `custom_data` tag. Nothing non-vanilla is written to chunks or items. If a record and the world disagree (a belt washed away, replaced by a command, a restored backup) the record is dropped, not applied, and when the stand-in item dropped, it is swapped for the mod item.

## Moving from earlier builds

Before Arbor's virtual blocks this mod kept its own `blocks.v1` records in `arbor-data/conveyors/server.properties`. On the first start with Arbor 0.8.0 they are adopted into Arbor's records (`migrated N record(s)` in the log); Arbor then judges each one when its chunk loads, so belts that were already gone are dropped, not applied. The old text is never deleted: it stays under `blocks.v1`, and `blocks.v1.migrated` marks that the move was saved. `scripts/run-migration-test.sh` proves it on a world made by the previous build (belts and inserters kept, two stale records dropped, the blocks they pointed at left alone).

## Performance

Belts cost nothing in unloaded chunks and almost nothing in chunks without items. Per tick the mod asks for the entities inside the bounding box of each loaded chunk's belts (one query per chunk), looks at no more than `entity-budget-per-tick` of them, and sends each item on a belt one velocity update. Measured on the check's real server, one thread of a busy dev machine, everything the mod does in a tick:

| Belts and inserters | Items on belts | Mod time per tick (average) | Peak |
|---------------------|----------------|-----------------------------|------|
| 4 | 0 | 0.09 ms | 0.3 ms |
| 689 (25 loaded chunks) | 165 | 2.2 to 3.0 ms | 3.5 to 9.5 ms |

(`stats-log-seconds=5` prints these lines; `/conveyors stats` shows them live.) A tick is 50 ms. The cost is dominated by the reflective entity reads (about 12 microseconds per item).

## The Arbor Foundry (demo)

![The Arbor Foundry: ore chests, inserters, belts and furnaces feeding an express collector that climbs onto a bridge](docs/media/foundry.webp)

A demonstration factory built only with this mod and vanilla blocks, filmed with an unmodified 26.3 client and the
resource pack (a 57-second flyover, real time):

* **Smelters**: three rows (raw iron, gold, copper) of ore chest -> inserter -> amber belt -> inserter -> furnace ->
  inserter -> crimson belt, side-loading onto
* **the Collector**: a cobalt express belt that turns a corner, climbs two steps onto a stone bridge, drops off the end
  and fills the Vault through an inserter;
* **Belt tiers**: 1.5, 3 and 4.5 blocks per second side by side, items released together;
* **Pig Express**: a fenced ring of belts carrying pigs round and round.

| | |
|-|-|
| ![Smelters](docs/media/foundry-smelters.png) | ![The climb](docs/media/foundry-climb.png) |
| ![Belt tiers](docs/media/foundry-race.png) | ![Pig Express](docs/media/foundry-pigs.png) |

Play it yourself: `JAVA_HOME=<JDK 25> MC_SERVER_JAR=<official 26.3 server jar> ARBOR_SERVER_DIR=<folder with your accepted eula.txt> scripts/run-demo-server.sh`
starts a local server (127.0.0.1, offline mode) with Arbor, this mod and
the pack, builds the foundry and gives you its console; join `localhost:25800` with a vanilla 26.3 client. The builder
alone is `scripts/demo-foundry.sh` (`--print` lists the console commands). The media is made with
`scripts/client-steps-demo.sh` (Arbor's real-client harness) and `scripts/make-demo-video.sh`.

## Screenshots

All taken with the real 26.3 client with the pack, headless (`scripts/client-steps-shots.sh`, `scripts/client-steps-ui.sh`).

![Items gliding along an amber belt](docs/media/belt.gif)

*Items sliding along a belt (frames from the real client).*

**Three tiers side by side** (amber 1.5, crimson 3, cobalt 4.5 blocks/s), carrying iron, gold and diamonds:

![three tiers](docs/media/three-tiers.png)

**A corner** of an amber ring, with ingots riding round it:

![corner](docs/media/belts-corner.png)

**Side-loading**: the belt coming in from the side feeds items onto the main belt:

![side-load](docs/media/side-load.png)

**Inserters**: chest, inserter, cobalt belt, inserter, chest (items go left to right):

![inserters](docs/media/inserters.png)

**Climbing** one block (stone step with a belt on top):

![climb](docs/media/climb.png)

**Overview** of the test factory:

![overview](docs/media/belts-overview.png)

**Virtual blocks**: belts of three tiers placed by the mod on Arbor's virtual blocks (the world holds only buttons; `scripts/client-steps-vblocks.sh`):

![belts as virtual blocks](docs/media/belts-virtual-blocks.png)

**Crafting**: the ingredients for the recipes in the table above, in a survival inventory at a crafting table:

![crafting table](docs/media/crafting-table-ingredients.png)

**`/conveyors help`** in the chat:

![help](docs/media/help.png)

## Limits (v1)

* **Belts are not an inventory.** Items are ordinary dropped item entities moved by velocity: there is no lane spacing, items of the same kind that touch merge into one stack (counts are kept), and a belt full of items is limited by the game's entity cap. Items still despawn after about 27 minutes off belts (once they have been on one).
* **Only dropped items** are moved; no item frames, minecarts or players' inventories.
* **One block of climb at a time,** and only straight up from the end of a belt (a belt must be on the block ahead and one up).
* **Players are pushed, not carried:** the client owns a player's movement, so the push is a nudge and walking against a fast belt works.
* **Recipes cannot require a mod item** (Arbor limit): tiers do not upgrade from each other. A plain stand-in item (a crimson button) can not be turned into a belt either, because the mod item is distinguished by its `custom_data`.
* **A belt that is destroyed without a player** (washed away by water) drops the plain stand-in button; Arbor notices within about 100 ticks and drops the record, and the mod then swaps one fresh stand-in drop next to it (see `verify-period-ticks`) for the mod item. Pistons and explosions do not destroy belts or inserters: Arbor protects them. A hopper or a player that grabs the button first keeps a plain button.
* **Inserters:** one item per swing; container to container is not supported (the item needs a belt on one side); the crafter underneath accepts hoppers and redstone like any crafter (a hopper pointing into an inserter fills its hidden crafter inventory, which drops when the inserter breaks).
* **Records are written about a second after a change** (atomic files, kill -9 safe). After a crash that loses recent chunks, the records of the lost blocks are dropped when their chunk loads; a crash that loses a record but keeps the block leaves a plain button (the world stays valid, the mod items are not returned).
* **Survival digging is not covered by the check:** the scripted client cannot dig in survival, so the check proves the item drop with `drop-in-creative=true`, which runs the same code.
* Vanilla clients without the resource pack see buttons and crafters. Belts under a pack look right only if the client accepts the server's pack.

## Building and testing

```
JAVA_HOME=<jdk 25> ./check.sh        # builds, then proves the mod on a real 26.3 server on a fresh temporary world
```

`ARBOR_REPO` points at an Arbor checkout (default `../arbor`, else `../mc-arbor`). The check also runs the unit tests (inserter rules in a fake world, no server needed); `scripts/unit-test.sh` runs them alone, with the same two variables. On the real server the check proves: the recipes exist; belts of three tiers and the inserter are placed by real use-item-on-block packets; breaking returns the mod items; an item travels a line, a corner and a side-load in the expected time; chest to belt to chest moves 35 items with the total unchanged in motion (three same-tick snapshots) and a named item arriving with its component; a full chest takes nothing; a furnace gives output and takes input and fuel; 689 belts with 165 items circulate for 20+ seconds with the item total constant; a restart reads the records back, and so does a start after a SIGKILL; and with the mod removed the plain game loads the world without a warning.

## License

Code: MIT (`LICENSE`). Textures, models and the resource pack JSON, all drawn by `scripts/build_pack.py`: CC0 (public domain). Factorio is a trademark of Wube Software; nothing of its art, names or code is used here, it is only an inspiration.
