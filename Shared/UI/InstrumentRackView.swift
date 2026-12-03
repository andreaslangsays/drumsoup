import SwiftUI

public struct InstrumentRackView: View {
    @ObservedObject public var store: DrumSoupStore
    @ObservedObject public var keyboard: DrumSoupKeyboardController

    public var body: some View {
        HStack(alignment: .top, spacing: 5) {
            leftUtilityStrip
                .frame(width: 84)

            // All 10 Drum Voices on their own dedicated Groovebox strips —
            // Top row always matches the original Arturia DrumBrute Impact knob order!
            instrumentStrip(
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
            )

            instrumentStrip(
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
            )

            instrumentStrip(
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
            )

            instrumentStrip(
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
            )

            instrumentStrip(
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
            )

            instrumentStrip(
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
            )

            instrumentStrip(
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
            )

            instrumentStrip(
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
            )

            instrumentStrip(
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
            )

            instrumentStrip(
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
            )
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
                        onDoubleTap: { store.resetParameterToDefaultOrRemovePLock(DSParamMetroVolume) }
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
            }
            .padding(6)
        }
    }

    // MARK: - Unified Independent Instrument Channel Strip
    private func instrumentStrip(
        instrument: DrumSoupInstrumentID,
        title: String,
        padLabel: String,
        keyAction: KeyboardAction,
        accent: Color,
        colorLabel: String,
        colorPID: DrumSoupParamID,
        knobPairs: [[(DrumSoupParamID, String)]]
    ) -> some View {
        let isSelected = (store.selectedTrack == instrument)
        let idx = Int(instrument.rawValue)
        let muted = store.value(for: DrumSoupParamID(rawValue: DSParamMuteKick.rawValue + UInt64(idx))) >= 0.5
        let soloed = store.value(for: DrumSoupParamID(rawValue: DSParamSoloKick.rawValue + UInt64(idx))) >= 0.5
        let colorOn = store.value(for: colorPID) >= 0.5
        let colorPLocked = store.isPLocked(colorPID)

        return VStack(spacing: 5) {
            // Top Channel Header + Quick Mute/Solo badges
            VStack(spacing: 3) {
                Capsule()
                    .fill(isSelected ? AnyShapeStyle(DSTheme.iridescentGradient) : AnyShapeStyle(accent.opacity(0.78)))
                    .frame(height: 3.5)

                HStack(spacing: 3) {
                    Text(title)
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
            .onTapGesture {
                store.selectTrack(instrument)
            }

            // Compact 2-Column Boutique Knob Grid (3 rows -> all 10 strips align symmetrically!)
            VStack(spacing: 5) {
                ForEach(0..<knobPairs.count, id: \.self) { rowIdx in
                    HStack(spacing: 2) {
                        ForEach(knobPairs[rowIdx], id: \.0.rawValue) { pair in
                            let pid = pair.0
                            let lbl = pair.1
                            let isFocused = (store.focusZone == .soundKnobs && store.focusedParamID == pid && store.selectedTrack == instrument)
                            KnobView(
                                label: lbl,
                                value: store.value(for: pid),
                                minVal: 0,
                                maxVal: 1,
                                size: knobPairs[rowIdx].count == 1 ? 38 : 34,
                                accentColor: accent,
                                isPLocked: store.isPLocked(pid),
                                isFocused: isFocused,
                                onChange: { store.setParameter(pid, value: $0, allowPLock: true) },
                                onDoubleTap: { store.resetParameterToDefaultOrRemovePLock(pid) }
                            )
                        }
                    }
                    .frame(height: 56)
                }
            }

            // Dedicated Backlit Tactile Pad
            GrooveboxPadButton(
                telemetry: store.telemetry,
                instrument: instrument,
                label: padLabel,
                keyLabel: keyboard.keyLabel(for: keyAction),
                accent: accent,
                isSelected: isSelected,
                colorHighlight: store.isColorModeActive && colorOn,
                onPress: { vel, shift, option, ctrl in
                    store.handlePadPress(instrument, velocity: vel, forceAccent: shift, forceColor: option, silentSelect: ctrl)
                },
                onRelease: {
                    store.handlePadRelease(instrument)
                }
            )

            // Neon Color FX Toggle Bar
            Button {
                store.toggleSwitchParameter(colorPID, allowPLock: true)
            } label: {
                HStack(spacing: 3) {
                    if colorPLocked {
                        Circle().fill(DSTheme.ledCyanPLock).frame(width: 5, height: 5)
                    }
                    Text(colorLabel)
                        .font(.system(size: 7.5, weight: .black, design: .monospaced))
                        .foregroundColor(colorOn ? .black : accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(
                            colorOn
                                ? AnyShapeStyle(LinearGradient(colors: [DSTheme.impactOrange, DSTheme.ledAmber], startPoint: .leading, endPoint: .trailing))
                                : AnyShapeStyle(accent.opacity(0.11))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .strokeBorder(colorPLocked ? DSTheme.ledCyanPLock : (colorOn ? .white.opacity(0.5) : accent.opacity(0.4)),
                                              lineWidth: colorPLocked ? 1.5 : 0.85)
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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
    let onPress: (_ velocity: Float, _ shift: Bool, _ option: Bool, _ ctrl: Bool) -> Void
    let onRelease: () -> Void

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
        .frame(height: 58)
        .scaleEffect(isPressed ? 0.96 : 1.0)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !isPressed {
                        isPressed = true
                        let vel = Float(max(0.40, min(1.0, value.location.y / 54.0)))
                        let mods = NSEvent.modifierFlags
                        onPress(vel, mods.contains(.shift), mods.contains(.option), mods.contains(.control))
                    }
                }
                .onEnded { _ in
                    isPressed = false
                    onRelease()
                }
        )
    }
}
