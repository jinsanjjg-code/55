#include "88lib/hardwareDevice.h"
#include "88lib/boards/sc88pro.h"
#include "88lib/boards/sc8850.h"
#include "88lib/mcu/sc88_submcu.h"
#include "88lib/mt32/mt32.h"
#include "88lib/rom/romloader.h"
#include "common/test_util.hpp"

#include <algorithm>
#include <chrono>
#include <memory>
#include <tuple>
#include "baseLib/filesystem.h"
#include "synthLib/plugin.h"
#include "baseLib/os.h"
#ifdef TEST_JUCE_INPUT
#include "jucePlayerLib/midiInputRouting.h"
#include "jucePlayerLib/midiPlayer.h"
#endif

namespace emu88Lib
{
	// Tests consume the same gate-array register path as the SH2 firmware ISR.
	struct HardwareDeviceTestAccess final
	{
		static void setSc8850Board(HardwareDevice& _device, std::unique_ptr<Sc8850> _board)
		{
			_device.m_model = DeviceModel::Sc8850;
			_device.m_sc8850 = std::move(_board);
		}
		static Sc8850& sc8850(HardwareDevice& _device) { return *_device.m_sc8850; }
		static void readMidiOut(HardwareDevice& _device, std::vector<synthLib::SMidiEvent>& _output)
		{
			_device.readMidiOutFromBoard(_output);
		}
	};

	struct Sc8850TestAccess final
	{
		static uint8_t read(Sc8850& _board, const uint8_t _reg) { return _board.gateArrayRead(_reg); }
		static void write(Sc8850& _board, const uint8_t _reg, const uint8_t _value)
		{
			_board.gateArrayWrite(_reg, _value);
		}
		static void setSerialOutput(Sc8850& _board, const size_t _channel, const std::vector<uint8_t>& _bytes)
		{
			_board.m_midiOut.at(_channel) = _bytes;
		}
		static size_t sciPending(Sc8850& _board, const size_t _channel)
		{
			return _board.m_machine.sci(static_cast<unsigned>(_channel)).rx_pending();
		}
	};
}

int main()
{
	baseLib::disableErrorDialogs();

	using namespace emu88Lib;
	using namespace synthLib;
	// The MV-30 takes the CM-32P's PCM cards but is not a board of the MT-32 dialect: the part editor and the
	// processor would run that dialect's state beside its own
	CHECK(hasPcmCardSlot(DeviceModel::Mv30));
	CHECK(!mt32::isMt32Model(DeviceModel::Mv30) && !mt32::hasPcmBoard(DeviceModel::Mv30));
	CHECK(mt32::hasPcmBoard(DeviceModel::Cm32p) && mt32::hasPcmBoard(DeviceModel::Cm64));
	// SC-88Pro switch-board wiring: common supply, eight cathodes and a separate red cathode.
	{
		struct PanelBoard : Sc88Pro
		{
			PanelBoard() : Sc88Pro(std::vector<uint8_t>(RomSize), {}, false) {}
			using Sc88Pro::extRead8;
			using Sc88Pro::extWrite8;
		};
		auto panelOwner = std::make_unique<PanelBoard>();
		PanelBoard& panel = *panelOwner;
		panel.extWrite8(0xefc101, 0xfc);
		for(unsigned bit = 0; bit < 8; ++bit)
		{
			panel.extWrite8(0xefc100, static_cast<uint8_t>(1u << bit));
			CHECK_EQ(panel.leds(), 1u << bit);
		}
		panel.extWrite8(0xefc101, 0xfe);
		CHECK_EQ(panel.leds(), 0x180u); // Both dies: orange.
		panel.extWrite8(0xefc100, 0);
		CHECK_EQ(panel.leds(), 0x100u); // Red without green.
		panel.extWrite8(0xefc100, 0xff);
		panel.extWrite8(0xefc101, 0xff);
		CHECK_EQ(panel.leds(), 0u); // Common supply disabled.
		CHECK_EQ(panel.extRead8(0xefc100), 0xffu);
		CHECK_EQ(panel.extRead8(0xefc101), 0xffu);
		panel.extWrite8(0xefc101, 0xfc);
		CHECK_EQ(panel.leds(), 0xffu); // Data latch survives blanking.

		// POWER is a mains switch, not a key at matrix position 0. Even a raw panel
		// command must leave that input open, while the adjacent SC-88 MAP key works.
		panel.extWrite8(0xe000fe, 1); // Scan the first column.
		panel.setButtons(1u << static_cast<uint8_t>(Sc88ProButton::Power));
		CHECK_EQ(panel.extRead8(0xe000fe), 0xffu);
		panel.setButtons((1u << static_cast<uint8_t>(Sc88ProButton::Power)) |
		                 (1u << static_cast<uint8_t>(Sc88ProButton::Sc88Map)));
		CHECK_EQ(panel.extRead8(0xe000fe), 0xfdu);
		panel.setButtons(0);
		CHECK_EQ(panel.extRead8(0xe000fe), 0xffu);
	}
	// Retain P6DR behavior independently of the physical POWER switch classification.
	{
		struct DisplayBoard : Sc88Pro
		{
			DisplayBoard() : Sc88Pro(std::vector<uint8_t>(RomSize), {}, false) {}
			using Sc88Pro::portWrite;
		};
		auto displayOwner = std::make_unique<DisplayBoard>();
		DisplayBoard& display = *displayOwner;
		CHECK(display.lcdEnabled());
		display.portWrite(0xfe8b, 0xfe);
		CHECK(!display.lcdEnabled());
		display.portWrite(0xfe8a, 0x01); // P5DR is not the line.
		CHECK(!display.lcdEnabled());
		display.portWrite(0xfe8b, 0x01);
		CHECK(display.lcdEnabled());
	}
	static_assert(getPowerSwitch(DeviceModel::Sc55Mk1) == PowerSwitch::Standby);
	static_assert(getPowerSwitch(DeviceModel::Sc55Mk2) == PowerSwitch::Standby);
	static_assert(getPowerSwitch(DeviceModel::Sc155) == PowerSwitch::Standby);
	static_assert(getPowerSwitch(DeviceModel::Sc155Mk2) == PowerSwitch::Standby);
	static_assert(getPowerSwitch(DeviceModel::Sc88VL) == PowerSwitch::Standby);
	static_assert(getPowerSwitch(DeviceModel::Sc55St) == PowerSwitch::Supply);
	static_assert(getPowerSwitch(DeviceModel::Sc88) == PowerSwitch::Supply);
	static_assert(getPowerSwitch(DeviceModel::Sc88Pro) == PowerSwitch::Supply);
	static_assert(getPowerSwitch(DeviceModel::Sc8820) == PowerSwitch::Supply);
	static_assert(getPowerSwitch(DeviceModel::Sc8850) == PowerSwitch::Supply);
	static_assert(getPowerSwitch(DeviceModel::VeGsPro) == PowerSwitch::Supply);
	// The MT-32 and CM boards switch their supply; the CM-32L family has no switch of its own
	// in the emulation's sense either.
	static_assert(getPowerSwitch(DeviceModel::Mt32Old) == PowerSwitch::Supply);
	static_assert(getPowerSwitch(DeviceModel::Mt32New) == PowerSwitch::Supply);
	static_assert(getPowerSwitch(DeviceModel::Cm32l) == PowerSwitch::Supply);
	static_assert(getPowerSwitch(DeviceModel::Cm64) == PowerSwitch::Supply);
	// The boards that share the LA and CM MIDI dialect, and where their parts start.
	static_assert(isRolandLaFamily(DeviceModel::Mt32Old) && isRolandLaFamily(DeviceModel::Mt32New) &&
	              isRolandLaFamily(DeviceModel::Cm32l) && isRolandLaFamily(DeviceModel::Cm32ln) &&
	              isRolandLaFamily(DeviceModel::Cm32p) && isRolandLaFamily(DeviceModel::Cm64));
	static_assert(!isRolandLaFamily(DeviceModel::Sc55Mk1) && !isRolandLaFamily(DeviceModel::Sc88Pro));
	static_assert(firstMidiChannel(DeviceModel::Mt32Old) == 1 && firstMidiChannel(DeviceModel::Cm32l) == 1 &&
	              firstMidiChannel(DeviceModel::Cm64) == 1 && firstMidiChannel(DeviceModel::Cm32p) == 10 &&
	              firstMidiChannel(DeviceModel::Sc88Pro) == 0);
	static_assert(toLaModel(DeviceModel::Cm64) == LaModel::Cm32l && toLaModel(DeviceModel::Mt32New) == LaModel::Mt32New);
	static_assert(hasPanelKnob(DeviceModel::Mt32Old) && !hasPanelKnob(DeviceModel::Cm32l));

	// The SC-88Pro sub-MCU keeps independent parser/running-status state for IN A, IN B and COMPUTER.
	// Its mailbox channel field carries the original source in bits 4-5 for H8 firmware routing.
	{
		std::vector<Sc88SubMcu::Record> records;
		Sc88SubMcu subMcu([&](Sc88SubMcu::Record&& record) { records.emplace_back(std::move(record)); }, 0, 0);
		subMcu.midiIn(0, 0x90); subMcu.midiIn(0, 60); subMcu.midiIn(0, 100);
		subMcu.midiIn(1, 0x91); subMcu.midiIn(1, 61); subMcu.midiIn(1, 101);
		subMcu.midiIn(0, 62); subMcu.midiIn(0, 102); // IN A's running status survives IN B traffic.
		subMcu.midiIn(2, 0x92); subMcu.midiIn(2, 62); subMcu.midiIn(2, 103);
		subMcu.midiIn(1, 62); subMcu.midiIn(1, 104); // IN B's running status is independent too.
		CHECK_EQ(records.size(), 5u);
		if(records.size() == 5)
		{
			CHECK_EQ(records[0].channel, 0x00u); CHECK_EQ(records[0].param1, 60u);
			CHECK_EQ(records[1].channel, 0x11u); CHECK_EQ(records[1].param1, 61u);
			CHECK_EQ(records[2].channel, 0x00u); CHECK_EQ(records[2].param1, 62u);
			CHECK_EQ(records[2].wireBytes, 2u);
			CHECK_EQ(records[3].channel, 0x22u); CHECK_EQ(records[3].param1, 62u);
			CHECK_EQ(records[4].channel, 0x11u); CHECK_EQ(records[4].param1, 62u);
		}
	}

	// The boot scanner polls 32 gate-array positions. Matrix keys are active-low,
	// while the direct VOLSW / ENCSW inputs are active-high (codes 0x0f / 0x07).
	{
		Sc8850 board(std::vector<uint8_t>(Sc8850::CpuRomSize),
		             std::vector<uint8_t>(Sc8850::ProgramRomSize, 0xff),
		             std::vector<uint8_t>(Sc8850::DataRomSize, 0xff), {}, {}, false);
		CHECK(board.isValid());
		board.setButton(static_cast<uint32_t>(Sc8850Button::Edit), true);
		board.setButton(static_cast<uint32_t>(Sc8850Button::Drum), true);
		board.setButton(static_cast<uint32_t>(Sc8850Button::Variation), true);
		board.setButton(static_cast<uint32_t>(Sc8850Button::ValuePush), true);
		board.setButton(static_cast<uint32_t>(Sc8850Button::PreviewPush), true);
		std::array<uint8_t, 32> scan{};
		for(auto& packet : scan)
			packet = Sc8850TestAccess::read(board, hwLib::Tc160g22af::RegisterKeyData);
		CHECK_EQ(scan[4], 0x84u); // F1 is released: active-low matrix bit.
		CHECK_EQ(scan[7], 0x87u); // ENCSW pressed: active-high direct input.
		CHECK_EQ(scan[8], 0x08u); // EDIT pressed at SS=1, PD=0.
		CHECK_EQ(scan[9], 0x09u); // DRUM pressed at SS=1, PD=1.
		CHECK_EQ(scan[17], 0x11u); // VARIATION pressed at SS=2, PD=1.
		CHECK_EQ(scan[15], 0x8fu); // VOLSW / PREVIEW pressed: active-high direct input.

		board.setButton(static_cast<uint32_t>(Sc8850Button::Edit), false);
		board.setButton(static_cast<uint32_t>(Sc8850Button::ValuePush), false);
		board.setButton(static_cast<uint32_t>(Sc8850Button::PreviewPush), false);
		for(unsigned i = 0; i < 7; ++i)
			(void)Sc8850TestAccess::read(board, hwLib::Tc160g22af::RegisterKeyData);
		CHECK_EQ(Sc8850TestAccess::read(board, hwLib::Tc160g22af::RegisterKeyData), 0x07u); // ENCSW released.
		CHECK_EQ(Sc8850TestAccess::read(board, hwLib::Tc160g22af::RegisterKeyData), 0x88u); // EDIT released.
		for(unsigned i = 9; i < 15; ++i)
			(void)Sc8850TestAccess::read(board, hwLib::Tc160g22af::RegisterKeyData);
		CHECK_EQ(Sc8850TestAccess::read(board, hwLib::Tc160g22af::RegisterKeyData), 0x0fu); // VOLSW released.
	}

	// Every switch-board position from the schematic has a stable firmware scan code.
	// Verify all 19 matrix switches plus the VALUE and PREVIEW direct pins, both edges.
	{
		Sc8850 board(std::vector<uint8_t>(Sc8850::CpuRomSize),
		             std::vector<uint8_t>(Sc8850::ProgramRomSize, 0xff),
		             std::vector<uint8_t>(Sc8850::DataRomSize, 0xff), {}, {}, false);
		CHECK(board.isValid());
		struct ExpectedPanelCode
		{
			Sc8850Button button;
			uint8_t pressed;
			uint8_t released;
		};
		constexpr std::array expected{
			ExpectedPanelCode{Sc8850Button::Edit, 0x08, 0x88},
			ExpectedPanelCode{Sc8850Button::PartLeft, 0x10, 0x90},
			ExpectedPanelCode{Sc8850Button::PartRight, 0x18, 0x98},
			ExpectedPanelCode{Sc8850Button::Drum, 0x09, 0x89},
			ExpectedPanelCode{Sc8850Button::Variation, 0x11, 0x91},
			ExpectedPanelCode{Sc8850Button::Instrument, 0x19, 0x99},
			ExpectedPanelCode{Sc8850Button::Effects, 0x0a, 0x8a},
			ExpectedPanelCode{Sc8850Button::Exit, 0x12, 0x92},
			ExpectedPanelCode{Sc8850Button::Enter, 0x1a, 0x9a},
			ExpectedPanelCode{Sc8850Button::Shift, 0x0b, 0x8b},
			ExpectedPanelCode{Sc8850Button::Solo, 0x13, 0x93},
			ExpectedPanelCode{Sc8850Button::Mute, 0x1b, 0x9b},
			ExpectedPanelCode{Sc8850Button::Dec, 0x1c, 0x9c},
			ExpectedPanelCode{Sc8850Button::Inc, 0x1d, 0x9d},
			ExpectedPanelCode{Sc8850Button::F1, 0x04, 0x84},
			ExpectedPanelCode{Sc8850Button::F2, 0x03, 0x83},
			ExpectedPanelCode{Sc8850Button::F3, 0x02, 0x82},
			ExpectedPanelCode{Sc8850Button::F4, 0x01, 0x81},
			ExpectedPanelCode{Sc8850Button::InstMap, 0x00, 0x80},
			ExpectedPanelCode{Sc8850Button::ValuePush, 0x87, 0x07},
			ExpectedPanelCode{Sc8850Button::PreviewPush, 0x8f, 0x0f}
		};
		CHECK_EQ(expected.size(), static_cast<size_t>(Sc8850Button::Count));
		for(const auto& item : expected)
		{
			board.setButton(static_cast<uint32_t>(item.button), true);
			std::array<uint8_t, 32> scan{};
			for(auto& packet : scan)
				packet = Sc8850TestAccess::read(board, hwLib::Tc160g22af::RegisterKeyData);
			CHECK_EQ(scan[item.pressed & 0x1f], item.pressed);
			board.setButton(static_cast<uint32_t>(item.button), false);
			for(auto& packet : scan)
				packet = Sc8850TestAccess::read(board, hwLib::Tc160g22af::RegisterKeyData);
			CHECK_EQ(scan[item.released & 0x1f], item.released);
		}
	}

	// The six panel LEDs share the gate array's LCD command/data port and are active-low.
	{
		Sc8850 board(std::vector<uint8_t>(Sc8850::CpuRomSize),
		             std::vector<uint8_t>(Sc8850::ProgramRomSize, 0xff),
		             std::vector<uint8_t>(Sc8850::DataRomSize, 0xff), {}, {}, false);
		CHECK(board.isValid());
		using Led = Sc8850::Led;
		const auto data = hwLib::Tc160g22af::RegisterLcdData;
		const auto command = hwLib::Tc160g22af::RegisterLcdCommand;
		CHECK_EQ(board.leds(), 0u); // Uninitialised port does not flash LEDs.
		Sc8850TestAccess::write(board, data, 0xff);
		Sc8850TestAccess::write(board, command, 0xff);
		CHECK_EQ(board.leds(), 0u);
		const std::array<uint8_t, 6> ledRegisters{data, data, data, command, command, command};
		const std::array<uint8_t, 6> ledPortBits{0, 1, 2, 2, 0, 1};
		for(size_t led = 0; led < ledRegisters.size(); ++led)
		{
			Sc8850TestAccess::write(board, data, 0xff);
			Sc8850TestAccess::write(board, command, 0xff);
			Sc8850TestAccess::write(board, ledRegisters[led],
				static_cast<uint8_t>(0xffu & ~(1u << ledPortBits[led])));
			CHECK_EQ(board.leds(), 1u << led); // Each physical output bit maps to one public LED bit.
		}
		Sc8850TestAccess::write(board, data, 0xf8);
		Sc8850TestAccess::write(board, command, 0xf8);
		CHECK_EQ(board.leds(), 0x3fu); // All six outputs active together.
		Sc8850TestAccess::write(board, data, 0xff);
		CHECK_EQ(board.leds(), 0x38u);
		Sc8850TestAccess::write(board, command, 0xff);
		CHECK_EQ(board.leds(), 0u);
		CHECK_EQ(static_cast<unsigned>(Led::Edit), 0u);
		CHECK_EQ(static_cast<unsigned>(Led::Mute), 5u);
	}

	// The switch IRQ mailbox preserves packet order for matrix and direct inputs,
	// including their opposite bit-7 polarity when a second event arrives while busy.
	{
		Sc8850 board(std::vector<uint8_t>(Sc8850::CpuRomSize),
		             std::vector<uint8_t>(Sc8850::ProgramRomSize, 0xff),
		             std::vector<uint8_t>(Sc8850::DataRomSize, 0xff), {}, {}, false);
		CHECK(board.isValid());
		using GateArray = hwLib::Tc160g22af;
		board.gateArray().write(0x10, 1); // Enable source-0 key packets.
		const auto f1 = static_cast<uint32_t>(Sc8850Button::F1);
		board.setButton(f1, true);
		board.setButton(f1, false); // Queued behind the in-flight press packet.
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), GateArray::IrqSourceKey);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterKeyData), 0x04u);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), GateArray::IrqSourceKey);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterKeyData), 0x84u);

		const auto preview = static_cast<uint32_t>(Sc8850Button::PreviewPush);
		board.setButton(preview, true);
		board.setButton(preview, false);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), GateArray::IrqSourceKey);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterKeyData), 0x8fu);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), GateArray::IrqSourceKey);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterKeyData), 0x0fu);
	}

	// VALUE PUSH and encoder detents share a gate-array FIFO. Holding ENCSW while
	// turning and releasing must preserve the exact event order for the firmware's panel ISR.
	{
		Sc8850 board(std::vector<uint8_t>(Sc8850::CpuRomSize),
		             std::vector<uint8_t>(Sc8850::ProgramRomSize, 0xff),
		             std::vector<uint8_t>(Sc8850::DataRomSize, 0xff), {}, {}, false);
		CHECK(board.isValid());
		board.gateArray().write(0x10, 1); // Enable switch/key IRQ source.
		board.gateArray().write(0x11, 1); // Enable encoder IRQ source.
		const auto valuePush = static_cast<uint32_t>(Sc8850Button::ValuePush);
		board.setButton(valuePush, true);
		board.turnEncoder(2);
		board.setButton(valuePush, false); // All four events arrive before the firmware acknowledges the first IRQ.
		board.turnEncoder(-3);

		using GateArray = hwLib::Tc160g22af;
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), GateArray::IrqSourceKey);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterKeyData), 0x87u); // ENCSW pressed.
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), GateArray::IrqSourceEncoder);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterEncoderDelta), 2u);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), GateArray::IrqSourceKey);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterKeyData), 0x07u); // ENCSW released.
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), GateArray::IrqSourceEncoder);
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterEncoderDelta), 0xfdu); // -3 in two's complement.
		CHECK_EQ(Sc8850TestAccess::read(board, GateArray::RegisterIrqSource), 0u); // No event is replayed after the FIFO drains.
	}

	// DIN mode is selected before the SH-2's first reset so firmware samples the MIDI ADC strap.
	{
		Sc8850 board(std::vector<uint8_t>(Sc8850::CpuRomSize),
		             std::vector<uint8_t>(Sc8850::ProgramRomSize, 0xff),
		             std::vector<uint8_t>(Sc8850::DataRomSize, 0xff), {}, {}, false,
		             Sc8850::MidiTransport::Sci);
		CHECK(board.isValid());
		CHECK_EQ(static_cast<unsigned>(board.midiTransport()),
		         static_cast<unsigned>(Sc8850::MidiTransport::Sci));
		board.sciMidiIn(0, 0x90); // DIN IN 1 / logical group A -> SCI0.
		board.sciMidiIn(1, 0x91); // DIN IN 2 / logical group B -> SCI1.
		CHECK_EQ(Sc8850TestAccess::sciPending(board, 0), 1u);
		CHECK_EQ(Sc8850TestAccess::sciPending(board, 1), 1u);

		// The two physical TX channels must be returned independently, not merged.
		Sc8850TestAccess::setSerialOutput(board, 0, {0x90, 60, 100});
		Sc8850TestAccess::setSerialOutput(board, 1, {0x91, 61, 90});
		std::array<std::vector<uint8_t>, 2> outputs;
		board.readPhysicalMidiOut(outputs);
		CHECK_EQ(outputs[0].size(), 3u);
		CHECK_EQ(outputs[1].size(), 3u);
		CHECK_EQ(outputs[0][0], 0x90u);
		CHECK_EQ(outputs[0][1], 60u);
		CHECK_EQ(outputs[1][0], 0x91u);
		CHECK_EQ(outputs[1][1], 61u);

		// Distinct SysEx streams must also stay on their physical DIN outputs.
		const std::vector<uint8_t> out1SysEx{0xf0, 0x7e, 0x7f, 0x09, 0x01, 0xf7};
		const std::vector<uint8_t> out2SysEx{0xf0, 0x41, 0x10, 0x42, 0x12, 0x40, 0x00, 0x7f, 0x00, 0x41, 0xf7};
		Sc8850TestAccess::setSerialOutput(board, 0, out1SysEx);
		Sc8850TestAccess::setSerialOutput(board, 1, out2SysEx);
		board.readPhysicalMidiOut(outputs);
		CHECK_EQ(outputs[0].size(), out1SysEx.size());
		CHECK_EQ(outputs[1].size(), out2SysEx.size());
		for(size_t i = 0; i < out1SysEx.size(); ++i) CHECK_EQ(outputs[0][i], out1SysEx[i]);
		for(size_t i = 0; i < out2SysEx.size(); ++i) CHECK_EQ(outputs[1][i], out2SysEx[i]);

		// A later read contains only bytes newly emitted on that output.
		Sc8850TestAccess::setSerialOutput(board, 1, {0x81, 61, 0});
		board.readPhysicalMidiOut(outputs);
		CHECK_EQ(outputs[0].size(), 0u);
		CHECK_EQ(outputs[1].size(), 3u);
		CHECK_EQ(outputs[1][0], 0x81u);
	}

	// HardwareDevice must keep two MIDI parsers independent all the way from the SCI byte streams
	// to the public SMidiEvent port IDs. Running status and SysEx may both span audio blocks.
	{
		synthLib::DeviceCreateParams params;
		params.customData = 0xffffffff; // Invalid model avoids ROM-loader access; the fixture injects a synthetic board.
		HardwareDevice device(params);
		auto board = std::make_unique<Sc8850>(std::vector<uint8_t>(Sc8850::CpuRomSize),
			std::vector<uint8_t>(Sc8850::ProgramRomSize, 0xff),
			std::vector<uint8_t>(Sc8850::DataRomSize, 0xff), std::vector<uint8_t>{}, std::vector<uint8_t>{}, false,
			Sc8850::MidiTransport::Sci);
		CHECK(board->isValid());
		HardwareDeviceTestAccess::setSc8850Board(device, std::move(board));
		CHECK(device.isValid());

		const std::vector<uint8_t> sci0Block1{0x90, 60, 100, 61};
		const std::vector<uint8_t> sci1Block1{0x91, 62, 80, 63};
		Sc8850TestAccess::setSerialOutput(HardwareDeviceTestAccess::sc8850(device), 0, sci0Block1);
		Sc8850TestAccess::setSerialOutput(HardwareDeviceTestAccess::sc8850(device), 1, sci1Block1);
		std::vector<SMidiEvent> output;
		HardwareDeviceTestAccess::readMidiOut(device, output);
		CHECK_EQ(output.size(), 2u); // First note on each channel; second note has running status and is incomplete.
		if(output.size() == 2)
		{
			CHECK_EQ(output[0].port, 1u); CHECK_EQ(output[0].a, 0x90u);
			CHECK_EQ(output[0].b, 60u); CHECK_EQ(output[0].c, 100u);
			CHECK_EQ(output[1].port, 0u); CHECK_EQ(output[1].a, 0x91u);
			CHECK_EQ(output[1].b, 62u); CHECK_EQ(output[1].c, 80u);
		}

		const std::vector<uint8_t> sci0Block2{101, 0xf0, 0x7e, 0x7f};
		const std::vector<uint8_t> sci1Block2{81, 0xf0, 0x41, 0x10, 0x42};
		Sc8850TestAccess::setSerialOutput(HardwareDeviceTestAccess::sc8850(device), 0, sci0Block2);
		Sc8850TestAccess::setSerialOutput(HardwareDeviceTestAccess::sc8850(device), 1, sci1Block2);
		output.clear();
		HardwareDeviceTestAccess::readMidiOut(device, output);
		CHECK_EQ(output.size(), 2u); // Running-status note completion stays on its own port.
		if(output.size() == 2)
		{
			CHECK_EQ(output[0].port, 1u); CHECK_EQ(output[0].a, 0x90u);
			CHECK_EQ(output[0].b, 61u); CHECK_EQ(output[0].c, 101u);
			CHECK_EQ(output[1].port, 0u); CHECK_EQ(output[1].a, 0x91u);
			CHECK_EQ(output[1].b, 63u); CHECK_EQ(output[1].c, 81u);
		}

		const std::vector<uint8_t> sci0Block3{0x09, 0x01, 0xf7};
		const std::vector<uint8_t> sci1Block3{0x12, 0x40, 0x00, 0x7f, 0x00, 0x41, 0xf7};
		Sc8850TestAccess::setSerialOutput(HardwareDeviceTestAccess::sc8850(device), 0, sci0Block3);
		Sc8850TestAccess::setSerialOutput(HardwareDeviceTestAccess::sc8850(device), 1, sci1Block3);
		output.clear();
		HardwareDeviceTestAccess::readMidiOut(device, output);
		CHECK_EQ(output.size(), 2u); // Each parser completes its own SysEx, begun in the prior block.
		if(output.size() == 2)
		{
			const std::array<uint8_t, 6> expectedOut1{0xf0, 0x7e, 0x7f, 0x09, 0x01, 0xf7};
			const std::array<uint8_t, 11> expectedOut2{0xf0, 0x41, 0x10, 0x42, 0x12, 0x40, 0x00, 0x7f, 0x00, 0x41, 0xf7};
			CHECK_EQ(output[0].port, 1u); CHECK_EQ(output[0].source, MidiEventSource::Device);
			CHECK_EQ(output[0].sysex.size(), expectedOut1.size());
			for(size_t i = 0; i < expectedOut1.size(); ++i) CHECK_EQ(output[0].sysex[i], expectedOut1[i]);
			CHECK_EQ(output[1].port, 0u); CHECK_EQ(output[1].source, MidiEventSource::Device);
			CHECK_EQ(output[1].sysex.size(), expectedOut2.size());
			for(size_t i = 0; i < expectedOut2.size(); ++i) CHECK_EQ(output[1].sysex[i], expectedOut2[i]);
		}
		output.clear();
		HardwareDeviceTestAccess::readMidiOut(device, output);
		CHECK(output.empty()); // No parser replays data after its byte stream has been drained.
	}

	namespace fs = baseLib::filesystem;
	const auto folder = fs::getCurrentDirectory() + "88emu-transport-" +
		std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()) + "/";
	CHECK(fs::createDirectory(folder.substr(0, folder.size() - 1)));
	struct Cleanup
	{
		std::string folder;
		~Cleanup()
		{
			for(const auto* name : {"cm32p_program.bin", "cm32p_wave0.bin", "cm32p_wave1.bin", "cm32p_wave2.bin"})
				fs::remove(folder + name);
			fs::remove(folder);
		}
	} cleanup{folder};
	const auto write = [&](const char* name, const std::vector<uint8_t>& bytes)
	{
		CHECK(fs::writeFile(folder + name, bytes));
	};
	std::vector<uint8_t> program(Cm32pRomSet::ProgramSize, 0xff);
	// Fast UART, poll RX-ready and echo each received byte. No copyrighted ROMs.
	const uint8_t echo[]{0xb1, 0, 0x0e, 0xb1, 0x80, 0x0e,
		0xb0, 0x11, 0x20, 0x36, 0x20, 0xfa, 0xb0, 7, 7, 0x27, 0xf5};
	std::copy(std::begin(echo), std::end(echo), program.begin() + 0x2080);
	write("cm32p_program.bin", program);
	const std::vector<uint8_t> wave(Cm32pRomSet::WaveSize);
	for(const auto* name : {"cm32p_wave0.bin", "cm32p_wave1.bin", "cm32p_wave2.bin"}) write(name, wave);
	synthLib::RomLoader::setSearchPath(folder);
	emu88Lib::RomLoader::rescan();

	// The SC-88Pro exposes the stereo rear AUDIO INPUT path to the host. Its
	// line input is mixed dry after the synth output path; no ROM is needed to
	// verify the host/device channel contract and unity-gain routing.
	{
		DeviceCreateParams inputParams;
		inputParams.customData = static_cast<uint32_t>(DeviceModel::Sc88Pro);
		HardwareDevice inputDevice(inputParams, BootOptions{false, false});
		CHECK_EQ(inputDevice.getChannelCountIn(), 2u);
		std::array<float, 4> inputLeft{0.125f, -0.25f, 0.5f, -0.75f};
		std::array<float, 4> inputRight{-0.5f, 0.25f, -0.125f, 0.75f};
		std::array<float, 4> outputLeft{}, outputRight{};
		TAudioInputs inputs{};
		inputs[0] = inputLeft.data();
		inputs[1] = inputRight.data();
		TAudioOutputs outputs{};
		outputs[0] = outputLeft.data();
		outputs[1] = outputRight.data();
		std::vector<SMidiEvent> midiOutput;
		inputDevice.process(inputs, outputs, inputLeft.size(), {}, midiOutput);
		for(size_t i = 0; i < inputLeft.size(); ++i)
		{
			CHECK_EQ(outputLeft[i], inputLeft[i]);
			CHECK_EQ(outputRight[i], inputRight[i]);
		}
	}

	// The SC-8850 has no corresponding line-input jacks; host input must not
	// be advertised or leak into its stereo synth output.
	{
		DeviceCreateParams noInputParams;
		noInputParams.customData = static_cast<uint32_t>(DeviceModel::Sc8850);
		HardwareDevice noInputDevice(noInputParams, BootOptions{false, false});
		CHECK_EQ(noInputDevice.getChannelCountIn(), 0u);
		std::array<float, 4> inputLeft{0.125f, -0.25f, 0.5f, -0.75f};
		std::array<float, 4> inputRight{-0.5f, 0.25f, -0.125f, 0.75f};
		std::array<float, 4> outputLeft{}, outputRight{};
		TAudioInputs inputs{};
		inputs[0] = inputLeft.data();
		inputs[1] = inputRight.data();
		TAudioOutputs outputs{};
		outputs[0] = outputLeft.data();
		outputs[1] = outputRight.data();
		std::vector<SMidiEvent> midiOutput;
		noInputDevice.process(inputs, outputs, inputLeft.size(), {}, midiOutput);
		for(size_t i = 0; i < outputLeft.size(); ++i)
		{
			CHECK_EQ(outputLeft[i], 0.0f);
			CHECK_EQ(outputRight[i], 0.0f);
		}
	}

	DeviceCreateParams params;
	params.customData = static_cast<uint32_t>(DeviceModel::Cm32p);
	HardwareDevice device(params);
	CHECK(device.isValid());
	std::array<float, 512> left{}, right{};
	TAudioOutputs audio{};
	audio[0] = left.data(); audio[1] = right.data();
	std::vector<SMidiEvent> output;
	const auto process = [&](size_t frames, const std::vector<SMidiEvent>& input)
	{
		device.process({}, audio, frames, input, output);
	};
	SMidiEvent note(MidiEventSource::Host, 0x90, 60, 100, 16);
	SMidiEvent future(MidiEventSource::Host, 0x90, 61, 100, 800);
	process(16, {note, future});
	CHECK(output.empty()); // Event at the boundary belongs to the next block.
	process(128, {});
	CHECK_EQ(output.size(), 1u);
	if(output.size() == 1) CHECK_EQ(output[0].b, 60);

	SMidiEvent jump(MidiEventSource::Internal);
	jump.type = MidiEventType::TransportDiscontinuity;
	jump.transportGeneration = 1;
	SMidiEvent stale(MidiEventSource::Host, 0x90, 62, 100);
	SMidiEvent physical(MidiEventSource::Physical, 0x90, 63, 100);
	SMidiEvent current(MidiEventSource::Host, 0x90, 64, 100);
	current.transportGeneration = 1;
	process(512, {jump, stale, physical, current});
	// The echo uses running status, the parser hands over complete messages. Both
	// the board limiter and transport cleanup silence the channel, and on the CM-32P, whose
	// firmware has no All Sound Off, that is the hold pedal up and All Notes Off.
	std::vector<uint8_t> bytes;
	for(const auto& event : output)
	{
		bytes.push_back(event.a);
		const auto length = MidiBufferParser::lengthFromStatusByte(event.a);
		if(length > 1) bytes.push_back(event.b);
		if(length > 2) bytes.push_back(event.c);
	}
	const std::vector<uint8_t> expected{0xb0, 64, 0, 0xb0, 123, 0, 0xb0, 64, 0, 0xb0, 123, 0, 0x90, 63, 100, 0x90, 64, 100};
	CHECK(bytes == expected);
	process(512, {});
	CHECK(output.empty()); // The previously queued future note is obsolete too.
	CHECK_EQ(device.getExtraLatencySamples(), 0u);
	CHECK(device.displaySnapshot().revision > 0);

	// All Notes Off with the pedal down leaves the sustained notes sounding, so a transport
	// jump still has to clean the channel up - pedal up first, then the notes.
	{
		HardwareDevice board(params, BootOptions{false, false});
		board.process({}, {}, 512, {
			SMidiEvent(MidiEventSource::Host, 0x90, 60, 100),
			SMidiEvent(MidiEventSource::Host, 0xb0, 64, 127, 64),
			SMidiEvent(MidiEventSource::Host, 0xb0, MC_ALLNOTESOFF, 0, 128)}, output);
		board.process({}, {}, 512, {jump}, output);
		bytes.clear();
		for(const auto& event : output)
		{
			bytes.push_back(event.a);
			const auto length = MidiBufferParser::lengthFromStatusByte(event.a);
			if(length > 1) bytes.push_back(event.b);
			if(length > 2) bytes.push_back(event.c);
		}
		// Both the board's UART queue and HardwareDevice retain their cleanup.
		CHECK(bytes == std::vector<uint8_t>({0xb0, 64, 0, 0xb0, 123, 0, 0xb0, 64, 0, 0xb0, 123, 0}));
		board.process({}, {}, 512, {jump}, output);
		CHECK(output.empty());
	}

	// UART reply timestamps must be independent of callback boundaries and use output samples.
	using TimedReply = std::tuple<uint64_t, uint8_t, uint8_t, uint8_t, uint8_t>;
	const auto timedReplies = [&](uint32_t oversampling, const std::vector<size_t>& blocks)
	{
		HardwareDevice board(params, BootOptions{false, false});
		if(oversampling != 1)
		{
			board.setAnalogOutputMode(AnalogOutputMode::Auto);
			CHECK(board.setSamplerate(32000.0f * oversampling));
		}
		std::vector<SMidiEvent> input{
			SMidiEvent(MidiEventSource::Physical, 0x90, 60, 100, 32 * oversampling),
			SMidiEvent(MidiEventSource::Physical, 0x91, 61, 100, 160 * oversampling),
			SMidiEvent(MidiEventSource::Physical, 0x92, 62, 100, 420 * oversampling)};
		std::vector<TimedReply> replies;
		uint64_t position = 0;
		for(const auto count : blocks)
		{
			board.process({}, {}, count, input, output);
			input.clear();
			for(const auto& event : output)
			{
				CHECK(event.offset < count);
				replies.emplace_back(position + event.offset, event.a, event.b, event.c, event.port);
			}
			position += count;
		}
		return replies;
	};
	const auto nativeReplies = timedReplies(1, {1024});
	CHECK_EQ(nativeReplies.size(), 3u);
	CHECK(nativeReplies == timedReplies(1, {0, 1, 31, 0, 129, 351, 512}));
	const auto oversampledReplies = timedReplies(8, {8192});
	CHECK(oversampledReplies == timedReplies(8, {0, 1, 31, 0, 129, 351, 7680}));
	auto scaledReplies = nativeReplies;
	for(auto& reply : scaledReplies) std::get<0>(reply) *= 8;
	CHECK(oversampledReplies == scaledReplies);
	if(nativeReplies.size() == 3)
	{
		CHECK(std::get<0>(nativeReplies[0]) >= 32);
		CHECK(std::get<0>(nativeReplies[1]) >= 160);
		CHECK(std::get<0>(nativeReplies[2]) >= 420);
	}

	// An analogue model that oversamples changes the device rate only once the engine asks for it.
	HardwareDevice analog(params);
	CHECK(analog.isValid());
	analog.setAnalogOutputMode(AnalogOutputMode::Auto);
	CHECK_EQ(analog.getSamplerate(), 32000.0f);
	Plugin engine(&analog, [](Device*) { return nullptr; });
	engine.setHostSamplerate(48000.0f, 0.0f);
	CHECK_EQ(analog.getSamplerate(), 256000.0f);
	CHECK(analog.analogModel() == AnalogModel::Cm32p);
	// Offsets stay in output samples: an event at the boundary still belongs to the next block,
	// which starts with a new DAC frame.
	analog.process({}, audio, 64, {SMidiEvent(MidiEventSource::Host, 0x90, 60, 100, 64)}, output);
	CHECK(output.empty());
	analog.process({}, audio, 512, {}, output);
	CHECK_EQ(output.size(), 1u);
	CHECK(std::all_of(left.begin(), left.end(), [](const float _sample) { return _sample == 0.0f; }));
	analog.setAnalogOutputMode(AnalogOutputMode::Off);
	CHECK_EQ(analog.getSamplerate(), 256000.0f);
	CHECK(engine.setPreferredDeviceSamplerate(0.0f));
	CHECK_EQ(analog.getSamplerate(), 32000.0f);
	CHECK(analog.analogModel() == AnalogModel::None);

#ifdef TEST_JUCE_INPUT
	// The two physical B connectors are mutually exclusive. Only the selected jack's
	// endpoint reaches logical port B; group A remains unaffected by the selector.
	{
		using Jack = jucePlayer::MidiInputBJack;
		// Rear selected: Front-B is blocked, Rear-B and its A traffic remain active.
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x03, Jack::Front, Jack::Rear, true), 0x01u);
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x03, Jack::Rear, Jack::Rear, true), 0x03u);
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x02, Jack::Front, Jack::Rear, true), 0x00u);
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x05, Jack::Front, Jack::Rear, true), 0x05u);
		// Front selected: the gate reverses; this is a real selector change, not an alias.
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x03, Jack::Rear, Jack::Front, true), 0x01u);
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x03, Jack::Front, Jack::Front, true), 0x03u);
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x02, Jack::Rear, Jack::Front, true), 0x00u);
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x05, Jack::Rear, Jack::Front, true), 0x05u);
		// The filter is only active for the SC-88Pro; other models retain their normal routing.
		CHECK_EQ(jucePlayer::filterSc88ProBJackGroups(0x03, Jack::Front, Jack::Rear, false), 0x03u);
	}

	// Live input is queued before the file player's discontinuity in the same block.
	const auto notesAfterStop = [&](MidiEventSource source)
	{
		HardwareDevice board(params, BootOptions{false, false});
		Plugin plugin(&board, [](Device*) { return nullptr; });
		plugin.setMidiClockEnabled(false);
		plugin.setResamplerMode(Resampler::Mode::Legacy);
		plugin.setHostSamplerate(32000.0f, 0);
		plugin.setBlockSize(512);
		plugin.setLatencyBlocks(0);
		juce::MidiBuffer live;
		live.addEvent(juce::MidiMessage::noteOn(1, 70, uint8_t{100}), 128);
		jucePlayer::forEachMidiEvent(live, 0, source,
			[&](SMidiEvent event) { plugin.addMidiEvent(event); });
		jucePlayer::MidiPlayer player;
		player.setPortCount(1);
		player.stop();
		std::vector<SMidiEvent> transport;
		player.processBlock(transport, 512, 32000);
		for(const auto& event : transport) plugin.addMidiEvent(event);
		unsigned notes = 0;
		for(unsigned block = 0; block < 8; ++block)
		{
			plugin.process({}, audio, 512, 120, 0, false, false);
			std::vector<SMidiEvent> reply;
			plugin.getMidiOut(reply);
			for(const auto& event : reply)
				if(event.a == 0x90 && event.b == 70) ++notes;
		}
		return notes;
	};
	CHECK_EQ(notesAfterStop(MidiEventSource::Physical), 1u);
	CHECK_EQ(notesAfterStop(MidiEventSource::Host), 0u);
#endif
	return test::finish("hardware device transport");
}
