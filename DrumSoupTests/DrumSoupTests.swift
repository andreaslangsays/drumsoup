import XCTest
import AppKit

import AudioToolbox
@testable import DrumSoup

final class DrumSoupTests: XCTestCase {

    private func makeAU() throws -> DrumSoupAudioUnit {
        let au = try DrumSoupAudioUnit(componentDescription: DrumSoupAudioUnit.componentDescription, options: [])
        au.bridge.reset(withSampleRate: 44100.0)
        let settings = au.bridge.deviceSettings()
        settings.syncMode = DSSyncInternal
        au.bridge.applyDeviceSettings(settings)
        return au
    }

    private func rms(_ buffer: [Float]) -> Float {
        guard !buffer.isEmpty else { return 0 }
        let sumSq = buffer.reduce(0.0 as Double) { $0 + Double($1 * $1) }
        return Float(sqrt(sumSq / Double(buffer.count)))
    }

    private func renderMix(bridge: DrumSoupEngineBridge, frames: Int = 4096) -> [Float] {
        var mixL = [Float](repeating: 0, count: frames)
        var mixR = [Float](repeating: 0, count: frames)
        bridge.renderFrames(frames, mixLeft: &mixL, mixRight: &mixR,
                            kickLeft: nil, snaresLeft: nil, hatsLeft: nil, fmLeft: nil,
                            hostPlaying: false, hostBPM: 120, hostBeat: 0, hostValid: false)
        return mixL
    }

    // 1. All 10 analog drum voices produce punchy, finite, non-zero audio
    func testAllTenAnalogVoicesRenderAudio() throws {
        let au = try makeAU()
        let bridge = au.bridge
        for inst in 0..<Int(DSInstrumentCount.rawValue) {
            bridge.allNotesOff()
            bridge.triggerPad(inst, velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
            let buf = renderMix(bridge: bridge, frames: 4096)
            let level = rms(buf)
            XCTAssertFalse(level.isNaN, "Instrument \(inst) produced NaN")
            XCTAssertGreaterThan(level, 0.01, "Instrument \(inst) produced near-silent audio (\(level))")
        }
    }

    // 2. Color effect visibly changes sound on Kick (Drive), Snare 2 (Clap), FM (Pitch Env)
    func testColorEffectsModifySound() throws {
        let au = try makeAU()
        let bridge = au.bridge

        // Kick normal vs Color Drive
        bridge.allNotesOff()
        bridge.triggerPad(Int(DSInstrumentKick.rawValue), velocity: 0.85, forceAccent: false, forceColor: false, recordIfArmed: false)
        let kickNormal = renderMix(bridge: bridge, frames: 2048)

        bridge.allNotesOff()
        bridge.triggerPad(Int(DSInstrumentKick.rawValue), velocity: 0.85, forceAccent: false, forceColor: true, recordIfArmed: false)
        let kickDriven = renderMix(bridge: bridge, frames: 2048)

        var diffSum: Float = 0
        for i in 0..<2048 { diffSum += abs(kickNormal[i] - kickDriven[i]) }
        XCTAssertGreaterThan(diffSum / 2048.0, 0.02, "Kick Color (Drive) should measurably alter waveform")

        // Snare 2 normal vs Clap color
        bridge.allNotesOff()
        bridge.triggerPad(Int(DSInstrumentSnare2.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let sn2Normal = renderMix(bridge: bridge, frames: 3000)

        bridge.allNotesOff()
        bridge.triggerPad(Int(DSInstrumentSnare2.rawValue), velocity: 0.9, forceAccent: false, forceColor: true, recordIfArmed: false)
        let sn2Clap = renderMix(bridge: bridge, frames: 3000)

        var snDiff: Float = 0
        for i in 0..<3000 { snDiff += abs(sn2Normal[i] - sn2Clap[i]) }
        XCTAssertGreaterThan(snDiff / 3000.0, 0.02, "Snare 2 Color (Clap) should produce distinct clap waveform")
    }

    // 3. Closed Hat chokes Open Hat (shared voice)
    func testClosedHatChokesOpenHat() throws {
        let au = try makeAU()
        let bridge = au.bridge
        bridge.setParameter(DSParamOpenHatDecay, value: 1.0) // Very long open hat

        // Render unchoked Open Hat tail
        bridge.allNotesOff()
        bridge.triggerPad(Int(DSInstrumentOpenHat.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        _ = renderMix(bridge: bridge, frames: 2000)
        _ = renderMix(bridge: bridge, frames: 8000)
        let openTail = rms(renderMix(bridge: bridge, frames: 4000))

        // Now trigger Open Hat, choke it with Closed Hat after 2000 samples, measure tail later
        bridge.allNotesOff()
        bridge.triggerPad(Int(DSInstrumentOpenHat.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        _ = renderMix(bridge: bridge, frames: 2000)
        bridge.triggerPad(Int(DSInstrumentClosedHat.rawValue), velocity: 0.8, forceAccent: false, forceColor: false, recordIfArmed: false)
        _ = renderMix(bridge: bridge, frames: 8000)
        let chokedTail = rms(renderMix(bridge: bridge, frames: 4000))

        XCTAssertGreaterThan(openTail, 0.02, "Unchoked open hat should still ring")
        XCTAssertLessThan(chokedTail, openTail * 0.25, "Closed hat should choke open hat cleanly")
    }

    // 4. Multi-Out routing & Master Distortion isolation (Master Distortion affects Mix Bus 0, NOT Kick Out Bus 1!)
    func testMultiOutAndMasterDistortionIsolation() throws {
        let au = try makeAU()
        let bridge = au.bridge
        let frames = 2048

        // Kick routed to Bus 1 (removed from Mix Bus 0) + Master Distortion ON at 100%
        bridge.setParameter(DSParamMasterDistortionOn, value: 1.0)
        bridge.setParameter(DSParamMasterDistortion, value: 1.0)
        bridge.triggerPad(Int(DSInstrumentKick.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)

        var mixL = [Float](repeating: 0, count: frames)
        var mixR = [Float](repeating: 0, count: frames)
        var kickOut = [Float](repeating: 0, count: frames)
        bridge.renderFrames(frames, mixLeft: &mixL, mixRight: &mixR,
                            kickLeft: &kickOut, snaresLeft: nil, hatsLeft: nil, fmLeft: nil,
                            hostPlaying: false, hostBPM: 120, hostBeat: 0, hostValid: false)

        XCTAssertGreaterThan(rms(kickOut), 0.05, "Kick should render to Kick Individual Out")
        XCTAssertLessThan(rms(mixL), 0.001, "When Kick Out is active (hardware mode), Kick should be removed from Main Mix")

        // Verify Master Distortion DOES alter Mix when Kick is in Mix
        bridge.allNotesOff()
        bridge.setParameter(DSParamMasterDistortionOn, value: 0.0)
        bridge.triggerPad(Int(DSInstrumentKick.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let cleanMix = renderMix(bridge: bridge, frames: frames)

        bridge.allNotesOff()
        bridge.setParameter(DSParamMasterDistortionOn, value: 1.0)
        bridge.setParameter(DSParamMasterDistortion, value: 0.95)
        bridge.triggerPad(Int(DSInstrumentKick.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let distMix = renderMix(bridge: bridge, frames: frames)

        var diff: Float = 0
        for i in 0..<frames { diff += abs(cleanMix[i] - distMix[i]) }
        XCTAssertGreaterThan(diff / Float(frames), 0.03, "Master Distortion On should strongly saturate Main Mix")
    }

    // 5. AUParameterTree completeness + fullState Save & Recall (incl. P-Locks!)
    func testAUParameterTreeAndFullStateRoundTrip() throws {
        let au = try makeAU()
        guard let tree = au.parameterTree else {
            XCTFail("ParameterTree missing")
            return
        }

        // Verify all catalog specs are registered and automatable
        for spec in DrumSoupParameterCatalog.allSpecs {
            let p = tree.parameter(withAddress: spec.address)
            XCTAssertNotNil(p, "Missing AUParameter for \(spec.identifier)")
        }

        // Automate parameters + switches + add a Step Parameter Lock
        tree.parameter(withAddress: AUParameterAddress(DSParamKickPitch.rawValue))?.value = 0.77
        tree.parameter(withAddress: AUParameterAddress(DSParamMasterDistortionOn.rawValue))?.value = 1.0
        tree.parameter(withAddress: AUParameterAddress(DSParamMuteFM.rawValue))?.value = 1.0
        au.bridge.setStepPLockParam(DSParamFMCarrierPitch, value: 0.88, forTrack: Int(DSInstrumentFM.rawValue), step: 5)

        let savedState = au.fullState
        XCTAssertNotNil(savedState)

        // Restore into a brand new AudioUnit instance
        let au2 = try makeAU()
        au2.fullState = savedState

        XCTAssertEqual(au2.bridge.getParameter(DSParamKickPitch), 0.77, accuracy: 0.001)
        XCTAssertEqual(au2.bridge.getParameter(DSParamMasterDistortionOn), 1.0, accuracy: 0.001)
        XCTAssertEqual(au2.bridge.getParameter(DSParamMuteFM), 1.0, accuracy: 0.001)

        let snap = au2.bridge.snapshotCurrentPattern()
        let lockedVal = snap.tracks[Int(DSInstrumentFM.rawValue)].steps[5].plocks[NSNumber(value: DSParamFMCarrierPitch.rawValue)]?.floatValue
        XCTAssertEqual(lockedVal ?? -1, 0.88, accuracy: 0.001, "Step Parameter Lock should persist across fullState save/restore")
    }

    @MainActor
    func testOpenAUEditorRefreshesParameterAfterDocumentRecall() async throws {
        let source = try makeAU()
        let sourceStore = DrumSoupStore(audioUnit: source)
        sourceStore.setParameter(DSParamKickDecay, value: 0.64)
        let state = try XCTUnwrap(source.fullStateForDocument)

        let restored = try makeAU()
        let editor = DrumSoupStore(audioUnit: restored)
        XCTAssertEqual(editor.value(for: DSParamKickDecay), 0.45, accuracy: 0.001)
        restored.fullStateForDocument = state
        XCTAssertEqual(restored.bridge.getParameter(DSParamKickDecay), 0.64, accuracy: 0.001)
        // A host bank or pattern event can refresh the editor's pattern before its next poll.
        editor.refreshSnapshots()

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while abs(editor.value(for: DSParamKickDecay) - 0.64) > 0.001, clock.now < deadline {
            try await clock.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(editor.value(for: DSParamKickDecay), 0.64, accuracy: 0.001)
    }

    // 6. Sequencer Polyrhythm, Pattern Extend & Playback
    func testInvalidPresetLeavesProjectUnchanged() throws {
        let au = try makeAU()
        let original = au.bridge.exportFullStateDictionary() as NSDictionary
        XCTAssertFalse(au.bridge.importFullStateDictionary([:]))
        XCTAssertEqual(au.bridge.exportFullStateDictionary() as NSDictionary, original)
    }

    func testEmptyPatternTimeDivisionSurvivesRoundTrip() throws {
        let au = try makeAU()
        au.bridge.erasePattern(inBank: 0, pattern: 0)
        au.bridge.setTimeDivision(DSTimeDiv1_8)
        let other = try makeAU()
        other.bridge.importFullStateDictionary(au.bridge.exportFullStateDictionary())
        XCTAssertEqual(other.bridge.snapshotCurrentPattern().timeDivision, DSTimeDiv1_8)
    }

    func testStateRoundTripRestoresSavedBaselineAndMigratesVersionOne() throws {
        let au = try makeAU()
        au.bridge.erasePattern(inBank: 0, pattern: 0)
        au.bridge.setTimeDivision(DSTimeDiv1_8)
        au.bridge.saveCurrentPattern()
        au.bridge.setTimeDivision(DSTimeDiv1_32)
        var state = au.bridge.exportFullStateDictionary()

        let restored = try makeAU()
        XCTAssertTrue(restored.bridge.importFullStateDictionary(state))
        XCTAssertEqual(restored.bridge.snapshotCurrentPattern().timeDivision, DSTimeDiv1_32)
        restored.bridge.revertCurrentPattern()
        XCTAssertEqual(restored.bridge.snapshotCurrentPattern().timeDivision, DSTimeDiv1_8)

        state["formatVersion"] = 1
        state.removeValue(forKey: "saved")
        XCTAssertTrue(restored.bridge.importFullStateDictionary(state))
        restored.bridge.setTimeDivision(DSTimeDiv1_16)
        restored.bridge.revertCurrentPattern()
        XCTAssertEqual(restored.bridge.snapshotCurrentPattern().timeDivision, DSTimeDiv1_32)
    }

    @MainActor
    func testUndoOfPresetImportRestoresSavedPattern() throws {
        let au = try makeAU()
        au.bridge.setTimeDivision(DSTimeDiv1_8)
        au.bridge.saveCurrentPattern()
        let store = DrumSoupStore(audioUnit: au)

        let other = try makeAU()
        other.bridge.setTimeDivision(DSTimeDiv1_32)
        let preset = try JSONSerialization.data(withJSONObject: other.bridge.exportFullStateDictionary())
        try store.performUndoableEdit("Import") { try store.importPresetJSON(preset) }
        XCTAssertEqual(au.bridge.snapshotCurrentPattern().timeDivision, DSTimeDiv1_32)

        store.undoEdit()
        XCTAssertEqual(au.bridge.snapshotCurrentPattern().timeDivision, DSTimeDiv1_8)
        au.bridge.setTimeDivision(DSTimeDiv1_16)
        au.bridge.revertCurrentPattern()
        XCTAssertEqual(au.bridge.snapshotCurrentPattern().timeDivision, DSTimeDiv1_8)
    }

    func testSequencerPlaybackExtendAndPolyrhythm() throws {
        let au = try makeAU()
        let bridge = au.bridge

        // Factory Pattern A1 is 16 steps -> extend copies 1..16 into 17..32
        XCTAssertEqual(bridge.snapshotCurrentPattern().length, 16)
        bridge.extendCurrentPattern()
        let extSnap = bridge.snapshotCurrentPattern()
        XCTAssertEqual(extSnap.length, 32)
        XCTAssertTrue(extSnap.tracks[Int(DSInstrumentKick.rawValue)].steps[16].active, "Step 17 should be copied from Step 1")

        // Enable Polyrhythm and set independent track length for FM = 5
        bridge.setParameter(DSParamPolyrhythmOn, value: 1.0)
        bridge.setPatternLength(5, forTrack: Int(DSInstrumentFM.rawValue))
        XCTAssertEqual(bridge.snapshotCurrentPattern().tracks[Int(DSInstrumentFM.rawValue)].length, 5)

        // Start playback and verify sequencer produces audio over 0.5 seconds
        bridge.setPlaying(true)
        var totalEnergy: Float = 0
        for _ in 0..<10 {
            totalEnergy += rms(renderMix(bridge: bridge, frames: 2205))
        }
        XCTAssertGreaterThan(totalEnergy, 0.5, "Running sequencer should trigger factory drum pattern audio")
    }

    // 7. German QWERTZ Keyboard Defaults & Key-Learn Remapping
    @MainActor
    func testGermanQWERTZKeyMapAndKeyLearn() {
        let kb = DrumSoupKeyboardController()
        kb.selectLayout("de-qwertz", persist: false)
        kb.resetToDefaults()

        XCTAssertEqual(kb.keyLabel(for: .padKick), "A")
        XCTAssertEqual(kb.keyLabel(for: .padFM), "Ö")
        XCTAssertEqual(kb.keyLabel(for: .togglePLock), "Ä")
        XCTAssertEqual(kb.keyLabel(for: .holdLastStep), "Ü")
        XCTAssertEqual(kb.keyLabel(for: .playPause), "␣")

        // Key-Learn remapping + conflict deduplication
        kb.startLearning(.padKick)
        kb.assign(token: KeyToken("s"), to: .padKick)
        XCTAssertEqual(kb.keyLabel(for: .padKick), "S")
        XCTAssertNil(kb.bindings[.padSnare1], "Assigning an occupied key should cleanly unbind previous action")

        kb.resetToDefaults()
        XCTAssertEqual(kb.keyLabel(for: .padKick), "A")
        XCTAssertEqual(kb.keyLabel(for: .padSnare1), "S")
    }

    // 8. StandaloneAudioHost initializes in-process DrumSoupAudioUnit without OSStatus errors
    @MainActor
    func testStandaloneAudioHostBootsCleanly() {
        let host = StandaloneAudioHost()
        XCTAssertNil(host.audioError, "StandaloneAudioHost should boot with zero error, got: \(host.audioError ?? "")")
        XCTAssertNotNil(host.store, "StandaloneAudioHost should provide a ready DrumSoupStore")
    }

    // 9. Arturia DrumBrute Impact MIDI compatibility (Notes 36-45 Normal, 48-57 Colored, Velocity >= 110 Accent)
    func testDrumBruteImpactMIDICompatibility() throws {
        let au = try makeAU()
        let bridge = au.bridge

        // Every standard DrumBrute Impact normal MIDI note (36..45) triggers its exact instrument
        for (idx, note) in (36...45).enumerated() {
            let before = bridge.padFlashCounter(idx)
            bridge.sendMIDINote(onChannel: 9, note: UInt8(note), velocity: 100) // Ch 10 (0-indexed 9)
            let buf = renderMix(bridge: bridge, frames: 2048)
            XCTAssertGreaterThan(bridge.padFlashCounter(idx), before, "MIDI Note \(note) should trigger instrument \(idx)")
            XCTAssertGreaterThan(rms(buf), 0.01, "MIDI Note \(note) should render audio")
        }

        // Colored MIDI notes (48..57) also trigger their exact instruments
        for (idx, note) in (48...57).enumerated() {
            let before = bridge.padFlashCounter(idx)
            bridge.sendMIDINote(onChannel: 9, note: UInt8(note), velocity: 120) // Accented + Colored
            let buf = renderMix(bridge: bridge, frames: 2048)
            XCTAssertGreaterThan(bridge.padFlashCounter(idx), before, "Colored MIDI Note \(note) should trigger instrument \(idx)")
            XCTAssertGreaterThan(rms(buf), 0.01, "Colored MIDI Note \(note) should render audio")
        }
    }

    // 10. Independent Tom Hi/Low & Cymbal/Cowbell sound parameters work separately
    func testIndependentTomAndCymbalCowbellSculpting() throws {
        let au = try makeAU()
        let bridge = au.bridge

        bridge.setParameter(DSParamTomHiPitch, value: 0.9)
        bridge.setParameter(DSParamTomLowPitch, value: 0.1)
        XCTAssertEqual(bridge.getParameter(DSParamTomHiPitch), 0.9, accuracy: 0.001)
        XCTAssertEqual(bridge.getParameter(DSParamTomLowPitch), 0.1, accuracy: 0.001)

        bridge.setParameter(DSParamCowPitch, value: 0.85)
        bridge.setParameter(DSParamCowDecay, value: 0.75)
        bridge.setParameter(DSParamCymDecay, value: 0.25)
        XCTAssertEqual(bridge.getParameter(DSParamCowPitch), 0.85, accuracy: 0.001)
        XCTAssertEqual(bridge.getParameter(DSParamCowDecay), 0.75, accuracy: 0.001)
        XCTAssertEqual(bridge.getParameter(DSParamCymDecay), 0.25, accuracy: 0.001)
    }

    // 11. Extended 10-Bus Multi-Out (all instruments isolated, CH+OH shared for Choke) vs Classic 4-Out Homage Mode
    func testExtendedTenBusAndClassicMultiOutModes() throws {
        let au = try makeAU()
        let bridge = au.bridge
        XCTAssertEqual(au.outputBusses.count, 10, "AU should expose 10 stereo output buses (Main Mix + 9 Individual Outs)")

        let frames = 2048

        // Extended Mode (default ON): test Tom Hi -> Bus 4, Cowbell -> Bus 7, Snare 2 -> Bus 3, Open Hat -> Bus 8
        let extSettings = bridge.deviceSettings()
        extSettings.multiOutExtendedMode = true
        extSettings.removeMultiOutFromMix = true
        bridge.applyDeviceSettings(extSettings)

        bridge.allNotesOff()
        bridge.triggerPad(Int(DSInstrumentTomHi.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        bridge.triggerPad(Int(DSInstrumentCowbell.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        bridge.triggerPad(Int(DSInstrumentSnare2.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)

        var mixL = [Float](repeating: 0, count: frames)
        var mixR = [Float](repeating: 0, count: frames)
        var kick = [Float](repeating: 0, count: frames)
        var sn1 = [Float](repeating: 0, count: frames)
        var sn2 = [Float](repeating: 0, count: frames)
        var tomH = [Float](repeating: 0, count: frames)
        var tomL = [Float](repeating: 0, count: frames)
        var cym = [Float](repeating: 0, count: frames)
        var cow = [Float](repeating: 0, count: frames)
        var hats = [Float](repeating: 0, count: frames)
        var fm = [Float](repeating: 0, count: frames)

        bridge.renderTenBusFrames(frames, mixLeft: &mixL, mixRight: &mixR,
                                  kickLeft: &kick, snare1Left: &sn1, snare2Left: &sn2,
                                  tomHiLeft: &tomH, tomLowLeft: &tomL, cymbalLeft: &cym,
                                  cowbellLeft: &cow, hatsLeft: &hats, fmLeft: &fm)

        XCTAssertGreaterThan(rms(tomH), 0.03, "Extended Mode: Tom Hi should render to Bus 4")
        XCTAssertGreaterThan(rms(cow), 0.03, "Extended Mode: Cowbell should render to Bus 7")
        XCTAssertGreaterThan(rms(sn2), 0.03, "Extended Mode: Snare 2 should render to Bus 3")
        XCTAssertLessThan(rms(sn1), 0.001, "Extended Mode: Snare 1 Bus 2 should stay silent when only Snare 2 plays")
        XCTAssertLessThan(rms(mixL), 0.001, "Extended Mode: Routed instruments should be removed from Main Mix Bus 0")

        // Classic Mode (Hardware Homage): Snare 2 routes to shared Snares Bus 2, Tom Hi stays in Main Mix Bus 0!
        let classicSettings = bridge.deviceSettings()
        classicSettings.multiOutExtendedMode = false
        classicSettings.removeMultiOutFromMix = true
        bridge.applyDeviceSettings(classicSettings)

        bridge.allNotesOff()
        bridge.triggerPad(Int(DSInstrumentTomHi.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        bridge.triggerPad(Int(DSInstrumentSnare2.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)

        mixL = [Float](repeating: 0, count: frames)
        sn1 = [Float](repeating: 0, count: frames)
        sn2 = [Float](repeating: 0, count: frames)
        tomH = [Float](repeating: 0, count: frames)

        bridge.renderTenBusFrames(frames, mixLeft: &mixL, mixRight: &mixR,
                                  kickLeft: &kick, snare1Left: &sn1, snare2Left: &sn2,
                                  tomHiLeft: &tomH, tomLowLeft: &tomL, cymbalLeft: &cym,
                                  cowbellLeft: &cow, hatsLeft: &hats, fmLeft: &fm)

        XCTAssertGreaterThan(rms(sn1), 0.03, "Classic Mode: Snare 2 should sum into Snares Bus 2")
        XCTAssertLessThan(rms(sn2), 0.001, "Classic Mode: Bus 3 (Snare 2 Out) should be silent")
        XCTAssertLessThan(rms(tomH), 0.001, "Classic Mode: Bus 4 (Tom Hi Out) should be silent")
        XCTAssertGreaterThan(rms(mixL), 0.03, "Classic Mode: Tom Hi should remain in Main Mix Bus 0")
    }

    // 12. Multilingual JSON Localization (DE & EN completeness + live switching)
    @MainActor
    func testLocalizationDEAndENCompleteness() {
        let l10n = LocalizationManager.shared
        let originalChoice = l10n.selectedLanguageCode
        defer { l10n.selectedLanguageCode = originalChoice }

        l10n.reloadLocales()
        let codes = Set(l10n.availableLocales.map(\.code))
        XCTAssertTrue(codes.contains("de"), "Bundled German locale (de.json) must be discovered")
        XCTAssertTrue(codes.contains("en"), "Bundled English locale (en.json) must be discovered")

        let deKeys = l10n.allKeys(forLocale: "de")
        let enKeys = l10n.allKeys(forLocale: "en")
        XCTAssertGreaterThan(deKeys.count, 150, "German locale should contain full UI catalog")
        XCTAssertEqual(deKeys, enKeys, "DE and EN locale catalogs must have identical translation keys (missing DE: \(enKeys.subtracting(deKeys)), missing EN: \(deKeys.subtracting(enKeys)))")

        l10n.selectedLanguageCode = "de"
        XCTAssertEqual(l10n.activeLocaleCode, "de")
        XCTAssertEqual(l10n.t("settings.done"), "Fertig")

        l10n.selectedLanguageCode = "en"
        XCTAssertEqual(l10n.activeLocaleCode, "en")
        XCTAssertEqual(l10n.t("settings.done"), "Done")
    }

    // 13. International Keyboard Layout Switching (DE-QWERTZ <-> EN-QWERTY) & isolated per-layout Key-Learn
    @MainActor
    func testKeyboardLayoutSwitchingDEAndEN() {
        let kb = DrumSoupKeyboardController()
        let layoutIDs = Set(kb.availableLayouts.map(\.id))
        XCTAssertTrue(layoutIDs.contains("de-qwertz"), "de-qwertz.json must be discovered")
        XCTAssertTrue(layoutIDs.contains("en-qwerty"), "en-qwerty.json must be discovered")

        // Switch to English QWERTY and verify layout-specific keys
        kb.selectLayout("en-qwerty", persist: false)
        kb.resetToDefaults()
        XCTAssertEqual(kb.activeLayoutShortCode, "EN")
        XCTAssertEqual(kb.keyLabel(for: .padFM), ";")
        XCTAssertEqual(kb.keyLabel(for: .togglePLock), "'")
        XCTAssertEqual(kb.keyLabel(for: .holdLastStep), "[")
        XCTAssertEqual(kb.keyLabel(for: .modeStep), "Z")
        XCTAssertEqual(kb.keyLabel(for: .toggleRollerLooper), "Y")
        XCTAssertEqual(kb.keyLabel(for: .toggleDistortion), "/")

        // Customize a key in EN-QWERTY and verify DE-QWERTZ stays unaffected
        kb.assign(token: KeyToken("p"), to: .padKick)
        XCTAssertEqual(kb.keyLabel(for: .padKick), "P")

        kb.selectLayout("de-qwertz", persist: false)
        kb.resetToDefaults()
        XCTAssertEqual(kb.activeLayoutShortCode, "DE")
        XCTAssertEqual(kb.keyLabel(for: .padKick), "A")
        XCTAssertEqual(kb.keyLabel(for: .padFM), "Ö")
        XCTAssertEqual(kb.keyLabel(for: .modeStep), "Y")
        XCTAssertEqual(kb.keyLabel(for: .toggleRollerLooper), "Z")

        // Clean up EN-QWERTY override
        kb.selectLayout("en-qwerty", persist: false)
        kb.resetToDefaults()
    }

    // 14. Authentic DrumBrute Impact knob behavior: Tone sweeps dark->bright (Snare 2, Hats), Tone/Snap crossfades, FM vibrato/pure carrier
    func testAuthenticDrumBruteKnobBehavior() throws {
        let au = try makeAU()
        let bridge = au.bridge

        func zeroCrossingRate(_ buf: [Float]) -> Float {
            guard buf.count > 1 else { return 0 }
            var crossings = 0
            for i in 1..<buf.count {
                if (buf[i - 1] >= 0 && buf[i] < 0) || (buf[i - 1] < 0 && buf[i] >= 0) {
                    crossings += 1
                }
            }
            return Float(crossings) / Float(buf.count)
        }

        // Snare 2 Tone: 0.0 (dark) must have much lower ZCR than 1.0 (bright)
        bridge.allNotesOff()
        bridge.setParameter(DSParamSnare2Tone, value: 0.0)
        bridge.triggerPad(Int(DSInstrumentSnare2.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let sn2Dark = renderMix(bridge: bridge, frames: 2048)

        bridge.allNotesOff()
        bridge.setParameter(DSParamSnare2Tone, value: 1.0)
        bridge.triggerPad(Int(DSInstrumentSnare2.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let sn2Bright = renderMix(bridge: bridge, frames: 2048)

        XCTAssertGreaterThan(zeroCrossingRate(sn2Bright), zeroCrossingRate(sn2Dark) * 2.0,
                             "Snare 2 Tone should sweep strongly from dark/muffled to bright/crisp")

        // Closed Hat Tone: 0.0 (warm/dark) must have lower ZCR than 1.0 (crisp/bright)
        bridge.allNotesOff()
        bridge.setParameter(DSParamClosedHatTone, value: 0.0)
        bridge.triggerPad(Int(DSInstrumentClosedHat.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let chDark = renderMix(bridge: bridge, frames: 2048)

        bridge.allNotesOff()
        bridge.setParameter(DSParamClosedHatTone, value: 1.0)
        bridge.triggerPad(Int(DSInstrumentClosedHat.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let chBright = renderMix(bridge: bridge, frames: 2048)

        XCTAssertGreaterThan(zeroCrossingRate(chBright), zeroCrossingRate(chDark) * 1.4,
                             "Closed Hat Tone should sweep cleanly from dark/warm to bright/crisp")

        // Snare 1 Tone/Snap: 0.0 (pure low Tone) vs 1.0 (pure high Snap)
        bridge.allNotesOff()
        bridge.setParameter(DSParamSnare1ToneSnap, value: 0.0)
        bridge.triggerPad(Int(DSInstrumentSnare1.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let sn1ToneOnly = renderMix(bridge: bridge, frames: 2048)

        bridge.allNotesOff()
        bridge.setParameter(DSParamSnare1ToneSnap, value: 1.0)
        bridge.triggerPad(Int(DSInstrumentSnare1.rawValue), velocity: 0.9, forceAccent: false, forceColor: false, recordIfArmed: false)
        let sn1SnapOnly = renderMix(bridge: bridge, frames: 2048)

        XCTAssertGreaterThan(zeroCrossingRate(sn1SnapOnly), zeroCrossingRate(sn1ToneOnly) * 2.5,
                             "Snare 1 Tone/Snap should crossfade cleanly from pure shell Tone to pure high Snap")
    }
}

extension DrumSoupTests {
    @MainActor
    func testInactiveKeyboardCaptureLeavesSaveShortcutToHost() throws {
        let store = DrumSoupStore(audioUnit: try makeAU())
        store.keyboardCaptureEnabled = false
        let keyboard = DrumSoupKeyboardController()
        let event = try makeKeyEvent(type: .keyDown, characters: "s", keyCode: 1, modifiers: .command)

        XCTAssertFalse(keyboard.handleKeyDown(event, store: store, allowsStandaloneShortcuts: true))
    }

    @MainActor
    func testPluginCaptureLeavesCommandShortcutsToHost() throws {
        let store = DrumSoupStore(audioUnit: try makeAU())
        store.keyboardCaptureEnabled = true
        let keyboard = DrumSoupKeyboardController()
        let event = try makeKeyEvent(type: .keyDown, characters: "s", keyCode: 1, modifiers: .command)

        XCTAssertFalse(keyboard.handleKeyDown(event, store: store))
    }

    @MainActor
    func testNativeTabNavigationRemainsAvailableInPerformanceMode() throws {
        let store = DrumSoupStore(audioUnit: try makeAU())
        store.keyboardCaptureEnabled = true
        let keyboard = DrumSoupKeyboardController()
        let initialZone = store.focusZone
        let event = try makeKeyEvent(type: .keyDown, characters: "\t", keyCode: 48)

        XCTAssertFalse(keyboard.handleKeyDown(event, store: store))
        XCTAssertEqual(store.focusZone, initialZone)
    }

    @MainActor
    func testUnownedKeyUpRemainsAvailableToHost() throws {
        let store = DrumSoupStore(audioUnit: try makeAU())
        store.keyboardCaptureEnabled = true
        let keyboard = DrumSoupKeyboardController()
        keyboard.bindings = [.padKick: KeyToken("a")]
        let event = try makeKeyEvent(type: .keyUp, characters: "a", keyCode: 0)

        XCTAssertFalse(keyboard.handleKeyUp(event, store: store))
    }

    @MainActor
    func testLosingEditorFocusReleasesStripFromPerformanceMode() throws {
        let store = DrumSoupStore(audioUnit: try makeAU())
        store.keyboardCaptureEnabled = true
        let keyboard = DrumSoupKeyboardController()
        keyboard.bindings = [.strip1_4: KeyToken("u")]
        let press = try makeKeyEvent(type: .keyDown, characters: "u", keyCode: 32)
        let release = try makeKeyEvent(type: .keyUp, characters: "u", keyCode: 32)

        XCTAssertTrue(keyboard.handleKeyDown(press, store: store))
        XCTAssertEqual(store.value(for: DSParamTouchStripSeg), 1)
        store.pLockEditingStep = 0

        keyboard.releaseHeldInputs(store: store)
        XCTAssertEqual(store.value(for: DSParamTouchStripSeg), 0)
        XCTAssertFalse(keyboard.handleKeyUp(release, store: store))
    }

    private func makeKeyEvent(
        type: NSEvent.EventType,
        characters: String,
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers,
                                      timestamp: 0, windowNumber: 0, context: nil,
                                      characters: characters, charactersIgnoringModifiers: characters,
                                      isARepeat: false, keyCode: keyCode))
    }
}
