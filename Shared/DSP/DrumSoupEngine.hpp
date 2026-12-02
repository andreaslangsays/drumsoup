#pragma once

#include <array>
#include <atomic>
#include <mutex>
#include <cmath>
#include <cstdint>
#include <algorithm>
#include "DrumSoupParameters.h"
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
};

struct MultiOutBuffers {
    // Each bus has left & right pointers (nullptr if bus is disabled / not provided)
    float* left[kNumOutputBuses] = {};
    float* right[kNumOutputBuses] = {};
    bool busEnabled[kNumOutputBuses] = {true, false, false, false, false, false, false, false, false, false};
};

class DrumSoupEngine {
public:
    DrumSoupEngine() {
        initDefaultParameters();
        loadFactoryPatterns(banks_, songs_);
        savedBanks_ = banks_;
        savedSongs_ = songs_;
        tomHiVoice_.isHigh = true;
        tomLowVoice_.isHigh = false;
        reset(44100.0);
    }

    static float defaultParameterValue(DrumSoupParamID pid) {
        switch (pid) {
            // 1. Kick
            case DSParamKickDecay:        return 0.45f;
            case DSParamKickPitch:        return 0.38f;
            case DSParamKickLevel:        return 0.85f;
            case DSParamKickColor:        return 0.0f;
            case DSParamKickPunch:        return 0.55f;
            case DSParamKickSub:          return 0.40f;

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
            case DSParamFMFeedback:       return 0.18f;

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

    void initDefaultParameters() {
        for (uint64_t i = 0; i < DSParamMaxAddress; ++i) {
            params_[i].store(defaultParameterValue(static_cast<DrumSoupParamID>(i)), std::memory_order_relaxed);
        }
        for (int i = 0; i < DSInstrumentCount; ++i) {
            heldRollerPads_[i].store(false, std::memory_order_relaxed);
            voiceHasPLock_[i] = false;
            padFlashCounters_[i].store(0, std::memory_order_relaxed);
            currentTrackStep_[i].store(0, std::memory_order_relaxed);
        }
    }

    void reset(double sampleRate) {
        sampleRate_ = sampleRate > 8000.0 ? sampleRate : 44100.0;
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
        masterDistL_.reset(sampleRate_);
        masterDistR_.reset(sampleRate_);
        rng_.seed(0xD5001234u);
        clearScheduledTriggers();
        resetPlaybackPosition();
    }

    double sampleRate() const { return sampleRate_; }

    // -----------------------------------------------------------------------
    // Parameters (Lock-Free Atomic for AUParameterTree & Sample-Accurate Automation)
    // -----------------------------------------------------------------------
    void setParameter(DrumSoupParamID pid, float value) {
        size_t idx = static_cast<size_t>(pid);
        if (idx >= DSParamMaxAddress) return;
        params_[idx].store(value, std::memory_order_relaxed);

        // Sync pattern-linked convenience parameters safely
        if (pid == DSParamActiveBank) {
            int b = std::clamp(static_cast<int>(std::lround(value)), 0, kNumBanks - 1);
            requestBankChange(b);
        } else if (pid == DSParamActivePattern) {
            int p = std::clamp(static_cast<int>(std::lround(value)), 0, kPatternsPerBank - 1);
            requestPatternChange(p);
        } else if (pid == DSParamActiveSong) {
            int s = std::clamp(static_cast<int>(std::lround(value)), 0, kNumSongs - 1);
            activeSong_.store(s, std::memory_order_relaxed);
        } else if (pid == DSParamSongModeOn) {
            songMode_.store(value >= 0.5f, std::memory_order_relaxed);
        } else if (pid == DSParamPolyrhythmOn) {
            std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
            if (lock.owns_lock()) {
                currentPatternMut().polyrhythm = (value >= 0.5f);
            }
        } else if (pid == DSParamGlobalSwing) {
            std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
            if (lock.owns_lock()) {
                currentPatternMut().swing = clampf(value, 50.0f, 75.0f);
            }
        } else if (pid == DSParamGlobalRandom) {
            std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
            if (lock.owns_lock()) {
                currentPatternMut().random = clampf(value, 0.0f, 100.0f);
            }
        } else if (pid == DSParamTempoBPM) {
            float bpm = clampf(value, 30.0f, 300.0f);
            std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
            if (lock.owns_lock() && !settings_.globalBPM) {
                currentPatternMut().tempoBPM = bpm;
            }
        }
    }

    float getParameter(DrumSoupParamID pid) const {
        size_t idx = static_cast<size_t>(pid);
        if (idx >= DSParamMaxAddress) return 0.0f;
        return params_[idx].load(std::memory_order_relaxed);
    }

    // -----------------------------------------------------------------------
    // Transport & Live Performance Controls
    // -----------------------------------------------------------------------
    void setPlaying(bool play) {
        bool wasPlaying = isPlaying_.exchange(play, std::memory_order_relaxed);
        if (play && !wasPlaying) {
            if (settings_.pauseMode == DSPauseFromBeginning) {
                resetPlaybackPosition();
            }
            justStarted_.store(true, std::memory_order_relaxed);
        } else if (!play && wasPlaying) {
            if (settings_.pauseMode == DSPauseFromBeginning) {
                resetPlaybackPosition();
            }
        }
    }

    void stop() {
        isPlaying_.store(false, std::memory_order_relaxed);
        isRecording_.store(false, std::memory_order_relaxed);
        resetPlaybackPosition();
    }

    void allNotesOff() {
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
    }

    void setRecording(bool rec) { isRecording_.store(rec, std::memory_order_relaxed); }
    bool isPlaying() const { return isPlaying_.load(std::memory_order_relaxed); }
    bool isRecording() const { return isRecording_.load(std::memory_order_relaxed); }

    void setLiveEraseHeld(bool held) { liveEraseHeld_.store(held, std::memory_order_relaxed); }

    void setPadHeld(int instrument, bool held) {
        if (instrument >= 0 && instrument < DSInstrumentCount) {
            heldRollerPads_[instrument].store(held, std::memory_order_relaxed);
        }
    }

    // Trigger from UI Pad, QWERTZ Keyboard, or Live Performance
    void triggerPad(int instrument, float velocity, bool forceAccent, bool forceColor, bool recordIfArmed = true) {
        if (instrument < 0 || instrument >= DSInstrumentCount) return;

        bool isAccent = forceAccent || (velocity * 127.0f >= static_cast<float>(settings_.accentVelocityThreshold));
        bool isColor = forceColor;

        // Live Erase while recording/playing (manual p. 43)
        if (isRecording_.load(std::memory_order_relaxed) && liveEraseHeld_.load(std::memory_order_relaxed)) {
            std::lock_guard<std::mutex> lock(stateMutex_);
            auto& pat = currentPatternMut();
            int len = pat.effectiveTrackLength(instrument);
            int cur = currentTrackStep_[instrument].load(std::memory_order_relaxed) % len;
            pat.tracks[instrument].steps[cur].active = false;
            pat.tracks[instrument].steps[cur].accent = false;
            return;
        }

        // Record into current pattern if recording & playing
        if (recordIfArmed && isRecording_.load(std::memory_order_relaxed) &&
            (isPlaying_.load(std::memory_order_relaxed) || hostWasPlaying_)) {
            recordHitToPattern(instrument, velocity, isAccent, isColor);
        }

        // Fire audio immediately if Local Control is On
        if (settings_.localControl) {
            VoiceParams vp = captureBaseVoiceParams();
            triggerVoiceInternal(instrument, velocity, isAccent, isColor, vp, false);
        }
    }

    // Handle MIDI Note On (sample-offset accurate inside render block!)
    void handleMIDINoteOn(uint8_t channel, uint8_t note, uint8_t velocity, int32_t sampleOffset) {
        if (velocity == 0) return;
        if (settings_.midiChannel != 0 && (channel + 1) != settings_.midiChannel) return;

        int foundInst = -1;
        bool isColorNote = false;
        for (int i = 0; i < DSInstrumentCount; ++i) {
            if (settings_.drumMapNormal[i] == note) {
                foundInst = i;
                isColorNote = false;
                break;
            }
            if (settings_.drumMapColor[i] == note) {
                foundInst = i;
                isColorNote = true;
                break;
            }
        }
        if (foundInst < 0) return;

        float velNorm = static_cast<float>(velocity) / 127.0f;
        bool isAccent = (velocity >= settings_.accentVelocityThreshold);

        if (isRecording_.load(std::memory_order_relaxed) &&
            (isPlaying_.load(std::memory_order_relaxed) || hostWasPlaying_)) {
            recordHitToPattern(foundInst, velNorm, isAccent, isColorNote);
        }

        scheduleTrigger(sampleOffset, foundInst, velNorm, isAccent, isColorNote, nullptr, 0);
    }

    // Handle MIDI CC (e.g., Roller/Looper CC)
    void handleMIDICC(uint8_t channel, uint8_t cc, uint8_t value) {
        if (settings_.midiChannel != 0 && (channel + 1) != settings_.midiChannel) return;
        if (cc == 9) { // Default DrumBrute Impact Touch-Strip CC #9 (manual p. 101)
            float seg = 0.0f;
            if (value >= 100) seg = 4.0f;
            else if (value >= 75) seg = 3.0f;
            else if (value >= 50) seg = 2.0f;
            else if (value >= 25) seg = 1.0f;
            setParameter(DSParamTouchStripSeg, seg);
        }
    }

    // -----------------------------------------------------------------------
    // Pattern / Bank / Song Management (UI Thread Safe)
    // -----------------------------------------------------------------------
    void requestBankChange(int bank, bool syncParams = false) {
        bank = std::clamp(bank, 0, kNumBanks - 1);
        if (!isPlaying_.load(std::memory_order_relaxed) || !settings_.waitToLoadPattern) {
            activeBank_.store(bank, std::memory_order_relaxed);
            pendingBank_.store(-1, std::memory_order_relaxed);
            if (syncParams) syncPatternParamsToAtomics();
        } else {
            pendingBank_.store(bank, std::memory_order_relaxed);
        }
    }

    void requestPatternChange(int pattern, bool syncParams = false) {
        pattern = std::clamp(pattern, 0, kPatternsPerBank - 1);
        if (!isPlaying_.load(std::memory_order_relaxed) || !settings_.waitToLoadPattern) {
            if (pendingBank_.load(std::memory_order_relaxed) >= 0) {
                activeBank_.store(pendingBank_.exchange(-1, std::memory_order_relaxed), std::memory_order_relaxed);
            }
            activePattern_.store(pattern, std::memory_order_relaxed);
            pendingPattern_.store(-1, std::memory_order_relaxed);
            if (syncParams) syncPatternParamsToAtomics();
        } else {
            pendingPattern_.store(pattern, std::memory_order_relaxed);
        }
    }

    int activeBank() const { return activeBank_.load(std::memory_order_relaxed); }
    int activePattern() const { return activePattern_.load(std::memory_order_relaxed); }
    int pendingBank() const { return pendingBank_.load(std::memory_order_relaxed); }
    int pendingPattern() const { return pendingPattern_.load(std::memory_order_relaxed); }
    int activeSong() const { return activeSong_.load(std::memory_order_relaxed); }
    int currentSongStep() const { return currentSongStep_.load(std::memory_order_relaxed); }
    bool isSongMode() const { return songMode_.load(std::memory_order_relaxed); }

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
    void decayMeters() {
        float m = peakMeterMix_.load(std::memory_order_relaxed);
        peakMeterMix_.store(m * 0.85f, std::memory_order_relaxed);
    }

    // Lock-protected accessors for UI editing & serialization
    std::mutex& stateMutex() { return stateMutex_; }
    std::array<std::array<PatternData, kPatternsPerBank>, kNumBanks>& banks() { return banks_; }
    std::array<SongData, kNumSongs>& songs() { return songs_; }
    DeviceSettings& settings() { return settings_; }

    PatternData& currentPatternMut() {
        return banks_[activeBank()][activePattern()];
    }

    const PatternData& currentPatternConst() const {
        return banks_[activeBank()][activePattern()];
    }

    void saveCurrentPattern() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        savedBanks_[activeBank()][activePattern()] = banks_[activeBank()][activePattern()];
    }

    void saveCurrentBank() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        savedBanks_[activeBank()] = banks_[activeBank()];
    }

    void saveSongs() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        savedSongs_ = songs_;
    }

    void revertCurrentPattern() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        banks_[activeBank()][activePattern()] = savedBanks_[activeBank()][activePattern()];
        syncPatternParamsToAtomicsLocked();
    }

    void revertCurrentBank() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        banks_[activeBank()] = savedBanks_[activeBank()];
        syncPatternParamsToAtomicsLocked();
    }

    void revertSongs() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        songs_ = savedSongs_;
    }

    void syncPatternParamsToAtomics() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        syncPatternParamsToAtomicsLocked();
    }

    // -----------------------------------------------------------------------
    // REALTIME AUDIO RENDER BLOCK (100% Lock-Free / Non-Blocking!)
    // -----------------------------------------------------------------------
    void process(int32_t frameCount, const MultiOutBuffers& outs, const HostTransportInfo& host) {
        if (frameCount <= 0) return;

        // Clear all enabled output buffers
        for (int b = 0; b < kNumOutputBuses; ++b) {
            if (outs.busEnabled[b]) {
                if (outs.left[b])  std::memset(outs.left[b],  0, sizeof(float) * static_cast<size_t>(frameCount));
                if (outs.right[b]) std::memset(outs.right[b], 0, sizeof(float) * static_cast<size_t>(frameCount));
            }
        }

        // Determine effective transport & tempo
        bool useHostSync = (settings_.syncMode == DSSyncHost) && host.valid;
        bool running = useHostSync ? host.isPlaying : isPlaying_.load(std::memory_order_relaxed);
        double effectiveBPM = static_cast<double>(getParameter(DSParamTempoBPM));

        if (useHostSync && host.tempoBPM >= 30.0 && host.tempoBPM <= 300.0) {
            effectiveBPM = host.tempoBPM;
            params_[DSParamTempoBPM].store(static_cast<float>(effectiveBPM), std::memory_order_relaxed);
        } else if (!settings_.globalBPM) {
            std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
            if (lock.owns_lock()) {
                effectiveBPM = static_cast<double>(currentPatternConst().tempoBPM);
            }
        }
        effectiveBPM = clampd(effectiveBPM, 30.0, 300.0);

        if (useHostSync) {
            if (host.isPlaying && !hostWasPlaying_) {
                resetPlaybackPosition();
                // Align beat phase cleanly when DAW starts playback
                if (host.currentBeat >= 0.0) {
                    syncClockToHostBeat(host.currentBeat);
                }
            } else if (!host.isPlaying && hostWasPlaying_) {
                isRecording_.store(false, std::memory_order_relaxed);
            }
            hostWasPlaying_ = host.isPlaying;
        }

        if (justStarted_.exchange(false, std::memory_order_relaxed)) {
            triggerStepZeroOnStart_ = true;
        }

        // Pre-fetch loop/roller & global params
        const int touchSeg = std::clamp(static_cast<int>(std::lround(getParameter(DSParamTouchStripSeg))), 0, 4);
        const bool isRollerMode = (getParameter(DSParamTouchStripMode) >= 0.5f);
        const bool metroOn = (getParameter(DSParamMetroOn) >= 0.5f);
        const float metroVol = clampf(getParameter(DSParamMetroVolume), 0.0f, 1.0f);
        const float distAmount = clampf(getParameter(DSParamMasterDistortion), 0.0f, 1.0f);
        const bool distOn = (getParameter(DSParamMasterDistortionOn) >= 0.5f);
        const float masterLevel = clampf(getParameter(DSParamMasterLevel), 0.0f, 1.0f);

        const double beatsPerSample = effectiveBPM / (60.0 * sampleRate_);
        float blockPeak = 0.0f;

        // Snapshot current pattern params for this block (try_lock -> never blocks audio thread!)
        DrumSoupTimeDivision timeDiv = DSTimeDiv1_16;
        int32_t masterLen = 16;
        bool polyOn = false;
        float patSwing = clampf(getParameter(DSParamGlobalSwing), 50.0f, 75.0f);
        float patRandom = clampf(getParameter(DSParamGlobalRandom), 0.0f, 100.0f);
        {
            std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
            if (lock.owns_lock()) {
                const auto& pat = currentPatternConst();
                timeDiv = pat.timeDivision;
                masterLen = pat.masterLength();
                polyOn = pat.polyrhythm;
            }
        }
        const double stepDurBeats = beatsPerStep(timeDiv);
        const double stepDurSamples = stepDurBeats / beatsPerSample;
        const double metroDurBeats = beatsPerMetroClick(settings_.metroDivision);

        // Manage Looper state transition
        bool looperActive = (!isRollerMode && touchSeg > 0 && running && !isRecording_.load(std::memory_order_relaxed));
        if (looperActive && !wasLooperActive_) {
            looperAnchorBeat_ = totalBeatsPlayed_;
            looperPhaseBeats_ = 0.0;
        }
        wasLooperActive_ = looperActive;

        // Main per-sample loop
        for (int32_t s = 0; s < frameCount; ++s) {
            if (running) {
                double prevBeats = totalBeatsPlayed_;
                totalBeatsPlayed_ += beatsPerSample;

                // Metronome click scheduling
                if (metroOn) {
                    int64_t prevMetroIdx = static_cast<int64_t>(std::floor(prevBeats / metroDurBeats));
                    int64_t curMetroIdx  = static_cast<int64_t>(std::floor(totalBeatsPlayed_ / metroDurBeats));
                    if (triggerStepZeroOnStart_ || curMetroIdx > prevMetroIdx) {
                        bool downbeat = (curMetroIdx % 4 == 0);
                        metroVoice_.trigger(downbeat);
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
                            if (heldRollerPads_[inst].load(std::memory_order_relaxed)) {
                                triggerVoiceInternal(inst, 0.85f, false, false, vp, false);
                                if (isRecording_.load(std::memory_order_relaxed)) {
                                    recordHitToPattern(inst, 0.85f, false, false);
                                }
                            }
                        }
                    }
                }

                // Step boundary detection (supports Looper slice repeat while keeping true song beat!)
                double effectiveBeatPrev = prevBeats;
                double effectiveBeatCur  = totalBeatsPlayed_;
                bool fireStep = false;
                int64_t stepTickIndex = 0;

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
                        stepTickIndex = cIdx;
                    }
                } else {
                    int64_t prevStepIdx = static_cast<int64_t>(std::floor(effectiveBeatPrev / stepDurBeats));
                    int64_t curStepIdx  = static_cast<int64_t>(std::floor(effectiveBeatCur / stepDurBeats));
                    if (triggerStepZeroOnStart_ || curStepIdx > prevStepIdx) {
                        fireStep = true;
                        stepTickIndex = triggerStepZeroOnStart_ ? 0 : curStepIdx;
                        triggerStepZeroOnStart_ = false;
                    }
                }

                if (fireStep) {
                    advanceAndScheduleStep(stepTickIndex, stepDurSamples, masterLen, polyOn,
                                           patSwing, patRandom, isRollerMode && touchSeg > 0);
                }
            }

            // Dispatch any sample-accurate scheduled triggers (MIDI, Swing, Shift Timing, Step Repeats)
            for (int i = 0; i < kMaxScheduledTriggers; ++i) {
                auto& trig = scheduled_[i];
                if (!trig.active) continue;
                if (trig.sampleOffset <= 0) {
                    VoiceParams vp = captureBaseVoiceParams();
                    if (trig.hasPLocks) {
                        for (uint8_t k = 0; k < trig.plockCount; ++k) {
                            if (trig.plocks[k].isValid()) {
                                vp.values[trig.plocks[k].paramID] = trig.plocks[k].value;
                            }
                        }
                    }
                    triggerVoiceInternal(trig.instrument, trig.velocity, trig.accent, trig.color, vp, trig.hasPLocks);
                    trig.active = false;
                } else {
                    --trig.sampleOffset;
                }
            }

            // Update live DAW-automated parameters continuously for smooth sweeping!
            if ((s & 7) == 0) {
                VoiceParams liveVP = captureBaseVoiceParams();
                kickVoice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentKick]);
                snare1Voice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentSnare1]);
                snare2Voice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentSnare2], sampleRate_);
                tomHiVoice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentTomHi]);
                tomLowVoice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentTomLow]);
                cymbalVoice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentCymbal], sampleRate_);
                cowbellVoice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentCowbell], sampleRate_);
                hiHatVoice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentClosedHat] || voiceHasPLock_[DSInstrumentOpenHat], sampleRate_);
                fmVoice_.updateLiveParams(liveVP, voiceHasPLock_[DSInstrumentFM]);
            }

            // Process all 10 analog voices
            float vKick   = kickVoice_.process(sampleRate_);
            float vSnare1 = snare1Voice_.process(sampleRate_);
            float vSnare2 = snare2Voice_.process(sampleRate_);
            float vTomHi  = tomHiVoice_.process(sampleRate_);
            float vTomLow = tomLowVoice_.process(sampleRate_);
            float vCymbal = cymbalVoice_.process(sampleRate_);
            float vCowbell = cowbellVoice_.process(sampleRate_);
            float vHats   = hiHatVoice_.process(sampleRate_);
            float vFM     = fmVoice_.process(sampleRate_);
            float vMetro  = metroOn ? metroVoice_.process(sampleRate_, metroVol) : 0.0f;

            // Multi-Out Bus Routing (10 Stereo Buses)
            // Classic Mode: Bus 1=Kick, Bus 2=Snares (1+2), Bus 8=Hi-Hats (CH+OH), Bus 9=FM (Toms/Cym/Cow remain in Mix)
            // Extended Mode: Every voice isolated on its own bus (Bus 1..9), with CH+OH sharing Bus 8 for authentic Choke!
            const bool extended      = settings_.multiOutExtendedMode;
            const bool removeFromMix = settings_.removeMultiOutFromMix;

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
            float effDistAmt = activeDistPLock_ ? plockDistAmount_ : distAmount;
            bool effDistOn   = activeDistPLock_ ? plockDistOn_ : distOn;

            float outL = masterDistL_.process(mixL, effDistAmt, effDistOn, sampleRate_) * masterLevel + vMetro;
            float outR = masterDistR_.process(mixR, effDistAmt, effDistOn, sampleRate_) * masterLevel + vMetro;

            // Final safety limiter
            outL = clampf(outL, -1.2f, 1.2f);
            outR = clampf(outR, -1.2f, 1.2f);

            if (outs.busEnabled[0]) {
                if (outs.left[0])  outs.left[0][s]  = outL;
                if (outs.right[0]) outs.right[0][s] = outR;
            }

            float pk = std::max(std::fabs(outL), std::fabs(outR));
            if (pk > blockPeak) blockPeak = pk;
        }

        // Update peak meter
        float prevPeak = peakMeterMix_.load(std::memory_order_relaxed);
        peakMeterMix_.store(std::max(blockPeak, prevPeak * 0.92f), std::memory_order_relaxed);
    }

private:
    VoiceParams captureBaseVoiceParams() const {
        VoiceParams vp;
        for (size_t i = 0; i < DSParamMaxAddress; ++i) {
            vp.values[i] = params_[i].load(std::memory_order_relaxed);
        }
        return vp;
    }

    bool isTrackAudible(int inst) const {
        bool anySolo = false;
        for (int i = 0; i < DSInstrumentCount; ++i) {
            if (params_[DSParamSoloKick + i].load(std::memory_order_relaxed) >= 0.5f) {
                anySolo = true;
                break;
            }
        }
        if (anySolo) {
            return params_[DSParamSoloKick + inst].load(std::memory_order_relaxed) >= 0.5f;
        }
        return params_[DSParamMuteKick + inst].load(std::memory_order_relaxed) < 0.5f;
    }

    void triggerVoiceInternal(int inst, float vel, bool isAccent, bool isColor, const VoiceParams& vp, bool hasPLock) {
        if (inst < 0 || inst >= DSInstrumentCount) return;
        voiceHasPLock_[inst] = hasPLock;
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
                tomHiVoice_.trigger(vel, isAccent, isColor, vp);
                break;
            case DSInstrumentTomLow:
                tomLowVoice_.trigger(vel, isAccent, isColor, vp);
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
                fmVoice_.trigger(vel, isAccent, isColor, vp);
                break;
            default:
                break;
        }
    }

    void scheduleTrigger(int32_t sampleOffset, int inst, float vel, bool isAccent, bool isColor,
                         const PLockEntry* plocks, uint8_t plockCount) {
        for (int i = 0; i < kMaxScheduledTriggers; ++i) {
            if (!scheduled_[i].active) {
                auto& t = scheduled_[i];
                t.active = true;
                t.sampleOffset = std::max(0, sampleOffset);
                t.instrument = inst;
                t.velocity = vel;
                t.accent = isAccent;
                t.color = isColor;
                t.hasPLocks = (plockCount > 0 && plocks != nullptr);
                t.plockCount = t.hasPLocks ? std::min<uint8_t>(plockCount, kMaxPLocksPerStep) : 0;
                for (uint8_t k = 0; k < t.plockCount; ++k) {
                    t.plocks[k] = plocks[k];
                }
                return;
            }
        }
    }

    void clearScheduledTriggers() {
        for (auto& t : scheduled_) t.active = false;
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
        activeDistPLock_ = false;
    }

    void syncClockToHostBeat(double hostBeat) {
        totalBeatsPlayed_ = hostBeat;
        std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
        if (!lock.owns_lock()) return;
        const auto& pat = currentPatternConst();
        double stepBeats = beatsPerStep(pat.timeDivision);
        int64_t stepIdx = static_cast<int64_t>(std::floor(hostBeat / stepBeats));
        int32_t mLen = pat.masterLength();
        masterStepCounter_ = static_cast<int32_t>(stepIdx % mLen);
        if (masterStepCounter_ < 0) masterStepCounter_ += mLen;
        currentMasterStep_.store(masterStepCounter_, std::memory_order_relaxed);
        for (int t = 0; t < DSInstrumentCount; ++t) {
            int32_t tLen = pat.effectiveTrackLength(t);
            int32_t ts = static_cast<int32_t>(stepIdx % tLen);
            if (ts < 0) ts += tLen;
            trackStepCounters_[t] = ts;
            currentTrackStep_[t].store(ts, std::memory_order_relaxed);
        }
    }

    void advanceAndScheduleStep(int64_t /*stepTickIndex*/, double stepDurSamples, int32_t masterLen,
                                bool /*polyOn*/, float patSwing, float patRandom, bool rollerActive) {
        std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
        if (!lock.owns_lock()) return;

        // Check end-of-pattern transition (Song Mode or Pending Pattern/Bank switch)
        if (masterStepCounter_ >= masterLen) {
            masterStepCounter_ = 0;
            handleEndOfPatternTransitionLocked();
        }

        const auto& pat = currentPatternConst();
        const int32_t curMasterLen = pat.masterLength();
        if (masterStepCounter_ >= curMasterLen) masterStepCounter_ = 0;
        currentMasterStep_.store(masterStepCounter_, std::memory_order_relaxed);

        // Reset global distortion P-Lock on each step unless re-locked by an active step
        activeDistPLock_ = false;

        for (int inst = 0; inst < DSInstrumentCount; ++inst) {
            const auto& track = pat.tracks[inst];
            const int32_t tLen = pat.effectiveTrackLength(inst);
            int32_t stepIdx = pat.polyrhythm ? (trackStepCounters_[inst] % tLen) : (masterStepCounter_ % tLen);
            currentTrackStep_[inst].store(stepIdx, std::memory_order_relaxed);

            // Advance per-track counter for next step
            trackStepCounters_[inst] = (stepIdx + 1) % tLen;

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
                float roll = (rng_.next() * 0.5f + 0.5f);
                if (shouldFire) {
                    // Slight chance to drop existing note at higher randomness
                    if (roll < rProb * 0.45f) shouldFire = false;
                    // Randomize accent/velocity
                    float velJitter = rng_.next() * rProb * 0.45f;
                    effVel = clampf(effVel + velJitter, 0.15f, 1.0f);
                    if ((rng_.next() * 0.5f + 0.5f) < rProb * 0.35f) effAccent = !effAccent;
                } else {
                    // Chance to invent ghost/random note
                    if (roll < rProb * 0.22f) {
                        shouldFire = true;
                        effVel = 0.45f + 0.45f * (rng_.next() * 0.5f + 0.5f);
                        effAccent = (effVel * 127.0f >= settings_.accentVelocityThreshold);
                    }
                }
                if (shouldFire && settings_.stepRepeatRandomizer) {
                    float srChance = (rProb * settings_.stepRepeatProbability * 0.01f) * 0.5f;
                    if ((rng_.next() * 0.5f + 0.5f) < srChance) {
                        effRepeats = 1 + (static_cast<int>((rng_.next() * 0.5f + 0.5f) * 4.0f) % 4);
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

            // Shift Timing (-50%..+50% of step duration; clamp negative safely to 0 for realtime lookahead-free playback)
            double shiftSamples = (static_cast<double>(ev.shiftTiming) / 100.0) * stepDurSamples;
            int32_t baseOffset = std::max<int32_t>(0, static_cast<int32_t>(std::llround(swingDelaySamples + shiftSamples)));

            // Check if this step locks Master Distortion parameters
            for (uint8_t k = 0; k < ev.plockCount; ++k) {
                if (ev.plocks[k].paramID == DSParamMasterDistortion) {
                    activeDistPLock_ = true;
                    plockDistAmount_ = ev.plocks[k].value;
                    plockDistOn_ = getParameter(DSParamMasterDistortionOn) >= 0.5f;
                } else if (ev.plocks[k].paramID == DSParamMasterDistortionOn) {
                    activeDistPLock_ = true;
                    plockDistOn_ = ev.plocks[k].value >= 0.5f;
                    plockDistAmount_ = getParameter(DSParamMasterDistortion);
                }
            }

            // Schedule main hit + any Step Repeats (1..4 equal subdivisions within the step!)
            for (int r = 0; r < effRepeats; ++r) {
                int32_t subOffset = baseOffset + static_cast<int32_t>(std::llround((stepDurSamples * r) / effRepeats));
                scheduleTrigger(subOffset, inst, effVel, effAccent, stepColor,
                                ev.plockCount > 0 ? ev.plocks.data() : nullptr, ev.plockCount);
            }
        }

        ++masterStepCounter_;
    }

    void handleEndOfPatternTransitionLocked() {
        if (songMode_.load(std::memory_order_relaxed)) {
            const auto& song = songs_[activeSong()];
            if (song.length > 0) {
                int nextSongIdx = (currentSongStep_.load(std::memory_order_relaxed) + 1) % song.length;
                currentSongStep_.store(nextSongIdx, std::memory_order_relaxed);
                const auto& entry = song.entries[nextSongIdx];
                activeBank_.store(std::clamp<int>(entry.bank, 0, kNumBanks - 1), std::memory_order_relaxed);
                activePattern_.store(std::clamp<int>(entry.pattern, 0, kPatternsPerBank - 1), std::memory_order_relaxed);
                syncPatternParamsToAtomicsLocked();
                return;
            }
        }

        int pb = pendingBank_.load(std::memory_order_relaxed);
        int pp = pendingPattern_.load(std::memory_order_relaxed);
        if (pb >= 0 || pp >= 0) {
            if (pb >= 0) {
                activeBank_.store(pb, std::memory_order_relaxed);
                pendingBank_.store(-1, std::memory_order_relaxed);
            }
            if (pp >= 0) {
                activePattern_.store(pp, std::memory_order_relaxed);
                pendingPattern_.store(-1, std::memory_order_relaxed);
            }
            for (int t = 0; t < DSInstrumentCount; ++t) trackStepCounters_[t] = 0;
            syncPatternParamsToAtomicsLocked();
        }
    }

    void syncPatternParamsToAtomicsLocked() {
        const auto& pat = currentPatternConst();
        params_[DSParamActiveBank].store(static_cast<float>(activeBank()), std::memory_order_relaxed);
        params_[DSParamActivePattern].store(static_cast<float>(activePattern()), std::memory_order_relaxed);
        params_[DSParamPolyrhythmOn].store(pat.polyrhythm ? 1.0f : 0.0f, std::memory_order_relaxed);
        params_[DSParamGlobalSwing].store(pat.swing, std::memory_order_relaxed);
        params_[DSParamGlobalRandom].store(pat.random, std::memory_order_relaxed);
        if (!settings_.globalBPM) {
            params_[DSParamTempoBPM].store(pat.tempoBPM, std::memory_order_relaxed);
        }
    }

    void recordHitToPattern(int inst, float vel, bool isAccent, bool isColor) {
        std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
        if (!lock.owns_lock()) return;
        auto& pat = currentPatternMut();
        int len = pat.effectiveTrackLength(inst);
        int cur = currentTrackStep_[inst].load(std::memory_order_relaxed) % len;
        auto& st = pat.tracks[inst].steps[cur];
        st.active = true;
        st.accent = isAccent;
        if (inst != DSInstrumentCowbell && isColor) {
            st.color = true;
        }
        st.velocity = static_cast<uint8_t>(std::clamp<int>(static_cast<int>(std::lround(vel * 127.0f)), 1, 127));
        if (settings_.unquantizedRecord) {
            double stepBeats = beatsPerStep(pat.timeDivision);
            double frac = std::fmod(totalBeatsPlayed_, stepBeats) / stepBeats; // 0..1
            int shiftPct = static_cast<int>(std::lround((frac - 0.5) * 100.0));
            st.shiftTiming = static_cast<int8_t>(std::clamp(shiftPct, -50, 50));
        } else {
            st.shiftTiming = 0;
        }
    }

    double sampleRate_ = 44100.0;
    std::array<std::atomic<float>, DSParamMaxAddress> params_{};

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
    bool voiceHasPLock_[DSInstrumentCount] = {};

    // Active Master Distortion P-Lock state
    bool activeDistPLock_ = false;
    float plockDistAmount_ = 0.0f;
    bool plockDistOn_ = false;

    // Sequencer data
    std::mutex stateMutex_;
    std::array<std::array<PatternData, kPatternsPerBank>, kNumBanks> banks_{};
    std::array<std::array<PatternData, kPatternsPerBank>, kNumBanks> savedBanks_{};
    std::array<SongData, kNumSongs> songs_{};
    std::array<SongData, kNumSongs> savedSongs_{};
    DeviceSettings settings_{};

    // Playback state
    std::atomic<bool> isPlaying_{false};
    std::atomic<bool> isRecording_{false};
    std::atomic<bool> justStarted_{false};
    std::atomic<bool> liveEraseHeld_{false};
    std::atomic<bool> songMode_{false};
    std::atomic<int> activeBank_{0};
    std::atomic<int> activePattern_{0};
    std::atomic<int> pendingBank_{-1};
    std::atomic<int> pendingPattern_{-1};
    std::atomic<int> activeSong_{0};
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
    double looperAnchorBeat_ = 0.0;
    double looperPhaseBeats_ = 0.0;
    NoiseGen rng_;

    std::array<ScheduledTrigger, kMaxScheduledTriggers> scheduled_{};
};

} // namespace drumsoup
