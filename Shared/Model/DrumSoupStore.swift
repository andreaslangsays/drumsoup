import Foundation
import Combine
import AudioToolbox
import SwiftUI

public enum DrumSoupMode: String, CaseIterable, Equatable {
    case step = "Step"
    case accent = "Accnt"
    case pattern = "Ptrn"
    case bank = "Bank"
    case song = "Song"
}

public enum KeyboardFocusZone: String, CaseIterable, Equatable {
    case soundKnobs = "focus.soundKnobs"
    case stepBar = "focus.stepBar"
    case globalGroove = "focus.globalGroove"

    @MainActor
    public func localizedName(_ manager: LocalizationManager? = nil) -> String {
        let l10n = manager ?? .shared
        return l10n.t(rawValue)
    }
}

public enum CopyEraseSubMode: Equatable {
    case none
    case eraseSelectTarget
    case eraseSelectBank
    case eraseSelectPattern
    case eraseSelectSong
    case copySelectSource
    case copyTrackSelectDest(srcBank: Int, srcPattern: Int, srcTrack: Int)
    case copyPatternSelectDest(srcBank: Int, srcPattern: Int)
    case copyBankSelectDest(srcBank: Int)
}

/// High-frequency (30fps) visual telemetry isolated from DrumSoupStore so buttons, knobs,
/// and the main layout NEVER re-render on audio meter or pad flash ticks!
@MainActor
public final class DrumSoupTelemetry: ObservableObject {
    @Published public var isPlaying: Bool = false
    @Published public var currentMasterStep: Int = 0
    @Published public var currentTrackSteps: [Int] = Array(repeating: 0, count: Int(DSInstrumentCount.rawValue))
    @Published public var currentSongStep: Int = 0
    @Published public var peakMeterMix: Float = 0.0
    @Published public var padFlashLevels: [Double] = Array(repeating: 0.0, count: Int(DSInstrumentCount.rawValue))
}

@MainActor
public protocol DrumSoupEditorBackend: AnyObject {
    var bridge: DrumSoupEngineBridge { get }
    var parameterTree: AUParameterTree? { get }
}

@MainActor
public final class DrumSoupStore: ObservableObject {

    public let backend: any DrumSoupEditorBackend
    public let isRunningStandalone: Bool
    public let telemetry = DrumSoupTelemetry()
    public var bridge: DrumSoupEngineBridge { backend.bridge }
    public var parameterTree: AUParameterTree? { backend.parameterTree }
    public var externalParameterChange: ((DrumSoupParamID, Float) -> Void)?
    public var externalBeginParameterGesture: ((DrumSoupParamID) -> Void)?
    public var externalEndParameterGesture: ((DrumSoupParamID) -> Void)?
    private var activeParameterGestures: Set<DrumSoupParamID> = []

    public func beginParameterGesture(_ pid: DrumSoupParamID) {
        guard activePLockStepIndex == nil || !canPLockParameter(pid),
              activeParameterGestures.insert(pid).inserted else { return }
        externalBeginParameterGesture?(pid)
        parameterTree?.parameter(withAddress: pid.rawValue)?.setValue(
            value(for: pid), originator: paramObserverToken, atHostTime: 0, eventType: .touch)
    }

    public func endParameterGesture(_ pid: DrumSoupParamID) {
        guard activeParameterGestures.remove(pid) != nil else { return }
        externalEndParameterGesture?(pid)
        parameterTree?.parameter(withAddress: pid.rawValue)?.setValue(
            value(for: pid), originator: paramObserverToken, atHostTime: 0, eventType: .release)
    }

    // Live parameter values mirrored from AUParameterTree
    @Published public var paramValues: [DrumSoupParamID: Float] = [:]

    // Mode & Hardware State
    @Published public var mode: DrumSoupMode = .step
    @Published public var selectedTrack: DrumSoupInstrumentID = DSInstrumentKick
    @Published public var shiftHeld: Bool = false
    @Published public var colorHeld: Bool = false
    @Published public var colorLocked: Bool = false
    @Published public var muteModeActive: Bool = false
    @Published public var soloModeActive: Bool = false
    @Published public var lastStepHeld: Bool = false
    @Published public var saveHeld: Bool = false
    @Published public var copyEraseMode: CopyEraseSubMode = .none

    // Step Groups (1..16 = 0, 17..32 = 1, 33..48 = 2, 49..64 = 3)
    @Published public var currentStepGroup: Int = 0
    @Published public var patternFollow: Bool = true

    // Parameter Lock Editing State
    @Published public var pLockEditingStep: Int? = nil
    @Published public var heldStepForEdit: Int? = nil

    // Keyboard Focus Navigation State
    @Published public var focusZone: KeyboardFocusZone = .soundKnobs
    @Published public var focusedKnobIndex: Int = 0
    @Published public var focusedStepIndex: Int = 0
    @Published public var keyboardCaptureEnabled: Bool = true
    @Published public var statusBanner: String = ""

    // Current-Track Swing/Random UI toggles
    @Published public var swingCurrentTrackMode: Bool = false
    @Published public var randomCurrentTrackMode: Bool = false

    // Song Recording State
    @Published public var songRecording: Bool = false
    @Published public var currentSongEntries: [(bank: Int, pattern: Int)] = []

    // Low-frequency state (only changes on user action or pattern transition!)
    @Published public var isPlaying: Bool = false
    @Published public var isRecording: Bool = false
    @Published public var activeBank: Int = 0
    @Published public var activePattern: Int = 0
    @Published public var pendingBank: Int = -1
    @Published public var pendingPattern: Int = -1
    @Published public var activeSong: Int = 0

    // Snapshot of current pattern & device settings
    @Published public var patternSnapshot: DrumSoupPatternSnapshot
    @Published public var settingsSnapshot: DrumSoupDeviceSettingsSnapshot

    // Temporary display override (e.g. Swing, Random, Shift Timing, Decimal BPM)
    @Published public var displayOverrideText: String? = nil
    private var displayOverrideClearTime: Date = .distantPast

    private var paramObserverToken: AUParameterObserverToken?
    private var observedParameterTree: AUParameterTree?
    private var telemetryTimer: Timer?
    private var lastProjectRevision: UInt64 = 0
    private var lastParameterProjectRevision: UInt64 = 0
    private var lastFlashCounters: [UInt32] = Array(repeating: 0, count: Int(DSInstrumentCount.rawValue))
    private var tapTimes: [Date] = []
    private var lastStopTimes: [Date] = []

    public init(backend: any DrumSoupEditorBackend, standalone: Bool = false) {
        self.backend = backend
        self.isRunningStandalone = standalone
        self.editUndoManager.levelsOfUndo = 8
        self.patternSnapshot = backend.bridge.snapshotCurrentPattern()
        self.settingsSnapshot = backend.bridge.deviceSettings()

        refreshParameterValues()

        if let tree = backend.parameterTree {
            self.observedParameterTree = tree
            self.paramObserverToken = tree.token(byAddingParameterObserver: { [weak self] address, value in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    let pid = DrumSoupParamID(rawValue: address)
                    if abs((self.paramValues[pid] ?? -999) - value) > 0.0005 {
                        self.paramValues[pid] = value
                    }
                    if pid == DSParamActiveBank || pid == DSParamActivePattern || pid == DSParamPolyrhythmOn {
                        self.refreshSnapshots()
                    }
                }
            })
        }

        self.refreshSnapshots()
        self.startTelemetryTimer()
        let l10n = LocalizationManager.shared
        self.statusBanner = l10n.t("footer.ready", "A", l10n.activeLocaleCode == "de" ? "Ö" : ";", l10n.activeLocaleCode == "de" ? "Ä" : "'")
    }

    deinit {
        telemetryTimer?.invalidate()
        if let token = paramObserverToken {
            observedParameterTree?.removeParameterObserver(token)
        }
    }

    private func startTelemetryTimer() {
        // 45 Hz smooth visual telemetry scheduled on .common RunLoop mode so step playhead,
        // pad flashes, and OLED visualizer NEVER freeze while dragging knobs or pressing buttons!
        let timer = Timer(timeInterval: 1.0 / 45.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pollTelemetry()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        telemetryTimer = timer
    }

    private func pollTelemetry() {
        let playing = bridge.isPlaying()
        if telemetry.isPlaying != playing { telemetry.isPlaying = playing }
        if isPlaying != playing { isPlaying = playing }

        let rec = bridge.isRecording()
        if isRecording != rec { isRecording = rec }

        let masterStep = Int(bridge.currentMasterStep())
        if telemetry.currentMasterStep != masterStep {
            telemetry.currentMasterStep = masterStep
            if patternFollow && playing {
                let group = max(0, min(3, masterStep / 16))
                if currentStepGroup != group {
                    currentStepGroup = group
                }
            }
        }

        var nextTrackSteps = telemetry.currentTrackSteps
        var trackStepsChanged = false
        var nextFlashes = telemetry.padFlashLevels
        var flashesChanged = false

        for i in 0..<Int(DSInstrumentCount.rawValue) {
            let ts = Int(bridge.currentTrackStep(i))
            if nextTrackSteps[i] != ts {
                nextTrackSteps[i] = ts
                trackStepsChanged = true
            }
            let cnt = bridge.padFlashCounter(i)
            if cnt != lastFlashCounters[i] {
                lastFlashCounters[i] = cnt
                nextFlashes[i] = 1.0
                flashesChanged = true
            } else if nextFlashes[i] > 0.02 {
                nextFlashes[i] *= 0.84
                flashesChanged = true
            } else if nextFlashes[i] != 0.0 {
                nextFlashes[i] = 0.0
                flashesChanged = true
            }
        }
        if trackStepsChanged { telemetry.currentTrackSteps = nextTrackSteps }
        if flashesChanged { telemetry.padFlashLevels = nextFlashes }

        let revision = bridge.projectRevision()
        // Document recall updates the engine without sending AU parameter events.
        if revision != lastParameterProjectRevision {
            refreshParameterValues()
        }
        if revision != lastProjectRevision {
            refreshSnapshots()
        }
        let b = Int(bridge.activeBank())
        let p = Int(bridge.activePattern())
        let pb = Int(bridge.pendingBank())
        let pp = Int(bridge.pendingPattern())
        if b != activeBank || p != activePattern {
            activeBank = b
            activePattern = p
            refreshSnapshots()
        }
        if pb != pendingBank { pendingBank = pb }
        if pp != pendingPattern { pendingPattern = pp }

        let s = Int(bridge.activeSong())
        let ss = Int(bridge.currentSongStep())
        if s != activeSong { activeSong = s; reloadCurrentSongEntries() }
        if telemetry.currentSongStep != ss { telemetry.currentSongStep = ss }

        if parameterTree == nil {
            for spec in DrumSoupParameterCatalog.allSpecs {
                let value = bridge.getParameter(spec.id)
                if abs((paramValues[spec.id] ?? value) - value) > 0.0005 {
                    paramValues[spec.id] = value
                }
            }
        }
        let hostBPM = bridge.hostTempo()
        let liveBPM = hostBPM > 0 ? Float(hostBPM) : bridge.getParameter(DSParamTempoBPM)
        if abs((paramValues[DSParamTempoBPM] ?? 120) - liveBPM) > 0.05 {
            paramValues[DSParamTempoBPM] = liveBPM
        }

        let peak = bridge.peakMeterMix()
        let clampedPeak: Float = peak < 0.004 ? 0.0 : peak
        if abs(telemetry.peakMeterMix - clampedPeak) > 0.008 {
            telemetry.peakMeterMix = clampedPeak
        }

        if displayOverrideText != nil && Date() > displayOverrideClearTime {
            displayOverrideText = nil
        }
    }

    public func refreshSnapshots() {
        lastProjectRevision = bridge.projectRevision()
        patternSnapshot = bridge.snapshotCurrentPattern()
        settingsSnapshot = bridge.deviceSettings()
        activeBank = Int(bridge.activeBank())
        activePattern = Int(bridge.activePattern())
        activeSong = Int(bridge.activeSong())
        reloadCurrentSongEntries()

        let trackIdx = Int(selectedTrack.rawValue)
        if trackIdx < patternSnapshot.tracks.count {
            let tr = patternSnapshot.tracks[trackIdx]
            swingCurrentTrackMode = tr.swingCurrentTrack
            randomCurrentTrackMode = tr.randomCurrentTrack
        }
    }

    public func reloadCurrentSongEntries() {
        let raw = bridge.entries(forSong: activeSong)
        currentSongEntries = raw.map { dict in
            (bank: dict["bank"]?.intValue ?? 0, pattern: dict["pattern"]?.intValue ?? 0)
        }
    }

    public func showDisplayText(_ text: String, duration: TimeInterval = 1.2) {
        displayOverrideText = text
        displayOverrideClearTime = Date().addingTimeInterval(duration)
    }

    // MARK: - Parameter Access (DAW Automation + Internal Step Parameter Locks!)

    public var activePLockStepIndex: Int? {
        if let held = heldStepForEdit { return held }
        return pLockEditingStep
    }

    public func value(for pid: DrumSoupParamID) -> Float {
        if let stepIdx = activePLockStepIndex,
           let locked = pLockValue(for: pid, track: Int(selectedTrack.rawValue), step: stepIdx) {
            return locked
        }
        return paramValues[pid] ?? bridge.getParameter(pid)
    }

    public func isPLocked(_ pid: DrumSoupParamID) -> Bool {
        guard let stepIdx = activePLockStepIndex else { return false }
        return pLockValue(for: pid, track: Int(selectedTrack.rawValue), step: stepIdx) != nil
    }

    public func pLockValue(for pid: DrumSoupParamID, track: Int, step: Int) -> Float? {
        guard track >= 0 && track < patternSnapshot.tracks.count else { return nil }
        let steps = patternSnapshot.tracks[track].steps
        guard step >= 0 && step < steps.count else { return nil }
        return steps[step].plocks[NSNumber(value: pid.rawValue)]?.floatValue
    }

    public func setParameter(_ pid: DrumSoupParamID, value rawValue: Float, allowPLock: Bool = true) {
        let spec = DrumSoupParameterCatalog.specByID[pid]
        let clamped = spec.map { max($0.min, min($0.max, rawValue)) } ?? rawValue

        if allowPLock, let stepIdx = activePLockStepIndex, canPLockParameter(pid) {
            let track = Int(selectedTrack.rawValue)
            bridge.setStepPLockParam(pid, value: clamped, forTrack: track, step: stepIdx)
            refreshSnapshots()
            showDisplayText("P-L \(Int(round(clamped * 100)))")
            statusBanner = LocalizationManager.shared.t("status.plockSet", spec?.name ?? "Param", DrumSoupParameterCatalog.instrumentNames[track], stepIdx + 1)
            return
        }

        let isolatedGesture = !activeParameterGestures.contains(pid)
        if isolatedGesture { beginParameterGesture(pid) }
        defer { if isolatedGesture { endParameterGesture(pid) } }
        paramValues[pid] = clamped
        externalParameterChange?(pid, clamped)
        bridge.setParameter(pid, value: clamped)
        parameterTree?.parameter(withAddress: pid.rawValue)?.setValue(clamped, originator: paramObserverToken)
    }

    public func toggleSwitchParameter(_ pid: DrumSoupParamID, allowPLock: Bool = true) {
        let cur = value(for: pid)
        setParameter(pid, value: cur >= 0.5 ? 0.0 : 1.0, allowPLock: allowPLock)
    }

    public func resetParameterToDefaultOrRemovePLock(_ pid: DrumSoupParamID) {
        if let stepIdx = activePLockStepIndex, isPLocked(pid) {
            bridge.removeStepPLockParam(pid, forTrack: Int(selectedTrack.rawValue), step: stepIdx)
            refreshSnapshots()
            statusBanner = LocalizationManager.shared.t("status.plockRemoved", stepIdx + 1)
            return
        }
        let def = DrumSoupEngineBridge.defaultValue(forParameter: pid)
        setParameter(pid, value: def, allowPLock: false)
    }

    private func canPLockParameter(_ pid: DrumSoupParamID) -> Bool {
        pid.rawValue <= DSParamMasterDistortionOn.rawValue
    }

    // MARK: - Transport & Tap Tempo

    public func togglePlayPause() {
        let l10n = LocalizationManager.shared
        if isPlaying {
            bridge.setPlaying(false)
            isPlaying = false
            telemetry.isPlaying = false
            statusBanner = l10n.t("status.paused")
        } else {
            if settingsSnapshot.syncMode == DSSyncHost && isRunningStandalone {
                settingsSnapshot.syncMode = DSSyncInternal
                bridge.applyDeviceSettings(settingsSnapshot)
            }
            bridge.setPlaying(true)
            isPlaying = true
            telemetry.isPlaying = true
            statusBanner = l10n.t("status.playing", bankLetter(activeBank), activePattern + 1)
        }
    }

    public func pressStop() {
        let now = Date()
        lastStopTimes.append(now)
        lastStopTimes = lastStopTimes.filter { now.timeIntervalSince($0) < 0.7 }
        if lastStopTimes.count >= 3 {
            bridge.allNotesOff()
            lastStopTimes.removeAll()
            showDisplayText("OFF")
            statusBanner = LocalizationManager.shared.t("status.allNotesOff")
        }
        bridge.stop()
        isPlaying = false
        telemetry.isPlaying = false
        isRecording = false
        songRecording = false
    }

    public func pressRecord() {
        let l10n = LocalizationManager.shared
        if shiftHeld {
            settingsSnapshot.unquantizedRecord.toggle()
            bridge.applyDeviceSettings(settingsSnapshot)
            showDisplayText(settingsSnapshot.unquantizedRecord ? "UNQ" : "QNT")
            statusBanner = l10n.t(settingsSnapshot.unquantizedRecord ? "status.unquantOn" : "status.quantOn")
            return
        }
        if mode == .song {
            songRecording.toggle()
            if songRecording {
                bridge.eraseSong(activeSong)
                currentSongEntries = []
                statusBanner = l10n.t("status.songRecStart", activeSong + 1)
            } else {
                statusBanner = l10n.t("status.songRecStop", activeSong + 1, currentSongEntries.count)
            }
            return
        }
        let next = !isRecording
        bridge.setRecording(next)
        isRecording = next
        statusBanner = l10n.t(next ? "status.recArmed" : "status.recStopped")
    }

    public func tapTempo() {
        let now = Date()
        if let last = tapTimes.last, now.timeIntervalSince(last) > 2.5 {
            tapTimes.removeAll()
        }
        tapTimes.append(now)
        if tapTimes.count > 4 { tapTimes.removeFirst() }
        if tapTimes.count >= 2 {
            var sum = 0.0
            for i in 1..<tapTimes.count {
                sum += tapTimes[i].timeIntervalSince(tapTimes[i - 1])
            }
            let avg = sum / Double(tapTimes.count - 1)
            if avg > 0.15 {
                let bpm = max(30.0, min(300.0, 60.0 / avg))
                setParameter(DSParamTempoBPM, value: Float(round(bpm)), allowPLock: false)
                showDisplayText("\(Int(round(bpm)))")
            }
        }
    }

    // MARK: - Pad & Track Interactions

    public var isColorModeActive: Bool {
        colorHeld || colorLocked
    }

    public func selectTrack(_ inst: DrumSoupInstrumentID, silent: Bool = false) {
        if selectedTrack != inst {
            selectedTrack = inst
            focusedKnobIndex = 0
            let trackIdx = Int(inst.rawValue)
            if trackIdx < patternSnapshot.tracks.count {
                swingCurrentTrackMode = patternSnapshot.tracks[trackIdx].swingCurrentTrack
                randomCurrentTrackMode = patternSnapshot.tracks[trackIdx].randomCurrentTrack
            }
        }
        if !silent {
            statusBanner = LocalizationManager.shared.t("status.trackSelected", DrumSoupParameterCatalog.instrumentNames[Int(inst.rawValue)])
        }
    }

    public func handlePadPress(_ inst: DrumSoupInstrumentID, velocity: Float = 0.85,
                               forceAccent: Bool = false, forceColor: Bool = false,
                               silentSelect: Bool = false) {
        let l10n = LocalizationManager.shared
        let idx = Int(inst.rawValue)

        switch copyEraseMode {
        case .eraseSelectTarget:
            performUndoableEdit(l10n.t("status.trackErased", DrumSoupParameterCatalog.instrumentNames[idx])) { bridge.eraseTrack(idx) }
            copyEraseMode = .none
            refreshSnapshots()
            statusBanner = l10n.t("status.trackErased", DrumSoupParameterCatalog.instrumentNames[idx])
            return
        case .copySelectSource:
            copyEraseMode = .copyTrackSelectDest(srcBank: activeBank, srcPattern: activePattern, srcTrack: idx)
            statusBanner = l10n.t("status.copyTrackSource", DrumSoupParameterCatalog.instrumentNames[idx])
            return
        case .copyTrackSelectDest(let sb, let sp, let st):
            performUndoableEdit(l10n.t("top.copy")) { bridge.copyTrack(fromBank: sb, pattern: sp, track: st, toBank: activeBank, pattern: activePattern, track: idx) }
            copyEraseMode = .none
            refreshSnapshots()
            statusBanner = l10n.t("status.copyTrackDone", DrumSoupParameterCatalog.instrumentNames[idx])
            return
        default:
            break
        }

        if muteModeActive {
            let mutePID = DrumSoupParamID(rawValue: DSParamMuteKick.rawValue + UInt64(idx))
            toggleSwitchParameter(mutePID, allowPLock: false)
            return
        }
        if soloModeActive {
            let soloPID = DrumSoupParamID(rawValue: DSParamSoloKick.rawValue + UInt64(idx))
            toggleSwitchParameter(soloPID, allowPLock: false)
            return
        }

        if isColorModeActive {
            if let colorPID = colorParamID(for: inst) {
                toggleSwitchParameter(colorPID, allowPLock: false)
                statusBanner = l10n.t("status.colorToggled", DrumSoupParameterCatalog.instrumentNames[idx])
            }
            return
        }

        if silentSelect || shiftHeld {
            selectTrack(inst, silent: false)
            return
        }

        selectTrack(inst, silent: true)
        bridge.setPad(idx, held: true)
        bridge.triggerPad(idx, velocity: velocity, forceAccent: forceAccent, forceColor: forceColor, recordIfArmed: true)
        // Immediate visual flash without waiting for next timer tick!
        var fl = telemetry.padFlashLevels
        fl[idx] = 1.0
        telemetry.padFlashLevels = fl
        if isRecording {
            refreshSnapshots()
        }
    }

    public func handlePadRelease(_ inst: DrumSoupInstrumentID) {
        bridge.setPad(Int(inst.rawValue), held: false)
    }

    public func colorParamID(for inst: DrumSoupInstrumentID) -> DrumSoupParamID? {
        switch inst {
        case DSInstrumentKick:      return DSParamKickColor
        case DSInstrumentSnare1:    return DSParamSnare1Color
        case DSInstrumentSnare2:    return DSParamSnare2Color
        case DSInstrumentTomHi:     return DSParamTomHiColor
        case DSInstrumentTomLow:    return DSParamTomLowColor
        case DSInstrumentCymbal:    return DSParamCymColor
        case DSInstrumentCowbell:   return DSParamCowColor
        case DSInstrumentClosedHat: return DSParamClosedHatColor
        case DSInstrumentOpenHat:   return DSParamOpenHatColor
        case DSInstrumentFM:        return DSParamFMColor
        default:                    return nil
        }
    }

    // MARK: - Step Button Press (1..16)

    public func handleStepButton(_ index0To15: Int) {
        guard index0To15 >= 0 && index0To15 < 16 else { return }
        let l10n = LocalizationManager.shared
        let absStep = currentStepGroup * 16 + index0To15

        if shiftHeld {
            switch index0To15 {
            case 0: bridge.setTimeDivision(DSTimeDiv1_8);   showDisplayText("1/8");  refreshSnapshots()
            case 1: bridge.setTimeDivision(DSTimeDiv1_8T);  showDisplayText("1/8T"); refreshSnapshots()
            case 2: bridge.setTimeDivision(DSTimeDiv1_16);  showDisplayText("1/16"); refreshSnapshots()
            case 3: bridge.setTimeDivision(DSTimeDiv1_16T); showDisplayText("16T");  refreshSnapshots()
            case 4: bridge.setTimeDivision(DSTimeDiv1_32);  showDisplayText("1/32"); refreshSnapshots()
            case 8:
                toggleSwitchParameter(DSParamTouchStripMode, allowPLock: false)
                let roller = value(for: DSParamTouchStripMode) >= 0.5
                showDisplayText(roller ? "ROL" : "LOP")
                statusBanner = l10n.t(roller ? "status.rollerMode" : "status.looperMode")
            case 13:
                settingsSnapshot.waitToLoadPattern.toggle()
                bridge.applyDeviceSettings(settingsSnapshot)
                showDisplayText(settingsSnapshot.waitToLoadPattern ? "END" : "NOW")
                statusBanner = l10n.t(settingsSnapshot.waitToLoadPattern ? "status.atEndOn" : "status.atEndOff")
            case 14:
                settingsSnapshot.globalBPM.toggle()
                bridge.applyDeviceSettings(settingsSnapshot)
                showDisplayText(settingsSnapshot.globalBPM ? "GLB" : "PTN")
                statusBanner = l10n.t(settingsSnapshot.globalBPM ? "status.globalBpmOn" : "status.globalBpmOff")
            case 15:
                toggleSwitchParameter(DSParamPolyrhythmOn, allowPLock: false)
                let poly = value(for: DSParamPolyrhythmOn) >= 0.5
                showDisplayText(poly ? "PLY" : "STD")
                refreshSnapshots()
                statusBanner = l10n.t(poly ? "status.polyOn" : "status.polyOff")
            default:
                break
            }
            return
        }

        if lastStepHeld {
            let newLen = absStep + 1
            bridge.setPatternLength(newLen, forTrack: Int(selectedTrack.rawValue))
            lastStepHeld = false
            refreshSnapshots()
            showDisplayText("L\(newLen)")
            statusBanner = patternSnapshot.polyrhythm
                ? l10n.t("status.trackLength", DrumSoupParameterCatalog.instrumentNames[Int(selectedTrack.rawValue)], newLen)
                : l10n.t("status.patternLength", newLen)
            return
        }

        switch copyEraseMode {
        case .eraseSelectBank:
            if index0To15 < 4 {
                performUndoableEdit(l10n.t("top.erase")) { bridge.eraseBank(index0To15) }
                copyEraseMode = .none
                refreshSnapshots()
                statusBanner = l10n.t("status.bankErased", bankLetter(index0To15))
            }
            return
        case .eraseSelectPattern:
            performUndoableEdit(l10n.t("top.erase")) { bridge.erasePattern(inBank: activeBank, pattern: index0To15) }
            copyEraseMode = .none
            refreshSnapshots()
            statusBanner = l10n.t("status.patternErased", bankLetter(activeBank), index0To15 + 1)
            return
        case .eraseSelectSong:
            performUndoableEdit(l10n.t("top.erase")) { bridge.eraseSong(index0To15) }
            copyEraseMode = .none
            reloadCurrentSongEntries()
            statusBanner = l10n.t("status.songErased", index0To15 + 1)
            return
        case .copyBankSelectDest(let srcBank):
            if index0To15 < 4 {
                performUndoableEdit(l10n.t("top.copy")) { bridge.copyBank(srcBank, toBank: index0To15) }
                copyEraseMode = .none
                refreshSnapshots()
                statusBanner = l10n.t("status.bankCopied", bankLetter(srcBank), bankLetter(index0To15))
            }
            return
        case .copyPatternSelectDest(let srcBank, let srcPattern):
            bridge.copyPattern(fromBank: srcBank, pattern: srcPattern, toBank: activeBank, pattern: index0To15)
            copyEraseMode = .none
            refreshSnapshots()
            statusBanner = l10n.t("status.patternCopied", bankLetter(srcBank), srcPattern + 1, bankLetter(activeBank), index0To15 + 1)
            return
        default:
            break
        }

        if isColorModeActive {
            let track = Int(selectedTrack.rawValue)
            let curColor = patternSnapshot.tracks[track].steps[absStep].color
            bridge.setStepColor(!curColor, forTrack: track, step: absStep)
            refreshSnapshots()
            return
        }

        switch mode {
        case .bank:
            if index0To15 < 4 {
                setParameter(DSParamActiveBank, value: Float(index0To15), allowPLock: false)
                showDisplayText("B-\(bankLetter(index0To15))")
                refreshSnapshots()
            }
        case .pattern:
            if songRecording {
                var entries = currentSongEntries
                if entries.count < 16 {
                    entries.append((bank: activeBank, pattern: index0To15))
                    let dicts = entries.map { ["bank": NSNumber(value: $0.bank), "pattern": NSNumber(value: $0.pattern)] }
                    bridge.setEntries(dicts, forSong: activeSong)
                    reloadCurrentSongEntries()
                    statusBanner = l10n.t("status.songEntryAdded", activeSong + 1, bankLetter(activeBank), index0To15 + 1, entries.count)
                }
            } else {
                setParameter(DSParamActivePattern, value: Float(index0To15), allowPLock: false)
                showDisplayText("\(bankLetter(activeBank))\(index0To15 + 1)")
                refreshSnapshots()
            }
        case .song:
            setParameter(DSParamActiveSong, value: Float(index0To15), allowPLock: false)
            setParameter(DSParamSongModeOn, value: 1.0, allowPLock: false)
            reloadCurrentSongEntries()
            showDisplayText("S\(index0To15 + 1)")
            statusBanner = l10n.t("status.songSelected", index0To15 + 1, currentSongEntries.count)
        case .step:
            let track = Int(selectedTrack.rawValue)
            let st = patternSnapshot.tracks[track].steps[absStep]
            if !st.active {
                bridge.setStepActive(true, accent: false, forTrack: track, step: absStep)
            } else if st.accent {
                bridge.setStepActive(true, accent: false, forTrack: track, step: absStep)
            } else {
                bridge.setStepActive(false, accent: false, forTrack: track, step: absStep)
            }
            focusedStepIndex = index0To15
            refreshSnapshots()
        case .accent:
            let track = Int(selectedTrack.rawValue)
            let st = patternSnapshot.tracks[track].steps[absStep]
            if !st.active || !st.accent {
                bridge.setStepActive(true, accent: true, forTrack: track, step: absStep)
            } else {
                bridge.setStepActive(false, accent: false, forTrack: track, step: absStep)
            }
            focusedStepIndex = index0To15
            refreshSnapshots()
        }
    }

    // MARK: - Mode / Save / Revert / Erase / Copy / Step Groups

    public func pressModeButton(_ target: DrumSoupMode) {
        let l10n = LocalizationManager.shared
        if saveHeld {
            switch target {
            case .pattern:
                bridge.saveCurrentPattern()
                showDisplayText("SAV")
                statusBanner = l10n.t("status.patternSaved", bankLetter(activeBank), activePattern + 1)
            case .bank:
                bridge.saveCurrentBank()
                showDisplayText("SAV")
                statusBanner = l10n.t("status.bankSaved", bankLetter(activeBank))
            case .song:
                bridge.saveSongs()
                showDisplayText("SAV")
                statusBanner = l10n.t("status.songsSaved")
            default: break
            }
            saveHeld = false
            return
        }

        if shiftHeld {
            switch target {
            case .pattern:
                performUndoableEdit(l10n.t("status.patternReverted")) { bridge.revertCurrentPattern() }
                refreshSnapshots()
                showDisplayText("REV")
                statusBanner = l10n.t("status.patternReverted")
            case .bank:
                performUndoableEdit(l10n.t("status.bankReverted")) { bridge.revertCurrentBank() }
                refreshSnapshots()
                showDisplayText("REV")
                statusBanner = l10n.t("status.bankReverted")
            case .song:
                performUndoableEdit(l10n.t("status.songsReverted")) { bridge.revertSongs() }
                reloadCurrentSongEntries()
                showDisplayText("REV")
                statusBanner = l10n.t("status.songsReverted")
            default: break
            }
            return
        }

        if copyEraseMode == .eraseSelectTarget {
            switch target {
            case .bank:    copyEraseMode = .eraseSelectBank; statusBanner = l10n.t("status.eraseBankPrompt"); return
            case .pattern: copyEraseMode = .eraseSelectPattern; statusBanner = l10n.t("status.erasePatternPrompt"); return
            case .song:    copyEraseMode = .eraseSelectSong; statusBanner = l10n.t("status.eraseSongPrompt"); return
            default: break
            }
        } else if copyEraseMode == .copySelectSource {
            switch target {
            case .bank:    copyEraseMode = .copyBankSelectDest(srcBank: activeBank); statusBanner = l10n.t("status.copyBankPrompt", bankLetter(activeBank)); return
            case .pattern: copyEraseMode = .copyPatternSelectDest(srcBank: activeBank, srcPattern: activePattern); statusBanner = l10n.t("status.copyPatternPrompt", bankLetter(activeBank), activePattern + 1); return
            default: break
            }
        }

        mode = target
        if target == .song {
            setParameter(DSParamSongModeOn, value: 1.0, allowPLock: false)
        } else if target == .pattern || target == .step || target == .accent {
            if value(for: DSParamSongModeOn) >= 0.5 && !songRecording {
                setParameter(DSParamSongModeOn, value: 0.0, allowPLock: false)
            }
        }
        statusBanner = l10n.t("status.modeChanged", target.rawValue)
    }

    public func pressMuteButton() {
        let l10n = LocalizationManager.shared
        if shiftHeld {
            for i in 0..<Int(DSInstrumentCount.rawValue) {
                let pid = DrumSoupParamID(rawValue: DSParamMuteKick.rawValue + UInt64(i))
                setParameter(pid, value: 0.0, allowPLock: false)
            }
            muteModeActive = false
            statusBanner = l10n.t("status.muteCleared")
            return
        }
        muteModeActive.toggle()
        if muteModeActive { soloModeActive = false }
        statusBanner = l10n.t(muteModeActive ? "status.muteOn" : "status.muteOff")
    }

    public func pressSoloButton() {
        let l10n = LocalizationManager.shared
        if shiftHeld {
            for i in 0..<Int(DSInstrumentCount.rawValue) {
                let pid = DrumSoupParamID(rawValue: DSParamSoloKick.rawValue + UInt64(i))
                setParameter(pid, value: 0.0, allowPLock: false)
            }
            soloModeActive = false
            statusBanner = l10n.t("status.soloCleared")
            return
        }
        soloModeActive.toggle()
        if soloModeActive { muteModeActive = false }
        statusBanner = l10n.t(soloModeActive ? "status.soloOn" : "status.soloOff")
    }

    public func pressColorButton() {
        let l10n = LocalizationManager.shared
        if shiftHeld {
            colorLocked.toggle()
            colorHeld = false
            statusBanner = l10n.t(colorLocked ? "status.colorLockOn" : "status.colorLockOff")
        } else if colorLocked {
            colorLocked = false
            statusBanner = l10n.t("status.colorLockOff")
        } else {
            colorHeld.toggle()
            statusBanner = l10n.t(colorHeld ? "status.colorModeOn" : "status.colorModeOff")
        }
    }

    public func pressEraseButton() {
        let l10n = LocalizationManager.shared
        if copyEraseMode != .none {
            copyEraseMode = .none
            statusBanner = l10n.t("status.eraseCancelled")
        } else {
            copyEraseMode = .eraseSelectTarget
            statusBanner = l10n.t("status.erasePrompt")
        }
    }

    public func pressCopyButton() {
        let l10n = LocalizationManager.shared
        if copyEraseMode != .none {
            copyEraseMode = .none
            statusBanner = l10n.t("status.copyCancelled")
        } else {
            copyEraseMode = .copySelectSource
            statusBanner = l10n.t("status.copyPrompt")
        }
    }

    public func stepGroupPrev() {
        if shiftHeld {
            let newLen = max(16, patternSnapshot.length - 16)
            bridge.setPatternLength(newLen, forTrack: Int(selectedTrack.rawValue))
            refreshSnapshots()
            showDisplayText("L\(newLen)")
            return
        }
        patternFollow = false
        currentStepGroup = max(0, currentStepGroup - 1)
    }

    public func stepGroupNext() {
        if shiftHeld {
            bridge.extendCurrentPattern()
            refreshSnapshots()
            showDisplayText("L\(patternSnapshot.length)")
            statusBanner = LocalizationManager.shared.t("status.patternExtended", patternSnapshot.length)
            return
        }
        if !lastStepHeld {
            patternFollow = false
        }
        currentStepGroup = min(3, currentStepGroup + 1)
    }

    public func togglePatternFollow() {
        patternFollow.toggle()
        statusBanner = LocalizationManager.shared.t(patternFollow ? "status.followOn" : "status.followOff")
    }

    // MARK: - Touch Strip

    public func setTouchStripSegment(_ segment: Int) {
        if let stepIdx = activePLockStepIndex, segment >= 1 && segment <= 4 {
            bridge.setStepRepeat(segment, forTrack: Int(selectedTrack.rawValue), step: stepIdx)
            refreshSnapshots()
            showDisplayText("R-\(segment)")
            statusBanner = LocalizationManager.shared.t("status.stepRepeatSet", stepIdx + 1, segment)
            return
        }
        setParameter(DSParamTouchStripSeg, value: Float(segment), allowPLock: false)
    }

    // MARK: - Swing / Shift Timing / Random

    public func setSwingValue(_ val: Float) {
        let clamped = max(50.0, min(75.0, val))
        if let stepIdx = activePLockStepIndex {
            let shiftPct = Int(round(((clamped - 50.0) / 25.0) * 100.0 - 50.0))
            bridge.setStepShiftTiming(shiftPct, forTrack: Int(selectedTrack.rawValue), step: stepIdx)
            refreshSnapshots()
            showDisplayText("\(shiftPct >= 0 ? "+" : "")\(shiftPct)")
            return
        }
        if shiftHeld {
            let shiftPct = Int(round(((clamped - 50.0) / 25.0) * 100.0 - 50.0))
            bridge.setTrackShiftTimingAll(shiftPct, forTrack: Int(selectedTrack.rawValue))
            refreshSnapshots()
            showDisplayText("S\(shiftPct)")
            return
        }
        if swingCurrentTrackMode {
            bridge.setTrackSwing(clamped, currentTrackEnabled: true, forTrack: Int(selectedTrack.rawValue))
            refreshSnapshots()
        } else {
            setParameter(DSParamGlobalSwing, value: clamped, allowPLock: false)
        }
        showDisplayText("\(Int(round(clamped)))%")
    }

    public func setRandomValue(_ val: Float) {
        let clamped = max(0.0, min(100.0, val))
        if randomCurrentTrackMode {
            bridge.setTrackRandom(clamped, currentTrackEnabled: true, forTrack: Int(selectedTrack.rawValue))
            refreshSnapshots()
        } else {
            setParameter(DSParamGlobalRandom, value: clamped, allowPLock: false)
        }
        showDisplayText("\(Int(round(clamped)))%")
    }

    public func toggleSwingCurrentTrack() {
        swingCurrentTrackMode.toggle()
        let tr = patternSnapshot.tracks[Int(selectedTrack.rawValue)]
        bridge.setTrackSwing(tr.swing, currentTrackEnabled: swingCurrentTrackMode, forTrack: Int(selectedTrack.rawValue))
        refreshSnapshots()
    }

    public func toggleRandomCurrentTrack() {
        randomCurrentTrackMode.toggle()
        let tr = patternSnapshot.tracks[Int(selectedTrack.rawValue)]
        bridge.setTrackRandom(tr.randomAmount, currentTrackEnabled: randomCurrentTrackMode, forTrack: Int(selectedTrack.rawValue))
        refreshSnapshots()
    }

    // MARK: - Keyboard Focus Helpers

    public var currentFocusableSpecs: [DrumSoupParamSpec] {
        switch focusZone {
        case .soundKnobs:   return DrumSoupParameterCatalog.focusableSpecs(for: selectedTrack)
        case .globalGroove: return DrumSoupParameterCatalog.globalFocusableSpecs
        case .stepBar:      return []
        }
    }

    public var focusedParamID: DrumSoupParamID? {
        let specs = currentFocusableSpecs
        guard !specs.isEmpty else { return nil }
        let idx = max(0, min(specs.count - 1, focusedKnobIndex))
        return specs[idx].id
    }

    public func togglePLockModeForFocusedStep() {
        let l10n = LocalizationManager.shared
        let absStep = currentStepGroup * 16 + focusedStepIndex
        if pLockEditingStep == absStep {
            pLockEditingStep = nil
            statusBanner = l10n.t("status.plockEnded")
        } else {
            pLockEditingStep = absStep
            focusZone = .soundKnobs
            focusedKnobIndex = 0
            statusBanner = l10n.t("status.plockActive", DrumSoupParameterCatalog.instrumentNames[Int(selectedTrack.rawValue)], absStep + 1)
        }
    }

    // MARK: - Preset Export / Import (JSON)

    public static let maximumPresetBytes = 32 * 1024 * 1024
    private let editUndoManager = UndoManager()
    @Published public private(set) var canUndoEdit = false
    @Published public private(set) var canRedoEdit = false

    public func performUndoableEdit(_ name: String, _ edit: () throws -> Void) rethrows {
        let before = bridge.captureUndoState()
        try edit()
        guard !before.matches(bridge.captureUndoState()) else { return }
        editUndoManager.beginUndoGrouping()
        registerUndoRestoring(before, name: name)
        editUndoManager.endUndoGrouping()
        updateUndoAvailability()
    }

    private func registerUndoRestoring(_ state: DrumSoupUndoSnapshot, name: String) {
        editUndoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated {
                let current = store.bridge.captureUndoState()
                store.bridge.restoreUndoState(state)
                store.syncRestoredState()
                store.registerUndoRestoring(current, name: name)
            }
        }
        editUndoManager.setActionName(name)
    }

    public func undoEdit() {
        guard canUndoEdit else { return }
        editUndoManager.undo()
        updateUndoAvailability()
        statusBanner = LocalizationManager.shared.t("status.editUndone")
    }

    public func redoEdit() {
        guard canRedoEdit else { return }
        editUndoManager.redo()
        updateUndoAvailability()
        statusBanner = LocalizationManager.shared.t("status.editRedone")
    }

    private func updateUndoAvailability() {
        canUndoEdit = editUndoManager.canUndo
        canRedoEdit = editUndoManager.canRedo
    }

    public func exportPresetJSON() throws -> Data {
        let dict = bridge.exportFullStateDictionary()
        return try JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])
    }

    public func importPresetJSON(_ data: Data) throws {
        guard data.count <= Self.maximumPresetBytes,
              let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              bridge.importFullStateDictionary(dict) else {
            throw NSError(domain: "DrumSoup", code: 1, userInfo: [NSLocalizedDescriptionKey: LocalizationManager.shared.t("status.invalidPreset")])
        }
        syncRestoredState()
        statusBanner = LocalizationManager.shared.t("status.presetLoaded")
    }

    public func refreshFromBackend() { syncRestoredState() }

    private func syncRestoredState() {
        refreshSnapshots()
        refreshParameterValues()
    }

    private func refreshParameterValues() {
        lastParameterProjectRevision = bridge.projectRevision()
        var restoredValues = paramValues
        for spec in DrumSoupParameterCatalog.allSpecs {
            restoredValues[spec.id] = bridge.getParameter(spec.id)
        }
        if restoredValues != paramValues {
            paramValues = restoredValues
        }
    }

    public func resetFactoryPreset() {
        bridge.loadFactoryPreset()
        syncRestoredState()
        statusBanner = LocalizationManager.shared.t("status.factoryLoaded")
    }

    public func bankLetter(_ idx: Int) -> String {
        ["A", "B", "C", "D"][max(0, min(3, idx))]
    }

    public var tempoDisplayString: String {
        if let ov = displayOverrideText { return ov }
        if mode == .song && isPlaying {
            return "\(bankLetter(activeBank))\(String(format: "%02d", activePattern + 1))"
        }
        let bpm = value(for: DSParamTempoBPM)
        if shiftHeld {
            let frac = Int(round((bpm - floor(bpm)) * 100.0)) % 100
            return String(format: ".%02d", frac)
        }
        return String(format: "%03d", Int(round(bpm)))
    }
}
