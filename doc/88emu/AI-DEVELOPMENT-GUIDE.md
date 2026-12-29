# 88emu AI Development Guide

**Purpose:** This document is the working engineering reference for AI agents modifying the Roland Sound Canvas emulation in this repository. Read it together with the root [AGENTS.md](../../AGENTS.md) and [CLAUDE.md](../../CLAUDE.md) before changing 88emu code.

**Status:** Living document. Hardware statements below are classified by evidence. The implementation notes describe the code state introduced by the control/audio-input work on 2026-12-29. Update this file whenever implementation or verification status changes. Do not silently turn an assumption into a hardware fact.

---

## 1. Project goal and non-negotiable rules

The goal is a high-fidelity emulation of the original Roland SC-8850 and SC-88Pro hardware, including their control surfaces, display, MIDI behavior, tone generation, sample playback, effects, audio routing, and firmware-visible timing.

1. **Accuracy is the priority.** Do not reduce emulation fidelity to optimize for mobile devices or for an assumed low-performance target. Performance decisions must be based on measured results on the target build and representative workload.
2. **Windows x64 is the only delivery target.** Use the GitHub-hosted `windows-2022` x64 runner for authoritative builds, tests, packaging, and artifacts. Do not spend development or CI time on Linux, macOS, Windows ARM64, mobile, or other-OS ports unless the user explicitly changes this requirement. Legacy platform presets elsewhere in the repository are not 88emu deliverables.
   The 88emu delivery formats are the Windows x64 standalone application and VST3 plugin; keep their build/install artifacts separate and validate each explicitly. Other formats and operating systems in the inherited Gearmulator tree are out of scope.
3. **Preserve real firmware behavior.** Panel controls should normally be delivered through the emulated matrix/direct input pins and scanned by the original firmware. Do not replace firmware menu logic with host-side shortcuts.
4. **Do not invent hardware behavior.** Every behavior must be supported by an owner/service manual, a schematic, ROM evidence, a measured unit, or an explicit and clearly labelled approximation. If a detail is unknown, leave it as a documented gap rather than guessing.
5. **Separate evidence from emulation policy.** A convenient host/UI behavior is not automatically the original hardware behavior. Label each approximation in code and this guide.
6. **Do not commit copyrighted ROM images.** ROMs belong in the user's configured ROM directory or private Library, never in Git. Tests should use synthetic data or small hand-built test programs, not redistributed ROM dumps. Record hashes/manifest references when needed, not ROM bytes.
7. **GitHub is the canonical workspace.** Follow the root AGENTS.md and CLAUDE.md: work on a feature branch, build/test with GitHub Actions hosted runners, preserve cache reuse, and report the real run and artifact status. The user's PC is for final hands-on validation, not the build server.
8. **Keep both product formats in view.** 88emu builds and packages a Windows x64 standalone application and VST3 plugin as separate artifacts. Do not report one as delivered when only the other was built or packaged; require a successful build and upload step for each.
9. **Do not claim full hardware accuracy from a compile.** A successful compile, a unit test, and a runtime comparison with an actual unit are three different levels of evidence.

## 2. Evidence hierarchy and confidence labels

Use this hierarchy when resolving behavior:

| Level | Evidence | How to use it |
|---|---|---|
| A | Original Roland service schematic, wiring diagram, service notes, or measured electrical behavior | Preferred for pin-level wiring, polarity, timing, service modes, and circuit behavior. |
| B | Original Roland owner manual or MIDI implementation chart | Preferred for user-visible controls, supported functions, connector behavior, operating modes, MIDI messages, and advertised specifications. |
| C | ROM/firmware analysis tied to a verified ROM image | Use to identify scan routines, tables, protocol state, and firmware choices. Record address/pattern/hash evidence so another developer can reproduce it. |
| D | Runtime comparison with a known-good physical unit | Essential for calibration, timing, analog behavior, and final compatibility. Record setup and test cases. |
| E | Existing emulator implementation and tests | Useful as the current model, but not proof that the model matches the physical unit. |
| F | Forum posts, third-party descriptions, intuition, or a convenient UI assumption | Leads only. Verify before implementation. |

Use these terms in code comments, issues, and this document:

- **Confirmed:** directly supported by level A-D evidence.
- **Implemented approximation:** deliberately simplified behavior; document what is omitted.
- **Unverified:** plausible but not validated against authoritative evidence or physical hardware.
- **Not implemented:** a known missing feature.
- **Regression-tested:** a specific automated test covers the behavior. This does not imply physical hardware validation.

For every new emulation behavior, write down: (1) the hardware fact, (2) the source/evidence, (3) the software path that reproduces it, (4) the test, and (5) remaining uncertainty.

## 3. Primary hardware references

Keep links to the original documentation close to the engineering notes:

- [Roland SC-88Pro Owner's Manual (official Roland PDF)](https://static.roland.com/assets/media/pdf/SC-88PRO_OM.pdf)
- [Roland SC-8850 Owner's Manual (official Roland PDF)](https://static.roland.com/assets/media/pdf/SC-8850_OM.pdf)
- [JUCE AudioProcessor reference](https://docs.juce.com/develop/classjuce_1_1AudioProcessor.html) — see `processBlock()` and `getBusBuffer()` for channel aliasing and bus views.
- [SC-8850 Service Notes (PDF mirror)](https://www.synfo.nl/servicemanuals/Roland/ROLAND_SC-8850_SERVICE_NOTES.pdf)
- [JUCE AudioProcessor reference](https://docs.juce.com/develop/classjuce_1_1AudioProcessor.html) — bus enablement and input/output buffer mapping.
- [JUCE AudioDeviceManager reference](https://docs.juce.com/develop/classjuce_1_1AudioDeviceManager.html) — maximum input/output channels and saved device setup.

The SC-8850 Service Notes link is a third-party mirror, not a Roland-hosted URL. Prefer an original service document or a verified scan when one is available. Check the document revision/page before relying on it.

Useful source sections:

- SC-88Pro Owner's Manual: front/rear panel descriptions; MIDI connector and routing modes; effect controls; external audio input; MIDI Implementation Chart; Specifications.
- SC-8850 Owner's Manual: VALUE encoder, EDIT/DRUM/EFFECT screens, INST MAP, F1-F4, part controls, MIDI implementation, utility and factory initialization.
- SC-8850 Service Notes: Test Mode; test 3 Switch/LED; test 4 LCD/Encoder; test 5 MIDI; test 7 Sound; test 8 EFX; test 9 Factory Data Load; block diagram, wiring diagram, and circuit diagrams.

Do not quote a manual based on a search snippet alone. Open the source and inspect the relevant page/diagram before changing code.

## 4. Hardware architecture and code map

### SC-8850

The SC-8850 implementation models an SH7016-based board (28.224 MHz), two XP tone generators, the LSP effects processor, the TC160G22AF gate array, USB/MIDI controller behavior, and a 160×64 SED1335-compatible LCD path.

Important files:

- `source/ronaldo/88emu/88lib/boards/sc8850.h` — public board API, button enum, chip/memory map notes, MIDI transport API.
- `source/ronaldo/88emu/88lib/boards/sc8850.cpp` — SH2 bus devices, gate-array behavior, panel scan events, encoder input, LCD DMA, LEDs, SCI/USB input.
- `source/ronaldo/88emu/88lib/mcu/sc8850_submcu.h/.cpp` — high-level emulation of the sub-MCU/USB MIDI monitor.
- `source/ronaldo/88emu/88lib/hardwareDevice.h/.cpp` — host-facing audio/MIDI/control adapter.
- `source/ronaldo/88emu/88emuplayer/ui/Emu88EditorPanel.cpp` — pointer/keyboard mapping to panel input.
- `source/ronaldo/88emu/88emuplayer/ui/Emu88EditorBindings.h` — skin control and shortcut bindings.
- `source/ronaldo/88emu/88emuplayer/ui/Emu88EditorLcd.h` — display rendering adapter.

Board facts already represented in source comments and the service documentation:

- Main panel switches SW1-SW19 are scanned as a 4-row × 6-column matrix (SS0-SS3 × PD0-PD5).
- PREVIEW and VALUE PUSH are not extra diode-matrix switches: they enter through separate direct gate-array inputs.
- The six panel LEDs are active-low firmware outputs represented in the UI as EDIT, DRUM, EFFECTS, SHIFT, SOLO, and MUTE.
- The LCD is 160×64 and uses a SED1335-compatible controller. The board transfers display data using DMA.
- The VALUE rotary encoder is separate from the panel switch matrix. Its push switch is a separate signal.
- The board exposes both USB virtual-cable input and SCI/serial MIDI input APIs. A host adapter must not silently conflate those physical paths.

Current software notes:

- `Sc8850Button` is the canonical bitmap enum; preserve its ordering because callers use bit positions.
- `Sc8850::setButtons()` feeds matrix state. `Sc8850::turnEncoder()` feeds encoder motion. `Sc8850::ValuePush` represents the direct encoder switch.
- `HardwareDevice::setPanelButtons()` and `turnPanelEncoder()` queue panel changes for the audio thread; do not call board CPU/matrix methods directly from the UI thread.
- The Windows x64 standalone exposes the SC-8850 USB / DIN MIDI choice. `BootOptions::sc8850DinMidi` is sampled by the board constructor before the first SH-2 reset; changing modes rebuilds the board without factory initialization. The PC/Mac SERIAL mode is not implemented, and physical DIN connector behavior still needs unit validation.

Service-mode verification priority:

1. Test 3: compare every switch state and LED state with the service-mode test.
2. Test 4: validate LCD patterns and VALUE encoder contrast direction/step behavior.
3. Test 5: verify MIDI input/output and transport selection.
4. Test 7/8: compare sound generation and effects test modes.
5. Test 9: verify factory/user data reload behavior.

Do not infer exact LCD contrast from UI brightness. It is a physical/service-mode adjustment and currently is not a verified visual equivalent.

### SC-88Pro

The SC-88Pro implementation models the H8/510-based main processor, panel sub-MCU/gate-array interfaces, XP3 tone generator, LSP effects processor, and character LCD.

Important files:

- `source/ronaldo/88emu/88lib/boards/sc88pro.h/.cpp` — H8 memory map, panel matrix, sub-MCU interface, LEDs, LCD controller, XP3/LSP rendering.
- `source/ronaldo/88emu/88lib/mcu/sc88_submcu.h/.cpp` — high-level emulation of sub-MCU MIDI/panel protocol.
- `source/ronaldo/88emu/88lib/hardwareDevice.h/.cpp` — host-facing audio/MIDI/control adapter.
- `source/ronaldo/88emu/88emuplayer/ui/Emu88EditorPanel.cpp` — panel interaction and UI event ordering.
- `source/ronaldo/88emu/88emuplayer/ui/Emu88EditorBindings.h` — button/shortcut mapping.

Confirmed panel and connector behavior:

- The panel is scanned as a 4×8 switch matrix.
- POWER is a supply switch, not a matrix key. Do not make the POWER bitmap position appear to the emulated firmware as a real key.
- SC-88 MAP and SC-55 MAP select instrument maps. ALL and MUTE have their expected panel role.
- Part, instrument, level, pan, reverb, chorus, key shift, and MIDI channel controls are represented by paired panel keys.
- The two printed DELAY positions are dummy matrix positions. DELAY is selected with the documented SC-88 MAP + KEY SHIFT chord. Do not implement those dummy positions as independent working switches.
- The lower paired buttons are mode-dependent: USER INST / SELECT selects the user-instrument context; the lower buttons then control vibrato or effect/parameter values according to the selected mode.
- The owner manual documents front and rear MIDI IN B jacks with a selector that makes only one jack active at a time. Both jacks feed the same logical IN B source; do not model them as two simultaneous firmware source identities.
- Documented MIDI routing modes include Standard A→Group A / B→Group B, X-connect, Merge→A, Merge→B, and A only. Preserve port/group identity when routing.
- The SC-88Pro adapter sends logical input ports 0/1 into the sub-MCU as IN A/IN B. `Sc88SubMcu::voiceMessage()` stores the source ID in bits 4-5 of the mailbox `channel` field; each source also has independent running-status and SysEx parser state. The original H8 firmware receives that source tag, so do not add a second host-side swap/merge transform before the firmware. A regression test locks down the source bits and parser isolation.
- IN B Front/Rear is a physical mux: only the selected jack is active, and both connectors feed the same logical IN B source. Windows x64 standalone currently implements an explicit host-side approximation: each host MIDI endpoint assigned to group B can be tagged Front or Rear, and the global emulator selection admits only endpoints matching the selected jack. Group-A events from the same endpoint remain unaffected. This routing filter is applied before events reach the logical IN B source, but it is not yet the native IC14 select-pin path or the firmware-backed menu/SRAM setting; the player-config selector must remain labelled as an approximation until those paths are traced and tested.
- The rear panel has stereo AUDIO INPUT (L/R) jacks and an input-volume knob, in addition to OUTPUT 1 and OUTPUT 2. The unit's advertised specification lists four output jacks.

Software-specific notes:

- `Sc88ProButton` in `sc88pro.h` is the authoritative bitmap enumeration. Keep dummy positions dummy.
- The `subMcuRead(SmPanelData)` / `subMcuWrite(SmPanelData)` path implements the original matrix scan interface. Prefer exercising this path over adding a host-side menu model.
- SC-88Pro has no SC-8850-style VALUE encoder. The host-side dial method must not accidentally make a Pro panel appear to have one.
- The board's H8 LCD busy delay is currently a small timing approximation (the current constant is documented in `sc88pro.cpp`). Do not change it without a measured timing trace or firmware evidence.
- The SC-88 sub-MCU is currently high-level emulation, not execution of a verified sub-MCU ROM. Keep that limitation explicit in all accuracy claims.

## 5. Host audio input implementation (current baseline)

The SC-88Pro manual documents stereo rear AUDIO INPUT jacks and a physical input-volume knob. This feature was missing from the host/device contract and the standalone processor previously declared an output-only bus.

The current baseline now implements:

1. `HardwareDevice::getChannelCountIn()` returns 2 for exactly `DeviceModel::Sc88Pro`, and 0 for all other models.
2. `HardwareDevice::processAudio()` receives the host input array. For SC-88Pro only, input channel 0 is added to output channel 0 and input channel 1 to output channel 1 after the synth's output chain.
3. `Processor` declares a stereo `Audio Input` bus enabled by default (the layout may still be disabled by a host); the main output remains stereo. Only the SC-88Pro hardware device consumes the external signal.
4. `isBusesLayoutSupported()` accepts either a disabled input bus or a stereo input bus; it continues to reject other input/output layouts.
5. `Processor::processBlock()` obtains input and output views with JUCE's `getBusBuffer()`. JUCE may alias matching stereo input/output channels in the process-block buffer; copy the input into the preallocated `m_stereoInputScratch` **before** clearing or writing the output view. The scratch is allocated in `prepareToPlay()` (at least 65,536 samples per channel); an even larger unexpected host block safely omits external input for that block instead of allocating in the audio callback.
6. Clear/process/gain/limiter/record/reverse operations must use the output bus view, not clear the combined process buffer before reading/preserving input.
7. The standalone processor's stereo `Audio Input` bus is enabled by default. `Emu88Standalone::openDevices()` initializes the audio manager with zero *default/fallback* input channels so its fallback can never silently open the computer's default microphone. If the saved setup contains an explicitly selected input endpoint, old setups without an input-channel mask are migrated to the first two channel bits before JUCE restores the named endpoint. The bus remains available; choosing an input in Audio settings explicitly writes the first two input-channel bits.
8. The Audio settings page provides an `Input (SC-88Pro)` selector. `<none>` closes the input; choosing an endpoint requests its first two channels. The first two channel bits are stored in the device setup. A mono endpoint may be rejected by the device backend; verify this behavior and show the backend's error rather than silently pretending stereo input is connected.
9. Switching output endpoints on the same backend preserves the selected input device and input channel mask. Switching backends clears the old backend's device names and masks. 88emu calls `selectAudioDeviceType(..., outputChannels, inputChannels, true)`: the last argument keeps the processor bus available but sets JUCE's default-device fallback input capacity to zero. For non-ASIO backends it explicitly selects only the new backend's default OUTPUT. The helper defaults to zero requested input channels and `_leaveInputUnselected=false` for other clients, preserving their existing behavior.
10. The input path is a unity-gain dry feed-through. It is deliberately outside the emulated synth DAC/output circuit, because the SC-88Pro external input is a separate line-input path.

**Known limitations of this baseline:**

- The real input-volume potentiometer range/taper/calibration has not been measured or modelled.
- Input-specific effects/routing behavior has not been proved to match the real unit; do not claim that the current path is effect-processed.
- The JUCE input bus is active by default but can be disabled by a host. In standalone mode, no input is requested/opened unless the saved configuration contains an explicitly selected endpoint; this also prevents a default-device fallback from silently opening a microphone. The Audio settings page has an `Input (SC-88Pro)` selector with `<none>` plus the current driver's input endpoints. Selecting an endpoint explicitly requests its first two channels. Validate this with a real Windows input device; compilation alone does not prove endpoint selection works on every backend.
- The shared `selectAudioDeviceType()` helper defaults to zero requested input channels and `_leaveInputUnselected=false` so unrelated player clients retain their original behavior. 88emu passes its input-bus count and `_leaveInputUnselected=true`; backend changes choose the default output only and set JUCE's fallback input capacity to zero until the user selects a device. On same-backend output changes, the selected input endpoint is preserved; on backend changes, stale input endpoint names/channel masks are cleared and the user must select a device from the new backend.
- The callback scratch buffer is at least 65,536 samples per channel. If a host supplies a larger block than the preallocated scratch, the synth continues but external input is omitted for that block to avoid real-time allocation.
- Verify input/output latency, clipping/headroom, mono-input behavior, and whether the real module mixes its input before/after any internal circuitry against the manual and a physical unit. The host path accepts one or two input channels; for a mono device only the left host channel is populated.
- The current automated test proves the host/device stereo channel contract and unity dry mix, not analog gain calibration.

Do not broaden input channels to SC-8850, SC-880, VE-GS Pro, SK-88Pro, or another model merely because it shares some board code. Add model-specific input only after confirming the physical connectors and signal path.

## 6. Panel input architecture and timing contract

The normal control path is:

```text
RML skin pointer/keyboard event
  -> Editor::setPointerButton / setKeyboardButton
  -> Editor::sendButtons / HardwareDevice::turnPanelEncoder
  -> HardwareDevice thread-safe pending command queue
  -> collectPanelCommands() on audio thread
  -> applyDuePanelCommand()
  -> Sc8850::setButtons / Sc8850::turnEncoder
     or Sc88Pro::setButtons()
  -> firmware/gate-array scan
  -> LCD and LED state returned via DisplaySnapshot
  -> UI renders firmware-owned state
```

Rules:

- Do not modify RML DOM from an audio/MIDI callback. Use the established message-thread dispatch pattern.
- Do not call board methods directly from mouse callbacks. Use `HardwareDevice` queue entry points.
- Do not skip the firmware scan for a physical panel action.
- `g_minimumPanelEdgeSamples` currently keeps a press/release edge visible to the firmware even when the UI gesture completes within one host audio block. Preserve this unless a board-specific scan period is measured and the behavior is intentionally refined.
- The SC-8850 VALUE push switch and encoder rotation are separate input signals. A valid push+turn interaction must keep the push switch asserted while encoder detents are queued; it must not convert all drags into turn-only input.
- The SC-8850 UI now asserts `Sc8850Button::ValuePush` on pointer down for the VALUE knob, allowing the subsequent drag/change events to reach the firmware while ENCSW is held. Document-wide mouse-up releases the button. A click still schedules a short post-release pulse so the firmware sees a scan-visible push.
- The SC-880 dial retains its previous click-only push behavior. Do not generalize the SC-8850 gesture change to the SC-880 without separate evidence.
- Keyboard equivalents should be tested for simultaneous press/turn as well (for example, holding the mapped VALUE push key while moving the knob, where supported).

## 7. MIDI routing and firmware boundaries

Do not flatten the Sound Canvas MIDI architecture into a single undifferentiated port.

- SC-88Pro supports two logical part groups (A/B); the SC-8850 USB interface exposes four virtual cables (A-D), one per part group.
- Preserve `SMidiEvent::port` all the way from host input through the device to MIDI output.
- SC-88Pro connector selection and routing modes are distinct concerns: physical IN B front/rear selector, logical A/B group mapping, X-connect/merge modes, and MIDI OUT/THRU behavior must be modelled independently.
- The SC-88Pro owner manual defines `IN B Sel.` as Front/Rear, says the inactive B connector cannot be used simultaneously, and requires a power-on cycle after changing the setting (Owner's Manual, §7, p.137: [PDF](https://static.roland.com/assets/media/pdf/SC-88PRO_OM.pdf#page=137)).
- Service Test 4 diagnoses Rear IN B through Main Board JK2/IC19/IC14/IC10 and Front IN B through the Phones Board/Main Board IC14/IC10 (SC-88Pro Service Notes, p.6: [PDF](https://www.synfo.nl/servicemanuals/Roland/ROLAND_SC-88PRO_SERVICE_NOTES.pdf#page=6)). The p.10 block diagram distinguishes the H8/510 main CPU (IC1) from the M38881M2 sub-CPU (IC10): it connects the switch/LED matrix to the sub-CPU and routes MIDI IN directly to that sub-CPU, while the COMPUTER interface reaches it through IC4 ([Service Notes p.10](https://www.synfo.nl/servicemanuals/Roland/ROLAND_SC-88PRO_SERVICE_NOTES.pdf#page=10)). The p.3 parts list identifies Main Board IC12 and IC14 as TC74HC00AF-TP2 quad 2-input NAND gates ([Service Notes p.3](https://www.synfo.nl/servicemanuals/Roland/ROLAND_SC-88PRO_SERVICE_NOTES.pdf#page=3)). These facts move the native IN B selector investigation to the sub-CPU/input-logic boundary; they do not yet establish the NAND gate pin mapping, select net, or state owner, and they do not support assuming an H8/510 SRAM byte or GPIO drives the mux.
- Windows standalone currently approximates that mux in host MIDI routing before the emulated sub-MCU: each host input assigned to group B is tagged `Front` or `Rear`; the global selector admits only matching B events, while group A from the same input remains unaffected. Switching the selector rebuilds the emulated board without factory initialization. The setting is stored in 88emu player configuration, not in the SC-88Pro's native menu/firmware state. The service notes place the panel switch matrix and MIDI IN paths at the sub-CPU boundary, and identify IC12/IC14 as NAND logic, but do not identify the gate pin mapping, select net/polarity, or how the sub-CPU persists this setting. This per-device jack model requires Standalone's `MidiInputRouting`; the VST3 `processBlock()` path receives the DAW MIDI buffer as port 0 and has no physical Front/Rear endpoint identity, so the host-side selector is shown only in Standalone. Keep it explicitly labelled as an approximation; do not invent an H8 port, SRAM address, or IC pin.
- Private ROM inspection breadcrumb (not a Git asset): `/88emu-ROMs/SC88Pro/sc88pro_valid.bin` is the 1 MiB external H8/510 control image, MD5 `9d4c2f123b4451d8ee75c3b982760f28`, matching the user's `ROM-MANIFEST.json`. A string scan finds the `IN B Sel.` label at ROM offset `0x0DCF5B` and adjacent Rear/Front option text at `0x0CE1FB`. These are string locations only: no verified H8/510 cross-reference connects them to the native selector state or the IC12/IC14 input path. Since the service notes assign the switch matrix and MIDI IN paths to the sub-CPU, the external H8 ROM may not contain the decisive selector logic. Keep the player-config mux explicitly labelled as an approximation until the sub-CPU/control-net path is established.
- A linear sweep of the private SC-88Pro H8/510 ROM also finds DP-relative accesses to `B074`: ROM code offset `0x01374A` sets bit 2; `0x01390D`, `0x0140EE`, and `0x0140FB` test bits 0/1. These do **not** identify `B074` as the IN B selector: the active DP page has not been proven, the accesses do not link the menu text to a verified SRAM value, and the service block diagram puts the physical MIDI mux at the sub-CPU input boundary. Do not bind the Front/Rear selector to `B074`, or assume it is controlled by an H8/510 GPIO, from these references alone.
- The SC-8850's rear COMPUTER switch selects USB, SERIAL (PC/Mac), or MIDI operation. In USB mode, the manual's routing diagram exposes the four USB part-group cables A-D. In MIDI mode, DIN IN 1 feeds part group A and DIN IN 2 feeds group B; groups C/D are not available, and USB/Serial computer data is disabled. The user manual says to power off before changing the rear switch. See [official Owner's Manual p.17](https://static.roland.com/assets/media/pdf/SC-8850_OM.pdf#page=17) and [p.22](https://static.roland.com/assets/media/pdf/SC-8850_OM.pdf#page=22).
- `BootOptions::sc8850DinMidi` feeds the COMPUTER-switch mode into the board constructor before its first CPU reset, so the firmware sees the ADC strap at boot. The MIDI settings page exposes USB (four groups) or DIN MIDI (two groups); changing the mode persists it and restarts a valid running SC-8850, matching the manual's power-cycle requirement.
- In USB mode, `HardwareDevice` keeps the four-cable `usbMidiIn()` / `readMidiOut()` path. In DIN mode, host input events on logical ports A/B are serialized into SCI channels 0/1. The board-level regression test confirms that `sciMidiIn(0, ...)` and `sciMidiIn(1, ...)` enqueue on distinct SCI receivers. The two SCI transmit byte queues are parsed independently into MIDI events; SCI0 is identified as MIDI OUT 2 and SCI1 as MIDI OUT 1 by the board wiring comment, so the adapter maps those to host output ports 1 and 0 respectively.
- Windows standalone routing: in SC-8850 DIN mode the standalone MIDI settings expose separate endpoint selectors for physical MIDI OUT 1 and OUT 2. Event port 0 is sent only to the selected OUT 1 endpoint; port 1 is sent only to OUT 2. The audio callback places port-tagged short messages and SysEx into a bounded single-producer/single-consumer queue; a dedicated worker thread transfers them to each endpoint's JUCE `MidiOutput` background scheduler with the original block sample offset. The callback never calls `sendBlockOfMessages()` or performs endpoint open/close operations. Packet timestamps use JUCE's high-resolution millisecond clock so the background scheduler's time base does not inherit the 32-bit millisecond counter wrap. Queue overflow is counted and drops the excess packet rather than blocking audio. If a saved endpoint is disconnected, its identifier is retained and the output stays silent until the user selects an available device.
- VST3 limitation: the plugin/DAW interface still exposes one JUCE MIDI output stream, so OUT 1 and OUT 2 cannot be independently routed to separate Windows devices from a VST3 host. The Serial (PC/Mac) COMPUTER position remains out of scope; do not equate it with DIN MIDI. Separate endpoint UI and routing are a standalone-app feature only. Physical connector validation is still required.
- Sub-MCU high-level emulation is a compatibility boundary. If replacing HLE with instruction-level emulation, first establish the ROM identity, boot protocol, timing, and deterministic integration tests.

## 8. Regression tests and verification

### Automated tests

The main integration test is:

- Source: `source/ronaldo/88emu/88lib/tests/hardwareDevice_test.cpp`
- Target: `hardwareDevice_test`
- CTest name: `hardwareDevice`
- CMake registration: `source/ronaldo/88emu/88lib/CMakeLists.txt`

Current tests cover several transport/board concerns and the SC-88Pro low-level LED/matrix/display-enable behavior. The tests exercise the SC-8850 VALUE PUSH/encoder gate-array event sequence and the DIN-mode transport selection / independent SCI TX byte queues using synthetic ROM-sized buffers, without redistributing firmware. The 2026-12-29 changes add audio-input regression coverage:

- SC-8850 stores key and encoder events in one fixed 64-slot FIFO (up to 32 key and 32 encoder events) so a VALUE PUSH press, one or more detents in either direction, and release retain their exact arrival order even when the firmware has not serviced the first IRQ. This tests the board/firmware bus contract, not the RML pointer gesture itself.
- SC-8850's 32-position gate-array panel scan returns active-low matrix states and active-high direct VOLSW/ENCSW states, including press and release; the firmware-facing key IRQ path queues matrix and direct-input press/release packets in order; each of the six active-low LED output pins is independently mapped to its public LED bit and the combined output is also checked through the LCD command/data register write path.
- SC-8850 DIN mode's two physical transmit byte vectors are checked independently for both short MIDI messages and two distinct SysEx messages; a later read must not replay bytes from either output.
- At the HardwareDevice boundary, two independent SCI MIDI parsers retain port IDs, running status and partial SysEx across consecutive blocks; the regression verifies OUT 1/OUT 2 mapping and no replay after draining.
- All 21 SC-8850 panel controls (SW1-SW19, VALUE PUSH/ENCSW, PREVIEW PUSH/VOLSW) have explicit expected scan-code tests for both press and release, including the inverted bit-7 polarity of the two direct inputs.
- SC-8850 can be constructed in SCI/DIN mode before its first CPU reset; DIN logical groups A/B enqueue on separate SCI receivers; and the two SCI output byte queues are returned independently without merging or replaying previously read bytes.
- SC-88Pro advertises exactly two input channels.
- The pure standalone MIDI input routing filter suppresses a host endpoint assigned to the inactive SC-88Pro B jack, preserves logical group A, and leaves routing unchanged on other models; this locks down the front/rear exclusivity rule without requiring physical MIDI hardware.
- A stereo input buffer is mixed into the left/right output at unity when the board is selected.
- SC-8850 advertises zero input channels and does not leak a supplied host buffer into its output.
- These tests use no copyrighted Sound Canvas ROM data; constructor validity is not required for testing the device's input-channel contract.

Run the focused test on the Windows x64 hosted runner:

```powershell
cmake --build build --config Release --target hardwareDevice_test --parallel 4
ctest --test-dir build -C Release -R "^hardwareDevice$" --output-on-failure
```

The dedicated workflow must configure with `-DBUILD_TESTING=ON`, build `88emuplayer_Standalone`, `88emuplayer_VST3`, `88EmuCli`, and `hardwareDevice_test`, run the focused CTest case, then stage and upload separate standalone and VST3 ZIP artifacts. Do not use a successful standalone compile as a substitute for the VST3 build or regression test.

### Manual / physical verification checklist

Automated tests do not validate the RML gesture or the real analog hardware path. On a Windows x64 build:

**SC-8850 panel**
- Confirm every matrix key and LED against service Test 3.
- Turn VALUE one detent at a time, then press VALUE without turning.
- Press and hold VALUE while rotating; verify firmware coarse edit behavior, including the documented multi-step effect (where applicable).
- Test a very short click and ensure the push event is not lost.
- Enter service Test 4 and compare LCD pattern selection and encoder-controlled contrast direction.
- Verify EDIT/DRUM/EFFECTS/SHIFT/SOLO/MUTE LED correspondence.

**SC-88Pro panel and routing**
- Verify all matrix keys; POWER must remain a supply switch, not a matrix key.
- Verify the two dummy DELAY positions do not act as independent keys.
- Verify SC-88 MAP + KEY SHIFT selects the documented Delay behavior.
- Verify USER INST/SELECT mode-dependent lower controls.
- Test Standard, X-connect, Merge-to-A, Merge-to-B, and A-only routing with identifiable port A/B MIDI data.
- Verify the IN B Front/Rear selector makes only the selected connector active.

**SC-88Pro audio input**
- In standalone Audio settings, select a real device in `Input (SC-88Pro)`; the default `<none>` selection must leave audio capture inactive.
- Verify changing output devices on the same driver preserves the input endpoint; changing audio backend must clear the old endpoint, select only the new default output, and keep input capture closed until a new endpoint is selected.
- Feed a low-level stereo signal into the input bus with the Sound Canvas idle; confirm the dry input appears at the corresponding output channels. Select `<none>` and verify the input disappears.
- Test an input endpoint with fewer than two channels; the device backend must report failure clearly rather than returning a false stereo success.
- Play a synth note simultaneously and confirm the input is summed with the module output.
- Check headroom/clipping and latency at several host buffer sizes.
- Compare with a physical SC-88Pro and record the input-volume knob position, source level, output level, and any processing/routing differences.
- Verify input bus can remain disabled for every non-Pro model.

For hardware comparisons, record exact host sample rate, block size, audio interface, input/output gain, panel settings, ROM hashes, and a repeatable MIDI/audio stimulus.

## 9. Known gaps and next priorities

These are known open items, not permission to invent behavior:

| Item | Current status | Next evidence/action |
|---|---|---|
| SC-88Pro stereo host input | Unity dry feed-through implemented and covered by device regression test | Validate JUCE standalone bus enablement, real level/taper, latency, and the physical input signal path. |
| SC-8850 VALUE push+turn | Pointer gesture now holds ENCSW during rotation; direct-pin order and scan polarity are covered by no-ROM gate-array tests | Add a GUI-level event test if the RML test harness supports it; verify coarse edit against service/owner docs and hardware. |
| SC-8850 physical VOLUME pot | Host output gain exists, but it is not the original hardware pot's measured curve | Find schematic/ADC or firmware evidence; compare physical gain at repeatable knob positions. |
| SC-88Pro input-volume knob | Not modelled as the hardware potentiometer | Measure curve and determine whether it is in analog input gain or another path. |
| SC-88Pro front/rear MIDI IN B | Owner's Manual p.137 documents exclusive Front/Rear selection and a power cycle; Service Test 4 p.6 diagnoses the physical paths separately (Rear: JK2/IC19/IC14/IC10; Front: Phones Board/Main Board IC14/IC10). Host-side per-input jack tags and global gating exist, with both directions covered by tests. | Trace the native setting's SRAM persistence and exact IC14 select pin/H8 port; verify Test 4 and routing with a physical unit. |
| SC-88Pro MIDI A/B routing modes | The host adapter preserves IN A/IN B identity through sub-MCU mailbox source bits; original H8 firmware owns Standard/X-connect/Merge/A-only routing | Validate each firmware routing mode with source-tagged MIDI vectors and a physical SC-88Pro; avoid duplicate host-side transforms. |
| SC-8850 USB/DIN MIDI transport | USB four-group and SCI two-group modes feed the firmware separately. Windows x64 standalone now has separate DIN OUT 1/OUT 2 endpoint selectors and worker-thread routing; VST3 still exports one merged host MIDI stream. | Validate DIN input/output on a two-port Windows MIDI interface; compare connector mapping, byte timing, and SysEx behavior with hardware; later investigate VST3 multi-output buses. |
| SC-8850 LCD contrast | Service Test 4 adjusts contrast with VALUE encoder; UI does not model analog contrast | Determine whether there is a firmware-visible value or physical-only voltage control. |
| SC-88Pro LCD busy timing | Current delay is a documented heuristic, not measured timing | Capture busy/read traces or derive exact timing from controller/firmware tests. |
| Sub-MCU execution | SC-88Pro and SC-8850 use high-level emulation in parts of the control/MIDI path | Keep protocol tests; replace HLE only with verified ROM evidence and timing/boot tests. |
| Full panel workflow coverage | Existing test exercises low-level SC-88Pro matrix/LED wiring; no comprehensive physical panel workflow suite | Add focused board-level tests for SC-8850 scan edges, direct inputs, LED ports, and menu-level firmware reactions. |

Recommended order after this change:

1. Confirm the Windows x64 gate-array regression passes and verify the SC-8850 VALUE gesture on a Windows runtime.
2. Validate SC-88Pro host input bus availability in standalone and in a DAW; perform a physical unit comparison.
3. Trace native `IN B Sel.` across the switch-matrix/sub-CPU boundary and the IC12/IC14 NAND input circuit. Identify the exact gate pins and select signal/polarity, then establish the sub-CPU persistence/boot source before replacing the host-side approximation; validate both physical connectors with Service Test 4 on a real SC-88Pro.
4. Extend SC-8850 service Test 3/Test 4 coverage from the current synthetic scan/LED vectors to firmware-driven service-menu reactions; validate the complete switch/LED sequence on hardware.
5. Measure physical input/volume curves and LCD busy timing before modelling them.
6. Validate SC-8850 DIN IN 1/2 and the independent standalone MIDI OUT 1/2 endpoints on a two-port Windows MIDI interface; then address sub-MCU HLE. VST3 multi-output routing remains a separate host-format task.

## 10. Change checklist for future AI agents

Before coding:

- [ ] Read root `AGENTS.md`, `CLAUDE.md`, and this guide.
- [ ] Identify the exact model, board variant, panel variant, and host product affected.
- [ ] Locate the relevant manual/service page/schematic/ROM evidence. Record the source and confidence.
- [ ] Trace the full path from physical connector/button to firmware-visible bus/API and back to UI/audio.
- [ ] Inspect existing tests and the dedicated Windows x64 workflow; preserve cache and path filters.
- [ ] Work on a feature branch. Never upload ROM bytes.

During coding:

- [ ] Preserve device-specific behavior; do not share a panel mapping unless the wiring is proven shared.
- [ ] Keep UI callbacks on the UI thread and board mutation on the audio/device thread via the queue.
- [ ] Keep audio input and output bus indexing explicit. Never clear the combined JUCE process buffer before reading active input channels.
- [ ] Add a focused regression test with deterministic synthetic input whenever possible.
- [ ] Comment approximations and list omitted hardware behavior.
- [ ] Update this guide in the same change if facts, architecture, commands, tests, or open gaps change.

Before finishing:

- [ ] Build the smallest relevant 88emu targets on the GitHub-hosted Windows x64 runner.
- [ ] Run the focused CTest cases and inspect their logs.
- [ ] Check the exact workflow run, cache result, package step, and artifact upload status.
- [ ] Compare the diff against hardware evidence; verify no dummy key/pin or port mapping was inadvertently enabled.
- [ ] Open a PR with changed files, test evidence, known limitations, and the physical tests still required.
- [ ] Do not claim physical hardware validation unless a real unit was actually tested.

---

## Appendix A. Quick path reference

| Concern | Primary location |
|---|---|
| Device host contract (audio/MIDI/panel queue) | `source/ronaldo/88emu/88lib/hardwareDevice.h/.cpp` |
| SC-8850 hardware | `source/ronaldo/88emu/88lib/boards/sc8850.h/.cpp` |
| SC-88Pro hardware | `source/ronaldo/88emu/88lib/boards/sc88pro.h/.cpp` |
| SC-8850 sub-MCU HLE | `source/ronaldo/88emu/88lib/mcu/sc8850_submcu.h/.cpp` |
| SC-88 sub-MCU HLE | `source/ronaldo/88emu/88lib/mcu/sc88_submcu.h/.cpp` |
| Player audio buses and callback | `source/ronaldo/88emu/88emuplayer/Emu88Processor.cpp/.h` |
| Standalone audio setup / input selector | `source/ronaldo/88emu/88emuplayer/app/Emu88Standalone.cpp`; `ui/Emu88EditorAudioMidi.cpp`; `ui/Emu88EditorSettings.cpp`; `assets/emu88PlayerSettings.rml` |
| Shared audio endpoint routing | `source/framework/juce/jucePlayerLib/audioRouting.cpp/.h` |
| Panel events / RML integration | `source/ronaldo/88emu/88emuplayer/ui/Emu88EditorPanel.cpp` |
| Button maps and shortcuts | `source/ronaldo/88emu/88emuplayer/ui/Emu88EditorBindings.h` |
| LCD snapshots / rendering | `source/ronaldo/88emu/88emuplayer/ui/Emu88EditorLcd.h` |
| Hardware/device regression | `source/ronaldo/88emu/88lib/tests/hardwareDevice_test.cpp` |
| Test registration | `source/ronaldo/88emu/88lib/CMakeLists.txt` |
| Focused Windows build/test | `.github/workflows/88emu-windows-x64.yml` |
