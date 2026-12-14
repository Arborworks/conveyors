package dev.danielstephenson.arbor.conveyors;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * The identity records: which block positions are belts or inserters, per dimension and chunk. The world holds
 * only the vanilla stand-in blocks; this is the part Arbor leaves to the mod (saved in arbor-data/conveyors,
 * never in the world). Server thread only.
 */
final class Index {
    /** One record. */
    static final class Entry {
        final Kind kind;
        final Dir dir;
        final int x;
        final int y;
        final int z;

        Entry(Kind kind, Dir dir, int x, int y, int z) {
            this.kind = kind;
            this.dir = dir;
            this.x = x;
            this.y = y;
            this.z = z;
        }
    }

    /** The records of one chunk. */
    static final class Chunk {
        final String dimension;
        final int cx;
        final int cz;
        final Map<Long, Entry> entries = new HashMap<>();
        boolean loaded;
        long verifiedAt;
        // bounding box of the belts, for the entity query (recomputed when entries change)
        int minX;
        int minY;
        int minZ;
        int maxX;
        int maxY;
        int maxZ;
        boolean hasBelts;
        List<Entry> inserters = List.of();
        boolean dirty = true;

        Chunk(String dimension, int cx, int cz) {
            this.dimension = dimension;
            this.cx = cx;
            this.cz = cz;
        }

        void refresh() {
            if (!dirty) {
                return;
            }
            dirty = false;
            hasBelts = false;
            List<Entry> ins = new ArrayList<>();
            for (Entry e : entries.values()) {
                if (e.kind.belt) {
                    if (!hasBelts) {
                        minX = maxX = e.x;
                        minY = maxY = e.y;
                        minZ = maxZ = e.z;
                        hasBelts = true;
                    } else {
                        minX = Math.min(minX, e.x);
                        maxX = Math.max(maxX, e.x);
                        minY = Math.min(minY, e.y);
                        maxY = Math.max(maxY, e.y);
                        minZ = Math.min(minZ, e.z);
                        maxZ = Math.max(maxZ, e.z);
                    }
                } else {
                    ins.add(e);
                }
            }
            inserters = ins;
        }
    }

    private final Map<String, Map<Long, Chunk>> dimensions = new HashMap<>();
    private int count;
    boolean saveNeeded;

    static long chunkKey(int cx, int cz) {
        return ((long) cx << 32) | (cz & 0xFFFFFFFFL);
    }

    static long posKey(int x, int y, int z) {
        return ((long) (x & 0x3FFFFFF) << 38) | ((long) (z & 0x3FFFFFF) << 12) | (y & 0xFFFL);
    }

    Map<String, Map<Long, Chunk>> dimensions() {
        return dimensions;
    }

    int size() {
        return count;
    }

    Entry get(String dimension, int x, int y, int z) {
        Map<Long, Chunk> chunks = dimensions.get(dimension);
        if (chunks == null) {
            return null;
        }
        Chunk c = chunks.get(chunkKey(Math.floorDiv(x, 16), Math.floorDiv(z, 16)));
        return c == null ? null : c.entries.get(posKey(x, y, z));
    }

    /** Adds or replaces the record at a position. */
    Entry put(String dimension, int x, int y, int z, Kind kind, Dir dir) {
        int cx = Math.floorDiv(x, 16);
        int cz = Math.floorDiv(z, 16);
        Chunk c = dimensions.computeIfAbsent(dimension, d -> new HashMap<>())
                .computeIfAbsent(chunkKey(cx, cz), k -> new Chunk(dimension, cx, cz));
        Entry e = new Entry(kind, dir, x, y, z);
        if (c.entries.put(posKey(x, y, z), e) == null) {
            count++;
        }
        c.dirty = true;
        saveNeeded = true;
        return e;
    }

    /** Removes the record at a position; false when there was none. */
    boolean remove(String dimension, int x, int y, int z) {
        Map<Long, Chunk> chunks = dimensions.get(dimension);
        if (chunks == null) {
            return false;
        }
        long ck = chunkKey(Math.floorDiv(x, 16), Math.floorDiv(z, 16));
        Chunk c = chunks.get(ck);
        if (c == null || c.entries.remove(posKey(x, y, z)) == null) {
            return false;
        }
        count--;
        c.dirty = true;
        saveNeeded = true;
        if (c.entries.isEmpty()) {
            chunks.remove(ck);
        }
        return true;
    }

    /** One line per record: dimension, x, y, z, kind, direction (tab separated). */
    String serialize() {
        StringBuilder b = new StringBuilder();
        dimensions.forEach((dim, chunks) -> chunks.values().forEach(c -> c.entries.values().forEach(e ->
                b.append(dim).append('\t').append(e.x).append('\t').append(e.y).append('\t').append(e.z).append('\t')
                        .append(e.kind.name).append('\t').append(e.dir.id).append('\n'))));
        return b.toString();
    }

    /** Reads what {@link #serialize} wrote; returns how many lines were bad (skipped). */
    int load(String text) {
        int bad = 0;
        for (String line : text.split("\n")) {
            if (line.isBlank()) {
                continue;
            }
            String[] f = line.split("\t");
            try {
                Kind kind = Kind.byName(f[4]);
                Dir dir = Dir.byId(f[5]);
                if (f.length != 6 || kind == null || dir == null) {
                    bad++;
                    continue;
                }
                put(f[0], Integer.parseInt(f[1]), Integer.parseInt(f[2]), Integer.parseInt(f[3]), kind, dir);
            } catch (RuntimeException e) {
                bad++;
            }
        }
        saveNeeded = false;
        return bad;
    }
}
