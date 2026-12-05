#pragma once

#include <array>
#include <bit>
#include <bitset>
#include <span>
#include <atomic>
#include <mutex>
#include <memory>
#include <cmath>
#include <cstdint>
#include <algorithm>
#include "DrumSoupParameters.h"
#include "DrumSoupRealtime.hpp"
#include "DrumSoupVoices.hpp"
#include "DrumSoupSequencer.hpp"

namespace drumsoup {

// 10 Stereo Output Buses:
// 0: Main Mix
// 1: Kick Out
// 2: Snare 1 Out (Classic Mode: Snares 1+2 combined)
// 3: Snare 2 Out (Extended Mode)
// 4: Tom Hi Out  (Extended Mode)
// 5: Tom Low Out (Extended Mode)
// 6: Cymbal Out  (Extended Mode)
// 7: Cowbell Out (Extended Mode)
// 8: Hi-Hats Out (Closed + Open Hat shared for authentic Choke)
// 9: FM Drum Out
static constexpr int kNumOutputBuses = 10;
static constexpr int kMaxScheduledTriggers = 128;

struct HostTransportInfo {
    bool valid = false;
    bool isPlaying = false;
    double tempoBPM = 120.0;
    double currentBeat = 0.0;
    bool beatValid = true;
    bool tempoValid = true;
    bool discontinuity = false;
    uint64_t audioHostTime = 0;
    double secondsPerHostTick = 0;
};

struct MultiOutBuffers {
    // Each bus has left & right pointers (nullptr if bus is disabled / not provided)
    float* left[kNumOutputBuses] = {};
    float* right[kNumOutputBuses] = {};
    bool busEnabled[kNumOutputBuses] = {true, false, false, false, false, false, false, false, false, false};
};

struct ProjectState {
    bool operator==(const ProjectState&) const = default;
    std::array<std::array<PatternData, kPatternsPerBank>, kNumBanks> banks{};
    std::array<SongData, kNumSongs> songs{};
    DeviceSettings settings{};
    std::array<float, DSParamMaxAddress> parameters{};
};

struct ProjectCheckpoint {
    bool operator==(const ProjectCheckpoint&) const = default;
    ProjectState live;
    decltype(ProjectState::banks) savedBanks;
    decltype(ProjectState::songs) savedSongs;
};

class DrumSoupEngine {
    class ControlMutex {
    public:
        explicit ControlMutex(DrumSoupEngine& owner) : owner_(owner) {}
        void lock() { mutex_.lock(); owner_.drainRenderEdits(); }
        void unlock() { owner_.publishEdits(); mutex_.unlock(); }
    private:
        DrumSoupEngine& owner_;
        std::mutex mutex_;
    };

    using ParameterMask = std::bitset<DSParamMaxAddress>;
    using Banks = decltype(ProjectState::banks);
    using Songs = decltype(ProjectState::songs);
    struct Selection {
        int bank = 0, pattern = 0, song = 0;
        int nextBank = -1, nextPattern = -1;
        bool songMode = false;

        bool operator==(const Selection&) const = default;

        uint32_t packed() const {
            return uint32_t(bank) | (uint32_t(pattern) << 2) | (uint32_t(song) << 6) |
                (uint32_t(nextBank + 1) << 10) | (uint32_t(nextPattern + 1) << 13) | (uint32_t(songMode) << 18);
        }

        static Selection unpack(uint32_t value) {
            return {int(value & 3), int((value >> 2) & 15), int((value >> 6) & 15),
                int((value >> 10) & 7) - 1, int((value >> 13) & 31) - 1, ((value >> 18) & 1) != 0};
        }
    };
    static_assert(kNumBanks == 4 && kPatternsPerBank == 16 && kNumSongs == 16);

    struct PreparedProject {
        ProjectState state;
        Selection selection;
        uint32_t epoch = 0;
    };

    struct PatternSnapshot {
        PatternData pattern{};
        uint64_t acknowledgedEdit = 0;
        uint32_t epoch = 0;
    };
    struct AuxiliarySnapshot {
        Songs songs{};
        DeviceSettings settings{};
        uint32_t epoch = 0;
    };
    struct RenderEdit {
        uint64_t serial = 0;
        uint32_t epoch = 0;
        int bank = 0, pattern = 0, track = 0, step = 0;
        DrumSoupParamID parameter = DSParamMaxAddress;
        float value = 0;
        StepEvent event{};
    };
    struct ControlEvent {
        enum class Type { pad, midi, silence } type = Type::pad;
        RenderEvent midi{};
        uint64_t hostTime = 0;
        uint32_t epoch = 0;
        int instrument = 0;
        float velocity = 0;
        bool accent = false, color = false, record = false;
    };
    struct RecordHit {
        int instrument = 0;
        float velocity = 0;
        bool accent = false, color = false, erase = false;
    };

    struct Ramp {
        float from = 0, to = 0;
        int32_t duration = 0;
        uint64_t start = 0;
    };

public:
    DrumSoupEngine() {
        initDefaultParameters();
        loadFactoryPatterns(banks_, songs_);
        syncPatternParamsToAtomicsLocked();
        savedBanks_ = banks_;
        savedSongs_ = songs_;
        tomHiVoice_.isHigh = true;
        tomLowVoice_.isHigh = false;
        captureProjectLocked(initialRenderProject_.state);
        renderAux_ = {songs_, settings_, 0};
        reset(44100.0);
    }

    static float defaultParameterValue(DrumSoupParamID pid) {
        switch (pid) {
            // 1. Kick
            case DSParamKickDecay:        return 0.45f;
            case DSParamKickPitch:        return 0.38f;
            case DSParamKickLevel:        return 0.85f;
            case DSParamKickColor:        return 0.0f;
            case DSParamKickPunch:        return 0.42f;
            case DSParamKickSub:          return 0.35f;

            // 2. Snare 1
            case DSParamSnare1Decay:      return 0.42f;
            case DSParamSnare1ToneSnap:   return 0.50f;
            case DSParamSnare1Level:      return 0.80f;
            case DSParamSnare1Color:      return 0.0f;
            case DSParamSnare1Pitch:      return 0.50f;

            // 3. Snare 2
            case DSParamSnare2Decay:      return 0.45f;
            case DSParamSnare2Tone:       return 0.55f;
            case DSParamSnare2Level:      return 0.78f;
            case DSParamSnare2Color:      return 0.0f;
            case DSParamSnare2Pitch:      return 0.50f;

            // 4. Tom Hi (Independent)
            case DSParamTomHiPitch:       return 0.52f;
            case DSParamTomHiDecay:       return 0.42f;
            case DSParamTomHiSweep:       return 0.45f;
            case DSParamTomHiLevel:       return 0.78f;
            case DSParamTomHiColor:       return 0.0f;

            // 5. Tom Low (Independent)
            case DSParamTomLowPitch:      return 0.42f;
            case DSParamTomLowDecay:      return 0.48f;
            case DSParamTomLowSweep:      return 0.48f;
            case DSParamTomLowLevel:      return 0.78f;
            case DSParamTomLowColor:      return 0.0f;

            // 6. Cymbal (Independent)
            case DSParamCymDecay:         return 0.55f;
            case DSParamCymPitch:         return 0.50f;
            case DSParamCymTone:          return 0.55f;
            case DSParamCymLevel:         return 0.72f;
            case DSParamCymColor:         return 0.0f;

            // 7. Cowbell (Independent)
            case DSParamCowPitch:         return 0.50f;
            case DSParamCowDecay:         return 0.42f;
            case DSParamCowTone:          return 0.50f;
            case DSParamCowLevel:         return 0.72f;
            case DSParamCowColor:         return 0.0f;

            // 8. Closed Hat
            case DSParamClosedHatTone:    return 0.60f;
            case DSParamClosedHatDecay:   return 0.30f;
            case DSParamClosedHatMetal:   return 0.65f;
            case DSParamClosedHatLevel:   return 0.75f;
            case DSParamClosedHatColor:   return 0.0f;

            // 9. Open Hat
            case DSParamOpenHatTone:      return 0.60f;
            case DSParamOpenHatDecay:     return 0.50f;
            case DSParamOpenHatMetal:     return 0.68f;
            case DSParamOpenHatLevel:     return 0.72f;
            case DSParamOpenHatColor:     return 0.0f;

            // 10. FM Drum
            case DSParamFMModPitch:       return 0.40f;
            case DSParamFMAmount:         return 0.45f;
            case DSParamFMDecay:          return 0.45f;
            case DSParamFMCarrierPitch:   return 0.35f;
            case DSParamFMLevel:          return 0.78f;
            case DSParamFMColor:          return 0.0f;
            case DSParamFMFeedback:       return 0.0f;

            // Output & Metronome
            case DSParamMasterDistortion:   return 0.25f;
            case DSParamMasterDistortionOn: return 0.0f;
            case DSParamMasterLevel:        return 0.85f;
            case DSParamMetroVolume:        return 0.50f;
            case DSParamMetroOn:            return 0.0f;

            // Sequencer & Groove
            case DSParamTempoBPM:         return 120.0f;
            case DSParamGlobalSwing:      return 50.0f;
            case DSParamGlobalRandom:     return 0.0f;
            case DSParamTouchStripMode:   return 1.0f; // Roller
            case DSParamTouchStripSeg:    return 0.0f; // Off
            case DSParamActiveBank:       return 0.0f;
            case DSParamActivePattern:    return 0.0f;
            case DSParamActiveSong:       return 0.0f;
            case DSParamSongModeOn:       return 0.0f;
            case DSParamPolyrhythmOn:     return 0.0f;

            default:                      return 0.0f;
        }
    }

    static float sanitizeParameter(DrumSoupParamID id, float value) {
        if (!std::isfinite(value)) return defaultParameterValue(id);
        switch (id) {
            case DSParamTempoBPM: return std::clamp(value, 30.0f, 300.0f);
            case DSParamGlobalSwing: return std::clamp(value, 50.0f, 75.0f);
            case DSParamGlobalRandom: return std::clamp(value, 0.0f, 100.0f);
            case DSParamTouchStripSeg: return std::round(std::clamp(value, 0.0f, 4.0f));
            case DSParamActiveBank: return std::round(std::clamp(value, 0.0f, 3.0f));
            case DSParamActivePattern:
            case DSParamActiveSong: return std::round(std::clamp(value, 0.0f, 15.0f));
            default: return std::clamp(value, 0.0f, 1.0f);
        }
    }

    void captureProject(ProjectState& target) {
        std::lock_guard lock(stateMutex_);
        captureProjectLocked(target);
    }

    void captureCheckpoint(ProjectCheckpoint& checkpoint) {
        std::lock_guard lock(stateMutex_);
        captureProjectLocked(checkpoint.live);
        checkpoint.savedBanks = savedBanks_;
        checkpoint.savedSongs = savedSongs_;
    }

    void restoreProject(const ProjectState& project, bool updateSavedState) {
        std::lock_guard lock(stateMutex_);
        restoreProjectLocked(project);
        if (updateSavedState) {
            savedBanks_ = banks_;
            savedSongs_ = songs_;
        }
    }

    void restoreCheckpoint(const ProjectCheckpoint& checkpoint) {
        std::lock_guard lock(stateMutex_);
        restoreProjectLocked(checkpoint.live);
        savedBanks_ = checkpoint.savedBanks;
        savedSongs_ = checkpoint.savedSongs;
    }

private:
    void captureProjectLocked(ProjectState& target) const {
        target.banks = banks_;
        target.songs = songs_;
        target.settings = settings_;
        for (size_t i = 0; i < target.parameters.size(); ++i) {
            target.parameters[i] = getParameter(static_cast<DrumSoupParamID>(i));
        }
        const auto selection = controlSelection();
        target.parameters[DSParamActiveBank] = static_cast<float>(selection.bank);
        target.parameters[DSParamActivePattern] = static_cast<float>(selection.pattern);
        target.parameters[DSParamActiveSong] = static_cast<float>(selection.song);
        target.parameters[DSParamSongModeOn] = selection.songMode ? 1.0f : 0.0f;
    }

    void restoreProjectLocked(const ProjectState& project) {
        auto prepared = std::make_unique<PreparedProject>();
        banks_ = project.banks;
        songs_ = project.songs;
        settings_ = project.settings;
        ++controlEpoch_;
        controlRestoreEpoch_.store(controlEpoch_, std::memory_order_release);
        const Selection selection{
            static_cast<int>(project.parameters[DSParamActiveBank]),
            static_cast<int>(project.parameters[DSParamActivePattern]),
            static_cast<int>(project.parameters[DSParamActiveSong]),
            -1, -1, project.parameters[DSParamSongModeOn] >= 0.5f
        };
        selection_.store(tagged(controlEpoch_, selection.packed()), std::memory_order_release);
        for (size_t i = 0; i < project.parameters.size(); ++i) {
            params_[i].store(tagged(controlEpoch_, std::bit_cast<uint32_t>(project.parameters[i])), std::memory_order_release);
        }
        syncPatternParamsToAtomicsLocked();
        captureProjectLocked(prepared->state);
        prepared->selection = selection;
        prepared->epoch = controlEpoch_;
        pendingRestore_ = std::move(prepared);

    }

    void initDefaultParameters() {
        for (uint64_t i = 0; i < DSParamMaxAddress; ++i) {
            params_[i].store(tagged(0, std::bit_cast<uint32_t>(defaultParameterValue(static_cast<DrumSoupParamID>(i)))), std::memory_order_relaxed);
        }
        for (int i = 0; i < DSInstrumentCount; ++i) {
            heldRollerPads_[i].store(false, std::memory_order_relaxed);
            voiceLocks_[i].reset();
            padFlashCounters_[i].store(0, std::memory_order_relaxed);
            currentTrackStep_[i].store(0, std::memory_order_relaxed);
        }
    }

public:
    void reset(double sampleRate) {
        sampleRate_ = std::isfinite(sampleRate) && sampleRate >= 8000.0 && sampleRate <= 768000.0 ? sampleRate : 44100.0;
        dirtyVoices_.reset();
        fadeFrames_ = std::max(2, static_cast<int>(sampleRate_ * 0.0006));
        retriggerFades_.fill({});
        kickVoice_.reset();
        snare1Voice_.reset();
        snare2Voice_.reset();
        tomHiVoice_.reset();
        tomLowVoice_.reset();
        cymbalVoice_.reset();
        cowbellVoice_.reset();
        hiHatVoice_.reset();
        fmVoice_.reset();
        metroVoice_.reset();
        masterDistL_.reset();
        masterDistR_.reset();
        rng_.seed(0xD5001234u);
        clearScheduledTriggers();
        ramps_.fill({});
        rampIDs_.reset();
        hostWasPlaying_ = false;
        hostTempo_.store(0, std::memory_order_relaxed);
        internalRunning_ = false;
        externalMIDICount_ = 0;
        recordedHitCount_ = 0;
        effectivePlaying_.store(false, std::memory_order_relaxed);
        pendingPatternParameters_.reset();
        peakMeterMix_.store(0, std::memory_order_relaxed);
        resetPlaybackPosition();
    }

    double sampleRate() const { return sampleRate_; }

    // -----------------------------------------------------------------------
    // Parameters (Lock-Free Atomic for AUParameterTree & Sample-Accurate Automation)
    // -----------------------------------------------------------------------
    void setParameter(DrumSoupParamID pid, float value) {
        if (pid >= DSParamMaxAddress) return;
        value = sanitizeParameter(pid, value);
        switch (pid) {
            case DSParamActiveBank:
            case DSParamActivePattern:
            case DSParamActiveSong:
            case DSParamSongModeOn:
            case DSParamPolyrhythmOn:
            case DSParamGlobalSwing:
            case DSParamGlobalRandom:
            case DSParamTempoBPM:
                setControlParameter(pid, value);
                break;
            default:
                writeParameter(pid, value);
                break;
        }
    }

    float getParameter(DrumSoupParamID pid) const {
        size_t idx = static_cast<size_t>(pid);
        if (idx >= DSParamMaxAddress) return 0.0f;
        return parameterFromTag(params_[idx].load(std::memory_order_acquire));
    }

    // -----------------------------------------------------------------------
    // Transport & Live Performance Controls
    // -----------------------------------------------------------------------
    void setPlaying(bool play) {
        isPlaying_.store(play, std::memory_order_release);
    }

    void stop() {
        isRecording_.store(false, std::memory_order_relaxed);
        isPlaying_.store(false, std::memory_order_release);
        stopRequested_.store(true, std::memory_order_release);
    }

    void allNotesOff() {
        ControlEvent event;
        event.type = ControlEvent::Type::silence;
        if (!controlEvents_.push(event)) {
            forceSilence_.store(true, std::memory_order_release);
            reportDroppedEvents();
        }
    }

    void scheduleHostParameter(DrumSoupParamID id, float value) {
        if (id >= DSParamMaxAddress) return;
        value = sanitizeParameter(id, value);
        if (id < DSParamTempoBPM || id >= DSParamMuteKick || id == DSParamTouchStripMode || id == DSParamTouchStripSeg) {
            writeParameter(id, value);
        } else {
            RenderEvent event;
            event.parameter = id;
            event.value = value;
            sendMIDI(event);
        }
    }

    double hostTempo() const { return hostTempo_.load(std::memory_order_relaxed); }

    void sendMIDI(RenderEvent event, uint64_t hostTime = 0) {
        ControlEvent item;
        item.type = ControlEvent::Type::midi;
        item.midi = event;
        item.hostTime = hostTime;
        item.epoch = controlRestoreEpoch_.load(std::memory_order_acquire);
        enqueueControl(item);
    }

    void reportDroppedEvents() { droppedEvents_.fetch_add(1, std::memory_order_relaxed); }
    uint64_t droppedEvents() const { return droppedEvents_.load(std::memory_order_relaxed); }
    uint64_t projectRevision() const { return projectRevision_.load(std::memory_order_acquire); }

    void setRecording(bool rec) { isRecording_.store(rec, std::memory_order_relaxed); }
    bool isPlaying() const {
        return hostControlsTransport_.load(std::memory_order_relaxed)
            ? effectivePlaying_.load(std::memory_order_relaxed)
            : isPlaying_.load(std::memory_order_relaxed);
    }
    bool isRecording() const { return isRecording_.load(std::memory_order_relaxed); }

    void setLiveEraseHeld(bool held) { liveEraseHeld_.store(held, std::memory_order_relaxed); }

    void setPadHeld(int instrument, bool held) {
        if (instrument >= 0 && instrument < DSInstrumentCount) {
            heldRollerPads_[instrument].store(held, std::memory_order_relaxed);
        }
    }

    void triggerPad(int instrument, float velocity, bool accent, bool color, bool record = true) {
        if (instrument < 0 || instrument >= DSInstrumentCount || !std::isfinite(velocity)) return;
        ControlEvent event;
        event.instrument = instrument;
        event.velocity = std::clamp(velocity, 0.0f, 1.0f);
        event.accent = accent;
        event.color = color;
        event.record = record;
        enqueueControl(event);
    }

    void handleMIDINoteOn(uint8_t channel, uint8_t note, uint8_t velocity, int32_t sampleOffset) {
        RenderEvent event;
        event.type = RenderEventType::noteOn;
        event.channel = channel;
        event.note = note;
        event.velocity = velocity;
        event.sampleOffset = sampleOffset;
        sendMIDI(event);
    }

    int activeBank() const { return controlSelection().bank; }
    int activePattern() const { return controlSelection().pattern; }
    int pendingBank() const { return controlSelection().nextBank; }
    int pendingPattern() const { return controlSelection().nextPattern; }
    int activeSong() const { return controlSelection().song; }
    int currentSongStep() const { return currentSongStep_.load(std::memory_order_relaxed); }
    bool isSongMode() const { return controlSelection().songMode; }

    int currentMasterStep() const { return currentMasterStep_.load(std::memory_order_relaxed); }
    int currentTrackStep(int track) const {
        if (track < 0 || track >= DSInstrumentCount) return 0;
        return currentTrackStep_[track].load(std::memory_order_relaxed);
    }

    uint32_t padFlashCounter(int instrument) const {
        if (instrument < 0 || instrument >= DSInstrumentCount) return 0;
        return padFlashCounters_[instrument].load(std::memory_order_relaxed);
    }

    float peakMeterMix() const { return peakMeterMix_.load(std::memory_order_relaxed); }

    ControlMutex& stateMutex() { return stateMutex_; }
    const Banks& banks() const { return banks_; }
    const Songs& songs() const { return songs_; }
    const DeviceSettings& settings() const { return settings_; }

    PatternData& editPattern(int bank, int pattern) {
        dirtyPatterns_ |= uint64_t{1} << patternIndex(bank, pattern);
        return banks_[bank][pattern];
    }

    auto& editBank(int bank) {
        dirtyPatterns_ |= ((uint64_t{1} << kPatternsPerBank) - 1) << patternIndex(bank, 0);
        return banks_[bank];
    }

    Songs& editSongs() { auxiliaryDirty_ = true; return songs_; }
    DeviceSettings& editSettings() { auxiliaryDirty_ = true; return settings_; }

    DeviceSettings readSettings() {
        std::lock_guard lock(stateMutex_);
        return settings_;
    }

    PatternData& currentPatternMut() {
        const auto selection = controlSelection();
        return editPattern(selection.bank, selection.pattern);
    }

    const PatternData& currentPatternConst() const {
        const auto selection = controlSelection();
        return banks_[selection.bank][selection.pattern];
    }

    void saveCurrentPattern() {
        std::lock_guard lock(stateMutex_);
        const auto selection = controlSelection();
        savedBanks_[selection.bank][selection.pattern] = banks_[selection.bank][selection.pattern];
    }

    void saveCurrentBank() {
        std::lock_guard lock(stateMutex_);
        const int bank = controlSelection().bank;
        savedBanks_[bank] = banks_[bank];
    }

    void saveSongs() {
        std::lock_guard lock(stateMutex_);
        savedSongs_ = songs_;
    }

    void revertCurrentPattern() {
        std::lock_guard lock(stateMutex_);
        const auto selection = controlSelection();
        editPattern(selection.bank, selection.pattern) = savedBanks_[selection.bank][selection.pattern];
        syncPatternParamsToAtomicsLocked();
    }

    void revertCurrentBank() {
        std::lock_guard lock(stateMutex_);
        const int bank = controlSelection().bank;
        editBank(bank) = savedBanks_[bank];
        syncPatternParamsToAtomicsLocked();
    }

    void revertSongs() {
        std::lock_guard lock(stateMutex_);
        editSongs() = savedSongs_;
    }

    void syncPatternParamsToAtomics() {
        std::lock_guard lock(stateMutex_);
        syncPatternParamsToAtomicsLocked();
    }

    // -----------------------------------------------------------------------
    // REALTIME AUDIO RENDER BLOCK (100% Lock-Free / Non-Blocking!)
    // -----------------------------------------------------------------------
    void process(int32_t frameCount, const MultiOutBuffers& outs, const HostTransportInfo& host,
                 std::span<const RenderEvent> events = {}) {
        if (frameCount < 0) return;
        consumeSnapshots();
        captureRenderParameters();
        if (frameCount == 0) {
            applyControlEvents(host);
            applyTimedMIDI();
            for (const auto& event : events) if (event.sampleOffset <= 0) applyRenderEvent(event);
            flushPatternParameterEdits();
            return;
        }

        for (int b = 0; b < kNumOutputBuses; ++b) {
            if (outs.busEnabled[b]) {
                if (outs.left[b]) std::memset(outs.left[b], 0, sizeof(float) * static_cast<size_t>(frameCount));
                if (outs.right[b]) std::memset(outs.right[b], 0, sizeof(float) * static_cast<size_t>(frameCount));
            }
        }

        const auto& settings = renderAux_.settings;
        const bool useHostSync = settings.syncMode == DSSyncHost && host.valid;
        const bool hostRunning = useHostSync && host.isPlaying;
        const bool validBeat = host.beatValid && std::isfinite(host.currentBeat) && std::abs(host.currentBeat) < 1e10;
        const bool validTempo = useHostSync && host.tempoValid && std::isfinite(host.tempoBPM) && host.tempoBPM > 0;
        hostControlsTransport_.store(useHostSync, std::memory_order_relaxed);
        hostTempo_.store(validTempo ? host.tempoBPM : 0, std::memory_order_relaxed);
        effectivePlaying_.store(useHostSync ? hostRunning : isPlaying_.load(std::memory_order_relaxed), std::memory_order_relaxed);

        if (useHostSync) {
            // A half-sample tolerance allows host rounding without missing a loop or seek.
            const double tolerance = std::max(1e-8, (validTempo ? host.tempoBPM : 120.0) / (120.0 * sampleRate_));
            if (hostRunning && (!hostWasPlaying_ || host.discontinuity ||
                            (validBeat && std::abs(host.currentBeat - totalBeatsPlayed_) > tolerance))) {
                clearScheduledTriggers();
                resetPlaybackPosition();
                if (validBeat) syncClockToHostBeat(host.currentBeat);
                else triggerStepZeroOnStart_ = true;
            } else if (!hostRunning && hostWasPlaying_) {
                clearScheduledTriggers();
                isRecording_.store(false, std::memory_order_relaxed);
            }
        }
        hostWasPlaying_ = hostRunning;
        applyControlEvents(host);
        const bool running = useHostSync ? hostRunning : internalRunning_;

        size_t nextEvent = 0;
        float blockPeak = 0.0f;
        const auto metroDurBeats = beatsPerMetroClick(settings.metroDivision);
        for (int32_t s = 0; s < frameCount; ++s) {
            const bool ramping = rampIDs_.any();
            if (ramping) applyRamps();
            applyTimedMIDI();
            while (nextEvent < events.size() && events[nextEvent].sampleOffset <= s) {
                applyRenderEvent(events[nextEvent++]);
            }
            const auto& pattern = renderPattern();
            const double bpm = validTempo ? std::clamp(host.tempoBPM, 1.0, 1000.0) :
                (settings.globalBPM ? renderParameter(DSParamTempoBPM) : pattern.tempoBPM);
            const double beatsPerSample = bpm / (60.0 * sampleRate_);
            const double stepDurBeats = beatsPerStep(pattern.timeDivision);
            const double stepDurSamples = stepDurBeats / beatsPerSample;
            const int touchSeg = static_cast<int>(renderParameter(DSParamTouchStripSeg));
            const bool isRollerMode = renderParameter(DSParamTouchStripMode) >= 0.5f;
            const bool metroOn = renderParameter(DSParamMetroOn) >= 0.5f;
            const bool looperActive = !isRollerMode && touchSeg > 0 && running && !isRecording_.load(std::memory_order_relaxed);
            if (looperActive && !wasLooperActive_) {
                looperAnchorBeat_ = totalBeatsPlayed_;
                looperPhaseBeats_ = 0;
                looperMasterStep_ = currentMasterStep();
            }
            if (!looperActive && wasLooperActive_) {
                clearScheduledTriggers();
                syncClockToHostBeat(totalBeatsPlayed_);
            }
            wasLooperActive_ = looperActive;
            if (running) {
                double prevBeats = totalBeatsPlayed_;
                totalBeatsPlayed_ += beatsPerSample;

            // Metronome click scheduling
                if (metroOn) {
                    int64_t prevMetroIdx = static_cast<int64_t>(std::floor(prevBeats / metroDurBeats));
                    int64_t curMetroIdx  = static_cast<int64_t>(std::floor(totalBeatsPlayed_ / metroDurBeats));
                    if (triggerStepZeroOnStart_ || curMetroIdx > prevMetroIdx) {
                        bool downbeat = (curMetroIdx % 4 == 0);
                        metroVoice_.trigger(downbeat, sampleRate_);
                    }
                }

                // Roller live/record trigger handling
                if (isRollerMode && touchSeg > 0) {
                    double rollDur = touchStripIntervalBeats(touchSeg);
                    int64_t prevRollIdx = static_cast<int64_t>(std::floor(prevBeats / rollDur));
                    int64_t curRollIdx  = static_cast<int64_t>(std::floor(totalBeatsPlayed_ / rollDur));
                    if (curRollIdx > prevRollIdx) {
                        VoiceParams vp = captureBaseVoiceParams();
                        for (int inst = 0; inst < DSInstrumentCount; ++inst) {
                            if (heldRollerPads_[inst].load(std::memory_order_relaxed) && isTrackAudible(inst)) {
                                triggerVoiceInternal(inst, 0.85f, false, false, vp, {});
                                if (isRecording_.load(std::memory_order_relaxed)) {
                                    queueRecordedHit(inst, 0.85f, false, false);
                                }
                            }
                        }
                    }
                }

                // Step boundary detection (supports Looper slice repeat while keeping true song beat!)
                double effectiveBeatPrev = prevBeats;
                double effectiveBeatCur  = totalBeatsPlayed_;
                bool fireStep = false;

                if (looperActive) {
                    double loopLenBeats = touchStripIntervalBeats(touchSeg);
                    double prevLoopPos = looperPhaseBeats_;
                    looperPhaseBeats_ += beatsPerSample;
                    if (looperPhaseBeats_ >= loopLenBeats) {
                        looperPhaseBeats_ -= loopLenBeats;
                    }
                    double wrappedPrev = looperAnchorBeat_ + prevLoopPos;
                    double wrappedCur  = looperAnchorBeat_ + looperPhaseBeats_;
                    int64_t pIdx = static_cast<int64_t>(std::floor(wrappedPrev / stepDurBeats));
                    int64_t cIdx = static_cast<int64_t>(std::floor(wrappedCur / stepDurBeats));
                    if (cIdx != pIdx) {
                        fireStep = true;
                        const int count = std::max(1, static_cast<int>(std::ceil(loopLenBeats / stepDurBeats)));
                        masterStepCounter_ = (looperMasterStep_ + static_cast<int>(cIdx - std::floor(looperAnchorBeat_ / stepDurBeats)) % count)
                            % pattern.masterLength();
                    }
                } else {
                    int64_t prevStepIdx = static_cast<int64_t>(std::floor(effectiveBeatPrev / stepDurBeats));
                    int64_t curStepIdx  = static_cast<int64_t>(std::floor(effectiveBeatCur / stepDurBeats));
                    if (triggerStepZeroOnStart_ || curStepIdx > prevStepIdx) {
                        fireStep = true;
                        triggerStepZeroOnStart_ = false;
                    }
                }

                if (fireStep) {
                    advanceAndScheduleStep(stepDurSamples, isRollerMode && touchSeg > 0);
                }
                if (!looperActive && std::floor(prevBeats / stepDurBeats - 0.5) <
                    std::floor(totalBeatsPlayed_ / stepDurBeats - 0.5)) {
                    prepareEarlyHits(stepDurSamples, isRollerMode && touchSeg > 0);
                }
            }

            // Dispatch any sample-accurate scheduled triggers (MIDI, Swing, Shift Timing, Step Repeats)
            // The sequencer has crossed any boundary at this sample. MIDI on the
            // boundary belongs to the new step even when it arrived first.
            flushRecordedHits();
            while (scheduledCount_ > 0 && scheduled_[0].sampleOffset <= renderSample_) {
                std::pop_heap(scheduled_.begin(), scheduled_.begin() + scheduledCount_, triggerLater);
                const auto& trigger = scheduled_[--scheduledCount_];
                VoiceParams vp = captureBaseVoiceParams();
                ParameterMask locks;
                for (uint8_t k = 0; k < trigger.plockCount; ++k) {
                    const auto& lock = trigger.plocks[k];
                    if (lock.isValid()) {
                        vp.values[lock.paramID] = lock.value;
                        locks.set(lock.paramID);
                    }
                }
                triggerVoiceInternal(trigger.instrument, trigger.velocity, trigger.accent, trigger.color, vp, locks);
            }

            if (dirtyVoices_.any()) updateVoiceParameters();

            // Process all 10 analog voices
            float vKick   = retriggerFades_[DSInstrumentKick].apply(kickVoice_.process(sampleRate_));
            float vSnare1 = retriggerFades_[DSInstrumentSnare1].apply(snare1Voice_.process(sampleRate_));
            float vSnare2 = retriggerFades_[DSInstrumentSnare2].apply(snare2Voice_.process(sampleRate_));
            float vTomHi  = retriggerFades_[DSInstrumentTomHi].apply(tomHiVoice_.process(sampleRate_));
            float vTomLow = retriggerFades_[DSInstrumentTomLow].apply(tomLowVoice_.process(sampleRate_));
            float vCymbal = retriggerFades_[DSInstrumentCymbal].apply(cymbalVoice_.process(sampleRate_));
            float vCowbell = retriggerFades_[DSInstrumentCowbell].apply(cowbellVoice_.process(sampleRate_));
            float vHats   = retriggerFades_[DSInstrumentClosedHat].apply(hiHatVoice_.process(sampleRate_));
            float vFM     = retriggerFades_[DSInstrumentFM].apply(fmVoice_.process(sampleRate_));
            float vMetro  = metroOn ? metroVoice_.process(renderParameter(DSParamMetroVolume)) : 0.0f;

            // Multi-Out Bus Routing (10 Stereo Buses)
            // Classic Mode: Bus 1=Kick, Bus 2=Snares (1+2), Bus 8=Hi-Hats (CH+OH), Bus 9=FM (Toms/Cym/Cow remain in Mix)
            // Extended Mode: Every voice isolated on its own bus (Bus 1..9), with CH+OH sharing Bus 8 for authentic Choke!
            const bool extended      = settings.multiOutExtendedMode;
            const bool removeFromMix = settings.removeMultiOutFromMix;

            const bool kickOutActive    = outs.busEnabled[1] && outs.left[1] != nullptr;
            const bool snare1OutActive  = outs.busEnabled[2] && outs.left[2] != nullptr;
            const bool snare2OutActive  = extended && outs.busEnabled[3] && outs.left[3] != nullptr;
            const bool tomHiOutActive   = extended && outs.busEnabled[4] && outs.left[4] != nullptr;
            const bool tomLowOutActive  = extended && outs.busEnabled[5] && outs.left[5] != nullptr;
            const bool cymbalOutActive  = extended && outs.busEnabled[6] && outs.left[6] != nullptr;
            const bool cowbellOutActive = extended && outs.busEnabled[7] && outs.left[7] != nullptr;
            const bool hatsOutActive    = outs.busEnabled[8] && outs.left[8] != nullptr;
            const bool fmOutActive      = outs.busEnabled[9] && outs.left[9] != nullptr;

            auto writeMonoBus = [&](int busIdx, float sample) {
                outs.left[busIdx][s] = sample;
                if (outs.right[busIdx]) outs.right[busIdx][s] = sample;
            };

            if (kickOutActive) writeMonoBus(1, vKick);

            bool snare2RoutedOut = false;
            if (extended) {
                if (snare1OutActive) writeMonoBus(2, vSnare1);
                if (snare2OutActive) {
                    writeMonoBus(3, vSnare2);
                    snare2RoutedOut = true;
                }
            } else {
                // Classic Hardware Homage: Bus 2 carries both Snare 1 + Snare 2
                if (snare1OutActive) {
                    writeMonoBus(2, vSnare1 + vSnare2);
                    snare2RoutedOut = true;
                }
            }

            if (tomHiOutActive)   writeMonoBus(4, vTomHi);
            if (tomLowOutActive)  writeMonoBus(5, vTomLow);
            if (cymbalOutActive)  writeMonoBus(6, vCymbal);
            if (cowbellOutActive) writeMonoBus(7, vCowbell);
            if (hatsOutActive)    writeMonoBus(8, vHats);
            if (fmOutActive)      writeMonoBus(9, vFM);

            // Main Mix Bus 0 (subtle stereo width; routed voices removed when removeMultiOutFromMix is On)
            float mixL = 0.0f;
            float mixR = 0.0f;

            if (!(kickOutActive && removeFromMix)) {
                mixL += vKick;
                mixR += vKick;
            }
            if (!(snare1OutActive && removeFromMix)) {
                mixL += vSnare1;
                mixR += vSnare1;
            }
            if (!(snare2RoutedOut && removeFromMix)) {
                mixL += vSnare2 * 0.96f;
                mixR += vSnare2 * 1.04f;
            }
            if (!(tomHiOutActive && removeFromMix)) {
                mixL += vTomHi * 1.06f;
                mixR += vTomHi * 0.94f;
            }
            if (!(tomLowOutActive && removeFromMix)) {
                mixL += vTomLow * 0.94f;
                mixR += vTomLow * 1.06f;
            }
            if (!(cymbalOutActive && removeFromMix)) {
                mixL += vCymbal * 1.05f;
                mixR += vCymbal * 0.95f;
            }
            if (!(cowbellOutActive && removeFromMix)) {
                mixL += vCowbell * 0.95f;
                mixR += vCowbell * 1.05f;
            }
            if (!(hatsOutActive && removeFromMix)) {
                mixL += vHats * 0.96f;
                mixR += vHats * 1.04f;
            }
            if (!(fmOutActive && removeFromMix)) {
                mixL += vFM;
                mixR += vFM;
            }

            // Master Output Circuit: Distortion (only on Main Mix!) + Master Level
            const float effDistAmt = distAmountLocked_ ? plockDistAmount_ : renderParameter(DSParamMasterDistortion);
            const bool effDistOn = distOnLocked_ ? plockDistOn_ : renderParameter(DSParamMasterDistortionOn) >= 0.5f;
            const float masterLevel = renderParameter(DSParamMasterLevel);

            float outL = masterDistL_.process(mixL, effDistAmt, effDistOn, sampleRate_) * masterLevel + vMetro;
            float outR = masterDistR_.process(mixR, effDistAmt, effDistOn, sampleRate_) * masterLevel + vMetro;

            // Final safety limiter
            outL = std::clamp(outL, -1.0f, 1.0f);
            outR = std::clamp(outR, -1.0f, 1.0f);

            if (outs.busEnabled[0]) {
                if (outs.left[0])  outs.left[0][s]  = outL;
                if (outs.right[0]) outs.right[0][s] = outR;
            }

            float pk = std::max(std::fabs(outL), std::fabs(outR));
            if (pk > blockPeak) blockPeak = pk;
            ++renderSample_;
        }

        flushPatternParameterEdits();
        // Keep meter decay in the DSP time domain, independent of host block size and editor lifetime.
        const float previousPeak = peakMeterMix_.load(std::memory_order_relaxed);
        const float decay = static_cast<float>(std::exp(-frameCount / (sampleRate_ * 0.15)));
        peakMeterMix_.store(std::max(blockPeak, previousPeak * decay), std::memory_order_relaxed);
    }

private:
    static constexpr int patternIndex(int bank, int pattern) { return bank * kPatternsPerBank + pattern; }

    static uint64_t tagged(uint32_t epoch, uint32_t value) {
        return (uint64_t(epoch) << 32) | value;
    }

    static uint32_t tagEpoch(uint64_t taggedValue) { return static_cast<uint32_t>(taggedValue >> 32); }

    static float parameterFromTag(uint64_t taggedValue) {
        return std::bit_cast<float>(static_cast<uint32_t>(taggedValue));
    }

    void writeParameter(DrumSoupParamID id, float value) {
        auto current = params_[id].load(std::memory_order_relaxed);
        for (int attempt = 0; attempt < 8; ++attempt) {
            if (params_[id].compare_exchange_weak(current, tagged(tagEpoch(current), std::bit_cast<uint32_t>(value)),
                                                  std::memory_order_release, std::memory_order_relaxed)) return;
        }
        reportDroppedEvents();
    }

    void writeRenderParameter(DrumSoupParamID id, float value) {
        if (renderValues_[id] != value) markVoiceParameterChanged(id);
        renderValues_[id] = value;
        auto current = params_[id].load(std::memory_order_relaxed);
        if (tagEpoch(current) == renderAux_.epoch) {
            params_[id].compare_exchange_strong(current, tagged(renderAux_.epoch, std::bit_cast<uint32_t>(value)),
                                                std::memory_order_release, std::memory_order_relaxed);
        }
    }

    float renderParameter(DrumSoupParamID id) const { return renderValues_[id]; }

    Selection controlSelection() const {
        return Selection::unpack(static_cast<uint32_t>(selection_.load(std::memory_order_acquire)));
    }

    void changeRenderSelection(Selection next) {
        const uint64_t taggedSelection = tagged(renderAux_.epoch, next.packed());
        if (taggedSelection != lastRenderSelection_) {
            selection_.compare_exchange_strong(lastRenderSelection_, taggedSelection, std::memory_order_release, std::memory_order_relaxed);
        }
        lastRenderSelection_ = taggedSelection;
        renderSelection_ = next;
    }

    void captureRenderParameters() {
        const auto expected = renderAux_.epoch;
        if (controlRestoreEpoch_.load(std::memory_order_acquire) != expected) return;
        const auto selection = selection_.load(std::memory_order_acquire);
        if (tagEpoch(selection) != expected) return;
        std::array<float, DSParamMaxAddress> values{};
        for (size_t i = 0; i < values.size(); ++i) {
            const auto param = params_[i].load(std::memory_order_acquire);
            if (tagEpoch(param) != expected) return;
            values[i] = parameterFromTag(param);
        }
        if (controlRestoreEpoch_.load(std::memory_order_acquire) != expected) return;
        lastRenderSelection_ = selection;
        renderSelection_ = Selection::unpack(static_cast<uint32_t>(selection));
        for (size_t id = DSParamKickDecay; id <= DSParamFMFeedback; ++id) {
            if (values[id] != renderValues_[id]) markVoiceParameterChanged(id);
        }
        renderValues_ = values;
    }

    PatternData& renderPattern() {
        return renderProject_->state.banks[renderSelection_.bank][renderSelection_.pattern];
    }

    void publishEdits() {
        if (pendingRestore_) {
            restoreMailbox_.publish(std::move(pendingRestore_));
            projectRevision_.fetch_add(1, std::memory_order_release);
            return;
        }
        if (dirtyPatterns_ == 0 && !auxiliaryDirty_) return;
        uint64_t changed = dirtyPatterns_;
        while (dirtyPatterns_ != 0) {
            int index = std::countr_zero(dirtyPatterns_);
            dirtyPatterns_ &= dirtyPatterns_ - 1;
            const auto& pattern = banks_[index / kPatternsPerBank][index % kPatternsPerBank];
            publishPattern(index, pattern);
        }
        publishedPatterns_.fetch_or(changed, std::memory_order_release);
        if (auxiliaryDirty_) {
            auxiliaryMailbox_.publish(AuxiliarySnapshot{songs_, settings_, controlEpoch_});
            auxiliaryDirty_ = false;
        }
        projectRevision_.fetch_add(1, std::memory_order_release);
    }

    void publishPattern(int index, const PatternData& pattern) {
        patternStaging_.pattern = pattern;
        patternStaging_.acknowledgedEdit = acknowledgedEdit_;
        patternStaging_.epoch = controlEpoch_;
        patternMailboxes_[index].publish(patternStaging_);
    }

    void drainRenderEdits() {
        RenderEdit edit;
        while (renderEdits_.pop(edit)) {
            acknowledgedEdit_ = edit.serial;
            if (edit.epoch != controlEpoch_) continue;
            applyEdit(banks_[edit.bank][edit.pattern], edit);
        }
    }

    void consumeRestore() {
        if (auto* snapshot = restoreMailbox_.consume()) {
            renderProject_ = snapshot->get();
            renderAux_ = {renderProject_->state.songs, renderProject_->state.settings, renderProject_->epoch};
            renderValues_ = renderProject_->state.parameters;
            renderSelection_ = renderProject_->selection;
            lastRenderSelection_ = tagged(renderAux_.epoch, renderSelection_.packed());
            resetVoices();
            resetPlaybackPosition();
            hostWasPlaying_ = false;
            ramps_.fill({});
            rampIDs_.reset();
        }
    }

    void consumeSnapshots() {
        consumeRestore();
        if (const auto* snapshot = auxiliaryMailbox_.consume()) {
            if (snapshot->epoch > renderAux_.epoch) consumeRestore();
            if (snapshot->epoch == renderAux_.epoch) renderAux_ = *snapshot;
        }
        uint64_t changed = publishedPatterns_.exchange(0, std::memory_order_acq_rel);
        while (changed != 0) {
            int index = std::countr_zero(changed);
            changed &= changed - 1;
            const auto* update = patternMailboxes_[index].consume();
            if (!update) continue;
            if (update->epoch > renderAux_.epoch) consumeRestore();
            if (update->epoch != renderAux_.epoch) continue;
            auto& pattern = renderProject_->state.banks[index / kPatternsPerBank][index % kPatternsPerBank];
            pattern = update->pattern;
            const uint64_t firstAvailable = renderEditSerial_ > editHistory_.size() ?
                renderEditSerial_ - editHistory_.size() + 1 : 1;
            for (uint64_t serial = std::max(firstAvailable, update->acknowledgedEdit + 1); serial <= renderEditSerial_; ++serial) {
                const auto& edit = editHistory_[serial % editHistory_.size()];
                if (edit.epoch == update->epoch && patternIndex(edit.bank, edit.pattern) == index) applyEdit(pattern, edit);
            }
        }
    }

    static void applyEdit(PatternData& pattern, const RenderEdit& edit) {
        switch (edit.parameter) {
            case DSParamPolyrhythmOn: pattern.polyrhythm = edit.value >= 0.5f; break;
            case DSParamGlobalSwing: pattern.swing = edit.value; break;
            case DSParamGlobalRandom: pattern.random = edit.value; break;
            case DSParamTempoBPM: pattern.tempoBPM = edit.value; break;
            default: pattern.tracks[edit.track].steps[edit.step] = edit.event; break;
        }
    }

    void reportRenderEdit(RenderEdit edit) {
        edit.serial = ++renderEditSerial_;
        edit.epoch = renderAux_.epoch;
        edit.bank = renderSelection_.bank;
        edit.pattern = renderSelection_.pattern;
        editHistory_[edit.serial % editHistory_.size()] = edit;
        if (!renderEdits_.push(edit)) droppedEvents_.fetch_add(1, std::memory_order_relaxed);
        projectRevision_.fetch_add(1, std::memory_order_release);
    }

    static Selection updatedSelection(Selection selection, DrumSoupParamID id, float value,
                                      const DeviceSettings& settings, bool running) {
        const int index = static_cast<int>(value);
        const bool wait = running && settings.waitToLoadPattern;
        if (id == DSParamActiveBank) {
            if (wait && !settings.nextBankImmediate) {
                selection.nextBank = index == selection.bank ? -1 : index;
            } else {
                selection.bank = index;
                selection.nextBank = -1;
            }
        } else if (id == DSParamActivePattern) {
            if (wait) {
                selection.nextPattern = index == selection.pattern && selection.nextBank < 0 ? -1 : index;
            } else {
                if (selection.nextBank >= 0) selection.bank = selection.nextBank;
                selection.pattern = index;
                selection.nextBank = -1;
                selection.nextPattern = -1;
            }
        } else if (id == DSParamActiveSong) {
            selection.song = index;
        } else if (id == DSParamSongModeOn) {
            selection.songMode = value >= 0.5f;
        }
        return selection;
    }

    void setControlParameter(DrumSoupParamID id, float value) {
        std::lock_guard lock(stateMutex_);
        writeParameter(id, value);
        if (id == DSParamTempoBPM && settings_.globalBPM) return;
        if (id == DSParamPolyrhythmOn || id == DSParamGlobalSwing || id == DSParamGlobalRandom || id == DSParamTempoBPM) {
            RenderEdit edit;
            edit.parameter = id;
            edit.value = value;
            applyEdit(currentPatternMut(), edit);
        } else {
            auto current = selection_.load(std::memory_order_acquire);
            for (int attempt = 0; attempt < 8; ++attempt) {
                const auto original = Selection::unpack(static_cast<uint32_t>(current));
                const auto next = updatedSelection(original, id, value, settings_, isPlaying());
                if (selection_.compare_exchange_weak(current, tagged(controlEpoch_, next.packed()),
                                                    std::memory_order_release, std::memory_order_acquire)) {
                    if (original.bank != next.bank || original.pattern != next.pattern) syncPatternParamsToAtomicsLocked();
                    return;
                }
            }
            reportDroppedEvents();
        }
    }

    void setRenderParameter(DrumSoupParamID id, float value) {
        if (id >= DSParamMaxAddress) return;
        value = sanitizeParameter(id, value);
        const float previous = renderParameter(id);
        writeRenderParameter(id, value);
        if (id == DSParamPolyrhythmOn || id == DSParamGlobalSwing || id == DSParamGlobalRandom ||
            (id == DSParamTempoBPM && !renderAux_.settings.globalBPM)) {
            if (value != previous) {
                RenderEdit edit;
                edit.parameter = id;
                edit.value = value;
                applyEdit(renderPattern(), edit);
                if (id == DSParamPolyrhythmOn) reportRenderEdit(edit);
                else pendingPatternParameters_.set(id - DSParamTempoBPM);
            }
        } else if (id >= DSParamActiveBank && id <= DSParamSongModeOn) {
            flushPatternParameterEdits();
            const auto previousSelection = renderSelection_;
            changeRenderSelection(updatedSelection(renderSelection_, id, value, renderAux_.settings,
                                                   effectivePlaying_.load(std::memory_order_relaxed)));
            if (previousSelection.bank != renderSelection_.bank || previousSelection.pattern != renderSelection_.pattern) {
                syncRenderPatternParams();
            }
        }
    }

    void flushPatternParameterEdits() {
        for (size_t i = 0; i < pendingPatternParameters_.size(); ++i) {
            if (!pendingPatternParameters_[i]) continue;
            RenderEdit edit;
            edit.parameter = static_cast<DrumSoupParamID>(DSParamTempoBPM + i);
            edit.value = renderParameter(edit.parameter);
            reportRenderEdit(edit);
        }
        pendingPatternParameters_.reset();
    }

    void enqueueControl(const ControlEvent& event) {
        if (!controlEvents_.push(event)) droppedEvents_.fetch_add(1, std::memory_order_relaxed);
    }

    struct TimedMIDI {
        uint64_t frame = 0, sequence = 0;
        RenderEvent event{};
    };

    static bool midiLater(const TimedMIDI& left, const TimedMIDI& right) {
        return left.frame == right.frame ? left.sequence > right.sequence : left.frame > right.frame;
    }

    void queueTimedMIDI(const ControlEvent& event, const HostTransportInfo& host) {
        int32_t offset = std::max(0, event.midi.sampleOffset);
        if (host.audioHostTime != 0 && event.hostTime > host.audioHostTime) {
            double frames = (event.hostTime - host.audioHostTime) * host.secondsPerHostTick * sampleRate_;
            offset = static_cast<int32_t>(std::llround(std::clamp(frames, 0.0, sampleRate_ * 10)));
        }
        if (externalMIDICount_ == externalMIDI_.size()) {
            reportDroppedEvents();
            return;
        }
        externalMIDI_[externalMIDICount_++] = {renderSample_ + offset, midiSequence_++, event.midi};
        std::push_heap(externalMIDI_.begin(), externalMIDI_.begin() + externalMIDICount_, midiLater);
    }

    void applyTimedMIDI() {
        while (externalMIDICount_ != 0 && externalMIDI_[0].frame <= renderSample_) {
            std::pop_heap(externalMIDI_.begin(), externalMIDI_.begin() + externalMIDICount_, midiLater);
            applyRenderEvent(externalMIDI_[--externalMIDICount_].event);
        }
    }

    void applyControlEvents(const HostTransportInfo& host) {
        const bool forcedStop = stopRequested_.exchange(false, std::memory_order_acquire);
        const bool internalRequested = isPlaying_.load(std::memory_order_acquire);
        const bool hostControls = hostControlsTransport_.load(std::memory_order_relaxed);
        if (forcedStop || (internalRequested != internalRunning_ && !hostControls)) {
            if (!hostControls && (forcedStop || renderAux_.settings.pauseMode == DSPauseFromBeginning)) resetPlaybackPosition();
            if (forcedStop || !internalRequested || renderAux_.settings.pauseMode == DSPauseFromBeginning) clearScheduledTriggers();
            if (internalRequested && totalBeatsPlayed_ == 0) triggerStepZeroOnStart_ = true;
        }
        internalRunning_ = internalRequested;

        auto ready = [&](const ControlEvent& event) {
            return event.type != ControlEvent::Type::midi || event.midi.type != RenderEventType::parameter ||
                event.epoch <= renderAux_.epoch;
        };
        ControlEvent event;
        for (int i = 0; i < 256 && controlEvents_.popIf(event, ready); ++i) {
            switch (event.type) {
                case ControlEvent::Type::pad: renderPad(event); break;
                case ControlEvent::Type::midi:
                    if (event.midi.type == RenderEventType::parameter) {
                        if (event.epoch == renderAux_.epoch) applyRenderEvent(event.midi);
                    } else {
                        queueTimedMIDI(event, host);
                    }
                    break;
                case ControlEvent::Type::silence:
                    resetVoices();
                    externalMIDICount_ = 0;
                    break;
            }
        }
        if (forceSilence_.exchange(false, std::memory_order_acquire)) {
            resetVoices();
            externalMIDICount_ = 0;
        }
    }

    void resetVoices() {
        kickVoice_.reset();
        snare1Voice_.reset();
        snare2Voice_.reset();
        tomHiVoice_.reset();
        tomLowVoice_.reset();
        cymbalVoice_.reset();
        cowbellVoice_.reset();
        hiHatVoice_.reset();
        fmVoice_.reset();
        metroVoice_.reset();
        clearScheduledTriggers();
        for (auto& mask : voiceLocks_) mask.reset();
        retriggerFades_.fill({});
    }

    void renderPad(const ControlEvent& event) {
        const auto& settings = renderAux_.settings;
        const bool accent = event.accent || event.velocity * 127.0f >= settings.accentVelocityThreshold;
        const bool recording = isRecording_.load(std::memory_order_relaxed);
        if (recording && liveEraseHeld_.load(std::memory_order_relaxed)) {
            queueRecordedHit(event.instrument, event.velocity, accent, event.color, true);
            return;
        }
        if (event.record && recording && (internalRunning_ || hostWasPlaying_)) {
            queueRecordedHit(event.instrument, event.velocity, accent, event.color);
        }
        // Physical/UI pads deliberately audition even when their sequencer track is muted.
        if (settings.localControl) triggerVoiceInternal(event.instrument, event.velocity, accent, event.color, captureBaseVoiceParams(), {});
    }

    void renderMIDI(const RenderEvent& event, int32_t offset = 0) {
        const auto& settings = renderAux_.settings;
        if (event.note > 127 || event.velocity > 127 ||
            (settings.midiChannel != 0 && event.channel + 1 != settings.midiChannel)) return;
        if (event.type == RenderEventType::controlChange) {
            if (event.note == 120 || event.note == 123) resetVoices();
            if (event.note == 9) setRenderParameter(DSParamTouchStripSeg, event.velocity / 25);
            return;
        }
        if (event.velocity == 0) return;
        for (int instrument = 0; instrument < DSInstrumentCount; ++instrument) {
            const bool normal = settings.drumMapNormal[instrument] == event.note;
            const bool color = !normal && settings.drumMapColor[instrument] == event.note;
            if (!normal && !color) continue;
            float velocity = event.velocity / 127.0f;
            bool accent = event.velocity >= settings.accentVelocityThreshold;
            if (isRecording_.load(std::memory_order_relaxed) && (internalRunning_ || hostWasPlaying_)) {
                queueRecordedHit(instrument, velocity, accent, color);
            }
            if (isTrackAudible(instrument)) scheduleTrigger(offset, instrument, velocity, accent, color, nullptr, 0);
            break;
        }
    }

    void applyRenderEvent(const RenderEvent& event) {
        switch (event.type) {
            case RenderEventType::parameter:
                if (event.parameter >= DSParamMaxAddress) break;
                if (event.rampFrames > 0) {
                    ramps_[event.parameter] = {renderParameter(event.parameter), sanitizeParameter(event.parameter, event.value), event.rampFrames, renderSample_};
                    rampIDs_.set(event.parameter);
                } else {
                    rampIDs_.reset(event.parameter);
                    setRenderParameter(event.parameter, event.value);
                }
                break;
            case RenderEventType::noteOn:
            case RenderEventType::controlChange: renderMIDI(event); break;
            case RenderEventType::allNotesOff: resetVoices(); break;
        }
    }

    void applyRamps() {
        for (size_t i = 0; i < ramps_.size(); ++i) {
            if (!rampIDs_[i]) continue;
            auto& ramp = ramps_[i];
            const auto elapsed = std::min<uint64_t>(renderSample_ - ramp.start, ramp.duration);
            setRenderParameter(static_cast<DrumSoupParamID>(i), std::lerp(ramp.from, ramp.to, static_cast<float>(elapsed) / ramp.duration));
            if (elapsed == static_cast<uint64_t>(ramp.duration)) rampIDs_.reset(i);
        }
    }

    VoiceParams captureBaseVoiceParams() const {
        VoiceParams vp;
        for (size_t i = 0; i < DSParamMaxAddress; ++i) {
            vp.values[i] = renderValues_[i];
        }
        return vp;
    }

    void markVoiceParameterChanged(size_t id) {
        if (id > DSParamFMFeedback) return;
        static constexpr std::array firstParameter{
            DSParamKickDecay, DSParamSnare1Decay, DSParamSnare2Decay, DSParamTomHiPitch, DSParamTomLowPitch,
            DSParamCymDecay, DSParamCowPitch, DSParamClosedHatTone, DSParamOpenHatTone, DSParamFMModPitch
        };
        // Closed Hat Tone is the common filter control for both hats.
        if (id == DSParamClosedHatTone) dirtyVoices_.set(DSInstrumentOpenHat);
        const auto boundary = std::upper_bound(firstParameter.begin(), firstParameter.end(), id);
        dirtyVoices_.set(static_cast<size_t>(boundary - firstParameter.begin() - 1));
    }

    void updateVoiceParameters() {
        const VoiceParams base = captureBaseVoiceParams();
        auto update = [&](auto& voice, int instrument) {
            if (!voice.active || !dirtyVoices_[instrument]) return;
            if (voiceLocks_[instrument].none()) {
                voice.updateLiveParams(base, sampleRate_);
                return;
            }
            VoiceParams params = base;
            for (size_t i = 0; i < DSParamMaxAddress; ++i) {
                if (voiceLocks_[instrument][i]) params.values[i] = lockedValues_[instrument].values[i];
            }
            voice.updateLiveParams(params, sampleRate_);
        };
        update(kickVoice_, DSInstrumentKick);
        update(snare1Voice_, DSInstrumentSnare1);
        update(snare2Voice_, DSInstrumentSnare2);
        update(tomHiVoice_, DSInstrumentTomHi);
        update(tomLowVoice_, DSInstrumentTomLow);
        update(cymbalVoice_, DSInstrumentCymbal);
        update(cowbellVoice_, DSInstrumentCowbell);
        update(hiHatVoice_, activeHat_);
        update(fmVoice_, DSInstrumentFM);
        dirtyVoices_.reset();
    }

    bool isTrackAudible(int inst) const {
        bool anySolo = false;
        for (int i = 0; i < DSInstrumentCount; ++i) {
            if (renderValues_[DSParamSoloKick + i] >= 0.5f) {
                anySolo = true;
                break;
            }
        }
        if (anySolo) {
            return renderValues_[DSParamSoloKick + inst] >= 0.5f;
        }
        return renderValues_[DSParamMuteKick + inst] < 0.5f;
    }

    void triggerVoiceInternal(int inst, float vel, bool isAccent, bool isColor, const VoiceParams& vp, const ParameterMask& locks) {
        if (inst < 0 || inst >= DSInstrumentCount) return;
        voiceLocks_[inst] = locks;
        lockedValues_[inst] = vp;
        if (locks[DSParamMasterDistortion]) {
            distAmountLocked_ = true;
            plockDistAmount_ = vp.get(DSParamMasterDistortion);
        }
        if (locks[DSParamMasterDistortionOn]) {
            distOnLocked_ = true;
            plockDistOn_ = vp.get(DSParamMasterDistortionOn) >= 0.5f;
        }
        const bool hat = inst == DSInstrumentClosedHat || inst == DSInstrumentOpenHat;
        if (hat) activeHat_ = inst;
        retriggerFades_[hat ? DSInstrumentClosedHat : inst].begin(fadeFrames_);
        padFlashCounters_[inst].fetch_add(1, std::memory_order_relaxed);

        switch (inst) {
            case DSInstrumentKick:
                kickVoice_.trigger(vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentSnare1:
                snare1Voice_.trigger(vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentSnare2:
                snare2Voice_.trigger(vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentTomHi:
                tomHiVoice_.trigger(vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentTomLow:
                tomLowVoice_.trigger(vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentCymbal:
                cymbalVoice_.trigger(vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentCowbell:
                cowbellVoice_.trigger(vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentClosedHat:
                hiHatVoice_.trigger(false, vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentOpenHat:
                hiHatVoice_.trigger(true, vel, isAccent, isColor, vp, sampleRate_);
                break;
            case DSInstrumentFM:
                fmVoice_.trigger(vel, isAccent, isColor, vp, sampleRate_);
                break;
            default:
                break;
        }
    }

    static bool triggerLater(const ScheduledTrigger& left, const ScheduledTrigger& right) {
        return left.sampleOffset == right.sampleOffset ? left.sequence > right.sequence : left.sampleOffset > right.sampleOffset;
    }

    void scheduleTrigger(int32_t sampleOffset, int inst, float vel, bool isAccent, bool isColor,
                         const PLockEntry* plocks, uint8_t plockCount) {
        if (scheduledCount_ == scheduled_.size()) {
            droppedEvents_.fetch_add(1, std::memory_order_relaxed);
            return;
        }
        auto& trigger = scheduled_[scheduledCount_++];
        trigger.sampleOffset = renderSample_ + std::max(0, sampleOffset);
        trigger.sequence = triggerSequence_++;
        trigger.instrument = inst;
        trigger.velocity = vel;
        trigger.accent = isAccent;
        trigger.color = isColor;
        trigger.plockCount = plocks ? std::min<uint8_t>(plockCount, kMaxPLocksPerStep) : 0;
        for (uint8_t k = 0; k < trigger.plockCount; ++k) trigger.plocks[k] = plocks[k];
        std::push_heap(scheduled_.begin(), scheduled_.begin() + scheduledCount_, triggerLater);
    }

    void clearScheduledTriggers() {
        scheduledCount_ = 0;
        preparedHits_.fill(false);
    }

    void resetPlaybackPosition() {
        totalBeatsPlayed_ = 0.0;
        masterStepCounter_ = 0;
        currentMasterStep_.store(0, std::memory_order_relaxed);
        currentSongStep_.store(0, std::memory_order_relaxed);
        for (int i = 0; i < DSInstrumentCount; ++i) {
            trackStepCounters_[i] = 0;
            currentTrackStep_[i].store(0, std::memory_order_relaxed);
        }
        wasLooperActive_ = false;
        distAmountLocked_ = false;
        distOnLocked_ = false;
    }

    void syncClockToHostBeat(double hostBeat) {
        totalBeatsPlayed_ = hostBeat;
        const auto& pat = renderPattern();
        double stepBeats = beatsPerStep(pat.timeDivision);
        const double phase = hostBeat / stepBeats;
        const bool onBoundary = std::abs(phase - std::round(phase)) < 1e-6;
        const int64_t current = static_cast<int64_t>(std::floor(phase + 1e-6));
        const int64_t next = current + (onBoundary ? 0 : 1);
        triggerStepZeroOnStart_ = onBoundary;
        auto wrapped = [](int64_t index, int length) {
            const int step = static_cast<int>(index % length);
            return step < 0 ? step + length : step;
        };
        const int masterLength = pat.masterLength();
        const int currentMaster = wrapped(current, masterLength);
        masterStepCounter_ = onBoundary ? currentMaster : currentMaster + 1;
        currentMasterStep_.store(currentMaster, std::memory_order_relaxed);
        for (int track = 0; track < DSInstrumentCount; ++track) {
            const int length = pat.effectiveTrackLength(track);
            trackStepCounters_[track] = wrapped(next, length);
            currentTrackStep_[track].store(wrapped(current, length), std::memory_order_relaxed);
        }
    }

    void advanceAndScheduleStep(double stepDurSamples, bool rollerActive) {
        if (masterStepCounter_ >= renderPattern().masterLength()) {
            flushPatternParameterEdits();
            masterStepCounter_ = 0;
            handleEndOfPatternTransition();
        }
        const auto& pat = renderPattern();
        const int curMasterLen = pat.masterLength();
        if (masterStepCounter_ >= curMasterLen) masterStepCounter_ = 0;
        currentMasterStep_.store(masterStepCounter_, std::memory_order_relaxed);
        distAmountLocked_ = false;
        distOnLocked_ = false;
        scheduleStepHits(pat, masterStepCounter_, stepDurSamples, rollerActive, false, rng_, trackStepCounters_);
        preparedHits_.fill(false);
        ++masterStepCounter_;
    }

    void prepareEarlyHits(double stepDurSamples, bool rollerActive) {
        int bank = renderSelection_.bank, index = renderSelection_.pattern, step = masterStepCounter_;
        auto tracks = trackStepCounters_;
        if (step >= renderPattern().masterLength()) {
            step = 0;
            if (renderSelection_.songMode && renderAux_.songs[renderSelection_.song].length > 0) {
                const auto& song = renderAux_.songs[renderSelection_.song];
                auto entry = song.entries[(currentSongStep() + 1) % song.length];
                bank = entry.bank;
                index = entry.pattern;
            } else if (renderSelection_.nextBank >= 0 || renderSelection_.nextPattern >= 0) {
                bank = renderSelection_.nextBank >= 0 ? renderSelection_.nextBank : bank;
                index = renderSelection_.nextPattern >= 0 ? renderSelection_.nextPattern : index;
                tracks.fill(0);
            }
        }
        auto previewRNG = rng_;
        scheduleStepHits(renderProject_->state.banks[bank][index], step, stepDurSamples, rollerActive, true, previewRNG, tracks);
    }

    void scheduleStepHits(const PatternData& pat, int masterStep, double stepDurSamples, bool rollerActive,
                          bool early, NoiseGen& random, std::array<int32_t, DSInstrumentCount>& trackCounters) {
        const auto& settings = renderAux_.settings;
        const float patSwing = pat.swing;
        const float patRandom = pat.random;

        for (int inst = 0; inst < DSInstrumentCount; ++inst) {
            const auto& track = pat.tracks[inst];
            const int32_t tLen = pat.effectiveTrackLength(inst);
            int32_t stepIdx = pat.polyrhythm ? (trackCounters[inst] % tLen) : (masterStep % tLen);
            if (!early) currentTrackStep_[inst].store(stepIdx, std::memory_order_relaxed);

            // Advance per-track counter for next step
            trackCounters[inst] = (stepIdx + 1) % tLen;

            // Manual p. 26: while rolling an instrument, suppress existing track events
            if (rollerActive && heldRollerPads_[inst].load(std::memory_order_relaxed)) {
                continue;
            }
            if (!isTrackAudible(inst)) continue;

            const auto& ev = track.steps[stepIdx];

            // Compute effective Randomness (0..100)
            float effRand = track.randomCurrentTrack ? track.random : patRandom;
            effRand = clampf(effRand, 0.0f, 100.0f);

            bool shouldFire = ev.active;
            bool effAccent = ev.accent;
            float effVel = static_cast<float>(ev.velocity) / 127.0f;
            int effRepeats = std::clamp<int>(ev.stepRepeat, 1, 4);

            // Random engine (manual p. 45 + p. 99 Step Repeat Randomizer)
            if (effRand > 0.1f) {
                float rProb = effRand * 0.01f;
                float roll = (random.next() * 0.5f + 0.5f);
                if (shouldFire) {
                    // Slight chance to drop existing note at higher randomness
                    if (roll < rProb * 0.45f) shouldFire = false;
                    // Randomize accent/velocity
                    float velJitter = random.next() * rProb * 0.45f;
                    effVel = clampf(effVel + velJitter, 0.15f, 1.0f);
                    if ((random.next() * 0.5f + 0.5f) < rProb * 0.35f) effAccent = !effAccent;
                } else {
                    // Chance to invent ghost/random note
                    if (roll < rProb * 0.22f) {
                        shouldFire = true;
                        effVel = 0.45f + 0.45f * (random.next() * 0.5f + 0.5f);
                        effAccent = (effVel * 127.0f >= settings.accentVelocityThreshold);
                    }
                }
                if (shouldFire && settings.stepRepeatRandomizer) {
                    float srChance = (rProb * settings.stepRepeatProbability * 0.01f) * 0.5f;
                    if ((random.next() * 0.5f + 0.5f) < srChance) {
                        effRepeats = 1 + (static_cast<int>((random.next() * 0.5f + 0.5f) * 4.0f) % 4);
                    }
                }
            }

            if (!shouldFire) continue;

            // Color resolution (independent per track in our expanded virtual version!)
            bool stepColor = ev.color;

            // Swing calculation (manual p. 44: 50%..75%, applies to odd steps: 1, 3, 5...)
            // Global swing + Current Track swing interaction: clamp between globalSwing and 75%
            float effSwing = patSwing;
            if (track.swingCurrentTrack) {
                float delta = std::max(0.0f, patSwing - 50.0f);
                effSwing = clampf(std::max(patSwing, track.swing + delta), 50.0f, 75.0f);
            }
            double swingDelaySamples = 0.0;
            if ((stepIdx & 1) == 1 && effSwing > 50.0f) {
                // 50% -> 0 delay; 75% -> +0.5 step delay (dotted eighth + sixteenth feel)
                double swingFrac = (effSwing - 50.0f) / 50.0f; // 0..0.5
                swingDelaySamples = swingFrac * stepDurSamples;
            }

            const double shiftSamples = (ev.shiftTiming / 100.0) * stepDurSamples;
            const double baseOffset = swingDelaySamples + shiftSamples;
            if (!early) {
                for (uint8_t k = 0; k < ev.plockCount; ++k) {
                    if (ev.plocks[k].paramID == DSParamMasterDistortion) {
                        distAmountLocked_ = true;
                        plockDistAmount_ = ev.plocks[k].value;
                    } else if (ev.plocks[k].paramID == DSParamMasterDistortionOn) {
                        distOnLocked_ = true;
                        plockDistOn_ = ev.plocks[k].value >= 0.5f;
                    }
                }
            }

            for (int r = 0; r < effRepeats; ++r) {
                const double offset = baseOffset + stepDurSamples * r / effRepeats;
                const size_t hit = inst * 4 + r;
                if (early && offset >= 0) continue;
                if (!early && offset < 0 && preparedHits_[hit]) continue;
                const double relative = early ? offset + stepDurSamples * 0.5 : offset;
                scheduleTrigger(static_cast<int32_t>(std::llround(relative)), inst, effVel, effAccent, stepColor,
                                ev.plockCount > 0 ? ev.plocks.data() : nullptr, ev.plockCount);
                if (early) preparedHits_[hit] = true;
            }
        }
    }

    void handleEndOfPatternTransition() {
        auto next = renderSelection_;
        if (next.songMode) {
            const auto& song = renderAux_.songs[next.song];
            if (song.length > 0) {
                int nextSongIdx = (currentSongStep() + 1) % song.length;
                currentSongStep_.store(nextSongIdx, std::memory_order_relaxed);
                const auto& entry = song.entries[nextSongIdx];
                next.bank = entry.bank;
                next.pattern = entry.pattern;
                changeRenderSelection(next);
                syncRenderPatternParams();
                return;
            }
        }
        if (next.nextBank >= 0 || next.nextPattern >= 0) {
            if (next.nextBank >= 0) next.bank = next.nextBank;
            if (next.nextPattern >= 0) next.pattern = next.nextPattern;
            next.nextBank = -1;
            next.nextPattern = -1;
            changeRenderSelection(next);
            trackStepCounters_.fill(0);
            syncRenderPatternParams();
        }
    }

    void syncPatternParamsToAtomicsLocked() {
        const auto selection = controlSelection();
        const auto& pattern = banks_[selection.bank][selection.pattern];
        writeParameter(DSParamActiveBank, static_cast<float>(selection.bank));
        writeParameter(DSParamActivePattern, static_cast<float>(selection.pattern));
        writeParameter(DSParamPolyrhythmOn, pattern.polyrhythm ? 1.0f : 0.0f);
        writeParameter(DSParamGlobalSwing, pattern.swing);
        writeParameter(DSParamGlobalRandom, pattern.random);
        if (!settings_.globalBPM) writeParameter(DSParamTempoBPM, pattern.tempoBPM);
    }

    void syncRenderPatternParams() {
        const auto& pattern = renderPattern();
        writeRenderParameter(DSParamActiveBank, static_cast<float>(renderSelection_.bank));
        writeRenderParameter(DSParamActivePattern, static_cast<float>(renderSelection_.pattern));
        writeRenderParameter(DSParamPolyrhythmOn, pattern.polyrhythm ? 1.0f : 0.0f);
        writeRenderParameter(DSParamGlobalSwing, pattern.swing);
        writeRenderParameter(DSParamGlobalRandom, pattern.random);
        if (!renderAux_.settings.globalBPM) writeRenderParameter(DSParamTempoBPM, pattern.tempoBPM);
    }

    void queueRecordedHit(int inst, float vel, bool accent, bool color, bool erase = false) {
        if (recordedHitCount_ == recordedHits_.size()) {
            reportDroppedEvents();
            return;
        }
        recordedHits_[recordedHitCount_++] = {inst, vel, accent, color, erase};
    }

    void flushRecordedHits() {
        for (size_t i = 0; i < recordedHitCount_; ++i) recordHitToPattern(recordedHits_[i]);
        recordedHitCount_ = 0;
    }

    void recordHitToPattern(const RecordHit& hit) {
        const auto [inst, vel, isAccent, isColor, erase] = hit;
        auto& pattern = renderPattern();
        const int length = pattern.effectiveTrackLength(inst);
        int step = currentTrackStep_[inst].load(std::memory_order_relaxed) % length;
        int shift = 0;
        if (!erase && renderAux_.settings.unquantizedRecord) {
            const double phase = totalBeatsPlayed_ / beatsPerStep(pattern.timeDivision);
            const double relative = phase - std::round(phase);
            if (relative < 0) step = (step + 1) % length;
            shift = static_cast<int>(std::lround(relative * 100.0));
        }
        auto& event = pattern.tracks[inst].steps[step];
        event.active = !erase;
        event.accent = !erase && isAccent;
        if (!erase) {
            event.color = isColor;
            event.velocity = static_cast<uint8_t>(std::clamp<int>(static_cast<int>(std::lround(vel * 127.0f)), 1, 127));
            event.shiftTiming = static_cast<int8_t>(shift);
        }
        RenderEdit edit;
        edit.track = inst;
        edit.step = step;
        edit.event = pattern.tracks[inst].steps[step];
        reportRenderEdit(edit);
    }

    std::array<LatestSnapshot<PatternSnapshot>, kNumBanks * kPatternsPerBank> patternMailboxes_{};
    LatestSnapshot<AuxiliarySnapshot> auxiliaryMailbox_;
    PatternSnapshot patternStaging_;
    std::atomic<uint64_t> publishedPatterns_{0}, projectRevision_{0}, droppedEvents_{0};
    uint64_t dirtyPatterns_ = 0, acknowledgedEdit_ = 0;
    uint32_t controlEpoch_ = 0;
    std::atomic<uint32_t> controlRestoreEpoch_{0};
    std::unique_ptr<PreparedProject> pendingRestore_;
    LatestSnapshot<std::unique_ptr<PreparedProject>> restoreMailbox_;
    bool auxiliaryDirty_ = false;
    PreparedProject initialRenderProject_{};
    PreparedProject* renderProject_ = &initialRenderProject_;
    std::array<float, DSParamMaxAddress> renderValues_{};
    std::bitset<DSInstrumentCount> dirtyVoices_;
    Selection renderSelection_{};
    uint64_t lastRenderSelection_ = 0;
    AuxiliarySnapshot renderAux_{};
    CommandQueue<ControlEvent, 256> controlEvents_;
    std::array<TimedMIDI, 256> externalMIDI_{};
    size_t externalMIDICount_ = 0;
    std::array<RecordHit, 256> recordedHits_{};
    size_t recordedHitCount_ = 0;
    uint64_t midiSequence_ = 0;
    CommandQueue<RenderEdit, 1024> renderEdits_;
    std::array<RenderEdit, 1024> editHistory_{};
    uint64_t renderEditSerial_ = 0;
    std::array<Ramp, DSParamMaxAddress> ramps_{};
    std::bitset<DSParamMaxAddress> rampIDs_;
    std::bitset<3> pendingPatternParameters_;
    std::atomic<bool> forceSilence_{false}, stopRequested_{false};
    std::atomic<bool> hostControlsTransport_{false}, effectivePlaying_{false};
    std::atomic<double> hostTempo_{0};
    bool internalRunning_ = false;

    struct RetriggerFade {
        float last = 0, previous = 0;
        int remaining = 0, length = 0;

        void begin(int frames) {
            if (std::abs(last) < 1e-5f) return;
            previous = last;
            remaining = length = frames;
        }

        float apply(float sample) {
            if (remaining > 0) {
                const float weight = static_cast<float>(remaining--) / length;
                sample = std::lerp(sample, previous, weight);
            }
            return last = sample;
        }
    };
    std::array<RetriggerFade, DSInstrumentCount> retriggerFades_{};
    int fadeFrames_ = 26;
    double sampleRate_ = 44100.0;
    std::array<std::atomic<uint64_t>, DSParamMaxAddress> params_{};

    // Voices
    KickVoice kickVoice_;
    Snare1Voice snare1Voice_;
    Snare2Voice snare2Voice_;
    TomVoice tomHiVoice_;
    TomVoice tomLowVoice_;
    CymbalVoice cymbalVoice_;
    CowbellVoice cowbellVoice_;
    HiHatVoice hiHatVoice_;
    FMDrumVoice fmVoice_;
    MetronomeVoice metroVoice_;
    MasterDistortion masterDistL_;
    MasterDistortion masterDistR_;
    std::array<ParameterMask, DSInstrumentCount> voiceLocks_{};
    std::array<VoiceParams, DSInstrumentCount> lockedValues_{};
    int activeHat_ = DSInstrumentClosedHat;

    // Active Master Distortion P-Lock state
    bool distAmountLocked_ = false;
    bool distOnLocked_ = false;
    float plockDistAmount_ = 0.0f;
    bool plockDistOn_ = false;

    // Sequencer data
    ControlMutex stateMutex_{*this};
    std::array<std::array<PatternData, kPatternsPerBank>, kNumBanks> banks_{};
    std::array<std::array<PatternData, kPatternsPerBank>, kNumBanks> savedBanks_{};
    std::array<SongData, kNumSongs> songs_{};
    std::array<SongData, kNumSongs> savedSongs_{};
    DeviceSettings settings_{};

    // Playback state
    std::atomic<bool> isPlaying_{false};
    std::atomic<bool> isRecording_{false};
    std::atomic<bool> liveEraseHeld_{false};
    std::atomic<uint64_t> selection_{0};
    std::atomic<int> currentSongStep_{0};
    std::atomic<int> currentMasterStep_{0};
    std::array<std::atomic<int>, DSInstrumentCount> currentTrackStep_{};
    std::array<std::atomic<bool>, DSInstrumentCount> heldRollerPads_{};
    std::array<std::atomic<uint32_t>, DSInstrumentCount> padFlashCounters_{};
    std::atomic<float> peakMeterMix_{0.0f};

    bool hostWasPlaying_ = false;
    bool triggerStepZeroOnStart_ = false;
    double totalBeatsPlayed_ = 0.0;
    int32_t masterStepCounter_ = 0;
    std::array<int32_t, DSInstrumentCount> trackStepCounters_{};
    bool wasLooperActive_ = false;
    int looperMasterStep_ = 0;
    double looperAnchorBeat_ = 0.0;
    double looperPhaseBeats_ = 0.0;
    NoiseGen rng_;

    std::array<ScheduledTrigger, kMaxScheduledTriggers> scheduled_{};
    size_t scheduledCount_ = 0;
    uint64_t renderSample_ = 0, triggerSequence_ = 0;
    std::array<bool, DSInstrumentCount * 4> preparedHits_{};
};

} // namespace drumsoup
