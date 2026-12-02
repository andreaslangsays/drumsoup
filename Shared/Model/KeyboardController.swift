import Foundation
import AppKit
import Combine

public enum KeyboardAction: String, CaseIterable, Codable, Identifiable {
    // 10 Drum Pads (Home Row)
    case padKick
    case padSnare1
    case padSnare2
    case padTomHi
    case padTomLow
    case padCymbal
    case padCowbell
    case padClosedHat
    case padOpenHat
    case padFM

    // Transport
    case playPause
    case stop
    case record
    case tapTempo

    // Modes & Switches (Bottom Row)
    case modeStep
    case modeAccent
    case modeColor
    case modePattern
    case modeBank
    case modeSong
    case toggleMute
    case toggleSolo
    case toggleMetronome
    case toggleDistortion

    // Pattern & Touch Strip (Top Row)
    case stepGroupPrev
    case stepGroupNext
    case togglePatternFollow
    case toggleRollerLooper
    case strip1_4
    case strip1_8
    case strip1_16
    case strip1_32
    case holdLastStep
    case toggleErase
    case togglePLock

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .padKick:             return "Pad 1: Kick"
        case .padSnare1:           return "Pad 2: Snare 1"
        case .padSnare2:           return "Pad 3: Snare 2"
        case .padTomHi:            return "Pad 4: Tom Hi"
        case .padTomLow:           return "Pad 5: Tom Low"
        case .padCymbal:           return "Pad 6: Cymbal"
        case .padCowbell:          return "Pad 7: Cowbell"
        case .padClosedHat:        return "Pad 8: Closed Hat"
        case .padOpenHat:          return "Pad 9: Open Hat"
        case .padFM:               return "Pad 10: FM Drum"
        case .playPause:           return "Play / Pause"
        case .stop:                return "Stop (3× All Notes Off)"
        case .record:              return "Record (Shift = Unquant.)"
        case .tapTempo:            return "Tap Tempo"
        case .modeStep:            return "Modus: Step"
        case .modeAccent:          return "Modus: Accent"
        case .modeColor:           return "Modus: Color (Shift = Lock)"
        case .modePattern:         return "Modus: Pattern"
        case .modeBank:            return "Modus: Bank"
        case .modeSong:            return "Modus: Song"
        case .toggleMute:          return "Mute (Shift = Clear)"
        case .toggleSolo:          return "Solo (Shift = Clear)"
        case .toggleMetronome:     return "Metronom An/Aus"
        case .toggleDistortion:    return "Distortion An/Aus"
        case .stepGroupPrev:       return "Step-Gruppe <<"
        case .stepGroupNext:       return "Step-Gruppe >> (Shift = Extend)"
        case .togglePatternFollow: return "Pattern Follow (Shift = Copy)"
        case .toggleRollerLooper:  return "Roller ↔ Looper (Shift = Poly)"
        case .strip1_4:            return "Touch-Strip 1/4 (Repeat 1)"
        case .strip1_8:            return "Touch-Strip 1/8 (Repeat 2)"
        case .strip1_16:           return "Touch-Strip 1/16 (Repeat 3)"
        case .strip1_32:           return "Touch-Strip 1/32 (Repeat 4)"
        case .holdLastStep:        return "Last Step"
        case .toggleErase:         return "Erase / P-Lock Reset"
        case .togglePLock:         return "Parameter-Lock Modus"
        }
    }

    public var padInstrument: DrumSoupInstrumentID? {
        switch self {
        case .padKick:      return DSInstrumentKick
        case .padSnare1:    return DSInstrumentSnare1
        case .padSnare2:    return DSInstrumentSnare2
        case .padTomHi:     return DSInstrumentTomHi
        case .padTomLow:    return DSInstrumentTomLow
        case .padCymbal:    return DSInstrumentCymbal
        case .padCowbell:   return DSInstrumentCowbell
        case .padClosedHat: return DSInstrumentClosedHat
        case .padOpenHat:   return DSInstrumentOpenHat
        case .padFM:        return DSInstrumentFM
        default:            return nil
        }
    }

    public static func padAction(for instrument: DrumSoupInstrumentID) -> KeyboardAction {
        switch instrument {
        case DSInstrumentKick:      return .padKick
        case DSInstrumentSnare1:    return .padSnare1
        case DSInstrumentSnare2:    return .padSnare2
        case DSInstrumentTomHi:     return .padTomHi
        case DSInstrumentTomLow:    return .padTomLow
        case DSInstrumentCymbal:    return .padCymbal
        case DSInstrumentCowbell:   return .padCowbell
        case DSInstrumentClosedHat: return .padClosedHat
        case DSInstrumentOpenHat:   return .padOpenHat
        case DSInstrumentFM:        return .padFM
        default:                    return .padKick
        }
    }
}

public struct KeyToken: Codable, Hashable, Equatable {
    public let value: String // e.g. "a", "ö", "space", "return", "backspace"

    public init(_ value: String) {
        self.value = value.lowercased()
    }

    public var label: String {
        switch value {
        case "space":     return "␣"
        case "return":    return "⏎"
        case "backspace": return "⌫"
        case "tab":       return "⇥"
        case "escape":    return "Esc"
        default:          return value.uppercased()
        }
    }
}

@MainActor
public final class DrumSoupKeyboardController: ObservableObject {

    private static let userDefaultsKey = "DrumSoup.QWERTZKeyBindings.v1"

    @Published public var bindings: [KeyboardAction: KeyToken] = [:]
    @Published public var learningAction: KeyboardAction? = nil
    @Published public var lastPressedKeyLabel: String = ""

    private var activeHeldStripSegments: Set<Int> = []

    public init() {
        loadBindings()
    }

    public static func defaultGermanQWERTZBindings() -> [KeyboardAction: KeyToken] {
        return [
            // Home Row: All 10 Drum Instruments directly playable!
            .padKick:             KeyToken("a"),
            .padSnare1:           KeyToken("s"),
            .padSnare2:           KeyToken("d"),
            .padTomHi:            KeyToken("f"),
            .padTomLow:           KeyToken("g"),
            .padCymbal:           KeyToken("h"),
            .padCowbell:          KeyToken("j"),
            .padClosedHat:        KeyToken("k"),
            .padOpenHat:          KeyToken("l"),
            .padFM:               KeyToken("ö"),

            // Transport
            .playPause:           KeyToken("space"),
            .stop:                KeyToken("return"),
            .record:              KeyToken("r"),
            .tapTempo:            KeyToken("t"),

            // Modes & Performance (Bottom Row)
            .modeStep:            KeyToken("y"),
            .modeAccent:          KeyToken("x"),
            .modeColor:           KeyToken("c"),
            .modePattern:         KeyToken("v"),
            .modeBank:            KeyToken("b"),
            .modeSong:            KeyToken("n"),
            .toggleMute:          KeyToken("m"),
            .toggleSolo:          KeyToken(","),
            .toggleMetronome:     KeyToken("."),
            .toggleDistortion:    KeyToken("-"),

            // Pattern & Touch-Strip (Top Row)
            .stepGroupPrev:       KeyToken("q"),
            .stepGroupNext:       KeyToken("w"),
            .togglePatternFollow: KeyToken("e"),
            .toggleRollerLooper:  KeyToken("z"),
            .strip1_4:            KeyToken("u"),
            .strip1_8:            KeyToken("i"),
            .strip1_16:           KeyToken("o"),
            .strip1_32:           KeyToken("p"),
            .holdLastStep:        KeyToken("ü"),
            .toggleErase:         KeyToken("backspace"),
            .togglePLock:         KeyToken("ä")
        ]
    }

    public func loadBindings() {
        var merged = Self.defaultGermanQWERTZBindings()
        if let data = UserDefaults.standard.data(forKey: Self.userDefaultsKey),
           let decoded = try? JSONDecoder().decode([String: KeyToken].self, from: data) {
            for (k, v) in decoded {
                if let action = KeyboardAction(rawValue: k) {
                    merged[action] = v
                }
            }
        }
        bindings = merged
    }

    public func saveBindings() {
        var raw: [String: KeyToken] = [:]
        for (k, v) in bindings { raw[k.rawValue] = v }
        if let data = try? JSONEncoder().encode(raw) {
            UserDefaults.standard.set(data, forKey: Self.userDefaultsKey)
        }
    }

    public func resetToDefaults() {
        bindings = Self.defaultGermanQWERTZBindings()
        learningAction = nil
        saveBindings()
    }

    public func startLearning(_ action: KeyboardAction) {
        learningAction = action
    }

    public func cancelLearning() {
        learningAction = nil
    }

    public func keyLabel(for action: KeyboardAction) -> String {
        bindings[action]?.label ?? "?"
    }

    public func assign(token: KeyToken, to action: KeyboardAction) {
        // Remove duplicate assignment if another action used this key
        for (existingAction, existingToken) in bindings where existingToken == token && existingAction != action {
            bindings.removeValue(forKey: existingAction)
        }
        bindings[action] = token
        learningAction = nil
        saveBindings()
    }

    // MARK: - NSEvent Normalization (German macOS QWERTZ safe even with Option/Shift held!)

    public static func tokenFromEvent(_ event: NSEvent) -> KeyToken? {
        switch event.keyCode {
        case 49: return KeyToken("space")
        case 36, 76: return KeyToken("return")
        case 51, 117: return KeyToken("backspace")
        case 48: return KeyToken("tab")
        case 53: return KeyToken("escape")
        case 123: return KeyToken("left")
        case 124: return KeyToken("right")
        case 125: return KeyToken("down")
        case 126: return KeyToken("up")
        default: break
        }

        // German QWERTZ umlaut/symbol physical keycodes (reliable even when Option modifier is held)
        if let chars = event.charactersIgnoringModifiers?.lowercased(), !chars.isEmpty {
            let first = String(chars.prefix(1))
            if first == "ö" || first == "ä" || first == "ü" || first == "," || first == "." || first == "-" {
                return KeyToken(first)
            }
            if first.rangeOfCharacter(from: .alphanumerics) != nil {
                return KeyToken(first)
            }
        }

        // Fallback physical keycode map for German QWERTZ umlauts when Option transforms chars
        switch event.keyCode {
        case 41: return KeyToken("ö")
        case 39: return KeyToken("ä")
        case 33: return KeyToken("ü")
        case 43: return KeyToken(",")
        case 47: return KeyToken(".")
        case 44: return KeyToken("-")
        default: return nil
        }
    }

    // MARK: - Key Down / Key Up Dispatch

    @discardableResult
    public func handleKeyDown(_ event: NSEvent, store: DrumSoupStore) -> Bool {
        // Ignore Command shortcuts (let macOS Cmd+Q / Cmd+W / Cmd+S work normally, except Cmd+S saves pattern!)
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.contains(.command) {
            if event.charactersIgnoringModifiers?.lowercased() == "s" {
                store.bridge.saveCurrentPattern()
                store.showDisplayText("SAV")
                store.statusBanner = "Pattern \(store.bankLetter(store.activeBank))\(store.activePattern + 1) gespeichert (⌘S)"
                return true
            }
            return false
        }

        guard let token = Self.tokenFromEvent(event) else { return false }

        // Key-Learn capture has top priority!
        if let learnTarget = learningAction {
            if token.value == "escape" {
                cancelLearning()
                return true
            }
            assign(token: token, to: learnTarget)
            store.statusBanner = "Taste '\(token.label)' zugewiesen → \(learnTarget.displayName)"
            return true
        }

        guard store.keyboardCaptureEnabled else { return false }

        let shift = mods.contains(.shift)
        let option = mods.contains(.option)
        let ctrl = mods.contains(.control)
        lastPressedKeyLabel = token.label

        // 1. Escape: exit overlays / modes cleanly
        if token.value == "escape" {
            store.pLockEditingStep = nil
            store.heldStepForEdit = nil
            store.copyEraseMode = .none
            store.lastStepHeld = false
            store.colorHeld = false
            store.colorLocked = false
            store.muteModeActive = false
            store.soloModeActive = false
            store.statusBanner = "Modi zurückgesetzt"
            return true
        }

        // 2. Tab: Cycle Focus Zone (Sound-Regler -> Steps 1-16 -> Global & Output)
        if token.value == "tab" {
            let zones = KeyboardFocusZone.allCases
            if let idx = zones.firstIndex(of: store.focusZone) {
                let nextIdx = shift ? (idx - 1 + zones.count) % zones.count : (idx + 1) % zones.count
                store.focusZone = zones[nextIdx]
                store.focusedKnobIndex = 0
                store.statusBanner = "Fokus: \(store.focusZone.rawValue) (←/→ wählen · ↑/↓ ändern · Ä: P-Lock)"
            }
            return true
        }

        // 3. Arrow Navigation & Adjustment
        if token.value == "left" || token.value == "right" || token.value == "up" || token.value == "down" {
            return handleArrowKey(token.value, shift: shift, store: store)
        }

        // 4. Number keys 1..8 (Direct Knob Select OR Step 1..8 / Option+1..8 = Steps 9..16!)
        if let digit = Int(token.value), digit >= 1 && digit <= 8 {
            if store.focusZone == .stepBar || store.mode == .step || store.mode == .accent || store.mode == .pattern || store.mode == .bank || store.mode == .song {
                if store.focusZone == .soundKnobs && !option {
                    // Quick-select knob slot 1..8 in Sound-Regler focus!
                    let specs = store.currentFocusableSpecs
                    if digit - 1 < specs.count {
                        store.focusedKnobIndex = digit - 1
                        store.statusBanner = "Regler gewählt: \(specs[digit - 1].name) (↑/↓ zum Verstellen)"
                        return true
                    }
                }
                let stepIdx = option ? (digit - 1 + 8) : (digit - 1)
                store.focusedStepIndex = stepIdx
                store.handleStepButton(stepIdx)
                return true
            }
            return true
        }

        // 5. Look up mapped QWERTZ Action
        guard let action = bindings.first(where: { $0.value == token })?.key else {
            return false
        }

        // Ignore key-repeat for drum triggers & toggles
        if event.isARepeat && (action.padInstrument != nil || action == .playPause || action == .stop || action == .record) {
            return true
        }

        // 5a. Pad Trigger (A–Ö)
        if let inst = action.padInstrument {
            // Note: Shift = Accent, Option = Color, Ctrl = Silent Track Select!
            store.handlePadPress(inst,
                                 velocity: shift ? 1.0 : 0.84,
                                 forceAccent: shift,
                                 forceColor: option,
                                 silentSelect: ctrl)
            return true
        }

        // 5b. Non-Pad Actions
        switch action {
        case .playPause:
            store.togglePlayPause()
        case .stop:
            store.pressStop()
        case .record:
            let prevShift = store.shiftHeld
            if shift { store.shiftHeld = true }
            store.pressRecord()
            store.shiftHeld = prevShift
        case .tapTempo:
            store.tapTempo()
        case .modeStep:
            store.pressModeButton(.step)
        case .modeAccent:
            store.pressModeButton(.accent)
        case .modeColor:
            if shift {
                store.colorLocked.toggle()
                store.colorHeld = false
                store.statusBanner = store.colorLocked ? "Color-Lock AN" : "Color-Lock AUS"
            } else if store.colorLocked {
                store.colorLocked = false
            } else {
                store.colorHeld = true
            }
        case .modePattern:
            store.pressModeButton(.pattern)
        case .modeBank:
            store.pressModeButton(.bank)
        case .modeSong:
            store.pressModeButton(.song)
        case .toggleMute:
            let prevShift = store.shiftHeld
            if shift { store.shiftHeld = true }
            store.pressMuteButton()
            store.shiftHeld = prevShift
        case .toggleSolo:
            let prevShift = store.shiftHeld
            if shift { store.shiftHeld = true }
            store.pressSoloButton()
            store.shiftHeld = prevShift
        case .toggleMetronome:
            store.toggleSwitchParameter(DSParamMetroOn, allowPLock: false)
        case .toggleDistortion:
            store.toggleSwitchParameter(DSParamMasterDistortionOn, allowPLock: true)
        case .stepGroupPrev:
            let prevShift = store.shiftHeld
            if shift { store.shiftHeld = true }
            store.stepGroupPrev()
            store.shiftHeld = prevShift
        case .stepGroupNext:
            let prevShift = store.shiftHeld
            if shift { store.shiftHeld = true }
            store.stepGroupNext()
            store.shiftHeld = prevShift
        case .togglePatternFollow:
            if shift {
                store.pressCopyButton()
            } else {
                store.togglePatternFollow()
            }
        case .toggleRollerLooper:
            if shift {
                store.toggleSwitchParameter(DSParamPolyrhythmOn, allowPLock: false)
                store.refreshSnapshots()
                let poly = store.value(for: DSParamPolyrhythmOn) >= 0.5
                store.showDisplayText(poly ? "PLY" : "STD")
                store.statusBanner = poly ? "Polyrhythmus AN" : "Polyrhythmus AUS"
            } else {
                store.toggleSwitchParameter(DSParamTouchStripMode, allowPLock: false)
                let roller = store.value(for: DSParamTouchStripMode) >= 0.5
                store.showDisplayText(roller ? "ROL" : "LOP")
                store.statusBanner = roller ? "Touch-Strip: Roller" : "Touch-Strip: Looper"
            }
        case .strip1_4:  engageStrip(1, store: store)
        case .strip1_8:  engageStrip(2, store: store)
        case .strip1_16: engageStrip(3, store: store)
        case .strip1_32: engageStrip(4, store: store)
        case .holdLastStep:
            store.lastStepHeld = true
            store.statusBanner = "Last Step aktiv — Step wählen"
        case .toggleErase:
            if store.focusZone == .soundKnobs || store.focusZone == .globalGroove,
               let focusedPID = store.focusedParamID,
               (store.pLockEditingStep != nil || shift) {
                store.resetParameterToDefaultOrRemovePLock(focusedPID)
            } else {
                store.bridge.setLiveEraseHeld(true)
                store.pressEraseButton()
            }
        case .togglePLock:
            store.togglePLockModeForFocusedStep()
        default:
            break
        }
        return true
    }

    @discardableResult
    public func handleKeyUp(_ event: NSEvent, store: DrumSoupStore) -> Bool {
        guard store.keyboardCaptureEnabled, learningAction == nil else { return false }
        guard let token = Self.tokenFromEvent(event) else { return false }
        guard let action = bindings.first(where: { $0.value == token })?.key else { return false }

        if let inst = action.padInstrument {
            store.handlePadRelease(inst)
            return true
        }

        switch action {
        case .modeColor:
            if !store.colorLocked {
                store.colorHeld = false
            }
            return true
        case .strip1_4:  releaseStrip(1, store: store); return true
        case .strip1_8:  releaseStrip(2, store: store); return true
        case .strip1_16: releaseStrip(3, store: store); return true
        case .strip1_32: releaseStrip(4, store: store); return true
        case .holdLastStep:
            store.lastStepHeld = false
            return true
        case .toggleErase:
            store.bridge.setLiveEraseHeld(false)
            return true
        default:
            return false
        }
    }

    private func engageStrip(_ seg: Int, store: DrumSoupStore) {
        activeHeldStripSegments.insert(seg)
        store.setTouchStripSegment(seg)
    }

    private func releaseStrip(_ seg: Int, store: DrumSoupStore) {
        activeHeldStripSegments.remove(seg)
        if store.activePLockStepIndex == nil {
            let nextSeg = activeHeldStripSegments.max() ?? 0
            store.setParameter(DSParamTouchStripSeg, value: Float(nextSeg), allowPLock: false)
        }
    }

    private func handleArrowKey(_ dir: String, shift: Bool, store: DrumSoupStore) -> Bool {
        switch store.focusZone {
        case .soundKnobs, .globalGroove:
            let specs = store.currentFocusableSpecs
            guard !specs.isEmpty else { return true }
            if dir == "left" {
                store.focusedKnobIndex = (store.focusedKnobIndex - 1 + specs.count) % specs.count
                store.statusBanner = "Regler: \(specs[store.focusedKnobIndex].name)"
            } else if dir == "right" {
                store.focusedKnobIndex = (store.focusedKnobIndex + 1) % specs.count
                store.statusBanner = "Regler: \(specs[store.focusedKnobIndex].name)"
            } else {
                let idx = max(0, min(specs.count - 1, store.focusedKnobIndex))
                let spec = specs[idx]
                let cur = store.value(for: spec.id)
                if spec.isSwitch {
                    store.setParameter(spec.id, value: dir == "up" ? spec.max : spec.min, allowPLock: true)
                } else {
                    let span = spec.max - spec.min
                    let delta = span * (shift ? 0.01 : 0.05) * (dir == "up" ? 1.0 : -1.0)
                    let next = max(spec.min, min(spec.max, cur + delta))
                    if spec.id == DSParamGlobalSwing {
                        store.setSwingValue(next)
                    } else if spec.id == DSParamGlobalRandom {
                        store.setRandomValue(next)
                    } else {
                        store.setParameter(spec.id, value: next, allowPLock: true)
                    }
                }
            }
            return true

        case .stepBar:
            let absStep = store.currentStepGroup * 16 + store.focusedStepIndex
            let track = Int(store.selectedTrack.rawValue)
            if shift && (dir == "left" || dir == "right") {
                // Shift Timing (-50% .. +50%) on focused step!
                let curShift = store.patternSnapshot.tracks[track].steps[absStep].shiftTiming
                let nextShift = max(-50, min(50, curShift + (dir == "right" ? 5 : -5)))
                store.bridge.setStepShiftTiming(nextShift, forTrack: track, step: absStep)
                store.refreshSnapshots()
                store.showDisplayText("\(nextShift >= 0 ? "+" : "")\(nextShift)")
                store.statusBanner = "Step \(absStep + 1) Shift Timing: \(nextShift)%"
            } else if dir == "left" {
                store.focusedStepIndex = (store.focusedStepIndex + 15) % 16
            } else if dir == "right" {
                store.focusedStepIndex = (store.focusedStepIndex + 1) % 16
            } else if dir == "up" {
                // Step On -> Accent!
                let st = store.patternSnapshot.tracks[track].steps[absStep]
                if !st.active {
                    store.bridge.setStepActive(true, accent: false, forTrack: track, step: absStep)
                } else {
                    store.bridge.setStepActive(true, accent: true, forTrack: track, step: absStep)
                }
                store.refreshSnapshots()
            } else if dir == "down" {
                // Accent -> Normal -> Off
                let st = store.patternSnapshot.tracks[track].steps[absStep]
                if st.accent {
                    store.bridge.setStepActive(true, accent: false, forTrack: track, step: absStep)
                } else {
                    store.bridge.setStepActive(false, accent: false, forTrack: track, step: absStep)
                }
                store.refreshSnapshots()
            }
            return true
        }
    }
}
