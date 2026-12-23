# Emberhold

A real-time colony survival strategy game made with **Godot 4**.
Build out from a single Ember-Hearth, raise walls, gather an order of swordsmen, paladins,
archers, mages and clerics, and hold off the Gloam: ever-growing hordes that end in the **Gloamtide**.

Buildings, walls, troops, Gloam and trees are modeled and textured in Blender by script (`tools/blender/`, exported to `art/models/`); the landscape is shader-painted and the music is synthesised. The only third-party assets are two open-licence fonts (Cinzel and Alegreya Sans, see `fonts/`).

## Play

1. Install [Godot 4.8](https://godotengine.org/download) (standard build, no .NET needed).
2. Open Godot, choose **Import**, and select this folder's `project.godot`.
3. Press **F5** (Run Project).

### Controls

| Action | Input |
|---|---|
| Pan | Arrow keys, push the mouse to a screen edge, or hold the mouse wheel and drag |
| Zoom | Mouse wheel |
| Select troops | Left-drag a box, or click a unit |
| Select all of a type | Double-click a unit (everything of that type on screen) |
| Select a building | Click it |
| Move | Right-click (works mid-fight, for retreating) |
| Attack a target | Right-click an enemy |
| Attack-move | A, then left-click (fight anything met on the way). Alt+right-click works too |
| Waypoints | Ctrl or Shift+right-click queues a waypoint |
| Control groups | Ctrl+1–9 to set, 1–9 to select, twice to jump |
| Set a rally point | Select a Barracks or Sanctum, then right-click |
| Build | Letter keys shown on the build bar. Hold Shift to keep placing (great for walls) |
| Repair | R |
| All troops | Q |
| Demolish | Del (refunds half) |
| Enemy health bars | Hold Alt, or F5 to keep them on |
| Pause / speed / music | Space / F (1x, 2x, 3x) / M |
| Tile grid | G, or Settings (top right): always show it, or only while building |
| Admin: show the whole map | F6, or the Admin button next to Menu |
| Window or fullscreen | F11 or Alt+Enter (remembered; the game starts in a window you can drag between screens) |
| Admin (sandbox) | Pick "Admin" as the difficulty: whole map revealed, endless resources, no records or achievements |

## Windows build

With the Godot 4.8 export templates installed, run
`godot --headless --path . --export-release "Windows Desktop" build/windows/Emberhold.exe`.
The preset in `export_presets.cfg` embeds the game data in a single .exe.

## Rebuilding the models

`tools/blender/build.py` needs Python with the `bpy` module (`pip install bpy`):
`python tools/blender/build.py [kind ...]` rewrites `art/models/<kind>.gltf` and its textures.

## How it plays

- You can only build inside the **warm glow** of the Hearth and Lantern Posts.
- **Cottages** add colonists (gold + workers) but eat food. **Farms** make food.
  The Hearth can only store so much; every **Warehouse** adds room.
  **Woodcutters** and **Quarries** yield more the more trees or rocks surround them.
  **Mana Wells** only stand on **ley lines**, the violet veins out in the wilds, and make mana for Vanguards, Arbalesters, Mages, Clerics and every Cleric heal.
- Fighting is noisy and wakes nearby Gloam packs.
- The first six minutes are quiet. Then a horde marches every 3.5 minutes or so, from a side you are warned about. At 25:00 the Gloamtide comes from every side.
- If a Cottage falls, its people rise as Gloam inside your walls.

| Unit | Role |
|---|---|
| Swordsman | Sturdy melee fighter |
| Paladin | Tank: half damage taken, regenerates, pulls nearby Gloam onto himself |
| Archer | Long-range single-target damage |
| Vanguard | Elite melee (Age of Arcana): sweeping blows that ignore armour |
| Arbalester | Elite marksman (Age of Arcana): slow, heavy bolts that ignore armour |
| Mage | Fireballs with area damage |
| Cleric | Heals the most wounded ally nearby (2 mana per heal) |

## Project layout

```
project.godot        Godot project (GL Compatibility renderer)
scenes/main.tscn     Entry scene
scripts/defs.gd      All balance data: buildings, units, waves
scripts/sim.gd       Simulation: economy, combat, AI, waves, infection, fog (no drawing)
scripts/map.gd       Terrain generation, flow field for the Gloam, A* for your troops
scripts/painter.gd   Tiny vector rasteriser (outlined, gradient-shaded shapes)
scripts/sprites.gd   All unit, building, tree and rock art
shaders/             Ground painting and vignette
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
