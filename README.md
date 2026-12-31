# Polygon Village RPG

A Windows-first 3D RPG prototype built with **Godot 4.8 stable**.

## Current world

The starting area is **Pinebrook**, a fully polygonal low-poly village with:
- Meadow terrain, polygon hills, roads, a central square, stones, and five houses.
- A winding river with procedural banks, gravel bed, reeds, animated flowing water, and a wooden crossing bridge.
- Low-poly clouds that drift slowly across the sky.
- A third-person polygon hero and four individually named villagers with dialogue.
- Market stall, well, benches, sign, lampposts, trees, rocks and garden scenery.

## Selectable weather

Use the weather selector in the upper-right corner to switch between:
- **Clear:** bright sky and full sunlight.
- **Cloudy:** drifting gray polygon clouds and softer daylight.
- **Rain:** darker sky, GPU rain streaks, and river spray.
- **Storm:** heavy rain, storm lighting, and timed lightning flashes.
- **Snow:** GPU snow flakes with gentle wind drift.
- **Fog:** dense atmospheric fog and low moving ground mist.

Press **Esc** to release the mouse cursor before clicking the weather selector. Click the game window to recapture the cursor.

The river surface is an animated spatial shader. Rain, snow, mist, and spray are GPU particle systems using Godot's GPUParticles3D and ParticleProcessMaterial. Visible landscape, buildings, riverbanks, clouds, bridge, props and characters remain polygon meshes. No image textures are required.

## Controls

| Input | Action |
|---|---|
| W, A, S, D / Arrow keys | Move |
| Mouse | Rotate the third-person view |
| Shift | Run |
| Space | Jump |
| E | Talk to a nearby villager |
| Esc | Release / recapture the mouse for weather selection |

## Windows build

The project builds **Windows x64 only** using the GitHub-hosted `windows-latest` runner. CI fails on script/runtime errors in the import log or a 120-frame headless scene launch before export; successful packaging alone is not treated as proof that the main scene loaded.

Every push to `main` starts `.github/workflows/windows-build.yml`. The workflow downloads the official Godot 4.8 stable console build and Windows export templates, caches both in `.ci/godot`, validates/imports the project, runs a headless scene smoke test, exports the Windows executable, and uploads the output as the `PolygonVillageRPG-Windows-x64` workflow artifact.

To build locally with Godot 4.8 stable:

```powershell
godot --headless --path . --editor --quit
godot --headless --path . --quit-after 3
godot --headless --path . --export-release "Windows Desktop" "build/PolygonVillageRPG.exe"
```

## Project layout

```
project.godot
main.tscn
scripts/
  main.gd
  player.gd
  world_effects.gd
shaders/
  river_water.gdshader
export_presets.cfg
.github/workflows/windows-build.yml
```

## Next milestone

Add riverbank swimming or wading, sound for water and weather, house interiors and door transitions, villager schedules and walking animations, quest/dialogue state, inventory, combat, saving/loading, and a larger explorable region.
