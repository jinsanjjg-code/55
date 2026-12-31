extends Node

var master_volume: float = 0.80
var bgm_volume: float = 0.55
var sfx_volume: float = 0.80

const SAMPLE_RATE: int = 44100
const STREAM_BUFFER_SECONDS: float = 0.35
const BGM_STEP_SECONDS: float = 0.30
const SETTINGS_PATH: String = "user://audio_settings.cfg"
const BGM_MELODY: Array[int] = [76,79,83,79,81,79,76,72,74,79,81,79,76,74,72,74,76,79,83,86,84,83,79,76,74,79,81,83,79,76,74,72]
const BGM_CHORD_ROOTS: Array[int] = [60,55,57,53]
const BGM_ARPEGGIO: Array[int] = [0,7,12,7,4,7,12,7]

var _opl3_extension: Resource
var _engines: Array[Dictionary] = []
var _note_off_events: Array[Dictionary] = []
var _bgm_accumulator: float = 0.0
var _bgm_step: int = 0
var _alternate_footstep: bool = false


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    _load_settings()
    # Load the native extension only when the game starts. Do not preload the DLL
    # while the editor scans scripts; a bad native module must not crash project import.
    _opl3_extension = load("res://addons/opl3/opl3.gdextension")
    if _opl3_extension == null:
        push_error("Could not load the Nuked OPL3 GDExtension resource.")
        return
    if not ClassDB.class_exists(&"OPL3Synth"):
        push_error("Nuked OPL3 GDExtension did not register OPL3Synth.")
        return

    # Two independent SFX YMF262 chips and a third chip dedicated to BGM.
    _create_engine("SFX_Player")
    _create_engine("SFX_World")
    _create_engine("BGM_Player")
    _apply_volumes()
    _advance_bgm_step()


func _process(delta: float) -> void:
    if _engines.size() != 3:
        return
    _update_note_off_events(delta)
    _bgm_accumulator += delta
    while _bgm_accumulator >= BGM_STEP_SECONDS:
        _bgm_accumulator -= BGM_STEP_SECONDS
        _advance_bgm_step()
    _fill_audio_buffers()


func _create_engine(player_name: String) -> void:
    var synth: Object = ClassDB.instantiate(&"OPL3Synth")
    synth.call("initialize", SAMPLE_RATE)

    var stream := AudioStreamGenerator.new()
    stream.mix_rate = SAMPLE_RATE
    stream.buffer_length = STREAM_BUFFER_SECONDS

    var player := AudioStreamPlayer.new()
    player.name = player_name
    player.stream = stream
    player.bus = "Master"
    add_child(player)
    player.play()
    var playback := player.get_stream_playback() as AudioStreamGeneratorPlayback
    _engines.append({"synth": synth, "player": player, "playback": playback})


func _fill_audio_buffers() -> void:
    for engine_data in _engines:
        var synth: Object = engine_data["synth"]
        var playback: AudioStreamGeneratorPlayback = engine_data["playback"]
        if playback == null:
            continue
        var available: int = playback.get_frames_available()
        if available <= 0:
            continue
        var frame_count: int = mini(available, 2048)
        var frames: PackedVector2Array = synth.call("render_frames", frame_count)
        playback.push_buffer(frames)


func _update_note_off_events(delta: float) -> void:
    for index in range(_note_off_events.size() - 1, -1, -1):
        var event: Dictionary = _note_off_events[index]
        var remaining: float = float(event["remaining"]) - delta
        if remaining <= 0.0:
            var engine_index: int = int(event["engine"])
            if engine_index >= 0 and engine_index < _engines.size():
                var synth: Object = _engines[engine_index]["synth"]
                synth.call("note_off", int(event["channel"]))
            _note_off_events.remove_at(index)
        else:
            event["remaining"] = remaining
            _note_off_events[index] = event


func _schedule_note_off(engine_index: int, channel: int, seconds: float) -> void:
    _note_off_events.append({"engine": engine_index, "channel": channel, "remaining": seconds})


func play_effect(effect_name: String) -> void:
    if _engines.size() != 3:
        return
    match effect_name:
        "footstep":
            var synth: Object = _engines[0]["synth"]
            var pitch: int = 43 if not _alternate_footstep else 46
            _alternate_footstep = not _alternate_footstep
            synth.call("note_on", 0, pitch, 0.42, 3)
            _schedule_note_off(0, 0, 0.085)
        "jump":
            var synth: Object = _engines[0]["synth"]
            synth.call("note_on", 0, 79, 0.82, 1)
            synth.call("note_on", 1, 67, 0.40, 2)
            _schedule_note_off(0, 0, 0.16)
            _schedule_note_off(0, 1, 0.22)
        "talk":
            var synth: Object = _engines[1]["synth"]
            synth.call("note_on", 0, 78, 0.56, 0)
            synth.call("note_on", 1, 85, 0.36, 1)
            _schedule_note_off(1, 0, 0.32)
            _schedule_note_off(1, 1, 0.46)


func _advance_bgm_step() -> void:
    if _engines.size() != 3:
        return
    var synth: Object = _engines[2]["synth"]
    var step: int = _bgm_step
    var root_note: int = BGM_CHORD_ROOTS[int(step / 8)]
    synth.call("note_off", 0)
    synth.call("note_off", 1)
    synth.call("note_on", 0, BGM_MELODY[step], 0.68, 0)
    synth.call("note_on", 1, root_note + 12 + BGM_ARPEGGIO[step % 8], 0.30, 1)
    if step % 8 == 0:
        synth.call("note_off", 2)
        synth.call("note_on", 2, root_note - 12, 0.68, 2)
    elif step % 8 == 7:
        synth.call("note_off", 2)
    _bgm_step = (_bgm_step + 1) % BGM_MELODY.size()


func set_master_volume(value: float) -> void:
    master_volume = clampf(value, 0.0, 1.0)
    var bus_index: int = AudioServer.get_bus_index("Master")
    if bus_index >= 0:
        AudioServer.set_bus_volume_db(bus_index, _volume_to_db(master_volume))
    _save_settings()


func set_bgm_volume(value: float) -> void:
    bgm_volume = clampf(value, 0.0, 1.0)
    if _engines.size() == 3:
        var player: AudioStreamPlayer = _engines[2]["player"]
        player.volume_db = _volume_to_db(bgm_volume)
    _save_settings()


func set_sfx_volume(value: float) -> void:
    sfx_volume = clampf(value, 0.0, 1.0)
    for engine_index in [0, 1]:
        if _engines.size() > engine_index:
            var player: AudioStreamPlayer = _engines[engine_index]["player"]
            player.volume_db = _volume_to_db(sfx_volume)
    _save_settings()


func _apply_volumes() -> void:
    var bus_index: int = AudioServer.get_bus_index("Master")
    if bus_index >= 0:
        AudioServer.set_bus_volume_db(bus_index, _volume_to_db(master_volume))
    if _engines.size() == 3:
        (_engines[2]["player"] as AudioStreamPlayer).volume_db = _volume_to_db(bgm_volume)
        (_engines[0]["player"] as AudioStreamPlayer).volume_db = _volume_to_db(sfx_volume)
        (_engines[1]["player"] as AudioStreamPlayer).volume_db = _volume_to_db(sfx_volume)


func _volume_to_db(value: float) -> float:
    return -80.0 if value <= 0.0001 else linear_to_db(value)


func _load_settings() -> void:
    var config := ConfigFile.new()
    if config.load(SETTINGS_PATH) != OK:
        return
    master_volume = clampf(float(config.get_value("audio", "master", master_volume)), 0.0, 1.0)
    bgm_volume = clampf(float(config.get_value("audio", "bgm", bgm_volume)), 0.0, 1.0)
    sfx_volume = clampf(float(config.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)


func _save_settings() -> void:
    var config := ConfigFile.new()
    config.set_value("audio", "master", master_volume)
    config.set_value("audio", "bgm", bgm_volume)
    config.set_value("audio", "sfx", sfx_volume)
    var error: Error = config.save(SETTINGS_PATH)
    if error != OK:
        push_warning("Could not save audio settings: %s" % error)
