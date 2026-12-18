# Emberhold

A retro pixel-art, real-time colony survival game made with **Godot 4**.
Build out from a single Ember-Hearth, raise walls, gather an order of swordsmen, paladins,
archers, mages and clerics, and hold off the Gloam: ever-growing hordes that end in the **Gloamtide**.

All art and music are generated in code, so the project has no binary assets yet.

## Play

1. Install [Godot 4.8](https://godotengine.org/download) (standard build, no .NET needed).
2. Open Godot, choose **Import**, and select this folder's `project.godot`.
3. Press **F5** (Run Project).

### Controls

| Action | Input |
|---|---|
| Pan | WASD, arrow keys, or push the mouse to a screen edge |
| Zoom | Mouse wheel |
| Select troops | Left-drag a box, or click a unit |
| Select a building | Click it |
| Move and fight | Right-click (troops fight anything they meet on the way) |
| Set a rally point | Select a Barracks or Sanctum, then right-click |
| Build | 1–0 and T, or the build bar. Hold Shift to keep placing (great for walls) |
| All troops | Q |
| Demolish | Del (refunds half) |
| Pause / speed / music | Space / F (1x, 2x, 3x) / M |

## How it plays

- You can only build inside the **warm glow** of the Hearth and Lantern Posts.
- **Cottages** add colonists (gold + workers) but eat food. **Farms** make food.
  **Woodcutters** and **Quarries** yield more the more trees or rocks surround them.
  **Mana Wells** make mana for Paladins, Mages, Clerics and every Cleric heal.
- Fighting is noisy and wakes nearby Gloam packs.
- A horde marches every 2.5 minutes from a side you're warned about. At 16:00 the Gloamtide comes from every side.
- If a Cottage falls, its people rise as Gloam inside your walls.

| Unit | Role |
|---|---|
| Swordsman | Sturdy melee fighter |
| Paladin | Tank: half damage taken, regenerates, pulls nearby Gloam onto himself |
| Archer | Long-range single-target damage |
| Mage | Fireballs with area damage |
| Cleric | Heals the most wounded ally nearby (2 mana per heal) |

## Project layout

```
project.godot        Godot project (GL Compatibility renderer)
scenes/main.tscn     Entry scene
scripts/defs.gd      All balance data: buildings, units, waves
scripts/sim.gd       Simulation: economy, combat, AI, waves, infection, fog (no drawing)
scripts/map.gd       Terrain generation, flow field for the Gloam, A* for your troops
scripts/sprites.gd   Procedural pixel art
scripts/world_view.gd Draws the world
scripts/hud.gd       HUD, minimap, title screen
scripts/audio.gd     Synthesised chiptune music and sound effects
scripts/main.gd      Input, camera, glue
tests/run_tests.gd   Headless simulation tests
prototype/index.html The original browser prototype (open in any browser)
docs/DESIGN.md       Design notes and open questions
```

## Tests

```
godot --headless --path . --script res://tests/run_tests.gd
```

To save screenshots of a scripted opening: `godot --path . -- --screenshots /some/folder`
