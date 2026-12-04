import SwiftUI

public struct TopControlBar: View {
    @ObservedObject public var store: DrumSoupStore
    @ObservedObject public var keyboard: DrumSoupKeyboardController
    @ObservedObject private var l10n = LocalizationManager.shared
    var compact = false

    public var body: some View {
        let distOn = store.value(for: DSParamMasterDistortionOn) >= 0.5
        ModuleCard(glowColor: distOn ? DSTheme.impactOrange : DSTheme.ledBlue.opacity(0.32)) {
            Group {
                if compact {
                    VStack(spacing: 5) {
                        HStack(alignment: .center, spacing: 11) {
                            clockAndTransport
                            Spacer(minLength: 0)
                        }
                        Divider()
                        HStack(alignment: .center, spacing: 11) {
                            editAndOutput
                            Spacer(minLength: 0)
                        }
                    }
                } else {
                    HStack(alignment: .center, spacing: 11) {
                        clockAndTransport
                        verticalGrooveDivider
                        editAndOutput
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, compact ? 6 : 9)
        }
    }

    @ViewBuilder private var clockAndTransport: some View {
        oledAndTempoSection
        verticalGrooveDivider
        transportAndModesSection
    }

    @ViewBuilder private var editAndOutput: some View {
        editAndGrooveSection
        verticalGrooveDivider
        outputAndTouchStripSection
    }

    private func storeGesture(_ editing: Bool, parameter: DrumSoupParamID, enabled: Bool = true) {
        if editing {
            if enabled { store.beginParameterGesture(parameter) }
        } else {
            store.endParameterGesture(parameter)
        }
    }

    private var verticalGrooveDivider: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [.clear, Color.white.opacity(0.14), Color.black.opacity(0.55), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1.5, height: compact ? 72 : 102)
    }

    // MARK: - 1. OLED Display + Tempo
    private var oledAndTempoSection: some View {
        VStack(spacing: compact ? 3 : 6) {
            OLEDLiveDisplay(
                telemetry: store.telemetry,
                displayText: store.tempoDisplayString,
                isOverride: store.displayOverrideText != nil,
                compact: compact
            )

            HStack(spacing: 7) {
                KnobView(
                    label: "Rate/Fine",
                    value: store.value(for: DSParamTempoBPM),
                    minVal: 30,
                    maxVal: 300,
                    size: compact ? 28 : 36,
                    accentColor: DSTheme.impactOrange,
                    isFocused: store.focusZone == .globalGroove && store.focusedParamID == DSParamTempoBPM,
                    valueFormatter: { String(format: "%.1f", $0) },
                    onChange: { v in
                        let val = store.shiftHeld ? v : round(v)
                        store.setParameter(DSParamTempoBPM, value: val, allowPLock: false)
                    },
                    onDoubleTap: { store.setParameter(DSParamTempoBPM, value: 120, allowPLock: false) },
                    onEditingChanged: { storeGesture($0, parameter: DSParamTempoBPM) }
                )

                HardwareButton(
                    title: "Tap",
                    subLabel: compact ? nil : "Tempo",
                    keyHint: keyboard.keyLabel(for: .tapTempo),
                    isLit: false,
                    width: 48,
                    height: 28
                ) {
                    store.tapTempo()
                }
            }
        }
    }

    // MARK: - 2. Transport & Modes
    private var transportAndModesSection: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 9) {
            HStack(spacing: 6) {
                HardwareButton(
                    title: "●",
                    subLabel: store.settingsSnapshot.unquantizedRecord ? "Unquant" : "Rec",
                    keyHint: keyboard.keyLabel(for: .record),
                    isLit: store.isRecording || store.songRecording,
                    litColor: DSTheme.ledRed,
                    width: 52,
                    height: compact ? 24 : 30
                ) {
                    store.pressRecord()
                }

                HardwareButton(
                    title: "■",
                    subLabel: "Stop",
                    keyHint: keyboard.keyLabel(for: .stop),
                    isLit: !store.isPlaying,
                    litColor: Color.white.opacity(0.65),
                    width: 52,
                    height: compact ? 24 : 30
                ) {
                    store.pressStop()
                }

                HardwareButton(
                    title: store.isPlaying ? "❚❚" : "▶",
                    subLabel: "Play",
                    keyHint: keyboard.keyLabel(for: .playPause),
                    isLit: store.isPlaying,
                    litColor: DSTheme.ledGreen,
                    width: 56,
                    height: compact ? 24 : 30
                ) {
                    store.togglePlayPause()
                }

                Spacer().frame(width: 2)

                VStack(spacing: 3) {
                    HStack(spacing: 6) {
                        ledIndicator("INT", lit: store.settingsSnapshot.syncMode == DSSyncInternal, color: .white)
                        ledIndicator("HOST", lit: store.settingsSnapshot.syncMode == DSSyncHost, color: DSTheme.ledBlue)
                    }
                    .frame(height: 18)
                    HardwareButton(
                        title: "Sync",
                        isLit: store.settingsSnapshot.syncMode == DSSyncHost,
                        litColor: DSTheme.ledBlue,
                        width: 60,
                        height: 22
                    ) {
                        store.settingsSnapshot.syncMode = (store.settingsSnapshot.syncMode == DSSyncInternal) ? DSSyncHost : DSSyncInternal
                        store.bridge.applyDeviceSettings(store.settingsSnapshot)
                        store.statusBanner = l10n.t(store.settingsSnapshot.syncMode == DSSyncHost ? "status.syncHost" : "status.syncInternal")
                    }
                }
            }

            HStack(spacing: 5) {
                modeBtn(.song,    hint: keyboard.keyLabel(for: .modeSong),    litColor: DSTheme.ledPurple)
                modeBtn(.bank,    hint: keyboard.keyLabel(for: .modeBank),    litColor: DSTheme.ledAmber)
                modeBtn(.pattern, hint: keyboard.keyLabel(for: .modePattern), litColor: DSTheme.ledBlue)
                modeBtn(.step,    hint: keyboard.keyLabel(for: .modeStep),    litColor: DSTheme.ledBlue)
                modeBtn(.accent,  hint: keyboard.keyLabel(for: .modeAccent),  litColor: DSTheme.ledRed)
            }
        }
    }

    private func modeBtn(_ m: DrumSoupMode, hint: String, litColor: Color) -> some View {
        HardwareButton(
            title: m.rawValue,
            keyHint: hint,
            isLit: store.mode == m,
            litColor: litColor,
            width: 51,
            height: compact ? 23 : 27
        ) {
            store.pressModeButton(m)
        }
    }

    // MARK: - 3. Edit, Groove & Step Groups
    private var editAndGrooveSection: some View {
        HStack(alignment: .center, spacing: 9) {
            VStack(spacing: 4) {
                HardwareButton(
                    title: "Erase",
                    keyHint: keyboard.keyLabel(for: .toggleErase),
                    isLit: isEraseMode,
                    litColor: DSTheme.ledRed,
                    width: 64,
                    height: compact ? 19 : 24
                ) {
                    store.pressEraseButton()
                }
                HardwareButton(
                    title: "Copy",
                    isLit: isCopyMode,
                    litColor: DSTheme.ledAmber,
                    width: 64,
                    height: compact ? 19 : 24
                ) {
                    store.pressCopyButton()
                }
                HardwareButton(
                    title: "Save",
                    isLit: store.saveHeld,
                    litColor: DSTheme.ledGreen,
                    width: 64,
                    height: compact ? 19 : 24
                ) {
                    store.saveHeld.toggle()
                    store.statusBanner = l10n.t(store.saveHeld ? "status.saveActive" : "status.saveCancelled")
                }
            }

            HStack(spacing: 6) {
                VStack(spacing: 3) {
                    KnobView(
                        label: adjustingShift ? "Shift T." : "Swing",
                        value: currentSwingDisplayValue,
                        minVal: adjustingShift ? -50 : 50,
                        maxVal: adjustingShift ? 50 : 75,
                        size: compact ? 28 : 36,
                        accentColor: DSTheme.ledBlue,
                        isFocused: store.focusZone == .globalGroove && store.focusedParamID == DSParamGlobalSwing,
                        valueFormatter: { "\(Int(round($0)))%" },
                        onChange: { value in
                            store.setSwingValue(adjustingShift ? 62.5 + value / 4 : value)
                        },
                        onDoubleTap: { store.setSwingValue(adjustingShift ? 62.5 : 50) },
                        onEditingChanged: {
                            storeGesture($0, parameter: DSParamGlobalSwing,
                                         enabled: !store.swingCurrentTrackMode && !adjustingShift)
                        },
                        accessibilityName: l10n.t(adjustingShift ? "a11y.shiftTiming" : "top.swing")
                    )
                    HardwareButton(
                        title: "Track",
                        isLit: store.swingCurrentTrackMode,
                        litColor: DSTheme.ledBlue,
                        width: 46,
                        height: 19
                    ) {
                        store.toggleSwingCurrentTrack()
                    }
                }

                VStack(spacing: 3) {
                    KnobView(
                        label: "Random",
                        value: currentRandomDisplayValue,
                        minVal: 0,
                        maxVal: 100,
                        size: compact ? 28 : 36,
                        accentColor: DSTheme.ledPurple,
                        isFocused: store.focusZone == .globalGroove && store.focusedParamID == DSParamGlobalRandom,
                        valueFormatter: { "\(Int(round($0)))%" },
                        onChange: { store.setRandomValue($0) },
                        onDoubleTap: { store.setRandomValue(0) },
                        onEditingChanged: {
                            storeGesture($0, parameter: DSParamGlobalRandom, enabled: !store.randomCurrentTrackMode)
                        }
                    )
                    HardwareButton(
                        title: "Track",
                        isLit: store.randomCurrentTrackMode,
                        litColor: DSTheme.ledPurple,
                        width: 46,
                        height: 19
                    ) {
                        store.toggleRandomCurrentTrack()
                    }
                }
            }

            VStack(spacing: 5) {
                StepGroupLEDsView(
                    telemetry: store.telemetry,
                    patternLength: store.patternSnapshot.length,
                    currentStepGroup: store.currentStepGroup
                ) { grp in
                    store.patternFollow = false
                    store.currentStepGroup = grp
                }

                HStack(spacing: 4) {
                    HardwareButton(
                        title: "<<",
                        keyHint: keyboard.keyLabel(for: .stepGroupPrev),
                        isLit: store.patternFollow,
                        litColor: DSTheme.ledBlue,
                        width: 54,
                        height: 24
                    ) {
                        store.stepGroupPrev()
                    }
                    HardwareButton(
                        title: ">>",
                        keyHint: keyboard.keyLabel(for: .stepGroupNext),
                        isLit: store.patternFollow,
                        litColor: DSTheme.ledBlue,
                        width: 54,
                        height: 24
                    ) {
                        store.stepGroupNext()
                    }
                }

                HStack(spacing: 4) {
                    HardwareButton(
                        title: "Follow",
                        keyHint: keyboard.keyLabel(for: .togglePatternFollow),
                        isLit: store.patternFollow,
                        litColor: DSTheme.ledBlue,
                        width: 58,
                        height: 23
                    ) {
                        store.togglePatternFollow()
                    }
                    HardwareButton(
                        title: "Last",
                        keyHint: keyboard.keyLabel(for: .holdLastStep),
                        isLit: store.lastStepHeld,
                        litColor: DSTheme.impactOrange,
                        width: 50,
                        height: 23
                    ) {
                        store.lastStepHeld.toggle()
                        store.statusBanner = l10n.t(store.lastStepHeld ? "status.lastStepActive" : "status.lastStepEnded")
                    }
                }
            }
        }
    }

    // MARK: - 4. Output Circuit & Touch-Strip
    private var outputAndTouchStripSection: some View {
        let distOn = store.value(for: DSParamMasterDistortionOn) >= 0.5
        return VStack(alignment: .leading, spacing: compact ? 2 : 6) {
            HStack(spacing: 7) {
                KnobView(
                    label: "Distortion",
                    value: store.value(for: DSParamMasterDistortion),
                    minVal: 0,
                    maxVal: 1,
                    size: compact ? 28 : 36,
                    accentColor: distOn ? DSTheme.impactOrange : DSTheme.textSecondary,
                    isPLocked: store.isPLocked(DSParamMasterDistortion),
                    isFocused: store.focusZone == .globalGroove && store.focusedParamID == DSParamMasterDistortion,
                    onChange: { store.setParameter(DSParamMasterDistortion, value: $0) },
                    onDoubleTap: { store.resetParameterToDefaultOrRemovePLock(DSParamMasterDistortion) },
                    onEditingChanged: { storeGesture($0, parameter: DSParamMasterDistortion) }
                )

                HardwareButton(
                    title: "Drive",
                    subLabel: compact ? nil : "Dist On",
                    keyHint: keyboard.keyLabel(for: .toggleDistortion),
                    isLit: distOn,
                    litColor: DSTheme.impactOrange,
                    width: 48,
                    height: 26
                ) {
                    store.toggleSwitchParameter(DSParamMasterDistortionOn)
                }

                KnobView(
                    label: "Master",
                    value: store.value(for: DSParamMasterLevel),
                    minVal: 0,
                    maxVal: 1,
                    size: compact ? 28 : 36,
                    accentColor: .white,
                    isFocused: store.focusZone == .globalGroove && store.focusedParamID == DSParamMasterLevel,
                    onChange: { store.setParameter(DSParamMasterLevel, value: $0, allowPLock: false) },
                    onDoubleTap: { store.resetParameterToDefaultOrRemovePLock(DSParamMasterLevel) },
                    onEditingChanged: { storeGesture($0, parameter: DSParamMasterLevel) }
                )

                OutputPeakMeterView(telemetry: store.telemetry)
                    .frame(height: compact ? 34 : 50, alignment: .top)
            }

            // Capacitive Touch-Strip
            VStack(spacing: 3) {
                HStack(spacing: 4) {
                    let isRoller = store.value(for: DSParamTouchStripMode) >= 0.5
                    Button {
                        store.toggleSwitchParameter(DSParamTouchStripMode, allowPLock: false)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(isRoller ? DSTheme.impactOrange : DSTheme.ledBlue)
                                .frame(width: 5, height: 5)
                            Text(isRoller ? "ROLLER" : "LOOPER")
                                .font(.system(size: 8.5, weight: .black, design: .monospaced))
                                .foregroundColor(isRoller ? DSTheme.impactOrange : DSTheme.ledBlue)
                            KeycapBadge(keyboard.keyLabel(for: .toggleRollerLooper))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Text("RIBBON / REPEAT")
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundColor(DSTheme.textMuted)
                }

                HStack(spacing: 3) {
                    let labels = ["1/4", "1/8", "1/16", "1/32"]
                    let actions: [KeyboardAction] = [.strip1_4, .strip1_8, .strip1_16, .strip1_32]
                    let activeSeg = Int(round(store.value(for: DSParamTouchStripSeg)))
                    let pLockRepeat: Int = {
                        if let stIdx = store.activePLockStepIndex {
                            return store.patternSnapshot.tracks[Int(store.selectedTrack.rawValue)].steps[stIdx].stepRepeat
                        }
                        return 0
                    }()

                    ForEach(0..<4, id: \.self) { i in
                        let seg = i + 1
                        let lit = (activeSeg == seg) || (pLockRepeat == seg)
                        let stripTint = (pLockRepeat == seg) ? DSTheme.ledCyanPLock : DSTheme.impactOrange

                        ZStack {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: lit
                                            ? [stripTint.opacity(0.45), stripTint.opacity(0.18)]
                                            : [Color(red: 0.05, green: 0.06, blue: 0.08), Color(red: 0.09, green: 0.10, blue: 0.13)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(lit ? stripTint : Color.white.opacity(0.15), lineWidth: lit ? 1.4 : 0.9)
                                )

                            VStack(spacing: 2) {
                                Text(labels[i])
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(lit ? .white : DSTheme.textPrimary)
                                KeycapBadge(keyboard.keyLabel(for: actions[i]), accent: lit ? .white : DSTheme.textMuted)
                            }
                        }
                        .frame(width: 50, height: compact ? 28 : 35)
                        .contentShape(Rectangle())
                        .accessibilityRepresentation {
                            Button {
                                store.setTouchStripSegment(store.activePLockStepIndex == nil && lit ? 0 : seg)
                            } label: {
                                Text(l10n.t("a11y.touchStrip", labels[i]))
                            }
                            .accessibilityValue(l10n.t(lit ? "a11y.on" : "a11y.off"))
                        }
                        .modifier(TouchStripPress(
                            onPress: {
                                store.setTouchStripSegment(seg)
                                return store.activePLockStepIndex == nil
                            },
                            onRelease: { store.setParameter(DSParamTouchStripSeg, value: 0, allowPLock: false) }
                        ))
                    }
                }
            }
        }
    }

    private func ledIndicator(_ text: String, lit: Bool, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(text)
                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                .foregroundColor(lit ? color : DSTheme.textMuted)
                .fixedSize(horizontal: true, vertical: false)
            Circle()
                .fill(lit ? color : Color.white.opacity(0.14))
                .frame(width: 5.5, height: 5.5)
        }
    }

    private var adjustingShift: Bool {
        store.activePLockStepIndex != nil || store.shiftHeld
    }

    private var currentSwingDisplayValue: Float {
        let track = store.patternSnapshot.tracks[Int(store.selectedTrack.rawValue)]
        if adjustingShift {
            return Float(track.steps[store.activePLockStepIndex ?? 0].shiftTiming)
        }
        return store.swingCurrentTrackMode ? track.swing : store.value(for: DSParamGlobalSwing)
    }

    private var currentRandomDisplayValue: Float {
        let tr = store.patternSnapshot.tracks[Int(store.selectedTrack.rawValue)]
        return store.randomCurrentTrackMode ? tr.randomAmount : store.value(for: DSParamGlobalRandom)
    }

    private var isEraseMode: Bool {
        switch store.copyEraseMode {
        case .eraseSelectTarget, .eraseSelectBank, .eraseSelectPattern, .eraseSelectSong: return true
        default: return false
        }
    }

    private var isCopyMode: Bool {
        switch store.copyEraseMode {
        case .copySelectSource, .copyTrackSelectDest, .copyPatternSelectDest, .copyBankSelectDest: return true
        default: return false
        }
    }
}

private struct TouchStripPress: ViewModifier {
    let onPress: () -> Bool
    let onRelease: () -> Void
    @GestureState private var gestureActive = false
    @State private var held = false
    @State private var liveSegment = false

    func body(content: Content) -> some View {
        content
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($gestureActive) { _, active, _ in active = true }
                    .onChanged { _ in
                        guard !held else { return }
                        held = true
                        liveSegment = onPress()
                    }
                    .onEnded { _ in release() }
            )
            .onChange(of: gestureActive) { _, active in
                if !active { release() }
            }
            .onDisappear { release() }
    }

    private func release() {
        held = false
        if liveSegment { onRelease() }
        liveSegment = false
    }
}

// MARK: - Isolated High-Frequency Telemetry Leaf Views (Zero Parent Re-Renders!)

private struct OLEDLiveDisplay: View {
    @ObservedObject var telemetry: DrumSoupTelemetry
    let displayText: String
    let isOverride: Bool
    var compact = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.03, green: 0.04, blue: 0.06), Color(red: 0.06, green: 0.075, blue: 0.10)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(DSTheme.iridescentGradient.opacity(0.35), lineWidth: 1)
                )

            VStack(spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    let onBeat = telemetry.isPlaying && (telemetry.currentMasterStep % 4 == 0)
                    Circle()
                        .fill(onBeat ? DSTheme.impactOrange : Color.white.opacity(0.16))
                        .frame(width: 6, height: 6)

                    Text(displayText)
                        .font(.system(size: compact ? 15 : 18, weight: .bold, design: .monospaced))
                        .foregroundColor(isOverride ? DSTheme.ledCyanPLock : DSTheme.impactOrange)

                    Text("BPM")
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundColor(DSTheme.textMuted)
                }

                // GPU Canvas 10-band reactive OP-1 OLED bar graph
                Canvas { ctx, sz in
                    let count = 10
                    let gap: CGFloat = 2.5
                    let barW = (sz.width - gap * CGFloat(count - 1)) / CGFloat(count)
                    for i in 0..<count {
                        let inst = DrumSoupInstrumentID(rawValue: Int32(i))
                        let level = max(0.14, telemetry.padFlashLevels[i])
                        let h = CGFloat(level) * sz.height
                        let x = CGFloat(i) * (barW + gap)
                        let rect = CGRect(x: x, y: sz.height - h, width: barW, height: h)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(DSTheme.accentColor(for: inst)))
                    }
                }
                .frame(width: compact ? 76 : 92, height: compact ? 9 : 14)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        }
        .frame(width: compact ? 94 : 112, height: compact ? 36 : 46)
    }
}

private struct OutputPeakMeterView: View {
    @ObservedObject var telemetry: DrumSoupTelemetry

    var body: some View {
        Canvas { ctx, sz in
            let segs = 8
            let gap: CGFloat = 2
            let h = (sz.height - gap * CGFloat(segs - 1)) / CGFloat(segs)
            let w: CGFloat = 4.5
            for ch in 0..<2 {
                let x = CGFloat(ch) * (w + 2)
                let lvl = telemetry.peakMeterMix * (ch == 0 ? 1.0 : 0.96)
                for seg in 0..<segs {
                    let y = sz.height - CGFloat(seg + 1) * h - CGFloat(seg) * gap
                    let lit = lvl > Float(seg) / Float(segs)
                    let c: Color = seg >= 7 ? DSTheme.ledRed : (seg >= 5 ? DSTheme.ledAmber : DSTheme.ledGreen)
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 1.5),
                             with: .color(lit ? c : Color.white.opacity(0.09)))
                }
            }
        }
        .frame(width: 12, height: 42)
    }
}

private struct StepGroupLEDsView: View {
    @ObservedObject var telemetry: DrumSoupTelemetry
    let patternLength: Int
    let currentStepGroup: Int
    let onSelectGroup: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<4, id: \.self) { grp in
                let playingGrp = telemetry.currentMasterStep / 16
                let lastGrp = max(0, (patternLength - 1) / 16)
                let isCur = (grp == currentStepGroup)
                let isPlay = (telemetry.isPlaying && grp == playingGrp)
                let color: Color = (isPlay && grp == lastGrp) ? DSTheme.ledPurple :
                                   isPlay ? DSTheme.ledRed :
                                   (grp == lastGrp ? .white : (isCur ? DSTheme.ledBlue : Color.white.opacity(0.18)))
                Button {
                    onSelectGroup(grp)
                } label: {
                    VStack(spacing: 2) {
                        Text("\((grp + 1) * 16)")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundColor(isCur ? .white : DSTheme.textMuted)
                            .fixedSize()
                        Capsule()
                            .fill(color)
                            .frame(width: 16, height: 5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel(LocalizationManager.shared.t("step.rangeLabel", grp * 16 + 1, (grp + 1) * 16))
                .accessibilityAddTraits(isCur ? .isSelected : [])
            }
        }
    }
}
