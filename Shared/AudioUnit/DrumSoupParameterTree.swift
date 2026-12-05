import Foundation
import AudioToolbox

public struct DrumSoupParamSpec: Identifiable {
    public let id: DrumSoupParamID
    public let identifier: String
    public let name: String
    public let shortLabel: String
    public let min: Float
    public let max: Float
    public let defaultValue: Float
    public let unit: AudioUnitParameterUnit
    public let valueStrings: [String]?
    public let isSwitch: Bool

    public var address: AUParameterAddress { AUParameterAddress(id.rawValue) }
}

public enum DrumSoupParameterCatalog {

    public static func makeParameterTree(bridge: DrumSoupEngineBridge) -> AUParameterTree {
        let groups: [AUParameterNode] = [
            makeGroup(id: "kick",      name: "Kick",              specs: kickSpecs),
            makeGroup(id: "snare1",    name: "Snare 1",           specs: snare1Specs),
            makeGroup(id: "snare2",    name: "Snare 2",           specs: snare2Specs),
            makeGroup(id: "tomHi",     name: "Tom Hi",            specs: tomHiSpecs),
            makeGroup(id: "tomLow",    name: "Tom Low",           specs: tomLowSpecs),
            makeGroup(id: "cymbal",    name: "Cymbal",            specs: cymbalSpecs),
            makeGroup(id: "cowbell",   name: "Cowbell",           specs: cowbellSpecs),
            makeGroup(id: "closedHat", name: "Closed Hat",        specs: closedHatSpecs),
            makeGroup(id: "openHat",   name: "Open Hat",          specs: openHatSpecs),
            makeGroup(id: "fmDrum",    name: "FM Drum",           specs: fmSpecs),
            makeGroup(id: "output",    name: "Output & Metronome", specs: outputSpecs),
            makeGroup(id: "sequencer", name: "Sequencer & Groove", specs: sequencerSpecs),
            makeGroup(id: "mute",      name: "Mute",              specs: muteSpecs),
            makeGroup(id: "solo",      name: "Solo",              specs: soloSpecs)
        ]

        let tree = AUParameterTree.createTree(withChildren: groups)

        for spec in allSpecs {
            tree.parameter(withAddress: spec.address)?.value = spec.defaultValue
        }

        tree.implementorValueObserver = { [weak bridge] param, value in
            guard let bridge = bridge else { return }
            let pid = DrumSoupParamID(rawValue: param.address)
            bridge.scheduleHostParameter(pid, value: value)
        }

        tree.implementorValueProvider = { [weak bridge] param in
            guard let bridge = bridge else { return param.value }
            let pid = DrumSoupParamID(rawValue: param.address)
            return bridge.getParameter(pid)
        }

        tree.implementorStringFromValueCallback = { param, valuePtr in
            let raw = valuePtr?.pointee ?? param.value
            let v = raw.isFinite ? min(param.maxValue, max(param.minValue, raw)) : param.minValue
            if let strings = param.valueStrings, !strings.isEmpty {
                let idx = max(0, min(strings.count - 1, Int(round(v))))
                return strings[idx]
            }
            switch param.unit {
            case .boolean: return v >= 0.5 ? "On" : "Off"
            case .BPM:     return String(format: "%.2f BPM", v)
            case .percent: return String(format: "%.0f%%", v)
            default:       return String(format: "%.0f%%", v * 100.0)
            }
        }

        return tree
    }

    private static func makeGroup(id: String, name: String, specs: [DrumSoupParamSpec]) -> AUParameterGroup {
        let params: [AUParameter] = specs.map { spec in
            var flags: AudioUnitParameterOptions = [.flag_IsReadable, .flag_IsWritable]
            if !spec.isSwitch && spec.valueStrings == nil {
                flags.insert(.flag_CanRamp)
            }
            let p = AUParameterTree.createParameter(
                withIdentifier: spec.identifier,
                name: spec.name,
                address: spec.address,
                min: spec.min,
                max: spec.max,
                unit: spec.unit,
                unitName: nil,
                flags: flags,
                valueStrings: spec.valueStrings,
                dependentParameters: nil
            )
            p.value = spec.defaultValue
            return p
        }
        return AUParameterTree.createGroup(withIdentifier: id, name: name, children: params)
    }

    // MARK: - 10 Independent Instrument Specs

    public static let kickSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamKickDecay, identifier: "kickDecay", name: "Kick Decay", shortLabel: "Decay", min: 0, max: 1, defaultValue: 0.45, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamKickPitch, identifier: "kickPitch", name: "Kick Pitch", shortLabel: "Pitch", min: 0, max: 1, defaultValue: 0.38, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamKickPunch, identifier: "kickPunch", name: "Kick Punch", shortLabel: "Punch", min: 0, max: 1, defaultValue: 0.42, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamKickSub,   identifier: "kickSub",   name: "Kick Sub",   shortLabel: "Sub",   min: 0, max: 1, defaultValue: 0.35, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamKickLevel, identifier: "kickLevel", name: "Kick Level", shortLabel: "Level", min: 0, max: 1, defaultValue: 0.85, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamKickColor, identifier: "kickColor", name: "Kick Color (Drive)", shortLabel: "Drive", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Drive"], isSwitch: true)
    ]

    public static let snare1Specs: [DrumSoupParamSpec] = [
        .init(id: DSParamSnare1Decay,    identifier: "snare1Decay",    name: "Snare 1 Decay",     shortLabel: "Decay",     min: 0, max: 1, defaultValue: 0.42, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamSnare1ToneSnap, identifier: "snare1ToneSnap", name: "Snare 1 Tone/Snap", shortLabel: "Tone/Snap", min: 0, max: 1, defaultValue: 0.50, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamSnare1Pitch,    identifier: "snare1Pitch",    name: "Snare 1 Pitch",     shortLabel: "Pitch",     min: 0, max: 1, defaultValue: 0.50, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamSnare1Level,    identifier: "snare1Level",    name: "Snare 1 Level",     shortLabel: "Level",     min: 0, max: 1, defaultValue: 0.80, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamSnare1Color,    identifier: "snare1Color",    name: "Snare 1 Color (Body)", shortLabel: "Body",   min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Body"], isSwitch: true)
    ]

    public static let snare2Specs: [DrumSoupParamSpec] = [
        .init(id: DSParamSnare2Decay, identifier: "snare2Decay", name: "Snare 2 Decay", shortLabel: "Decay", min: 0, max: 1, defaultValue: 0.45, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamSnare2Tone,  identifier: "snare2Tone",  name: "Snare 2 Tone",  shortLabel: "Tone",  min: 0, max: 1, defaultValue: 0.55, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamSnare2Pitch, identifier: "snare2Pitch", name: "Snare 2 Pitch", shortLabel: "Pitch", min: 0, max: 1, defaultValue: 0.50, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamSnare2Level, identifier: "snare2Level", name: "Snare 2 Level", shortLabel: "Level", min: 0, max: 1, defaultValue: 0.78, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamSnare2Color, identifier: "snare2Color", name: "Snare 2 Color (Clap)", shortLabel: "Clap", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Clap"], isSwitch: true)
    ]

    public static let tomHiSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamTomHiPitch, identifier: "tomHiPitch", name: "Tom Hi Pitch", shortLabel: "Pitch", min: 0, max: 1, defaultValue: 0.52, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTomHiDecay, identifier: "tomHiDecay", name: "Tom Hi Decay", shortLabel: "Decay", min: 0, max: 1, defaultValue: 0.42, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTomHiSweep, identifier: "tomHiSweep", name: "Tom Hi Sweep", shortLabel: "Sweep", min: 0, max: 1, defaultValue: 0.45, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTomHiLevel, identifier: "tomHiLevel", name: "Tom Hi Level", shortLabel: "Level", min: 0, max: 1, defaultValue: 0.78, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTomHiColor, identifier: "tomHiColor", name: "Tom Hi Color (Decay)", shortLabel: "Decay+", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Long"], isSwitch: true)
    ]

    public static let tomLowSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamTomLowPitch, identifier: "tomLowPitch", name: "Tom Low Pitch", shortLabel: "Pitch", min: 0, max: 1, defaultValue: 0.42, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTomLowDecay, identifier: "tomLowDecay", name: "Tom Low Decay", shortLabel: "Decay", min: 0, max: 1, defaultValue: 0.48, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTomLowSweep, identifier: "tomLowSweep", name: "Tom Low Sweep", shortLabel: "Sweep", min: 0, max: 1, defaultValue: 0.48, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTomLowLevel, identifier: "tomLowLevel", name: "Tom Low Level", shortLabel: "Level", min: 0, max: 1, defaultValue: 0.78, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTomLowColor, identifier: "tomLowColor", name: "Tom Low Color (Decay)", shortLabel: "Decay+", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Long"], isSwitch: true)
    ]

    public static let cymbalSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamCymPitch, identifier: "cymPitch", name: "Cymbal Pitch", shortLabel: "Pitch", min: 0, max: 1, defaultValue: 0.50, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamCymDecay, identifier: "cymDecay", name: "Cymbal Decay", shortLabel: "Decay", min: 0, max: 1, defaultValue: 0.55, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamCymTone,  identifier: "cymTone",  name: "Cymbal Tone",  shortLabel: "Tone",  min: 0, max: 1, defaultValue: 0.55, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamCymLevel, identifier: "cymLevel", name: "Cymbal Level", shortLabel: "Level", min: 0, max: 1, defaultValue: 0.72, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamCymColor, identifier: "cymColor", name: "Cymbal Color (Tone)", shortLabel: "Cym Tone", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Tone"], isSwitch: true)
    ]

    public static let cowbellSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamCowPitch, identifier: "cowPitch", name: "Cowbell Pitch", shortLabel: "Pitch", min: 0, max: 1, defaultValue: 0.50, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamCowDecay, identifier: "cowDecay", name: "Cowbell Decay", shortLabel: "Decay", min: 0, max: 1, defaultValue: 0.42, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamCowTone,  identifier: "cowTone",  name: "Cowbell Tone",  shortLabel: "Tone",  min: 0, max: 1, defaultValue: 0.50, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamCowLevel, identifier: "cowLevel", name: "Cowbell Level", shortLabel: "Level", min: 0, max: 1, defaultValue: 0.72, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamCowColor, identifier: "cowColor", name: "Cowbell Color (Ring)", shortLabel: "Ring", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Ring"], isSwitch: true)
    ]

    public static let closedHatSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamClosedHatTone,  identifier: "closedHatTone",  name: "Closed Hat Tone",  shortLabel: "Tone",  min: 0, max: 1, defaultValue: 0.60, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamClosedHatDecay, identifier: "closedHatDecay", name: "Closed Hat Decay", shortLabel: "Decay", min: 0, max: 1, defaultValue: 0.30, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamClosedHatMetal, identifier: "closedHatMetal", name: "Closed Hat Metal", shortLabel: "Metal", min: 0, max: 1, defaultValue: 0.65, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamClosedHatLevel, identifier: "closedHatLevel", name: "Closed Hat Level", shortLabel: "Level", min: 0, max: 1, defaultValue: 0.75, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamClosedHatColor, identifier: "closedHatColor", name: "Closed Hat Color (Decay)", shortLabel: "CH Decay", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "CH Decay"], isSwitch: true)
    ]

    public static let openHatSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamOpenHatTone,  identifier: "openHatTone",  name: "Open Hat Tone Trim", shortLabel: "Trim",  min: 0, max: 1, defaultValue: 0.60, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamOpenHatDecay, identifier: "openHatDecay", name: "Open Hat Decay", shortLabel: "Decay", min: 0, max: 1, defaultValue: 0.50, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamOpenHatMetal, identifier: "openHatMetal", name: "Open Hat Metal", shortLabel: "Metal", min: 0, max: 1, defaultValue: 0.68, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamOpenHatLevel, identifier: "openHatLevel", name: "Open Hat Level", shortLabel: "Level", min: 0, max: 1, defaultValue: 0.72, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamOpenHatColor, identifier: "openHatColor", name: "Open Hat Color (Harmonics)", shortLabel: "Harmonics", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Harmonics"], isSwitch: true)
    ]

    public static let fmSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamFMModPitch,     identifier: "fmModPitch",     name: "FM Mod Pitch",     shortLabel: "Mod Pitch", min: 0, max: 1, defaultValue: 0.40, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamFMAmount,       identifier: "fmAmount",       name: "FM Amount",        shortLabel: "FM Amt",    min: 0, max: 1, defaultValue: 0.45, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamFMDecay,        identifier: "fmDecay",        name: "FM Decay",         shortLabel: "Decay",     min: 0, max: 1, defaultValue: 0.45, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamFMCarrierPitch, identifier: "fmCarrierPitch", name: "FM Carrier Pitch", shortLabel: "Carrier",   min: 0, max: 1, defaultValue: 0.35, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamFMFeedback,     identifier: "fmFeedback",     name: "FM Feedback/Grit", shortLabel: "Grit",      min: 0, max: 1, defaultValue: 0.00, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamFMLevel,        identifier: "fmLevel",        name: "FM Level",         shortLabel: "Level",     min: 0, max: 1, defaultValue: 0.78, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamFMColor,        identifier: "fmColor",        name: "FM Color (Pitch Env)", shortLabel: "Pitch Env", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Pitch Env"], isSwitch: true)
    ]

    public static let outputSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamMasterDistortion,   identifier: "masterDistortion",   name: "Master Distortion",    shortLabel: "Distortion", min: 0, max: 1, defaultValue: 0.25, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamMasterDistortionOn, identifier: "masterDistortionOn", name: "Master Distortion On", shortLabel: "Dist On",    min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "On"], isSwitch: true),
        .init(id: DSParamMasterLevel,        identifier: "masterLevel",        name: "Master Level",         shortLabel: "Master",     min: 0, max: 1, defaultValue: 0.85, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamMetroVolume,        identifier: "metroVolume",        name: "Metronome Volume",     shortLabel: "Metro Vol",  min: 0, max: 1, defaultValue: 0.50, unit: .generic, valueStrings: nil, isSwitch: false),
        .init(id: DSParamMetroOn,            identifier: "metroOn",            name: "Metronome On",         shortLabel: "Metro On",   min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "On"], isSwitch: true)
    ]

    public static let sequencerSpecs: [DrumSoupParamSpec] = [
        .init(id: DSParamTempoBPM,       identifier: "tempoBPM",          name: "Tempo BPM",           shortLabel: "BPM",        min: 30, max: 300, defaultValue: 120, unit: .BPM, valueStrings: nil, isSwitch: false),
        .init(id: DSParamGlobalSwing,    identifier: "globalSwing",       name: "Swing",               shortLabel: "Swing",      min: 50, max: 75,  defaultValue: 50,  unit: .percent, valueStrings: nil, isSwitch: false),
        .init(id: DSParamGlobalRandom,   identifier: "globalRandom",      name: "Random",              shortLabel: "Random",     min: 0,  max: 100, defaultValue: 0,   unit: .percent, valueStrings: nil, isSwitch: false),
        .init(id: DSParamTouchStripMode, identifier: "touchStripMode",    name: "Touch Strip Mode",    shortLabel: "Strip Mode", min: 0,  max: 1,   defaultValue: 1,   unit: .indexed, valueStrings: ["Looper", "Roller"], isSwitch: true),
        .init(id: DSParamTouchStripSeg,  identifier: "touchStripSegment", name: "Touch Strip Segment", shortLabel: "Strip",      min: 0,  max: 4,   defaultValue: 0,   unit: .indexed, valueStrings: ["Off", "1/4", "1/8", "1/16", "1/32"], isSwitch: true),
        .init(id: DSParamActiveBank,     identifier: "activeBank",        name: "Active Bank",         shortLabel: "Bank",       min: 0,  max: 3,   defaultValue: 0,   unit: .indexed, valueStrings: ["A", "B", "C", "D"], isSwitch: true),
        .init(id: DSParamActivePattern,  identifier: "activePattern",     name: "Active Pattern",      shortLabel: "Pattern",    min: 0,  max: 15,  defaultValue: 0,   unit: .indexed, valueStrings: (1...16).map { "P\($0)" }, isSwitch: true),
        .init(id: DSParamActiveSong,     identifier: "activeSong",        name: "Active Song",         shortLabel: "Song",       min: 0,  max: 15,  defaultValue: 0,   unit: .indexed, valueStrings: (1...16).map { "S\($0)" }, isSwitch: true),
        .init(id: DSParamSongModeOn,     identifier: "songModeOn",        name: "Song Mode",           shortLabel: "Song Mode",  min: 0,  max: 1,   defaultValue: 0,   unit: .boolean, valueStrings: ["Pattern", "Song"], isSwitch: true),
        .init(id: DSParamPolyrhythmOn,   identifier: "polyrhythmOn",      name: "Polyrhythm",          shortLabel: "Polyrhythm", min: 0,  max: 1,   defaultValue: 0,   unit: .boolean, valueStrings: ["Off", "On"], isSwitch: true)
    ]

    public static let instrumentNames: [String] = [
        "Kick", "Snare 1", "Snare 2", "Tom Hi", "Tom Low",
        "Cymbal", "Cowbell", "Closed Hat", "Open Hat", "FM Drum"
    ]

    public static let muteSpecs: [DrumSoupParamSpec] = (0..<10).map { i in
        let pid = DrumSoupParamID(rawValue: DSParamMuteKick.rawValue + UInt64(i))
        return DrumSoupParamSpec(id: pid, identifier: "mute_\(i)", name: "Mute \(instrumentNames[i])", shortLabel: "Mute", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Muted"], isSwitch: true)
    }

    public static let soloSpecs: [DrumSoupParamSpec] = (0..<10).map { i in
        let pid = DrumSoupParamID(rawValue: DSParamSoloKick.rawValue + UInt64(i))
        return DrumSoupParamSpec(id: pid, identifier: "solo_\(i)", name: "Solo \(instrumentNames[i])", shortLabel: "Solo", min: 0, max: 1, defaultValue: 0, unit: .boolean, valueStrings: ["Off", "Solo"], isSwitch: true)
    }

    public static let allSpecs: [DrumSoupParamSpec] =
        kickSpecs + snare1Specs + snare2Specs + tomHiSpecs + tomLowSpecs +
        cymbalSpecs + cowbellSpecs + closedHatSpecs + openHatSpecs + fmSpecs +
        outputSpecs + sequencerSpecs + muteSpecs + soloSpecs

    public static let specByID: [DrumSoupParamID: DrumSoupParamSpec] = Dictionary(uniqueKeysWithValues: allSpecs.map { ($0.id, $0) })

    public static func focusableSpecs(for instrument: DrumSoupInstrumentID) -> [DrumSoupParamSpec] {
        switch instrument {
        case DSInstrumentKick:      return kickSpecs
        case DSInstrumentSnare1:    return snare1Specs
        case DSInstrumentSnare2:    return snare2Specs
        case DSInstrumentTomHi:     return tomHiSpecs
        case DSInstrumentTomLow:    return tomLowSpecs
        case DSInstrumentCymbal:    return cymbalSpecs
        case DSInstrumentCowbell:   return cowbellSpecs
        case DSInstrumentClosedHat: return closedHatSpecs
        case DSInstrumentOpenHat:   return openHatSpecs
        case DSInstrumentFM:        return fmSpecs
        default:                    return kickSpecs
        }
    }

    public static let globalFocusableSpecs: [DrumSoupParamSpec] = [
        sequencerSpecs[0], // Tempo
        sequencerSpecs[1], // Swing
        sequencerSpecs[2], // Random
        outputSpecs[0],    // Master Distortion
        outputSpecs[1],    // Master Distortion On
        outputSpecs[2],    // Master Level
        outputSpecs[3],    // Metro Vol
        outputSpecs[4]     // Metro On
    ]
}
