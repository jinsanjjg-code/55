#include "88emuplayer/Emu88Processor.h"
#include "88emuplayer/app/Emu88LaunchOptions.h"

#include "88emuplayer/ui/Emu88Editor.h"
#include "jucePlayerLib/portMidiBridge.h"

#include "88lib/boards/proe.h"
#include "88lib/gs/gs.h"
#include "88lib/rom/romloader.h"

#include "baseLib/filesystem.h"
#include "baseLib/md5.h"

#include <chrono>


namespace emu88Player
{
	namespace
	{
		constexpr auto g_deviceModelKey = "deviceModel";
		constexpr auto g_sc8850DinMidiKey = "sc8850DinMidi";
		constexpr auto g_sc88ProMidiInBFrontKey = "sc88ProMidiInBFront";
		constexpr auto g_sc8850DinMidiOut1Key = "sc8850DinMidiOut1";
		constexpr auto g_sc8850DinMidiOut2Key = "sc8850DinMidiOut2";
		const char* sc8850DinMidiOutputKey(const uint8_t _port)
		{
			return _port == 0 ? g_sc8850DinMidiOut1Key : g_sc8850DinMidiOut2Key;
		}
		constexpr auto g_outputGainKey = "outputGain";
		constexpr auto g_factoryResetOnLoadKey = "factoryResetOnLoad";
		constexpr auto g_fastBootKey = "fastBoot";
		constexpr auto g_pcmCardPathKey = "pcmCardPath";
		constexpr auto g_styleCardPathKey = "styleCardPath";
		constexpr auto g_styleCardIndexKey = "styleCardIndex";

		const char* cardPathKey(const Processor::CardSlot _slot)
		{
			return _slot == Processor::CardSlot::Style ? g_styleCardPathKey : g_pcmCardPathKey;
		}

		std::vector<uint8_t> loadCard(const Processor::CardSlot _slot, const juce::File& _file)
		{
			return _slot == Processor::CardSlot::Style ? loadStyleCard(_file) : loadPcmCard(_file);
		}

		std::shared_ptr<const emu88Lib::gs::ToneCatalog> loadToneCatalog(const emu88Lib::DeviceModel _model,
			std::string& _error)
		{
			_error.clear();
			if(!emu88Lib::gs::isPartEditorModel(_model))
				return {};
			return emu88Lib::gs::loadToneCatalog(_model, _error);
		}

		// The preset timbres that the copy of the MT-32 dialect's boards knows from the start
		emu88Lib::mt32::StateTracker::Presets presetTimbres(
			const std::shared_ptr<const emu88Lib::mt32::PresetCatalog>& _presets)
		{
			return _presets ? _presets->allTimbres() : emu88Lib::mt32::StateTracker::Presets{};
		}
	}

	Processor::Processor()
		: juce::AudioProcessor(BusesProperties()
			.withInput("Audio Input", juce::AudioChannelSet::stereo(), true)
			.withOutput("Output", juce::AudioChannelSet::stereo(), true)),
		  m_dataFolder(defaultDataFolder()),
		  m_romFolder(standaloneLaunch && standaloneLaunch->has("rom-dir")
			? launchFile(standaloneLaunch->get("rom-dir")).getFullPathName().toStdString()
			: defaultDataFolder() + "roms/"),
		  m_ownedConfig(standaloneConfig ? nullptr : createConfig(m_dataFolder)),
		  m_config(standaloneConfig ? standaloneConfig : m_ownedConfig.get())
	{
		if(!standaloneLaunch || !standaloneLaunch->has("rom-dir"))
			(void)juce::File(m_romFolder).createDirectory();
		configureRomSearchPaths(standaloneLaunch ? *standaloneLaunch : LaunchOptions{});
		// Live MIDI can arrive before the audio device starts; prepareToPlay() sets the real rate.
		for(auto& collector : m_liveMidi)
			collector.reset(44100.0);

		const auto configuredModel = m_config->getIntValue(g_deviceModelKey,
			static_cast<int>(emu88Lib::DeviceModel::Sc88Pro));
		if(configuredModel >= 0 && emu88Lib::isDeviceModelValue(static_cast<uint32_t>(configuredModel)))
			m_deviceModel = static_cast<emu88Lib::DeviceModel>(configuredModel);
		m_sc8850DinMidi.store(m_config->getBoolValue(g_sc8850DinMidiKey, false), std::memory_order_release);
		m_sc88ProMidiInBFront.store(m_config->getBoolValue(g_sc88ProMidiInBFrontKey, false),
			std::memory_order_release);

		// A board is only selectable once every ROM the registry lists for it is
		// present. If the configured one is not, start on the first that is
		// rather than booting into a dead device - the configured choice is left
		// in the config so it comes back once its ROMs turn up.
		if(!(standaloneLaunch && standaloneLaunch->has("device")) && !isModelAvailable(m_deviceModel))
		{
			if(const auto fallback = firstAvailableModel())
				m_deviceModel = *fallback;
		}

		m_standaloneMidiOutputEndpoints = standaloneLaunch != nullptr;
		m_separateSc8850DinMidiOutputs.store(
			m_standaloneMidiOutputEndpoints && m_deviceModel == emu88Lib::DeviceModel::Sc8850 &&
			m_sc8850DinMidi.load(std::memory_order_acquire), std::memory_order_release);

		using ResetMode = jucePlayer::MidiPlayer::ResetMode;
		const auto savedReset = m_config->getIntValue("songResetMode", static_cast<int>(ResetMode::Gs));
		m_midiPlayer.setResetMode(synthLib::midi::isResetModeValue(savedReset) ? static_cast<ResetMode>(savedReset)
		                                                                        : ResetMode::Gs);
		m_midiPlayer.setSongGapMs(static_cast<uint32_t>(std::max(0, m_config->getIntValue("songGapMs", 1000))));
		m_midiPlayer.setPortCount(midiPortCount());
		m_midiPlayer.setResetTarget(emu88Lib::resetTarget(m_deviceModel));

		const auto analogMode = m_config->getIntValue("analogOutputMode",
			static_cast<int>(emu88Lib::AnalogOutputMode::Off));
		if(analogMode >= 0 && emu88Lib::isAnalogOutputModeValue(static_cast<uint32_t>(analogMode)))
			m_analogOutputMode = static_cast<emu88Lib::AnalogOutputMode>(analogMode);

		// The cards chosen in the settings, or this session's --pcm-card, which the launcher
		// has already checked. One that has gone missing since it was chosen leaves its slot
		// empty rather than keeping the player from starting.
		for(const auto slot : {CardSlot::Pcm, CardSlot::Style})
		{
			auto& card = slot == CardSlot::Style ? m_styleCardImage : m_pcmCard;
			if(const auto path = juce::String::fromUTF8(cardPath(slot).c_str());
			   path.isNotEmpty() && juce::File::isAbsolutePath(path))
			{
				try
				{
					card = loadCard(slot, juce::File(path));
				}
				catch(const std::exception&)
				{
					card.clear();
				}
			}
		}
		m_styleCard = emu88Lib::ProE::cardInImage(m_styleCardImage, styleCardIndex());
		auto params = createDeviceParams(m_deviceModel);
		m_device = std::make_unique<emu88Lib::HardwareDevice>(params, bootOptions(), m_pcmCard, m_styleCard);
		// Before the engine sees the device, so the first host rate it negotiates already
		// includes the model's oversampling.
		m_device->setAnalogOutputMode(m_analogOutputMode);
		m_engine = std::make_unique<synthLib::Plugin>(m_device.get(), [](synthLib::Device*) { return nullptr; });
		m_toneCatalog = loadToneCatalog(m_deviceModel, m_toneCatalogError);
		m_partState.setModel(m_deviceModel, m_toneCatalog);
		m_laDialect = emu88Lib::mt32::isMt32Model(m_deviceModel);
		m_listenerActivity = m_laDialect || m_deviceModel == emu88Lib::DeviceModel::Mv30;
		m_laPresets = emu88Lib::mt32::loadPresetCatalog(m_deviceModel, m_pcmCard, m_laPresetsError);
		if(m_laDialect)
			m_laState.setModel(m_deviceModel, presetTimbres(m_laPresets));
		// The boards are sound modules, not sequencers: the host clock the
		// engine would otherwise generate is just traffic on their MIDI in.
		m_engine->setMidiClockEnabled(false);
		m_engine->setLatencyBlocks(0);

		const auto configuredMode = m_config->getIntValue("resamplerMode",
			static_cast<int>(synthLib::Resampler::Mode::MameHq));
		const auto mode = configuredMode >= 0 && configuredMode < static_cast<int>(synthLib::Resampler::Mode::Count)
			? static_cast<synthLib::Resampler::Mode>(configuredMode)
			: synthLib::Resampler::Mode::MameHq;
		m_resamplerMode.store(static_cast<int>(mode), std::memory_order_relaxed);
		m_engine->setResamplerMode(mode);

		m_limiterEnabled.store(m_config->getBoolValue("outputLimiter", false));
		const auto gain = static_cast<float>(m_config->getDoubleValue(g_outputGainKey, kUnityOutputGain));
		m_outputGain.store(std::clamp(gain, kMinimumOutputGain, kMaximumOutputGain),
		                   std::memory_order_relaxed);

		// Start the bridge only on backends that provide virtual endpoints.
		const auto portMidiEnabled = jucePlayer::PortMidiBridge::virtualPortsSupported() &&
			m_config->getBoolValue("portMidiEnabled", true);
		m_portMidiEnabled.store(portMidiEnabled, std::memory_order_release);
		if(jucePlayer::PortMidiBridge::virtualPortsSupported())
		{
			m_portMidiBridge = std::make_unique<jucePlayer::PortMidiBridge>([this](synthLib::SMidiEvent _event)
			{
				const juce::ScopedLock lock(getCallbackLock());
				// A data request run has the board to itself; what arrives meanwhile is dropped, as the live inputs'
				if(m_engine && _event.port < midiPortCount() && !m_dataRequestsRunning.load(std::memory_order_acquire))
					deliverMidi(_event);
			}, m_config->getValue("virtualPortName", "88emu").toStdString(), 4);
			m_portMidiBridge->setEnabled(portMidiEnabled);
		}

		// Restore the two standalone DIN endpoints independently. Missing devices remain unbound,
		// while their identifiers stay in the config so the user can reconnect them later.
		if(m_standaloneMidiOutputEndpoints)
		{
			for(uint8_t port = 0; port < 2; ++port)
			{
				const auto identifier = m_config->getValue(sc8850DinMidiOutputKey(port));
				if(identifier.isEmpty())
					continue;
				auto output = juce::MidiOutput::openDevice(identifier);
				if(output)
				{
					output->startBackgroundThread();
					m_sc8850DinMidiOutputs[port] = std::move(output);
				}
				else
					juce::Logger::writeToLog("Saved SC-8850 DIN MIDI output is not currently available: " + identifier);
			}
			m_sc8850DinMidiOutputThread = std::thread(&Processor::runSc8850DinMidiOutputThread, this);
		}
	}

	Processor::~Processor()
	{
		m_dataRequestsAbort.store(true, std::memory_order_release);
		if(m_dataRequestThread.joinable())
			m_dataRequestThread.join();
		m_sc8850DinMidiOutputStop.store(true, std::memory_order_release);
		if(m_sc8850DinMidiOutputThread.joinable())
			m_sc8850DinMidiOutputThread.join();
		{
			const std::lock_guard<std::mutex> lock(m_sc8850DinMidiOutputsMutex);
			for(auto& output : m_sc8850DinMidiOutputs)
			{
				if(output)
					output->stopBackgroundThread();
				output.reset();
			}
		}
		// A take that was never saved is scratch data, so it goes with the app.
		stopRecording().deleteFile();
		m_portMidiBridge.reset();
	}

	std::unique_ptr<juce::PropertiesFile> Processor::createConfig(const std::string& _dataFolder)
	{
		juce::PropertiesFile::Options options;
		options.applicationName = "DSP56300Emulator_SC88Hardware";
		options.filenameSuffix = ".settings";
		options.folderName = "DSP56300Emulator_SC88Hardware";
		options.osxLibrarySubFolder = "Application Support/DSP56300Emulator_SC88Hardware";

		const auto configFolder = juce::File(_dataFolder).getChildFile("config");
		(void)configFolder.createDirectory();
		auto config = std::make_unique<juce::PropertiesFile>(
			configFolder.getChildFile("88emuPlayer.xml"), options);

		// Older builds let JUCE's standalone wrapper keep audio/MIDI and window
		// state in its platform-default file. Import those values once when the
		// consolidated Documents configuration does not already contain them.
		juce::PropertiesFile::Options legacyOptions;
		legacyOptions.applicationName = "88emuPlayer";
		legacyOptions.filenameSuffix = ".settings";
		legacyOptions.osxLibrarySubFolder = "Application Support";
#if JUCE_LINUX || JUCE_BSD
		legacyOptions.folderName = "~/.config";
#endif
		juce::PropertiesFile legacy(legacyOptions);
		bool imported = false;
		for(const auto* key : {"audioSetup", "shouldMuteInput", "windowX", "windowY", "lastStateFile"})
		{
			if(config->containsKey(key) || !legacy.containsKey(key))
				continue;
			config->setValue(key, legacy.getValue(key));
			imported = true;
		}
		if(imported)
			config->saveIfNeeded();

		return config;
	}

	bool Processor::isModelAvailable(const emu88Lib::DeviceModel _model)
	{
		return emu88Lib::RomLoader::isDeviceAvailable(_model);
	}

	std::optional<emu88Lib::DeviceModel> Processor::firstAvailableModel()
	{
		for(const auto model : emu88Lib::g_deviceMenuOrder)
		{
			if(isModelAvailable(model))
				return model;
		}
		return {};
	}

	synthLib::DeviceCreateParams Processor::createDeviceParams(const emu88Lib::DeviceModel _model) const
	{
		synthLib::DeviceCreateParams params;
		params.homePath = m_dataFolder;
		params.customData = static_cast<uint32_t>(_model);
		params.romName = emu88Lib::getDeviceProfile(_model).displayName;

		return params;
	}

	emu88Lib::BootOptions Processor::bootOptions() const
	{
		emu88Lib::BootOptions boot;
		boot.factoryReset = m_config->getBoolValue(g_factoryResetOnLoadKey, boot.factoryReset);
		boot.fastBoot = m_config->getBoolValue(g_fastBootKey, boot.fastBoot);
		boot.sc8850DinMidi = m_sc8850DinMidi.load(std::memory_order_acquire);
		return boot;
	}

	void Processor::setBootOptions(const emu88Lib::BootOptions& _boot)
	{
		m_config->setValue(g_factoryResetOnLoadKey, _boot.factoryReset);
		m_config->setValue(g_fastBootKey, _boot.fastBoot);
		m_config->saveIfNeeded();
	}

	bool Processor::hasCardSlot(const CardSlot _slot, const emu88Lib::DeviceModel _model)
	{
		return _slot == CardSlot::Style ? emu88Lib::hasStyleCardSlot(_model) : emu88Lib::hasPcmCardSlot(_model);
	}

	std::string Processor::cardPath(const CardSlot _slot) const
	{
		return m_config->getValue(cardPathKey(_slot)).toStdString();
	}

	bool Processor::setCardPath(const CardSlot _slot, const std::string& _path, std::string& _error)
	{
		std::vector<uint8_t> card;
		const auto path = juce::String::fromUTF8(_path.c_str());
		if(path.isNotEmpty())
		{
			// juce::File asserts on anything relative, and a GUI app's working folder is
			// nothing the user could have meant.
			if(!juce::File::isAbsolutePath(path))
			{
				_error = "Enter the full path to the card image, or choose it with Open.";
				return false;
			}
			try
			{
				card = loadCard(_slot, juce::File(path));
			}
			catch(const std::exception& _e)
			{
				_error = _e.what();
				return false;
			}
		}
		if(_slot == CardSlot::Style)
		{
			m_styleCardImage = std::move(card);
			m_styleCard = emu88Lib::ProE::cardInImage(m_styleCardImage, 0);
			m_config->setValue(g_styleCardIndexKey, 0);
		}
		else
		{
			m_pcmCard = std::move(card);
		}
		m_config->setValue(cardPathKey(_slot), path);
		m_config->saveIfNeeded();
		return true;
	}

	std::vector<std::string> Processor::styleCardLabels() const
	{
		std::vector<std::string> labels;
		for(size_t i = 0; i < emu88Lib::ProE::cardCount(m_styleCardImage); ++i)
			labels.push_back(emu88Lib::ProE::cardLabel(m_styleCardImage, i));
		return labels;
	}

	size_t Processor::styleCardIndex() const
	{
		const auto index = m_config->getIntValue(g_styleCardIndexKey, 0);
		return index > 0 && static_cast<size_t>(index) < emu88Lib::ProE::cardCount(m_styleCardImage)
			? static_cast<size_t>(index) : 0;
	}

	bool Processor::setStyleCardIndex(const size_t _index)
	{
		if(_index >= emu88Lib::ProE::cardCount(m_styleCardImage))
			return false;
		m_styleCard = emu88Lib::ProE::cardInImage(m_styleCardImage, _index);
		m_config->setValue(g_styleCardIndexKey, static_cast<int>(_index));
		m_config->saveIfNeeded();
		return true;
	}

	bool Processor::setDeviceModel(const emu88Lib::DeviceModel _model)
	{
		if(!emu88Lib::isDeviceModelValue(static_cast<uint32_t>(_model)))
			return false;

		if(_model == m_deviceModel && hasValidRom())
		{
			m_config->setValue(g_deviceModelKey, static_cast<int>(_model));
			m_config->saveIfNeeded();
			return true;
		}
		return replaceDevice(_model, true);
	}

	bool Processor::restartDevice()
	{
		return replaceDevice(m_deviceModel, false);
	}

	bool Processor::setPower(const bool enabled, const uint64_t heldButtons)
	{
		if(enabled == isPoweredOn()) return !enabled || hasValidRom();
		if(enabled) return replaceDevice(m_deviceModel, false, heldButtons);

		std::unique_ptr<emu88Lib::HardwareDevice> previousDevice;
		std::unique_ptr<synthLib::Plugin> previousEngine;
		{
			const juce::ScopedLock lock(getCallbackLock());
			m_midiPlayer.stop();
			std::vector<synthLib::SMidiEvent> discarded;
			m_midiPlayer.processBlock(discarded, 1, std::max(1.0, getSampleRate()), false);
			previousEngine = std::move(m_engine);
			previousDevice = std::move(m_device);
			++m_deviceGeneration;
		}
		previousEngine.reset();
		previousDevice.reset();
		return true;
	}

	bool Processor::replaceDevice(const emu88Lib::DeviceModel _model, const bool _persistModel,
	                              const uint64_t heldButtons, const bool _runFactoryReset,
	                              const std::optional<bool> _sc8850DinMidiOverride)
	{
		if(!emu88Lib::isDeviceModelValue(static_cast<uint32_t>(_model)))
			return false;

		// Switching or restarting the board is exactly when the user has just
		// dropped the missing dump into the ROM folder, so look again.
		(void)emu88Lib::RomLoader::rescan();

		auto boot = bootOptions();
		if(_sc8850DinMidiOverride)
			boot.sc8850DinMidi = *_sc8850DinMidiOverride;
		if(!_runFactoryReset)
			boot.factoryReset = false; // A hardware-switch power cycle must not erase user flash settings.
		boot.initialPanelButtons = heldButtons;
		auto replacementDevice =
			std::make_unique<emu88Lib::HardwareDevice>(createDeviceParams(_model), boot, m_pcmCard, m_styleCard);
		// A transport-only power cycle must preserve the currently working board if construction fails.
		if(_sc8850DinMidiOverride && !replacementDevice->isValid())
			return false;
		replacementDevice->setAnalogOutputMode(m_analogOutputMode);
		auto replacementEngine = std::make_unique<synthLib::Plugin>(
			replacementDevice.get(), [](synthLib::Device*) { return nullptr; });
		replacementEngine->setMidiClockEnabled(false);
		replacementEngine->setLatencyBlocks(0);
		if(getSampleRate() > 0.0)
			replacementEngine->setHostSamplerate(static_cast<float>(getSampleRate()), 0.0f);
		if(getBlockSize() > 0)
			replacementEngine->setBlockSize(static_cast<uint32_t>(getBlockSize()));
		replacementEngine->setResamplerMode(resamplerMode());
		std::string catalogError;
		auto catalog = loadToneCatalog(_model, catalogError);
		std::string laPresetsError;
		auto laPresets = emu88Lib::mt32::loadPresetCatalog(_model, m_pcmCard, laPresetsError);
		const auto laPresetTimbres = presetTimbres(laPresets);

		m_midiPlayer.stop();
		suspendProcessing(true);
		std::unique_ptr<emu88Lib::HardwareDevice> previousDevice;
		std::unique_ptr<synthLib::Plugin> previousEngine;
		{
			const juce::ScopedLock lock(getCallbackLock());
			previousEngine = std::move(m_engine);
			previousDevice = std::move(m_device);
			m_device = std::move(replacementDevice);
			m_engine = std::move(replacementEngine);
			m_deviceModel = _model;
			if(m_midiInputRouting)
				m_midiInputRouting->setSc88ProBJackRoutingEnabled(_model == emu88Lib::DeviceModel::Sc88Pro);
			if(_sc8850DinMidiOverride)
				m_sc8850DinMidi.store(*_sc8850DinMidiOverride, std::memory_order_release);
			m_separateSc8850DinMidiOutputs.store(
				m_standaloneMidiOutputEndpoints && _model == emu88Lib::DeviceModel::Sc8850 &&
				m_sc8850DinMidi.load(std::memory_order_acquire), std::memory_order_release);
			++m_deviceGeneration;
			m_partState.setModel(_model, catalog);
			m_laDialect = emu88Lib::mt32::isMt32Model(_model);
			m_listenerActivity = m_laDialect || _model == emu88Lib::DeviceModel::Mv30;
			if(m_laDialect)
				m_laState.setModel(_model, laPresetTimbres);
			m_midiPlayer.setPortCount(midiPortCount());
			m_midiPlayer.setResetTarget(emu88Lib::resetTarget(_model));
		}
		suspendProcessing(false);
		m_toneCatalog = std::move(catalog);
		m_toneCatalogError = std::move(catalogError);
		m_laPresets = std::move(laPresets);
		m_laPresetsError = std::move(laPresetsError);

		// The engine only borrows its device, so destroy it before the board it
		// references. Do this after resuming callbacks to keep teardown off the
		// real-time path.
		previousEngine.reset();
		previousDevice.reset();

		if(_persistModel)
		{
			m_config->setValue(g_deviceModelKey, static_cast<int>(_model));
			m_config->saveIfNeeded();
		}
		return hasValidRom();
	}

	void Processor::sendMidiEvents(const std::vector<synthLib::SMidiEvent>& _events)
	{
		const juce::ScopedLock lock(getCallbackLock());
		if(!m_engine || !m_device || !m_device->isValid())
			return;
		for(const auto& event : _events)
			deliverMidi(event);
	}

	void Processor::deliverMidi(const synthLib::SMidiEvent& _event)
	{
		m_engine->addMidiEvent(_event);
		m_partState.process(_event);
		if(m_laDialect)
			m_laState.process(_event);
		// The boards have one MIDI IN, which every port reaches
		if(m_listenerActivity && _event.sysex.empty())
			m_laActivity.process(_event.a, 0);
	}

	void Processor::setPartActivityEnabled(const bool _enabled)
	{
		m_partState.setActivityEnabled(_enabled);
		m_laActivity.setEnabled(_enabled);
	}

	bool Processor::setSc8850DinMidi(const bool _enabled)
	{
		if(m_deviceModel != emu88Lib::DeviceModel::Sc8850)
			return false;
		if(m_sc8850DinMidi.load(std::memory_order_acquire) == _enabled)
			return true;

		// The rear COMPUTER switch is sampled at power-on. Build the replacement with
		// the requested strap, then publish the new mode and board together under the
		// callback lock. A mode-only restart must never trigger factory initialization.
		if(isPoweredOn() && hasValidRom())
		{
			if(!replaceDevice(m_deviceModel, false, 0, false, _enabled))
				return false;
		}
		else
			m_sc8850DinMidi.store(_enabled, std::memory_order_release);
		m_separateSc8850DinMidiOutputs.store(
			m_standaloneMidiOutputEndpoints && m_deviceModel == emu88Lib::DeviceModel::Sc8850 && _enabled,
			std::memory_order_release);

		m_config->setValue(g_sc8850DinMidiKey, _enabled);
		m_config->saveIfNeeded();
		return true;
	}

	bool Processor::setSc88ProMidiInBFront(const bool _front)
	{
		if(m_deviceModel != emu88Lib::DeviceModel::Sc88Pro)
			return false;
		if(m_sc88ProMidiInBFront.load(std::memory_order_acquire) == _front)
			return true;

		// The owner's manual says IN B Sel. takes effect after a power cycle. Rebuild only the
		// emulated board; do not run factory initialization or overwrite user flash data.
		if(isPoweredOn() && hasValidRom())
			if(!replaceDevice(m_deviceModel, false, 0, false))
				return false;

		m_sc88ProMidiInBFront.store(_front, std::memory_order_release);
		if(m_midiInputRouting)
			m_midiInputRouting->setBInputSelect(
				_front ? jucePlayer::MidiInputBJack::Front : jucePlayer::MidiInputBJack::Rear);
		m_config->setValue(g_sc88ProMidiInBFrontKey, _front);
		m_config->saveIfNeeded();
		return true;
	}

	juce::String Processor::sc8850DinMidiOutputIdentifier(const uint8_t _port) const
	{
		if(_port >= 2 || !m_standaloneMidiOutputEndpoints)
			return {};
		return m_config->getValue(sc8850DinMidiOutputKey(_port));
	}

	bool Processor::setSc8850DinMidiOutput(const uint8_t _port, const juce::String& _identifier,
                                      const bool _forceReopen)
	{
		if(_port >= 2 || !m_standaloneMidiOutputEndpoints ||
		   m_deviceModel != emu88Lib::DeviceModel::Sc8850 || !sc8850DinMidi())
			return false;
		const auto currentIdentifier = sc8850DinMidiOutputIdentifier(_port);
		if(currentIdentifier == _identifier)
		{
			const std::lock_guard<std::mutex> lock(m_sc8850DinMidiOutputsMutex);
			if(_identifier.isEmpty() || (m_sc8850DinMidiOutputs[_port] && !_forceReopen))
				return true;
			// The saved device may have been disconnected at startup and reconnected since.
		}
		if(_identifier.isNotEmpty() && sc8850DinMidiOutputIdentifier(1 - _port) == _identifier)
			return false; // One Windows endpoint must not silently collapse both physical DIN outputs.

		std::unique_ptr<juce::MidiOutput> replacement;
		if(_identifier.isNotEmpty())
		{
			replacement = juce::MidiOutput::openDevice(_identifier);
			if(!replacement)
				return false; // Keep the currently working endpoint when opening the new one fails.
			replacement->startBackgroundThread();
		}

		std::unique_ptr<juce::MidiOutput> previous;
		{
			const std::lock_guard<std::mutex> lock(m_sc8850DinMidiOutputsMutex);
			previous = std::move(m_sc8850DinMidiOutputs[_port]);
			m_sc8850DinMidiOutputs[_port] = std::move(replacement);
		}
		if(previous)
			previous->stopBackgroundThread();

		m_config->setValue(sc8850DinMidiOutputKey(_port), _identifier);
		m_config->saveIfNeeded();
		return true;
	}

	uint8_t Processor::midiPortCount() const
	{
		// DIN mode exposes only the two physical A/B input groups. USB mode exposes all four.
		if(m_deviceModel == emu88Lib::DeviceModel::Sc8850 &&
		   m_sc8850DinMidi.load(std::memory_order_acquire))
			return 2;
		return std::max<uint8_t>(1, emu88Lib::getDeviceProfile(m_deviceModel).groupCount);
	}

	void Processor::sendSystemExclusive(const std::vector<uint8_t>& _bytes)
	{
		const auto portCount = midiPortCount();
		std::vector<synthLib::SMidiEvent> events;
		events.reserve(portCount);
		for(uint8_t port = 0; port < portCount; ++port)
		{
			auto& event = events.emplace_back(synthLib::MidiEventSource::Host);
			event.sysex.assign(_bytes.begin(), _bytes.end());
			event.port = port;
		}
		sendMidiEvents(events);
	}

	void Processor::sendGmReset()
	{
		sendSystemExclusive({0xf0, 0x7e, 0x7f, 0x09, 0x01, 0xf7});
	}

	void Processor::sendGm2Reset()
	{
		sendSystemExclusive({0xf0, 0x7e, 0x7f, 0x09, 0x03, 0xf7});
	}

	void Processor::sendGsReset()
	{
		sendSystemExclusive({synthLib::midi::kGsResetSysex.begin(), synthLib::midi::kGsResetSysex.end()});
	}

	void Processor::sendRolandLaReset()
	{
		sendSystemExclusive({synthLib::midi::kRolandLaResetSysex.begin(), synthLib::midi::kRolandLaResetSysex.end()});
	}

	void Processor::sendDeviceReset()
	{
		sendSystemExclusive(emu88Lib::deviceResetSysex(m_deviceModel));
	}

	void Processor::sendAllNotesOff()
	{
		const auto portCount = midiPortCount();
		std::vector<synthLib::SMidiEvent> events;
		events.reserve(static_cast<size_t>(portCount) * 32);
		for(uint8_t port = 0; port < portCount; ++port)
			for(uint8_t channel = 0; channel < 16; ++channel)
				for(const auto controller : {synthLib::MC_SUSTAINPEDAL, synthLib::MC_ALLNOTESOFF})
				{
					auto& event = events.emplace_back(synthLib::MidiEventSource::Host,
						static_cast<uint8_t>(synthLib::M_CONTROLCHANGE | channel), controller, 0);
					event.port = port;
				}
		sendMidiEvents(events);
	}

	void Processor::prepareToPlay(const double _sampleRate, const int _maximumBlockSize)
	{
		m_outputLimiter.prepare(_sampleRate);
		// A fixed reserve avoids audio-thread allocations and covers unusually large host blocks.
		constexpr int maxInputScratchSamples = 65536;
		m_stereoInputScratch.setSize(2, std::max(maxInputScratchSamples, _maximumBlockSize), false, false, true);
		for(auto& collector : m_liveMidi)
			collector.reset(_sampleRate);
		if(!m_engine)
			return;
		m_engine->setHostSamplerate(static_cast<float>(_sampleRate), 0.0f);
		m_engine->setBlockSize(static_cast<uint32_t>(std::max(1, _maximumBlockSize)));
		m_engine->setResamplerMode(resamplerMode());
	}

	void Processor::setOutputLimiterEnabled(bool enabled)
	{
		m_limiterEnabled.store(enabled);
		m_config->setValue("outputLimiter", enabled);
		m_config->saveIfNeeded();
	}

	void Processor::setOutputGain(const float _gain)
	{
		const auto gain = std::clamp(_gain, kMinimumOutputGain, kMaximumOutputGain);
		m_outputGain.store(gain, std::memory_order_relaxed);
		// The knob emits a change per pixel of a drag. PropertiesFile coalesces
		// these on its own save timer, so this must not saveIfNeeded() itself.
		m_config->setValue(g_outputGainKey, gain);
	}

	synthLib::Resampler::Mode Processor::resamplerMode() const
	{
		return static_cast<synthLib::Resampler::Mode>(m_resamplerMode.load(std::memory_order_relaxed));
	}

	void Processor::setResamplerMode(const synthLib::Resampler::Mode _mode)
	{
		if(_mode < synthLib::Resampler::Mode::Legacy || _mode >= synthLib::Resampler::Mode::Count)
			return;
		m_resamplerMode.store(static_cast<int>(_mode), std::memory_order_relaxed);
		if(m_engine)
			m_engine->setResamplerMode(_mode);
		m_config->setValue("resamplerMode", static_cast<int>(_mode));
		m_config->saveIfNeeded();
	}

	void Processor::setAnalogOutputMode(const emu88Lib::AnalogOutputMode _mode)
	{
		if(!emu88Lib::isAnalogOutputModeValue(static_cast<uint32_t>(_mode)))
			return;
		m_analogOutputMode = _mode;
		m_config->setValue("analogOutputMode", static_cast<int>(_mode));
		m_config->saveIfNeeded();

		// A model that oversamples changes the device rate. The board and the engine's
		// resampler switch together, between two audio callbacks.
		const juce::ScopedLock lock(getCallbackLock());
		if(!m_device || !m_engine)
			return;
		m_device->setAnalogOutputMode(_mode);
		if(getSampleRate() > 0.0)
			m_engine->setPreferredDeviceSamplerate(0.0f);
	}

	void Processor::setPortMidiEnabled(const bool _enabled)
	{
		if(!jucePlayer::PortMidiBridge::virtualPortsSupported())
			return;
		m_portMidiEnabled.store(_enabled, std::memory_order_release);
		if(m_portMidiBridge)
			m_portMidiBridge->setEnabled(_enabled);
		m_config->setValue("portMidiEnabled", _enabled);
		m_config->saveIfNeeded();
	}

	std::unique_ptr<juce::PropertiesFile> Processor::takeConfigOwnership()
	{
		return std::move(m_ownedConfig);
	}

	void Processor::useConfig(juce::PropertiesFile& _config)
	{
		m_ownedConfig.reset();
		m_config = &_config;
	}

	bool Processor::isBusesLayoutSupported(const BusesLayout& _layouts) const
	{
		const auto input = _layouts.getMainInputChannelSet();
		return (input.isDisabled() || input == juce::AudioChannelSet::stereo()) &&
		       _layouts.getMainOutputChannelSet() == juce::AudioChannelSet::stereo();
	}

	void Processor::handleAsyncUpdate()
	{
		if(m_engine) m_engine->applyPendingDeviceSamplerate();
	}

	void Processor::addLiveMidi(const juce::MidiMessage& _message, const uint8_t _groups)
	{
		for(uint8_t group = 0; group < m_liveMidi.size(); ++group)
			if(_groups & (1u << group))
				m_liveMidi[group].addMessageToQueue(_message);
	}

	void Processor::addMidiBuffer(const juce::MidiBuffer& _midi, const uint8_t _port, const synthLib::MidiEventSource _source)
	{
		jucePlayer::forEachMidiEvent(_midi, _port, _source,
			[this](synthLib::SMidiEvent event) { deliverMidi(event); });
	}

	void Processor::takeLiveMidi(const int _samples, const bool _deliver)
	{
		if(_samples <= 0)
			return;
		// A device with fewer part groups drops the others, as it does for the virtual ports.
		const auto groups = _deliver ? midiPortCount() : uint8_t{0};
		for(uint8_t group = 0; group < m_liveMidi.size(); ++group)
		{
			m_liveMidiBlock.clear();
			m_liveMidi[group].removeNextBlockOfMessages(m_liveMidiBlock, _samples);
			if(group < groups)
				addMidiBuffer(m_liveMidiBlock, group, synthLib::MidiEventSource::Physical);
		}
		m_liveMidiBlock.clear();
	}

	void Processor::enqueueSc8850DinMidiOutput(synthLib::SMidiEvent& _event,
	                                             const double _blockStartMilliseconds,
	                                             const double _sampleRate,
	                                             const uint32_t _blockSamples)
	{
		if(_event.port >= 2)
			return;

		const auto write = m_sc8850DinMidiOutputWrite.load(std::memory_order_relaxed);
		const auto read = m_sc8850DinMidiOutputRead.load(std::memory_order_acquire);
		if(write - read >= kSc8850DinMidiOutputQueueCapacity)
		{
			m_sc8850DinMidiOutputDropped.fetch_add(1, std::memory_order_relaxed);
			return;
		}

		auto& packet = m_sc8850DinMidiOutputQueue[write % kSc8850DinMidiOutputQueueCapacity];
		packet.port = _event.port;
		packet.sampleOffset = std::min<uint32_t>(_event.offset,
			_blockSamples > 0 ? _blockSamples - 1 : 0);
		packet.blockStartMilliseconds = _blockStartMilliseconds;
		packet.sampleRate = std::max(1.0, _sampleRate);
		if(!_event.sysex.empty())
		{
			if(_event.sysex.size() < 2)
				return;
			packet.sysex.swap(_event.sysex); // No allocation or destruction of a SysEx buffer on the audio thread.
		}
		else
		{
			const auto length = synthLib::MidiBufferParser::lengthFromStatusByte(_event.a);
			if(length <= 0 || length > 3)
				return;
			packet.bytes[0] = _event.a;
			packet.bytes[1] = _event.b;
			packet.bytes[2] = _event.c;
		}
		m_sc8850DinMidiOutputWrite.store(write + 1, std::memory_order_release);
	}

	void Processor::runSc8850DinMidiOutputThread()
	{
		for(;;)
		{
			auto read = m_sc8850DinMidiOutputRead.load(std::memory_order_relaxed);
			const auto write = m_sc8850DinMidiOutputWrite.load(std::memory_order_acquire);
			if(read == write)
			{
				if(m_sc8850DinMidiOutputStop.load(std::memory_order_acquire))
					break;
				std::this_thread::sleep_for(std::chrono::milliseconds(1));
				continue;
			}

			auto& packet = m_sc8850DinMidiOutputQueue[read % kSc8850DinMidiOutputQueueCapacity];
			std::vector<uint8_t> sysex;
			sysex.swap(packet.sysex); // The slot is empty before the producer is allowed to reuse it.
			juce::MidiMessage message;
			if(!sysex.empty() && sysex.size() >= 2)
				message = juce::MidiMessage::createSysExMessage(sysex.data() + 1,
					static_cast<int>(sysex.size() - 2));
			else
			{
				const auto length = synthLib::MidiBufferParser::lengthFromStatusByte(packet.bytes[0]);
				if(length > 0 && length <= 3)
					message = juce::MidiMessage(packet.bytes, length);
			}

			if(message.getRawDataSize() > 0)
			{
				juce::MidiBuffer block;
				block.addEvent(message, static_cast<int>(packet.sampleOffset));
				const auto now = static_cast<double>(juce::Time::getMillisecondCounter());
				const auto startAt = std::max(packet.blockStartMilliseconds, now + 1.0);
				const std::lock_guard<std::mutex> lock(m_sc8850DinMidiOutputsMutex);
				if(packet.port < m_sc8850DinMidiOutputs.size())
					if(auto* output = m_sc8850DinMidiOutputs[packet.port].get())
						output->sendBlockOfMessages(block, startAt, packet.sampleRate);
			}

			m_sc8850DinMidiOutputRead.store(read + 1, std::memory_order_release);
		}
	}

	void Processor::processBlock(juce::AudioBuffer<float>& _buffer, juce::MidiBuffer& _midi)
	{
		juce::ScopedNoDenormals noDenormals;
		auto inputBuffer = getBusBuffer(_buffer, true, 0);
		auto outputBuffer = getBusBuffer(_buffer, false, 0);
		synthLib::TAudioInputs inputs{};
		// JUCE may use the same process-block channels for stereo input and output. Copy
		// input first, otherwise clearing/writing the output would destroy the source signal.
		// If a host exceeds the preallocated scratch capacity, keep the synth running safely
		// and omit external input for that oversized block rather than allocating in real time.
		if(inputBuffer.getNumSamples() <= m_stereoInputScratch.getNumSamples())
		{
			const auto samples = inputBuffer.getNumSamples();
			const auto channels = std::min(2, inputBuffer.getNumChannels());
			for(int channel = 0; channel < channels; ++channel)
			{
				m_stereoInputScratch.copyFrom(channel, 0, inputBuffer, channel, 0, samples);
				inputs[static_cast<size_t>(channel)] = m_stereoInputScratch.getReadPointer(channel);
			}
		}
		outputBuffer.clear();
		if(!m_engine || !m_device || !m_device->isValid())
		{
			_midi.clear();
			// Drop what arrived while off, rather than playing it all at the next power-on.
			takeLiveMidi(_buffer.getNumSamples(), false);
			std::vector<synthLib::SMidiEvent> discarded;
			m_midiPlayer.processBlock(discarded, static_cast<uint32_t>(_buffer.getNumSamples()), getSampleRate(), false);
			// Preserve the recording timeline while the board is off or unavailable.
			recordBlock(outputBuffer);
			return;
		}

		// A data request run has the board: silence, live input dropped and the song held where it is.
		if(m_dataRequestsRunning.load(std::memory_order_acquire))
		{
			_midi.clear();
			takeLiveMidi(_buffer.getNumSamples(), false);
			recordBlock(outputBuffer);
			return;
		}

		// The standalone detaches the player's merged input, so this is empty there; inputs arrive
		// through jucePlayer::MidiInputRouting, per part group.
		addMidiBuffer(_midi, 0, synthLib::MidiEventSource::Host);
		_midi.clear();
		takeLiveMidi(_buffer.getNumSamples(), true);

		std::vector<synthLib::SMidiEvent> playerEvents;
		m_midiPlayer.processBlock(playerEvents, static_cast<uint32_t>(_buffer.getNumSamples()),
		                          getSampleRate());
		for(auto& event : playerEvents)
			deliverMidi(event);

		// Optional stereo host input: the SC-88Pro uses it for its rear AUDIO INPUT jacks.
		// A disabled bus stays null; the device advertises input channels only for that model.
		synthLib::TAudioOutputs outputs{};
		outputs[0] = outputBuffer.getWritePointer(0);
		outputs[1] = outputBuffer.getWritePointer(1);
		m_engine->process(inputs, outputs, static_cast<size_t>(outputBuffer.getNumSamples()),
		                  120.0f, 0.0f, false, false);

		// The device can change its clock while playing. Switching the resampler over builds and
		// prewarms new filters, so Plugin only records the new rate here - apply it off this thread.
		if(m_engine->hasPendingDeviceSamplerate())
			triggerAsyncUpdate();
		outputBuffer.applyGain(outputGain());
		m_outputLimiter.process(outputBuffer.getWritePointer(0), outputBuffer.getWritePointer(1),
			static_cast<size_t>(outputBuffer.getNumSamples()), m_limiterEnabled.load());
		recordBlock(outputBuffer);
		// Hardware routing must not reverse the logical stereo recording.
		if(m_reverseOutputChannels.load())
			for(int i = 0; i < outputBuffer.getNumSamples(); ++i)
				std::swap(outputBuffer.getWritePointer(0)[i], outputBuffer.getWritePointer(1)[i]);

		std::vector<synthLib::SMidiEvent> midiOut;
		m_engine->getMidiOut(midiOut);
		const bool separateDinOutputs = m_separateSc8850DinMidiOutputs.load(std::memory_order_acquire);
		const auto blockStartMilliseconds = static_cast<double>(juce::Time::getMillisecondCounter()) + 5.0;
		const auto blockSampleRate = std::max(1.0, getSampleRate());
		for(auto& event : midiOut)
		{
			if(m_portMidiBridge)
				m_portMidiBridge->enqueueOutput(event);

			if(separateDinOutputs)
			{
				enqueueSc8850DinMidiOutput(event, blockStartMilliseconds, blockSampleRate,
					static_cast<uint32_t>(_buffer.getNumSamples()));
				continue; // DIN standalone routing owns the two endpoints; do not duplicate to JUCE's merged output.
			}

			juce::MidiMessage message;
			if(!event.sysex.empty() && event.sysex.size() >= 2)
				message = juce::MidiMessage::createSysExMessage(event.sysex.data() + 1,
					static_cast<int>(event.sysex.size() - 2));
			else
			{
				const uint8_t bytes[3]{event.a, event.b, event.c};
				const int length = synthLib::MidiBufferParser::lengthFromStatusByte(event.a);
				if(length <= 0 || length > 3)
					continue;
				message = juce::MidiMessage(bytes, length);
			}
			_midi.addEvent(message, static_cast<int>(std::min<uint32_t>(
				event.offset, static_cast<uint32_t>(std::max(0, _buffer.getNumSamples() - 1)))));
		}
	}

	bool Processor::startRecording()
	{
		if(m_recorder)
			return true;

		// The writer stamps the rate into the header once, so there has to be a
		// running audio device to take it from.
		const auto sampleRate = getSampleRate();
		if(sampleRate <= 0.0)
			return false;

		const auto name = "88emuPlayer " +
			juce::Time::getCurrentTime().formatted("%Y-%m-%d %H-%M-%S") + ".wav";
		auto file = juce::File::getSpecialLocation(juce::File::tempDirectory)
			.getChildFile(name).getNonexistentSibling();

		auto recorder = std::make_unique<synthLib::AsyncWriter>(file.getFullPathName().toStdString(),
			static_cast<uint32_t>(sampleRate));

		// Sized here so the audio callback never grows the staging block itself.
		std::vector<uint32_t> block;
		block.reserve(static_cast<size_t>(std::max(1, getBlockSize())) * 2);

		const juce::ScopedLock lock(getCallbackLock());
		m_recordingFile = std::move(file);
		m_recordBlock = std::move(block);
		m_recordedFrames = 0;
		m_recorder = std::move(recorder);
		m_recording.store(true, std::memory_order_relaxed);
		return true;
	}

	juce::File Processor::stopRecording()
	{
		std::unique_ptr<synthLib::AsyncWriter> recorder;
		juce::File file;
		uint64_t frames = 0;

		{
			const juce::ScopedLock lock(getCallbackLock());
			recorder = std::move(m_recorder);
			file = m_recordingFile;
			frames = m_recordedFrames;
			m_recordingFile = juce::File();
			m_recordedFrames = 0;
			m_recording.store(false, std::memory_order_relaxed);
		}

		if(!recorder)
			return {};

		// Draining and joining the writer thread happens outside the lock: it can
		// take up to one of its poll intervals and must not stall the audio callback.
		recorder->setFinished();
		recorder.reset();

		if(!frames || !file.existsAsFile())
		{
			file.deleteFile();
			return {};
		}
		return file;
	}

	// Runs on the audio thread. synthLib::AsyncWriter owns the disk I/O thread,
	// which is what makes the length unbounded; staging a whole block first keeps
	// its mutex to one lock per callback instead of one per sample.
	void Processor::recordBlock(const juce::AudioBuffer<float>& _buffer)
	{
		if(!m_recorder)
			return;

		const auto frames = _buffer.getNumSamples();
		const auto* left = _buffer.getReadPointer(0);
		const auto* right = _buffer.getNumChannels() > 1 ? _buffer.getReadPointer(1) : left;

		// 24 bit two's complement, the word format the writer expects.
		constexpr auto fullScale = 8388607.0f;
		const auto to24 = [](const float _v)
		{
			return static_cast<uint32_t>(juce::roundToInt(std::clamp(_v, -1.0f, 1.0f) * fullScale)) & 0xffffff;
		};

		m_recordBlock.clear();
		for(int i = 0; i < frames; ++i)
		{
			m_recordBlock.push_back(to24(left[i]));
			m_recordBlock.push_back(to24(right[i]));
		}

		m_recorder->append([this](std::vector<uint32_t>& _out)
		{
			_out.insert(_out.end(), m_recordBlock.begin(), m_recordBlock.end());
		});
		m_recordedFrames += static_cast<uint64_t>(frames);
	}

	bool Processor::startDataRequests(std::vector<DataRequest> _requests)
	{
		if(m_dataRequestsRunning.load(std::memory_order_acquire) || _requests.empty())
			return false;
		// The previous run has finished, it only has to be collected.
		if(m_dataRequestThread.joinable())
			m_dataRequestThread.join();

		uint32_t generation;
		{
			const juce::ScopedLock lock(getCallbackLock());
			if(!m_engine || !m_device || !m_device->isValid())
				return false;
			generation = m_deviceGeneration;
			{
				std::lock_guard statusLock(m_dataRequestMutex);
				m_dataRequestStatus = {};
				m_dataRequestStatus.running = true;
				m_dataRequestStatus.total = _requests.size();
			}
			m_dataRequestsAbort.store(false, std::memory_order_release);
			m_dataRequestsRunning.store(true, std::memory_order_release);
		}
		m_dataRequestThread = std::thread([this, requests = std::move(_requests), generation]
		{
			runDataRequests(requests, generation);
		});
		return true;
	}

	Processor::DataRequestStatus Processor::dataRequestStatus() const
	{
		std::lock_guard lock(m_dataRequestMutex);
		return m_dataRequestStatus;
	}

	void Processor::runDataRequests(const std::vector<DataRequest>& _requests, const uint32_t _generation)
	{
		// How long the board may take to answer. In emulation the SC-55s answer a parameter within 9 ms, the
		// SC-8820 within 6 and the SC-8850 within 2; one that has nothing at an address says nothing at all.
		constexpr double timeoutSeconds = 0.1;
		// A board that answers none of the first few does not answer data requests at all.
		constexpr size_t giveUpAfter = 4;

		const auto sampleRate = getSampleRate();
		const auto blockSize = static_cast<size_t>(std::max(32, getBlockSize()));
		if(sampleRate <= 0.0)
		{
			finishDataRequests("The audio device is not running.");
			return;
		}

		std::vector<synthLib::SMidiEvent> midiOut;
		for(size_t i = 0; i < _requests.size(); ++i)
		{
			const auto& request = _requests[i];
			bool answered = false;
			double elapsed = 0.0;
			bool first = true;
			while(!answered && elapsed < std::max(timeoutSeconds, request.timeoutSeconds))
			{
				if(m_dataRequestsAbort.load(std::memory_order_acquire))
				{
					finishDataRequests("Cancelled.");
					return;
				}
				midiOut.clear();
				{
					const juce::ScopedLock lock(getCallbackLock());
					if(_generation != m_deviceGeneration || !m_engine)
					{
						finishDataRequests("The device changed.");
						return;
					}
					if(first)
					{
						// A request changes nothing on the board, so it bypasses the part state.
						synthLib::SMidiEvent event(synthLib::MidiEventSource::Host);
						event.sysex.assign(request.sysex.begin(), request.sysex.end());
						event.port = request.port;
						m_engine->addMidiEvent(event);
						first = false;
					}
					m_engine->process({}, {}, blockSize, 120.0f, 0.0f, false, false);
					m_engine->getMidiOut(midiOut);
				}
				for(const auto& event : midiOut)
				{
					if(event.sysex.empty())
						continue;
					if(m_laDialect)
					{
						// The piece that ends where the request does is the last
						emu88Lib::mt32::Dt1 dt1;
						if(emu88Lib::mt32::parseDt1(event.sysex.data(), event.sysex.size(), dt1) &&
						   emu88Lib::mt32::toLinear(dt1.address) + dt1.size >=
						   emu88Lib::mt32::toLinear(request.address) + std::max<uint32_t>(1, request.size))
							answered = true;
						m_laState.processReply(event);
						continue;
					}
					// A board with one MIDI OUT answers every port's request there, so the address is what tells.
					emu88Lib::gs::Dt1 dt1;
					if(emu88Lib::gs::parseDt1(event.sysex.data(), event.sysex.size(), dt1) &&
					   dt1.address == request.address)
						answered = true;
					m_partState.processReply(event, request.port);
				}
				elapsed += static_cast<double>(blockSize) / sampleRate;
			}

			size_t answeredCount;
			{
				std::lock_guard lock(m_dataRequestMutex);
				++m_dataRequestStatus.done;
				if(answered)
					++m_dataRequestStatus.answered;
				answeredCount = m_dataRequestStatus.answered;
			}
			if(!answeredCount && i + 1 >= giveUpAfter)
			{
				finishDataRequests("The device does not answer data requests.");
				return;
			}
		}
		finishDataRequests({});
	}

	void Processor::finishDataRequests(const std::string& _error)
	{
		{
			std::lock_guard lock(m_dataRequestMutex);
			m_dataRequestStatus.running = false;
			m_dataRequestStatus.error = _error;
		}
		const juce::ScopedLock lock(getCallbackLock());
		m_dataRequestsRunning.store(false, std::memory_order_release);
	}

	juce::AudioProcessorEditor* Processor::createEditor()
	{
		return new Editor(*this);
	}
}

juce::AudioProcessor* JUCE_CALLTYPE createPluginFilter()
{
	return new emu88Player::Processor();
}
