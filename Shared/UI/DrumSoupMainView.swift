import SwiftUI
import AppKit

public struct DrumSoupMainView: View {
    @ObservedObject public var store: DrumSoupStore
    @StateObject public var keyboard = DrumSoupKeyboardController()
    @ObservedObject private var l10n = LocalizationManager.shared
    @State private var showSettingsSheet: Bool = false

    public init(store: DrumSoupStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 8) {
            headerBar

            if let plockStep = store.activePLockStepIndex {
                pLockBanner(stepIndex: plockStep)
            } else if store.mode == .song {
                songChainBar
            }

            TopControlBar(store: store, keyboard: keyboard)

            StepSequencerBar(store: store, keyboard: keyboard)

            InstrumentRackView(store: store, keyboard: keyboard)

            footerStatusBar
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        // Outer iridescent hairline Groovebox bezel (inside safe area — never overlapped by macOS title bar!)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(DSTheme.iridescentGradient.opacity(0.45), lineWidth: 1.2)
                .padding(5)
                .allowsHitTesting(false)
        )
        // 4 Anodized corner hardware screws (OP-1 / Groovebox touch!)
        .overlay(alignment: .topLeading)     { HardwareScrew().padding(10).allowsHitTesting(false) }
        .overlay(alignment: .topTrailing)    { HardwareScrew().padding(10).allowsHitTesting(false) }
        .overlay(alignment: .bottomLeading)  { HardwareScrew().padding(10).allowsHitTesting(false) }
        .overlay(alignment: .bottomTrailing) { HardwareScrew().padding(10).allowsHitTesting(false) }
        .frame(minWidth: 1220, minHeight: 690, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            ZStack {
                DSTheme.chassisGradient
                LinearGradient(
                    colors: [
                        Color(red: 0.18, green: 0.85, blue: 0.98).opacity(0.08),
                        Color(red: 0.68, green: 0.38, blue: 1.00).opacity(0.07),
                        Color(red: 1.00, green: 0.42, blue: 0.22).opacity(0.07),
                        .clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .ignoresSafeArea()
        )
        .background(
            KeyEventCaptureView(store: store, keyboard: keyboard)
        )
        .sheet(isPresented: $showSettingsSheet) {
            SettingsAndKeyLearnSheet(store: store, keyboard: keyboard)
        }
    }

    // MARK: - Boutique Groovebox Header Bar
    private var headerBar: some View {
        HStack(spacing: 12) {
            // OP-1 inspired speaker grille dot matrix
            SpeakerGrilleMatrix(columns: 7, rows: 3)
                .padding(.leading, 14)

            // Shimmering Iridescent DRUMSOUP IMPACT Emblem
            HStack(spacing: 6) {
                Text("DRUM")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                + Text("SOUP")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(DSTheme.iridescentGradient)
                + Text(" IMPACT")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundColor(.white.opacity(0.86))

                Text("v0.3.0 · AUv3")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundColor(DSTheme.textMuted)
                    .padding(.top, 2)
            }

            // Live Pattern Telemetry Pills
            HStack(spacing: 5) {
                badgePill(l10n.t("header.bankBadge", store.bankLetter(store.activeBank), store.activePattern + 1), color: DSTheme.ledBlue)
                badgePill(l10n.t("header.stepsBadge", store.patternSnapshot.length), color: DSTheme.textPrimary)
                badgePill(timeDivLabel(store.patternSnapshot.timeDivision), color: DSTheme.textSecondary)
                if store.patternSnapshot.polyrhythm {
                    badgePill("POLY", color: DSTheme.ledPurple)
                }
            }

            Spacer()

            // Parameter-Lock Pill
            Button {
                store.togglePLockModeForFocusedStep()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(store.activePLockStepIndex != nil ? DSTheme.ledCyanPLock : Color.white.opacity(0.22))
                        .frame(width: 7, height: 7)
                        .shadow(color: store.activePLockStepIndex != nil ? DSTheme.ledCyanPLock : .clear, radius: 4)
                    Text(l10n.t("header.plock"))
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                    KeycapBadge(keyboard.keyLabel(for: .togglePLock),
                                accent: store.activePLockStepIndex != nil ? DSTheme.ledCyanPLock : DSTheme.textSecondary)
                }
                .foregroundColor(store.activePLockStepIndex != nil ? DSTheme.ledCyanPLock : DSTheme.textPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(store.activePLockStepIndex != nil ? DSTheme.ledCyanPLock.opacity(0.18) : Color.white.opacity(0.06))
                        .overlay(
                            Capsule()
                                .strokeBorder(store.activePLockStepIndex != nil ? DSTheme.ledCyanPLock : Color.white.opacity(0.14), lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)

            // Focus Zone Pill (Tab)
            Button {
                let zones = KeyboardFocusZone.allCases
                if let idx = zones.firstIndex(of: store.focusZone) {
                    store.focusZone = zones[(idx + 1) % zones.count]
                    store.focusedKnobIndex = 0
                }
            } label: {
                HStack(spacing: 4) {
                    Text(l10n.t("header.focus"))
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundColor(DSTheme.textMuted)
                    Text(store.focusZone.localizedName(l10n))
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(DSTheme.focusGold)
                    KeycapBadge("⇥", accent: DSTheme.focusGold)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.06))
                        .overlay(Capsule().strokeBorder(DSTheme.focusGold.opacity(0.32), lineWidth: 0.9))
                )
            }
            .buttonStyle(.plain)

            // Keyboard Capture Toggle Pill (shows active layout short code, e.g. DE / EN)
            Button {
                store.keyboardCaptureEnabled.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: store.keyboardCaptureEnabled ? "keyboard.fill" : "keyboard")
                        .font(.system(size: 10.5))
                    Text(store.keyboardCaptureEnabled
                         ? l10n.t("header.keysOn", keyboard.activeLayoutShortCode)
                         : l10n.t("header.keysOff"))
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                }
                .foregroundColor(store.keyboardCaptureEnabled ? .black : DSTheme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(store.keyboardCaptureEnabled
                              ? AnyShapeStyle(LinearGradient(colors: [DSTheme.ledGreen, DSTheme.ledCyanPLock], startPoint: .leading, endPoint: .trailing))
                              : AnyShapeStyle(Color.white.opacity(0.07)))
                        .shadow(color: store.keyboardCaptureEnabled ? DSTheme.ledGreen.opacity(0.45) : .clear, radius: 5)
                )
            }
            .buttonStyle(.plain)
            .help(l10n.t("header.keysTooltip"))

            // Settings, Language & Key-Learn Button
            Button {
                showSettingsSheet = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5))
                    Text(l10n.t("header.setup"))
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.09))
                        .overlay(Capsule().strokeBorder(DSTheme.iridescentGradient.opacity(0.65), lineWidth: 1))
                )
            }
            .buttonStyle(.plain)
            .padding(.trailing, 14)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Active P-Lock Neon Banner
    private func pLockBanner(stepIndex: Int) -> some View {
        let trackIdx = Int(store.selectedTrack.rawValue)
        let trackName = DrumSoupParameterCatalog.instrumentNames[trackIdx]
        let stepSnap = store.patternSnapshot.tracks[trackIdx].steps[stepIndex]

        return HStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .foregroundColor(DSTheme.ledCyanPLock)
            Text(l10n.t("plock.bannerTitle", trackName.uppercased(), stepIndex + 1))
                .font(.system(size: 10.5, weight: .black, design: .monospaced))
                .foregroundColor(DSTheme.ledCyanPLock)
            Text(l10n.t("plock.bannerInfo", stepSnap.plocks.count, stepSnap.stepRepeat, stepSnap.shiftTiming))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(DSTheme.textPrimary)

            Spacer()

            Button(l10n.t("plock.clearAll")) {
                store.bridge.clearStepPLocks(forTrack: trackIdx, step: stepIndex)
                store.refreshSnapshots()
            }
            .font(.system(size: 10, weight: .semibold))

            Button(l10n.t("plock.done", keyboard.keyLabel(for: .togglePLock))) {
                store.pLockEditingStep = nil
                store.heldStepForEdit = nil
            }
            .font(.system(size: 10, weight: .bold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(DSTheme.ledCyanPLock.opacity(0.14))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(DSTheme.ledCyanPLock, lineWidth: 1.2))
                .shadow(color: DSTheme.ledCyanPLock.opacity(0.3), radius: 6)
        )
    }

    // MARK: - Song Chain Bar
    private var songChainBar: some View {
        HStack(spacing: 8) {
            Text(l10n.t("song.title", store.activeSong + 1))
                .font(.system(size: 10.5, weight: .black, design: .monospaced))
                .foregroundColor(DSTheme.ledPurple)

            if store.currentSongEntries.isEmpty {
                Text(l10n.t("song.emptyHint", keyboard.keyLabel(for: .record)))
                    .font(.system(size: 10.5))
                    .foregroundColor(DSTheme.textSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(store.currentSongEntries.enumerated()), id: \.offset) { idx, entry in
                            let playingThis = store.isPlaying && idx == store.telemetry.currentSongStep
                            Text("\(store.bankLetter(entry.bank))\(entry.pattern + 1)")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundColor(playingThis ? .black : .white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule().fill(playingThis ? DSTheme.ledPurple : Color.white.opacity(0.14))
                                )
                        }
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(DSTheme.ledPurple.opacity(0.14)))
    }

    // MARK: - Footer Status Strip
    private var footerStatusBar: some View {
        let padStart = keyboard.keyLabel(for: .padKick)
        let padEnd = keyboard.keyLabel(for: .padFM)
        let pLockKey = keyboard.keyLabel(for: .togglePLock)
        let bannerText = store.statusBanner.isEmpty
            ? l10n.t("footer.ready", padStart, padEnd, pLockKey)
            : store.statusBanner

        return HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(store.isPlaying ? DSTheme.ledGreen : DSTheme.textMuted)
                    .frame(width: 6, height: 6)
                    .shadow(color: store.isPlaying ? DSTheme.ledGreen : .clear, radius: 4)
                Text(bannerText)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(DSTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.leading, 14)

            Spacer()

            Text(l10n.t("footer.hints", padStart, padEnd, pLockKey))
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundColor(DSTheme.textMuted)
                .lineLimit(1)
                .padding(.trailing, 14)
        }
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(0.42))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 0.8))
        )
    }

    private func badgePill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .black, design: .monospaced))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(color.opacity(0.14))
                    .overlay(Capsule().strokeBorder(color.opacity(0.32), lineWidth: 0.8))
            )
    }

    private func timeDivLabel(_ div: DrumSoupTimeDivision) -> String {
        switch div {
        case DSTimeDiv1_8:   return "1/8"
        case DSTimeDiv1_8T:  return "1/8T"
        case DSTimeDiv1_16:  return "1/16"
        case DSTimeDiv1_16T: return "1/16T"
        case DSTimeDiv1_32:  return "1/32"
        default:             return "1/16"
        }
    }
}

// MARK: - AppKit Local NSEvent Key Monitor (works in both Standalone macOS App & AUv3 Window!)

private struct KeyEventCaptureView: NSViewRepresentable {
    let store: DrumSoupStore
    let keyboard: DrumSoupKeyboardController

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, keyboard: keyboard)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.installMonitors(for: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.hostView = nsView
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.removeMonitors()
    }

    final class Coordinator {
        let store: DrumSoupStore
        let keyboard: DrumSoupKeyboardController
        weak var hostView: NSView?
        private var keyDownMonitor: Any?
        private var keyUpMonitor: Any?

        init(store: DrumSoupStore, keyboard: DrumSoupKeyboardController) {
            self.store = store
            self.keyboard = keyboard
        }

        func installMonitors(for view: NSView) {
            self.hostView = view
            keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self = self else { return event }
                if let win = self.hostView?.window,
                   let keyWin = NSApp.keyWindow,
                   keyWin != win && keyWin.sheetParent != win {
                    return event
                }
                if let firstResp = NSApp.keyWindow?.firstResponder, firstResp is NSTextView {
                    return event
                }
                var handled = false
                MainActor.assumeIsolated {
                    handled = self.keyboard.handleKeyDown(event, store: self.store)
                }
                return handled ? nil : event
            }

            keyUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
                guard let self = self else { return event }
                if let win = self.hostView?.window,
                   let keyWin = NSApp.keyWindow,
                   keyWin != win && keyWin.sheetParent != win {
                    return event
                }
                var handled = false
                MainActor.assumeIsolated {
                    handled = self.keyboard.handleKeyUp(event, store: self.store)
                }
                return handled ? nil : event
            }
        }

        func removeMonitors() {
            if let m = keyDownMonitor { NSEvent.removeMonitor(m); keyDownMonitor = nil }
            if let m = keyUpMonitor { NSEvent.removeMonitor(m); keyUpMonitor = nil }
        }

        deinit {
            removeMonitors()
        }
    }
}
