#pragma once

#include "juce_audio_devices/juce_audio_devices.h"
#include "juce_data_structures/juce_data_structures.h"

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <functional>
#include <map>
#include <mutex>
#include "synthLib/midiTypes.h"

namespace jucePlayer
{
    enum class MidiInputBJack : uint8_t { Rear = 0, Front = 1 };

    // Host-side approximation of the SC-88Pro's physical IN B mux. Service notes place
    // the mutually exclusive Front/Rear paths before the sub-CPU MIDI receiver; suppress
    // the inactive host input before delivering the emulator's single logical B source.
    constexpr uint8_t filterSc88ProBJackGroups(const uint8_t _groups,
                                               const MidiInputBJack _deviceJack,
                                               const MidiInputBJack _selectedJack,
                                               const bool _enabled)
    {
        return _enabled && (_groups & 0x02) && _deviceJack != _selectedJack
            ? static_cast<uint8_t>(_groups & ~0x02) : _groups;
    }

    // Routes each MIDI input to selected destination groups; zero groups closes the input.
    class MidiInputRouting final : private juce::MidiInputCallback
    {
    public:
        static constexpr uint8_t GroupA = 1;
        // Called from the MIDI thread; bit n of the groups is part group n.
        using Deliver = std::function<void(const juce::MidiMessage&, uint8_t)>;

        MidiInputRouting(juce::AudioDeviceManager& _manager, juce::PropertiesFile& _config, Deliver _deliver,
                         uint8_t _groupCount);
        ~MidiInputRouting() override;

        // The groups an input plays; zero while it is closed.
        uint8_t groups(const juce::String& _identifier) const;
        // Opens or closes the input to match, and remembers the choice.
        void setGroups(const juce::MidiDeviceInfo& _input, uint8_t _groups);
        MidiInputBJack bJack(const juce::String& _identifier) const;
        void setBJack(const juce::MidiDeviceInfo& _input, MidiInputBJack _jack);
        void setBInputSelect(MidiInputBJack _selected) { m_bInputSelect.store(_selected, std::memory_order_release); }
        void setSc88ProBJackRoutingEnabled(bool _enabled) { m_sc88ProBJackRoutingEnabled.store(_enabled, std::memory_order_release); }

    private:
        struct Route
        {
            juce::String name;
            uint8_t groups = 0;
            MidiInputBJack bJack = MidiInputBJack::Rear;
        };

        void handleIncomingMidiMessage(juce::MidiInput* _source, const juce::MidiMessage& _message) override;
        void persist();

        uint8_t m_allGroups;
        juce::AudioDeviceManager& m_manager;
        juce::PropertiesFile& m_config;
        Deliver m_deliver;
        mutable std::mutex m_mutex;
        std::map<juce::String, Route> m_routes; // by device identifier
        std::atomic<MidiInputBJack> m_bInputSelect{MidiInputBJack::Rear};
        std::atomic<bool> m_sc88ProBJackRoutingEnabled{false};
    };

    // Preserve source identity when converting timestamped JUCE input to engine events.
    template <typename Deliver> void forEachMidiEvent(const juce::MidiBuffer& _midi, uint8_t _port,
                                                      synthLib::MidiEventSource _source, Deliver&& deliver)
    {
        for (const auto metadata : _midi)
        {
            const auto message = metadata.getMessage();
            synthLib::SMidiEvent event(_source);
            event.offset = static_cast<uint32_t>(std::max(0, metadata.samplePosition));
            event.port = _port;
            if (message.isSysEx())
            {
                event.sysex.push_back(0xf0);
                const auto* data = message.getSysExData();
                for (int i = 0; i < message.getSysExDataSize(); ++i)
                    event.sysex.push_back(data[i]);
                event.sysex.push_back(0xf7);
            }
            else
            {
                const int size = message.getRawDataSize();
                if (size == 0 || size > 3)
                    continue;
                synthLib::setShortMessage(event, message.getRawData(), static_cast<size_t>(size));
            }
            deliver(std::move(event));
        }
    }

} // namespace jucePlayer
