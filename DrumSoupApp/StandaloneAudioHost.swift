import Foundation
import AVFoundation
import AudioToolbox
import CoreMIDI

@MainActor
public final class StandaloneAudioHost: ObservableObject {

    @Published public var store: DrumSoupStore?
    @Published public var audioError: String? = nil
    @Published public var isAudioRunning: Bool = false

    private let engine = AVAudioEngine()
    private var audioUnit: DrumSoupAudioUnit?
    private var sourceNode: AVAudioSourceNode?
    private var midiClient: MIDIClientRef = 0
    private var midiInputPort: MIDIPortRef = 0

    public init() {
        setupAudioUnit()
    }

    deinit {
        engine.stop()
        audioUnit?.deallocateRenderResources()
        if midiInputPort != 0 { MIDIPortDispose(midiInputPort) }
        if midiClient != 0 { MIDIClientDispose(midiClient) }
    }

    private func setupAudioUnit() {
        do {
            // Instantiate DrumSoupAudioUnit directly in-process (zero XPC/sandbox component lookup issues)
            let drumAU = try DrumSoupAudioUnit(
                componentDescription: DrumSoupAudioUnit.componentDescription,
                options: []
            )
            self.audioUnit = drumAU

            // Standalone defaults to Internal Clock so Space immediately starts the sequencer
            let settings = drumAU.bridge.deviceSettings()
            settings.syncMode = DSSyncInternal
            drumAU.bridge.applyDeviceSettings(settings)

            let hwFormat = engine.outputNode.outputFormat(forBus: 0)
            let sampleRate = hwFormat.sampleRate > 0 ? hwFormat.sampleRate : 44100.0
            guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
                self.audioError = LocalizationManager.shared.t("app.errorAudioFormat")
                return
            }

            try drumAU.outputBusses[0].setFormat(stereoFormat)
            drumAU.maximumFramesToRender = 4096
            try drumAU.allocateRenderResources()

            let renderBlock = drumAU.internalRenderBlock
            let node = AVAudioSourceNode(format: stereoFormat) { _, timestamp, frameCount, audioBufferList -> OSStatus in
                var flags: AudioUnitRenderActionFlags = []
                return renderBlock(&flags, timestamp, frameCount, 0, audioBufferList, nil, nil)
            }
            self.sourceNode = node

            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: stereoFormat)

            self.store = DrumSoupStore(audioUnit: drumAU, standalone: true)

            try engine.start()
            self.isAudioRunning = true

            setupCoreMIDI(bridge: drumAU.bridge)
        } catch {
            self.audioError = LocalizationManager.shared.t("app.errorAudioEngine", error.localizedDescription)
        }
    }

    private func setupCoreMIDI(bridge: DrumSoupEngineBridge) {
        var client: MIDIClientRef = 0
        guard MIDIClientCreateWithBlock("DrumSoupMIDI" as CFString, &client, nil) == noErr else { return }
        self.midiClient = client

        var inPort: MIDIPortRef = 0
        let status = MIDIInputPortCreateWithProtocol(client, "DrumSoupIn" as CFString, ._1_0, &inPort) { eventList, _ in
            bridge.send(eventList: eventList)
        }
        guard status == noErr else { return }
        self.midiInputPort = inPort

        let sourceCount = MIDIGetNumberOfSources()
        for i in 0..<sourceCount {
            let src = MIDIGetSource(i)
            MIDIPortConnectSource(inPort, src, nil)
        }
    }
}
