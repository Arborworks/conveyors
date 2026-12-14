package dev.danielstephenson.arbor.conveyors;

import dev.danielstephenson.arbor.api.ArborMod;
import dev.danielstephenson.arbor.api.ArgType;
import dev.danielstephenson.arbor.api.BlockPos;
import dev.danielstephenson.arbor.api.CommandSender;
import dev.danielstephenson.arbor.api.Content;
import dev.danielstephenson.arbor.api.ItemHandle;
import dev.danielstephenson.arbor.api.ItemSpec;
import dev.danielstephenson.arbor.api.ItemView;
import dev.danielstephenson.arbor.api.Location;
import dev.danielstephenson.arbor.api.ModContext;
import dev.danielstephenson.arbor.api.Player;
import dev.danielstephenson.arbor.api.RecipeSpec;
import dev.danielstephenson.arbor.api.Server;
import java.util.EnumMap;
import java.util.Locale;
import java.util.Map;

/**
 * Conveyors: belts (three tiers) and inserters for Arbor, as virtual blocks (design A0): the world only ever
 * holds vanilla stand-in blocks, the mod keeps the identity records beside the world (see {@link Kind}).
 */
public final class ConveyorsMod implements ArborMod {
    private static final String RECORDS_KEY = "blocks.v1";

    private ModContext ctx;
    private Index index;
    private Engine engine;
    private Config cfg;
    private final Map<Kind, ItemHandle> items = new EnumMap<>(Kind.class);

    @Override
    public String id() {
        return "conveyors";
    }

    @Override
    public void onLoad(ModContext context) {
        this.ctx = context;
        Config cfg = new Config(context.config());
        this.cfg = cfg;
        Content content = context.content();
        for (Kind k : Kind.values()) {
            items.put(k, content.item(k.itemId, ItemSpec.stand(k.standInBlock).name(k.displayName).model(k.model)
                    .lore(k.belt ? "Place on the floor. Moves what lies on it the way you looked." : "Moves one item at a time from behind to in front.")));
        }
        recipes(content);
        index = new Index();
        engine = new Engine(index, cfg, items, context.logger());
        context.logger().info("loaded: belts (amber " + cfg.speed[0] + ", crimson " + cfg.speed[1] + ", cobalt " + cfg.speed[2]
                + " blocks/s), inserter every " + cfg.inserterPeriodTicks + " ticks, /conveyors");
        if (context.side() != dev.danielstephenson.arbor.api.Side.SERVER) {
            return;
        }
        String text = context.serverData().get(RECORDS_KEY, "");
        int bad = index.load(text);
        context.logger().info("identity records: " + index.size() + " belt/inserter position(s) read" + (bad > 0 ? ", " + bad + " bad line(s) skipped" : ""));
        if (bad > 0) {
            // The next save rewrites the records with only the good lines: keep the original so nothing is lost for good.
            String keep = RECORDS_KEY + ".bad-" + System.currentTimeMillis();
            context.serverData().set(keep, text);
            context.logger().warn("kept the unreadable records as server data key " + keep);
        }
        context.events().onTick(engine::tick);
        context.events().onWorldSaved(w -> save());
        context.events().onServerStopping(s -> save());
        context.events().onBeforeBlockPlace(this::onPlace);
        context.events().onBeforeBlockBreak(this::onBreak);
        context.events().onBeforeBlockInteract(this::onInteract);
        registerCommands();
    }

    private void recipes(Content content) {
        content.recipe("conveyors:belt", RecipeSpec.shaped("conveyors:belt", 6, "III", "RRR")
                .key('I', "minecraft:iron_ingot").key('R', "minecraft:redstone"));
        content.recipe("conveyors:fast_belt", RecipeSpec.shaped("conveyors:fast_belt", 6, "GGG", "RIR")
                .key('G', "minecraft:gold_ingot").key('R', "minecraft:redstone").key('I', "minecraft:iron_ingot"));
        content.recipe("conveyors:express_belt", RecipeSpec.shaped("conveyors:express_belt", 6, "DDD", "RGR")
                .key('D', "minecraft:diamond").key('R', "minecraft:redstone").key('G', "minecraft:gold_ingot"));
        content.recipe("conveyors:inserter", RecipeSpec.shaped("conveyors:inserter", 1, "IRI", " I ")
                .key('I', "minecraft:iron_ingot").key('R', "minecraft:redstone"));
    }

    private void save() {
        if (index.saveNeeded) {
            ctx.serverData().set(RECORDS_KEY, index.serialize());
            index.saveNeeded = false;
        }
    }

    private static Location centre(String dimension, int x, int y, int z) {
        return new Location(dimension, x + 0.5, y + 0.5, z + 0.5, 0f, 0f);
    }

    // ---- placing: the game places the stand-in; one tick later the mod sets the exact state and the record ----

    private void onPlace(dev.danielstephenson.arbor.api.CancellableBlockEvent ev) {
        Player player = ev.player();
        ItemView held = player.heldItem();
        Kind kind = held.arborId().map(Kind::byItemId).orElse(null);
        if (kind == null) {
            return;
        }
        String dim = ev.dimension();
        BlockPos pos = ev.pos();
        Dir dir = Dir.fromYaw(player.location().yaw());
        ctx.scheduler().runLater(0, () -> finishPlace(player, kind, dim, pos, dir));
    }

    private void finishPlace(Player player, Kind kind, String dim, BlockPos pos, Dir dir) {
        Server server = ctx.server();
        Location at = centre(dim, pos.x(), pos.y(), pos.z());
        String state = server.blockState(at).orElse("");
        if (!state.startsWith(kind.standInBlock + "[") || index.get(dim, pos.x(), pos.y(), pos.z()) != null) {
            return;   // the game did not place it (refused or cancelled), or this spot is a belt already
        }
        if (kind.belt && !state.contains("face=floor")) {
            // a button put on a wall or ceiling: belts only lie on floors; take it back
            server.setBlockState(at, "minecraft:air", false);
            if (!player.creative()) {
                items.get(kind).give(player, 1);
            }
            player.sendActionBar("Belts go on the floor");
            return;
        }
        server.setBlockState(at, kind.state(dir), false);
        index.put(dim, pos.x(), pos.y(), pos.z(), kind, dir);
        ctx.logger().info(player.name() + " placed " + kind.name + " facing " + dir.id + " at " + dim + " " + pos);
    }

    private void onBreak(dev.danielstephenson.arbor.api.CancellableBlockEvent ev) {
        BlockPos p = ev.pos();
        Index.Entry e = index.get(ev.dimension(), p.x(), p.y(), p.z());
        if (e == null) {
            return;
        }
        if (!removeBlock(ev.dimension(), e)) {
            return;   // a stale record (the stand-in was replaced): the record is gone, the vanilla break goes ahead
        }
        ev.cancel();   // the mod removed it itself, so the plain stand-in is never dropped
        if (!ev.player().creative() || cfg.dropInCreative) {
            items.get(e.kind).drop(new Location(ev.dimension(), p.x() + 0.5, p.y() + 0.3, p.z() + 0.5, 0f, 0f), 1);
        }
        ctx.logger().info(ev.player().name() + " broke " + e.kind.name + " at " + ev.dimension() + " " + p);
    }

    /**
     * Clears the stand-in and the record. Only the mod's own stand-in is turned into air: if the block there is
     * something else now (an explosion or piston took the belt and a chest was put there before the next verify),
     * only the stale record is dropped and the block is left alone. Returns whether the stand-in was removed.
     */
    private boolean removeBlock(String dim, Index.Entry e) {
        Location at = centre(dim, e.x, e.y, e.z);
        java.util.Optional<String> state = ctx.server().blockState(at);
        index.remove(dim, e.x, e.y, e.z);
        if (state.isEmpty() || !e.kind.matches(state.get(), e.dir)) {
            ctx.logger().info("record at " + dim + " " + e.x + ", " + e.y + ", " + e.z + " (" + e.kind.name
                    + ") dropped: the block is not the stand-in any more, left as it is");
            return false;
        }
        ctx.server().setBlockState(at, "minecraft:air", false);
        return true;
    }

    private void onInteract(dev.danielstephenson.arbor.api.BlockInteractEvent ev) {
        BlockPos p = ev.pos();
        Index.Entry e = index.get(ev.dimension(), p.x(), p.y(), p.z());
        if (e == null || ev.player().sneaking()) {
            return;
        }
        ev.cancel();   // no button press, no crafter screen, no repeater-style tweaking
        if (ev.hand().equals("MAIN_HAND") && ev.player().heldItem().isEmpty()) {
            ev.player().sendActionBar(e.kind.displayName + ", facing " + e.dir.id);
        }
    }

    // ---- /conveyors ----

    private void registerCommands() {
        ctx.commands().command("conveyors").optionalArgument("sub", ArgType.WORD)
                .optionalArgument("a", ArgType.WORD).optionalArgument("b", ArgType.WORD)
                .optionalArgument("c", ArgType.WORD).optionalArgument("d", ArgType.WORD)
                .optionalArgument("e", ArgType.WORD).optionalArgument("f", ArgType.WORD)
                .executes(this::command);
    }

    private static String arg(CommandSender s, String name) {
        return s.args().has(name) ? s.args().string(name) : null;
    }

    private void command(CommandSender s) {
        String sub = arg(s, "sub");
        if (sub == null || sub.equals("help")) {
            s.reply("Conveyors: /conveyors stats | give <belt|fast_belt|express_belt|inserter> [count] [player] (operators)"
                    + " | place <kind> <x> <y> <z> <north|east|south|west> | line <kind> <x> <y> <z> <dir> <length> | remove <x> <y> <z> (operators)");
            return;
        }
        try {
            switch (sub.toLowerCase(Locale.ROOT)) {
                case "stats" -> stats(s);
                case "give" -> give(s);
                case "place" -> place(s, 1);
                case "line" -> place(s, parse(s, "f", "length", 1, 512));
                case "remove" -> remove(s);
                default -> s.reply("Unknown subcommand '" + sub + "'. Try /conveyors help");
            }
        } catch (IllegalArgumentException e) {
            s.reply(e.getMessage());
        }
    }

    private static int parse(CommandSender s, String name, String label, int min, int max) {
        String v = arg(s, name);
        if (v == null) {
            throw new IllegalArgumentException("Missing " + label);
        }
        try {
            int n = Integer.parseInt(v);
            if (n < min || n > max) {
                throw new IllegalArgumentException(label + " must be " + min + " to " + max);
            }
            return n;
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException(label + " must be a whole number: " + v);
        }
    }

    private static Kind kindArg(CommandSender s, String name) {
        Kind k = arg(s, name) == null ? null : Kind.byName(arg(s, name).toLowerCase(Locale.ROOT));
        if (k == null) {
            throw new IllegalArgumentException("Kind must be belt, fast_belt, express_belt or inserter");
        }
        return k;
    }

    private void stats(CommandSender s) {
        int belts = 0;
        int inserters = 0;
        for (var chunks : index.dimensions().values()) {
            for (Index.Chunk c : chunks.values()) {
                for (Index.Entry e : c.entries.values()) {
                    if (e.kind.belt) {
                        belts++;
                    } else {
                        inserters++;
                    }
                }
            }
        }
        double avg = engine.ticksMeasured == 0 ? 0 : engine.totalNanos / 1e6 / engine.ticksMeasured;
        s.reply(String.format(Locale.ROOT, "Conveyors: %d belt(s), %d inserter(s) in %d loaded chunk(s); last tick: %d entities looked at,"
                        + " %d item(s) pushed, %.3f ms (average %.3f ms, peak %.3f ms)",
                belts, inserters, engine.activeChunks(), engine.lastExamined, engine.lastItems, engine.lastNanos / 1e6, avg,
                engine.maxNanos / 1e6));
        s.reply("Totals: " + engine.itemsMoved + " item pushes, " + engine.entitiesCarried + " carries, "
                + engine.extracted + " items put on belts by inserters, " + engine.inserted + " items taken off belts by inserters");
    }

    private void give(CommandSender s) {
        if (!s.hasPermission(2)) {
            s.reply("You need to be an operator");
            return;
        }
        Kind kind = kindArg(s, "a");
        int count = arg(s, "b") == null ? 1 : parse(s, "b", "count", 1, 64);
        Player target = arg(s, "c") != null ? ctx.server().player(arg(s, "c")).orElse(null) : s.player().orElse(null);
        if (target == null) {
            throw new IllegalArgumentException("Name a player online: /conveyors give <kind> [count] <player>");
        }
        items.get(kind).give(target, count);
        s.reply("Gave " + count + " x " + kind.displayName + " to " + target.name());
    }

    private String dimensionOf(CommandSender s) {
        return s.player().map(p -> p.location().dimension()).orElse(Location.OVERWORLD);
    }

    private void place(CommandSender s, int length) {
        if (!s.hasPermission(2)) {
            s.reply("You need to be an operator");
            return;
        }
        Kind kind = kindArg(s, "a");
        int x = parse(s, "b", "x", -30_000_000, 30_000_000);
        int y = parse(s, "c", "y", -2048, 2047);
        int z = parse(s, "d", "z", -30_000_000, 30_000_000);
        Dir dir = arg(s, "e") == null ? null : Dir.byId(arg(s, "e").toLowerCase(Locale.ROOT));
        if (dir == null) {
            throw new IllegalArgumentException("Direction must be north, east, south or west");
        }
        String dim = dimensionOf(s);
        int placed = 0;
        for (int i = 0; i < length; i++) {
            int px = x + dir.dx * i;
            int pz = z + dir.dz * i;
            if (index.get(dim, px, y, pz) == null && ctx.server().setBlockState(centre(dim, px, y, pz), kind.state(dir), true)) {
                index.put(dim, px, y, pz, kind, dir);
                placed++;
            }
        }
        s.reply("Placed " + placed + " of " + length + " " + kind.name + " facing " + dir.id + " (a spot that is not free or has no floor is skipped)");
        ctx.logger().info(s.name() + " placed " + placed + " " + kind.name + " facing " + dir.id + " from " + x + ", " + y + ", " + z);
    }

    private void remove(CommandSender s) {
        if (!s.hasPermission(2)) {
            s.reply("You need to be an operator");
            return;
        }
        int x = parse(s, "a", "x", -30_000_000, 30_000_000);
        int y = parse(s, "b", "y", -2048, 2047);
        int z = parse(s, "c", "z", -30_000_000, 30_000_000);
        String dim = dimensionOf(s);
        Index.Entry e = index.get(dim, x, y, z);
        if (e == null) {
            s.reply("No belt or inserter there");
            return;
        }
        if (removeBlock(dim, e)) {
            s.reply("Removed the " + e.kind.name + " (no item dropped)");
        } else {
            s.reply("The block there is not a " + e.kind.name + " any more; dropped the old record and left the block alone");
        }
    }
}
