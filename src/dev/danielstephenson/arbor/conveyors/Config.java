package dev.danielstephenson.arbor.conveyors;

import dev.danielstephenson.arbor.api.ModConfig;

/** config/conveyors.properties: speeds, budgets and what belts carry. */
final class Config {
    final double[] speed = new double[3];       // blocks per second, per belt tier
    final int inserterPeriodTicks;
    final int entityBudget;                     // entities looked at per tick, over all belts
    final boolean carryPlayers;
    final boolean carryMobs;
    final double carryStrength;                 // fraction of the belt speed a carried entity gains per tick
    final double laneOffset;                    // distance of an item's lane from the belt's middle line
    final boolean keepItemsAlive;
    final boolean dropInCreative;               // creative players get the item back too (off by default, as in vanilla)
    final int statsLogSeconds;                  // 0 = no periodic timing line
    final int verifyPeriodTicks;                // how old a stand-in drop may be to be swapped for the mod item

    Config(ModConfig c) {
        speed[0] = number(c, "speed-basic", 1.5);
        speed[1] = number(c, "speed-fast", 3.0);
        speed[2] = number(c, "speed-express", 4.5);
        inserterPeriodTicks = clamp(c.getInt("inserter-period-ticks", 12), 2, 200);
        entityBudget = clamp(c.getInt("entity-budget-per-tick", 256), 8, 100000);
        carryPlayers = c.getBoolean("carry-players", true);
        carryMobs = c.getBoolean("carry-mobs", true);
        carryStrength = Math.max(0, Math.min(1, number(c, "carry-strength", 0.25)));
        laneOffset = Math.max(0, Math.min(0.4, number(c, "lane-offset", 0.18)));
        keepItemsAlive = c.getBoolean("keep-items-alive", true);
        dropInCreative = c.getBoolean("drop-in-creative", false);
        statsLogSeconds = Math.max(0, c.getInt("stats-log-seconds", 0));
        verifyPeriodTicks = clamp(c.getInt("verify-period-ticks", 100), 10, 6000);
    }

    private static double number(ModConfig c, String key, double fallback) {
        String v = c.get(key, Double.toString(fallback));
        try {
            double d = Double.parseDouble(v.trim());
            return Double.isFinite(d) && d >= 0 && d <= 20 ? d : fallback;
        } catch (NumberFormatException e) {
            return fallback;
        }
    }

    private static int clamp(int v, int lo, int hi) {
        return Math.max(lo, Math.min(hi, v));
    }
}
