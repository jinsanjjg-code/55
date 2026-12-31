# Polygon Village RPG

A Windows-first 3D RPG prototype built with **Godot 4.8 stable**.

## Current world

The starting area is **Pinebrook**, a fully polygonal low-poly village with:
- Meadow terrain, polygon hills, roads, a central square, stones, and five houses.
- A winding river with procedural banks, gravel bed, reeds, animated flowing water, and a wooden crossing bridge.
- Low-poly clouds that drift slowly across the sky.
- A third-person polygon hero and four individually named villagers with dialogue.
- Market stall, well, benches, sign, lampposts, trees, rocks and garden scenery.

## Character facing and movement

The player camera yaw is independent from the body. WASD and arrow-key movement stays camera-relative, while the hero smoothly turns toward the actual travel direction, including strafing and reversing. Arm and leg pivots animate a matching walk/run cycle and settle back to idle when movement stops.

Villagers begin facing different directions toward the spawn area and smoothly turn to look at the player when he comes within 12 meters.

## OPL3 audio system

The game includes three independent Nuked-OPL3 1.8 YMF262 emulation instances:
- **SFX A:** percussive walking steps and a layered jump cue.
- **SFX B:** an FM chime when a villager dialogue message appears.
- **BGM:** an original looping village theme generated in real time with melody, arpeggio, and bass voices.

The C++ GDExtension wraps the full Nuked-OPL3 register-level core. It exposes direct and buffered register writes, the 18-channel chip state, and stereo PCM generation. Godot 4.8's `include_tags` restricts the runtime audio extension to `editor_runtime` (a game launched from the editor) and `template` (an exported game). This keeps the native DLL out of the editor UI's startup path while preserving in-editor gameplay and standalone runtime audio. Editor/debug runs use the `template_debug` DLL, and exported release games use the `template_release` DLL. godot-cpp documents `editor` and `template_debug` as ABI-compatible. The in-game sequencer uses melodic two-operator voices; the underlying emulator retains the complete YMF262 synthesis core.

Use the **전체**, **BGM**, and **효과음** sliders in the upper-left to adjust volume independently. Values are saved to user settings and restored next launch. Use **게임 종료** in the upper-right to close the game after confirmation.

Nuked-OPL3 by Nuke.YKT is included under LGPL-2.1-or-later. Its source and license are in addons/opl3/native/vendor/. The emulator is built as a separate Windows x64 GDExtension DLL.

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

The project builds **Windows x64 only** using the GitHub-hosted `windows-latest` runner. CI validates GDScript import in the editor without loading the runtime-only native audio extension, then exports and runs the actual Windows x64 executable for both audio and scene smoke tests.

Every push to `main` starts `.github/workflows/windows-build.yml`. The workflow downloads the official Godot 4.8 stable console build and Windows export templates, caches both in `.ci/godot`, restores and saves pinned godot-cpp, native OPL3 CMake objects, and the built Windows DLL in cache (including partial object files after a failed native build). The cache key tracks the pinned native build configuration rather than the small OPL3 wrapper source files, so wrapper edits reuse godot-cpp objects and rebuild only changed native files. The workflow builds debug and release OPL3 DLLs, imports the project with the runtime extension excluded by `include_tags`, exports the Windows executable, verifies three independent OPL3 PCM streams in the exported runtime, runs the exported main-scene smoke test, and uploads the output as the `PolygonVillageRPG-Windows-x64` workflow artifact. Character-facing changes only touch GDScript and documentation, so the native OPL3 cache key stays unchanged and the expensive C++ binding build remains reusable.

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
  audio_manager.gd
  opl3_smoke_test.gd
addons/opl3/
  opl3.gdextension
  native/
    CMakeLists.txt
    opl3_synth.cpp
    opl3_synth.h
    vendor/ (Nuked-OPL3 source and LGPL license)
shaders/
  river_water.gdshader
export_presets.cfg
.github/workflows/windows-build.yml
```

## Next milestone

Add riverbank swimming or wading, sound for water and weather, house interiors and door transitions, villager schedules and walking animations, quest/dialogue state, inventory, combat, saving/loading, and a larger explorable region.
