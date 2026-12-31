#pragma once
#include <array>
#include <cstdint>
#include <memory>
#include "vendor/opl3.h"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
namespace godot {
class OPL3Synth : public RefCounted {
    GDCLASS(OPL3Synth, RefCounted);
private:
    std::unique_ptr<opl3_chip> chip_;
    std::array<uint8_t,18> key_registers_{};
    uint32_t sample_rate_=44100;
    float volume_=1.0f;
    bool initialized_=false;
    void write_reg(uint16_t reg,uint8_t value);
protected:
    static void _bind_methods();
public:
    OPL3Synth();
    ~OPL3Synth();
    void initialize(int sample_rate=44100);
    void reset();
    void write_register(int reg,int value);
    void write_register_buffered(int reg,int value);
    void note_on(int channel,int midi_note,float velocity=1.0f,int program=0);
    void note_off(int channel);
    void all_notes_off();
    PackedVector2Array render_frames(int frame_count);
    void set_volume(float value);
    float get_volume() const;
    int get_sample_rate() const;
    bool is_initialized() const;
};
}
