import SwiftUI

public struct StepSequencerBar: View {
    @ObservedObject public var store: DrumSoupStore
    @ObservedObject public var keyboard: DrumSoupKeyboardController
    @ObservedObject private var l10n = LocalizationManager.shared

    private static let shiftSubLabels: [Int: String] = [
        0: "1/8",
        1: "1/8T",
        2: "1/16",
        3: "1/16T",
        4: "1/32",
        8: "Roller",
        13: "At End",
        14: "Glb BPM",
        15: "Poly"
    ]

    public var body: some View {
        let trackAccent = DSTheme.accentColor(for: store.selectedTrack)
        ModuleCard(
            glowColor: store.activePLockStepIndex != nil ? DSTheme.ledCyanPLock : trackAccent.opacity(0.42),
            borderColor: store.focusZone == .stepBar ? DSTheme.focusGold.opacity(0.75) : nil
        ) {
            VStack(spacing: 5) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(trackAccent)
                        .frame(width: 7, height: 7)
                    Text(DrumSoupParameterCatalog.instrumentNames[Int(store.selectedTrack.rawValue)].uppercased())
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                        .foregroundColor(.white)
                    Text(l10n.t("step.rangeLabel", store.currentStepGroup * 16 + 1, store.currentStepGroup * 16 + 16))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(DSTheme.textMuted)

                    Spacer()

                    HStack(spacing: 10) {
                        legendDot(DSTheme.ledBlue, l10n.t("step.legendStep"))
                        legendDot(DSTheme.ledRed, l10n.t("step.legendAccent"))
                        legendDot(DSTheme.impactOrange, l10n.t("step.legendColor"))
                        legendDot(DSTheme.ledCyanPLock, l10n.t("step.legendPLock", keyboard.keyLabel(for: .togglePLock)))
                    }
                }
                .padding(.horizontal, 2)

                HStack(spacing: 5) {
                    ForEach(0..<16, id: \.self) { idx in
                        if idx > 0 && idx % 4 == 0 {
                            Rectangle()
                                .fill(Color.white.opacity(0.11))
                                .frame(width: 1, height: 42)
                                .padding(.horizontal, 1)
                        }
                        stepButton(index: idx)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(label)
                .font(.system(size: 8.5, weight: .medium))
                .foregroundColor(DSTheme.textMuted)
        }
    }

    private func stepButton(index: Int) -> some View {
        let absStep = store.currentStepGroup * 16 + index
        let trackIdx = Int(store.selectedTrack.rawValue)
        let track = store.patternSnapshot.tracks[trackIdx]
        let effTrackLen = store.patternSnapshot.polyrhythm ? track.length : store.patternSnapshot.length
        let inLength = absStep < effTrackLen
        let stepSnap = track.steps[absStep]
        let hasColor = stepSnap.color
        let hasPLocks = !stepSnap.plocks.isEmpty
        let isPLockSelected = (store.activePLockStepIndex == absStep)
        let isFocused = (store.focusZone == .stepBar && store.focusedStepIndex == index)

        let (ledColor, bodyTop, bodyBottom, strokeColor) = ledColors(
            index: index,
            step: stepSnap,
            hasColor: hasColor,
            inLength: inLength
        )

        return VStack(spacing: 3) {
            Button {
                store.handleStepButton(index)
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [bodyTop, bodyBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    isPLockSelected ? DSTheme.ledCyanPLock :
                                    (isFocused ? DSTheme.focusGold : strokeColor),
                                    lineWidth: (isPLockSelected || isFocused) ? 2.0 : 1.0
                                )
                        )

                    // Isolated playhead highlight (only this leaf updates on step advance!)
                    StepPlayheadOverlay(
                        telemetry: store.telemetry,
                        absStep: absStep,
                        trackIdx: trackIdx,
                        polyrhythm: store.patternSnapshot.polyrhythm,
                        isSongMode: store.mode == .song,
                        songSlotIndex: index
                    )

                    VStack(spacing: 2) {
                        Capsule()
                            .fill(ledColor == .clear ? Color.white.opacity(0.11) : ledColor)
                            .frame(height: 3.5)
                            .padding(.horizontal, 8)

                        HStack(spacing: 2) {
                            if index < 4 {
                                Text(["A", "B", "C", "D"][index])
                                    .font(.system(size: 7.5, weight: .black, design: .monospaced))
                                    .foregroundColor(DSTheme.impactOrange.opacity(0.85))
                            }
                            Text("\(absStep + 1)")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundColor(inLength ? .white : DSTheme.textMuted)
                        }

                        HStack(spacing: 2.5) {
                            if hasColor && !store.isColorModeActive {
                                Circle().fill(DSTheme.impactOrange).frame(width: 4.5, height: 4.5)
                            }
                            if hasPLocks {
                                Capsule().fill(DSTheme.ledCyanPLock).frame(width: 8, height: 3.5)
                            }
                            if stepSnap.stepRepeat > 1 {
                                Text("×\(stepSnap.stepRepeat)")
                                    .font(.system(size: 7.5, weight: .black, design: .monospaced))
                                    .foregroundColor(DSTheme.ledAmber)
                            }
                            if stepSnap.shiftTiming != 0 {
                                Text(stepSnap.shiftTiming > 0 ? "›" : "‹")
                                    .font(.system(size: 9, weight: .black))
                                    .foregroundColor(DSTheme.ledBlue)
                            }
                        }
                        .frame(height: 8)
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 46)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .opacity(inLength || store.mode == .pattern || store.mode == .bank || store.mode == .song ? 1.0 : 0.36)
            }
            .buttonStyle(.plain)
            .disabled(!canActivate(index))
            .accessibilityIdentifier("sequencer-step-\(absStep + 1)")
            .accessibilityLabel(accessibilityLabel(for: index, absoluteStep: absStep))
            .accessibilityValue(accessibilityValue(for: stepSnap, inLength: inLength, selected: isPLockSelected))
            .accessibilityAddTraits(isPLockSelected ? .isSelected : [])
            .contextMenu {
                Button(isPLockSelected
                       ? l10n.t("step.ctxExitPLock")
                       : l10n.t("step.ctxEditPLock", absStep + 1, keyboard.keyLabel(for: .togglePLock))) {
                    store.focusedStepIndex = index
                    store.togglePLockModeForFocusedStep()
                }
                if hasPLocks {
                    Button(l10n.t("step.ctxClearPLocks", absStep + 1)) {
                        store.performUndoableEdit(l10n.t("step.ctxClearPLocks", absStep + 1)) {
                            store.bridge.clearStepPLocks(forTrack: trackIdx, step: absStep)
                            store.refreshSnapshots()
                        }
                    }
                }
                Divider()
                Menu(l10n.t("step.ctxStepRepeatMenu", stepSnap.stepRepeat)) {
                    ForEach(1...4, id: \.self) { r in
                        Button(l10n.t("step.ctxRepeatItem", r)) {
                            store.bridge.setStepRepeat(r, forTrack: trackIdx, step: absStep)
                            store.refreshSnapshots()
                        }
                    }
                }
                Button(l10n.t(hasColor ? "step.ctxRemoveColor" : "step.ctxAddColor")) {
                    store.bridge.setStepColor(!hasColor, forTrack: trackIdx, step: absStep)
                    store.refreshSnapshots()
                }
                Button(l10n.t("step.ctxResetShift")) {
                    store.performUndoableEdit(l10n.t("step.ctxResetShift")) {
                        store.bridge.setStepShiftTiming(0, forTrack: trackIdx, step: absStep)
                        store.refreshSnapshots()
                    }
                }
            }

            Text(Self.shiftSubLabels[index] ?? (index < 8 ? "\(index + 1)" : "⌥\(index - 7)"))
                .font(.system(size: 8, weight: Self.shiftSubLabels[index] != nil ? .bold : .medium, design: .monospaced))
                .foregroundColor(isShiftOptionLit(index) ? DSTheme.ledBlue : DSTheme.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private func canActivate(_ index: Int) -> Bool {
        if store.shiftHeld { return Self.shiftSubLabels[index] != nil }
        switch store.copyEraseMode {
        case .eraseSelectBank, .copyBankSelectDest: return index < 4
        case .eraseSelectPattern, .copyPatternSelectDest, .eraseSelectSong: return true
        default: return store.mode != .bank || store.lastStepHeld || store.isColorModeActive || index < 4
        }
    }

    private func accessibilityLabel(for index: Int, absoluteStep: Int) -> String {
        if store.shiftHeld, let option = Self.shiftSubLabels[index] { return option }
        switch store.copyEraseMode {
        case .eraseSelectBank, .copyBankSelectDest: return l10n.t("a11y.bank", store.bankLetter(index))
        case .eraseSelectPattern, .copyPatternSelectDest: return l10n.t("a11y.pattern", index + 1)
        case .eraseSelectSong: return l10n.t("a11y.song", index + 1)
        default: break
        }
        switch store.mode {
        case .bank: return l10n.t("a11y.bank", store.bankLetter(index))
        case .pattern: return l10n.t("a11y.pattern", index + 1)
        case .song: return l10n.t("a11y.song", index + 1)
        case .step, .accent: return l10n.t("a11y.step", absoluteStep + 1)
        }
    }

    private func accessibilityValue(for step: DrumSoupStepSnapshot, inLength: Bool, selected: Bool) -> String {
        switch store.mode {
        case .bank, .pattern, .song: return ""
        case .step, .accent: break
        }
        var state = [l10n.t(step.active ? "a11y.on" : "a11y.off")]
        if !inLength { state.append(l10n.t("a11y.outsidePattern")) }
        if step.accent { state.append(l10n.t("step.legendAccent")) }
        if step.color { state.append(l10n.t("step.legendColor")) }
        if !step.plocks.isEmpty { state.append(l10n.t("a11y.lockedParameters", step.plocks.count)) }
        if step.stepRepeat > 1 { state.append(l10n.t("a11y.stepRepeat", step.stepRepeat)) }
        if step.shiftTiming != 0 { state.append(l10n.t("a11y.stepShift", step.shiftTiming)) }
        if selected { state.append(l10n.t("a11y.selected")) }
        return state.joined(separator: ", ")
    }

    private func isShiftOptionLit(_ index: Int) -> Bool {
        switch index {
        case 0: return store.patternSnapshot.timeDivision == DSTimeDiv1_8
        case 1: return store.patternSnapshot.timeDivision == DSTimeDiv1_8T
        case 2: return store.patternSnapshot.timeDivision == DSTimeDiv1_16
        case 3: return store.patternSnapshot.timeDivision == DSTimeDiv1_16T
        case 4: return store.patternSnapshot.timeDivision == DSTimeDiv1_32
        case 8: return store.value(for: DSParamTouchStripMode) >= 0.5
        case 13: return store.settingsSnapshot.waitToLoadPattern
        case 14: return store.settingsSnapshot.globalBPM
        case 15: return store.patternSnapshot.polyrhythm
        default: return false
        }
    }

    private func ledColors(index: Int, step: DrumSoupStepSnapshot, hasColor: Bool,
                           inLength: Bool) -> (Color, Color, Color, Color) {
        let baseTop = Color(white: (index % 4 == 0 && inLength) ? 0.22 : 0.17)
        let baseBot = Color(white: (index % 4 == 0 && inLength) ? 0.13 : 0.10)
        let baseStroke = Color.white.opacity(0.14)

        if store.shiftHeld && isShiftOptionLit(index) {
            return (DSTheme.ledBlue, DSTheme.ledBlue.opacity(0.35), DSTheme.ledBlue.opacity(0.16), DSTheme.ledBlue)
        }

        if store.isColorModeActive {
            if hasColor {
                return (DSTheme.impactOrange, DSTheme.impactOrange.opacity(0.38), DSTheme.impactOrange.opacity(0.16), DSTheme.impactOrange)
            }
            return (.clear, baseTop, baseBot, baseStroke)
        }

        switch store.mode {
        case .bank:
            if index < 4 {
                if index == store.activeBank {
                    return (DSTheme.ledAmber, DSTheme.ledAmber.opacity(0.38), DSTheme.ledAmber.opacity(0.15), DSTheme.ledAmber)
                } else if index == store.pendingBank {
                    return (DSTheme.ledBlue, DSTheme.ledBlue.opacity(0.35), DSTheme.ledBlue.opacity(0.14), DSTheme.ledBlue)
                } else if store.bridge.bankHasEvents(index) {
                    return (DSTheme.ledRed.opacity(0.75), baseTop, baseBot, DSTheme.ledRed.opacity(0.45))
                }
            }
            return (.clear, baseTop, baseBot, baseStroke)

        case .pattern:
            if index == store.activePattern {
                return (DSTheme.ledBlue, DSTheme.ledBlue.opacity(0.38), DSTheme.ledBlue.opacity(0.15), DSTheme.ledBlue)
            } else if index == store.pendingPattern {
                return (DSTheme.ledAmber, DSTheme.ledAmber.opacity(0.35), DSTheme.ledAmber.opacity(0.14), DSTheme.ledAmber)
            } else if store.bridge.patternHasEvents(inBank: store.activeBank, pattern: index) {
                return (DSTheme.ledRed.opacity(0.7), baseTop, baseBot, DSTheme.ledRed.opacity(0.45))
            }
            return (.clear, baseTop, baseBot, baseStroke)

        case .song:
            if index == store.activeSong {
                return (DSTheme.ledBlue, DSTheme.ledBlue.opacity(0.38), DSTheme.ledBlue.opacity(0.15), DSTheme.ledBlue)
            } else if index < store.currentSongEntries.count {
                return (DSTheme.ledRed, DSTheme.ledRed.opacity(0.28), DSTheme.ledRed.opacity(0.12), DSTheme.ledRed)
            }
            return (.clear, baseTop, baseBot, baseStroke)

        case .step, .accent:
            if step.active {
                let c: Color = step.accent ? DSTheme.ledRed : DSTheme.ledBlue
                return (c, c.opacity(0.34), c.opacity(0.14), c.opacity(0.85))
            }
            return (.clear, baseTop, baseBot, baseStroke)
        }
    }
}

private struct StepPlayheadOverlay: View {
    @ObservedObject var telemetry: DrumSoupTelemetry
    let absStep: Int
    let trackIdx: Int
    let polyrhythm: Bool
    let isSongMode: Bool
    let songSlotIndex: Int

    var body: some View {
        let active: Bool = {
            guard telemetry.isPlaying else { return false }
            if isSongMode {
                return telemetry.currentSongStep == songSlotIndex
            }
            let cur = polyrhythm ? telemetry.currentTrackSteps[trackIdx] : telemetry.currentMasterStep
            return cur == absStep
        }()

        if active {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(DSTheme.ledPurple.opacity(0.42))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.6)
                )
        }
    }
}
