import AudioToolbox
import CoreAudioKit

import AVFoundation
import Foundation

private enum ProbeFailure: Error {
    case check(String)
}

private func require(_ value: Bool, _ message: String) throws {
    if !value { throw ProbeFailure.check(message) }
}

@main
struct AUOfflineHost {
    @MainActor static func main() async throws {
        let description = AudioComponentDescription(componentType: 0x61756D75,
                                                    componentSubType: 0x64727370,
                                                    componentManufacturer: 0x44725370,
                                                    componentFlags: 0,
                                                    componentFlagsMask: 0)
        let instrument = try await AVAudioUnit.instantiate(with: description, options: [.loadOutOfProcess])
        let device = instrument.auAudioUnit
        try require(device.outputBusses.count == 10 && device.inputBusses.count == 0, "unexpected bus topology")
        guard let tree = device.parameterTree?.allParameters,
              let level = tree.first(where: { $0.identifier == "masterLevel" }),
              let original = device.fullState else { throw ProbeFailure.check("missing state or master control") }
        let originalLevel = level.value
        level.value = 0.31
        try require(abs(level.value - 0.31) < 0.0001, "host parameter setter did not take effect")
        device.fullState = original
        try require(abs(level.value - originalLevel) < 0.0001, "host state did not restore the level")
        let window = await device.requestViewController()
        try require(window != nil, "AU did not provide an editor")

        let audio = try render(instrument, bus: 0, note: 36)
        let onset = audio.firstIndex(where: { abs($0) > 0.000001 })
        try require(onset == 128, "unexpected MIDI onset: \(String(describing: onset))")
        try require(audio.allSatisfy(\.isFinite), "nonfinite sample")
        let peak = audio.map(abs).max() ?? 0
        try require(peak > 0.15 && peak <= 1, "unexpected output peak \(peak)")
        let kickOnly = try render(instrument, bus: 1, note: 36)
        let snareThroughKickBus = try render(instrument, bus: 1, note: 37)
        try require(kickOnly.firstIndex(where: { abs($0) > 0.000001 }) == 128, "kick is missing from its stem")
        try require(snareThroughKickBus.allSatisfy { abs($0) < 0.000001 }, "snare leaked into the kick stem")
        print("AU through AVAudioEngine: editor, 10 outputs, state restore, offline onset 128, peak \(peak) FS, isolated kick stem")
    }

    @MainActor private static func render(_ instrument: AVAudioUnit, bus: Int, note: UInt8) throws -> [Float] {
        let engine = AVAudioEngine()
        let unit = instrument.auAudioUnit
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512),
              let send = unit.scheduleMIDIEventBlock else {
            throw ProbeFailure.check("offline buffer or MIDI scheduling unavailable")
        }
        try unit.outputBusses[bus].setFormat(format)
        unit.outputBusses[bus].isEnabled = true
        engine.attach(instrument)
        defer { engine.detach(instrument) }
        engine.connect(instrument, to: engine.mainMixerNode, fromBus: bus, toBus: 0, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        try engine.start()
        defer { engine.stop() }
        unit.reset()

        // AudioComponent MIDI timestamps are absolute in the unit's render timeline.
        let message: (UInt8, UInt8, UInt8) = (0x90, note, 100)
        withUnsafeBytes(of: message) { bytes in
            if let address = bytes.bindMemory(to: UInt8.self).baseAddress {
                send(128, 0, bytes.count, address)
            }
        }
        var audio: [Float] = []
        audio.reserveCapacity(2048)
        for _ in 0..<4 {
            try require(try engine.renderOffline(512, to: buffer) == .success, "offline render failed")
            guard let channel = buffer.floatChannelData?[0] else { throw ProbeFailure.check("missing audio") }
            audio.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
        return audio
    }
}
