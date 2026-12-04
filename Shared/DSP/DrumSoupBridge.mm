#import "DrumSoupBridge.h"
#import "DrumSoupEngine.hpp"
#include <memory>
#include <vector>
#include <cmath>
#include <mach/mach_time.h>
#import <CoreMIDI/MIDIMessages.h>

using namespace drumsoup;

@implementation DrumSoupStepSnapshot
@end

@implementation DrumSoupTrackSnapshot
@end

@implementation DrumSoupPatternSnapshot
@end

@implementation DrumSoupDeviceSettingsSnapshot
@end

namespace {

bool parseChannelVoice(uint8_t status, uint8_t note, uint8_t value, RenderEvent& item) {
    if (note > 127 || value > 127) return false;
    item.channel = status & 0x0F;
    item.note = note;
    item.velocity = value;
    switch (status & 0xF0) {
        case 0x90: item.type = RenderEventType::noteOn; return value != 0;
        case 0xB0: item.type = RenderEventType::controlChange; return true;
        default: return false;
    }
}

template <class Visitor>
void visitChannelVoice(const MIDIEventList *list, Visitor&& visit) {
    if (!list) return;
    MIDIEventListForEachEvent(list, [](void* context, MIDITimeStamp time, MIDIUniversalMessage message) {
        RenderEvent event;
        bool accepted = false;
        if (message.type == kMIDIMessageTypeChannelVoice1) {
            const auto& midi = message.channelVoice1;
            const auto status = static_cast<uint8_t>((midi.status << 4) | midi.channel);
            if (midi.status == kMIDICVStatusNoteOn) {
                accepted = parseChannelVoice(status, midi.note.number, midi.note.velocity, event);
            } else if (midi.status == kMIDICVStatusControlChange) {
                accepted = parseChannelVoice(status, midi.controlChange.index, midi.controlChange.data, event);
            }
        } else if (message.type == kMIDIMessageTypeChannelVoice2) {
            const auto& midi = message.channelVoice2;
            const auto status = static_cast<uint8_t>((midi.status << 4) | midi.channel);
            if (midi.status == kMIDICVStatusNoteOn && midi.note.velocity > 0) {
                const auto velocity = static_cast<uint8_t>(std::max(1, int(midi.note.velocity >> 9)));
                accepted = parseChannelVoice(status, midi.note.number, velocity, event);
            } else if (midi.status == kMIDICVStatusControlChange) {
                const auto value = static_cast<uint8_t>(midi.controlChange.data >> 25);
                accepted = parseChannelVoice(status, midi.controlChange.index, value, event);
            }
        }
        if (accepted) (*static_cast<std::remove_reference_t<Visitor>*>(context))(event, time);
    }, &visit);
}

struct MultiBusRenderCache {
    double lastSampleTime = 0;
    AUAudioFrameCount lastFrameCount = 0;
    uint16_t renderedBuses = 0;
    bool hasRenderedOnce = false;
    bool timestampValid = false;
    double secondsPerHostTick = 0;
    std::array<std::atomic<bool>, kNumOutputBuses> busEnabled{};
    std::array<std::vector<float>, kNumOutputBuses> scratchL;
    std::array<std::vector<float>, kNumOutputBuses> scratchR;
    std::array<RenderEvent, 2048> events{};

    MultiBusRenderCache() {
        busEnabled[0].store(true, std::memory_order_relaxed);
        mach_timebase_info_data_t clock{};
        if (mach_timebase_info(&clock) == KERN_SUCCESS && clock.denom != 0) {
            secondsPerHostTick = double(clock.numer) / clock.denom / 1e9;
        }
        prepare(4096);
    }

    void prepare(AUAudioFrameCount frames) {
        for (auto& buffer : scratchL) buffer.resize(frames);
        for (auto& buffer : scratchR) buffer.resize(frames);
        reset();
    }

    void reset() {
        hasRenderedOnce = false;
        renderedBuses = 0;
    }
};

} // namespace

namespace {

NSDictionary *encodeArrangement(const decltype(ProjectState::banks)& banks, const decltype(ProjectState::songs)& songs) {
    // Non-empty patterns (compact representation!)
    NSMutableArray *patternsArr = [NSMutableArray array];
    for (int b = 0; b < kNumBanks; ++b) {
        for (int p = 0; p < kPatternsPerBank; ++p) {
            const auto &pat = banks[b][p];
            if (pat == PatternData{}) {
                continue;
            }
            NSMutableArray *tracksArr = [NSMutableArray arrayWithCapacity:DSInstrumentCount];
            for (int t = 0; t < DSInstrumentCount; ++t) {
                const auto &tr = pat.tracks[t];
                NSMutableArray *stepsArr = [NSMutableArray array];
                for (int s = 0; s < kMaxSteps; ++s) {
                    const auto &st = tr.steps[s];
                    if (st == StepEvent{}) {
                        continue;
                    }
                    NSMutableDictionary *pl = [NSMutableDictionary dictionary];
                    for (uint8_t k = 0; k < st.plockCount; ++k) {
                        if (st.plocks[k].isValid()) {
                            pl[[NSString stringWithFormat:@"%u", st.plocks[k].paramID]] = @(st.plocks[k].value);
                        }
                    }
                    [stepsArr addObject:@{
                        @"s": @(s),
                        @"a": @(st.active),
                        @"ac": @(st.accent),
                        @"c": @(st.color),
                        @"v": @(st.velocity),
                        @"sh": @(st.shiftTiming),
                        @"r": @(st.stepRepeat),
                        @"pl": pl
                    }];
                }
                [tracksArr addObject:@{
                    @"len": @(tr.length),
                    @"sw": @(tr.swing),
                    @"swc": @(tr.swingCurrentTrack),
                    @"rn": @(tr.random),
                    @"rnc": @(tr.randomCurrentTrack),
                    @"steps": stepsArr
                }];
            }
            [patternsArr addObject:@{
                @"b": @(b),
                @"p": @(p),
                @"len": @(pat.length),
                @"div": @(static_cast<int>(pat.timeDivision)),
                @"poly": @(pat.polyrhythm),
                @"bpm": @(pat.tempoBPM),
                @"sw": @(pat.swing),
                @"rn": @(pat.random),
                @"tracks": tracksArr
            }];
        }
    }

    // Songs
    NSMutableArray *songsArr = [NSMutableArray array];
    for (int i = 0; i < kNumSongs; ++i) {
        const auto &song = songs[i];
        if (song.length == 0) continue;
        NSMutableArray *entries = [NSMutableArray arrayWithCapacity:song.length];
        for (int e = 0; e < song.length; ++e) {
            [entries addObject:@{@"b": @(song.entries[e].bank), @"p": @(song.entries[e].pattern)}];
        }
        [songsArr addObject:@{@"idx": @(i), @"entries": entries}];
    }

    return @{@"patterns": patternsArr, @"songs": songsArr};
}

} // namespace

@interface DrumSoupUndoSnapshot () {
    @public
    std::unique_ptr<ProjectCheckpoint> _checkpoint;
}
- (instancetype)initWithEngine:(DrumSoupEngine&)engine;
@end

@implementation DrumSoupUndoSnapshot
- (instancetype)initWithEngine:(DrumSoupEngine&)engine {
    self = [super init];
    if (self) {
        _checkpoint = std::make_unique<ProjectCheckpoint>();
        engine.captureCheckpoint(*_checkpoint);
    }
    return self;
}

- (BOOL)matchesSnapshot:(DrumSoupUndoSnapshot *)other {
    return *_checkpoint == *other->_checkpoint;
}
@end

@interface DrumSoupEngineBridge () {
    std::shared_ptr<DrumSoupEngine> _engine;
    std::shared_ptr<MultiBusRenderCache> _cache;
}
@end

namespace {

struct ProjectStateReader {
    bool valid = true;

    NSDictionary *dictionary(id object) {
        if ([object isKindOfClass:NSDictionary.class]) return object;
        valid = false;
        return @{};
    }

    NSArray *array(id object, NSUInteger limit) {
        if ([object isKindOfClass:NSArray.class] && [object count] <= limit) return object;
        valid = false;
        return @[];
    }

    double number(id object, double minimum, double maximum, double fallback = 0) {
        if ([object isKindOfClass:NSNumber.class]) {
            double value = [object doubleValue];
            if (std::isfinite(value) && value >= minimum && value <= maximum) return value;
        }
        valid = false;
        return fallback;
    }

    int integer(id object, int minimum, int maximum, int fallback = 0) {
        double value = number(object, minimum, maximum, fallback);
        if (std::trunc(value) == value) return static_cast<int>(value);
        valid = false;
        return fallback;
    }

    int parameterID(id object) {
        if ([object isKindOfClass:NSString.class]) {
            int value = [object intValue];
            if (value >= 0 && value < static_cast<int>(DSParamMaxAddress) &&
                [object isEqualToString:[NSString stringWithFormat:@"%d", value]]) return value;
        }
        valid = false;
        return 0;
    }

    float parameter(id object, DrumSoupParamID key) {
        float value = static_cast<float>(number(object, -100000, 100000));
        float sanitized = DrumSoupEngine::sanitizeParameter(key, value);
        if (sanitized != value) valid = false;
        return sanitized;
    }

    void readPattern(id object, PatternData& pattern) {
        NSDictionary *data = dictionary(object);
        pattern.length = integer(data[@"len"], 1, kMaxSteps, 16);
        pattern.timeDivision = static_cast<DrumSoupTimeDivision>(integer(data[@"div"], DSTimeDiv1_8, DSTimeDiv1_32, DSTimeDiv1_16));
        pattern.polyrhythm = integer(data[@"poly"], 0, 1);
        pattern.tempoBPM = number(data[@"bpm"], 30, 300, 120);
        pattern.swing = number(data[@"sw"], 50, 75, 50);
        pattern.random = number(data[@"rn"], 0, 100);
        NSArray *tracks = array(data[@"tracks"], DSInstrumentCount);
        for (NSUInteger t = 0; t < tracks.count; ++t) {
            NSDictionary *trackData = dictionary(tracks[t]);
            auto& track = pattern.tracks[t];
            track.length = integer(trackData[@"len"], 1, kMaxSteps, 16);
            track.swing = number(trackData[@"sw"], 50, 75, 50);
            track.swingCurrentTrack = integer(trackData[@"swc"], 0, 1);
            track.random = number(trackData[@"rn"], 0, 100);
            track.randomCurrentTrack = integer(trackData[@"rnc"], 0, 1);
            std::array<bool, kMaxSteps> seen{};
            for (id object in array(trackData[@"steps"], kMaxSteps)) {
                NSDictionary *stepData = dictionary(object);
                const int index = integer(stepData[@"s"], 0, kMaxSteps - 1);
                if (seen[index]) valid = false;
                seen[index] = true;
                auto& step = track.steps[index];
                step.active = integer(stepData[@"a"], 0, 1);
                step.accent = integer(stepData[@"ac"], 0, 1);
                step.color = integer(stepData[@"c"], 0, 1);
                step.velocity = integer(stepData[@"v"], 1, 127, 96);
                step.shiftTiming = integer(stepData[@"sh"], -50, 50);
                step.stepRepeat = integer(stepData[@"r"], 1, 4, 1);
                NSDictionary *locks = dictionary(stepData[@"pl"]);
                if (locks.count > kMaxPLocksPerStep) { valid = false; continue; }
                for (id key in locks) {
                    auto id = static_cast<DrumSoupParamID>(parameterID(key));
                    step.setPLock(id, parameter(locks[key], id));
                }
            }
        }
    }

    void readSettings(id object, DeviceSettings& settings) {
        NSDictionary *data = dictionary(object);
        auto option = [&](NSString *key, int maximum, int fallback) {
            return data[key] ? integer(data[key], 0, maximum, fallback) : fallback;
        };
        settings.syncMode = static_cast<DrumSoupSyncMode>(option(@"syncMode", DSSyncHost, settings.syncMode));
        settings.globalBPM = option(@"globalBPM", 1, settings.globalBPM);
        settings.waitToLoadPattern = option(@"waitToLoad", 1, settings.waitToLoadPattern);
        settings.nextBankImmediate = option(@"nextBank", 1, settings.nextBankImmediate);
        settings.pauseMode = static_cast<DrumSoupPauseMode>(option(@"pauseMode", DSPauseFromBeginning, settings.pauseMode));
        settings.muteSoloMode = static_cast<DrumSoupMuteSoloMode>(option(@"muteSoloMode", DSMuteSoloLatch, settings.muteSoloMode));
        if (data[@"accentThresh"]) settings.accentVelocityThreshold = integer(data[@"accentThresh"], 1, 127, 110);
        settings.stepRepeatRandomizer = option(@"srRand", 1, settings.stepRepeatRandomizer);
        if (data[@"srProb"]) settings.stepRepeatProbability = number(data[@"srProb"], 0, 100, 100);
        settings.metroDivision = static_cast<DrumSoupMetroDivision>(option(@"metroDiv", DSMetroDiv1_32, settings.metroDivision));
        settings.unquantizedRecord = option(@"unquant", 1, settings.unquantizedRecord);
        settings.localControl = option(@"localCtrl", 1, settings.localControl);
        settings.removeMultiOutFromMix = option(@"removeMultiOut", 1, settings.removeMultiOutFromMix);
        settings.multiOutExtendedMode = option(@"multiOutExt", 1, settings.multiOutExtendedMode);
        settings.midiChannel = option(@"midiCh", 16, settings.midiChannel);
        auto readMap = [&](NSString *key, auto& map) {
            if (!data[key]) return;
            NSArray *notes = array(data[key], DSInstrumentCount);
            if (notes.count != DSInstrumentCount) { valid = false; return; }
            for (NSUInteger i = 0; i < notes.count; ++i) map[i] = integer(notes[i], 0, 127, map[i]);
        };
        readMap(@"dmNormal", settings.drumMapNormal);
        readMap(@"dmColor", settings.drumMapColor);
    }

    bool readArrangement(NSDictionary *in, decltype(ProjectState::banks)& banks, decltype(ProjectState::songs)& songs) {
        bool seenPatterns[kNumBanks][kPatternsPerBank]{};
        for (id object in array(in[@"patterns"], kNumBanks * kPatternsPerBank)) {
            if (!valid) return false;
            NSDictionary *pattern = dictionary(object);
            int bank = integer(pattern[@"b"], 0, kNumBanks - 1);
            int index = integer(pattern[@"p"], 0, kPatternsPerBank - 1);
            if (seenPatterns[bank][index]) return false;
            seenPatterns[bank][index] = true;
            readPattern(pattern, banks[bank][index]);
        }

        bool seenSongs[kNumSongs]{};
        for (id object in array(in[@"songs"], kNumSongs)) {
            if (!valid) return false;
            NSDictionary *song = dictionary(object);
            int index = integer(song[@"idx"], 0, kNumSongs - 1);
            if (seenSongs[index]) return false;
            seenSongs[index] = true;
            auto& target = songs[index];
            NSArray *entries = array(song[@"entries"], kMaxSongEntries);
            target.length = static_cast<int>(entries.count);
            for (NSUInteger i = 0; i < entries.count; ++i) {
                NSDictionary *entry = dictionary(entries[i]);
                target.entries[i].bank = integer(entry[@"b"], 0, kNumBanks - 1);
                target.entries[i].pattern = integer(entry[@"p"], 0, kPatternsPerBank - 1);
            }
        }
        return valid;
    }

    bool read(id object, ProjectCheckpoint& checkpoint) {
        NSDictionary *in = dictionary(object);
        const int version = integer(in[@"formatVersion"], 1, 2);
        if (!valid) return false;
        auto& state = checkpoint.live;
        NSDictionary *parameters = dictionary(in[@"params"]);
        if (parameters.count > DSParamMaxAddress) return false;
        for (size_t i = 0; i < state.parameters.size(); ++i) {
            state.parameters[i] = DrumSoupEngine::defaultParameterValue(static_cast<DrumSoupParamID>(i));
        }
        for (id key in parameters) {
            auto id = static_cast<DrumSoupParamID>(parameterID(key));
            state.parameters[id] = parameter(parameters[key], id);
        }

        if (!readArrangement(in, state.banks, state.songs)) return false;
        readSettings(in[@"settings"], state.settings);
        if (version == 1) {
            checkpoint.savedBanks = state.banks;
            checkpoint.savedSongs = state.songs;
        } else if (!readArrangement(dictionary(in[@"saved"]), checkpoint.savedBanks, checkpoint.savedSongs)) {
            return false;
        }
        return valid;
    }
};

} // namespace

@implementation DrumSoupEngineBridge

- (instancetype)init {
    self = [super init];
    if (self) {
        _engine = std::make_shared<DrumSoupEngine>();
        _cache = std::make_shared<MultiBusRenderCache>();
    }
    return self;
}

- (void)resetWithSampleRate:(double)sampleRate {
    _engine->reset(sampleRate);
    _cache->reset();
}

- (BOOL)prepareMaximumFrames:(AUAudioFrameCount)frames {
    if (frames == 0 || frames > 262144) return NO;
    try {
        _cache->prepare(frames);
        return YES;
    } catch (const std::bad_alloc&) {
        return NO;
    }
}

- (double)sampleRate {
    return _engine->sampleRate();
}

- (void)setBusEnabled:(BOOL)enabled forBus:(NSInteger)busIndex {
    if (busIndex >= 0 && busIndex < kNumOutputBuses) {
        _cache->busEnabled[busIndex].store(enabled ? true : false, std::memory_order_relaxed);
    }
}

- (AUInternalRenderBlock)createInternalRenderBlockWithTransportBlock:(nullable AUHostTransportStateBlock)transportBlock
                                                 musicalContextBlock:(nullable AUHostMusicalContextBlock)musicalContextBlock {
    std::shared_ptr<DrumSoupEngine> engine = _engine;
    std::shared_ptr<MultiBusRenderCache> cache = _cache;

    return ^AUAudioUnitStatus(AudioUnitRenderActionFlags *actionFlags,
                              const AudioTimeStamp *timestamp,
                              AUAudioFrameCount frameCount,
                              NSInteger outputBusNumber,
                              AudioBufferList *outputData,
                              const AURenderEvent *realtimeEventListHead,
                              AURenderPullInputBlock __unsafe_unretained pullInputBlock) {
        (void)pullInputBlock;
        if (outputBusNumber < 0 || outputBusNumber >= kNumOutputBuses) return kAudioUnitErr_InvalidElement;
        if (frameCount > cache->scratchL[0].size()) return kAudioUnitErr_TooManyFramesToProcess;

        const UInt32 byteCount = sizeof(float) * frameCount;
        if (frameCount != 0) {
            if (outputData == nullptr || outputData->mNumberBuffers != 2) return kAudioUnitErr_FormatNotSupported;
            for (int channel = 0; channel < 2; ++channel) {
                const auto& buffer = outputData->mBuffers[channel];
                if (buffer.mNumberChannels != 1) return kAudioUnitErr_FormatNotSupported;
                if (buffer.mData && buffer.mDataByteSize < byteCount) return kAudio_ParamError;
            }
        }

        const bool timeValid = timestamp && (timestamp->mFlags & kAudioTimeStampSampleTimeValid) && std::isfinite(timestamp->mSampleTime);
        const double time = timeValid ? timestamp->mSampleTime : 0;
        const uint16_t busMask = uint16_t{1} << outputBusNumber;
        const bool needRender = !cache->hasRenderedOnce || cache->lastFrameCount != frameCount ||
            cache->timestampValid != timeValid ||
            (timeValid ? cache->lastSampleTime != time : (cache->renderedBuses & busMask) != 0);
        if (needRender || frameCount == 0) {
            cache->hasRenderedOnce = frameCount != 0;
            cache->lastSampleTime = time;
            cache->lastFrameCount = frameCount;
            cache->timestampValid = timeValid;
            cache->renderedBuses = 0;

            size_t eventCount = 0;
            bool overflow = false;
            auto append = [&](const RenderEvent& event) {
                if (eventCount < cache->events.size()) cache->events[eventCount++] = event;
                else overflow = true;
            };
            for (const AURenderEvent *event = realtimeEventListHead; event && !overflow; event = event->head.next) {
                const double offset = timeValid ? static_cast<double>(event->head.eventSampleTime) - time : 0;
                RenderEvent item;
                item.sampleOffset = static_cast<int32_t>(std::clamp(offset, 0.0, frameCount > 0 ? double(frameCount - 1) : 0.0));
                switch (event->head.eventType) {
                    case AURenderEventParameter:
                    case AURenderEventParameterRamp: {
                        const auto& parameter = event->parameter;
                        if (parameter.parameterAddress >= DSParamMaxAddress) break;
                        item.parameter = static_cast<DrumSoupParamID>(parameter.parameterAddress);
                        item.value = parameter.value;
                        item.rampFrames = event->head.eventType == AURenderEventParameterRamp ?
                            static_cast<int32_t>(std::min<AUAudioFrameCount>(INT32_MAX, parameter.rampDurationSampleFrames)) : 0;
                        append(item);
                        break;
                    }
                    case AURenderEventMIDI: {
                        const auto& midi = event->MIDI;
                        if (midi.length >= 3 && parseChannelVoice(midi.data[0], midi.data[1], midi.data[2], item)) append(item);
                        break;
                    }
                    case AURenderEventMIDIEventList:
                        visitChannelVoice(&event->MIDIEventsList.eventList, [&](RenderEvent message, uint64_t) {
                            message.sampleOffset = item.sampleOffset;
                            append(message);
                        });
                        break;
                    default: break;
                }
            }
            if (overflow) engine->reportDroppedEvents();

            MultiOutBuffers outs;
            for (int b = 0; b < kNumOutputBuses; ++b) {
                outs.busEnabled[b] = b == 0 || cache->busEnabled[b].load(std::memory_order_relaxed);
                outs.left[b] = cache->scratchL[b].data();
                outs.right[b] = cache->scratchR[b].data();
            }

            HostTransportInfo host;
            host.beatValid = false;
            host.tempoValid = false;
            if (timestamp && (timestamp->mFlags & kAudioTimeStampHostTimeValid)) {
                host.audioHostTime = timestamp->mHostTime;
                host.secondsPerHostTick = cache->secondsPerHostTick;
            }
            if (transportBlock != nullptr) {
                AUHostTransportStateFlags flags = 0;
                double samplePos = 0;
                if (transportBlock(&flags, &samplePos, nullptr, nullptr)) {
                    host.valid = true;
                    host.isPlaying = (flags & AUHostTransportStateMoving) != 0;
                    host.discontinuity = (flags & AUHostTransportStateChanged) != 0;
                }
            }
            if (musicalContextBlock && musicalContextBlock(&host.tempoBPM, nullptr, nullptr, &host.currentBeat, nullptr, nullptr)) {
                host.beatValid = std::isfinite(host.currentBeat);
                host.tempoValid = std::isfinite(host.tempoBPM) && host.tempoBPM > 0;
            }
            engine->process(static_cast<int32_t>(frameCount), outs, host, std::span(cache->events.data(), eventCount));
        }

        if (frameCount == 0) return noErr;
        cache->renderedBuses |= busMask;
        const bool enabled = outputBusNumber == 0 || cache->busEnabled[outputBusNumber].load(std::memory_order_relaxed);
        float* channels[] = {cache->scratchL[outputBusNumber].data(), cache->scratchR[outputBusNumber].data()};
        for (int channel = 0; channel < 2; ++channel) {
            auto& buffer = outputData->mBuffers[channel];
            if (!buffer.mData) {
                buffer.mData = channels[channel];
                if (!enabled) std::memset(buffer.mData, 0, byteCount);
            } else if (enabled) {
                std::memcpy(buffer.mData, channels[channel], byteCount);
            } else {
                std::memset(buffer.mData, 0, byteCount);
            }
            buffer.mDataByteSize = byteCount;
        }
        if (actionFlags) {
            if (!enabled) *actionFlags |= kAudioUnitRenderAction_OutputIsSilence;
            else *actionFlags &= ~kAudioUnitRenderAction_OutputIsSilence;
        }
        return noErr;
    };
}

- (void)renderFrames:(NSInteger)frameCount
             mixLeft:(float *)mixL
            mixRight:(float *)mixR
            kickLeft:(float *)kickL
          snaresLeft:(float *)snaresL
            hatsLeft:(float *)hatsL
              fmLeft:(float *)fmL
         hostPlaying:(BOOL)hostPlaying
             hostBPM:(double)hostBPM
            hostBeat:(double)hostBeat
           hostValid:(BOOL)hostValid {
    MultiOutBuffers outs;
    outs.busEnabled[0] = true;
    outs.left[0] = mixL;
    outs.right[0] = mixR;

    outs.busEnabled[1] = (kickL != nullptr);
    outs.left[1] = kickL;

    outs.busEnabled[2] = (snaresL != nullptr);
    outs.left[2] = snaresL;

    outs.busEnabled[8] = (hatsL != nullptr);
    outs.left[8] = hatsL;

    outs.busEnabled[9] = (fmL != nullptr);
    outs.left[9] = fmL;

    HostTransportInfo host;
    host.valid = hostValid ? true : false;
    host.isPlaying = hostPlaying ? true : false;
    host.tempoBPM = hostBPM;
    host.currentBeat = hostBeat;

    _engine->process(static_cast<int32_t>(frameCount), outs, host);
}

- (void)renderTenBusFrames:(NSInteger)frameCount
                   mixLeft:(float *)mixL
                  mixRight:(float *)mixR
                  kickLeft:(nullable float *)kickL
                snare1Left:(nullable float *)snare1L
                snare2Left:(nullable float *)snare2L
                 tomHiLeft:(nullable float *)tomHiL
                tomLowLeft:(nullable float *)tomLowL
                cymbalLeft:(nullable float *)cymbalL
               cowbellLeft:(nullable float *)cowbellL
                  hatsLeft:(nullable float *)hatsL
                    fmLeft:(nullable float *)fmL {
    MultiOutBuffers outs;
    outs.busEnabled[0] = true;              outs.left[0] = mixL; outs.right[0] = mixR;
    outs.busEnabled[1] = (kickL != nil);    outs.left[1] = kickL;
    outs.busEnabled[2] = (snare1L != nil);  outs.left[2] = snare1L;
    outs.busEnabled[3] = (snare2L != nil);  outs.left[3] = snare2L;
    outs.busEnabled[4] = (tomHiL != nil);   outs.left[4] = tomHiL;
    outs.busEnabled[5] = (tomLowL != nil);  outs.left[5] = tomLowL;
    outs.busEnabled[6] = (cymbalL != nil);  outs.left[6] = cymbalL;
    outs.busEnabled[7] = (cowbellL != nil); outs.left[7] = cowbellL;
    outs.busEnabled[8] = (hatsL != nil);    outs.left[8] = hatsL;
    outs.busEnabled[9] = (fmL != nil);      outs.left[9] = fmL;

    HostTransportInfo host;
    _engine->process(static_cast<int32_t>(frameCount), outs, host);
}

// ---------------------------------------------------------------------------
// Parameters
// ---------------------------------------------------------------------------
- (void)setParameter:(DrumSoupParamID)paramID value:(float)value {
    _engine->setParameter(paramID, value);
}

- (void)scheduleHostParameter:(DrumSoupParamID)paramID value:(float)value {
    _engine->scheduleHostParameter(paramID, value);
}

- (float)getParameter:(DrumSoupParamID)paramID {
    return _engine->getParameter(paramID);
}

+ (float)defaultValueForParameter:(DrumSoupParamID)paramID {
    return DrumSoupEngine::defaultParameterValue(paramID);
}

// ---------------------------------------------------------------------------
// Transport & Live Play
// ---------------------------------------------------------------------------
- (void)setPlaying:(BOOL)playing { _engine->setPlaying(playing ? true : false); }
- (BOOL)isPlaying { return _engine->isPlaying() ? YES : NO; }
- (double)hostTempo { return _engine->hostTempo(); }
- (void)stop { _engine->stop(); }
- (void)allNotesOff { _engine->allNotesOff(); }
- (void)setRecording:(BOOL)recording { _engine->setRecording(recording ? true : false); }
- (BOOL)isRecording { return _engine->isRecording() ? YES : NO; }
- (void)setLiveEraseHeld:(BOOL)held { _engine->setLiveEraseHeld(held ? true : false); }
- (void)setPad:(NSInteger)instrument held:(BOOL)held { _engine->setPadHeld(static_cast<int>(instrument), held ? true : false); }

- (void)triggerPad:(NSInteger)instrument
          velocity:(float)velocity
       forceAccent:(BOOL)forceAccent
        forceColor:(BOOL)forceColor
     recordIfArmed:(BOOL)recordIfArmed {
    _engine->triggerPad(static_cast<int>(instrument), velocity, forceAccent ? true : false, forceColor ? true : false, recordIfArmed ? true : false);
}

- (void)sendMIDINoteOnChannel:(uint8_t)channel note:(uint8_t)note velocity:(uint8_t)velocity {
    _engine->handleMIDINoteOn(channel, note, velocity, 0);
}

- (void)sendMIDIEventList:(const MIDIEventList *)eventList {
    visitChannelVoice(eventList, [&](RenderEvent event, uint64_t timestamp) {
        _engine->sendMIDI(event, timestamp);
    });
}

- (uint64_t)projectRevision { return _engine->projectRevision(); }
- (uint64_t)droppedEventCount { return _engine->droppedEvents(); }

// ---------------------------------------------------------------------------
// Telemetry
// ---------------------------------------------------------------------------
- (NSInteger)activeBank { return _engine->activeBank(); }
- (NSInteger)activePattern { return _engine->activePattern(); }
- (NSInteger)pendingBank { return _engine->pendingBank(); }
- (NSInteger)pendingPattern { return _engine->pendingPattern(); }
- (NSInteger)activeSong { return _engine->activeSong(); }
- (NSInteger)currentSongStep { return _engine->currentSongStep(); }
- (BOOL)isSongMode { return _engine->isSongMode() ? YES : NO; }
- (NSInteger)currentMasterStep { return _engine->currentMasterStep(); }
- (NSInteger)currentTrackStep:(NSInteger)track { return _engine->currentTrackStep(static_cast<int>(track)); }
- (uint32_t)padFlashCounter:(NSInteger)instrument { return _engine->padFlashCounter(static_cast<int>(instrument)); }
- (float)peakMeterMix { return _engine->peakMeterMix(); }

// ---------------------------------------------------------------------------
// Pattern & Step Editing
// ---------------------------------------------------------------------------
- (DrumSoupPatternSnapshot *)snapshotCurrentPattern {
    std::lock_guard lock(_engine->stateMutex());
    const auto &pat = _engine->currentPatternConst();

    DrumSoupPatternSnapshot *snap = [[DrumSoupPatternSnapshot alloc] init];
    snap.length = pat.length;
    snap.timeDivision = pat.timeDivision;
    snap.polyrhythm = pat.polyrhythm ? YES : NO;
    snap.tempoBPM = pat.tempoBPM;
    snap.swing = pat.swing;
    snap.randomAmount = pat.random;

    NSMutableArray<DrumSoupTrackSnapshot *> *tracksArr = [NSMutableArray arrayWithCapacity:DSInstrumentCount];
    for (int t = 0; t < DSInstrumentCount; ++t) {
        const auto &tr = pat.tracks[t];
        DrumSoupTrackSnapshot *ts = [[DrumSoupTrackSnapshot alloc] init];
        ts.length = tr.length;
        ts.swing = tr.swing;
        ts.swingCurrentTrack = tr.swingCurrentTrack ? YES : NO;
        ts.randomAmount = tr.random;
        ts.randomCurrentTrack = tr.randomCurrentTrack ? YES : NO;

        NSMutableArray<DrumSoupStepSnapshot *> *stepsArr = [NSMutableArray arrayWithCapacity:kMaxSteps];
        for (int s = 0; s < kMaxSteps; ++s) {
            const auto &st = tr.steps[s];
            DrumSoupStepSnapshot *ss = [[DrumSoupStepSnapshot alloc] init];
            ss.active = st.active ? YES : NO;
            ss.accent = st.accent ? YES : NO;
            ss.color = st.color ? YES : NO;
            ss.velocity = st.velocity;
            ss.shiftTiming = st.shiftTiming;
            ss.stepRepeat = st.stepRepeat;

            NSMutableDictionary<NSNumber *, NSNumber *> *pl = [NSMutableDictionary dictionaryWithCapacity:st.plockCount];
            for (uint8_t k = 0; k < st.plockCount; ++k) {
                if (st.plocks[k].isValid()) {
                    pl[@(st.plocks[k].paramID)] = @(st.plocks[k].value);
                }
            }
            ss.plocks = pl;
            [stepsArr addObject:ss];
        }
        ts.steps = stepsArr;
        [tracksArr addObject:ts];
    }
    snap.tracks = tracksArr;
    return snap;
}

- (BOOL)patternHasEventsInBank:(NSInteger)bank pattern:(NSInteger)pattern {
    if (bank < 0 || bank >= kNumBanks || pattern < 0 || pattern >= kPatternsPerBank) return NO;
    std::lock_guard lock(_engine->stateMutex());
    return _engine->banks()[bank][pattern].hasAnyEvents() ? YES : NO;
}

- (BOOL)bankHasEvents:(NSInteger)bank {
    if (bank < 0 || bank >= kNumBanks) return NO;
    std::lock_guard lock(_engine->stateMutex());
    for (int p = 0; p < kPatternsPerBank; ++p) {
        if (_engine->banks()[bank][p].hasAnyEvents()) return YES;
    }
    return NO;
}

- (void)setStepActive:(BOOL)active accent:(BOOL)accent forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard lock(_engine->stateMutex());
    auto &st = _engine->currentPatternMut().tracks[track].steps[step];
    st.active = active ? true : false;
    st.accent = (active && accent) ? true : false;
    st.velocity = st.accent ? _engine->settings().accentVelocityThreshold : 96;
}

- (void)setStepColor:(BOOL)color forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].color = color ? true : false;
}

- (void)setStepVelocity:(NSInteger)velocity forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard lock(_engine->stateMutex());
    uint8_t v = static_cast<uint8_t>(std::clamp<NSInteger>(velocity, 1, 127));
    auto &st = _engine->currentPatternMut().tracks[track].steps[step];
    st.velocity = v;
    st.accent = (v >= _engine->settings().accentVelocityThreshold);
}

- (void)setStepShiftTiming:(NSInteger)shift forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].shiftTiming =
        static_cast<int8_t>(std::clamp<NSInteger>(shift, -50, 50));
}

- (void)setTrackShiftTimingAll:(NSInteger)shift forTrack:(NSInteger)track {
    if (track < 0 || track >= DSInstrumentCount) return;
    std::lock_guard lock(_engine->stateMutex());
    int8_t sh = static_cast<int8_t>(std::clamp<NSInteger>(shift, -50, 50));
    for (auto &st : _engine->currentPatternMut().tracks[track].steps) {
        if (st.active) st.shiftTiming = sh;
    }
}

- (void)setStepRepeat:(NSInteger)repeat forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].stepRepeat =
        static_cast<uint8_t>(std::clamp<NSInteger>(repeat, 1, 4));
}

- (void)setStepPLockParam:(DrumSoupParamID)paramID value:(float)value forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].setPLock(paramID, value);
}

- (void)removeStepPLockParam:(DrumSoupParamID)paramID forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].removePLock(paramID);
}

- (void)clearStepPLocksForTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].clearPLocks();
}

// ---------------------------------------------------------------------------
// Pattern / Track / Bank / Song Operations
// ---------------------------------------------------------------------------
- (void)setPatternLength:(NSInteger)length forTrack:(NSInteger)track {
    int32_t len = static_cast<int32_t>(std::clamp<NSInteger>(length, 1, kMaxSteps));
    std::lock_guard lock(_engine->stateMutex());
    auto &pat = _engine->currentPatternMut();
    if (pat.polyrhythm && track >= 0 && track < DSInstrumentCount) {
        pat.tracks[track].length = len;
    } else {
        pat.length = len;
        for (auto &t : pat.tracks) t.length = len;
    }
}

- (void)extendCurrentPattern {
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().extendByCopying();
}

- (void)setTimeDivision:(DrumSoupTimeDivision)div {
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().timeDivision = div;
}

- (void)setTrackSwing:(float)swing currentTrackEnabled:(BOOL)enabled forTrack:(NSInteger)track {
    if (track < 0 || track >= DSInstrumentCount) return;
    std::lock_guard lock(_engine->stateMutex());
    auto &tr = _engine->currentPatternMut().tracks[track];
    tr.swing = clampf(swing, 50.0f, 75.0f);
    tr.swingCurrentTrack = enabled ? true : false;
}

- (void)setTrackRandom:(float)random currentTrackEnabled:(BOOL)enabled forTrack:(NSInteger)track {
    if (track < 0 || track >= DSInstrumentCount) return;
    std::lock_guard lock(_engine->stateMutex());
    auto &tr = _engine->currentPatternMut().tracks[track];
    tr.random = clampf(random, 0.0f, 100.0f);
    tr.randomCurrentTrack = enabled ? true : false;
}

- (void)copyTrackFromBank:(NSInteger)srcBank pattern:(NSInteger)srcPat track:(NSInteger)srcTrack
                   toBank:(NSInteger)dstBank pattern:(NSInteger)dstPat track:(NSInteger)dstTrack {
    if (srcBank < 0 || srcBank >= kNumBanks || dstBank < 0 || dstBank >= kNumBanks) return;
    if (srcPat < 0 || srcPat >= kPatternsPerBank || dstPat < 0 || dstPat >= kPatternsPerBank) return;
    if (srcTrack < 0 || srcTrack >= DSInstrumentCount || dstTrack < 0 || dstTrack >= DSInstrumentCount) return;

    std::lock_guard lock(_engine->stateMutex());
    TrackData copied = _engine->banks()[srcBank][srcPat].tracks[srcTrack];
    // Per manual p. 51: copying to a DIFFERENT instrument does not copy Color step data
    if (srcTrack != dstTrack) {
        for (auto &st : copied.steps) {
            st.color = false;
        }
    }
    _engine->editPattern(static_cast<int>(dstBank), static_cast<int>(dstPat)).tracks[dstTrack] = copied;
}

- (void)eraseTrack:(NSInteger)track {
    if (track < 0 || track >= DSInstrumentCount) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].clear(false);
}

- (void)copyPatternFromBank:(NSInteger)srcBank pattern:(NSInteger)srcPat
                     toBank:(NSInteger)dstBank pattern:(NSInteger)dstPat {
    if (srcBank < 0 || srcBank >= kNumBanks || dstBank < 0 || dstBank >= kNumBanks) return;
    if (srcPat < 0 || srcPat >= kPatternsPerBank || dstPat < 0 || dstPat >= kPatternsPerBank) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->editPattern(static_cast<int>(dstBank), static_cast<int>(dstPat)) = _engine->banks()[srcBank][srcPat];
}

- (void)erasePatternInBank:(NSInteger)bank pattern:(NSInteger)pattern {
    if (bank < 0 || bank >= kNumBanks || pattern < 0 || pattern >= kPatternsPerBank) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->editPattern(static_cast<int>(bank), static_cast<int>(pattern)).clear();
}

- (void)copyBank:(NSInteger)srcBank toBank:(NSInteger)dstBank {
    if (srcBank < 0 || srcBank >= kNumBanks || dstBank < 0 || dstBank >= kNumBanks) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->editBank(static_cast<int>(dstBank)) = _engine->banks()[srcBank];
}

- (void)eraseBank:(NSInteger)bank {
    if (bank < 0 || bank >= kNumBanks) return;
    std::lock_guard lock(_engine->stateMutex());
    for (auto &p : _engine->editBank(static_cast<int>(bank))) p.clear();
}

- (void)saveCurrentPattern { _engine->saveCurrentPattern(); }
- (void)saveCurrentBank { _engine->saveCurrentBank(); }
- (void)saveSongs { _engine->saveSongs(); }
- (void)revertCurrentPattern { _engine->revertCurrentPattern(); }
- (void)revertCurrentBank { _engine->revertCurrentBank(); }
- (void)revertSongs { _engine->revertSongs(); }

// ---------------------------------------------------------------------------
// Songs
// ---------------------------------------------------------------------------
- (NSArray<NSDictionary<NSString *, NSNumber *> *> *)entriesForSong:(NSInteger)songIndex {
    if (songIndex < 0 || songIndex >= kNumSongs) return @[];
    std::lock_guard lock(_engine->stateMutex());
    const auto &song = _engine->songs()[songIndex];
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:song.length];
    for (int i = 0; i < song.length && i < kMaxSongEntries; ++i) {
        [arr addObject:@{@"bank": @(song.entries[i].bank), @"pattern": @(song.entries[i].pattern)}];
    }
    return arr;
}

- (void)setEntries:(NSArray<NSDictionary<NSString *, NSNumber *> *> *)entries forSong:(NSInteger)songIndex {
    if (songIndex < 0 || songIndex >= kNumSongs) return;
    std::lock_guard lock(_engine->stateMutex());
    auto &song = _engine->editSongs()[songIndex];
    song.clear();
    int count = std::min<int>(static_cast<int>(entries.count), kMaxSongEntries);
    song.length = count;
    for (int i = 0; i < count; ++i) {
        NSDictionary *d = entries[i];
        song.entries[i].bank = static_cast<uint8_t>(std::clamp<int>([d[@"bank"] intValue], 0, kNumBanks - 1));
        song.entries[i].pattern = static_cast<uint8_t>(std::clamp<int>([d[@"pattern"] intValue], 0, kPatternsPerBank - 1));
    }
}

- (void)eraseSong:(NSInteger)songIndex {
    if (songIndex < 0 || songIndex >= kNumSongs) return;
    std::lock_guard lock(_engine->stateMutex());
    _engine->editSongs()[songIndex].clear();
}

// ---------------------------------------------------------------------------
// Device Settings
// ---------------------------------------------------------------------------
- (DrumSoupDeviceSettingsSnapshot *)deviceSettings {
    std::lock_guard lock(_engine->stateMutex());
    const auto &s = _engine->settings();
    DrumSoupDeviceSettingsSnapshot *snap = [[DrumSoupDeviceSettingsSnapshot alloc] init];
    snap.syncMode = s.syncMode;
    snap.globalBPM = s.globalBPM ? YES : NO;
    snap.waitToLoadPattern = s.waitToLoadPattern ? YES : NO;
    snap.nextBankImmediate = s.nextBankImmediate ? YES : NO;
    snap.pauseMode = s.pauseMode;
    snap.muteSoloMode = s.muteSoloMode;
    snap.accentVelocityThreshold = s.accentVelocityThreshold;
    snap.stepRepeatRandomizer = s.stepRepeatRandomizer ? YES : NO;
    snap.stepRepeatProbability = s.stepRepeatProbability;
    snap.metroDivision = s.metroDivision;
    snap.unquantizedRecord = s.unquantizedRecord ? YES : NO;
    snap.localControl = s.localControl ? YES : NO;
    snap.removeMultiOutFromMix = s.removeMultiOutFromMix ? YES : NO;
    snap.multiOutExtendedMode = s.multiOutExtendedMode ? YES : NO;
    snap.midiChannel = s.midiChannel;

    NSMutableArray *norm = [NSMutableArray arrayWithCapacity:DSInstrumentCount];
    NSMutableArray *col  = [NSMutableArray arrayWithCapacity:DSInstrumentCount];
    for (int i = 0; i < DSInstrumentCount; ++i) {
        [norm addObject:@(s.drumMapNormal[i])];
        [col addObject:@(s.drumMapColor[i])];
    }
    snap.drumMapNormal = norm;
    snap.drumMapColor = col;
    return snap;
}

- (void)applyDeviceSettings:(DrumSoupDeviceSettingsSnapshot *)settings {
    std::lock_guard lock(_engine->stateMutex());
    auto &s = _engine->editSettings();
    s.syncMode = settings.syncMode;
    s.globalBPM = settings.globalBPM ? true : false;
    s.waitToLoadPattern = settings.waitToLoadPattern ? true : false;
    s.nextBankImmediate = settings.nextBankImmediate ? true : false;
    s.pauseMode = settings.pauseMode;
    s.muteSoloMode = settings.muteSoloMode;
    s.accentVelocityThreshold = static_cast<uint8_t>(std::clamp<NSInteger>(settings.accentVelocityThreshold, 1, 127));
    s.stepRepeatRandomizer = settings.stepRepeatRandomizer ? true : false;
    s.stepRepeatProbability = clampf(settings.stepRepeatProbability, 0.0f, 100.0f);
    s.metroDivision = settings.metroDivision;
    s.unquantizedRecord = settings.unquantizedRecord ? true : false;
    s.localControl = settings.localControl ? true : false;
    s.removeMultiOutFromMix = settings.removeMultiOutFromMix ? true : false;
    s.multiOutExtendedMode = settings.multiOutExtendedMode ? true : false;
    s.midiChannel = static_cast<uint8_t>(std::clamp<NSInteger>(settings.midiChannel, 0, 16));

    if (settings.drumMapNormal.count == DSInstrumentCount) {
        for (int i = 0; i < DSInstrumentCount; ++i) {
            s.drumMapNormal[i] = static_cast<uint8_t>(std::clamp<int>(settings.drumMapNormal[i].intValue, 0, 127));
        }
    }
    if (settings.drumMapColor.count == DSInstrumentCount) {
        for (int i = 0; i < DSInstrumentCount; ++i) {
            int val = settings.drumMapColor[i].intValue;
            s.drumMapColor[i] = static_cast<uint8_t>(std::clamp<int>(val, 0, 127));
        }
    }
}

// ---------------------------------------------------------------------------
// Full State Dictionary Serialization (AUv3 fullState + JSON Preset Support)
// ---------------------------------------------------------------------------
- (NSDictionary<NSString *, id> *)exportFullStateDictionary {
    auto checkpoint = std::make_unique<ProjectCheckpoint>();
    _engine->captureCheckpoint(*checkpoint);
    const auto& state = checkpoint->live;

    // Parameters
    NSMutableDictionary<NSString *, NSNumber *> *paramDict = [NSMutableDictionary dictionary];
    for (uint64_t i = 0; i < DSParamMaxAddress; ++i) {
        paramDict[[NSString stringWithFormat:@"%llu", i]] = @(state.parameters[i]);
    }

    NSDictionary *arrangement = encodeArrangement(state.banks, state.songs);
    NSDictionary *saved = encodeArrangement(checkpoint->savedBanks, checkpoint->savedSongs);

    const auto &ds = state.settings;
    NSMutableArray *dmN = [NSMutableArray arrayWithCapacity:DSInstrumentCount];
    NSMutableArray *dmC = [NSMutableArray arrayWithCapacity:DSInstrumentCount];
    for (int i = 0; i < DSInstrumentCount; ++i) {
        [dmN addObject:@(ds.drumMapNormal[i])];
        [dmC addObject:@(ds.drumMapColor[i])];
    }

    NSDictionary *settingsDict = @{
        @"syncMode": @(static_cast<int>(ds.syncMode)),
        @"globalBPM": @(ds.globalBPM),
        @"waitToLoad": @(ds.waitToLoadPattern),
        @"nextBank": @(ds.nextBankImmediate),
        @"pauseMode": @(static_cast<int>(ds.pauseMode)),
        @"muteSoloMode": @(static_cast<int>(ds.muteSoloMode)),
        @"accentThresh": @(ds.accentVelocityThreshold),
        @"srRand": @(ds.stepRepeatRandomizer),
        @"srProb": @(ds.stepRepeatProbability),
        @"metroDiv": @(static_cast<int>(ds.metroDivision)),
        @"unquant": @(ds.unquantizedRecord),
        @"localCtrl": @(ds.localControl),
        @"removeMultiOut": @(ds.removeMultiOutFromMix),
        @"multiOutExt": @(ds.multiOutExtendedMode),
        @"midiCh": @(ds.midiChannel),
        @"dmNormal": dmN,
        @"dmColor": dmC
    };

    return @{
        @"formatVersion": @(2),
        @"params": paramDict,
        @"patterns": arrangement[@"patterns"],
        @"songs": arrangement[@"songs"],
        @"saved": saved,
        @"settings": settingsDict
    };
}

- (BOOL)importFullStateDictionary:(NSDictionary<NSString *, id> *)dict {
    auto checkpoint = std::make_unique<ProjectCheckpoint>();
    if (!ProjectStateReader{}.read(dict, *checkpoint)) return NO;
    _engine->restoreCheckpoint(*checkpoint);
    return YES;
}

- (DrumSoupUndoSnapshot *)captureUndoState {
    return [[DrumSoupUndoSnapshot alloc] initWithEngine:*_engine];
}

- (void)restoreUndoState:(DrumSoupUndoSnapshot *)snapshot {
    _engine->restoreCheckpoint(*snapshot->_checkpoint);
}

- (drumsoup::DrumSoupEngine *)engineForRender {
    return _engine.get();
}

- (void)loadFactoryPreset {
    auto state = std::make_unique<ProjectState>();
    for (size_t i = 0; i < state->parameters.size(); ++i) {
        state->parameters[i] = DrumSoupEngine::defaultParameterValue(static_cast<DrumSoupParamID>(i));
    }
    state->settings = _engine->readSettings();
    loadFactoryPatterns(state->banks, state->songs);
    _engine->restoreProject(*state, false);
}

@end
