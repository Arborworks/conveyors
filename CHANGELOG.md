# Changelog

## Unreleased

- One failing belt step or inserter no longer stops the rest of the tick: the failure is counted and logged the first time, then
  every 1000th.

## 0.1.0 (2026-12-15)

- First release. Requires Arbor 0.8.0 (virtual blocks); players join with a vanilla client.
- Belts in three tiers (amber, crimson, cobalt): flat, walkable and directional; dropped items slide from belt to belt, around
  corners and up one block.
- Inserters move one item per swing between a container and a belt.
- Crafting recipes for the three belts and the inserter, `/conveyors` with help, `give` and `stats`, and an optional resource pack.
- Removing the mod leaves a plain vanilla world.
