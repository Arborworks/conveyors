package dev.danielstephenson.arbor.conveyors;

/** A horizontal direction: the way a belt or an inserter moves items. */
enum Dir {
    NORTH(0, -1, "north"), EAST(1, 0, "east"), SOUTH(0, 1, "south"), WEST(-1, 0, "west");

    final int dx;
    final int dz;
    final String id;

    Dir(int dx, int dz, String id) {
        this.dx = dx;
        this.dz = dz;
        this.id = id;
    }

    Dir opposite() {
        return values()[(ordinal() + 2) & 3];
    }

    /** The direction a player looks in (Minecraft yaw: 0 south, 90 west, 180 north, 270 east). */
    static Dir fromYaw(float yaw) {
        int i = Math.floorMod(Math.round(yaw / 90f), 4);
        return switch (i) {
            case 0 -> SOUTH;
            case 1 -> WEST;
            case 2 -> NORTH;
            default -> EAST;
        };
    }

    static Dir byId(String id) {
        for (Dir d : values()) {
            if (d.id.equals(id)) {
                return d;
            }
        }
        return null;
    }
}
