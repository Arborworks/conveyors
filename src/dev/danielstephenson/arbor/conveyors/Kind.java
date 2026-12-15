package dev.danielstephenson.arbor.conveyors;

/**
 * The four things the mod places. Each is a virtual block (design A0): a vanilla stand-in block state in the
 * world plus an identity record the mod keeps. Why these stand-ins:
 * <ul>
 * <li>Belts are FLOOR-MOUNTED BUTTONS of three materials nobody puts on floors: {@code crimson_button},
 * {@code warped_button}, {@code polished_blackstone_button}, state {@code face=floor,facing=<way>}. A button
 * has four facings (the direction), no collision (entities walk and items slide over it, a belt is flat and
 * walkable), a tiny hit box in the cell's middle, a vanilla item that any player can place (the game handles the
 * placement, the item use and the sound), and no behaviour of its own except being pressed. The resource pack
 * turns exactly these 3 x 4 (x powered) states into belts; a floor button of these materials is the only
 * vanilla thing that looks like a belt.</li>
 * <li>Inserters are {@code crafter[crafting=true]}: a crafter is a normal, survival-placeable block, but
 * {@code crafting=true} is a pulse of six ticks in vanilla and is never found resting in a world, so no vanilla
 * block is ever mistaken for an inserter. Orientation {@code <way>_up} is the four horizontal states.</li>
 * </ul>
 */
enum Kind {
    BASIC("belt", "Amber Conveyor Belt", "minecraft:crimson_button", "conveyors:belt_amber", true, 0),
    FAST("fast_belt", "Crimson Fast Conveyor Belt", "minecraft:warped_button", "conveyors:belt_crimson", true, 1),
    EXPRESS("express_belt", "Cobalt Express Conveyor Belt", "minecraft:polished_blackstone_button", "conveyors:belt_cobalt", true, 2),
    INSERTER("inserter", "Inserter", "minecraft:crafter", "conveyors:inserter", false, 3);

    final String name;
    final String itemId;
    final String displayName;
    final String standInBlock;
    final String model;
    final boolean belt;
    final int tier;

    Kind(String name, String displayName, String standInBlock, String model, boolean belt, int tier) {
        this.name = name;
        this.itemId = "conveyors:" + name;
        this.displayName = displayName;
        this.standInBlock = standInBlock;
        this.model = model;
        this.belt = belt;
        this.tier = tier;
    }

    /** The full state string to place for this kind facing {@code dir}. */
    String state(Dir dir) {
        return belt
                ? standInBlock + "[face=floor,facing=" + dir.id + ",powered=false]"
                : standInBlock + "[crafting=true,orientation=" + dir.id + "_up,triggered=false]";
    }

    /** True when {@code state} (a block state string) is this kind's stand-in facing {@code dir}; power flags are ignored. */
    boolean matches(String state, Dir dir) {
        int bracket = state.indexOf('[');
        if (bracket < 0 || !state.substring(0, bracket).equals(standInBlock)) {
            return false;
        }
        String props = "," + state.substring(bracket + 1, state.length() - 1) + ",";
        return belt
                ? props.contains(",face=floor,") && props.contains(",facing=" + dir.id + ",")
                : props.contains(",crafting=true,") && props.contains(",orientation=" + dir.id + "_up,");
    }

    /** The direction in a stand-in state string ({@code facing=} for belts, {@code orientation=<way>_up} for inserters). */
    static Dir dirOf(String state) {
        var m = java.util.regex.Pattern.compile("[\\[,](?:facing|orientation)=(north|east|south|west)").matcher(state);
        return m.find() ? Dir.byId(m.group(1)) : null;
    }

    static Kind byName(String name) {
        for (Kind k : values()) {
            if (k.name.equals(name)) {
                return k;
            }
        }
        return null;
    }

    static Kind byItemId(String id) {
        for (Kind k : values()) {
            if (k.itemId.equals(id)) {
                return k;
            }
        }
        return null;
    }
}
