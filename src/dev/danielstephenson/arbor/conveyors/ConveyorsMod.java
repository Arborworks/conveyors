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
import dev.danielstephenson.arbor.api.VirtualBlock;
import dev.danielstephenson.arbor.api.VirtualBlockRecord;
import dev.danielstephenson.arbor.api.VirtualBlockSpec;
import java.util.EnumMap;
import java.util.Locale;
import java.util.Map;

/**
 * Conveyors: belts (three tiers) and inserters for Arbor, as virtual blocks (design A0): the world only ever
 * holds vanilla stand-in blocks, the mod keeps the identity records beside the world (see {@link Kind}).
 */
public final class ConveyorsMod implements ArborMod {
    /** Where this mod kept its own records before it moved to Arbor's virtual blocks (tab separated lines). */
    private static final String LEGACY_KEY = "blocks.v1";
    private static final String MIGRATED_KEY = "blocks.v1.migrated";

    private ModContext ctx;
    private Index index;
    private Engine engine;
    private Config cfg;
    private final Map<Kind, ItemHandle> items = new EnumMap<>(Kind.class);
    private final Map<Kind, VirtualBlock> blocks = new EnumMap<>(Kind.class);
    private String legacyText;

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
        for (Kind k : Kind.values()) {
            blocks.put(k, defineBlock(content, k));
        }
        migrateLegacyRecords();
        for (VirtualBlockRecord r : content.virtualBlockRecords()) {
            Kind k = Kind.byItemId(r.id());
            Dir d = Kind.dirOf(r.state());
            if (k != null && d != null) {
                index.put(r.dimension(), r.x(), r.y(), r.z(), k, d);
            }
        }
        context.logger().info("identity records: " + index.size() + " belt/inserter position(s) read");
        context.events().onTick(engine::tick);
        context.events().onWorldSaved(w -> finishMigration());
        context.events().onServerStopping(s -> finishMigration());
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

    /**
     * One virtual block per kind (design A0): the stand-in state, the item that places it and is dropped, and the handlers.
     * Arbor keeps the identity records and judges them against the world; the index here only follows them.
     */
    private VirtualBlock defineBlock(Content content, Kind k) {
        VirtualBlockSpec spec = VirtualBlockSpec.stand(k.standInBlock).name(k.displayName).item(k.itemId)
                .dropInCreative(cfg.dropInCreative).ignoring("powered", "triggered");
        return content.virtualBlock(k.itemId, spec)
                .onPlace(ev -> {
                    if (k.belt && !ev.state().contains("face=floor")) {
                        ev.player().sendActionBar("Belts go on the floor");   // a button put on a wall or ceiling: take it back
                        return null;
                    }
                    return k.state(Dir.fromYaw(ev.yaw()));
                })
                .onPlaced(r -> {
                    Dir d = Kind.dirOf(r.state());
                    index.put(r.dimension(), r.x(), r.y(), r.z(), k, d == null ? Dir.NORTH : d);
                })
                .onBreak(ev -> index.remove(ev.dimension(), ev.pos().x(), ev.pos().y(), ev.pos().z()))
                .onUse(this::onUse)
                .onStale(r -> {
                    Index.Entry e = index.get(r.dimension(), r.x(), r.y(), r.z());
                    if (e != null) {
                        index.remove(r.dimension(), r.x(), r.y(), r.z());
                        engine.recoverDrop(ctx.server(), r.dimension(), e);
                    }
                });
    }

    /**
     * Moves the records this mod kept itself before Arbor 0.8.0 virtual blocks (server data {@code blocks.v1}, one tab
     * separated line per belt or inserter: dimension, x, y, z, kind, direction) into Arbor's records. The old text is
     * never deleted: once Arbor has saved the new records (world save or stop) it is copied to {@code blocks.v1.migrated}
     * and left under its old key too. Adopted records are judged by Arbor when their chunk loads, so a belt that was
     * already gone is dropped there, not here.
     */
    private void migrateLegacyRecords() {
        legacyText = null;
        String text = ctx.serverData().get(LEGACY_KEY, "");
        if (text.isBlank() || ctx.serverData().get(MIGRATED_KEY).isPresent()) {
            return;
        }
        int moved = 0;
        int bad = 0;
        for (String line : text.split("\n")) {
            if (line.isBlank()) {
                continue;
            }
            String[] f = line.split("\t");
            Kind kind = f.length == 6 ? Kind.byName(f[4]) : null;
            Dir dir = f.length == 6 ? Dir.byId(f[5]) : null;
            try {
                if (kind == null || dir == null) {
                    bad++;
                    continue;
                }
                blocks.get(kind).adopt(centre(f[0], Integer.parseInt(f[1]), Integer.parseInt(f[2]), Integer.parseInt(f[3])), kind.state(dir));
                moved++;
            } catch (RuntimeException e) {
                bad++;
            }
        }
        legacyText = text;
        ctx.logger().info("migrated " + moved + " record(s) from the old conveyors records into Arbor's virtual blocks"
                + (bad > 0 ? ", " + bad + " bad line(s) skipped (the old text is kept)" : ""));
    }

    /** Called after Arbor's own save (it registered first): only now is the old text marked as migrated. */
    private void finishMigration() {
        if (legacyText != null) {
            ctx.serverData().set(MIGRATED_KEY, legacyText);
            legacyText = null;
        }
    }

    private static Location centre(String dimension, int x, int y, int z) {
        return new Location(dimension, x + 0.5, y + 0.5, z + 0.5, 0f, 0f);
    }

    // ---- use: placing and breaking are Arbor's (see defineBlock) ----

    private void onUse(dev.danielstephenson.arbor.api.VirtualBlockUse ev) {
        if (ev.player().sneaking()) {
            return;   // sneak-click builds against it
        }
        Index.Entry e = index.get(ev.dimension(), ev.pos().x(), ev.pos().y(), ev.pos().z());
        if (e == null) {
            return;
        }
        ev.cancel();   // no button press, no crafter screen, no repeater-style tweaking
        if (ev.handType() == dev.danielstephenson.arbor.api.Hand.MAIN_HAND && ev.player().heldItem().isEmpty()) {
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
            if (index.get(dim, px, y, pz) == null && blocks.get(kind).place(centre(dim, px, y, pz), kind.state(dir), true)) {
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
        VirtualBlock vb = blocks.get(e.kind);
        Location at = centre(dim, e.x, e.y, e.z);
        boolean valid = vb.isAt(at);   // a stale record is dropped by this look and left alone below
        if (valid) {
            vb.remove(at, true);
        }
        index.remove(dim, e.x, e.y, e.z);
        s.reply(valid ? "Removed the " + e.kind.name + " (no item dropped)"
                : "The block there is not a " + e.kind.name + " any more; dropped the old record and left the block alone");
    }
}
