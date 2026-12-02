#ifndef DRUMSOUP_PARAMETERS_H
#define DRUMSOUP_PARAMETERS_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum : uint64_t {
    // 1. Kick (0..5)
    DSParamKickDecay        = 0,
    DSParamKickPitch        = 1,
    DSParamKickLevel        = 2,
    DSParamKickColor        = 3,  // Drive
    DSParamKickPunch        = 4,  // Pitch sweep depth & beater transient
    DSParamKickSub          = 5,  // Harmonic / sub body weight

    // 2. Snare 1 (10..14)
    DSParamSnare1Decay      = 10,
    DSParamSnare1ToneSnap   = 11,
    DSParamSnare1Level      = 12,
    DSParamSnare1Color      = 13, // Body
    DSParamSnare1Pitch      = 14, // Body tuning

    // 3. Snare 2 (20..24)
    DSParamSnare2Decay      = 20,
    DSParamSnare2Tone       = 21,
    DSParamSnare2Level      = 22,
    DSParamSnare2Color      = 23, // Clap
    DSParamSnare2Pitch      = 24, // Core / Clap formant tuning

    // 4. Tom Hi (30..34) — Fully Independent!
    DSParamTomHiPitch       = 30,
    DSParamTomHiDecay       = 31,
    DSParamTomHiSweep       = 32,
    DSParamTomHiLevel       = 33,
    DSParamTomHiColor       = 34, // Extended Decay

    // 5. Tom Low (35..39) — Fully Independent!
    DSParamTomLowPitch      = 35,
    DSParamTomLowDecay      = 36,
    DSParamTomLowSweep      = 37,
    DSParamTomLowLevel      = 38,
    DSParamTomLowColor      = 39, // Extended Decay

    // 6. Cymbal (40..44) — Fully Independent!
    DSParamCymDecay         = 40,
    DSParamCymPitch         = 41, // Metallic bank shimmer pitch
    DSParamCymTone          = 42, // Filter brightness
    DSParamCymLevel         = 43,
    DSParamCymColor         = 44, // Cymbal Tone harmonics

    // 7. Cowbell (45..49) — Fully Independent!
    DSParamCowPitch         = 45,
    DSParamCowDecay         = 46,
    DSParamCowTone          = 47,
    DSParamCowLevel         = 48,
    DSParamCowColor         = 49, // Ring / Analog Grit

    // 8. Closed Hat (50..54)
    DSParamClosedHatTone    = 50,
    DSParamClosedHatDecay   = 51,
    DSParamClosedHatMetal   = 52, // Metallic vs noise blend
    DSParamClosedHatLevel   = 53,
    DSParamClosedHatColor   = 54, // CH Decay boost

    // 9. Open Hat (60..64)
    DSParamOpenHatTone      = 60,
    DSParamOpenHatDecay     = 61,
    DSParamOpenHatMetal     = 62,
    DSParamOpenHatLevel     = 63,
    DSParamOpenHatColor     = 64, // Harmonics

    // 10. FM Drum (70..76)
    DSParamFMModPitch       = 70,
    DSParamFMAmount         = 71,
    DSParamFMDecay          = 72,
    DSParamFMCarrierPitch   = 73,
    DSParamFMLevel          = 74,
    DSParamFMColor          = 75, // Pitch Env
    DSParamFMFeedback       = 76, // Analog FM grit / self-feedback

    // Output Circuit & Metronome (80..84)
    DSParamMasterDistortion   = 80,
    DSParamMasterDistortionOn = 81,
    DSParamMasterLevel        = 82,
    DSParamMetroVolume        = 83,
    DSParamMetroOn            = 84,

    // Sequencer & Groove Automation (90..99)
    DSParamTempoBPM         = 90,
    DSParamGlobalSwing      = 91,
    DSParamGlobalRandom     = 92,
    DSParamTouchStripMode   = 93, // 0 = Looper, 1 = Roller
    DSParamTouchStripSeg    = 94, // 0 = Off, 1 = 1/4, 2 = 1/8, 3 = 1/16, 4 = 1/32
    DSParamActiveBank       = 95, // 0..3 (A..D)
    DSParamActivePattern    = 96, // 0..15
    DSParamActiveSong       = 97, // 0..15
    DSParamSongModeOn       = 98, // 0/1
    DSParamPolyrhythmOn     = 99, // 0/1

    // Per-Track Mute (100..109)
    DSParamMuteKick         = 100,
    DSParamMuteSnare1       = 101,
    DSParamMuteSnare2       = 102,
    DSParamMuteTomHi        = 103,
    DSParamMuteTomLow       = 104,
    DSParamMuteCymbal       = 105,
    DSParamMuteCowbell      = 106,
    DSParamMuteClosedHat    = 107,
    DSParamMuteOpenHat      = 108,
    DSParamMuteFM           = 109,

    // Per-Track Solo (110..119)
    DSParamSoloKick         = 110,
    DSParamSoloSnare1       = 111,
    DSParamSoloSnare2       = 112,
    DSParamSoloTomHi        = 113,
    DSParamSoloTomLow       = 114,
    DSParamSoloCymbal       = 115,
    DSParamSoloCowbell      = 116,
    DSParamSoloClosedHat    = 117,
    DSParamSoloOpenHat      = 118,
    DSParamSoloFM           = 119,

    DSParamMaxAddress       = 128
} DrumSoupParamID;

typedef enum : int32_t {
    DSInstrumentKick      = 0,
    DSInstrumentSnare1    = 1,
    DSInstrumentSnare2    = 2,
    DSInstrumentTomHi     = 3,
    DSInstrumentTomLow    = 4,
    DSInstrumentCymbal    = 5,
    DSInstrumentCowbell   = 6,
    DSInstrumentClosedHat = 7,
    DSInstrumentOpenHat   = 8,
    DSInstrumentFM        = 9,
    DSInstrumentCount     = 10
} DrumSoupInstrumentID;

typedef enum : int32_t {
    DSTimeDiv1_8   = 0,
    DSTimeDiv1_8T  = 1,
    DSTimeDiv1_16  = 2,
    DSTimeDiv1_16T = 3,
    DSTimeDiv1_32  = 4
} DrumSoupTimeDivision;

typedef enum : int32_t {
    DSMetroDiv1_4   = 0,
    DSMetroDiv1_4T  = 1,
    DSMetroDiv1_8   = 2,
    DSMetroDiv1_8T  = 3,
    DSMetroDiv1_16  = 4,
    DSMetroDiv1_16T = 5,
    DSMetroDiv1_32  = 6
} DrumSoupMetroDivision;

typedef enum : int32_t {
    DSSyncInternal = 0,
    DSSyncHost     = 1
} DrumSoupSyncMode;

typedef enum : int32_t {
    DSPauseFromCurrent   = 0,
    DSPauseFromBeginning = 1
} DrumSoupPauseMode;

typedef enum : int32_t {
    DSMuteSoloToggle = 0,
    DSMuteSoloLatch  = 1
} DrumSoupMuteSoloMode;

#ifdef __cplusplus
}
#endif

#endif // DRUMSOUP_PARAMETERS_H
