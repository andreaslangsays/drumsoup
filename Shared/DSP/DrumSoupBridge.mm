#import "DrumSoupBridge.h"
#import "DrumSoupEngine.hpp"
#include <memory>
#include <vector>
#include <cmath>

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

static constexpr int32_t kScratchMaxFrames = 4096;

struct MultiBusRenderCache {
    double lastSampleTime = -1e18;
    int32_t lastFrameCount = 0;
    bool hasRenderedOnce = false;
    std::array<std::atomic<bool>, kNumOutputBuses> busEnabled;
    float scratchL[kNumOutputBuses][kScratchMaxFrames];
    float scratchR[kNumOutputBuses][kScratchMaxFrames];

    MultiBusRenderCache() {
        busEnabled[0].store(true, std::memory_order_relaxed);
        for (int i = 1; i < kNumOutputBuses; ++i) {
            busEnabled[i].store(false, std::memory_order_relaxed);
        }
        std::memset(scratchL, 0, sizeof(scratchL));
        std::memset(scratchR, 0, sizeof(scratchR));
    }

    void reset() {
        lastSampleTime = -1e18;
        lastFrameCount = 0;
        hasRenderedOnce = false;
    }
};

} // namespace

@interface DrumSoupEngineBridge () {
    std::shared_ptr<DrumSoupEngine> _engine;
    std::shared_ptr<MultiBusRenderCache> _cache;
}
@end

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
        (void)actionFlags;
        (void)pullInputBlock;

        if (outputBusNumber < 0 || outputBusNumber >= kNumOutputBuses) {
            return kAudioUnitErr_InvalidElement;
        }
        if (frameCount == 0 || outputData == nullptr) {
            return noErr;
        }
        if (frameCount > kScratchMaxFrames) {
            return kAudioUnitErr_TooManyFramesToProcess;
        }

        const double curSampleTime = (timestamp != nullptr && (timestamp->mFlags & kAudioTimeStampSampleTimeValid))
            ? timestamp->mSampleTime
            : (cache->lastSampleTime + static_cast<double>(frameCount));

        const bool needRender = (!cache->hasRenderedOnce) ||
                                (std::fabs(curSampleTime - cache->lastSampleTime) > 0.5) ||
                                (static_cast<int32_t>(frameCount) != cache->lastFrameCount);

        if (needRender) {
            cache->hasRenderedOnce = true;
            cache->lastSampleTime = curSampleTime;
            cache->lastFrameCount = static_cast<int32_t>(frameCount);

            // Process sample-accurate AURenderEvents (MIDI + Parameter Automation + Parameter Ramps)
            const AURenderEvent *event = realtimeEventListHead;
            while (event != nullptr) {
                int32_t sampleOffset = 0;
                if (timestamp != nullptr && (timestamp->mFlags & kAudioTimeStampSampleTimeValid)) {
                    sampleOffset = static_cast<int32_t>(event->head.eventSampleTime - static_cast<AUEventSampleTime>(timestamp->mSampleTime));
                    if (sampleOffset < 0) sampleOffset = 0;
                    if (sampleOffset >= static_cast<int32_t>(frameCount)) sampleOffset = static_cast<int32_t>(frameCount) - 1;
                }

                switch (event->head.eventType) {
                    case AURenderEventParameter:
                    case AURenderEventParameterRamp: {
                        const AUParameterEvent &pe = event->parameter;
                        if (pe.parameterAddress < DSParamMaxAddress) {
                            engine->setParameter(static_cast<DrumSoupParamID>(pe.parameterAddress), pe.value);
                        }
                        break;
                    }
                    case AURenderEventMIDI: {
                        const AUMIDIEvent &me = event->MIDI;
                        if (me.length >= 3) {
                            uint8_t status = me.data[0] & 0xF0;
                            uint8_t ch = me.data[0] & 0x0F;
                            if (status == 0x90 && me.data[2] > 0) {
                                engine->handleMIDINoteOn(ch, me.data[1], me.data[2], sampleOffset);
                            } else if (status == 0xB0) {
                                if (me.data[1] == 120 || me.data[1] == 123) {
                                    engine->allNotesOff();
                                } else {
                                    engine->handleMIDICC(ch, me.data[1], me.data[2]);
                                }
                            }
                        }
                        break;
                    }
                    default:
                        break;
                }
                event = event->head.next;
            }

            MultiOutBuffers outs;
            for (int b = 0; b < kNumOutputBuses; ++b) {
                bool en = (b == 0) ? true : cache->busEnabled[b].load(std::memory_order_relaxed);
                outs.busEnabled[b] = en;
                outs.left[b] = cache->scratchL[b];
                outs.right[b] = cache->scratchR[b];
            }

            HostTransportInfo host;
            if (transportBlock != nullptr) {
                AUHostTransportStateFlags flags = 0;
                double samplePos = 0.0;
                if (transportBlock(&flags, &samplePos, nullptr, nullptr)) {
                    host.valid = true;
                    host.isPlaying = (flags & AUHostTransportStateMoving) != 0;
                }
            }
            if (musicalContextBlock != nullptr) {
                double tempo = 120.0;
                double beatPos = 0.0;
                if (musicalContextBlock(&tempo, nullptr, nullptr, &beatPos, nullptr, nullptr)) {
                    if (tempo >= 30.0 && tempo <= 300.0) {
                        host.tempoBPM = tempo;
                    }
                    host.currentBeat = beatPos;
                }
            }

            engine->process(static_cast<int32_t>(frameCount), outs, host);
        }

        // Copy cached bus audio into requested outputData
        const UInt32 numBufs = outputData->mNumberBuffers;
        const size_t byteCount = sizeof(float) * static_cast<size_t>(frameCount);
        if (numBufs >= 2) {
            if (outputData->mBuffers[0].mData == nullptr) {
                outputData->mBuffers[0].mData = cache->scratchL[outputBusNumber];
            } else {
                std::memcpy(outputData->mBuffers[0].mData, cache->scratchL[outputBusNumber], byteCount);
            }
            outputData->mBuffers[0].mDataByteSize = static_cast<UInt32>(byteCount);

            if (outputData->mBuffers[1].mData == nullptr) {
                outputData->mBuffers[1].mData = cache->scratchR[outputBusNumber];
            } else {
                std::memcpy(outputData->mBuffers[1].mData, cache->scratchR[outputBusNumber], byteCount);
            }
            outputData->mBuffers[1].mDataByteSize = static_cast<UInt32>(byteCount);
        } else if (numBufs == 1) {
            if (outputData->mBuffers[0].mNumberChannels == 2 && outputData->mBuffers[0].mData != nullptr) {
                float *interleaved = static_cast<float *>(outputData->mBuffers[0].mData);
                for (AUAudioFrameCount i = 0; i < frameCount; ++i) {
                    interleaved[i * 2]     = cache->scratchL[outputBusNumber][i];
                    interleaved[i * 2 + 1] = cache->scratchR[outputBusNumber][i];
                }
                outputData->mBuffers[0].mDataByteSize = static_cast<UInt32>(byteCount * 2);
            } else {
                if (outputData->mBuffers[0].mData == nullptr) {
                    outputData->mBuffers[0].mData = cache->scratchL[outputBusNumber];
                } else {
                    std::memcpy(outputData->mBuffers[0].mData, cache->scratchL[outputBusNumber], byteCount);
                }
                outputData->mBuffers[0].mDataByteSize = static_cast<UInt32>(byteCount);
            }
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
- (void)decayMeters { _engine->decayMeters(); }

// ---------------------------------------------------------------------------
// Pattern & Step Editing
// ---------------------------------------------------------------------------
- (DrumSoupPatternSnapshot *)snapshotCurrentPattern {
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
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
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    return _engine->banks()[bank][pattern].hasAnyEvents() ? YES : NO;
}

- (BOOL)bankHasEvents:(NSInteger)bank {
    if (bank < 0 || bank >= kNumBanks) return NO;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    for (int p = 0; p < kPatternsPerBank; ++p) {
        if (_engine->banks()[bank][p].hasAnyEvents()) return YES;
    }
    return NO;
}

- (void)setStepActive:(BOOL)active accent:(BOOL)accent forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    auto &st = _engine->currentPatternMut().tracks[track].steps[step];
    st.active = active ? true : false;
    st.accent = (active && accent) ? true : false;
    st.velocity = st.accent ? _engine->settings().accentVelocityThreshold : 96;
}

- (void)setStepColor:(BOOL)color forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].color = color ? true : false;
}

- (void)setStepVelocity:(NSInteger)velocity forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    uint8_t v = static_cast<uint8_t>(std::clamp<NSInteger>(velocity, 1, 127));
    auto &st = _engine->currentPatternMut().tracks[track].steps[step];
    st.velocity = v;
    st.accent = (v >= _engine->settings().accentVelocityThreshold);
}

- (void)setStepShiftTiming:(NSInteger)shift forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].shiftTiming =
        static_cast<int8_t>(std::clamp<NSInteger>(shift, -50, 50));
}

- (void)setTrackShiftTimingAll:(NSInteger)shift forTrack:(NSInteger)track {
    if (track < 0 || track >= DSInstrumentCount) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    int8_t sh = static_cast<int8_t>(std::clamp<NSInteger>(shift, -50, 50));
    for (auto &st : _engine->currentPatternMut().tracks[track].steps) {
        if (st.active) st.shiftTiming = sh;
    }
}

- (void)setStepRepeat:(NSInteger)repeat forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].stepRepeat =
        static_cast<uint8_t>(std::clamp<NSInteger>(repeat, 1, 4));
}

- (void)setStepPLockParam:(DrumSoupParamID)paramID value:(float)value forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].setPLock(paramID, value);
}

- (void)removeStepPLockParam:(DrumSoupParamID)paramID forTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].removePLock(paramID);
}

- (void)clearStepPLocksForTrack:(NSInteger)track step:(NSInteger)step {
    if (track < 0 || track >= DSInstrumentCount || step < 0 || step >= kMaxSteps) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].steps[step].clearPLocks();
}

// ---------------------------------------------------------------------------
// Pattern / Track / Bank / Song Operations
// ---------------------------------------------------------------------------
- (void)setPatternLength:(NSInteger)length forTrack:(NSInteger)track {
    int32_t len = static_cast<int32_t>(std::clamp<NSInteger>(length, 1, kMaxSteps));
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    auto &pat = _engine->currentPatternMut();
    if (pat.polyrhythm && track >= 0 && track < DSInstrumentCount) {
        pat.tracks[track].length = len;
    } else {
        pat.length = len;
        for (auto &t : pat.tracks) t.length = len;
    }
}

- (void)extendCurrentPattern {
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().extendByCopying();
}

- (void)setTimeDivision:(DrumSoupTimeDivision)div {
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().timeDivision = div;
}

- (void)setTrackSwing:(float)swing currentTrackEnabled:(BOOL)enabled forTrack:(NSInteger)track {
    if (track < 0 || track >= DSInstrumentCount) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    auto &tr = _engine->currentPatternMut().tracks[track];
    tr.swing = clampf(swing, 50.0f, 75.0f);
    tr.swingCurrentTrack = enabled ? true : false;
}

- (void)setTrackRandom:(float)random currentTrackEnabled:(BOOL)enabled forTrack:(NSInteger)track {
    if (track < 0 || track >= DSInstrumentCount) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    auto &tr = _engine->currentPatternMut().tracks[track];
    tr.random = clampf(random, 0.0f, 100.0f);
    tr.randomCurrentTrack = enabled ? true : false;
}

- (void)copyTrackFromBank:(NSInteger)srcBank pattern:(NSInteger)srcPat track:(NSInteger)srcTrack
                   toBank:(NSInteger)dstBank pattern:(NSInteger)dstPat track:(NSInteger)dstTrack {
    if (srcBank < 0 || srcBank >= kNumBanks || dstBank < 0 || dstBank >= kNumBanks) return;
    if (srcPat < 0 || srcPat >= kPatternsPerBank || dstPat < 0 || dstPat >= kPatternsPerBank) return;
    if (srcTrack < 0 || srcTrack >= DSInstrumentCount || dstTrack < 0 || dstTrack >= DSInstrumentCount) return;

    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    TrackData copied = _engine->banks()[srcBank][srcPat].tracks[srcTrack];
    // Per manual p. 51: copying to a DIFFERENT instrument does not copy Color step data
    if (srcTrack != dstTrack) {
        for (auto &st : copied.steps) {
            st.color = false;
        }
    }
    _engine->banks()[dstBank][dstPat].tracks[dstTrack] = copied;
}

- (void)eraseTrack:(NSInteger)track {
    if (track < 0 || track >= DSInstrumentCount) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->currentPatternMut().tracks[track].clear(false);
}

- (void)copyPatternFromBank:(NSInteger)srcBank pattern:(NSInteger)srcPat
                     toBank:(NSInteger)dstBank pattern:(NSInteger)dstPat {
    if (srcBank < 0 || srcBank >= kNumBanks || dstBank < 0 || dstBank >= kNumBanks) return;
    if (srcPat < 0 || srcPat >= kPatternsPerBank || dstPat < 0 || dstPat >= kPatternsPerBank) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->banks()[dstBank][dstPat] = _engine->banks()[srcBank][srcPat];
}

- (void)erasePatternInBank:(NSInteger)bank pattern:(NSInteger)pattern {
    if (bank < 0 || bank >= kNumBanks || pattern < 0 || pattern >= kPatternsPerBank) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->banks()[bank][pattern].clear();
}

- (void)copyBank:(NSInteger)srcBank toBank:(NSInteger)dstBank {
    if (srcBank < 0 || srcBank >= kNumBanks || dstBank < 0 || dstBank >= kNumBanks) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->banks()[dstBank] = _engine->banks()[srcBank];
}

- (void)eraseBank:(NSInteger)bank {
    if (bank < 0 || bank >= kNumBanks) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    for (auto &p : _engine->banks()[bank]) p.clear();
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
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    const auto &song = _engine->songs()[songIndex];
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:song.length];
    for (int i = 0; i < song.length && i < kMaxSongEntries; ++i) {
        [arr addObject:@{@"bank": @(song.entries[i].bank), @"pattern": @(song.entries[i].pattern)}];
    }
    return arr;
}

- (void)setEntries:(NSArray<NSDictionary<NSString *, NSNumber *> *> *)entries forSong:(NSInteger)songIndex {
    if (songIndex < 0 || songIndex >= kNumSongs) return;
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    auto &song = _engine->songs()[songIndex];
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
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->songs()[songIndex].clear();
}

// ---------------------------------------------------------------------------
// Device Settings
// ---------------------------------------------------------------------------
- (DrumSoupDeviceSettingsSnapshot *)deviceSettings {
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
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
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    auto &s = _engine->settings();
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
    std::lock_guard<std::mutex> lock(_engine->stateMutex());

    // Parameters
    NSMutableDictionary<NSString *, NSNumber *> *paramDict = [NSMutableDictionary dictionary];
    for (uint64_t i = 0; i < DSParamMaxAddress; ++i) {
        paramDict[[NSString stringWithFormat:@"%llu", i]] = @(_engine->getParameter(static_cast<DrumSoupParamID>(i)));
    }

    // Non-empty patterns (compact representation!)
    NSMutableArray *patternsArr = [NSMutableArray array];
    for (int b = 0; b < kNumBanks; ++b) {
        for (int p = 0; p < kPatternsPerBank; ++p) {
            const auto &pat = _engine->banks()[b][p];
            if (!pat.hasAnyEvents() && pat.length == 16 && !pat.polyrhythm && pat.swing == 50.0f && pat.random == 0.0f) {
                continue;
            }
            NSMutableArray *tracksArr = [NSMutableArray arrayWithCapacity:DSInstrumentCount];
            for (int t = 0; t < DSInstrumentCount; ++t) {
                const auto &tr = pat.tracks[t];
                NSMutableArray *stepsArr = [NSMutableArray array];
                for (int s = 0; s < kMaxSteps; ++s) {
                    const auto &st = tr.steps[s];
                    if (!st.active && !st.color && st.plockCount == 0 && st.shiftTiming == 0 && st.stepRepeat == 1) {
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
        const auto &song = _engine->songs()[i];
        if (song.length == 0) continue;
        NSMutableArray *entries = [NSMutableArray arrayWithCapacity:song.length];
        for (int e = 0; e < song.length; ++e) {
            [entries addObject:@{@"b": @(song.entries[e].bank), @"p": @(song.entries[e].pattern)}];
        }
        [songsArr addObject:@{@"idx": @(i), @"entries": entries}];
    }

    const auto &ds = _engine->settings();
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
        @"formatVersion": @(1),
        @"params": paramDict,
        @"patterns": patternsArr,
        @"songs": songsArr,
        @"settings": settingsDict
    };
}

- (void)importFullStateDictionary:(NSDictionary<NSString *, id> *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return;

    {
        std::lock_guard<std::mutex> lock(_engine->stateMutex());
        for (auto &b : _engine->banks()) for (auto &p : b) p.clear();
        for (auto &s : _engine->songs()) s.clear();

        NSArray *patternsArr = dict[@"patterns"];
        if ([patternsArr isKindOfClass:[NSArray class]]) {
            for (NSDictionary *pd in patternsArr) {
                if (![pd isKindOfClass:[NSDictionary class]]) continue;
                int b = [pd[@"b"] intValue];
                int p = [pd[@"p"] intValue];
                if (b < 0 || b >= kNumBanks || p < 0 || p >= kPatternsPerBank) continue;
                auto &pat = _engine->banks()[b][p];
                pat.length = std::clamp<int>([pd[@"len"] intValue], 1, kMaxSteps);
                pat.timeDivision = static_cast<DrumSoupTimeDivision>([pd[@"div"] intValue]);
                pat.polyrhythm = [pd[@"poly"] boolValue];
                pat.tempoBPM = clampf([pd[@"bpm"] floatValue], 30.0f, 300.0f);
                pat.swing = clampf([pd[@"sw"] floatValue], 50.0f, 75.0f);
                pat.random = clampf([pd[@"rn"] floatValue], 0.0f, 100.0f);

                NSArray *tracksArr = pd[@"tracks"];
                if ([tracksArr isKindOfClass:[NSArray class]]) {
                    for (int t = 0; t < DSInstrumentCount && t < static_cast<int>(tracksArr.count); ++t) {
                        NSDictionary *td = tracksArr[t];
                        auto &tr = pat.tracks[t];
                        tr.length = std::clamp<int>([td[@"len"] intValue], 1, kMaxSteps);
                        tr.swing = clampf([td[@"sw"] floatValue], 50.0f, 75.0f);
                        tr.swingCurrentTrack = [td[@"swc"] boolValue];
                        tr.random = clampf([td[@"rn"] floatValue], 0.0f, 100.0f);
                        tr.randomCurrentTrack = [td[@"rnc"] boolValue];

                        NSArray *stepsArr = td[@"steps"];
                        if ([stepsArr isKindOfClass:[NSArray class]]) {
                            for (NSDictionary *sd in stepsArr) {
                                int sIdx = [sd[@"s"] intValue];
                                if (sIdx < 0 || sIdx >= kMaxSteps) continue;
                                auto &st = tr.steps[sIdx];
                                st.active = [sd[@"a"] boolValue];
                                st.accent = [sd[@"ac"] boolValue];
                                st.color = [sd[@"c"] boolValue];
                                st.velocity = static_cast<uint8_t>(std::clamp<int>([sd[@"v"] intValue], 1, 127));
                                st.shiftTiming = static_cast<int8_t>(std::clamp<int>([sd[@"sh"] intValue], -50, 50));
                                st.stepRepeat = static_cast<uint8_t>(std::clamp<int>([sd[@"r"] intValue], 1, 4));
                                st.clearPLocks();
                                NSDictionary *pl = sd[@"pl"];
                                if ([pl isKindOfClass:[NSDictionary class]]) {
                                    for (NSString *key in pl) {
                                        DrumSoupParamID pid = static_cast<DrumSoupParamID>([key longLongValue]);
                                        st.setPLock(pid, [pl[key] floatValue]);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        NSArray *songsArr = dict[@"songs"];
        if ([songsArr isKindOfClass:[NSArray class]]) {
            for (NSDictionary *sd in songsArr) {
                int idx = [sd[@"idx"] intValue];
                if (idx < 0 || idx >= kNumSongs) continue;
                auto &song = _engine->songs()[idx];
                song.clear();
                NSArray *entries = sd[@"entries"];
                if ([entries isKindOfClass:[NSArray class]]) {
                    int cnt = std::min<int>(static_cast<int>(entries.count), kMaxSongEntries);
                    song.length = cnt;
                    for (int i = 0; i < cnt; ++i) {
                        song.entries[i].bank = static_cast<uint8_t>(std::clamp<int>([entries[i][@"b"] intValue], 0, kNumBanks - 1));
                        song.entries[i].pattern = static_cast<uint8_t>(std::clamp<int>([entries[i][@"p"] intValue], 0, kPatternsPerBank - 1));
                    }
                }
            }
        }

        NSDictionary *sd = dict[@"settings"];
        if ([sd isKindOfClass:[NSDictionary class]]) {
            auto &ds = _engine->settings();
            if (sd[@"syncMode"]) ds.syncMode = static_cast<DrumSoupSyncMode>([sd[@"syncMode"] intValue]);
            if (sd[@"globalBPM"]) ds.globalBPM = [sd[@"globalBPM"] boolValue];
            if (sd[@"waitToLoad"]) ds.waitToLoadPattern = [sd[@"waitToLoad"] boolValue];
            if (sd[@"nextBank"]) ds.nextBankImmediate = [sd[@"nextBank"] boolValue];
            if (sd[@"pauseMode"]) ds.pauseMode = static_cast<DrumSoupPauseMode>([sd[@"pauseMode"] intValue]);
            if (sd[@"muteSoloMode"]) ds.muteSoloMode = static_cast<DrumSoupMuteSoloMode>([sd[@"muteSoloMode"] intValue]);
            if (sd[@"accentThresh"]) ds.accentVelocityThreshold = static_cast<uint8_t>(std::clamp<int>([sd[@"accentThresh"] intValue], 1, 127));
            if (sd[@"srRand"]) ds.stepRepeatRandomizer = [sd[@"srRand"] boolValue];
            if (sd[@"srProb"]) ds.stepRepeatProbability = clampf([sd[@"srProb"] floatValue], 0.0f, 100.0f);
            if (sd[@"metroDiv"]) ds.metroDivision = static_cast<DrumSoupMetroDivision>([sd[@"metroDiv"] intValue]);
            if (sd[@"unquant"]) ds.unquantizedRecord = [sd[@"unquant"] boolValue];
            if (sd[@"localCtrl"]) ds.localControl = [sd[@"localCtrl"] boolValue];
            if (sd[@"removeMultiOut"]) ds.removeMultiOutFromMix = [sd[@"removeMultiOut"] boolValue];
            if (sd[@"multiOutExt"]) ds.multiOutExtendedMode = [sd[@"multiOutExt"] boolValue];
            if (sd[@"midiCh"]) ds.midiChannel = static_cast<uint8_t>(std::clamp<int>([sd[@"midiCh"] intValue], 0, 16));
            NSArray *dmN = sd[@"dmNormal"];
            if ([dmN isKindOfClass:[NSArray class]] && dmN.count == DSInstrumentCount) {
                for (int i = 0; i < DSInstrumentCount; ++i) ds.drumMapNormal[i] = static_cast<uint8_t>([dmN[i] intValue]);
            }
            NSArray *dmC = sd[@"dmColor"];
            if ([dmC isKindOfClass:[NSArray class]] && dmC.count == DSInstrumentCount) {
                for (int i = 0; i < DSInstrumentCount; ++i) ds.drumMapColor[i] = static_cast<uint8_t>([dmC[i] intValue]);
            }
        }
    }

    NSDictionary *paramDict = dict[@"params"];
    if ([paramDict isKindOfClass:[NSDictionary class]]) {
        for (NSString *key in paramDict) {
            DrumSoupParamID pid = static_cast<DrumSoupParamID>([key longLongValue]);
            if (pid < DSParamMaxAddress) {
                _engine->setParameter(pid, [paramDict[key] floatValue]);
            }
        }
    }

    _engine->saveCurrentBank();
    _engine->saveSongs();
}

- (void)loadFactoryPreset {
    std::lock_guard<std::mutex> lock(_engine->stateMutex());
    _engine->initDefaultParameters();
    loadFactoryPatterns(_engine->banks(), _engine->songs());
}

@end
