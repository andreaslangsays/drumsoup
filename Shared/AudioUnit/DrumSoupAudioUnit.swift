import Foundation
import AudioToolbox
import AVFoundation

public final class DrumSoupAudioUnit: AUAudioUnit {

    public let bridge: DrumSoupEngineBridge
    private let _parameterTree: AUParameterTree
    private var _outputBusArray: AUAudioUnitBusArray!
    private var _inputBusArray: AUAudioUnitBusArray!
    private var _outputBuses: [AUAudioUnitBus] = []

    public static let componentDescription = AudioComponentDescription(
        componentType: kAudioUnitType_MusicDevice,        // 'aumu'
        componentSubType: FourCharCode("drsp"),           // 'drsp'
        componentManufacturer: FourCharCode("DrSp"),      // 'DrSp'
        componentFlags: 0,
        componentFlagsMask: 0
    )

    public override init(componentDescription: AudioComponentDescription,
                         options: AudioComponentInstantiationOptions = []) throws {
        let engineBridge = DrumSoupEngineBridge()
        self.bridge = engineBridge
        self._parameterTree = DrumSoupParameterCatalog.makeParameterTree(bridge: engineBridge)

        try super.init(componentDescription: componentDescription, options: options)

        let defaultFormat = AVAudioFormat(standardFormatWithSampleRate: 44100.0, channels: 2)!
        let busNames = [
            "Main Mix",
            "Kick Out",
            "Snare 1 Out",
            "Snare 2 Out",
            "Tom Hi Out",
            "Tom Low Out",
            "Cymbal Out",
            "Cowbell Out",
            "Hi-Hats Out",
            "FM Drum Out"
        ]
        var buses: [AUAudioUnitBus] = []
        for (idx, name) in busNames.enumerated() {
            let bus = try AUAudioUnitBus(format: defaultFormat)
            bus.name = name
            bus.isEnabled = (idx == 0)
            buses.append(bus)
        }
        self._outputBuses = buses
        self._outputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: buses)
        self._inputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [])
        self.maximumFramesToRender = 4096
    }

    public override var parameterTree: AUParameterTree? {
        get { _parameterTree }
        set { /* Fixed parameter tree */ }
    }

    public override var inputBusses: AUAudioUnitBusArray { _inputBusArray }
    public override var outputBusses: AUAudioUnitBusArray { _outputBusArray }

    public override var canProcessInPlace: Bool { false }
    public override var supportsUserPresets: Bool { true }

    public override var channelCapabilities: [NSNumber]? {
        // Stereo Main Mix + multi-out buses
        return [0, 2]
    }

    public override func shouldChange(to format: AVAudioFormat, for bus: AUAudioUnitBus) -> Bool {
        format.channelCount == 2 && format.commonFormat == .pcmFormatFloat32 &&
            !format.isInterleaved && format.sampleRate.isFinite && (8_000...768_000).contains(format.sampleRate)
    }

    public override func allocateRenderResources() throws {
        let sr = _outputBuses.first?.format.sampleRate ?? 44100.0
        for bus in _outputBuses where bus.isEnabled {
            guard shouldChange(to: bus.format, for: bus), bus.format.sampleRate == sr else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported), userInfo: nil)
            }
        }
        guard bridge.prepareMaximumFrames(maximumFramesToRender) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_TooManyFramesToProcess), userInfo: nil)
        }
        try super.allocateRenderResources()
        bridge.reset(withSampleRate: sr)
        for (idx, bus) in _outputBuses.enumerated() {
            bridge.setBusEnabled(idx == 0 ? true : bus.isEnabled, forBus: idx)
        }
    }

    public override func deallocateRenderResources() {
        super.deallocateRenderResources()
        bridge.allNotesOff()
    }

    public override var internalRenderBlock: AUInternalRenderBlock {
        // Refresh bus enabled flags before returning render block
        for (idx, bus) in _outputBuses.enumerated() {
            bridge.setBusEnabled(idx == 0 ? true : bus.isEnabled, forBus: idx)
        }
        return bridge.createInternalRenderBlock(
            transport: self.transportStateBlock,
            musicalContextBlock: self.musicalContextBlock
        )
    }

    // MARK: - Full State Persistence (DAW Project Save / Recall)

    public override var fullState: [String: Any]? {
        get {
            var state = super.fullState ?? [:]
            state["DrumSoupState"] = bridge.exportFullStateDictionary()
            return state
        }
        set {
            if let state = newValue?["DrumSoupState"] {
                guard let dictionary = state as? [String: Any],
                      bridge.importFullStateDictionary(dictionary) else { return }
                // The custom state is authoritative. Reapplying super's parameter values
                // would also request bank/pattern changes and modify the restored pattern.
                return
            }
            super.fullState = newValue
        }
    }

}

extension DrumSoupAudioUnit: DrumSoupEditorBackend {}

public extension DrumSoupStore {
    convenience init(audioUnit: DrumSoupAudioUnit, standalone: Bool = false) {
        self.init(backend: audioUnit, standalone: standalone)
    }
}

public extension FourCharCode {
    init(_ string: String) {
        var result: FourCharCode = 0
        for byte in string.utf8.prefix(4) {
            result = (result << 8) | FourCharCode(byte)
        }
        self = result
    }
}
