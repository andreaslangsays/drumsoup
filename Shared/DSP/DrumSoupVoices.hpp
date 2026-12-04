#pragma once

#include <cmath>
#include <cstdint>
#include <algorithm>
#include <array>
#include "DrumSoupParameters.h"

namespace drumsoup {

static constexpr double kTwoPi = 6.283185307179586476925286766559;
static constexpr double kPi    = 3.141592653589793238462643383279;

inline float clampf(float x, float lo, float hi) {
    return x < lo ? lo : (x > hi ? hi : x);
}

inline double clampd(double x, double lo, double hi) {
    return x < lo ? lo : (x > hi ? hi : x);
}

// PolyBLEP corrects the discontinuities of the two edges of a square wave.
inline float bandlimitedSquare(double phase, double step) {
    auto edge = [step](double position) {
        if (position < step) {
            double t = position / step;
            return (t + t) - t * t - 1.0;
        }
        if (position > 1.0 - step) {
            double t = (position - 1.0) / step;
            return t * t + (t + t) + 1.0;
        }
        return 0.0;
    };
    double opposite = phase + 0.5;
    if (opposite >= 1.0) opposite -= 1.0;
    return static_cast<float>((phase < 0.5 ? 1.0 : -1.0) + edge(phase) - edge(opposite));
}

struct NoiseGen {
    uint32_t state = 0x12345678u;

    inline void seed(uint32_t s) { state = s ? s : 0xCAFEBABEu; }

    inline float next() {
        uint32_t x = state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        state = x;
        return static_cast<float>(static_cast<int32_t>(x)) * (1.0f / 2147483648.0f);
    }
};

struct SVFilter {
    float ic1eq = 0.0f;
    float ic2eq = 0.0f;
    float g = 0.1f;
    float k = 1.0f;
    float a1 = 0.0f, a2 = 0.0f, a3 = 0.0f;
    float lastCutoff = -1.0f, lastQ = -1.0f;
    double lastRate = -1.0;

    inline void reset() {
        ic1eq = 0.0f;
        ic2eq = 0.0f;
    }

    inline void setParams(float cutoffHz, float q, double sampleRate) {
        if (cutoffHz == lastCutoff && q == lastQ && sampleRate == lastRate) return;
        lastCutoff = cutoffHz;
        lastQ = q;
        lastRate = sampleRate;
        float maxCut = static_cast<float>(sampleRate * 0.44);
        float fc = clampf(cutoffHz, 20.0f, maxCut);
        float rq = clampf(q, 0.5f, 18.0f);
        g = std::tan(static_cast<float>(kPi) * fc / static_cast<float>(sampleRate));
        k = 1.0f / rq;
        a1 = 1.0f / (1.0f + g * (g + k));
        a2 = g * a1;
        a3 = g * a2;
    }

    struct Outputs {
        float lp, bp, hp;
    };

    inline Outputs process(float v0) {
        float v3 = v0 - ic2eq;
        float v1 = a1 * ic1eq + a2 * v3;
        float v2 = ic2eq + a2 * ic1eq + a3 * v3;
        ic1eq = 2.0f * v1 - ic1eq;
        ic2eq = 2.0f * v2 - ic2eq;
        float lp = v2;
        float bp = v1;
        float hp = v0 - k * v1 - v2;
        return {lp, bp, hp};
    }
};

struct VoiceParams {
    float values[DSParamMaxAddress];

    inline float get(DrumSoupParamID pid) const {
        return values[static_cast<size_t>(pid)];
    }
};

// ---------------------------------------------------------------------------
// 1. KICK VOICE (Decay, Pitch, Punch, Sub, Level, Color = Drive)
// ---------------------------------------------------------------------------
struct KickVoice {
    bool active = false;
    double phase = 0.0;
    double timeSec = 0.0;
    float ampEnv = 0.0f;
    float pitchEnv = 0.0f;
    float clickEnv = 0.0f;
    float velocity = 1.0f;
    bool accent = false;
    bool colorDrive = false;
    float decayParam = 0.45f;
    float pitchParam = 0.38f;
    float punchParam = 0.55f;
    float subParam = 0.40f;
    float levelParam = 0.85f;
    NoiseGen noise;
    SVFilter clickFilter;

    void reset() {
        active = false;
        phase = 0.0;
        ampEnv = pitchEnv = clickEnv = 0.0f;
        clickFilter.reset();
        noise.seed(0x9E3779B9u);
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        phase = 0.0;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorDrive = isColor || (p.get(DSParamKickColor) >= 0.5f);
        decayParam = clampf(p.get(DSParamKickDecay), 0.0f, 1.0f);
        pitchParam = clampf(p.get(DSParamKickPitch), 0.0f, 1.0f);
        punchParam = clampf(p.get(DSParamKickPunch), 0.0f, 1.0f);
        subParam   = clampf(p.get(DSParamKickSub), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamKickLevel), 0.0f, 1.0f);
        ampEnv = 1.0f;
        pitchEnv = 1.0f;
        clickEnv = 1.0f;
        clickFilter.setParams(1500.0f + punchParam * 1800.0f, 1.2f, sr);
    }

    void updateLiveParams(const VoiceParams& p, bool hasPLock) {
        if (!hasPLock) {
            decayParam = clampf(p.get(DSParamKickDecay), 0.0f, 1.0f);
            pitchParam = clampf(p.get(DSParamKickPitch), 0.0f, 1.0f);
            punchParam = clampf(p.get(DSParamKickPunch), 0.0f, 1.0f);
            subParam   = clampf(p.get(DSParamKickSub), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamKickLevel), 0.0f, 1.0f);
        }
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        // Authentic DrumBrute Impact Kick Pitch: clean 32 Hz .. 115 Hz fundamental
        float baseFreq = 32.0f * std::pow(3.6f, pitchParam);
        // Controlled analog pitch sweep (Punch controls impact transient + sweep depth)
        float pitchSweepMult = (0.85f + punchParam * 3.4f) * (accent ? 1.18f : 1.0f);
        float pitchDecayTau = (0.011f + punchParam * 0.018f) * (accent ? 1.12f : 1.0f);
        pitchEnv *= std::exp(-dt / pitchDecayTau);

        float instFreq = baseFreq * (1.0f + pitchSweepMult * pitchEnv);
        phase += kTwoPi * instFreq / sr;
        if (phase >= kTwoPi) phase -= kTwoPi;

        // Clean fundamental sine + analog harmonic warmth (Sub thickens low-end weight without detuning Pitch!)
        float fundamental = std::sin(static_cast<float>(phase));
        float secondHarm = std::sin(static_cast<float>(phase * 2.0));
        float thirdHarm = std::sin(static_cast<float>(phase * 3.0));
        float body = fundamental * (1.0f + 0.35f * subParam)
                   + secondHarm * (0.06f + 0.14f * subParam)
                   + thirdHarm * (0.03f * punchParam);

        // Beater transient click scaled by Punch
        clickEnv *= std::exp(-dt / 0.0024f);
        float click = clickFilter.process(noise.next()).bp * clickEnv * (0.08f + 0.58f * punchParam) * (accent ? 1.35f : 1.0f);

        // Authentic wide Amp Decay: 35 ms (super tight) .. 1.35 s (deep booming 808 tail)
        float decayTau = (0.035f + std::pow(decayParam, 1.95f) * 1.32f) * (accent ? 1.20f : 1.0f);
        ampEnv *= std::exp(-dt / decayTau);

        float attack = static_cast<float>(std::min(1.0, timeSec / 0.0003));
        float sig = (body + click) * ampEnv * attack;

        float velGain = (0.62f + 0.38f * velocity) * (accent ? 1.26f : 1.0f);
        sig *= velGain;

        if (colorDrive) {
            // Punchy, aggressive DrumBrute Impact Kick Drive (asymmetrical analog overdrive)
            float driven = sig * 5.2f;
            float asym = std::tanh(driven + 0.24f * driven * driven) - 0.14f * std::tanh(driven * 0.55f);
            sig = asym * 0.94f;
        } else {
            sig = std::tanh(sig * (1.12f + 0.38f * subParam)) * 0.92f;
        }

        if (ampEnv < 0.00025f && timeSec > 0.03) {
            active = false;
            return 0.0f;
        }
        return sig * levelParam * 1.15f;
    }
};

// ---------------------------------------------------------------------------
// 2. SNARE 1 VOICE (Pitch, Decay, Tone/Snap, Level, Color = Body)
// ---------------------------------------------------------------------------
struct Snare1Voice {
    bool active = false;
    double p1 = 0.0, p2 = 0.0;
    double timeSec = 0.0;
    float bodyEnv = 0.0f;
    float snapEnv = 0.0f;
    float pitchEnv = 0.0f;
    float velocity = 1.0f;
    bool accent = false;
    bool colorBody = false;
    float pitchParam = 0.50f;
    float decayParam = 0.42f;
    float toneSnapParam = 0.50f;
    float levelParam = 0.80f;
    NoiseGen noise;
    SVFilter snapBP, snapHP;

    void reset() {
        active = false;
        p1 = p2 = 0.0;
        bodyEnv = snapEnv = pitchEnv = 0.0f;
        snapBP.reset();
        snapHP.reset();
        noise.seed(0x51A7E101u);
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        p1 = p2 = 0.0;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorBody = isColor || (p.get(DSParamSnare1Color) >= 0.5f);
        pitchParam = clampf(p.get(DSParamSnare1Pitch), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamSnare1Decay), 0.0f, 1.0f);
        toneSnapParam = clampf(p.get(DSParamSnare1ToneSnap), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamSnare1Level), 0.0f, 1.0f);
        bodyEnv = 1.0f;
        snapEnv = 1.0f;
        pitchEnv = 1.0f;
        snapBP.setParams((accent ? 2400.0f : 1900.0f) * (0.75f + 0.65f * pitchParam), 1.1f, sr);
        snapHP.setParams(850.0f + pitchParam * 450.0f, 0.85f, sr);
    }

    void updateLiveParams(const VoiceParams& p, bool hasPLock) {
        if (!hasPLock) {
            pitchParam = clampf(p.get(DSParamSnare1Pitch), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamSnare1Decay), 0.0f, 1.0f);
            toneSnapParam = clampf(p.get(DSParamSnare1ToneSnap), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamSnare1Level), 0.0f, 1.0f);
        }
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        // Authentic DrumBrute Impact Snare 1:
        // - Dual resonant woody shell body (Color = Body adds deeper, fatter, longer shell)
        // - Decay controls the SNAP (noise wire) decay length (18 ms .. 580 ms)
        // - Tone/Snap smoothly crossfades from 100% pure Tone (0.0) to 100% pure Snap (1.0)
        float pitchScale = 0.62f * std::pow(2.75f, pitchParam);
        float f1Base = (colorBody ? 148.0f : 182.0f) * pitchScale;
        float f2Base = (colorBody ? 268.0f : 332.0f) * pitchScale;
        pitchEnv *= std::exp(-dt / 0.013f);
        float f1 = f1Base * (1.0f + 0.78f * pitchEnv);
        float f2 = f2Base * (1.0f + 0.48f * pitchEnv);

        p1 += kTwoPi * f1 / sr;
        p2 += kTwoPi * f2 / sr;
        if (p1 >= kTwoPi) p1 -= kTwoPi;
        if (p2 >= kTwoPi) p2 -= kTwoPi;

        float bodyTau = (colorBody ? 0.175f : 0.068f) * (accent ? 1.22f : 1.0f);
        bodyEnv *= std::exp(-dt / bodyTau);
        float bodySig = (std::sin(static_cast<float>(p1)) * 0.76f +
                         std::sin(static_cast<float>(p2)) * 0.36f) * bodyEnv;
        if (colorBody) {
            bodySig = std::tanh(bodySig * 2.2f) * 1.12f;
        }

        float snapTau = (0.018f + std::pow(decayParam, 1.75f) * 0.56f) * (accent ? 1.25f : 1.0f);
        snapEnv *= std::exp(-dt / snapTau);
        float n = noise.next();
        float snapSig = (snapBP.process(n).bp * 0.72f + snapHP.process(n).hp * 0.62f) * snapEnv;

        // True full-range equal-power Tone (left) <-> Snap (right) crossfade!
        float angle = toneSnapParam * static_cast<float>(kPi * 0.5);
        float bodyMix = std::cos(angle) * 1.15f;
        float snapMix = std::sin(angle) * 1.32f;

        float attack = static_cast<float>(std::min(1.0, timeSec / 0.00028));
        float velGain = (0.60f + 0.40f * velocity) * (accent ? 1.30f : 1.0f);
        float sig = std::tanh((bodySig * bodyMix + snapSig * snapMix) * velGain * attack * 1.25f);

        if (bodyEnv < 0.0003f && snapEnv < 0.0003f && timeSec > 0.025) {
            active = false;
            return 0.0f;
        }
        return sig * levelParam * 0.95f;
    }
};

// ---------------------------------------------------------------------------
// 3. SNARE 2 VOICE (Pitch, Decay, Tone, Level, Color = Clap!)
// ---------------------------------------------------------------------------
struct Snare2Voice {
    bool active = false;
    double phase = 0.0;
    double timeSec = 0.0;
    float coreEnv = 0.0f;
    float noiseEnv = 0.0f;
    float velocity = 1.0f;
    bool accent = false;
    bool colorClap = false;
    float pitchParam = 0.50f;
    float decayParam = 0.45f;
    float toneParam = 0.55f;
    float levelParam = 0.78f;
    NoiseGen noise;
    SVFilter toneFilter;
    SVFilter clapFormant;

    void reset() {
        active = false;
        phase = 0.0;
        coreEnv = noiseEnv = 0.0f;
        toneFilter.reset();
        clapFormant.reset();
        noise.seed(0x52A7E202u);
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        phase = 0.0;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorClap = isColor || (p.get(DSParamSnare2Color) >= 0.5f);
        pitchParam = clampf(p.get(DSParamSnare2Pitch), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamSnare2Decay), 0.0f, 1.0f);
        toneParam = clampf(p.get(DSParamSnare2Tone), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamSnare2Level), 0.0f, 1.0f);
        coreEnv = 1.0f;
        noiseEnv = 1.0f;
        updateFilters(sr);
    }

    void updateFilters(double sr) {
        // Authentic DrumBrute Impact Snare 2 Tone: drastic low-to-high resonant filter cutoff sweep!
        // 0.0 = dark/muffled (~280 Hz), 0.5 = punchy mid (~1.8 kHz), 1.0 = sharp/crispy (~10.5 kHz)
        float cutoff = 280.0f * std::pow(37.5f, toneParam);
        toneFilter.setParams(cutoff, colorClap ? 1.95f : 1.55f, sr);
        // Clap formant sweeps cleanly from dark/warm (550 Hz) to snappy/bright (3.4 kHz)
        float clapFreq = 550.0f * std::pow(6.2f, toneParam) * (0.78f + 0.48f * pitchParam);
        clapFormant.setParams(clapFreq, 2.35f, sr);
    }

    void updateLiveParams(const VoiceParams& p, bool hasPLock, double sr) {
        if (!hasPLock) {
            pitchParam = clampf(p.get(DSParamSnare2Pitch), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamSnare2Decay), 0.0f, 1.0f);
            toneParam = clampf(p.get(DSParamSnare2Tone), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamSnare2Level), 0.0f, 1.0f);
            if (active) updateFilters(sr);
        }
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        float n = noise.next();
        float sig = 0.0f;
        float tailTau = (0.032f + std::pow(decayParam, 1.75f) * 0.72f) * (accent ? 1.24f : 1.0f);

        if (colorClap) {
            float burstEnv = 0.0f;
            static constexpr double burstStarts[4] = {0.0, 0.0105, 0.0215, 0.0325};
            for (int b = 0; b < 4; ++b) {
                double rel = timeSec - burstStarts[b];
                if (rel >= 0.0) {
                    float tau = (b < 3) ? 0.0052f : tailTau;
                    float amp = (b < 3) ? 0.94f : 0.88f;
                    float env = std::exp(-static_cast<float>(rel) / tau) * amp;
                    if (env > burstEnv) burstEnv = env;
                }
            }
            // Tone strictly shapes clap brightness (dark LP/BP when low -> crispy presence when high)
            auto cOut = clapFormant.process(n);
            auto tOut = toneFilter.process(n);
            float clapN = cOut.bp * 1.55f + tOut.lp * (0.45f * (1.0f - toneParam)) + tOut.bp * (0.55f * toneParam);
            sig = clapN * burstEnv;
            noiseEnv = burstEnv;
        } else {
            float coreBase = 140.0f * std::pow(2.8f, pitchParam);
            float coreFreq = coreBase * (1.0f + 0.55f * coreEnv);
            phase += kTwoPi * coreFreq / sr;
            if (phase >= kTwoPi) phase -= kTwoPi;
            coreEnv *= std::exp(-dt / 0.042f);
            noiseEnv *= std::exp(-dt / tailTau);

            // True LP -> BP -> crisp upper-BP filter morph so Tone 0% is genuinely dark & Tone 100% is razor bright!
            float core = std::sin(static_cast<float>(phase)) * coreEnv * (0.42f * (1.0f - 0.55f * toneParam));
            auto fOut = toneFilter.process(n);
            float lpWeight = (1.0f - toneParam) * (1.0f - toneParam);
            float bpWeight = 0.85f + 0.55f * toneParam;
            float hpWeight = toneParam * toneParam * 0.55f;
            float filtNoise = (fOut.lp * lpWeight * 0.85f + fOut.bp * bpWeight + fOut.hp * hpWeight) * noiseEnv;
            sig = core + filtNoise;
        }

        float velGain = (0.60f + 0.40f * velocity) * (accent ? 1.28f : 1.0f);
        sig = std::tanh(sig * velGain * 1.25f);

        if (noiseEnv < 0.0003f && coreEnv < 0.0003f && timeSec > 0.045) {
            active = false;
            return 0.0f;
        }
        return sig * levelParam * 0.95f;
    }
};

// ---------------------------------------------------------------------------
// 4 & 5. INDEPENDENT TOM HI / TOM LOW VOICE (Dedicated Pitch, Decay, Sweep, Level, Color)
// ---------------------------------------------------------------------------
struct TomVoice {
    bool isHigh = false;
    bool active = false;
    double phase = 0.0;
    double timeSec = 0.0;
    float ampEnv = 0.0f;
    float pitchEnv = 0.0f;
    float velocity = 1.0f;
    bool accent = false;
    bool colorDecay = false;
    float pitchParam = 0.50f;
    float decayParam = 0.45f;
    float sweepParam = 0.45f;
    float levelParam = 0.78f;

    void reset() {
        active = false;
        phase = 0.0;
        ampEnv = pitchEnv = 0.0f;
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p) {
        active = true;
        phase = 0.0;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        if (isHigh) {
            colorDecay = isColor || (p.get(DSParamTomHiColor) >= 0.5f);
            pitchParam = clampf(p.get(DSParamTomHiPitch), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamTomHiDecay), 0.0f, 1.0f);
            sweepParam = clampf(p.get(DSParamTomHiSweep), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamTomHiLevel), 0.0f, 1.0f);
        } else {
            colorDecay = isColor || (p.get(DSParamTomLowColor) >= 0.5f);
            pitchParam = clampf(p.get(DSParamTomLowPitch), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamTomLowDecay), 0.0f, 1.0f);
            sweepParam = clampf(p.get(DSParamTomLowSweep), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamTomLowLevel), 0.0f, 1.0f);
        }
        ampEnv = 1.0f;
        pitchEnv = 1.0f;
    }

    void updateLiveParams(const VoiceParams& p, bool hasPLock) {
        if (!hasPLock) {
            if (isHigh) {
                pitchParam = clampf(p.get(DSParamTomHiPitch), 0.0f, 1.0f);
                decayParam = clampf(p.get(DSParamTomHiDecay), 0.0f, 1.0f);
                sweepParam = clampf(p.get(DSParamTomHiSweep), 0.0f, 1.0f);
                levelParam = clampf(p.get(DSParamTomHiLevel), 0.0f, 1.0f);
            } else {
                pitchParam = clampf(p.get(DSParamTomLowPitch), 0.0f, 1.0f);
                decayParam = clampf(p.get(DSParamTomLowDecay), 0.0f, 1.0f);
                sweepParam = clampf(p.get(DSParamTomLowSweep), 0.0f, 1.0f);
                levelParam = clampf(p.get(DSParamTomLowLevel), 0.0f, 1.0f);
            }
        }
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        // Authentic analog Tom ranges: Tom Low 52..195 Hz, Tom Hi 105..420 Hz
        float baseFreq = isHigh
            ? (105.0f * std::pow(4.0f, pitchParam))
            : (52.0f * std::pow(3.75f, pitchParam));

        pitchEnv *= std::exp(-dt / (0.018f + sweepParam * 0.032f));
        float sweepAmt = (0.14f + sweepParam * 1.15f) * (accent ? 1.22f : 1.0f);
        float freq = baseFreq * (1.0f + sweepAmt * pitchEnv);
        phase += kTwoPi * freq / sr;
        if (phase >= kTwoPi) phase -= kTwoPi;

        float baseTau = 0.055f + std::pow(decayParam, 1.7f) * 0.48f;
        float decayTau = (colorDecay ? (baseTau * 2.75f) : baseTau) * (accent ? 1.18f : 1.0f);
        ampEnv *= std::exp(-dt / decayTau);

        float attack = static_cast<float>(std::min(1.0, timeSec / 0.0005));
        float osc = std::sin(static_cast<float>(phase)) + 0.14f * std::sin(static_cast<float>(phase * 2.0));
        float velGain = (0.62f + 0.38f * velocity) * (accent ? 1.25f : 1.0f);
        float sig = std::tanh(osc * ampEnv * attack * velGain * 1.25f);

        if (ampEnv < 0.0003f && timeSec > 0.025) {
            active = false;
            return 0.0f;
        }
        return sig * levelParam * 0.95f;
    }
};

// ---------------------------------------------------------------------------
// 6. INDEPENDENT CYMBAL VOICE (Pitch, Decay, Tone, Level, Color = Cym Tone)
// ---------------------------------------------------------------------------
struct CymbalVoice {
    bool active = false;
    std::array<double, 6> phases{0, 0, 0, 0, 0, 0};
    double timeSec = 0.0;
    float ampEnv = 0.0f;
    float velocity = 1.0f;
    bool accent = false;
    bool colorTone = false;
    float pitchParam = 0.50f;
    float decayParam = 0.55f;
    float toneParam = 0.55f;
    float levelParam = 0.72f;
    NoiseGen noise;
    SVFilter hpFilter, bpFilter;

    void reset() {
        active = false;
        phases.fill(0.0);
        ampEnv = 0.0f;
        hpFilter.reset();
        bpFilter.reset();
        noise.seed(0xC7B41006u);
    }

    void updateFilters(double sr) {
        // Fixed low-cut keeps cymbal clean; Tone is a TRUE dark-to-bright analog lowpass/tilt sweep!
        // Tone 0.0 = warm/dark (~1.6 kHz LP) -> Tone 1.0 = shimmering bright crash (~16 kHz)
        hpFilter.setParams(colorTone ? 1450.0f : 900.0f, 0.85f, sr);
        float toneLP = 1600.0f * std::pow(10.0f, toneParam);
        bpFilter.setParams(toneLP, colorTone ? 1.95f : 1.10f, sr);
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorTone = isColor || (p.get(DSParamCymColor) >= 0.5f);
        pitchParam = clampf(p.get(DSParamCymPitch), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamCymDecay), 0.0f, 1.0f);
        toneParam  = clampf(p.get(DSParamCymTone), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamCymLevel), 0.0f, 1.0f);
        ampEnv = 1.0f;
        updateFilters(sr);
    }

    void updateLiveParams(const VoiceParams& p, bool hasPLock, double sr) {
        if (!hasPLock) {
            pitchParam = clampf(p.get(DSParamCymPitch), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamCymDecay), 0.0f, 1.0f);
            toneParam  = clampf(p.get(DSParamCymTone), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamCymLevel), 0.0f, 1.0f);
            if (active) updateFilters(sr);
        }
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        static constexpr double normalFreqs[6] = {296.0, 419.0, 513.0, 622.0, 814.0, 1086.0};
        static constexpr double colorFreqs[6]  = {358.0, 517.0, 661.0, 809.0, 1093.0, 1471.0};
        const double* freqs = colorTone ? colorFreqs : normalFreqs;
        double pitchMult = 0.65 * std::pow(2.5, static_cast<double>(pitchParam));

        float metal = 0.0f;
        for (int i = 0; i < 6; ++i) {
            const double step = std::min(0.49, freqs[i] * pitchMult / sr);
            phases[i] += step;
            if (phases[i] >= 1.0) phases[i] -= 1.0;
            metal += bandlimitedSquare(phases[i], step) * 0.22f;
        }
        metal += noise.next() * 0.28f;

        float cleaned = hpFilter.process(metal).hp;
        auto toneOut = bpFilter.process(cleaned);
        float filtered = toneOut.lp * 0.82f + toneOut.bp * (0.28f + 0.52f * toneParam);

        float decayTau = (0.11f + std::pow(decayParam, 1.9f) * 2.2f) * (accent ? 1.25f : 1.0f);
        ampEnv *= std::exp(-dt / decayTau);
        float attack = static_cast<float>(std::min(1.0, timeSec / 0.001));
        float velGain = (0.60f + 0.40f * velocity) * (accent ? 1.25f : 1.0f);

        float sig = std::tanh(filtered * ampEnv * attack * velGain * 1.1f);
        if (ampEnv < 0.0003f && timeSec > 0.04) {
            active = false;
            return 0.0f;
        }
        return sig * levelParam * 0.85f;
    }
};

// ---------------------------------------------------------------------------
// 7. INDEPENDENT COWBELL VOICE (Pitch, Decay, Tone, Level, Color = Ring/Grit)
// ---------------------------------------------------------------------------
struct CowbellVoice {
    bool active = false;
    double p1 = 0.0, p2 = 0.0;
    double timeSec = 0.0;
    float fastEnv = 0.0f;
    float slowEnv = 0.0f;
    float velocity = 1.0f;
    bool accent = false;
    bool colorRing = false;
    float pitchParam = 0.50f;
    float decayParam = 0.42f;
    float toneParam = 0.50f;
    float levelParam = 0.72f;
    SVFilter bpFilter;

    void reset() {
        active = false;
        p1 = p2 = 0.0;
        fastEnv = slowEnv = 0.0f;
        bpFilter.reset();
    }

    void updateFilters(double sr) {
        float pitchScale = 0.62f * std::pow(2.6f, pitchParam);
        float center = (accent ? 740.0f : 690.0f) * pitchScale * (0.75f + 0.65f * toneParam);
        float q = 2.0f + toneParam * 5.5f;
        bpFilter.setParams(center, q, sr);
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        p1 = p2 = 0.0;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorRing = isColor || (p.get(DSParamCowColor) >= 0.5f);
        pitchParam = clampf(p.get(DSParamCowPitch), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamCowDecay), 0.0f, 1.0f);
        toneParam  = clampf(p.get(DSParamCowTone), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamCowLevel), 0.0f, 1.0f);
        fastEnv = 1.0f;
        slowEnv = 1.0f;
        updateFilters(sr);
    }

    void updateLiveParams(const VoiceParams& p, bool hasPLock, double sr) {
        if (!hasPLock) {
            pitchParam = clampf(p.get(DSParamCowPitch), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamCowDecay), 0.0f, 1.0f);
            toneParam  = clampf(p.get(DSParamCowTone), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamCowLevel), 0.0f, 1.0f);
            if (active) updateFilters(sr);
        }
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        double pitchScale = 0.62 * std::pow(2.6, static_cast<double>(pitchParam));
        const double step1 = (545.0 * pitchScale) / sr;
        const double step2 = (815.0 * pitchScale) / sr;
        p1 += step1;
        p2 += step2;
        if (p1 >= 1.0) p1 -= 1.0;
        if (p2 >= 1.0) p2 -= 1.0;

        float sq1 = bandlimitedSquare(p1, step1) * 0.5f;
        float sq2 = bandlimitedSquare(p2, step2) * 0.5f;
        float sq = colorRing ? (sq1 + sq2 + (sq1 * sq2 * 2.4f)) : (sq1 + sq2);

        fastEnv *= std::exp(-dt / 0.018f);
        float slowTau = (0.055f + std::pow(decayParam, 1.6f) * 0.55f) * (accent ? 1.25f : 1.0f);
        slowEnv *= std::exp(-dt / slowTau);
        float env = fastEnv * 0.52f + slowEnv * 0.48f;

        float filtered = bpFilter.process(sq * env).bp * (colorRing ? 2.8f : 2.1f);
        float velGain = (0.60f + 0.40f * velocity) * (accent ? 1.25f : 1.0f);
        float sig = std::tanh(filtered * velGain);

        if (slowEnv < 0.0003f && timeSec > 0.03) {
            active = false;
            return 0.0f;
        }
        return sig * levelParam * 0.85f;
    }
};

// ---------------------------------------------------------------------------
// 8 & 9. HI-HAT VOICE (Independent Tone/Decay/Metal/Level per Hat + Authentic Choke!)
// ---------------------------------------------------------------------------
struct HiHatVoice {
    bool active = false;
    bool isOpen = false;
    std::array<double, 6> phases{0, 0, 0, 0, 0, 0};
    double timeSec = 0.0;
    float ampEnv = 0.0f;
    float velocity = 1.0f;
    bool accent = false;
    bool chDecayColor = false;
    bool ohHarmonicsColor = false;
    float toneParam = 0.60f;
    float decayParam = 0.35f;
    float metalParam = 0.65f;
    float levelParam = 0.75f;
    NoiseGen noise;
    SVFilter hpFilter, bpFilter;

    void reset() {
        active = false;
        isOpen = false;
        phases.fill(0.0);
        ampEnv = 0.0f;
        hpFilter.reset();
        bpFilter.reset();
        noise.seed(0x41447008u);
    }

    void updateFilters(double sr) {
        // Authentic DrumBrute Impact Hats Tone:
        // Fixed 2.8 kHz analog Hi-Hat HPF removes low mud, while Tone sweeps a TRUE dark->bright LPF!
        // Tone 0.0 = dark/muted vintage hat (~1.9 kHz) -> Tone 1.0 = razor crisp sizzle (~17 kHz)!
        hpFilter.setParams(ohHarmonicsColor ? 3300.0f : 2750.0f, 0.85f, sr);
        float toneLP = 1900.0f * std::pow(9.0f, toneParam);
        bpFilter.setParams(toneLP, ohHarmonicsColor ? 1.85f : 1.05f, sr);
    }

    void trigger(bool openHat, float vel, bool isAccent, bool stepColor, const VoiceParams& p, double sr) {
        active = true;
        isOpen = openHat; // Triggering Closed Hat immediately chokes Open Hat!
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;

        if (openHat) {
            toneParam  = clampf(p.get(DSParamOpenHatTone), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamOpenHatDecay), 0.0f, 1.0f);
            metalParam = clampf(p.get(DSParamOpenHatMetal), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamOpenHatLevel), 0.0f, 1.0f);
        } else {
            toneParam  = clampf(p.get(DSParamClosedHatTone), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamClosedHatDecay), 0.0f, 1.0f);
            metalParam = clampf(p.get(DSParamClosedHatMetal), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamClosedHatLevel), 0.0f, 1.0f);
        }

        chDecayColor = (!openHat) && (stepColor || p.get(DSParamClosedHatColor) >= 0.5f);
        ohHarmonicsColor = (p.get(DSParamOpenHatColor) >= 0.5f) || (openHat && stepColor);

        ampEnv = 1.0f;
        updateFilters(sr);
    }

    void updateLiveParams(const VoiceParams& p, bool hasPLock, double sr) {
        if (!hasPLock) {
            if (isOpen) {
                toneParam  = clampf(p.get(DSParamOpenHatTone), 0.0f, 1.0f);
                decayParam = clampf(p.get(DSParamOpenHatDecay), 0.0f, 1.0f);
                metalParam = clampf(p.get(DSParamOpenHatMetal), 0.0f, 1.0f);
                levelParam = clampf(p.get(DSParamOpenHatLevel), 0.0f, 1.0f);
            } else {
                toneParam  = clampf(p.get(DSParamClosedHatTone), 0.0f, 1.0f);
                decayParam = clampf(p.get(DSParamClosedHatDecay), 0.0f, 1.0f);
                metalParam = clampf(p.get(DSParamClosedHatMetal), 0.0f, 1.0f);
                levelParam = clampf(p.get(DSParamClosedHatLevel), 0.0f, 1.0f);
            }
            if (active) updateFilters(sr);
        }
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        static constexpr double stdFreqs[6]  = {263.0, 400.0, 421.0, 474.0, 587.0, 845.0};
        static constexpr double harmFreqs[6] = {311.0, 487.0, 541.0, 673.0, 883.0, 1297.0};
        const double* freqs = ohHarmonicsColor ? harmFreqs : stdFreqs;

        float metal = 0.0f;
        float ring = 1.0f;
        for (int i = 0; i < 6; ++i) {
            const double step = freqs[i] / sr;
            phases[i] += step;
            if (phases[i] >= 1.0) phases[i] -= 1.0;
            float s = bandlimitedSquare(phases[i], step);
            metal += s * 0.19f;
            if (i == 1 || i == 4) ring *= s;
        }
        if (ohHarmonicsColor) {
            metal = metal * 0.72f + ring * 0.38f;
        }
        float raw = metal * (0.35f + 0.85f * metalParam) + noise.next() * (0.65f - 0.45f * metalParam);

        float cleaned = hpFilter.process(raw).hp;
        auto toneOut = bpFilter.process(cleaned);
        float filtered = toneOut.lp * 0.90f + toneOut.bp * (0.20f + 0.55f * toneParam);

        float decayTau;
        if (isOpen) {
            decayTau = (0.085f + std::pow(decayParam, 1.9f) * 1.40f) * (accent ? 1.25f : 1.0f);
        } else {
            float baseCH = 0.015f + std::pow(decayParam, 1.55f) * 0.13f;
            decayTau = (chDecayColor ? (baseCH * 2.65f) : baseCH) * (accent ? 1.30f : 1.0f);
        }

        ampEnv *= std::exp(-dt / decayTau);
        float attack = static_cast<float>(std::min(1.0, timeSec / 0.0003));
        float velGain = (0.58f + 0.42f * velocity) * (accent ? 1.28f : 1.0f);
        float sig = std::tanh(filtered * ampEnv * attack * velGain * 1.15f);

        if (ampEnv < 0.0003f && timeSec > 0.015) {
            active = false;
            return 0.0f;
        }
        return sig * levelParam * 0.82f;
    }
};

// ---------------------------------------------------------------------------
// 10. FM DRUM VOICE (Mod Pitch, FM Amt, Decay, Carrier Pitch, Feedback, Level, Color = Pitch Env)
// ---------------------------------------------------------------------------
struct FMDrumVoice {
    bool active = false;
    double carrierPhase = 0.0;
    double modPhase = 0.0;
    float lastModOut = 0.0f;
    double timeSec = 0.0;
    float ampEnv = 0.0f;
    float modEnv = 0.0f;
    float pitchEnv = 0.0f;
    float velocity = 1.0f;
    bool accent = false;
    bool colorPitchEnv = false;
    float modPitchParam = 0.40f;
    float fmAmountParam = 0.45f;
    float decayParam = 0.45f;
    float carrierPitchParam = 0.35f;
    float feedbackParam = 0.18f;
    float levelParam = 0.78f;

    void reset() {
        active = false;
        carrierPhase = modPhase = 0.0;
        lastModOut = 0.0f;
        ampEnv = modEnv = pitchEnv = 0.0f;
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p) {
        active = true;
        carrierPhase = 0.0;
        modPhase = 0.0;
        lastModOut = 0.0f;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorPitchEnv = isColor || (p.get(DSParamFMColor) >= 0.5f);
        modPitchParam = clampf(p.get(DSParamFMModPitch), 0.0f, 1.0f);
        fmAmountParam = clampf(p.get(DSParamFMAmount), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamFMDecay), 0.0f, 1.0f);
        carrierPitchParam = clampf(p.get(DSParamFMCarrierPitch), 0.0f, 1.0f);
        feedbackParam = clampf(p.get(DSParamFMFeedback), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamFMLevel), 0.0f, 1.0f);
        ampEnv = 1.0f;
        modEnv = 1.0f;
        pitchEnv = 1.0f;
    }

    void updateLiveParams(const VoiceParams& p, bool hasPLock) {
        if (!hasPLock) {
            modPitchParam = clampf(p.get(DSParamFMModPitch), 0.0f, 1.0f);
            fmAmountParam = clampf(p.get(DSParamFMAmount), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamFMDecay), 0.0f, 1.0f);
            carrierPitchParam = clampf(p.get(DSParamFMCarrierPitch), 0.0f, 1.0f);
            feedbackParam = clampf(p.get(DSParamFMFeedback), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamFMLevel), 0.0f, 1.0f);
        }
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        // Authentic DrumBrute Impact FM Drum (matches Arturia manual p. 39-40 experiment 1:1!):
        // - Carrier Pitch: 38 Hz .. 1400 Hz (pure sine tone when FM Amt = 0 & Grit = 0!)
        // - Mod Pitch: 4.5 Hz (classic violin vibrato at min!) .. 3400 Hz (metallic FM bells/percussion!)
        // - Color (Pitch Env): bold ~2.6 octave carrier pitch drop
        float carrierBase = 38.0f * std::pow(36.8f, carrierPitchParam);
        float modFreq = 4.5f * std::pow(755.0f, modPitchParam);

        pitchEnv *= std::exp(-dt / 0.082f);
        float carrierFreq = carrierBase * (colorPitchEnv ? (1.0f + 4.8f * pitchEnv) : 1.0f);

        float decayTau = (0.030f + std::pow(decayParam, 1.85f) * 1.95f) * (accent ? 1.22f : 1.0f);
        ampEnv *= std::exp(-dt / decayTau);
        // Keep modulation active throughout sustain (like analog DrumBrute FM VCO!)
        modEnv *= std::exp(-dt / (decayTau * 1.15f));

        modPhase += kTwoPi * modFreq / sr;
        if (modPhase >= kTwoPi) modPhase -= kTwoPi;

        // Analog FM self-feedback (Grit = 0 -> pure sine modulator; >0 -> gritty metallic harmonics)
        float modOsc = std::sin(static_cast<float>(modPhase) + lastModOut * (feedbackParam * 2.8f));
        lastModOut = modOsc;

        // Combine authentic frequency modulation (gives true musical vibrato at low Mod Pitch)
        // + phase modulation (gives punchy audio-rate FM timbres at higher Mod Pitch)
        float fmAmtCurved = std::pow(fmAmountParam, 1.35f) * (accent ? 1.22f : 1.0f);
        float vibratoDepth = fmAmtCurved * 0.55f * (0.45f + 0.55f * modEnv);
        float instCarrierFreq = clampf(carrierFreq * (1.0f + modOsc * vibratoDepth), 15.0f, static_cast<float>(sr * 0.42));

        float pmIndex = fmAmtCurved * 11.5f * (0.35f + 0.65f * modEnv);
        float modSignal = modOsc * pmIndex;

        carrierPhase += kTwoPi * instCarrierFreq / sr;
        if (carrierPhase >= kTwoPi) carrierPhase -= kTwoPi;

        float sig = std::sin(static_cast<float>(carrierPhase) + modSignal);
        float attack = static_cast<float>(std::min(1.0, timeSec / 0.0004));
        float velGain = (0.62f + 0.38f * velocity) * (accent ? 1.25f : 1.0f);

        float driveScale = 1.0f + 0.85f * feedbackParam;
        sig = (feedbackParam > 0.01f)
            ? std::tanh(sig * ampEnv * attack * velGain * driveScale)
            : (sig * ampEnv * attack * velGain);
        if (ampEnv < 0.0003f && timeSec > 0.025) {
            active = false;
            return 0.0f;
        }
        return sig * levelParam * 0.92f;
    }
};

// ---------------------------------------------------------------------------
// METRONOME CLICK VOICE
// ---------------------------------------------------------------------------
struct MetronomeVoice {
    bool active = false;
    double phase = 0.0;
    float env = 0.0f;
    float freq = 1000.0f;

    void reset() {
        active = false;
        phase = 0.0;
        env = 0.0f;
    }

    void trigger(bool isDownbeat) {
        active = true;
        phase = 0.0;
        env = 1.0f;
        freq = isDownbeat ? 1760.0f : 1175.0f;
    }

    float process(double sr, float volume) {
        if (!active || volume <= 0.001f) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        phase += kTwoPi * freq / sr;
        if (phase >= kTwoPi) phase -= kTwoPi;
        env *= std::exp(-dt / 0.008f);
        if (env < 0.0005f) {
            active = false;
            return 0.0f;
        }
        return std::sin(static_cast<float>(phase)) * env * volume * 0.55f;
    }
};

// ---------------------------------------------------------------------------
// MASTER OUTPUT DISTORTION CIRCUIT (Only on Main Mix Bus 0!)
// ---------------------------------------------------------------------------
struct MasterDistortion {
    SVFilter postLP;
    float dcX1 = 0.0f;
    float dcY1 = 0.0f;

    void reset(double sr) {
        postLP.reset();
        postLP.setParams(9500.0f, 0.72f, sr);
        dcX1 = dcY1 = 0.0f;
    }

    float process(float inSample, float amount, bool enabled, double sr) {
        if (!enabled) return std::tanh(inSample * 0.95f);

        float a = clampf(amount, 0.0f, 1.0f);
        float drive = 1.2f + std::pow(a, 1.8f) * 28.0f;
        float x = inSample * drive;

        float softClip = std::tanh(x + 0.14f * a * x * x);
        float hardClip = clampf(x * 0.65f, -0.92f, 0.92f);
        float shaped = softClip * (1.0f - 0.35f * a) + hardClip * (0.35f * a);

        float dcOut = shaped - dcX1 + 0.995f * dcY1;
        dcX1 = shaped;
        dcY1 = dcOut;

        float cutoff = 11500.0f - a * 3800.0f;
        postLP.setParams(cutoff, 0.75f, sr);
        float smooth = postLP.process(dcOut).lp;

        float comp = 1.0f / (1.0f + a * 0.42f);
        return smooth * comp;
    }
};

} // namespace drumsoup
