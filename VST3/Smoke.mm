#import <AppKit/AppKit.h>
#import <CoreMIDI/CoreMIDI.h>

#include "pluginterfaces/gui/iplugview.h"
#include "pluginterfaces/vst/ivstaudioprocessor.h"
#include "pluginterfaces/vst/ivstprocesscontext.h"
#include "public.sdk/source/vst/hosting/module.h"
#include "public.sdk/source/vst/hosting/parameterchanges.h"
#include "public.sdk/source/vst/hosting/eventlist.h"
#include "public.sdk/source/vst/hosting/hostclasses.h"
#include "public.sdk/source/vst/vstpresetfile.h"
#include "pluginterfaces/base/ibstream.h"
#import "DrumSoupBridge.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <iostream>

using namespace Steinberg;
using namespace Steinberg::Vst;

namespace {

bool require(bool condition, const char* message) {
    if (!condition) std::cerr << message << '\n';
    return condition;
}

float peak(const std::array<float, 1024>& buffer, int firstFrame, int endFrame) {
    float maximum = 0;
    for (int frame = firstFrame; frame < endFrame; ++frame) {
        maximum = std::max(maximum, std::abs(buffer[frame]));
    }
    return maximum;
}

bool compareAudioUnitKick(const std::array<float, 1024>& vst3) {
    DrumSoupEngineBridge* bridge = [[DrumSoupEngineBridge alloc] init];
    if (![bridge prepareMaximumFrames:static_cast<AUAudioFrameCount>(vst3.size())]) return false;
    [bridge resetWithSampleRate:48000.0];
    [bridge setBusEnabled:YES forBus:1];
    AUInternalRenderBlock render = [bridge createInternalRenderBlockWithTransportBlock:nil musicalContextBlock:nil];

    std::array<float, 1024> left{}, right{};
    struct StereoBuffer {
        UInt32 count;
        AudioBuffer channels[2];
    };
    StereoBuffer output{2, {{1, static_cast<UInt32>(sizeof(left)), left.data()},
                            {1, static_cast<UInt32>(sizeof(right)), right.data()}}};
    AudioTimeStamp timestamp{};
    timestamp.mFlags = kAudioTimeStampSampleTimeValid;
    AudioUnitRenderActionFlags flags = 0;
    AURenderEvent event{};
    event.MIDI.eventType = AURenderEventMIDI;
    event.MIDI.eventSampleTime = 128;
    event.MIDI.length = 3;
    event.MIDI.data[0] = 0x90;
    event.MIDI.data[1] = 36;
    event.MIDI.data[2] = 100;
    const auto status = render(&flags, &timestamp, static_cast<AUAudioFrameCount>(vst3.size()), 1,
        reinterpret_cast<AudioBufferList*>(&output), &event, nullptr);
    return status == noErr && std::equal(left.begin(), left.end(), vst3.begin(),
        [](float au, float vst) { return std::abs(au - vst) <= 0.000001f; });
}

bool testCoreMIDIPacketList() {
    DrumSoupEngineBridge* bridge = [[DrumSoupEngineBridge alloc] init];
    [bridge resetWithSampleRate:48000.0];
    MIDIEventList list{};
    auto* packet = MIDIEventListInit(&list, kMIDIProtocol_1_0);
    const UInt32 first[] = {MIDI1UPNoteOn(0, 0, 36, 100), MIDI1UPNoteOn(0, 0, 37, 100)};
    const UInt32 second[] = {MIDI1UPNoteOn(0, 0, 38, 100), MIDI1UPControlChange(0, 0, 9, 110)};
    packet = MIDIEventListAdd(&list, sizeof(list), packet, 0, 2, first);
    if (!packet || !MIDIEventListAdd(&list, sizeof(list), packet, 1, 2, second)) return false;
    [bridge sendMIDIEventList:&list];

    std::array<float, 128> left{}, right{};
    [bridge renderFrames:static_cast<NSInteger>(left.size()) mixLeft:left.data() mixRight:right.data()
           kickLeft:nil snaresLeft:nil hatsLeft:nil fmLeft:nil
           hostPlaying:NO hostBPM:120 hostBeat:0 hostValid:NO];
    return [bridge padFlashCounter:0] == 1 && [bridge padFlashCounter:1] == 1 &&
        [bridge padFlashCounter:2] == 1 && [bridge getParameter:DSParamTouchStripSeg] == 4;
}

bool testOfflineRoutingAndCycle(IComponent& component, IAudioProcessor& processor) {
    constexpr int frames = 1024;
    constexpr int count = 10;
    constexpr double rate = 48000;
    ProcessSetup setup{kOffline, kSample32, frames, rate};
    if (!require(processor.setupProcessing(setup) == kResultOk, "Offline setup failed")) return false;
    for (int bus = 0; bus < count; ++bus) {
        if (!require(component.activateBus(kAudio, kOutput, bus, true) == kResultOk, "Could not activate a stereo output")) return false;
    }

    std::array<std::array<float, frames>, count> left{}, right{};
    std::array<std::array<Sample32*, 2>, count> channels{};
    std::array<AudioBusBuffers, count> outputs{};
    for (int bus = 0; bus < count; ++bus) {
        channels[bus] = {left[bus].data(), right[bus].data()};
        outputs[bus].numChannels = 2;
        outputs[bus].channelBuffers32 = channels[bus].data();
    }

    ProcessData data;
    data.processMode = kOffline;
    data.numOutputs = count;
    data.numSamples = frames;
    data.outputs = outputs.data();
    constexpr std::array<int, count> expectedBus{1, 2, 3, 4, 5, 6, 7, 8, 8, 9};
    bool success = true;
    for (int voice = 0; voice < count; ++voice) {
        if (!require(component.setActive(true) == kResultOk && processor.setProcessing(true) == kResultOk,
                     "Could not start offline rendering")) return false;
        EventList notes;
        Event hit{};
        hit.type = Event::kNoteOnEvent;
        hit.sampleOffset = 128;
        hit.noteOn.pitch = static_cast<int16>(36 + voice);
        hit.noteOn.velocity = 100.0f / 127.0f;
        success &= require(notes.addEvent(hit) == kResultOk, "Could not queue an offline note");
        data.inputEvents = &notes;
        success &= require(processor.process(data) == kResultOk, "Offline render failed");
        for (int bus = 0; bus < count; ++bus) {
            const bool routed = bus == expectedBus[voice];
            const float stemPeak = peak(left[bus], 0, frames);
            if ((routed && stemPeak <= 0.01f) || (!routed && stemPeak != 0) ||
                (routed && peak(left[bus], 0, 128) != 0) || left[bus] != right[bus] ||
                outputs[bus].silenceFlags != (routed ? 0u : 3u)) {
                std::cerr << "Unexpected offline output for MIDI note " << hit.noteOn.pitch << " on bus " << bus << '\n';
                success = false;
            }
        }
        success &= require(processor.setProcessing(false) == kResultOk && component.setActive(false) == kResultOk,
                           "Could not stop offline rendering");
    }

    const FUnknownPtr<IProcessContextRequirements> requirements(&component);
    constexpr uint32 required = IProcessContextRequirements::kNeedTransportState |
        IProcessContextRequirements::kNeedProjectTimeMusic | IProcessContextRequirements::kNeedTempo;
    success &= require(requirements && (requirements->getProcessContextRequirements() & required) == required,
                       "Plugin did not request the host transport fields it uses");
    if (!require(component.setActive(true) == kResultOk && processor.setProcessing(true) == kResultOk,
                 "Could not start the transport test")) return false;
    data.inputEvents = nullptr;
    ProcessContext context{};
    context.sampleRate = rate;
    context.tempo = 120;
    context.state = ProcessContext::kPlaying | ProcessContext::kTempoValid |
        ProcessContext::kProjectTimeMusicValid | ProcessContext::kCycleActive | ProcessContext::kCycleValid;
    context.cycleEndMusic = 0.25;
    context.projectTimeMusic = 0.25 - frames * context.tempo / (60.0 * rate) * 2;
    context.projectTimeSamples = static_cast<TSamples>(context.projectTimeMusic * 60.0 * rate / context.tempo);
    data.processContext = &context;
    success &= require(processor.process(data) == kResultOk && peak(left[1], 0, frames) == 0,
                       "A mid-step start must not retrigger the kick");
    context.projectTimeMusic = 0;
    context.projectTimeSamples = 0;
    success &= require(processor.process(data) == kResultOk && peak(left[1], 0, frames) > 0.1f,
                       "Backward cycle jump must retrigger step zero at the next block");
    success &= require(processor.setProcessing(false) == kResultOk && component.setActive(false) == kResultOk,
                       "Could not stop the transport test");
    return success;
}

bool testInstrument(IComponent& component, IAudioProcessor& processor, IEditController& controller) {
    bool success = require(testCoreMIDIPacketList(), "CoreMIDI packet traversal or CC9 failed");
    success &= require(component.getBusCount(kAudio, kInput) == 0, "Expected no audio inputs");
    success &= require(component.getBusCount(kAudio, kOutput) == 10, "Expected main and nine auxiliary outputs");
    success &= require(component.getBusCount(kEvent, kInput) == 1, "Expected one event input");
    if (!success) return false;

    std::array<SpeakerArrangement, 10> arrangements;
    arrangements.fill(SpeakerArr::kStereo);
    success &= require(processor.setBusArrangements(nullptr, 0, arrangements.data(), arrangements.size()) == kResultOk,
                       "Could not negotiate ten stereo buses");
    success &= require(component.activateBus(kAudio, kOutput, 0, true) == kResultOk, "Could not activate main");
    success &= require(component.activateBus(kAudio, kOutput, 1, true) == kResultOk, "Could not activate kick bus");
    success &= require(component.activateBus(kEvent, kInput, 0, true) == kResultOk, "Could not activate MIDI");
    ProcessSetup setup{kRealtime, kSample32, 1024, 48000.0};
    success &= require(processor.setupProcessing(setup) == kResultOk, "Processing setup failed");
    success &= require(component.setActive(true) == kResultOk, "Activation failed");
    success &= require(processor.setProcessing(true) == kResultOk, "Could not start processor");
    if (!success) return false;

    std::array<float, 1024> mainLeft{}, mainRight{}, kickLeft{}, kickRight{};
    Sample32* mainChannels[] = {mainLeft.data(), mainRight.data()};
    Sample32* kickChannels[] = {kickLeft.data(), kickRight.data()};
    std::array<AudioBusBuffers, 10> outputs{};
    outputs[0].numChannels = 2;
    outputs[0].channelBuffers32 = mainChannels;
    outputs[1].numChannels = 2;
    outputs[1].channelBuffers32 = kickChannels;

    EventList eventList;
    Event hit{};
    hit.busIndex = 0;
    hit.sampleOffset = 128;
    hit.type = Event::kNoteOnEvent;
    hit.noteOn.channel = 0;
    hit.noteOn.pitch = 36;
    hit.noteOn.velocity = 100.0f / 127.0f;
    success &= require(eventList.addEvent(hit) == kResultOk, "Could not queue kick");

    ProcessData data;
    data.numOutputs = outputs.size();
    data.numSamples = 1024;
    data.outputs = outputs.data();
    data.inputEvents = &eventList;
    success &= require(processor.process(data) == kResultOk, "Render failed");
    success &= require(peak(kickLeft, 0, 128) == 0, "Kick started before MIDI sample offset");
    success &= require(peak(kickLeft, 128, 256) > 0.1f, "Kick is missing from auxiliary output");
    success &= require(peak(mainLeft, 0, 1024) == 0, "Kick incorrectly reached main output");
    success &= require(compareAudioUnitKick(kickLeft), "AU and VST3 renders differ for identical kick events");

    success &= require(processor.setProcessing(false) == kResultOk, "Could not stop processing");
    success &= require(component.setActive(false) == kResultOk, "Could not deactivate component");
    success &= require(component.activateBus(kAudio, kOutput, 1, false) == kResultOk, "Could not disable auxiliary output");
    success &= require(component.setActive(true) == kResultOk, "Could not reactivate component");
    success &= require(processor.setProcessing(true) == kResultOk, "Could not restart processing");

    ParameterChanges automation;
    int32 index = 0;
    auto* volume = automation.addParameterData(DSParamMasterLevel, index);
    volume->addPoint(0, 1.0, index);
    volume->addPoint(511, 1.0, index);
    volume->addPoint(768, 0.0, index);
    data.inputParameterChanges = &automation;
    data.numOutputs = 1;
    success &= require(processor.process(data) == kResultOk, "Render with automation failed");
    success &= require(peak(mainLeft, 128, 512) > 0.1f, "Automation muted signal before ramp");
    success &= require(peak(mainLeft, 600, 700) > 0.05f, "Intermediate ramp frames were not rendered");
    success &= require(peak(mainLeft, 769, 1024) < 0.00001f, "Ramp did not reach zero at requested frame");

    success &= require(processor.setProcessing(false) == kResultOk, "Could not stop processor before state test");
    success &= require(component.setActive(false) == kResultOk, "Could not deactivate before state test");
    auto state = owned(new BufferStream());
    success &= require(component.getState(state) == kResultOk, "Could not store component state");
    success &= require(controller.setParamNormalized(DSParamMasterLevel, 0.8) == kResultOk, "Could not change controller parameter");
    success &= require(state->seek(0, IBStream::kIBSeekSet, nullptr) == kResultOk, "Could not rewind component state");
    success &= require(component.setState(state) == kResultOk, "Could not restore component state");
    success &= require(controller.getParamNormalized(DSParamMasterLevel) == 0, "Controller did not reflect restored volume");

    auto editor = owned(controller.createView(ViewType::kEditor));
    success &= require(editor != nullptr, "Controller did not create an editor");
    if (editor) {
        [NSApplication sharedApplication];
        NSView* container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 1240, 700)];
        const auto attached = editor->attached((__bridge void*)container, kPlatformTypeNSView);
        success &= require(attached == kResultOk && container.subviews.count == 1, "Could not attach the SwiftUI editor");
        if (attached == kResultOk) {
            ViewRect compact{0, 0, 760, 490};
            success &= require(editor->onSize(&compact) == kResultOk, "Could not resize the SwiftUI editor");
            success &= require(editor->removed() == kResultOk && container.subviews.count == 0, "Could not detach the SwiftUI editor");
        }
    }
    success &= testOfflineRoutingAndCycle(component, processor);
    return success;
}

bool testIndependentInstances(IComponent& muted, IComponent& audible) {
    constexpr int frames = 1024;
    const FUnknownPtr<IAudioProcessor> mutedProcessor(&muted), audibleProcessor(&audible);
    const FUnknownPtr<IEditController> mutedController(&muted), audibleController(&audible);
    if (!require(mutedProcessor && audibleProcessor && mutedController && audibleController,
                 "Both instances must provide processor and controller interfaces")) return false;

    // testInstrument leaves the first instance at zero master gain. The second is at its factory default.
    auto mutedState = owned(new BufferStream());
    auto audibleState = owned(new BufferStream());
    const auto restore = [](IComponent& component, IBStream& state) {
        return state.seek(0, IBStream::kIBSeekSet, nullptr) == kResultOk && component.setState(&state) == kResultOk;
    };
    const auto audibleLevel = audibleController->getParamNormalized(DSParamMasterLevel);
    if (!require(muted.getState(mutedState) == kResultOk && audible.getState(audibleState) == kResultOk &&
                 restore(muted, *audibleState) && mutedController->getParamNormalized(DSParamMasterLevel) == audibleLevel &&
                 restore(muted, *mutedState) && mutedController->getParamNormalized(DSParamMasterLevel) == 0 &&
                 audibleLevel > 0.5 && audibleController->getParamNormalized(DSParamMasterLevel) == audibleLevel,
                 "State restore on one instance changed the other instance's master level")) return false;

    const auto configure = [](IComponent& component, IAudioProcessor& processor) {
        for (int32 bus = 0; bus < component.getBusCount(kAudio, kOutput); ++bus) {
            if (component.activateBus(kAudio, kOutput, bus, bus == 0) != kResultOk) return false;
        }
        ProcessSetup setup{kRealtime, kSample32, frames, 48000.0};
        return component.activateBus(kEvent, kInput, 0, true) == kResultOk &&
            processor.setupProcessing(setup) == kResultOk;
    };
    if (!require(configure(muted, *mutedProcessor) && configure(audible, *audibleProcessor),
                 "Could not configure both instances")) return false;

    std::array<float, frames> left{}, right{};
    Sample32* channels[] = {left.data(), right.data()};
    AudioBusBuffers output{};
    output.numChannels = 2;
    output.channelBuffers32 = channels;
    ProcessData data;
    data.numOutputs = 1;
    data.numSamples = frames;
    data.outputs = &output;
    EventList notes;
    Event hit{};
    hit.type = Event::kNoteOnEvent;
    hit.noteOn.pitch = 36;
    hit.noteOn.velocity = 100.0f / 127.0f;
    if (!require(notes.addEvent(hit) == kResultOk, "Could not queue kick for the two-instance test")) return false;

    bool success = require(muted.setActive(true) == kResultOk && mutedProcessor->setProcessing(true) == kResultOk &&
                           audible.setActive(true) == kResultOk && audibleProcessor->setProcessing(true) == kResultOk,
                           "Could not start both instances");
    if (success) {
        data.inputEvents = &notes;
        success &= require(mutedProcessor->process(data) == kResultOk && output.silenceFlags == 3 &&
                           peak(left, 0, frames) == 0 && peak(right, 0, frames) == 0,
                           "Restored muted instance produced signal");
        data.inputEvents = nullptr;
        success &= require(audibleProcessor->process(data) == kResultOk && output.silenceFlags == 3 &&
                           peak(left, 0, frames) == 0 && peak(right, 0, frames) == 0,
                           "A kick in the first instance leaked into the second instance");
        data.inputEvents = &notes;
        success &= require(audibleProcessor->process(data) == kResultOk && output.silenceFlags == 0 &&
                           peak(left, 0, frames) > 0.1f && peak(right, 0, frames) > 0.1f,
                           "The second instance did not render its own kick");
    }
    success &= require(mutedProcessor->setProcessing(false) == kResultOk && muted.setActive(false) == kResultOk,
                       "Could not stop the muted instance");
    success &= require(audibleProcessor->setProcessing(false) == kResultOk && audible.setActive(false) == kResultOk,
                       "Could not stop the audible instance");
    return success;
}

} // namespace

int run(int argc, char** argv) {
    if (argc != 2) {
        std::cerr << "usage: drumsoup-vst3-smoke path-to-plugin.vst3\n";
        return 2;
    }
    std::string error;
    auto module = VST3::Hosting::Module::create(argv[1], error);
    if (!module) {
        std::cerr << error << '\n';
        return 1;
    }
    auto host = owned(new HostApplication);
    const auto& factory = module->getFactory();
    for (const auto& identifier : factory.classInfos()) {
        if (identifier.category() != kVstAudioEffectClass) continue;
        auto component = factory.createInstance<IComponent>(identifier.ID());
        if (!component || component->initialize(host) != kResultOk) return 1;
        const FUnknownPtr<IAudioProcessor> processor(component);
        const FUnknownPtr<IEditController> controller(component);
        bool passed = processor && controller && testInstrument(*component, *processor, *controller);
        if (passed) {
            auto second = factory.createInstance<IComponent>(identifier.ID());
            if (require(second && second->initialize(host) == kResultOk, "Could not create a second instance")) {
                passed = testIndependentInstances(*component, *second);
                second->terminate();
            } else {
                passed = false;
            }
        }
        component->terminate();
        return passed ? 0 : 1;
    }
    std::cerr << "No VST3 audio component found\n";
    return 1;
}

int main(int argc, char** argv) {
    @autoreleasepool {
        return run(argc, argv);
    }
}
