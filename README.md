# Polygon Village RPG

A Windows-first 3D RPG prototype built with **Godot 4.8 stable**.

## Current prototype

The starting area is **Pinebrook**, a small low-poly village with:
- A walkable meadow, polygon hills, roads, a central square and flagstone details.
- Five distinct houses with gabled polygon roofs, doors, windows and collision.
- A market stall, well, benches, sign, lampposts, trees, rocks and garden scenery.
- A third-person polygon hero and four villagers with individual dialogue.
- WASD/arrow movement, mouse camera control, sprinting, jumping and proximity-based conversation.

All visible world geometry and characters are generated from polygonal 3D meshes in GDScript. The prototype uses no image textures, fluid simulation or particle systems.

## Controls

| Input | Action |
|---|---|
| W, A, S, D / Arrow keys | Move |
| Mouse | Rotate the third-person view |
| Shift | Run |
| Space | Jump |
| E | Talk to a nearby villager |
| Esc | Release / recapture the mouse |

## Windows build

The project builds **Windows x64 only** using the GitHub-hosted windows-latest runner.

Every push to main starts the workflow at .github/workflows/windows-build.yml. It downloads the official Godot 4.8 stable console build and Windows export templates, caches both in .ci/godot, validates/imports the project, exports the Windows executable, and uploads the output as the PolygonVillageRPG-Windows-x64 workflow artifact.

The artifact includes the Windows executable and its PCK data file, when the exporter emits a separate PCK.

To build locally with Godot 4.8 stable, open the project and choose **Project > Export > Windows Desktop**, or run:

```powershell
godot --headless --path . --export-release "Windows Desktop" "build/PolygonVillageRPG.exe"
```

## Project layout

```
project.godot
main.tscn
scripts/
  main.gd
  player.gd
export_presets.cfg
.github/workflows/windows-build.yml
```

## Next milestone

Add house interiors and door transitions, villager schedules and walk/idle animations, quests and dialogue choices, inventory, combat, saving/loading, and an expanded explorable region while keeping the fully polygonal visual direction.
