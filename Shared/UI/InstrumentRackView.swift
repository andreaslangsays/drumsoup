import SwiftUI

public struct InstrumentRackView: View {
    @ObservedObject public var store: DrumSoupStore
    @ObservedObject public var keyboard: DrumSoupKeyboardController

    @ObservedObject private var l10n = LocalizationManager.shared
    var compact = false

    private struct InstrumentStrip: Identifiable {
        let instrument: DrumSoupInstrumentID
        let title: String
        let padLabel: String
        let keyAction: KeyboardAction
        let accent: Color
        let colorLabel: String
        let colorPID: DrumSoupParamID
        let knobPairs: [[(DrumSoupParamID, String)]]

        var id: Int32 { instrument.rawValue }
    }

    private static let strips: [InstrumentStrip] = [
        InstrumentStrip(
            instrument: DSInstrumentKick,
            title: "KICK",
            padLabel: "KICK",
            keyAction: .padKick,
            accent: DSTheme.accentKick,
            colorLabel: "DRIVE",
            colorPID: DSParamKickColor,
            knobPairs: [
                [(DSParamKickDecay, "Decay"), (DSParamKickPitch, "Pitch")],
                [(DSParamKickPunch, "Punch"), (DSParamKickSub, "Sub")],
                [(DSParamKickLevel, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentSnare1,
            title: "SNARE 1",
            padLabel: "SN 1",
            keyAction: .padSnare1,
            accent: DSTheme.accentSnare1,
            colorLabel: "BODY",
            colorPID: DSParamSnare1Color,
            knobPairs: [
                [(DSParamSnare1Decay, "Decay"), (DSParamSnare1ToneSnap, "Tn/Sn")],
                [(DSParamSnare1Pitch, "Pitch")],
                [(DSParamSnare1Level, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentSnare2,
            title: "SNARE 2",
            padLabel: "SN 2",
            keyAction: .padSnare2,
            accent: DSTheme.accentSnare2,
            colorLabel: "CLAP",
            colorPID: DSParamSnare2Color,
            knobPairs: [
                [(DSParamSnare2Decay, "Decay"), (DSParamSnare2Tone, "Tone")],
                [(DSParamSnare2Pitch, "Pitch")],
                [(DSParamSnare2Level, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentTomHi,
            title: "TOM HI",
            padLabel: "TOM H",
            keyAction: .padTomHi,
            accent: DSTheme.accentTom,
            colorLabel: "DECAY+",
            colorPID: DSParamTomHiColor,
            knobPairs: [
                [(DSParamTomHiPitch, "Pitch"), (DSParamTomHiDecay, "Decay")],
                [(DSParamTomHiSweep, "Sweep")],
                [(DSParamTomHiLevel, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentTomLow,
            title: "TOM LOW",
            padLabel: "TOM L",
            keyAction: .padTomLow,
            accent: Color(red: 0.94, green: 0.62, blue: 0.16),
            colorLabel: "DECAY+",
            colorPID: DSParamTomLowColor,
            knobPairs: [
                [(DSParamTomLowPitch, "Pitch"), (DSParamTomLowDecay, "Decay")],
                [(DSParamTomLowSweep, "Sweep")],
                [(DSParamTomLowLevel, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentCymbal,
            title: "CYMBAL",
            padLabel: "CYM",
            keyAction: .padCymbal,
            accent: DSTheme.accentCym,
            colorLabel: "CYM TONE",
            colorPID: DSParamCymColor,
            knobPairs: [
                [(DSParamCymDecay, "Cym Dcy"), (DSParamCymTone, "Tone")],
                [(DSParamCymPitch, "Pitch")],
                [(DSParamCymLevel, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentCowbell,
            title: "COWBELL",
            padLabel: "COW",
            keyAction: .padCowbell,
            accent: Color(red: 0.40, green: 0.64, blue: 1.00),
            colorLabel: "RING",
            colorPID: DSParamCowColor,
            knobPairs: [
                [(DSParamCowPitch, "Pitch"), (DSParamCowDecay, "Decay")],
                [(DSParamCowTone, "Tone")],
                [(DSParamCowLevel, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentClosedHat,
            title: "CL. HAT",
            padLabel: "CH",
            keyAction: .padClosedHat,
            accent: DSTheme.accentCH,
            colorLabel: "CH DECAY",
            colorPID: DSParamClosedHatColor,
            knobPairs: [
                [(DSParamClosedHatTone, "Hats Tn"), (DSParamClosedHatDecay, "Decay")],
                [(DSParamClosedHatMetal, "Metal")],
                [(DSParamClosedHatLevel, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentOpenHat,
            title: "OP. HAT",
            padLabel: "OH",
            keyAction: .padOpenHat,
            accent: DSTheme.accentOH,
            colorLabel: "HARMONICS",
            colorPID: DSParamOpenHatColor,
            knobPairs: [
                [(DSParamOpenHatDecay, "OH Dcy"), (DSParamOpenHatTone, "Tone")],
                [(DSParamOpenHatMetal, "Metal")],
                [(DSParamOpenHatLevel, "Level")]
            ]
        ),

        InstrumentStrip(
            instrument: DSInstrumentFM,
            title: "FM DRUM",
            padLabel: "FM",
            keyAction: .padFM,
            accent: DSTheme.accentFM,
            colorLabel: "PITCH ENV",
            colorPID: DSParamFMColor,
            knobPairs: [
                [(DSParamFMModPitch, "Mod"), (DSParamFMAmount, "FM Amt")],
                [(DSParamFMDecay, "Decay"), (DSParamFMCarrierPitch, "Carrier")],
                [(DSParamFMFeedback, "Grit"), (DSParamFMLevel, "Level")]
            ]
        ),
    ]

    public var body: some View {
        if compact {
            compactRack
        } else {
            HStack(alignment: .top, spacing: 5) {
                leftUtilityStrip.frame(width: 84)
                ForEach(Self.strips) { strip in
                    instrumentStrip(strip)
                }
            }
        }
    }

    private var compactRack: some View {
        let strip = Self.strips[Int(store.selectedTrack.rawValue)]
        return ModuleCard(glowColor: strip.accent.opacity(0.45)) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    ForEach(Self.strips) { strip in
                        pad(for: strip, compact: true)
                    }
                }
                HStack(alignment: .center, spacing: 4) {
                    Picker(l10n.t("rack.track"), selection: Binding(
                        get: { store.selectedTrack },
                        set: { store.selectTrack($0) }
                    )) {
                        ForEach(Self.strips) { strip in
                            Text(DrumSoupParameterCatalog.instrumentNames[Int(strip.id)])
                                .tag(strip.instrument)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(l10n.t("rack.track"))
                    .frame(width: 91)

                    ForEach(strip.knobPairs.flatMap { $0 }, id: \.0.rawValue) { pair in
                        voiceKnob(pair, strip: strip, size: 31)
                    }

                    colorToggle(for: strip)
                        .frame(maxWidth: 59)
                    Spacer(minLength: 0)

                    HardwareButton(title: "Mute", isLit: store.muteModeActive || anyMuted,
                                   litColor: DSTheme.ledRed, width: 43) {
                        store.pressMuteButton()
                    }
                    .accessibilityLabel(l10n.t("a11y.muteMode"))
                    .accessibilityValue(controlState(store.muteModeActive))
                    .accessibilityIdentifier("rack-mute")
                    HardwareButton(title: "Solo", isLit: store.soloModeActive || anySoloed,
                                   litColor: DSTheme.ledAmber, width: 43) {
                        store.pressSoloButton()
                    }
                    .accessibilityLabel(l10n.t("a11y.soloMode"))
                    .accessibilityValue(controlState(store.soloModeActive))
                    .accessibilityIdentifier("rack-solo")
                    HardwareButton(title: "Shift", isLit: store.shiftHeld,
                                   litColor: DSTheme.ledBlue, width: 43) {
                        store.shiftHeld.toggle()
                    }
                    .accessibilityLabel(l10n.t("a11y.shift"))
                    .accessibilityValue(controlState(store.shiftHeld))
                    .accessibilityIdentifier("rack-shift")
                    HardwareButton(title: "Color", isLit: store.isColorModeActive,
                                   litColor: DSTheme.impactOrange, width: 43) {
                        store.pressColorButton()
                    }
                    .accessibilityLabel(l10n.t("a11y.colorMode"))
                    .accessibilityValue(controlState(store.isColorModeActive))
                    .accessibilityIdentifier("rack-color")
                    HardwareButton(title: "Metro", isLit: store.value(for: DSParamMetroOn) >= 0.5,
                                   litColor: DSTheme.ledGreen, width: 43) {
                        store.toggleSwitchParameter(DSParamMetroOn, allowPLock: false)
                    }
                    .accessibilityLabel(l10n.t("a11y.metronome"))
                    .accessibilityValue(controlState(store.value(for: DSParamMetroOn) >= 0.5))
                    .accessibilityIdentifier("rack-metronome")
                    KnobView(
                        label: "Click",
                        value: store.value(for: DSParamMetroVolume),
                        minVal: 0,
                        maxVal: 1,
                        size: 29,
                        accentColor: DSTheme.ledGreen,
                        onChange: { store.setParameter(DSParamMetroVolume, value: $0, allowPLock: false) },
                        onDoubleTap: { store.resetParameterToDefaultOrRemovePLock(DSParamMetroVolume) },
                        onEditingChanged: { editing in
                            if editing { store.beginParameterGesture(DSParamMetroVolume) }
                            else { store.endParameterGesture(DSParamMetroVolume) }
                        }
                    )
                }
            }
            .padding(8)
        }
    }

    // MARK: - Left Utility Strip
    private var leftUtilityStrip: some View {
        ModuleCard(glowColor: store.isColorModeActive ? DSTheme.impactOrange : (store.shiftHeld ? DSTheme.ledBlue : .clear)) {
            VStack(spacing: 7) {
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(store.value(for: DSParamMetroOn) >= 0.5 ? DSTheme.ledGreen : Color.white.opacity(0.18))
                            .frame(width: 5, height: 5)
                        Text("METRO")
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2.5)
                    .background(Color.black.opacity(0.55))
                    .cornerRadius(4)

                    KnobView(
                        label: "Click",
                        value: store.value(for: DSParamMetroVolume),
                        minVal: 0,
                        maxVal: 1,
                        size: 32,
                        accentColor: DSTheme.ledGreen,
                        isFocused: store.focusZone == .globalGroove && store.focusedParamID == DSParamMetroVolume,
                        onChange: { store.setParameter(DSParamMetroVolume, value: $0, allowPLock: false) },
                        onDoubleTap: { store.resetParameterToDefaultOrRemovePLock(DSParamMetroVolume) },
                        onEditingChanged: { editing in
                            if editing { store.beginParameterGesture(DSParamMetroVolume) }
                            else { store.endParameterGesture(DSParamMetroVolume) }
                        }
                    )

                    HardwareButton(
                        title: "On",
                        keyHint: keyboard.keyLabel(for: .toggleMetronome),
                        isLit: store.value(for: DSParamMetroOn) >= 0.5,
                        litColor: DSTheme.ledGreen,
                        width: 64,
                        height: 21
                    ) {
                        store.toggleSwitchParameter(DSParamMetroOn, allowPLock: false)
                    }
                    .accessibilityLabel(l10n.t("a11y.metronome"))
                    .accessibilityValue(controlState(store.value(for: DSParamMetroOn) >= 0.5))
                    .accessibilityIdentifier("rack-metronome")
                }
                .padding(5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.black.opacity(0.32))
                )

                HardwareButton(
                    title: "Mute",
                    subLabel: "⇧ Clear",
                    keyHint: keyboard.keyLabel(for: .toggleMute),
                    isLit: store.muteModeActive || anyMuted,
                    litColor: DSTheme.ledRed,
                    width: 70,
                    height: 26
                ) {
                    store.pressMuteButton()
                }
                .accessibilityLabel(l10n.t("a11y.muteMode"))
                .accessibilityValue(controlState(store.muteModeActive))
                .accessibilityIdentifier("rack-mute")

                HardwareButton(
                    title: "Solo",
                    subLabel: "⇧ Clear",
                    keyHint: keyboard.keyLabel(for: .toggleSolo),
                    isLit: store.soloModeActive || anySoloed,
                    litColor: DSTheme.ledAmber,
                    width: 70,
                    height: 26
                ) {
                    store.pressSoloButton()
                }
                .accessibilityLabel(l10n.t("a11y.soloMode"))
                .accessibilityValue(controlState(store.soloModeActive))
                .accessibilityIdentifier("rack-solo")

                Spacer(minLength: 4)

                Button {
                    store.shiftHeld.toggle()
                } label: {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: store.shiftHeld
                                        ? [DSTheme.ledBlue.opacity(0.5), DSTheme.ledPurple.opacity(0.25)]
                                        : [Color(white: 0.24), Color(white: 0.11)],
                                    center: .topLeading,
                                    startRadius: 2,
                                    endRadius: 30
                                )
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        store.shiftHeld ? AnyShapeStyle(DSTheme.iridescentAngular) : AnyShapeStyle(Color.white.opacity(0.24)),
                                        lineWidth: store.shiftHeld ? 2.0 : 1.1
                                    )
                            )
                        Text("SHIFT")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.t("a11y.shift"))
                .accessibilityValue(controlState(store.shiftHeld))
                .accessibilityIdentifier("rack-shift")

                HardwareButton(
                    title: store.colorLocked ? "Color 🔒" : "Color",
                    subLabel: "⇧ Lock",
                    keyHint: keyboard.keyLabel(for: .modeColor),
                    isLit: store.isColorModeActive,
                    litColor: DSTheme.impactOrange,
                    width: 70,
                    height: 28
                ) {
                    store.pressColorButton()
                }
                .accessibilityLabel(l10n.t("a11y.colorMode"))
                .accessibilityValue(controlState(store.isColorModeActive))
                .accessibilityIdentifier("rack-color")
            }
            .padding(6)
        }
    }

    // MARK: - Unified Independent Instrument Channel Strip
    private func controlState(_ isOn: Bool) -> String {
        l10n.t(isOn ? "a11y.on" : "a11y.off")
    }

    private func instrumentStrip(_ strip: InstrumentStrip) -> some View {
        let instrument = strip.instrument
        let isSelected = store.selectedTrack == instrument
        let idx = Int(strip.id)
        let accent = strip.accent
        let muted = store.value(for: DrumSoupParamID(rawValue: DSParamMuteKick.rawValue + UInt64(strip.id))) >= 0.5
        let soloed = store.value(for: DrumSoupParamID(rawValue: DSParamSoloKick.rawValue + UInt64(strip.id))) >= 0.5

        return VStack(spacing: 5) {
            // Top Channel Header + Quick Mute/Solo badges
            Button {
                store.selectTrack(instrument)
            } label: {
                VStack(spacing: 3) {
                    Capsule()
                        .fill(isSelected ? AnyShapeStyle(DSTheme.iridescentGradient) : AnyShapeStyle(accent.opacity(0.78)))
                        .frame(height: 3.5)

                    HStack(spacing: 3) {
                        Text(strip.title)
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .foregroundColor(isSelected ? .white : DSTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if muted {
                            Text("M")
                                .font(.system(size: 7.5, weight: .black, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 3)
                                .background(Capsule().fill(DSTheme.ledRed))
                        }
                        if soloed {
                            Text("S")
                                .font(.system(size: 7.5, weight: .black, design: .monospaced))
                                .foregroundColor(.black)
                                .padding(.horizontal, 3)
                                .background(Capsule().fill(DSTheme.ledAmber))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isSelected ? accent.opacity(0.28) : Color.black.opacity(0.45))
                    )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(DrumSoupParameterCatalog.instrumentNames[idx])
            .accessibilityValue([
                isSelected ? l10n.t("a11y.selected") : nil,
                muted ? l10n.t("a11y.muted") : nil,
                soloed ? l10n.t("a11y.solo") : nil
            ].compactMap { $0 }.joined(separator: ", "))

            // Compact 2-Column Boutique Knob Grid (3 rows -> all 10 strips align symmetrically!)
            VStack(spacing: 5) {
                ForEach(Array(strip.knobPairs.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 2) {
                        ForEach(row, id: \.0.rawValue) { pair in
                            voiceKnob(pair, strip: strip, size: row.count == 1 ? 38 : 34)
                        }
                    }
                    .frame(height: 56)
                }
            }

            pad(for: strip, compact: false)
            colorToggle(for: strip)
        }
        .padding(6)
        .frame(minWidth: 96, maxWidth: .infinity)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(DSTheme.panelGradient)
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [accent.opacity(0.15), .clear],
                                center: .top,
                                startRadius: 4,
                                endRadius: 190
                            )
                        )
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    isSelected ? AnyShapeStyle(DSTheme.iridescentGradient) : AnyShapeStyle(DSTheme.panelStrokeGradient),
                    lineWidth: isSelected ? 1.6 : 0.9
                )
        )
    }

    private func voiceKnob(_ pair: (DrumSoupParamID, String), strip: InstrumentStrip, size: CGFloat) -> some View {
        let (pid, label) = pair
        let focused = store.focusZone == .soundKnobs && store.focusedParamID == pid && store.selectedTrack == strip.instrument
        return KnobView(
            label: label,
            value: store.value(for: pid),
            minVal: 0,
            maxVal: 1,
            size: size,
            accentColor: strip.accent,
            isPLocked: store.isPLocked(pid),
            isFocused: focused,
            onChange: { store.setParameter(pid, value: $0, allowPLock: true) },
            onDoubleTap: { store.resetParameterToDefaultOrRemovePLock(pid) },
            onEditingChanged: { editing in
                if editing { store.beginParameterGesture(pid) }
                else { store.endParameterGesture(pid) }
            },
            accessibilityName: DrumSoupParameterCatalog.specByID[pid]?.name
        )
    }

    private func pad(for strip: InstrumentStrip, compact: Bool) -> some View {
        GrooveboxPadButton(
            telemetry: store.telemetry,
            instrument: strip.instrument,
            label: strip.padLabel,
            keyLabel: keyboard.keyLabel(for: strip.keyAction),
            accent: strip.accent,
            isSelected: store.selectedTrack == strip.instrument,
            colorHighlight: store.isColorModeActive && store.value(for: strip.colorPID) >= 0.5,
            height: compact ? 38 : 58,
            onPress: { vel, shift, option, ctrl in
                store.handlePadPress(strip.instrument, velocity: vel, forceAccent: shift,
                                     forceColor: option, silentSelect: ctrl)
            },
            onRelease: { store.handlePadRelease(strip.instrument) }
        )
    }

    private func colorToggle(for strip: InstrumentStrip) -> some View {
        let colorOn = store.value(for: strip.colorPID) >= 0.5
        let colorPLocked = store.isPLocked(strip.colorPID)
        return Button {
            store.toggleSwitchParameter(strip.colorPID, allowPLock: true)
        } label: {
            HStack(spacing: 3) {
                if colorPLocked {
                    Circle().fill(DSTheme.ledCyanPLock).frame(width: 5, height: 5)
                }
                Text(strip.colorLabel)
                    .font(.system(size: 7.5, weight: .black, design: .monospaced))
                    .foregroundColor(colorOn ? .black : strip.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background {
                RoundedRectangle(cornerRadius: 4.5)
                    .fill(colorOn ? DSTheme.impactOrange : strip.accent.opacity(0.11))
                    .overlay {
                        RoundedRectangle(cornerRadius: 4.5)
                            .strokeBorder(colorPLocked ? DSTheme.ledCyanPLock : strip.accent.opacity(0.4),
                                          lineWidth: 1)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DrumSoupParameterCatalog.specByID[strip.colorPID]?.name ?? strip.colorLabel)
        .accessibilityValue(l10n.t(colorOn ? "a11y.on" : "a11y.off"))
    }

    private var anyMuted: Bool {
        (0..<10).contains { store.value(for: DrumSoupParamID(rawValue: DSParamMuteKick.rawValue + UInt64($0))) >= 0.5 }
    }

    private var anySoloed: Bool {
        (0..<10).contains { store.value(for: DrumSoupParamID(rawValue: DSParamSoloKick.rawValue + UInt64($0))) >= 0.5 }
    }
}

// MARK: - Responsive Pad Button (Instant Press Firing + Isolated Telemetry Flash!)

private struct GrooveboxPadButton: View {
    @ObservedObject var telemetry: DrumSoupTelemetry
    let instrument: DrumSoupInstrumentID
    let label: String
    let keyLabel: String
    let accent: Color
    let isSelected: Bool
    let colorHighlight: Bool
    let height: CGFloat
    let onPress: (_ velocity: Float, _ shift: Bool, _ option: Bool, _ ctrl: Bool) -> Void
    let onRelease: () -> Void

    @ObservedObject private var l10n = LocalizationManager.shared
    @GestureState private var gestureActive = false
    @State private var isPressed: Bool = false

    var body: some View {
        let idx = Int(instrument.rawValue)
        let flash = max(isPressed ? 0.85 : 0.0, telemetry.padFlashLevels[idx])
        let ringColor: Color = colorHighlight ? DSTheme.impactOrange :
                               (flash > 0.15 ? .white : (isSelected ? accent : Color.white.opacity(0.22)))

        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.black.opacity(0.75))

            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.17 + flash * 0.22), Color(white: 0.10 + flash * 0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [accent.opacity(0.14 + flash * 0.72), accent.opacity(flash * 0.22)],
                                center: .center,
                                startRadius: 2,
                                endRadius: 50
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(ringColor, lineWidth: (isSelected || flash > 0.15) ? 1.8 : 1.0)
                )
                .padding(2)

            VStack(spacing: 4) {
                KeycapBadge(keyLabel, accent: flash > 0.2 ? .white : accent)
                Text(label)
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundColor(flash > 0.25 ? .white : DSTheme.textPrimary)
            }
        }
        .frame(height: height)
        .scaleEffect(isPressed ? 0.96 : 1.0)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($gestureActive) { _, active, _ in active = true }
                .onChanged { value in
                    if !isPressed {
                        isPressed = true
                        let vel = Float(max(0.40, min(1.0, value.location.y / height)))
                        let mods = NSEvent.modifierFlags
                        onPress(vel, mods.contains(.shift), mods.contains(.option), mods.contains(.control))
                    }
                }
                .onEnded { _ in release() }
        )
        .onChange(of: gestureActive) { _, active in
            if !active { release() }
        }
        .onDisappear { release() }
        .focusable()
        .onKeyPress(.space) {
            tap()
            return .handled
        }
        .onKeyPress(.return) {
            tap()
            return .handled
        }
        .accessibilityRepresentation {
            Button(action: tap) {
                Text(l10n.t("a11y.pad", DrumSoupParameterCatalog.instrumentNames[idx]))
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    private func tap() {
        onPress(0.85, false, false, false)
        onRelease()
    }

    private func release() {
        guard isPressed else { return }
        isPressed = false
        onRelease()
    }
}
