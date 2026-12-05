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
    if (step <= 0.0) return 0.0f;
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

// Silence partials at or above Nyquist when a host uses a low sample rate.
inline double audiblePhaseStep(double step) {
    return step < 0.5 ? step : 0.0;
}

inline float envelopeDecay(float seconds, double sampleRate) {
    return std::exp(-static_cast<float>(1.0 / sampleRate) / seconds);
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


    float baseFreq = 0.0f;
    float pitchMultiplier = 0.0f;
    float pitchDecay = 0.0f, clickDecay = 0.0f, ampDecay = 0.0f;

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
        ampEnv = 1.0f;
        pitchEnv = 1.0f;
        clickEnv = 1.0f;
        updateLiveParams(p, sr);
    }

    void updateLiveParams(const VoiceParams& p, double sr) {
        decayParam = clampf(p.get(DSParamKickDecay), 0.0f, 1.0f);
        pitchParam = clampf(p.get(DSParamKickPitch), 0.0f, 1.0f);
        punchParam = clampf(p.get(DSParamKickPunch), 0.0f, 1.0f);
        subParam   = clampf(p.get(DSParamKickSub), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamKickLevel), 0.0f, 1.0f);
        updateCoefficients(sr);
    }

    void updateCoefficients(double sr) {
        baseFreq = 27.0f * std::pow(3.5f, pitchParam);
        pitchMultiplier = (0.85f + punchParam * 3.4f) * (accent ? 1.18f : 1.0f);
        pitchDecay = envelopeDecay((0.007f + punchParam * 0.012f) * (accent ? 1.12f : 1.0f), sr);
        clickDecay = envelopeDecay(0.0024f, sr);
        ampDecay = envelopeDecay((0.035f + std::pow(decayParam, 1.95f) * 1.32f) * (accent ? 1.20f : 1.0f), sr);
        clickFilter.setParams(1500.0f + punchParam * 1800.0f, 1.2f, sr);
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        pitchEnv *= pitchDecay;
        const float instFreq = baseFreq * (1.0f + pitchMultiplier * pitchEnv);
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
        clickEnv *= clickDecay;
        float click = clickFilter.process(noise.next()).bp * clickEnv * (0.08f + 0.58f * punchParam) * (accent ? 1.35f : 1.0f);

        ampEnv *= ampDecay;

        float attack = static_cast<float>(std::min(1.0, timeSec / 0.0003));
        float sig = (body + click) * attack;

        float velGain = (0.62f + 0.38f * velocity) * (accent ? 1.26f : 1.0f);
        sig *= velGain;

        if (colorDrive) {
            // Punchy, aggressive DrumBrute Impact Kick Drive (asymmetrical analog overdrive)
            // The two polarities hit different saturation rails without folding back.
            const float gain = sig >= 0.0f ? 2.85f : 2.0f;
            sig = std::tanh(sig * gain) * 0.82f;
        } else {
            sig = std::tanh(sig * (1.12f + 0.38f * subParam)) * 0.92f;
        }

        if (ampEnv < 0.00025f && timeSec > 0.03) {
            active = false;
            return 0.0f;
        }
        return sig * ampEnv * levelParam * 1.15f;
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


    float f1Base = 0.0f, f2Base = 0.0f;
    float pitchDecay = 0.0f, bodyDecay = 0.0f, snapDecay = 0.0f;
    float bodyMix = 0.0f, snapMix = 0.0f;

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
        bodyEnv = 1.0f;
        snapEnv = 1.0f;
        pitchEnv = 1.0f;
        updateLiveParams(p, sr);
    }

    void updateLiveParams(const VoiceParams& p, double sr) {
        pitchParam = clampf(p.get(DSParamSnare1Pitch), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamSnare1Decay), 0.0f, 1.0f);
        toneSnapParam = clampf(p.get(DSParamSnare1ToneSnap), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamSnare1Level), 0.0f, 1.0f);
        updateCoefficients(sr);
    }

    void updateCoefficients(double sr) {
        const float pitchScale = 0.62f * std::pow(2.75f, pitchParam);
        f1Base = 165.0f * pitchScale;
        f2Base = (colorBody ? 262.0f : 207.0f) * pitchScale;
        pitchDecay = envelopeDecay(0.006f, sr);
        bodyDecay = envelopeDecay((colorBody ? 0.034f : 0.026f) * (accent ? 1.22f : 1.0f), sr);
        snapDecay = envelopeDecay((0.009f + std::pow(decayParam, 1.75f) * 0.22f) * (accent ? 1.25f : 1.0f), sr);
        const float angle = toneSnapParam * static_cast<float>(kPi * 0.5);
        bodyMix = std::cos(angle) * 1.15f;
        snapMix = std::sin(angle) * 0.84f;
        snapBP.setParams((accent ? 2400.0f : 1900.0f) * (0.75f + 0.65f * pitchParam), 1.1f, sr);
        snapHP.setParams(850.0f + pitchParam * 450.0f, 0.85f, sr);
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        pitchEnv *= pitchDecay;
        float f1 = f1Base * (1.0f + 0.20f * pitchEnv);
        float f2 = f2Base * (1.0f + 0.27f * pitchEnv);

        p1 += kTwoPi * f1 / sr;
        p2 += kTwoPi * f2 / sr;
        if (p1 >= kTwoPi) p1 -= kTwoPi;
        if (p2 >= kTwoPi) p2 -= kTwoPi;

        bodyEnv *= bodyDecay;
        float bodySig = (std::sin(static_cast<float>(p1)) * (colorBody ? 0.38f : 0.8f) +
                         std::sin(static_cast<float>(p2)) * (colorBody ? 0.75f : 0.26f)) * bodyEnv;
        if (colorBody) {
            bodySig = std::tanh(bodySig * 1.45f);
        }

        snapEnv *= snapDecay;
        float n = noise.next();
        float snapSig = (snapBP.process(n).bp * 0.72f + snapHP.process(n).hp * 0.62f) * snapEnv;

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


    float coreBase = 0.0f;
    float coreDecay = 0.0f, noiseDecay = 0.0f, burstDecay = 0.0f;
    unsigned nextBurst = 0;
    float clapBurstEnv = 0.0f;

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
        coreEnv = colorClap ? 0.0f : 1.0f;
        noiseEnv = 1.0f;
        nextBurst = 0;
        clapBurstEnv = 0.0f;
        updateLiveParams(p, sr);
    }

    void updateFilters(double sr) {
        const float toneCurve = toneParam * (0.8f + 0.2f * toneParam);
        const float cutoff = 280.0f * std::pow(37.5f, toneCurve);
        toneFilter.setParams(cutoff, colorClap ? 1.95f : 1.9f, sr);
        if (colorClap) {
            const float clapFreq = 550.0f * std::pow(6.2f, toneParam) * (0.78f + 0.48f * pitchParam);
            clapFormant.setParams(clapFreq, 2.35f, sr);
        }
    }

    void updateLiveParams(const VoiceParams& p, double sr) {
        pitchParam = clampf(p.get(DSParamSnare2Pitch), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamSnare2Decay), 0.0f, 1.0f);
        toneParam = clampf(p.get(DSParamSnare2Tone), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamSnare2Level), 0.0f, 1.0f);
        updateCoefficients(sr);
    }

    void updateCoefficients(double sr) {
        coreBase = 140.0f * std::pow(2.8f, pitchParam);
        coreDecay = envelopeDecay(0.042f, sr);
        noiseDecay = envelopeDecay((0.012f + std::pow(decayParam, 1.75f) * (colorClap ? 0.20f : 0.18f)) * (accent ? 1.24f : 1.0f), sr);
        burstDecay = envelopeDecay(0.0052f, sr);
        updateFilters(sr);
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        float n = noise.next();
        float sig = 0.0f;
        if (colorClap) {
            static constexpr std::array burstStarts{0.0, 0.0105, 0.0215, 0.0325};
            clapBurstEnv *= burstDecay;
            if (nextBurst < burstStarts.size() && timeSec >= burstStarts[nextBurst]) {
                ++nextBurst;
                clapBurstEnv = nextBurst < burstStarts.size() ? 0.94f : 0.0f;
                if (nextBurst == burstStarts.size()) noiseEnv = 0.61f;
            }
            if (nextBurst == burstStarts.size()) noiseEnv *= noiseDecay;
            const float burstEnv = nextBurst == burstStarts.size() ? noiseEnv : clapBurstEnv;
            // Tone strictly shapes clap brightness (dark LP/BP when low -> crispy presence when high)
            auto cOut = clapFormant.process(n);
            auto tOut = toneFilter.process(n);
            float clapN = cOut.bp * 1.55f + tOut.lp * (0.45f * (1.0f - toneParam)) + tOut.bp * (0.55f * toneParam);
            sig = clapN * burstEnv;
        } else {
            float coreFreq = coreBase * (1.0f + 0.55f * coreEnv);
            phase += kTwoPi * coreFreq / sr;
            if (phase >= kTwoPi) phase -= kTwoPi;
            coreEnv *= coreDecay;
            noiseEnv *= noiseDecay;

            float core = std::sin(static_cast<float>(phase)) * coreEnv * (0.42f * (1.0f - 0.55f * toneParam));
            auto fOut = toneFilter.process(n);
            float lpWeight = (1.0f - toneParam) * (1.0f - toneParam);
            float bpWeight = 0.85f + 0.55f * toneParam;
            float hpWeight = toneParam * toneParam * toneParam * 0.45f;
            float filtNoise = (fOut.lp * lpWeight * 0.85f + fOut.bp * bpWeight + fOut.hp * hpWeight) * noiseEnv;
            // Focus the dry snare around the stick attack and let the filtered noise trail it.
            sig = core * 0.45f + filtNoise * (0.74f + 0.8f * coreEnv);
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


    float baseFreq = 0.0f;
    float pitchDecay = 0.0f, ampDecay = 0.0f;

    void reset() {
        active = false;
        phase = 0.0;
        ampEnv = pitchEnv = 0.0f;
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        phase = 0.0;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        const auto colorParameter = isHigh ? DSParamTomHiColor : DSParamTomLowColor;
        colorDecay = isColor || (p.get(colorParameter) >= 0.5f);
        ampEnv = 1.0f;
        pitchEnv = 1.0f;
        updateLiveParams(p, sr);
    }

    void updateLiveParams(const VoiceParams& p, double sr) {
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
        updateCoefficients(sr);
    }

    void updateCoefficients(double sr) {
        baseFreq = isHigh ? 65.0f * std::pow(3.2f, pitchParam) : 41.0f * std::pow(3.0f, pitchParam);
        pitchDecay = envelopeDecay(0.006f + sweepParam * 0.016f, sr);
        const float baseTau = 0.014f + std::pow(decayParam, 1.7f) * 0.074f;
        ampDecay = envelopeDecay(baseTau * (colorDecay ? 1.9f : 1.0f) * (accent ? 1.18f : 1.0f), sr);
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        pitchEnv *= pitchDecay;
        float sweepAmt = (0.04f + sweepParam * 0.63f) * (accent ? 1.22f : 1.0f);
        float freq = baseFreq * (1.0f + sweepAmt * pitchEnv);
        phase += kTwoPi * freq / sr;
        if (phase >= kTwoPi) phase -= kTwoPi;

        ampEnv *= ampDecay;

        float attack = static_cast<float>(std::min(1.0, timeSec / 0.0005));
        float osc = std::sin(static_cast<float>(phase)) + 0.11f * std::sin(static_cast<float>(phase * 3.0));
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


    std::array<double, 6> steps{};
    float ampDecay = 0.0f;

    void reset() {
        active = false;
        phases.fill(0.0);
        ampEnv = 0.0f;
        hpFilter.reset();
        bpFilter.reset();
        noise.seed(0xC7B41006u);
    }

    void updateFilters(double sr) {
        hpFilter.setParams(colorTone ? 3050.0f : 3250.0f, 0.85f, sr);
        float toneLP = 2400.0f * std::pow(6.6f, toneParam);
        bpFilter.setParams(toneLP, 1.10f, sr);
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorTone = isColor || (p.get(DSParamCymColor) >= 0.5f);
        ampEnv = 1.0f;
        updateLiveParams(p, sr);
    }

    void updateLiveParams(const VoiceParams& p, double sr) {
        pitchParam = clampf(p.get(DSParamCymPitch), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamCymDecay), 0.0f, 1.0f);
        toneParam  = clampf(p.get(DSParamCymTone), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamCymLevel), 0.0f, 1.0f);
        updateCoefficients(sr);
    }

    void updateCoefficients(double sr) {
        // Prominent partials estimated from Arturia's dry cymbal examples.
        static constexpr std::array normalFreqs{5007.0, 5391.0, 3847.0, 3577.0, 6428.0, 6674.0};
        static constexpr std::array colorFreqs{4291.0, 5722.0, 4661.0, 6437.0, 3577.0, 6009.0};
        const auto& freqs = colorTone ? colorFreqs : normalFreqs;
        const double pitchScale = std::pow(2.5, static_cast<double>(pitchParam) - 0.5) / sr;
        for (size_t i = 0; i < steps.size(); ++i) steps[i] = audiblePhaseStep(freqs[i] * pitchScale);
        ampDecay = envelopeDecay((0.027f + std::pow(decayParam, 1.9f) * 0.22f) * (accent ? 1.25f : 1.0f), sr);
        updateFilters(sr);
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        float metal = 0.0f;
        for (int i = 0; i < 6; ++i) {
            const double step = steps[i];
            phases[i] += step;
            if (phases[i] >= 1.0) phases[i] -= 1.0;
            metal += bandlimitedSquare(phases[i], step) * (i == 0 ? 0.35f : 0.16f);
        }
        metal += noise.next() * 0.33f;

        float cleaned = hpFilter.process(metal).hp;
        auto toneOut = bpFilter.process(cleaned);
        float filtered = toneOut.lp * 0.82f + toneOut.bp * (0.28f + 0.52f * toneParam);

        ampEnv *= ampDecay;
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


    double step1 = 0.0, step2 = 0.0;
    float fastDecay = 0.0f, slowDecay = 0.0f;

    void reset() {
        active = false;
        p1 = p2 = 0.0;
        fastEnv = slowEnv = 0.0f;
        bpFilter.reset();
    }

    void updateFilters(double sr) {
        float pitchScale = 0.62f * std::pow(2.6f, pitchParam);
        float center = (accent ? 1660.0f : 1540.0f) * pitchScale * (0.75f + 0.65f * toneParam);
        float q = 1.0f + toneParam * 2.2f;
        bpFilter.setParams(center, q, sr);
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        p1 = p2 = 0.0;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorRing = isColor || (p.get(DSParamCowColor) >= 0.5f);
        fastEnv = 1.0f;
        slowEnv = 1.0f;
        updateLiveParams(p, sr);
    }

    void updateLiveParams(const VoiceParams& p, double sr) {
        pitchParam = clampf(p.get(DSParamCowPitch), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamCowDecay), 0.0f, 1.0f);
        toneParam  = clampf(p.get(DSParamCowTone), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamCowLevel), 0.0f, 1.0f);
        updateCoefficients(sr);
    }

    void updateCoefficients(double sr) {
        const double pitchScale = 0.62 * std::pow(2.6, static_cast<double>(pitchParam));
        step1 = 557.5 * pitchScale / sr;
        step2 = 835.0 * pitchScale / sr;
        fastDecay = envelopeDecay(0.012f, sr);
        slowDecay = envelopeDecay((0.011f + std::pow(decayParam, 1.6f) * 0.043f) * (accent ? 1.25f : 1.0f), sr);
        updateFilters(sr);
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        p1 += step1;
        p2 += step2;
        if (p1 >= 1.0) p1 -= 1.0;
        if (p2 >= 1.0) p2 -= 1.0;

        float sq1 = bandlimitedSquare(p1, step1) * 0.5f;
        float sq2 = bandlimitedSquare(p2, step2) * 0.5f;
        const double overtonePhase = p2 < 0.5 ? p2 * 2.0 : (p2 - 0.5) * 2.0;
        const float overtone = bandlimitedSquare(overtonePhase, audiblePhaseStep(step2 * 2.0));
        float sq = 0.65f * sq1 + 0.82f * sq2 + 0.66f * overtone;
        if (colorRing) sq += sq1 * sq2 * 2.4f;

        fastEnv *= fastDecay;
        slowEnv *= slowDecay;
        float env = fastEnv * 0.35f + slowEnv * 0.65f;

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
    static constexpr float neutralOpenTone = 0.60f;
    float toneParam = neutralOpenTone;
    float decayParam = 0.35f;
    float metalParam = 0.65f;
    float levelParam = 0.75f;
    NoiseGen noise;
    SVFilter hpFilter, bpFilter;


    std::array<double, 6> steps{};
    float ampDecay = 0.0f;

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
        hpFilter.setParams(ohHarmonicsColor ? 4300.0f : 3850.0f, 0.85f, sr);
        float toneLP = 1900.0f * std::pow(9.0f, toneParam);
        bpFilter.setParams(toneLP, ohHarmonicsColor ? 1.85f : 1.05f, sr);
    }

    void trigger(bool openHat, float vel, bool isAccent, bool stepColor, const VoiceParams& p, double sr) {
        active = true;
        isOpen = openHat; // Triggering Closed Hat immediately chokes Open Hat!
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;


        chDecayColor = (!openHat) && (stepColor || p.get(DSParamClosedHatColor) >= 0.5f);
        ohHarmonicsColor = (p.get(DSParamOpenHatColor) >= 0.5f) || (openHat && stepColor);

        ampEnv = 1.0f;
        updateLiveParams(p, sr);
    }

    void updateLiveParams(const VoiceParams& p, double sr) {
        if (isOpen) {
            toneParam  = clampf(p.get(DSParamClosedHatTone) + (p.get(DSParamOpenHatTone) - neutralOpenTone), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamOpenHatDecay), 0.0f, 1.0f);
            metalParam = clampf(p.get(DSParamOpenHatMetal), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamOpenHatLevel), 0.0f, 1.0f);
        } else {
            toneParam  = clampf(p.get(DSParamClosedHatTone), 0.0f, 1.0f);
            decayParam = clampf(p.get(DSParamClosedHatDecay), 0.0f, 1.0f);
            metalParam = clampf(p.get(DSParamClosedHatMetal), 0.0f, 1.0f);
            levelParam = clampf(p.get(DSParamClosedHatLevel), 0.0f, 1.0f);
        }
        updateCoefficients(sr);
    }

    void updateCoefficients(double sr) {
        static constexpr std::array normalFreqs{6398.0, 5291.0, 3615.0, 5842.0, 4169.0, 8622.0};
        static constexpr std::array colorFreqs{6740.0, 5591.0, 4024.0, 6152.0, 4785.0, 9157.0};
        const auto& freqs = ohHarmonicsColor ? colorFreqs : normalFreqs;
        for (size_t i = 0; i < steps.size(); ++i) steps[i] = audiblePhaseStep(freqs[i] / sr);
        float decayTau;
        if (isOpen) {
            decayTau = (0.018f + std::pow(decayParam, 1.9f) * 0.20f) * (accent ? 1.25f : 1.0f);
        } else {
            float baseCH = 0.008f + std::pow(decayParam, 1.55f) * 0.062f;
            decayTau = (chDecayColor ? (baseCH * 1.55f) : baseCH) * (accent ? 1.30f : 1.0f);
        }

        ampDecay = envelopeDecay(decayTau, sr);
        updateFilters(sr);
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        float metal = 0.0f;
        float ring = 1.0f;
        for (int i = 0; i < 6; ++i) {
            const double step = steps[i];
            phases[i] += step;
            if (phases[i] >= 1.0) phases[i] -= 1.0;
            float s = bandlimitedSquare(phases[i], step);
            metal += s * (i == 0 ? 0.29f : 0.16f);
            if (i == 1 || i == 4) ring *= s;
        }
        if (ohHarmonicsColor) {
            metal = metal * 0.72f + ring * 0.38f;
        }
        float raw = metal * (0.35f + 0.85f * metalParam) + noise.next() * (0.65f - 0.45f * metalParam);

        float cleaned = hpFilter.process(raw).hp;
        auto toneOut = bpFilter.process(cleaned);
        float filtered = toneOut.lp * 0.90f + toneOut.bp * (0.20f + 0.55f * toneParam);

        ampEnv *= ampDecay;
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


    float carrierBase = 0.0f, fmAmtCurved = 0.0f;
    double modStep = 0.0;
    float pitchDecay = 0.0f, ampDecay = 0.0f, modDecay = 0.0f;

    void reset() {
        active = false;
        carrierPhase = modPhase = 0.0;
        lastModOut = 0.0f;
        ampEnv = modEnv = pitchEnv = 0.0f;
    }

    void trigger(float vel, bool isAccent, bool isColor, const VoiceParams& p, double sr) {
        active = true;
        carrierPhase = 0.0;
        modPhase = 0.0;
        lastModOut = 0.0f;
        timeSec = 0.0;
        velocity = clampf(vel, 0.05f, 1.0f);
        accent = isAccent;
        colorPitchEnv = isColor || (p.get(DSParamFMColor) >= 0.5f);
        ampEnv = 1.0f;
        modEnv = 1.0f;
        pitchEnv = 1.0f;
        updateLiveParams(p, sr);
    }

    void updateLiveParams(const VoiceParams& p, double sr) {
        modPitchParam = clampf(p.get(DSParamFMModPitch), 0.0f, 1.0f);
        fmAmountParam = clampf(p.get(DSParamFMAmount), 0.0f, 1.0f);
        decayParam = clampf(p.get(DSParamFMDecay), 0.0f, 1.0f);
        carrierPitchParam = clampf(p.get(DSParamFMCarrierPitch), 0.0f, 1.0f);
        feedbackParam = clampf(p.get(DSParamFMFeedback), 0.0f, 1.0f);
        levelParam = clampf(p.get(DSParamFMLevel), 0.0f, 1.0f);
        updateCoefficients(sr);
    }

    void updateCoefficients(double sr) {
        carrierBase = 38.0f * std::pow(36.8f, carrierPitchParam);
        modStep = kTwoPi * (4.5f * std::pow(755.0f, modPitchParam)) / sr;
        fmAmtCurved = std::pow(fmAmountParam, 1.35f) * (accent ? 1.22f : 1.0f);
        const float decayTau = (0.028f + std::pow(decayParam, 1.85f) * 0.61f) * (accent ? 1.22f : 1.0f);
        pitchDecay = envelopeDecay(0.082f, sr);
        ampDecay = envelopeDecay(decayTau, sr);
        modDecay = envelopeDecay(decayTau * 1.15f, sr);
    }

    float process(double sr) {
        if (!active) return 0.0f;
        const float dt = static_cast<float>(1.0 / sr);
        timeSec += dt;

        pitchEnv *= pitchDecay;
        float carrierFreq = carrierBase * (colorPitchEnv ? (1.0f + 4.8f * pitchEnv) : 1.0f);

        ampEnv *= ampDecay;
        modEnv *= modDecay;

        modPhase += modStep;
        if (modPhase >= kTwoPi) modPhase -= kTwoPi;

        // Analog FM self-feedback (Grit = 0 -> pure sine modulator; >0 -> gritty metallic harmonics)
        float modOsc = std::sin(static_cast<float>(modPhase) + lastModOut * (feedbackParam * 2.8f));
        lastModOut = modOsc;

        // Combine authentic frequency modulation (gives true musical vibrato at low Mod Pitch)
        // + phase modulation (gives punchy audio-rate FM timbres at higher Mod Pitch)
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
    double phaseStep = 0.0;
    float decay = 0.0f;

    void reset() {
        active = false;
        phase = 0.0;
        env = 0.0f;
    }

    void trigger(bool isDownbeat, double sr) {
        active = true;
        phase = 0.0;
        env = 1.0f;
        phaseStep = kTwoPi * (isDownbeat ? 1760.0 : 1175.0) / sr;
        decay = envelopeDecay(0.008f, sr);
    }

    float process(float volume) {
        if (!active || volume <= 0.001f) return 0.0f;
        phase += phaseStep;
        if (phase >= kTwoPi) phase -= kTwoPi;
        env *= decay;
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
    float lastAmount = -1.0f;
    float drive = 1.0f, makeup = 1.0f;

    void reset() {
        postLP.reset();
        dcX1 = dcY1 = 0.0f;
        lastAmount = -1.0f;
    }

    float process(float inSample, float amount, bool enabled, double sr) {
        if (!enabled) return inSample == 0.0f ? 0.0f : std::tanh(inSample * 0.95f);

        const float a = clampf(amount, 0.0f, 1.0f);
        if (a != lastAmount) {
            lastAmount = a;
            drive = 1.2f + std::pow(a, 1.8f) * 28.0f;
            makeup = 1.0f / (1.0f + a * 0.42f);
            postLP.setParams(11500.0f - a * 3800.0f, 0.75f, sr);
        }
        float x = inSample * drive;

        float softClip = std::tanh(x + 0.14f * a * x * x);
        float hardClip = clampf(x * 0.65f, -0.92f, 0.92f);
        float shaped = softClip * (1.0f - 0.35f * a) + hardClip * (0.35f * a);

        float dcOut = shaped - dcX1 + 0.995f * dcY1;
        dcX1 = shaped;
        dcY1 = dcOut;

        return postLP.process(dcOut).lp * makeup;
    }
};

} // namespace drumsoup
