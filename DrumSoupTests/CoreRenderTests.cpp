#include "DrumSoupEngine.hpp"

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <iostream>
#include <memory>
#include <thread>
#include <vector>

using namespace drumsoup;

namespace {

constexpr double sampleRate = 48000;
bool success = true;

void check(bool condition, const char* message) {
    if (!condition) {
        std::cerr << "FAIL: " << message << '\n';
        success = false;
    }
}

auto makeEngine() {
    auto engine = std::make_unique<DrumSoupEngine>();
    engine->reset(sampleRate);
    return engine;
}

void render(DrumSoupEngine& engine, std::span<float> out, const HostTransportInfo& host = {},
            std::span<const RenderEvent> events = {}) {
    MultiOutBuffers outputs;
    outputs.left[0] = out.data();
    engine.process(static_cast<int32_t>(out.size()), outputs, host, events);
}

float peak(std::span<const float> audio) {
    float maximum = 0;
    for (auto sample : audio) maximum = std::max(maximum, std::abs(sample));
    return maximum;
}

void verifyBandlimitedSquare() {
    // An integer FFT bin makes the five unaliased odd harmonics orthogonal.
    constexpr int frames = 8192;
    constexpr int bin = 409;
    constexpr double step = double(bin) / frames;
    std::array<double, 5> real{}, imag{};
    double totalEnergy = 0;
    for (int i = 0; i < frames; ++i) {
        const double phase = std::fmod(step * i + 0.25, 1.0);
        const double sample = bandlimitedSquare(phase, step);
        totalEnergy += sample * sample;
        for (size_t harmonic = 0; harmonic < real.size(); ++harmonic) {
            const double angle = kTwoPi * (2 * harmonic + 1) * phase;
            real[harmonic] += sample * std::cos(angle);
            imag[harmonic] += sample * std::sin(angle);
        }
    }
    double harmonicEnergy = 0;
    for (size_t i = 0; i < real.size(); ++i) {
        harmonicEnergy += 2 * (real[i] * real[i] + imag[i] * imag[i]) / frames;
    }
    const double aliasRatio = (totalEnergy - harmonicEnergy) / harmonicEnergy;
    check(harmonicEnergy / frames > 0.75, "oscillator must retain its in-band harmonics");
    check(aliasRatio < 0.004, "square wave alias energy must stay below -24 dBc near 2.4 kHz at 48 kHz");
}

void verifyClapVoiceReleases() {
    VoiceParams params{};
    Snare2Voice voice;
    voice.trigger(1.0f, false, true, params, sampleRate);
    for (int i = 0; i < sampleRate / 2; ++i) voice.process(sampleRate);
    check(!voice.active, "clap must release once the last noise burst has decayed");
}

void verifyOpenHatRespondsToSharedTone() {
    VoiceParams dark{}, bright{};
    dark.values[DSParamOpenHatTone] = bright.values[DSParamOpenHatTone] = 0.60f;
    dark.values[DSParamOpenHatLevel] = bright.values[DSParamOpenHatLevel] = 1.0f;
    bright.values[DSParamClosedHatTone] = 1.0f;
    HiHatVoice darkHat, brightHat;
    darkHat.trigger(true, 1.0f, false, false, dark, sampleRate);
    brightHat.trigger(true, 1.0f, false, false, bright, sampleRate);
    float differences = 0;
    for (int i = 0; i < 2048; ++i) {
        differences += std::abs(darkHat.process(sampleRate) - brightHat.process(sampleRate));
    }
    check(differences > 10, "Hats Tone must change the open hat with its trim at the default");
}

void verifyOpenHatSharedToneAutomation() {
    constexpr int offset = 197;
    const std::array event{RenderEvent{offset, RenderEventType::parameter, DSParamClosedHatTone, 1}};
    auto play = [&](bool locked, bool automate) {
        auto engine = makeEngine();
        {
            std::lock_guard lock(engine->stateMutex());
            auto& pattern = engine->currentPatternMut();
            pattern.clear();
            auto& step = pattern.tracks[DSInstrumentOpenHat].steps[0];
            step.active = true;
            if (locked) step.setPLock(DSParamClosedHatTone, 0.25f);
        }
        engine->setPlaying(true);
        std::array<float, 512> audio{};
        render(*engine, audio, {}, automate ? std::span<const RenderEvent>(event) : std::span<const RenderEvent>{});
        return audio;
    };

    const auto normal = play(false, false);
    const auto automated = play(false, true);
    check(std::equal(normal.begin(), normal.begin() + offset, automated.begin()),
          "shared Hats Tone automation must preserve the prefix");
    check(std::abs(normal[offset] - automated[offset]) > 0.0001f,
          "shared Hats Tone automation must update a ringing open hat at the event sample");
    check(play(true, false) == play(true, true),
          "a step lock must override live automation of the open hat's shared tone");
}

void verifyOffsetsAndRamp() {
    auto engine = makeEngine();
    std::array<float, 1024> audio{};
    const std::array events{
        RenderEvent{128, RenderEventType::noteOn, DSParamKickDecay, 0, 0, 0, 36, 100},
        RenderEvent{512, RenderEventType::parameter, DSParamMasterLevel, 0, 256}
    };
    render(*engine, audio, {}, events);
    auto samples = std::span(audio);
    check(peak(samples.first(128)) == 0, "MIDI note must start at its sample offset");
    check(peak(samples.subspan(128, 384)) > 0.1f, "a later ramp must not mute the prefix");
    check(peak(samples.subspan(550, 170)) > 0.03f, "a ramp must interpolate");
    check(peak(samples.subspan(768)) == 0, "a ramp reaches the target at offset plus duration");

    auto splitEngine = makeEngine();
    std::array<float, 1024> split{};
    render(*splitEngine, std::span(split).first(600), {}, events);
    render(*splitEngine, std::span(split).subspan(600));
    check(audio == split, "ramp and MIDI output must be invariant across block boundaries");

    splitEngine->setParameter(DSParamMuteKick, 1);
    splitEngine->setParameter(DSParamMasterLevel, 1);
    splitEngine->allNotesOff();
    render(*splitEngine, split, {}, std::span(events).first(1));
    check(peak(split) == 0, "MIDI must respect mute, including retriggers");
}

void verifyHostTime() {
    auto engine = makeEngine();
    std::array<float, 64> audio{};
    render(*engine, audio, {true, true, 120, 2});
    check(engine->currentMasterStep() == 8 && engine->isPlaying(), "host start aligns playhead and publishes playing state");
    render(*engine, audio, {true, true, 120, 0});
    check(engine->currentMasterStep() == 0, "host seek/cycle is honored while already playing");
    render(*engine, audio, {true, false, 120, 0});
    check(!engine->isPlaying(), "host stop publishes stopped state");
}

size_t onsetForShift(int shift, int blockSize) {
    auto engine = makeEngine();
    {
        std::lock_guard lock(engine->stateMutex());
        auto& pattern = engine->currentPatternMut();
        pattern.clear();
        pattern.tracks[DSInstrumentKick].steps[1].active = true;
        pattern.tracks[DSInstrumentKick].steps[1].shiftTiming = static_cast<int8_t>(shift);
    }
    engine->setPlaying(true);
    std::vector<float> audio(11000);
    for (size_t position = 0; position < audio.size();) {
        auto buffer = std::span(audio).subspan(position, std::min<size_t>(blockSize, audio.size() - position));
        render(*engine, buffer);
        position += buffer.size();
    }
    return std::find_if(audio.begin(), audio.end(), [](float v) { return v != 0; }) - audio.begin();
}

void verifyMicrotiming() {
    const auto early = onsetForShift(-50, 128);
    const auto straight = onsetForShift(0, 257);
    const auto late = onsetForShift(50, 32);
    check(early >= 2999 && early <= 3000, "negative shift must play a half-step early");
    check(straight >= 5999 && straight <= 6000, "straight step onset");
    check(late >= 8999 && late <= 9000, "positive shift must play a half-step late");
    check(early == onsetForShift(-50, 257), "microtiming must be invariant across block boundaries");
}

void verifyPauseCancelsSequencerRepeats() {
    auto engine = makeEngine();
    {
        std::lock_guard lock(engine->stateMutex());
        engine->editSettings().syncMode = DSSyncInternal;
        engine->editSettings().pauseMode = DSPauseFromCurrent;
        auto& pattern = engine->currentPatternMut();
        pattern.clear();
        auto& step = pattern.tracks[DSInstrumentKick].steps[0];
        step.active = true;
        step.stepRepeat = 4;
    }
    engine->setPlaying(true);
    std::array<float, 4096> audio{};
    render(*engine, std::span(audio).first(64));
    const auto clicks = engine->padFlashCounter(DSInstrumentKick);
    check(clicks == 1, "step repeat starts with exactly one hit");
    engine->setPlaying(false);
    render(*engine, audio);
    check(engine->padFlashCounter(DSInstrumentKick) == clicks, "pause must cancel pending sequencer repeats");
}

void verifyRecordingAtStepBoundary() {
    auto engine = makeEngine();
    engine->reset(32768);
    {
        std::lock_guard lock(engine->stateMutex());
        engine->editSettings().syncMode = DSSyncInternal;
        engine->currentPatternMut().clear();
    }
    engine->setPlaying(true);
    engine->setRecording(true);
    std::array<float, 4096> audio{};
    const std::array events{RenderEvent{4095, RenderEventType::noteOn, DSParamKickDecay, 0, 0, 0, 36, 100}};
    render(*engine, audio, {}, events);
    std::lock_guard lock(engine->stateMutex());
    const auto& track = engine->currentPatternConst().tracks[DSInstrumentKick];
    check(!track.steps[0].active && track.steps[1].active, "a MIDI hit on the step boundary records on the new step");
}

void verifyVoiceLocks() {
    auto engine = makeEngine();
    {
        std::lock_guard lock(engine->stateMutex());
        auto& pattern = engine->currentPatternMut();
        pattern.clear();
        auto& step = pattern.tracks[DSInstrumentKick].steps[0];
        step.active = true;
        step.setPLock(DSParamKickPitch, 0.9f);
    }
    engine->setPlaying(true);
    std::array<float, 512> audio{};
    const std::array events{RenderEvent{196, RenderEventType::parameter, DSParamKickLevel, 0}};
    render(*engine, audio, {}, events);
    check(peak(std::span(audio).first(196)) > 0.01f, "locked voice plays before unconnected automation");
    check(peak(std::span(audio).subspan(196)) == 0, "locking pitch must not freeze level automation");
}

void verifyQueuedHostParameterOrdering() {
    auto engine = makeEngine();
    std::array<float, 64> audio{};
    engine->scheduleHostParameter(DSParamActiveBank, 1);
    engine->scheduleHostParameter(DSParamActiveBank, 0);
    render(*engine, audio);
    check(engine->activeBank() == 0, "queued host selection must respect the last write");

    auto snapshot = std::make_unique<ProjectState>();
    engine->captureProject(*snapshot);
    engine->scheduleHostParameter(DSParamActiveBank, 1);
    engine->restoreProject(*snapshot, true);
    render(*engine, audio);
    check(engine->activeBank() == 0, "host selection queued before restore cannot alter the restored project");

    engine->scheduleHostParameter(DSParamActiveBank, 2);
    render(*engine, audio);
    check(engine->activeBank() == 2, "host selection after restore must apply normally");
}

void verifyProjectRestoreIsAtomicInAudio() {
    auto engine = makeEngine();
    auto loudVoice = std::make_unique<ProjectState>();
    auto loudMaster = std::make_unique<ProjectState>();
    engine->captureProject(*loudVoice);
    *loudMaster = *loudVoice;
    loudVoice->parameters[DSParamKickLevel] = 1;
    loudVoice->parameters[DSParamMasterLevel] = 0;
    loudMaster->parameters[DSParamKickLevel] = 0;
    loudMaster->parameters[DSParamMasterLevel] = 1;
    engine->restoreProject(*loudVoice, true);

    std::atomic<bool> start{false};
    std::jthread control([&] {
        while (!start.load(std::memory_order_acquire)) std::this_thread::yield();
        for (int i = 0; i < 250; ++i) engine->restoreProject(i % 2 == 0 ? *loudMaster : *loudVoice, true);
    });
    start.store(true, std::memory_order_release);
    std::array<float, 128> audio{};
    const std::array events{RenderEvent{0, RenderEventType::noteOn, DSParamKickDecay, 0, 0, 0, 36, 100}};
    bool silent = true;
    for (int i = 0; i < 7500; ++i) {
        render(*engine, audio, {}, events);
        silent &= peak(audio) == 0;
    }
    check(silent, "render must never mix parameters from two concurrently restored projects");
}

void verifyTimestampedExternalMIDI() {
    auto engine = makeEngine();
    const RenderEvent kick{0, RenderEventType::noteOn, DSParamKickDecay, 0, 0, 0, 36, 100};
    // One test tick per audio sample. Place MIDI after the end of the first block.
    engine->sendMIDI(kick, 1150);
    HostTransportInfo host;
    host.audioHostTime = 1000;
    host.secondsPerHostTick = 1 / sampleRate;
    std::array<float, 128> audio{};
    render(*engine, audio, host);
    check(peak(audio) == 0, "external MIDI timestamps later than the current block must be retained");
    host.audioHostTime += audio.size();
    render(*engine, audio, host);
    check(peak(std::span(audio).first(22)) == 0 && peak(std::span(audio).subspan(22)) > 0.1f,
          "external MIDI starts at its sample position within the next block");
}

void verifyConcurrentControlAndRender() {
    auto engine = makeEngine();
    constexpr size_t frames = 64;
    constexpr int blocks = 3500;
    std::atomic<bool> start{false};
    std::jthread editor([&] {
        while (!start.load(std::memory_order_acquire)) std::this_thread::yield();
        for (int i = 0; i < 2500; ++i) {
            {
                std::lock_guard lock(engine->stateMutex());
                auto& pattern = engine->editPattern(0, 0);
                pattern.tracks[i % DSInstrumentCount].steps[i % 16].active = true;
                engine->editSettings().multiOutExtendedMode = (i % 2 == 0);
            }
            engine->setParameter(DSParamMasterDistortion, static_cast<float>(i % 101) / 100);
            engine->triggerPad(i % DSInstrumentCount, 1.0f, true, true);
            if ((i % 17) == 0) engine->allNotesOff();
        }
    });
    std::jthread midi([&] {
        while (!start.load(std::memory_order_acquire)) std::this_thread::yield();
        for (int i = 0; i < 4000; ++i) engine->handleMIDINoteOn(0, 36 + i % DSInstrumentCount, 127, 17);
    });
    engine->setPlaying(true);
    engine->setRecording(true);
    start.store(true, std::memory_order_release);
    std::array<float, frames> audio{};
    bool finite = true;
    bool fullScale = true;
    double longestMicroseconds = 0;
    for (int block = 0; block < blocks; ++block) {
        auto before = std::chrono::steady_clock::now();
        render(*engine, audio);
        auto elapsed = std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - before).count();
        longestMicroseconds = std::max(longestMicroseconds, elapsed);
        for (auto value : audio) {
            finite &= std::isfinite(value);
            fullScale &= std::abs(value) <= 1;
        }
    }
    check(finite && fullScale, "stress render must stay finite and within full scale");
    std::cout << "64-frame block deadline at 48 kHz: 1333 us, observed max " << longestMicroseconds
              << " us, queue overflow under synthetic burst: " << engine->droppedEvents() << '\n';
}

} // namespace

int main() {
    verifyBandlimitedSquare();
    verifyClapVoiceReleases();
    verifyOpenHatRespondsToSharedTone();
    verifyOpenHatSharedToneAutomation();
    verifyOffsetsAndRamp();
    verifyHostTime();
    verifyMicrotiming();
    verifyVoiceLocks();
    verifyRecordingAtStepBoundary();
    verifyPauseCancelsSequencerRepeats();
    verifyTimestampedExternalMIDI();
    verifyQueuedHostParameterOrdering();
    verifyProjectRestoreIsAtomicInAudio();
    verifyConcurrentControlAndRender();
    return success ? 0 : 1;
}
