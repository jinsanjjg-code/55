extends SceneTree

func _initialize() -> void:
    call_deferred("_run_smoke_test")

func _run_smoke_test() -> void:
    # Load at runtime so ordinary editor import does not initialize native code.
    var extension: Resource = load("res://addons/opl3/opl3.gdextension")
    if extension == null:
        push_error("OPL3 SMOKE TEST FAILED: GDExtension resource could not be loaded.")
        quit(1)
        return
    await process_frame
    if not ClassDB.class_exists(&"OPL3Synth"):
        push_error("OPL3 SMOKE TEST FAILED: extension class is unavailable.")
        quit(1)
        return
    var max_peak: float = 0.0
    for chip_index in range(3):
        var chip: Object = ClassDB.instantiate(&"OPL3Synth")
        chip.call("initialize",44100)
        chip.call("note_on",0,60+chip_index*5,0.85,chip_index)
        var samples: PackedVector2Array = chip.call("render_frames",4096)
        var peak: float = 0.0
        for frame in samples:
            peak=maxf(peak,maxf(absf(frame.x),absf(frame.y)))
        if not chip.call("is_initialized") or peak<=0.0005:
            push_error("OPL3 SMOKE TEST FAILED: chip %d generated no PCM (peak=%f)." % [chip_index,peak])
            quit(1)
            return
        max_peak=maxf(max_peak,peak)
    print("OPL3 SMOKE TEST PASSED: three independent Nuked-OPL3 YMF262 instances generated stereo PCM (peak=%f)." % max_peak)
    quit(0)
