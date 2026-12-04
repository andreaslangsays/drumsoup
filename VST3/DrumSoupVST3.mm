#import <AppKit/AppKit.h>
#import "DrumSoupBridge.h"
#import <libkern/OSByteOrder.h>

#include "DrumSoupEngine.hpp"
#include "public.sdk/source/vst/vstsinglecomponenteffect.h"
#include "public.sdk/source/common/pluginview.h"
#include "public.sdk/source/main/pluginfactory.h"
#include "pluginterfaces/base/ibstream.h"
#include "pluginterfaces/vst/ivstevents.h"
#include "pluginterfaces/vst/ivstmidicontrollers.h"
#include "pluginterfaces/vst/ivstparameterchanges.h"
#include "pluginterfaces/vst/ivstprocesscontext.h"
#include "projectversion.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstring>
#include <limits>
#include <optional>
#include <span>
#include <tuple>

using namespace Steinberg;
using namespace Steinberg::Vst;
using namespace drumsoup;

extern "C" {
using AddParameter = void (*)(void*, uint64_t, const char*, const char*, const char*, float, float, float, int32_t);
using AddChoice = void (*)(void*, uint64_t, const char*);
void DrumSoupVSTRegisterParameters(void*, AddParameter, AddChoice);

using EditorGesture = void (*)(void*, uint64_t);
using EditorChange = void (*)(void*, uint64_t, float);
using EditorRevision = uint64_t (*)(void*);
using EditorDirty = void (*)(void*);
void* DrumSoupVSTCreateEditor(void*, void*, EditorGesture, EditorChange, EditorGesture, EditorRevision, EditorDirty);
void* DrumSoupVSTEditorView(void*);
void DrumSoupVSTDestroyEditor(void*);
void DrumSoupVSTMinimumEditorSize(int32_t*, int32_t*);
}

namespace {

const FUID kInstrumentCID(0xA255DE24, 0xD5CB4AD5, 0xA2883A6B, 0x84E2FD30);
constexpr int32 kMaxStateBytes = 32 * 1024 * 1024;
constexpr size_t kMaxBlockEvents = 16384;
constexpr ParamID kMIDICC9First = 128;
constexpr ParamID kMIDICC9Last = kMIDICC9First + 15;
constexpr ParamID kMIDIPanicFirst = 144;
constexpr ParamID kMIDIPanicLast = kMIDIPanicFirst + 15;

void copyUTF16(String128 destination, const char* text) {
    NSString* string = [NSString stringWithUTF8String:text];
    const NSUInteger length = std::min<NSUInteger>(string.length, 127);
    static_assert(sizeof(TChar) == sizeof(unichar));
    [string getCharacters:reinterpret_cast<unichar*>(destination) range:NSMakeRange(0, length)];
    destination[length] = 0;
}

bool readFully(IBStream& stream, void* data, int32 length) {
    auto* bytes = static_cast<uint8_t*>(data);
    while (length > 0) {
        int32 consumed = 0;
        if (stream.read(bytes, length, &consumed) != kResultOk || consumed <= 0 || consumed > length) return false;
        bytes += consumed;
        length -= consumed;
    }
    return true;
}

bool writeFully(IBStream& stream, const void* data, int32 length) {
    const auto* bytes = static_cast<const uint8_t*>(data);
    while (length > 0) {
        int32 produced = 0;
        if (stream.write(const_cast<uint8_t*>(bytes), length, &produced) != kResultOk || produced <= 0 || produced > length) return false;
        bytes += produced;
        length -= produced;
    }
    return true;
}

class DrumSoupVST3 final : public SingleComponentEffect, public IMidiMapping {
public:
    DrumSoupVST3() {
        processContextRequirements.needTransportState().needProjectTimeMusic().needTempo().needCycleMusic();
    }

    static FUnknown* create(void*) {
        return static_cast<IAudioProcessor*>(new DrumSoupVST3);
    }

    tresult PLUGIN_API initialize(FUnknown* context) override {
        const auto status = SingleComponentEffect::initialize(context);
        if (status != kResultOk) return status;
        @autoreleasepool {
            bridge_ = [[DrumSoupEngineBridge alloc] init];
            engine_ = [bridge_ engineForRender];
            DrumSoupVSTRegisterParameters(this, addParameter, addChoice);
            for (ParamID channel = 0; channel < 16; ++channel) {
                constexpr auto hidden = ParameterInfo::kIsHidden | ParameterInfo::kIsReadOnly;
                parameters.addParameter(STR16("Touch Strip MIDI CC9"), nullptr, 0, 0, hidden, kMIDICC9First + channel);
                parameters.addParameter(STR16("MIDI All Notes Off"), nullptr, 0, 0, hidden, kMIDIPanicFirst + channel);
            }
        }

        const TChar* names[] = {
            STR16("Main Mix"), STR16("Kick Out"), STR16("Snare 1 Out"), STR16("Snare 2 Out"),
            STR16("Tom Hi Out"), STR16("Tom Low Out"), STR16("Cymbal Out"), STR16("Cowbell Out"),
            STR16("Hi-Hats Out"), STR16("FM Drum Out")
        };
        static_assert(std::size(names) == kNumOutputBuses);
        for (size_t bus = 0; bus < std::size(names); ++bus) {
            addAudioOutput(names[bus], SpeakerArr::kStereo, bus == 0 ? kMain : kAux,
                           bus == 0 ? BusInfo::kDefaultActive : 0);
        }
        addEventInput(STR16("Drum MIDI"), 16);
        return kResultOk;
    }

    tresult PLUGIN_API terminate() override {
        engine_ = nullptr;
        bridge_ = nil;
        return SingleComponentEffect::terminate();
    }

    tresult PLUGIN_API setupProcessing(ProcessSetup& setup) override {
        if (setup.symbolicSampleSize != kSample32 || setup.maxSamplesPerBlock < 1 ||
            !std::isfinite(setup.sampleRate) || setup.sampleRate < 8000 || setup.sampleRate > 768000) {
            return kInvalidArgument;
        }
        return SingleComponentEffect::setupProcessing(setup);
    }

    tresult PLUGIN_API setBusArrangements(SpeakerArrangement*, int32 numIns,
                                       SpeakerArrangement* outputs, int32 numOuts) override {
        if (numIns != 0 || numOuts < 1 || numOuts > kNumOutputBuses || !outputs) return kResultFalse;
        for (int32 output = 0; output < numOuts; ++output) {
            if (outputs[output] != SpeakerArr::kStereo) return kResultFalse;
        }
        return kResultOk;
    }

    tresult PLUGIN_API setActive(TBool active) override {
        if (active && engine_) {
            engine_->reset(processSetup.sampleRate);
            expectedProjectSample_.reset();
        }
        return SingleComponentEffect::setActive(active);
    }

    tresult PLUGIN_API setProcessing(TBool) override {
        expectedProjectSample_.reset();
        return kResultOk;
    }

    uint32 PLUGIN_API getTailSamples() override {
        // Long, accented cymbal tails remain below the voice's cutoff after 24 seconds.
        return static_cast<uint32>(24.0 * processSetup.sampleRate);
    }

    tresult PLUGIN_API process(ProcessData& data) override {
        if (!engine_ || data.symbolicSampleSize != kSample32 ||
            data.numSamples < 0 || data.numSamples > processSetup.maxSamplesPerBlock ||
            data.numOutputs < 0 || data.numOutputs > kNumOutputBuses ||
            (data.numOutputs > 0 && !data.outputs)) {
            return kInvalidArgument;
        }

        MultiOutBuffers outputs{};
        for (int bus = 0; bus < kNumOutputBuses; ++bus) outputs.busEnabled[bus] = false;
        for (int32 bus = 0; bus < data.numOutputs; ++bus) {
            auto& hostBus = data.outputs[bus];
            if (hostBus.numChannels < 0 || hostBus.numChannels > 2) return kInvalidArgument;
            hostBus.silenceFlags = (uint64{1} << hostBus.numChannels) - 1;
            if (data.numSamples == 0 || hostBus.numChannels == 0 || !hostBus.channelBuffers32) continue;
            const auto left = hostBus.channelBuffers32[0];
            const auto right = hostBus.numChannels == 2 ? hostBus.channelBuffers32[1] : nullptr;
            if (audioOutputs[bus]->isActive()) {
                outputs.busEnabled[bus] = true;
                outputs.left[bus] = left;
                outputs.right[bus] = right;
            } else {
                if (left) std::fill_n(left, data.numSamples, 0.0f);
                if (right) std::fill_n(right, data.numSamples, 0.0f);
            }
        }

        eventCount_ = 0;
        collectParameters(data);
        if (data.numSamples > 0) collectNotes(data);
        std::sort(queued_.begin(), queued_.begin() + eventCount_, [](const auto& a, const auto& b) {
            const auto rank = [](const RenderEvent& event) {
                return event.type == RenderEventType::noteOn ? 1 : 0;
            };
            return std::tuple(a.event.sampleOffset, rank(a.event), a.order) <
                std::tuple(b.event.sampleOffset, rank(b.event), b.order);
        });
        for (size_t index = 0; index < eventCount_; ++index) renderEvents_[index] = queued_[index].event;

        HostTransportInfo transport{};
        transport.beatValid = false;
        transport.tempoValid = false;
        if (const auto* context = data.processContext) {
            transport.valid = true;
            transport.isPlaying = (context->state & ProcessContext::kPlaying) != 0;
            transport.beatValid = (context->state & ProcessContext::kProjectTimeMusicValid) && std::isfinite(context->projectTimeMusic);
            transport.tempoValid = (context->state & ProcessContext::kTempoValid) && std::isfinite(context->tempo);
            if (transport.beatValid) transport.currentBeat = context->projectTimeMusic;
            if (transport.tempoValid) transport.tempoBPM = context->tempo;
            const auto sample = context->projectTimeSamples;
            if (data.numSamples > 0 && transport.isPlaying) {
                transport.discontinuity = expectedProjectSample_ && sample != *expectedProjectSample_;
                if (sample <= std::numeric_limits<TSamples>::max() - data.numSamples) {
                    expectedProjectSample_ = sample + data.numSamples;
                } else {
                    expectedProjectSample_.reset();
                }
            } else if (!transport.isPlaying) {
                expectedProjectSample_.reset();
            }
        } else {
            expectedProjectSample_.reset();
        }

        engine_->process(data.numSamples, outputs, transport,
                         std::span<const RenderEvent>(renderEvents_.data(), eventCount_));

        const auto hasSignal = [frames = data.numSamples](const Sample32* samples) {
            return samples && std::any_of(samples, samples + frames, [](Sample32 sample) { return sample != 0.0f; });
        };
        for (int32 bus = 0; bus < data.numOutputs; ++bus) {
            if (!outputs.busEnabled[bus]) continue;
            if (hasSignal(outputs.left[bus])) data.outputs[bus].silenceFlags &= ~uint64{1};
            if (hasSignal(outputs.right[bus])) data.outputs[bus].silenceFlags &= ~uint64{2};
        }
        return kResultOk;
    }

    tresult PLUGIN_API setState(IBStream* stream) override {
        if (!engine_ || !stream) return kInvalidArgument;
        @autoreleasepool {
            struct Header { uint32_t magic; uint32_t size; };
            Header header{};
            if (!readFully(*stream, &header, sizeof(header)) ||
                OSSwapLittleToHostInt32(header.magic) != stateMagic) return kResultFalse;
            const auto size = OSSwapLittleToHostInt32(header.size);
            if (size == 0 || size > kMaxStateBytes) return kResultFalse;
            NSMutableData* data = [NSMutableData dataWithLength:size];
            if (!readFully(*stream, data.mutableBytes, static_cast<int32>(size))) return kResultFalse;

            id decoded = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable
                                                                    format:nullptr error:nil];
            if (![decoded isKindOfClass:NSDictionary.class] || ![bridge_ importFullStateDictionary:decoded]) {
                return kResultFalse;
            }
            restoreRevision_.store([bridge_ projectRevision], std::memory_order_release);
            for (ParamID id = 0; id < DSParamMaxAddress; ++id) {
                if (range_[id].valid) {
                    const float value = engine_->getParameter(static_cast<DrumSoupParamID>(id));
                    SingleComponentEffect::setParamNormalized(id, range_[id].toNormalized(value));
                }
            }
        }
        return kResultOk;
    }

    tresult PLUGIN_API getState(IBStream* stream) override {
        if (!engine_ || !stream) return kInvalidArgument;
        @autoreleasepool {
            NSDictionary* state = [bridge_ exportFullStateDictionary];
            NSData* data = [NSPropertyListSerialization dataWithPropertyList:state format:NSPropertyListBinaryFormat_v1_0
                                                                       options:0 error:nil];
            if (!data || data.length == 0 || data.length > kMaxStateBytes) return kResultFalse;
            const uint32_t header[] = {OSSwapHostToLittleInt32(stateMagic), OSSwapHostToLittleInt32(static_cast<uint32_t>(data.length))};
            if (!writeFully(*stream, header, sizeof(header)) ||
                !writeFully(*stream, data.bytes, static_cast<int32>(data.length))) return kResultFalse;
        }
        return kResultOk;
    }

    // Combined processor/controller gets state through IComponent::setState.
    tresult PLUGIN_API setComponentState(IBStream*) override { return kResultOk; }

    tresult PLUGIN_API getMidiControllerAssignment(int32 busIndex, int16 channel,
                                                  CtrlNumber controller, ParamID& tag) override {
        if (busIndex != 0 || channel < 0 || channel >= 16) return kResultFalse;
        if (controller == 9) {
            tag = kMIDICC9First + static_cast<ParamID>(channel);
        } else if (controller == 120 || controller == 123) {
            tag = kMIDIPanicFirst + static_cast<ParamID>(channel);
        } else {
            return kResultFalse;
        }
        return kResultOk;
    }

    IPlugView* PLUGIN_API createView(const char* name) override;

    tresult PLUGIN_API queryInterface(const TUID iid, void** object) override {
        QUERY_INTERFACE(iid, object, IMidiMapping::iid, IMidiMapping)
        return SingleComponentEffect::queryInterface(iid, object);
    }

    REFCOUNT_METHODS(SingleComponentEffect)

    void* createSwiftEditor() {
        return DrumSoupVSTCreateEditor((__bridge void*)bridge_, this,
            [](void* context, uint64_t id) { static_cast<DrumSoupVST3*>(context)->beginEdit(static_cast<ParamID>(id)); },
            [](void* context, uint64_t id, float plainValue) {
                auto& self = *static_cast<DrumSoupVST3*>(context);
                if (id >= DSParamMaxAddress || !self.range_[id].valid) return;
                const auto paramId = static_cast<ParamID>(id);
                const auto normalized = self.range_[id].toNormalized(plainValue);
                self.setParamNormalized(paramId, normalized);
                self.performEdit(paramId, normalized);
            },
            [](void* context, uint64_t id) { static_cast<DrumSoupVST3*>(context)->endEdit(static_cast<ParamID>(id)); },
            [](void* context) { return static_cast<DrumSoupVST3*>(context)->restoreRevision_.load(std::memory_order_acquire); },
            [](void* context) { static_cast<DrumSoupVST3*>(context)->markDirty(); });
    }

private:
    static constexpr uint32_t stateMagic = 0x31565344; // DSV1, little endian

    struct Range {
        float minimum = 0;
        float maximum = 1;
        int32 steps = 0;
        bool valid = false;

        float fromNormalized(ParamValue value) const {
            auto normalized = std::clamp(value, 0.0, 1.0);
            if (steps > 0) normalized = std::round(normalized * steps) / steps;
            return minimum + static_cast<float>(normalized) * (maximum - minimum);
        }

        ParamValue toNormalized(float value) const {
            return std::clamp((static_cast<double>(value) - minimum) / (maximum - minimum), 0.0, 1.0);
        }
    };

    static void addParameter(void* context, uint64_t id, const char* name, const char* shortName,
                             const char* unit, float min, float max, float defaultValue, int32 steps) {
        if (id >= DSParamMaxAddress || max <= min) return;
        auto& self = *static_cast<DrumSoupVST3*>(context);
        const auto tag = static_cast<ParamID>(id);
        self.range_[id] = {min, max, steps, true};
        String128 title{}, shortTitle{}, units{};
        copyUTF16(title, name);
        copyUTF16(shortTitle, shortName);
        copyUTF16(units, unit);
        if (steps > 0 && min == 0 && max == static_cast<float>(steps)) {
            self.parameters.addParameter(new StringListParameter(title, tag, units,
                ParameterInfo::kCanAutomate | ParameterInfo::kIsList, kRootUnitId, shortTitle));
        } else {
            self.parameters.addParameter(new RangeParameter(title, tag, units, min, max, defaultValue,
                steps, ParameterInfo::kCanAutomate, kRootUnitId, shortTitle));
        }
    }

    static void addChoice(void* context, uint64_t id, const char* label) {
        if (id >= DSParamMaxAddress) return;
        auto& self = *static_cast<DrumSoupVST3*>(context);
        auto* list = dynamic_cast<StringListParameter*>(self.parameters.getParameter(static_cast<ParamID>(id)));
        if (!list) return;
        String128 name{};
        copyUTF16(name, label);
        list->appendString(name);
        auto& info = list->getInfo();
        const auto value = self.range_[id].toNormalized(self.engine_->getParameter(static_cast<DrumSoupParamID>(id)));
        info.defaultNormalizedValue = value;
        list->setNormalized(value);
    }

    void markDirty() {
        if (const FUnknownPtr<IComponentHandler2> handler(componentHandler); handler) handler->setDirty(true);
    }

    void push(RenderEvent event) {
        if (eventCount_ == queued_.size()) {
            engine_->reportDroppedEvents();
            return;
        }
        queued_[eventCount_] = {event, eventCount_};
        ++eventCount_;
    }

    void collectParameters(const ProcessData& data) {
        if (!data.inputParameterChanges) return;
        auto& changes = *data.inputParameterChanges;
        for (int32 index = 0; index < changes.getParameterCount(); ++index) {
            auto* queue = changes.getParameterData(index);
            if (!queue) continue;
            const auto id = queue->getParameterId();
            const bool isTouchCC = id >= kMIDICC9First && id <= kMIDICC9Last;
            const bool isPanicCC = id >= kMIDIPanicFirst && id <= kMIDIPanicLast;
            if (!isTouchCC && !isPanicCC && (id >= DSParamMaxAddress || !range_[id].valid)) continue;
            int32 previousOffset = -1;
            for (int32 point = 0; point < queue->getPointCount(); ++point) {
                int32 offset = 0;
                ParamValue value = 0;
                if (queue->getPoint(point, offset, value) != kResultOk || !std::isfinite(value) ||
                    offset < 0 || offset < previousOffset || offset > std::max(0, data.numSamples - 1)) continue;

                RenderEvent event{};
                event.sampleOffset = offset;
                if (isTouchCC) {
                    event.type = RenderEventType::controlChange;
                    event.channel = static_cast<uint8_t>(id - kMIDICC9First);
                    event.note = 9;
                    event.velocity = static_cast<uint8_t>(std::lround(127.0 * std::clamp(value, 0.0, 1.0)));
                } else if (isPanicCC) {
                    event.type = RenderEventType::controlChange;
                    event.channel = static_cast<uint8_t>(id - kMIDIPanicFirst);
                    event.note = 123;
                } else {
                    const auto& range = range_[id];
                    event.type = RenderEventType::parameter;
                    event.parameter = static_cast<DrumSoupParamID>(id);
                    event.value = range.fromNormalized(value);
                    if (range.steps == 0 && offset > 0 && offset > previousOffset) {
                        if (previousOffset < 0) {
                            // VST3 automation carries an implicit point at offset -1.
                            auto firstSample = event;
                            firstSample.sampleOffset = 0;
                            const auto prior = engine_->getParameter(event.parameter);
                            firstSample.value = std::lerp(prior, event.value, 1.0f / (static_cast<float>(offset) + 1));
                            push(firstSample);
                        }
                        event.sampleOffset = std::max(0, previousOffset);
                        event.rampFrames = offset - event.sampleOffset;
                    }
                }
                push(event);
                previousOffset = offset;
            }
        }
    }

    void collectNotes(const ProcessData& data) {
        if (!data.inputEvents || !eventInputs[0]->isActive()) return;
        auto& list = *data.inputEvents;
        for (int32 index = 0; index < list.getEventCount(); ++index) {
            Event input{};
            if (list.getEvent(index, input) != kResultOk || input.type != Event::kNoteOnEvent ||
                input.busIndex != 0 || input.sampleOffset < 0 || input.sampleOffset >= data.numSamples) continue;
            const auto& note = input.noteOn;
            if (note.channel < 0 || note.channel >= 16 || note.pitch < 0 || note.pitch >= 128 ||
                !std::isfinite(note.velocity) || note.velocity <= 0) continue;
            RenderEvent event{};
            event.sampleOffset = input.sampleOffset;
            event.type = RenderEventType::noteOn;
            event.channel = static_cast<uint8_t>(note.channel);
            event.note = static_cast<uint8_t>(note.pitch);
            event.velocity = static_cast<uint8_t>(std::max(1l, std::lround(127.0 * std::min(note.velocity, 1.0f))));
            push(event);
        }
    }

    struct QueuedEvent {
        RenderEvent event{};
        size_t order = 0;
    };

    DrumSoupEngineBridge* bridge_ = nil;
    DrumSoupEngine* engine_ = nullptr;
    std::array<Range, DSParamMaxAddress> range_{};
    std::array<QueuedEvent, kMaxBlockEvents> queued_{};
    std::array<RenderEvent, kMaxBlockEvents> renderEvents_{};
    size_t eventCount_ = 0;
    std::optional<TSamples> expectedProjectSample_;
    std::atomic<uint64_t> restoreRevision_{0};
};

class DrumSoupEditorView final : public CPluginView {
public:
    explicit DrumSoupEditorView(DrumSoupVST3& plugin) : owner_(&plugin) {
        const ViewRect initial{0, 0, 1240, 700};
        setRect(initial);
    }

    ~DrumSoupEditorView() override {
        if (editor_) removed();
    }

    tresult PLUGIN_API isPlatformTypeSupported(FIDString type) override {
        return type && std::strcmp(type, kPlatformTypeNSView) == 0 ? kResultTrue : kResultFalse;
    }

    tresult PLUGIN_API attached(void* parent, FIDString type) override {
        if (![NSThread isMainThread] || !parent || isAttached() || isPlatformTypeSupported(type) != kResultTrue) {
            return kResultFalse;
        }
        const auto status = CPluginView::attached(parent, type);
        if (status != kResultOk) return status;
        editor_ = owner_->createSwiftEditor();
        view_ = (__bridge NSView*)DrumSoupVSTEditorView(editor_);
        view_.frame = NSMakeRect(0, 0, rect.getWidth(), rect.getHeight());
        [(__bridge NSView*)parent addSubview:view_];
        return kResultOk;
    }

    tresult PLUGIN_API removed() override {
        if (![NSThread isMainThread]) return kResultFalse;
        [view_ removeFromSuperview];
        view_ = nil;
        if (editor_) {
            DrumSoupVSTDestroyEditor(editor_);
            editor_ = nullptr;
        }
        return CPluginView::removed();
    }

    tresult PLUGIN_API canResize() override { return kResultTrue; }

    tresult PLUGIN_API checkSizeConstraint(ViewRect* size) override {
        if (!size || ![NSThread isMainThread]) return kInvalidArgument;
        int32_t minWidth = 0, minHeight = 0;
        DrumSoupVSTMinimumEditorSize(&minWidth, &minHeight);
        size->right = size->left + std::clamp(size->getWidth(), minWidth, 4096);
        size->bottom = size->top + std::clamp(size->getHeight(), minHeight, 4096);
        return kResultTrue;
    }

    tresult PLUGIN_API onSize(ViewRect* size) override {
        if (checkSizeConstraint(size) != kResultTrue) return kInvalidArgument;
        const auto status = CPluginView::onSize(size);
        if (status == kResultOk) view_.frame = NSMakeRect(0, 0, rect.getWidth(), rect.getHeight());
        return status;
    }

private:
    IPtr<DrumSoupVST3> owner_;
    void* editor_ = nullptr;
    NSView* view_ = nil;
};

IPlugView* DrumSoupVST3::createView(const char* name) {
    return engine_ && name && std::strcmp(name, ViewType::kEditor) == 0 ? new DrumSoupEditorView(*this) : nullptr;
}

} // namespace

BEGIN_FACTORY_DEF("DrumSoup", "", "")
DEF_CLASS2(
    INLINE_UID_FROM_FUID(kInstrumentCID),
    PClassInfo::kManyInstances,
    kVstAudioEffectClass,
    "DrumSoup Impact",
    0,
    PlugType::kInstrumentDrum,
    FULL_VERSION_STR,
    kVstVersionString,
    DrumSoupVST3::create
)
END_FACTORY
