# Emberhold — design proposal (v0.1)

Retro pixel-art, real-time colony survival. You build outward from a single hearth and defend it against
an ever-growing infected horde. Same genre as horde-defense colony builders, with its own world, units and rules.

## Setting
The Gloam, a fungal blight, crept out of the salt marshes and swallowed the river towns. The last caravan
carries an Ember-Hearth. Its warm glow is the only place people can live and build.

## Core loop
1. **Expand the glow.** You can only build inside the warmth of the Hearth and of Lantern Posts.
2. **Grow the economy.** Cottages add colonists (gold tax + workers) but eat food. Farms make food.
   Woodcutters and Quarries yield more the more trees or rocks surround them.
3. **Clear the wilds.** Wandering Gloam packs sit across the map. Gunfire is noise: it wakes nearby packs.
4. **Hold the line.** A horde marches every 2.5 minutes from a warned side, growing each time.
   At 16:00 the **Gloamtide** comes from every side. Survive it to win.
5. **Infection.** A Cottage that falls releases its colonists as new Gloam inside your walls.
   Fallen soldiers can rise too. One breach can snowball.

## Content in the prototype
| Buildings | Troops | Gloam |
|---|---|---|
| Ember-Hearth, Cottage, Farm, Woodcutter, Quarry, Mana Well, Lantern Post, Palisade, Stone Wall, Watchtower, Barracks, Arcane Sanctum | Swordsman (melee), Paladin (tank: half damage, regenerates, draws Gloam onto himself), Archer (long-range single target), Mage (fireball area damage), Cleric (heals the most wounded ally, costs mana) | Husk (slow mob), Skitter (fast, weak), Brute (huge HP and damage) |

**Mana** is the fifth resource. Mana Wells (+3) and the Hearth (+1) produce it. Paladins, Mages, Clerics and the
Arcane Sanctum cost mana, and every Cleric heal spends 2 mana, so a long fight drains the pool.

Plus: fog of war, pause to plan (Space), 1x/2x/3x speed, minimap with horde warnings,
an original chiptune loop and synthesized sound effects. All art is drawn in code.

## Open questions for you
- **Tech:** decided: Godot 4 (GDScript). The browser prototype in `prototype/` stays as a quick design testbed.
- **Scope:** endless/survival map only, or a campaign with a map between missions, research tree, and heroes?
- **Map size / horde scale:** the browser prototype tops out around 400 creatures, the Godot build simulates ~300 at under 2 ms per step; real "billions" scale needs
  a different engine approach (spatial hashing, WebGL or a native engine).
- **Art direction:** keep the procedural 16x16 look, or commission/draw real sprite sheets?

## Next steps (once the above is decided)
Save/load, more unit and enemy types, a magic research tree (mana-powered upgrades and castable spells such as a Hearthflare nuke or a holy ward), hero units with levels, proper wall-gate and upgrade
mechanics, difficulty settings, and balancing passes.
