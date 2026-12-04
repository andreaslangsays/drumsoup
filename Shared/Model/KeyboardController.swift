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

    public var localizationKey: String {
        "action.\(rawValue)"
    }

    @MainActor
    public func localizedName(_ l10n: LocalizationManager? = nil) -> String {
        (l10n ?? .shared).t(localizationKey)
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
    public let value: String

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

public struct KeyboardLayoutDefinition: Codable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let shortCode: String
    public let languageCode: String
    public let keyCodeFallbacks: [String: String]?
    public let bindings: [String: String]

    public func parsedBindings() -> [KeyboardAction: KeyToken] {
        var result: [KeyboardAction: KeyToken] = [:]
        for (k, v) in bindings {
            if let action = KeyboardAction(rawValue: k) {
                result[action] = KeyToken(v)
            }
        }
        return result
    }

    public func parsedKeyCodeFallbacks() -> [UInt16: String] {
        var map: [UInt16: String] = [:]
        if let raw = keyCodeFallbacks {
            for (k, v) in raw {
                if let code = UInt16(k) {
                    map[code] = v.lowercased()
                }
            }
        }
        return map
    }
}

@MainActor
public final class DrumSoupKeyboardController: ObservableObject {

    private static let selectedLayoutKey = "DrumSoup.SelectedKeyLayout.v2"
    private static let overridesKeyPrefix = "DrumSoup.KeyOverrides.v2."

    @Published public private(set) var availableLayouts: [KeyboardLayoutDefinition] = []
    @Published public var selectedLayoutID: String = "de-qwertz"
    @Published public var bindings: [KeyboardAction: KeyToken] = [:]
    @Published public var learningAction: KeyboardAction? = nil
    @Published public var lastPressedKeyLabel: String = ""

    private var layoutsByID: [String: KeyboardLayoutDefinition] = [:]
    private var activeFallbacks: [UInt16: String] = [:]
    private var activeHeldStripSegments: Set<Int> = []
    private var heldActionsByKeyCode: [UInt16: KeyboardAction] = [:]

    public init() {
        loadBundledLayouts()
        let savedLayout = UserDefaults.standard.string(forKey: Self.selectedLayoutKey)
        let initialID: String
        if let saved = savedLayout, layoutsByID[saved] != nil {
            initialID = saved
        } else if let localeDefault = LocalizationManager.shared.activeLocaleMeta?.defaultKeyLayout,
                  layoutsByID[localeDefault] != nil {
            initialID = localeDefault
        } else if layoutsByID["de-qwertz"] != nil {
            initialID = "de-qwertz"
        } else {
            initialID = availableLayouts.first?.id ?? "de-qwertz"
        }
        selectLayout(initialID, persist: false)
    }

    public var activeLayout: KeyboardLayoutDefinition? {
        layoutsByID[selectedLayoutID]
    }

    public var activeLayoutShortCode: String {
        activeLayout?.shortCode ?? "KEY"
    }

    public func loadBundledLayouts() {
        var loaded: [String: KeyboardLayoutDefinition] = [:]
        let bundle = LocalizationManager.resourceBundle
        if let dir = bundle.url(forResource: "KeyLayouts", withExtension: nil),
           let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension.lowercased() == "json" {
                if let data = try? Data(contentsOf: file),
                   let def = try? JSONDecoder().decode(KeyboardLayoutDefinition.self, from: data) {
                    loaded[def.id] = def
                }
            }
        }

        // Built-in safety fallbacks if bundle lookup fails in unusual host contexts
        if loaded["de-qwertz"] == nil {
            loaded["de-qwertz"] = Self.builtinGermanQWERTZ()
        }
        if loaded["en-qwerty"] == nil {
            loaded["en-qwerty"] = Self.builtinEnglishQWERTY()
        }

        layoutsByID = loaded
        availableLayouts = loaded.values.sorted { lhs, rhs in
            let order: [String: Int] = ["de-qwertz": 0, "en-qwerty": 1]
            let lo = order[lhs.id] ?? 10
            let ro = order[rhs.id] ?? 10
            if lo != ro { return lo < ro }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public func selectLayout(_ layoutID: String, persist: Bool = true) {
        guard let def = layoutsByID[layoutID] else { return }
        selectedLayoutID = layoutID
        activeFallbacks = def.parsedKeyCodeFallbacks()
        learningAction = nil
        if persist {
            UserDefaults.standard.set(layoutID, forKey: Self.selectedLayoutKey)
        }
        loadBindingsForActiveLayout()
    }

    public func loadBindingsForActiveLayout() {
        var merged = activeLayout?.parsedBindings() ?? Self.builtinGermanQWERTZ().parsedBindings()
        let key = Self.overridesKeyPrefix + selectedLayoutID
        if let data = UserDefaults.standard.data(forKey: key),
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
        let key = Self.overridesKeyPrefix + selectedLayoutID
        if let data = try? JSONEncoder().encode(raw) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    public func resetToDefaults() {
        let key = Self.overridesKeyPrefix + selectedLayoutID
        UserDefaults.standard.removeObject(forKey: key)
        bindings = activeLayout?.parsedBindings() ?? Self.builtinGermanQWERTZ().parsedBindings()
        learningAction = nil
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
        for (existingAction, existingToken) in bindings where existingToken == token && existingAction != action {
            bindings.removeValue(forKey: existingAction)
        }
        bindings[action] = token
        learningAction = nil
        saveBindings()
    }

    // MARK: - Builtin Fallbacks

    private static func builtinGermanQWERTZ() -> KeyboardLayoutDefinition {
        KeyboardLayoutDefinition(
            id: "de-qwertz",
            name: "Deutsch (QWERTZ)",
            shortCode: "DE",
            languageCode: "de",
            keyCodeFallbacks: ["41": "ö", "39": "ä", "33": "ü", "43": ",", "47": ".", "44": "-"],
            bindings: [
                "padKick": "a", "padSnare1": "s", "padSnare2": "d", "padTomHi": "f", "padTomLow": "g",
                "padCymbal": "h", "padCowbell": "j", "padClosedHat": "k", "padOpenHat": "l", "padFM": "ö",
                "playPause": "space", "stop": "return", "record": "r", "tapTempo": "t",
                "modeStep": "y", "modeAccent": "x", "modeColor": "c", "modePattern": "v", "modeBank": "b",
                "modeSong": "n", "toggleMute": "m", "toggleSolo": ",", "toggleMetronome": ".", "toggleDistortion": "-",
                "stepGroupPrev": "q", "stepGroupNext": "w", "togglePatternFollow": "e", "toggleRollerLooper": "z",
                "strip1_4": "u", "strip1_8": "i", "strip1_16": "o", "strip1_32": "p",
                "holdLastStep": "ü", "toggleErase": "backspace", "togglePLock": "ä"
            ]
        )
    }

    private static func builtinEnglishQWERTY() -> KeyboardLayoutDefinition {
        KeyboardLayoutDefinition(
            id: "en-qwerty",
            name: "English (QWERTY)",
            shortCode: "EN",
            languageCode: "en",
            keyCodeFallbacks: ["41": ";", "39": "'", "33": "[", "43": ",", "47": ".", "44": "/"],
            bindings: [
                "padKick": "a", "padSnare1": "s", "padSnare2": "d", "padTomHi": "f", "padTomLow": "g",
                "padCymbal": "h", "padCowbell": "j", "padClosedHat": "k", "padOpenHat": "l", "padFM": ";",
                "playPause": "space", "stop": "return", "record": "r", "tapTempo": "t",
                "modeStep": "z", "modeAccent": "x", "modeColor": "c", "modePattern": "v", "modeBank": "b",
                "modeSong": "n", "toggleMute": "m", "toggleSolo": ",", "toggleMetronome": ".", "toggleDistortion": "/",
                "stepGroupPrev": "q", "stepGroupNext": "w", "togglePatternFollow": "e", "toggleRollerLooper": "y",
                "strip1_4": "u", "strip1_8": "i", "strip1_16": "o", "strip1_32": "p",
                "holdLastStep": "[", "toggleErase": "backspace", "togglePLock": "'"
            ]
        )
    }

    // MARK: - NSEvent Normalization (International Layout & Option-Modifier Safe!)

    public func tokenFromEvent(_ event: NSEvent) -> KeyToken? {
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

        // First honor active layout's physical keycode fallback when Option is held (since macOS Option transforms symbols)
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.contains(.option), let mapped = activeFallbacks[event.keyCode] {
            return KeyToken(mapped)
        }

        // General international printable single character (supports DE/EN/ES/FR/IT/SV/PL letters & punctuation!)
        if let chars = event.charactersIgnoringModifiers?.lowercased(), !chars.isEmpty {
            let first = String(chars.prefix(1))
            if first.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !CharacterSet.whitespacesAndNewlines.contains($0) }) {
                return KeyToken(first)
            }
        }

        if let mapped = activeFallbacks[event.keyCode] {
            return KeyToken(mapped)
        }
        return nil
    }

    // MARK: - Key Down / Key Up Dispatch

    @discardableResult
    public func handleLearningKeyDown(_ event: NSEvent, store: DrumSoupStore) -> Bool {
        guard let learnTarget = learningAction,
              !event.modifierFlags.contains(.command),
              !event.isARepeat,
              let token = tokenFromEvent(event),
              token.value != "tab" else { return false }
        if token.value == "escape" {
            cancelLearning()
        } else {
            assign(token: token, to: learnTarget)
            let l10n = LocalizationManager.shared
            store.statusBanner = l10n.t("status.keyAssigned", token.label, learnTarget.localizedName(l10n))
        }
        return true
    }

    @discardableResult
    public func handleKeyDown(
        _ event: NSEvent,
        store: DrumSoupStore,
        allowsStandaloneShortcuts: Bool = false
    ) -> Bool {
        guard store.keyboardCaptureEnabled else { return false }
        let l10n = LocalizationManager.shared
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !mods.isSuperset(of: [.control, .option]) else { return false }
        if mods.contains(.command) {
            guard allowsStandaloneShortcuts,
                  mods == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "s" else { return false }
            if !event.isARepeat {
                store.bridge.saveCurrentPattern()
                store.showDisplayText("SAV")
                store.statusBanner = l10n.t("status.patternSaved", store.bankLetter(store.activeBank), store.activePattern + 1)
            }
            return true
        }

        guard let token = tokenFromEvent(event) else { return false }

        let shift = mods.contains(.shift)
        let option = mods.contains(.option)
        let ctrl = mods.contains(.control)
        lastPressedKeyLabel = token.label

        if token.value == "escape" {
            releaseHeldInputs(store: store)
            store.pLockEditingStep = nil
            store.heldStepForEdit = nil
            store.copyEraseMode = .none
            store.lastStepHeld = false
            store.colorHeld = false
            store.colorLocked = false
            store.muteModeActive = false
            store.soloModeActive = false
            store.statusBanner = l10n.t("status.modesReset")
            return true
        }

        if token.value == "tab" {
            guard ctrl, !option else { return false }
            let zones = KeyboardFocusZone.allCases
            if let idx = zones.firstIndex(of: store.focusZone) {
                let nextIdx = shift ? (idx - 1 + zones.count) % zones.count : (idx + 1) % zones.count
                store.focusZone = zones[nextIdx]
                store.focusedKnobIndex = 0
                store.statusBanner = l10n.t("status.focusChanged", store.focusZone.localizedName(l10n), keyLabel(for: .togglePLock))
            }
            return true
        }

        if token.value == "left" || token.value == "right" || token.value == "up" || token.value == "down" {
            return handleArrowKey(token.value, shift: shift, store: store)
        }

        if let digit = Int(token.value), digit >= 1 && digit <= 8 {
            if store.focusZone == .soundKnobs && !option {
                let specs = store.currentFocusableSpecs
                if digit - 1 < specs.count {
                    store.focusedKnobIndex = digit - 1
                    store.statusBanner = l10n.t("status.knobSelected", specs[digit - 1].name)
                    return true
                }
            }
            let stepIdx = option ? (digit - 1 + 8) : (digit - 1)
            store.focusedStepIndex = stepIdx
            store.handleStepButton(stepIdx)
            return true
        }

        guard let action = bindings.first(where: { $0.value == token })?.key else {
            return false
        }

        if event.isARepeat { return true }

        if let inst = action.padInstrument {
            heldActionsByKeyCode[event.keyCode] = action
            store.handlePadPress(inst,
                                 velocity: shift ? 1.0 : 0.84,
                                 forceAccent: shift,
                                 forceColor: option,
                                 silentSelect: ctrl)
            return true
        }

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
            heldActionsByKeyCode[event.keyCode] = action
            if shift {
                store.colorLocked.toggle()
                store.colorHeld = false
                store.statusBanner = l10n.t(store.colorLocked ? "status.colorLockOn" : "status.colorLockOff")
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
                store.statusBanner = l10n.t(poly ? "status.polyOn" : "status.polyOff")
            } else {
                store.toggleSwitchParameter(DSParamTouchStripMode, allowPLock: false)
                let roller = store.value(for: DSParamTouchStripMode) >= 0.5
                store.showDisplayText(roller ? "ROL" : "LOP")
                store.statusBanner = l10n.t(roller ? "status.rollerMode" : "status.looperMode")
            }
        case .strip1_4, .strip1_8, .strip1_16, .strip1_32:
            heldActionsByKeyCode[event.keyCode] = action
            if let segment = stripSegment(for: action) {
                engageStrip(segment, store: store)
            }
        case .holdLastStep:
            heldActionsByKeyCode[event.keyCode] = action
            store.lastStepHeld = true
            store.statusBanner = l10n.t("status.lastStepActive")
        case .toggleErase:
            if store.focusZone == .soundKnobs || store.focusZone == .globalGroove,
               let focusedPID = store.focusedParamID,
               (store.pLockEditingStep != nil || shift) {
                store.resetParameterToDefaultOrRemovePLock(focusedPID)
            } else {
                heldActionsByKeyCode[event.keyCode] = action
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
        guard let action = heldActionsByKeyCode.removeValue(forKey: event.keyCode) else { return false }
        release(action, store: store)
        return true
    }

    public func releaseHeldInputs(store: DrumSoupStore) {
        let actions = Array(heldActionsByKeyCode.values)
        heldActionsByKeyCode.removeAll()
        for action in actions {
            release(action, store: store)
        }
    }

    private func release(_ action: KeyboardAction, store: DrumSoupStore) {
        if let instrument = action.padInstrument {
            store.handlePadRelease(instrument)
            return
        }
        if let segment = stripSegment(for: action) {
            releaseStrip(segment, store: store)
            return
        }
        switch action {
        case .modeColor:
            if !store.colorLocked { store.colorHeld = false }
        case .holdLastStep:
            store.lastStepHeld = false
        case .toggleErase:
            store.bridge.setLiveEraseHeld(false)
        default:
            break
        }
    }

    private func stripSegment(for action: KeyboardAction) -> Int? {
        switch action {
        case .strip1_4:  return 1
        case .strip1_8:  return 2
        case .strip1_16: return 3
        case .strip1_32: return 4
        default:        return nil
        }
    }

    private func engageStrip(_ seg: Int, store: DrumSoupStore) {
        if store.activePLockStepIndex == nil {
            activeHeldStripSegments.insert(seg)
        }
        store.setTouchStripSegment(seg)
    }

    private func releaseStrip(_ seg: Int, store: DrumSoupStore) {
        guard activeHeldStripSegments.remove(seg) != nil else { return }
        let nextSeg = activeHeldStripSegments.max() ?? 0
        store.setParameter(DSParamTouchStripSeg, value: Float(nextSeg), allowPLock: false)
    }

    private func handleArrowKey(_ dir: String, shift: Bool, store: DrumSoupStore) -> Bool {
        let l10n = LocalizationManager.shared
        switch store.focusZone {
        case .soundKnobs, .globalGroove:
            let specs = store.currentFocusableSpecs
            guard !specs.isEmpty else { return true }
            if dir == "left" {
                store.focusedKnobIndex = (store.focusedKnobIndex - 1 + specs.count) % specs.count
                store.statusBanner = l10n.t("status.knobSelected", specs[store.focusedKnobIndex].name)
            } else if dir == "right" {
                store.focusedKnobIndex = (store.focusedKnobIndex + 1) % specs.count
                store.statusBanner = l10n.t("status.knobSelected", specs[store.focusedKnobIndex].name)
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
                let curShift = store.patternSnapshot.tracks[track].steps[absStep].shiftTiming
                let nextShift = max(-50, min(50, curShift + (dir == "right" ? 5 : -5)))
                store.bridge.setStepShiftTiming(nextShift, forTrack: track, step: absStep)
                store.refreshSnapshots()
                store.showDisplayText("\(nextShift >= 0 ? "+" : "")\(nextShift)")
                store.statusBanner = l10n.t("status.shiftTiming", absStep + 1, nextShift)
            } else if dir == "left" {
                store.focusedStepIndex = (store.focusedStepIndex + 15) % 16
            } else if dir == "right" {
                store.focusedStepIndex = (store.focusedStepIndex + 1) % 16
            } else if dir == "up" {
                let st = store.patternSnapshot.tracks[track].steps[absStep]
                if !st.active {
                    store.bridge.setStepActive(true, accent: false, forTrack: track, step: absStep)
                } else {
                    store.bridge.setStepActive(true, accent: true, forTrack: track, step: absStep)
                }
                store.refreshSnapshots()
            } else if dir == "down" {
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
