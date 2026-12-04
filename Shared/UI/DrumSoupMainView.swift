import SwiftUI
import AppKit

public struct DrumSoupMainView: View {
    @ObservedObject public var store: DrumSoupStore
    @StateObject private var keyboard = DrumSoupKeyboardController()
    @ObservedObject private var l10n = LocalizationManager.shared
    @State private var showSettingsSheet: Bool = false

    private let standalone: Bool

    public static let minimumWidth: CGFloat = 760
    public static let minimumHeight: CGFloat = 490

    public init(store: DrumSoupStore, standalone: Bool = false) {
        self.store = store
        self.standalone = standalone
    }

    public var body: some View {
        GeometryReader { available in
            let compact = available.size.width < 1190
            ScrollView {
                VStack(spacing: compact ? 6 : 8) {
                    headerBar(compact: compact)

                    if let plockStep = store.activePLockStepIndex {
                        pLockBanner(stepIndex: plockStep)
                    } else if store.mode == .song {
                        songChainBar
                    }

                    TopControlBar(store: store, keyboard: keyboard, compact: compact)
                    StepSequencerBar(store: store, keyboard: keyboard)
                    InstrumentRackView(store: store, keyboard: keyboard, compact: compact)
                    footerStatusBar(compact: compact)
                }
                .padding(.horizontal, compact ? 12 : 16)
                .padding(.vertical, compact ? 9 : 14)
                .frame(maxWidth: .infinity)
            }
        }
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
        .frame(minWidth: Self.minimumWidth, minHeight: Self.minimumHeight, alignment: .top)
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
            KeyEventCaptureView(store: store, keyboard: keyboard, scope: .performance(standalone: standalone),
                                suspended: showSettingsSheet)
        )
        .onAppear {
            if !standalone && store.keyboardCaptureEnabled {
                store.keyboardCaptureEnabled = false
                store.statusBanner = ""
            }
        }
        .onChange(of: store.keyboardCaptureEnabled) { _, enabled in
            if !enabled { keyboard.releaseHeldInputs(store: store) }
        }
        .onChange(of: showSettingsSheet) { _, presented in
            if presented { keyboard.releaseHeldInputs(store: store) }
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsAndKeyLearnSheet(store: store, keyboard: keyboard)
        }
    }

    // MARK: - Boutique Groovebox Header Bar
    private func headerBar(compact: Bool) -> some View {
        HStack(spacing: compact ? 8 : 12) {
            // OP-1 inspired speaker grille dot matrix
            if !compact {
                SpeakerGrilleMatrix(columns: 7, rows: 3)
                    .padding(.leading, 14)
                    .accessibilityHidden(true)
            }

            // Shimmering Iridescent DRUMSOUP IMPACT Emblem
            HStack(spacing: 6) {
                Text("DRUM")
                    .font(.system(size: compact ? 14 : 18, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                + Text("SOUP")
                    .font(.system(size: compact ? 14 : 18, weight: .black, design: .rounded))
                    .foregroundStyle(DSTheme.iridescentGradient)
                + Text(" IMPACT")
                    .font(.system(size: compact ? 12 : 15, weight: .heavy, design: .rounded))
                    .foregroundColor(.white.opacity(0.86))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .layoutPriority(1)

            // Live Pattern Telemetry Pills
            HStack(spacing: 5) {
                badgePill(l10n.t("header.bankBadge", store.bankLetter(store.activeBank), store.activePattern + 1), color: DSTheme.ledBlue)
                if !compact {
                    badgePill(l10n.t("header.stepsBadge", store.patternSnapshot.length), color: DSTheme.textPrimary)
                    badgePill(timeDivLabel(store.patternSnapshot.timeDivision), color: DSTheme.textSecondary)
                }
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

            // Focus zone for performance shortcuts
            Button {
                let zones = KeyboardFocusZone.allCases
                if let idx = zones.firstIndex(of: store.focusZone) {
                    store.focusZone = zones[(idx + 1) % zones.count]
                    store.focusedKnobIndex = 0
                }
            } label: {
                HStack(spacing: 4) {
                    if !compact {
                        Text(l10n.t("header.focus"))
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundColor(DSTheme.textMuted)
                    }
                    Text(store.focusZone.localizedName(l10n))
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(DSTheme.focusGold)
                    KeycapBadge("⌃⇥", accent: DSTheme.focusGold)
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

            Button {
                store.undoEdit()
            } label: {
                Label(l10n.t("header.undo"), systemImage: "arrow.uturn.backward")
                    .labelStyle(.iconOnly)
            }
            .help(l10n.t("header.undo"))
            .disabled(!store.canUndoEdit)

            Button {
                store.redoEdit()
            } label: {
                Label(l10n.t("header.redo"), systemImage: "arrow.uturn.forward")
                    .labelStyle(.iconOnly)
            }
            .help(l10n.t("header.redo"))
            .disabled(!store.canRedoEdit)

            // Performance mode is opt-in in a plug-in editor.
            Button {
                store.keyboardCaptureEnabled.toggle()
                store.statusBanner = ""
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
            .accessibilityLabel(l10n.t("header.performanceKeys"))
            .accessibilityValue(l10n.t(store.keyboardCaptureEnabled ? "a11y.on" : "a11y.off"))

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
            .padding(.trailing, compact ? 0 : 14)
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
                store.performUndoableEdit(l10n.t("plock.clearAll")) {
                    store.bridge.clearStepPLocks(forTrack: trackIdx, step: stepIndex)
                    store.refreshSnapshots()
                }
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
    private func footerStatusBar(compact: Bool) -> some View {
        let padStart = keyboard.keyLabel(for: .padKick)
        let padEnd = keyboard.keyLabel(for: .padFM)
        let pLockKey = keyboard.keyLabel(for: .togglePLock)
        let readyText = store.keyboardCaptureEnabled
            ? l10n.t("footer.ready", padStart, padEnd, pLockKey)
            : l10n.t("footer.keysDisabled")
        let bannerText = store.statusBanner.isEmpty ? readyText : store.statusBanner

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

            if !compact && store.keyboardCaptureEnabled {
                Text(l10n.t("footer.hints", padStart, padEnd, pLockKey))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundColor(DSTheme.textMuted)
                    .lineLimit(1)
                    .padding(.trailing, 14)
            }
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

// Local capture respects the active editor window and the Settings sheet's Key Learn scope.
struct KeyEventCaptureView: NSViewRepresentable {
    enum Scope {
        case performance(standalone: Bool)
        case keyLearn
    }

    let store: DrumSoupStore
    let keyboard: DrumSoupKeyboardController
    let scope: Scope
    var suspended = false

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, keyboard: keyboard, scope: scope)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.installMonitors(for: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.update(suspended: suspended)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.removeMonitors()
    }

    @MainActor
    final class Coordinator: NSObject {
        let store: DrumSoupStore
        let keyboard: DrumSoupKeyboardController
        let scope: Scope
        private var suspended = false
        private var performanceEnabled = false
        private weak var hostView: NSView?
        private var eventMonitor: Any?
        private var mouseMonitor: Any?
        private var pointerFocusIsInsideEditor: Bool?

        init(store: DrumSoupStore, keyboard: DrumSoupKeyboardController, scope: Scope) {
            self.store = store
            self.keyboard = keyboard
            self.scope = scope
        }

        func installMonitors(for view: NSView) {
            hostView = view
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handle(event) == true }
                return handled ? nil : event
            }

            guard case .performance = scope else { return }
            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.updatePointerFocus(from: event)
                }
                return event
            }
            let notifications = NotificationCenter.default
            notifications.addObserver(self, selector: #selector(windowLostFocus(_:)),
                                      name: NSWindow.didResignKeyNotification, object: nil)
            notifications.addObserver(self, selector: #selector(windowLostFocus(_:)),
                                      name: NSWindow.willCloseNotification, object: nil)
            notifications.addObserver(self, selector: #selector(applicationLostFocus),
                                      name: NSApplication.didResignActiveNotification, object: nil)
        }

        func update(suspended: Bool) {
            self.suspended = suspended
            let captureEnabled = store.keyboardCaptureEnabled && !suspended
            if captureEnabled != performanceEnabled {
                performanceEnabled = captureEnabled
                pointerFocusIsInsideEditor = nil
            }
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard !suspended,
                  let window = hostView?.window,
                  NSApp.keyWindow === window,
                  event.window === window,
                  !(window.firstResponder is NSTextView) else {
                if case .performance = scope { keyboard.releaseHeldInputs(store: store) }
                return false
            }

            switch scope {
            case .keyLearn:
                guard event.type == .keyDown else { return false }
                return keyboard.handleLearningKeyDown(event, store: store)
            case .performance(let standalone):
                guard standalone || editorOwnsFocus(in: window) else {
                    keyboard.releaseHeldInputs(store: store)
                    return false
                }
                if event.type == .keyUp {
                    return keyboard.handleKeyUp(event, store: store)
                }
                if standalone,
                   event.charactersIgnoringModifiers?.lowercased() == "z",
                   event.modifierFlags.contains(.command),
                   event.modifierFlags.intersection([.option, .control]).isEmpty {
                    if event.modifierFlags.contains(.shift), store.canRedoEdit {
                        store.redoEdit()
                        return true
                    }
                    if !event.modifierFlags.contains(.shift), store.canUndoEdit {
                        store.undoEdit()
                        return true
                    }
                }
                let handled = keyboard.handleKeyDown(event, store: store, allowsStandaloneShortcuts: standalone)
                if !handled && event.keyCode == 48 {
                    keyboard.releaseHeldInputs(store: store)
                }
                return handled
            }
        }

        private func editorOwnsFocus(in window: NSWindow) -> Bool {
            if pointerFocusIsInsideEditor == false { return false }
            var ancestor = hostView
            while let view = ancestor {
                if view is NSHostingView<DrumSoupMainView> {
                    if let responder = window.firstResponder as? NSView {
                        return responder === view || responder.isDescendant(of: view) ||
                            (responder === window.contentView && pointerFocusIsInsideEditor == true)
                    }
                    break
                }
                ancestor = view.superview
            }
            return pointerFocusIsInsideEditor == true
        }

        private func updatePointerFocus(from event: NSEvent) {
            guard let view = hostView,
                  let window = view.window,
                  event.window === window,
                  view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else {
                loseFocus()
                pointerFocusIsInsideEditor = false
                return
            }
            pointerFocusIsInsideEditor = true
        }

        @objc private func windowLostFocus(_ notification: Notification) {
            guard let window = notification.object as? NSWindow, window === hostView?.window else { return }
            loseFocus()
        }

        @objc private func applicationLostFocus() {
            loseFocus()
        }

        private func loseFocus() {
            pointerFocusIsInsideEditor = nil
            keyboard.releaseHeldInputs(store: store)
        }

        func removeMonitors() {
            if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
            eventMonitor = nil
            mouseMonitor = nil
            NotificationCenter.default.removeObserver(self)
            if case .performance = scope { loseFocus() }
        }
    }
}
