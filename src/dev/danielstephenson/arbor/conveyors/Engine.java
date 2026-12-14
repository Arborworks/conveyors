package dev.danielstephenson.arbor.conveyors;

import dev.danielstephenson.arbor.api.EntityHandle;
import dev.danielstephenson.arbor.api.ItemHandle;
import dev.danielstephenson.arbor.api.ItemView;
import dev.danielstephenson.arbor.api.Location;
import dev.danielstephenson.arbor.api.ModLogger;
import dev.danielstephenson.arbor.api.Server;
import dev.danielstephenson.arbor.api.Vec3;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Moves things along belts and runs the inserters. Everything happens on the server thread, from the tick
 * listener, and costs nothing for chunks that are not loaded or have no records: the work is one entity query
 * per loaded chunk that holds belts (the chunk's belt bounding box), at most {@code entity-budget-per-tick}
 * entities looked at per tick (the chunks are served round-robin, so a busy factory slows down instead of lagging
 * the server), and one container operation per inserter per cycle.
 */
final class Engine {
    private static final Set<String> NOT_CARRIED = Set.of("minecraft:item_frame", "minecraft:glow_item_frame",
            "minecraft:painting", "minecraft:armor_stand", "minecraft:marker", "minecraft:interaction",
            "minecraft:leash_knot", "minecraft:text_display", "minecraft:item_display", "minecraft:block_display",
            "minecraft:arrow", "minecraft:spectral_arrow", "minecraft:trident");
    private static final double MAX_LATERAL = 0.05;

    private final Index index;
    private final Config cfg;
    private final Map<Kind, ItemHandle> items;
    private final ModLogger log;

    private final List<Index.Chunk> active = new ArrayList<>();
    private int cursor;
    private long tickNo;

    // statistics (see /conveyors stats)
    long totalNanos;
    long maxNanos;
    long ticksMeasured;
    long itemsMoved;       // item-entity pushes
    long entitiesCarried;
    long extracted;        // inserter: container -> belt
    long inserted;         // inserter: belt -> container
    long lastNanos;
    int lastExamined;
    int lastItems;
    private long windowNanos;
    private long windowTicks;
    private long windowItems;

    Engine(Index index, Config cfg, Map<Kind, ItemHandle> items, ModLogger log) {
        this.index = index;
        this.cfg = cfg;
        this.items = items;
        this.log = log;
    }

    private static Location at(String dimension, double x, double y, double z) {
        return new Location(dimension, x, y, z, 0f, 0f);
    }

    int activeChunks() {
        return active.size();
    }

    void tick(Server server) {
        long t0 = System.nanoTime();
        tickNo++;
        if (index.size() == 0) {
            return;
        }
        if (tickNo % 10 == 1) {
            refreshLoaded(server);
        }
        int examined = 0;
        int itemsThisTick = 0;
        int n = active.size();
        for (int i = 0; i < n && examined < cfg.entityBudget; i++) {
            Index.Chunk c = active.get((cursor + i) % n);
            c.refresh();
            if (!c.hasBelts) {
                continue;
            }
            List<EntityHandle> found = server.entitiesInBox(c.dimension, c.minX - 0.1, c.minY - 0.2, c.minZ - 0.1,
                    c.maxX + 1.1, c.maxY + 2.5, c.maxZ + 1.1);
            examined += found.size();
            for (EntityHandle e : found) {
                itemsThisTick += one(c.dimension, e);
            }
            if (i == n - 1 || examined >= cfg.entityBudget) {
                cursor = (cursor + i + 1) % n;
            }
        }
        for (Index.Chunk c : active) {
            for (Index.Entry in : c.inserters) {
                if ((tickNo + (in.x * 31L + in.z * 17L + in.y)) % cfg.inserterPeriodTicks == 0) {
                    inserter(server, c.dimension, in);
                }
            }
        }
        long dt = System.nanoTime() - t0;
        lastNanos = dt;
        lastExamined = examined;
        lastItems = itemsThisTick;
        totalNanos += dt;
        ticksMeasured++;
        maxNanos = Math.max(maxNanos, dt);
        windowNanos += dt;
        windowTicks++;
        windowItems += itemsThisTick;
        if (cfg.statsLogSeconds > 0 && windowTicks >= cfg.statsLogSeconds * 20L) {
            log.info(String.format("tick sample: %d belts+inserters in %d loaded chunk(s), %.1f items on belts per tick,"
                            + " %.3f ms per tick (peak %.3f ms) over %d ticks",
                    index.size(), active.size(), windowItems / (double) windowTicks, windowNanos / 1e6 / windowTicks,
                    maxNanos / 1e6, windowTicks));
            windowNanos = 0;
            windowTicks = 0;
            windowItems = 0;
            maxNanos = 0;
        }
    }

    /** Which record chunks are loaded now; a chunk that just loaded has its records checked against the world. */
    private void refreshLoaded(Server server) {
        active.clear();
        for (Map<Long, Index.Chunk> chunks : index.dimensions().values()) {
            for (Index.Chunk c : new ArrayList<>(chunks.values())) {
                boolean now = server.isLoaded(at(c.dimension, c.cx * 16 + 8, 64, c.cz * 16 + 8));
                if (now && (!c.loaded || tickNo - c.verifiedAt >= cfg.verifyPeriodTicks)) {
                    verify(server, c);
                }
                c.loaded = now;
                if (now) {
                    active.add(c);
                }
            }
        }
        if (cursor >= active.size()) {
            cursor = 0;
        }
    }

    /** Drops the records whose stand-in block is gone or changed, and turns the vanilla drop of one into the mod item. */
    private void verify(Server server, Index.Chunk c) {
        c.verifiedAt = tickNo;
        List<Index.Entry> stale = new ArrayList<>();
        for (Index.Entry e : c.entries.values()) {
            var state = server.blockState(at(c.dimension, e.x + 0.5, e.y + 0.5, e.z + 0.5));
            if (state.isPresent() && !e.kind.matches(state.get(), e.dir)) {
                stale.add(e);
            }
        }
        for (Index.Entry e : stale) {
            index.remove(c.dimension, e.x, e.y, e.z);
            log.info("record at " + c.dimension + " " + e.x + ", " + e.y + ", " + e.z + " (" + e.kind.name
                    + ") dropped: the block is not the stand-in any more");
            recoverDrop(server, c.dimension, e);
        }
        if (!stale.isEmpty()) {
            c.dirty = true;
        }
    }

    /** A belt that was washed away or pushed leaves the plain stand-in item: swap one such fresh drop for the mod item. */
    private void recoverDrop(Server server, String dimension, Index.Entry e) {
        for (EntityHandle d : server.entitiesInBox(dimension, e.x - 1.5, e.y - 1, e.z - 1.5, e.x + 2.5, e.y + 2, e.z + 2.5)) {
            if (!d.typeId().equals("minecraft:item")) {
                continue;
            }
            ItemView v = d.itemStack().orElse(null);
            if (v != null && v.arborId().isEmpty() && v.id().equals(e.kind.standInBlock) && v.count() == 1
                    && d.ageTicks() <= cfg.verifyPeriodTicks + 40) {
                d.remove();
                items.get(e.kind).drop(at(dimension, e.x + 0.5, e.y + 0.3, e.z + 0.5), 1);
                return;
            }
        }
    }

    // ---- belts ----

    /** Handles one entity found near belts; returns 1 when an item entity was pushed. */
    private int one(String dim, EntityHandle e) {
        boolean item = e.typeId().equals("minecraft:item");
        if (!item) {
            boolean player = e.isPlayer();
            if (!(player ? cfg.carryPlayers : cfg.carryMobs) || NOT_CARRIED.contains(e.typeId())) {
                return 0;
            }
        }
        if (!e.onGround()) {
            return 0;
        }
        Location p = e.location();
        int bx = (int) Math.floor(p.x());
        int by = (int) Math.floor(p.y() + 0.05);
        int bz = (int) Math.floor(p.z());
        Index.Entry b = index.get(dim, bx, by, bz);
        if (b == null || !b.kind.belt) {
            return 0;
        }
        double perTick = cfg.speed[b.kind.tier] / 20.0;
        Dir d = b.dir;
        if (!item) {
            carry(e, d, perTick);
            return 0;
        }
        double along = d.dx != 0 ? (d.dx > 0 ? p.x() - bx : bx + 1 - p.x()) : (d.dz > 0 ? p.z() - bz : bz + 1 - p.z());
        double speed = perTick;
        Index.Entry ahead = index.get(dim, bx + d.dx, by, bz + d.dz);
        if (ahead != null && ahead.kind.belt && ahead.dir == d.opposite() && along > 0.7) {
            speed = 0;   // two belts facing each other: items wait at the end
        }
        double vy = 0;
        if (ahead == null && speed > 0 && along > 0.5) {
            Index.Entry up = index.get(dim, bx + d.dx, by + 1, bz + d.dz);
            if (up != null && up.kind.belt && up.dir != d.opposite()) {
                vy = 0.42;   // the next belt is one block higher: hop up onto it
            }
        }
        double lane = (e.uuid().hashCode() & 1) == 0 ? -cfg.laneOffset : cfg.laneOffset;
        double lateral;
        if (d.dx != 0) {
            lateral = clamp((bz + 0.5 + lane - p.z()) * 0.3);
            e.setVelocity(new Vec3(d.dx * speed, vy, lateral));
        } else {
            lateral = clamp((bx + 0.5 + lane - p.x()) * 0.3);
            e.setVelocity(new Vec3(lateral, vy, d.dz * speed));
        }
        itemsMoved++;
        if (cfg.keepItemsAlive && e.ageTicks() % 20 == 0) {
            e.extendItemLifetime();
        }
        return 1;
    }

    private static double clamp(double v) {
        return Math.max(-MAX_LATERAL, Math.min(MAX_LATERAL, v));
    }

    /** Players and mobs: a gentle push along the belt, added to what they already do. */
    private void carry(EntityHandle e, Dir d, double perTick) {
        Vec3 v = e.velocity();
        double push = perTick * cfg.carryStrength;
        double now = v.x() * d.dx + v.z() * d.dz;
        if (now >= perTick) {
            return;
        }
        e.setVelocity(new Vec3(v.x() + d.dx * push, v.y(), v.z() + d.dz * push));
        entitiesCarried++;
    }

    // ---- inserters ----

    private void inserter(Server server, String dim, Index.Entry in) {
        Dir d = in.dir;
        int bx = in.x - d.dx;
        int bz = in.z - d.dz;
        int fx = in.x + d.dx;
        int fz = in.z + d.dz;
        Index.Entry backBelt = beltAt(dim, bx, in.y, bz);
        Index.Entry frontBelt = beltAt(dim, fx, in.y, fz);
        Location back = at(dim, bx + 0.5, in.y + 0.5, bz + 0.5);
        Location front = at(dim, fx + 0.5, in.y + 0.5, fz + 0.5);
        if (backBelt == null && frontBelt != null && server.isContainer(back)) {
            // container behind -> belt in front: one item of one stack, put down in the middle of the belt
            if (server.entitiesInBox(dim, fx, in.y - 0.1, fz, fx + 1, in.y + 0.7, fz + 1).stream()
                    .filter(x -> x.typeId().equals("minecraft:item")).count() >= 3) {
                return;   // the belt cell is full: wait, never push items into a pile
            }
            server.takeItem(back, "down", 1, at(dim, fx + 0.5, in.y + 0.05, fz + 0.5)).ifPresent(x -> extracted++);
        } else if (backBelt != null && frontBelt == null && server.isContainer(front)) {
            // belt behind -> container in front: one item off the belt
            for (EntityHandle e : server.entitiesInBox(dim, bx, in.y - 0.1, bz, bx + 1, in.y + 0.7, bz + 1)) {
                if (!e.typeId().equals("minecraft:item")) {
                    continue;
                }
                int moved = server.insertItem(e, front, d.opposite().id, 1);
                if (moved == 0) {
                    moved = server.insertItem(e, front, "up", 1);   // a furnace takes its input through the top
                }
                if (moved > 0) {
                    inserted += moved;
                    return;
                }
            }
        }
    }

    private Index.Entry beltAt(String dim, int x, int y, int z) {
        Index.Entry e = index.get(dim, x, y, z);
        return e != null && e.kind.belt ? e : null;
    }
}
