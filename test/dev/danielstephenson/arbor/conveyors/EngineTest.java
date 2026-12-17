package dev.danielstephenson.arbor.conveyors;

import dev.danielstephenson.arbor.api.EntityHandle;
import dev.danielstephenson.arbor.api.ModConfig;
import dev.danielstephenson.arbor.api.ModLogger;
import dev.danielstephenson.arbor.api.Server;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.List;
import java.util.Optional;

/**
 * Unit tests for the inserter logic with a fake world (plain Java, no framework): run with scripts/unit-test.sh.
 * They guard the item rules: nothing taken when the target cannot take it, one broken inserter never stops the rest.
 */
public final class EngineTest {
    private static int failed;

    /** What the fake world saw and what it holds. */
    static final class World {
        int takes;
        int inserts;
        int beltItems;          // item entities on the belt cell
        boolean explodeOnTake;
        List<String> containers = new ArrayList<>();   // "x,z" of containers
        List<String> takeLog = new ArrayList<>();
    }

    static Config config() {
        ModConfig c = (ModConfig) Proxy.newProxyInstance(EngineTest.class.getClassLoader(), new Class<?>[] {ModConfig.class},
                (p, m, a) -> m.getName().startsWith("get") ? a[1] : null);
        return new Config(c);
    }

    static ModLogger quiet() {
        return (ModLogger) Proxy.newProxyInstance(EngineTest.class.getClassLoader(), new Class<?>[] {ModLogger.class},
                (p, m, a) -> null);
    }

    static EntityHandle itemEntity() {
        return (EntityHandle) Proxy.newProxyInstance(EngineTest.class.getClassLoader(), new Class<?>[] {EntityHandle.class},
                (p, m, a) -> switch (m.getName()) {
                    case "typeId" -> "minecraft:item";
                    case "toString" -> "item";
                    case "hashCode" -> 1;
                    case "equals" -> p == a[0];
                    default -> m.getReturnType() == boolean.class ? (Object) false : m.getReturnType() == int.class ? (Object) 0 : null;
                });
    }

    static Server server(World w) {
        return (Server) Proxy.newProxyInstance(EngineTest.class.getClassLoader(), new Class<?>[] {Server.class}, (p, m, a) -> {
            switch (m.getName()) {
                case "isLoaded":
                    return true;
                case "isContainer": {
                    var l = (dev.danielstephenson.arbor.api.Location) a[0];
                    return w.containers.contains((int) Math.floor(l.x()) + "," + (int) Math.floor(l.z()));
                }
                case "entitiesInBox": {
                    List<EntityHandle> out = new ArrayList<>();
                    for (int i = 0; i < w.beltItems; i++) {
                        out.add(itemEntity());
                    }
                    return out;
                }
                case "takeItem": {
                    if (w.explodeOnTake) {
                        throw new IllegalStateException("entity gone");
                    }
                    w.takes++;
                    w.takeLog.add(String.valueOf(a[0]));
                    return Optional.empty();
                }
                case "insertItem":
                    w.inserts++;
                    return 0;
                default:
                    return m.getReturnType() == boolean.class ? (Object) false : null;
            }
        });
    }

    static Engine engine(World w, Index index) {
        return new Engine(index, config(), new EnumMap<>(Kind.class), quiet());
    }

    static void check(boolean ok, String what) {
        if (!ok) {
            failed++;
            System.err.println("FAIL: " + what);
        } else {
            System.out.println("ok: " + what);
        }
    }

    /** Runs enough ticks that every inserter has had its cycle. */
    static void run(Engine e, Server s) {
        for (int i = 0; i < 200; i++) {
            e.tick(s);
        }
    }

    public static void main(String[] args) {
        // chest at x=0 -> inserter at x=1 (east) -> belt at x=2
        {
            World w = new World();
            w.containers.add("0,0");
            Index idx = new Index();
            idx.put("overworld", 1, 64, 0, Kind.INSERTER, Dir.EAST);
            idx.put("overworld", 2, 64, 0, Kind.BASIC, Dir.EAST);
            Engine e = engine(w, idx);
            run(e, server(w));
            check(w.takes > 0, "an inserter takes from a chest onto an empty belt");
        }
        {
            World w = new World();
            w.containers.add("0,0");
            w.beltItems = 3;
            Index idx = new Index();
            idx.put("overworld", 1, 64, 0, Kind.INSERTER, Dir.EAST);
            idx.put("overworld", 2, 64, 0, Kind.BASIC, Dir.EAST);
            run(engine(w, idx), server(w));
            check(w.takes == 0, "a full belt cell: the inserter takes nothing from the chest");
        }
        {
            World w = new World();   // two inserters facing each other, no container anywhere
            Index idx = new Index();
            idx.put("overworld", 1, 64, 0, Kind.INSERTER, Dir.EAST);
            idx.put("overworld", 2, 64, 0, Kind.INSERTER, Dir.WEST);
            run(engine(w, idx), server(w));
            check(w.takes == 0 && w.inserts == 0, "inserters facing each other move nothing");
        }
        {
            World w = new World();   // a broken inserter must not stop the next one
            w.containers.add("0,0");
            w.containers.add("0,5");
            w.explodeOnTake = true;
            Index idx = new Index();
            idx.put("overworld", 1, 64, 0, Kind.INSERTER, Dir.EAST);
            idx.put("overworld", 2, 64, 0, Kind.BASIC, Dir.EAST);
            idx.put("overworld", 1, 64, 5, Kind.INSERTER, Dir.EAST);
            idx.put("overworld", 2, 64, 5, Kind.BASIC, Dir.EAST);
            Engine e = engine(w, idx);
            Server s = server(w);
            try {
                run(e, s);
                check(e.failures > 0, "failures of single inserters are counted and the tick goes on");
            } catch (RuntimeException ex) {
                check(false, "an exception from one inserter escaped the tick: " + ex);
            }
        }
        if (failed > 0) {
            System.err.println(failed + " check(s) failed");
            System.exit(1);
        }
        System.out.println("all checks passed");
    }
}
