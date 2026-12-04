#pragma once

#include <array>
#include <cstdint>
#include <cstring>
#include <cmath>
#include <algorithm>
#include "DrumSoupParameters.h"
#include "DrumSoupVoices.hpp"

namespace drumsoup {

static constexpr int kNumBanks         = 4;
static constexpr int kPatternsPerBank  = 16;
static constexpr int kMaxSteps         = 64;
static constexpr int kNumSongs         = 16;
static constexpr int kMaxSongEntries   = 16;
static constexpr int kMaxPLocksPerStep = 8;

struct PLockEntry {
    bool operator==(const PLockEntry&) const = default;

    uint16_t paramID = 0xFFFF;
    float value = 0.0f;

    bool isValid() const { return paramID < DSParamMaxAddress; }
};

struct StepEvent {
    bool operator==(const StepEvent&) const = default;

    bool active = false;
    bool accent = false;
    bool color  = false;
    uint8_t velocity = 96;      // 1..127
    int8_t shiftTiming = 0;     // -50..+50 (%)
    uint8_t stepRepeat = 1;     // 1..4
    uint8_t plockCount = 0;
    std::array<PLockEntry, kMaxPLocksPerStep> plocks{};

    void clearPLocks() {
        plockCount = 0;
        plocks.fill({});
    }

    bool setPLock(DrumSoupParamID pid, float val) {
        uint16_t id = static_cast<uint16_t>(pid);
        for (uint8_t i = 0; i < plockCount; ++i) {
            if (plocks[i].paramID == id) {
                plocks[i].value = val;
                return true;
            }
        }
        if (plockCount < kMaxPLocksPerStep) {
            plocks[plockCount].paramID = id;
            plocks[plockCount].value = val;
            ++plockCount;
            return true;
        }
        return false;
    }

    bool removePLock(DrumSoupParamID pid) {
        uint16_t id = static_cast<uint16_t>(pid);
        for (uint8_t i = 0; i < plockCount; ++i) {
            if (plocks[i].paramID == id) {
                for (uint8_t j = i; j + 1 < plockCount; ++j) {
                    plocks[j] = plocks[j + 1];
                }
                --plockCount;
                plocks[plockCount] = {};
                return true;
            }
        }
        return false;
    }

    bool findPLock(DrumSoupParamID pid, float& outVal) const {
        uint16_t id = static_cast<uint16_t>(pid);
        for (uint8_t i = 0; i < plockCount; ++i) {
            if (plocks[i].paramID == id) {
                outVal = plocks[i].value;
                return true;
            }
        }
        return false;
    }

    void reset() {
        active = false;
        accent = false;
        color = false;
        velocity = 96;
        shiftTiming = 0;
        stepRepeat = 1;
        clearPLocks();
    }
};

struct TrackData {
    bool operator==(const TrackData&) const = default;

    int32_t length = 16;          // 1..64 (used in Polyrhythm mode)
    float swing = 50.0f;          // 50..75
    bool swingCurrentTrack = false;
    float random = 0.0f;          // 0..100
    bool randomCurrentTrack = false;
    std::array<StepEvent, kMaxSteps> steps{};

    void clear(bool keepColor = false) {
        for (auto& s : steps) {
            bool oldColor = s.color;
            s.reset();
            if (keepColor) s.color = oldColor;
        }
    }
};

struct PatternData {
    bool operator==(const PatternData&) const = default;

    int32_t length = 16; // 1..64
    DrumSoupTimeDivision timeDivision = DSTimeDiv1_16;
    bool polyrhythm = false;
    float tempoBPM = 120.0f;
    float swing = 50.0f;  // 50..75
    float random = 0.0f;  // 0..100
    std::array<TrackData, DSInstrumentCount> tracks{};

    void clear() {
        length = 16;
        timeDivision = DSTimeDiv1_16;
        polyrhythm = false;
        tempoBPM = 120.0f;
        swing = 50.0f;
        random = 0.0f;
        for (auto& t : tracks) {
            t.length = 16;
            t.swing = 50.0f;
            t.swingCurrentTrack = false;
            t.random = 0.0f;
            t.randomCurrentTrack = false;
            t.clear(false);
        }
    }

    bool hasAnyEvents() const {
        for (const auto& t : tracks) {
            for (int i = 0; i < kMaxSteps; ++i) {
                if (t.steps[i].active) return true;
            }
        }
        return false;
    }

    int32_t effectiveTrackLength(int trackIdx) const {
        if (polyrhythm) {
            return std::clamp(tracks[trackIdx].length, 1, kMaxSteps);
        }
        return std::clamp(length, 1, kMaxSteps);
    }

    int32_t masterLength() const {
        if (!polyrhythm) return std::clamp(length, 1, kMaxSteps);
        int32_t maxLen = 1;
        for (const auto& t : tracks) {
            maxLen = std::max(maxLen, std::clamp(t.length, 1, kMaxSteps));
        }
        return maxLen;
    }

    // Shift + >> : copy existing steps and append up to 64 (exact manual p. 66 logic!)
    void extendByCopying() {
        int32_t curLen = std::clamp(length, 1, kMaxSteps);
        if (curLen >= kMaxSteps) return;
        int32_t copyChunk = (curLen < 32) ? curLen : 16;
        int32_t newLen = std::min(kMaxSteps, curLen + copyChunk);
        for (auto& t : tracks) {
            for (int32_t dst = curLen; dst < newLen; ++dst) {
                int32_t src = (dst - curLen) % copyChunk;
                t.steps[dst] = t.steps[src];
            }
            if (!polyrhythm) t.length = newLen;
        }
        length = newLen;
    }
};

struct SongEntry {
    bool operator==(const SongEntry&) const = default;
    uint8_t bank = 0;    // 0..3
    uint8_t pattern = 0; // 0..15
};

struct SongData {
    bool operator==(const SongData&) const = default;
    int32_t length = 0; // 0..16
    std::array<SongEntry, kMaxSongEntries> entries{};

    void clear() {
        length = 0;
        for (auto& e : entries) { e.bank = 0; e.pattern = 0; }
    }
};

struct DeviceSettings {
    bool operator==(const DeviceSettings&) const = default;
    DrumSoupSyncMode syncMode = DSSyncHost;
    bool globalBPM = true;
    bool waitToLoadPattern = true; // At End
    bool nextBankImmediate = false;
    DrumSoupPauseMode pauseMode = DSPauseFromBeginning;
    DrumSoupMuteSoloMode muteSoloMode = DSMuteSoloToggle;
    uint8_t accentVelocityThreshold = 110;
    bool stepRepeatRandomizer = false;
    float stepRepeatProbability = 100.0f; // 0..100
    DrumSoupMetroDivision metroDivision = DSMetroDiv1_4;
    bool unquantizedRecord = false;
    bool localControl = true;
    bool removeMultiOutFromMix = true; // Like hardware: active individual outs are removed from Main Mix
    bool multiOutExtendedMode = true;  // true = 10 buses (all instruments isolated, CH+OH shared for Choke); false = Classic 5-bus hardware homage
    uint8_t midiChannel = 0; // 0 = Omni, 1..16

    // Default DrumBrute Impact Drum Map (manual p. 103: 36-45 normal, 48-57 colored; Cowbell Color added at 54)
    std::array<uint8_t, DSInstrumentCount> drumMapNormal = {36, 37, 38, 39, 40, 41, 42, 43, 44, 45};
    std::array<uint8_t, DSInstrumentCount> drumMapColor  = {48, 49, 50, 51, 52, 53, 54, 55, 56, 57};
};

// Beat duration of 1 step for each Time Division (quarter note = 1.0 beat)
inline double beatsPerStep(DrumSoupTimeDivision div) {
    switch (div) {
        case DSTimeDiv1_8:   return 0.5;
        case DSTimeDiv1_8T:  return 1.0 / 3.0;
        case DSTimeDiv1_16:  return 0.25;
        case DSTimeDiv1_16T: return 1.0 / 6.0;
        case DSTimeDiv1_32:  return 0.125;
    }
    return 0.25;
}

inline double beatsPerMetroClick(DrumSoupMetroDivision div) {
    switch (div) {
        case DSMetroDiv1_4:   return 1.0;
        case DSMetroDiv1_4T:  return 2.0 / 3.0;
        case DSMetroDiv1_8:   return 0.5;
        case DSMetroDiv1_8T:  return 1.0 / 3.0;
        case DSMetroDiv1_16:  return 0.25;
        case DSMetroDiv1_16T: return 1.0 / 6.0;
        case DSMetroDiv1_32:  return 0.125;
    }
    return 1.0;
}

inline double touchStripIntervalBeats(int seg) {
    switch (seg) {
        case 1: return 1.0;    // 1/4
        case 2: return 0.5;    // 1/8
        case 3: return 0.25;   // 1/16
        case 4: return 0.125;  // 1/32
        default: return 0.25;
    }
}

struct ScheduledTrigger {
    uint64_t sampleOffset = 0;
    uint64_t sequence = 0;
    int32_t instrument = 0;
    float velocity = 0.8f;
    bool accent = false;
    bool color = false;
    uint8_t plockCount = 0;
    std::array<PLockEntry, kMaxPLocksPerStep> plocks{};
};

// Populate Bank A Patterns 1-4 with musical factory patterns showcasing DrumSoup!
inline void loadFactoryPatterns(std::array<std::array<PatternData, kPatternsPerBank>, kNumBanks>& banks,
                                std::array<SongData, kNumSongs>& songs) {
    for (auto& b : banks) {
        for (auto& p : b) p.clear();
    }
    for (auto& s : songs) s.clear();

    // Bank A, Pattern 1: Impact Electro (16 steps, Color, Accent, P-Locks on FM & Kick!)
    {
        auto& p = banks[0][0];
        p.length = 16;
        p.tempoBPM = 124.0f;
        p.swing = 53.0f;

        // Kick: 1, 5, 9, 13 + syncopated driven kick on 15
        int kicks[] = {0, 4, 8, 12, 14};
        for (int s : kicks) {
            p.tracks[DSInstrumentKick].steps[s].active = true;
            p.tracks[DSInstrumentKick].steps[s].velocity = (s == 0 || s == 8) ? 120 : 98;
            p.tracks[DSInstrumentKick].steps[s].accent = (s == 0 || s == 8);
        }
        p.tracks[DSInstrumentKick].steps[14].color = true; // Driven pickup kick!
        p.tracks[DSInstrumentKick].steps[14].setPLock(DSParamKickPitch, 0.56f);

        // Snare 1: 5, 13 (Body color on 13)
        p.tracks[DSInstrumentSnare1].steps[4].active = true;
        p.tracks[DSInstrumentSnare1].steps[4].accent = true;
        p.tracks[DSInstrumentSnare1].steps[12].active = true;
        p.tracks[DSInstrumentSnare1].steps[12].accent = true;
        p.tracks[DSInstrumentSnare1].steps[12].color = true;

        // Snare 2 (Clap color on 13 + ghost on 16 with repeat 2)
        p.tracks[DSInstrumentSnare2].steps[12].active = true;
        p.tracks[DSInstrumentSnare2].steps[12].color = true;
        p.tracks[DSInstrumentSnare2].steps[15].active = true;
        p.tracks[DSInstrumentSnare2].steps[15].color = true;
        p.tracks[DSInstrumentSnare2].steps[15].stepRepeat = 2;

        // Closed Hat: 16th groove with accents and CH Decay color on offbeats
        for (int s = 0; s < 16; ++s) {
            if (s == 2 || s == 10) continue; // open hat slots
            p.tracks[DSInstrumentClosedHat].steps[s].active = true;
            p.tracks[DSInstrumentClosedHat].steps[s].accent = (s % 4 == 0);
            p.tracks[DSInstrumentClosedHat].steps[s].color = (s % 4 == 3);
        }
        // Open Hat on 3 & 11 (choked by CH on 4 & 12!)
        p.tracks[DSInstrumentOpenHat].steps[2].active = true;
        p.tracks[DSInstrumentOpenHat].steps[10].active = true;
        p.tracks[DSInstrumentOpenHat].steps[10].color = true;

        // FM Drum percussive melody using Parameter Locks!
        int fmSteps[] = {3, 6, 11, 15};
        float fmPitches[] = {0.28f, 0.46f, 0.62f, 0.35f};
        for (int i = 0; i < 4; ++i) {
            auto& st = p.tracks[DSInstrumentFM].steps[fmSteps[i]];
            st.active = true;
            st.color = (i == 2);
            st.setPLock(DSParamFMCarrierPitch, fmPitches[i]);
            st.setPLock(DSParamFMAmount, 0.35f + 0.15f * i);
        }
    }

    // Bank A, Pattern 2: Broken Brute Beat (Swing 60%, Toms + Cowbell)
    {
        auto& p = banks[0][1];
        p.length = 16;
        p.tempoBPM = 112.0f;
        p.swing = 60.0f;
        int kicks[] = {0, 3, 6, 10, 14};
        for (int s : kicks) {
            p.tracks[DSInstrumentKick].steps[s].active = true;
            p.tracks[DSInstrumentKick].steps[s].accent = (s == 0 || s == 10);
        }
        p.tracks[DSInstrumentSnare1].steps[4].active = true;
        p.tracks[DSInstrumentSnare1].steps[4].accent = true;
        p.tracks[DSInstrumentSnare1].steps[12].active = true;
        p.tracks[DSInstrumentSnare1].steps[12].accent = true;
        p.tracks[DSInstrumentSnare2].steps[7].active = true;
        p.tracks[DSInstrumentSnare2].steps[9].active = true;
        p.tracks[DSInstrumentTomHi].steps[11].active = true;
        p.tracks[DSInstrumentTomLow].steps[13].active = true;
        p.tracks[DSInstrumentTomLow].steps[15].active = true;
        p.tracks[DSInstrumentCowbell].steps[2].active = true;
        p.tracks[DSInstrumentCowbell].steps[8].active = true;
        for (int s = 0; s < 16; s += 2) {
            p.tracks[DSInstrumentClosedHat].steps[s].active = true;
        }
        p.tracks[DSInstrumentOpenHat].steps[14].active = true;
    }

    // Bank A, Pattern 3: Polyrhythmic Hypno-FM (5/16 FM, 7/16 Tom, 16/16 Kick/Hats)
    {
        auto& p = banks[0][2];
        p.length = 16;
        p.polyrhythm = true;
        p.tempoBPM = 128.0f;
        for (int t = 0; t < DSInstrumentCount; ++t) p.tracks[t].length = 16;

        for (int s = 0; s < 16; s += 4) {
            p.tracks[DSInstrumentKick].steps[s].active = true;
            p.tracks[DSInstrumentKick].steps[s].accent = (s == 0);
        }
        p.tracks[DSInstrumentFM].length = 5;
        p.tracks[DSInstrumentFM].steps[0].active = true;
        p.tracks[DSInstrumentFM].steps[0].setPLock(DSParamFMCarrierPitch, 0.30f);
        p.tracks[DSInstrumentFM].steps[2].active = true;
        p.tracks[DSInstrumentFM].steps[2].color = true;
        p.tracks[DSInstrumentFM].steps[2].setPLock(DSParamFMCarrierPitch, 0.65f);

        p.tracks[DSInstrumentTomHi].length = 7;
        p.tracks[DSInstrumentTomHi].steps[0].active = true;
        p.tracks[DSInstrumentTomHi].steps[4].active = true;

        p.tracks[DSInstrumentClosedHat].length = 12;
        for (int s = 0; s < 12; s += 2) p.tracks[DSInstrumentClosedHat].steps[s].active = true;
        p.tracks[DSInstrumentClosedHat].steps[3].active = true;
        p.tracks[DSInstrumentClosedHat].steps[3].stepRepeat = 3;
    }

    // Bank A, Pattern 4: Industrial Fill & Step Repeats
    {
        auto& p = banks[0][3];
        p.length = 16;
        p.tempoBPM = 134.0f;
        int kicks[] = {0, 4, 8, 12};
        for (int s : kicks) {
            p.tracks[DSInstrumentKick].steps[s].active = true;
            p.tracks[DSInstrumentKick].steps[s].color = true;
            p.tracks[DSInstrumentKick].steps[s].accent = true;
        }
        p.tracks[DSInstrumentSnare2].steps[4].active = true;
        p.tracks[DSInstrumentSnare2].steps[4].color = true;
        p.tracks[DSInstrumentSnare2].steps[12].active = true;
        p.tracks[DSInstrumentSnare2].steps[12].color = true;
        p.tracks[DSInstrumentSnare1].steps[14].active = true;
        p.tracks[DSInstrumentSnare1].steps[14].stepRepeat = 2;
        p.tracks[DSInstrumentSnare1].steps[15].active = true;
        p.tracks[DSInstrumentSnare1].steps[15].stepRepeat = 4;
        p.tracks[DSInstrumentCymbal].steps[0].active = true;
        p.tracks[DSInstrumentCymbal].steps[0].color = true;
    }

    // Factory Song 1: A1 -> A1 -> A2 -> A4
    songs[0].length = 4;
    songs[0].entries[0] = {0, 0};
    songs[0].entries[1] = {0, 0};
    songs[0].entries[2] = {0, 1};
    songs[0].entries[3] = {0, 3};
}

} // namespace drumsoup
