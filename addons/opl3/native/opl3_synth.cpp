#include "opl3_synth.h"
#include <gdextension_interface.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <memory>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/vector2.hpp>
namespace godot {
namespace {
constexpr int kOperatorOffsets[9]={0,1,2,8,9,10,16,17,18};
struct Instrument {
    uint8_t mod_characteristic,carrier_characteristic,mod_level,carrier_level;
    uint8_t mod_attack_decay,carrier_attack_decay,mod_sustain_release,carrier_sustain_release;
    uint8_t mod_waveform,carrier_waveform,feedback,connection;
};
constexpr Instrument kInstruments[]={
    {0x21,0x01,0x18,0x00,0xF3,0xF4,0x25,0x27,0,0,3,0}, // Electric piano
    {0x31,0x01,0x0A,0x00,0xF2,0xF1,0x18,0x25,0,0,4,0}, // Bell
    {0x21,0x11,0x20,0x00,0xF4,0xF3,0x35,0x34,0,0,2,0}, // Bass
    {0x21,0x01,0x2A,0x00,0xF8,0xF6,0x42,0x48,0,0,5,0}, // Percussion
    {0x21,0x01,0x1E,0x00,0xB4,0xC3,0x23,0x25,0,0,4,0}  // Pad
};
constexpr int kInstrumentCount=static_cast<int>(sizeof(kInstruments)/sizeof(kInstruments[0]));
}
OPL3Synth::OPL3Synth():chip_(std::make_unique<opl3_chip>()) {
    std::fprintf(stderr, "OPL3EXT: OPL3Synth constructor\\n");
    std::fflush(stderr);
}
OPL3Synth::~OPL3Synth() {
    std::fprintf(stderr, "OPL3EXT: OPL3Synth destructor\\n");
    std::fflush(stderr);
}
void OPL3Synth::_bind_methods(){
    ClassDB::bind_method(D_METHOD("initialize","sample_rate"),&OPL3Synth::initialize,DEFVAL(44100));
    ClassDB::bind_method(D_METHOD("reset"),&OPL3Synth::reset);
    ClassDB::bind_method(D_METHOD("write_register","reg","value"),&OPL3Synth::write_register);
    ClassDB::bind_method(D_METHOD("write_register_buffered","reg","value"),&OPL3Synth::write_register_buffered);
    ClassDB::bind_method(D_METHOD("note_on","channel","midi_note","velocity","program"),&OPL3Synth::note_on,DEFVAL(1.0f),DEFVAL(0));
    ClassDB::bind_method(D_METHOD("note_off","channel"),&OPL3Synth::note_off);
    ClassDB::bind_method(D_METHOD("all_notes_off"),&OPL3Synth::all_notes_off);
    ClassDB::bind_method(D_METHOD("render_frames","frame_count"),&OPL3Synth::render_frames);
    ClassDB::bind_method(D_METHOD("set_volume","value"),&OPL3Synth::set_volume);
    ClassDB::bind_method(D_METHOD("get_volume"),&OPL3Synth::get_volume);
    ClassDB::bind_method(D_METHOD("get_sample_rate"),&OPL3Synth::get_sample_rate);
    ClassDB::bind_method(D_METHOD("is_initialized"),&OPL3Synth::is_initialized);
}
void OPL3Synth::initialize(int sample_rate){
    sample_rate_=static_cast<uint32_t>(std::clamp(sample_rate,8000,192000));
    if(!chip_)chip_=std::make_unique<opl3_chip>();
    OPL3_Reset(chip_.get(),sample_rate_);
    key_registers_.fill(0);
    OPL3_WriteReg(chip_.get(),0x105,0x01); // Full OPL3 mode.
    OPL3_WriteReg(chip_.get(),0x104,0x00);
    OPL3_WriteReg(chip_.get(),0x001,0x20); // Waveform select enable.
    OPL3_WriteReg(chip_.get(),0x0BD,0x00);
    initialized_=true;
}
void OPL3Synth::reset(){initialize(static_cast<int>(sample_rate_));}
void OPL3Synth::write_reg(uint16_t reg,uint8_t value){if(initialized_&&chip_)OPL3_WriteReg(chip_.get(),reg,value);}
void OPL3Synth::write_register(int reg,int value){if(reg>=0&&reg<=0x1FF)write_reg(static_cast<uint16_t>(reg),static_cast<uint8_t>(value&0xFF));}
void OPL3Synth::write_register_buffered(int reg,int value){if(initialized_&&chip_&&reg>=0&&reg<=0x1FF)OPL3_WriteRegBuffered(chip_.get(),static_cast<uint16_t>(reg),static_cast<uint8_t>(value&0xFF));}
void OPL3Synth::note_on(int channel,int midi_note,float velocity,int program){
    if(!initialized_||!chip_)return;
    channel=std::clamp(channel,0,17);midi_note=std::clamp(midi_note,0,127);
    program=std::clamp(program,0,kInstrumentCount-1);velocity=std::clamp(velocity,0.0f,1.0f);
    const int bank=channel>=9?0x100:0,local=channel%9,mod=kOperatorOffsets[local],car=mod+3;
    const Instrument &p=kInstruments[program];
    write_reg(static_cast<uint16_t>(0xB0+bank+local),key_registers_[channel]);
    const int attenuation=static_cast<int>(std::lround((1.0f-velocity)*42.0f));
    write_reg(static_cast<uint16_t>(0x20+bank+mod),p.mod_characteristic);
    write_reg(static_cast<uint16_t>(0x20+bank+car),p.carrier_characteristic);
    write_reg(static_cast<uint16_t>(0x40+bank+mod),static_cast<uint8_t>(std::clamp(static_cast<int>(p.mod_level)+attenuation/2,0,63)));
    write_reg(static_cast<uint16_t>(0x40+bank+car),static_cast<uint8_t>(std::clamp(static_cast<int>(p.carrier_level)+attenuation,0,63)));
    write_reg(static_cast<uint16_t>(0x60+bank+mod),p.mod_attack_decay);
    write_reg(static_cast<uint16_t>(0x60+bank+car),p.carrier_attack_decay);
    write_reg(static_cast<uint16_t>(0x80+bank+mod),p.mod_sustain_release);
    write_reg(static_cast<uint16_t>(0x80+bank+car),p.carrier_sustain_release);
    write_reg(static_cast<uint16_t>(0xE0+bank+mod),p.mod_waveform);
    write_reg(static_cast<uint16_t>(0xE0+bank+car),p.carrier_waveform);
    write_reg(static_cast<uint16_t>(0xC0+bank+local),static_cast<uint8_t>(0x30|(p.feedback<<1)|p.connection));
    const double hz=440.0*std::pow(2.0,(static_cast<double>(midi_note)-69.0)/12.0);
    int block=7,fnum=1023;
    for(int b=0;b<=7;++b){const double n=hz*std::pow(2.0,20.0-b)/49716.0;if(n<=1023.0){block=b;fnum=std::clamp(static_cast<int>(std::lround(n)),1,1023);break;}}
    const uint8_t hi=static_cast<uint8_t>(((fnum>>8)&3)|((block&7)<<2));
    key_registers_[channel]=hi;
    write_reg(static_cast<uint16_t>(0xA0+bank+local),static_cast<uint8_t>(fnum&0xFF));
    write_reg(static_cast<uint16_t>(0xB0+bank+local),static_cast<uint8_t>(hi|0x20));
}
void OPL3Synth::note_off(int channel){if(!initialized_||!chip_||channel<0||channel>17)return;const int bank=channel>=9?0x100:0,local=channel%9;write_reg(static_cast<uint16_t>(0xB0+bank+local),key_registers_[channel]);}
void OPL3Synth::all_notes_off(){for(int c=0;c<18;++c)note_off(c);}
PackedVector2Array OPL3Synth::render_frames(int frame_count){
    PackedVector2Array out;if(!initialized_||!chip_||frame_count<=0)return out;
    frame_count=std::clamp(frame_count,0,16384);out.resize(frame_count);
    for(int i=0;i<frame_count;++i){int16_t s[2]={0,0};OPL3_GenerateResampled(chip_.get(),s);
        out.set(i,Vector2(std::clamp((static_cast<float>(s[0])/32768.0f)*volume_,-1.0f,1.0f),std::clamp((static_cast<float>(s[1])/32768.0f)*volume_,-1.0f,1.0f)));}
    return out;
}
void OPL3Synth::set_volume(float v){volume_=std::clamp(v,0.0f,2.0f);}
float OPL3Synth::get_volume()const{return volume_;}
int OPL3Synth::get_sample_rate()const{return static_cast<int>(sample_rate_);}
bool OPL3Synth::is_initialized()const{return initialized_;}
}

using namespace godot;

void initialize_opl3_module(ModuleInitializationLevel level) {
    std::fprintf(stderr, "OPL3EXT: module initialize level=%d\\n", static_cast<int>(level));
    std::fflush(stderr);
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        godot::ClassDB::register_class<godot::OPL3Synth>();
        std::fprintf(stderr, "OPL3EXT: OPL3Synth class registered\\n");
        std::fflush(stderr);
    }
}
void uninitialize_opl3_module(ModuleInitializationLevel level) {
    std::fprintf(stderr, "OPL3EXT: module uninitialize level=%d\\n", static_cast<int>(level));
    std::fflush(stderr);
}
extern "C" {
GDExtensionBool GDE_EXPORT opl3_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,GDExtensionClassLibraryPtr library,GDExtensionInitialization *initialization){
    std::fprintf(stderr, "OPL3EXT: library init entered\\n");
    std::fflush(stderr);
    godot::GDExtensionBinding::InitObject obj(get_proc_address,library,initialization);
    obj.register_initializer(initialize_opl3_module);obj.register_terminator(uninitialize_opl3_module);
    obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    const GDExtensionBool result = obj.init();
    std::fprintf(stderr, "OPL3EXT: library init returned %d\\n", static_cast<int>(result));
    std::fflush(stderr);
    return result;
}
}
