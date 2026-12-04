import Darwin
import SwiftUI
import UniformTypeIdentifiers

public struct SettingsAndKeyLearnSheet: View {
    @ObservedObject public var store: DrumSoupStore
    @ObservedObject public var keyboard: DrumSoupKeyboardController
    @ObservedObject private var l10n = LocalizationManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: Int = 0
    @State private var presetFeedback: PresetFeedback?
    @State private var presetTransferInProgress = false

    private enum PresetFileError: Error {
        case notRegular
        case tooLarge
    }

    private struct PresetFeedback {
        let message: String
        var isError = false
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text(l10n.t("settings.title"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button(l10n.t("settings.done")) {
                    keyboard.cancelLearning()
                    dismiss()
                }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(presetTransferInProgress)
            }
            .padding(14)
            .background(DSTheme.panelBg)

            Picker("", selection: $selectedTab) {
                Text(l10n.t("settings.tabKeys")).tag(0)
                Text(l10n.t("settings.tabDevice")).tag(1)
                Text(l10n.t("settings.tabMidi")).tag(2)
                Text(l10n.t("settings.tabPresets")).tag(3)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            Divider().background(DSTheme.borderSubtle)

            ScrollView {
                Group {
                    switch selectedTab {
                    case 0: keyLearnTab
                    case 1: deviceSettingsTab
                    case 2: midiDrumMapTab
                    default: presetsAndRoutingTab
                    }
                }
                .padding(14)
            }
        }
        .frame(minWidth: 620, idealWidth: 710, minHeight: 420, idealHeight: 540)
        .background(DSTheme.chassisBg)
        .background(KeyEventCaptureView(store: store, keyboard: keyboard, scope: .keyLearn))
        .interactiveDismissDisabled(presetTransferInProgress)
        .onDisappear { keyboard.cancelLearning() }
    }

    // MARK: - Tab 0: Language, Keyboard Layout & Key-Learn
    private var keyLearnTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. UI Language Selection
            GroupBox(l10n.t("settings.langSection")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(l10n.t("settings.langPicker"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.white)
                        Picker("", selection: Binding(
                            get: { l10n.selectedLanguageCode },
                            set: { newCode in
                                l10n.selectedLanguageCode = newCode
                                let displayName = newCode == "auto"
                                    ? l10n.t("settings.langAuto")
                                    : (l10n.activeLocaleMeta?.nativeName ?? newCode.uppercased())
                                store.statusBanner = l10n.t("status.languageChanged", displayName)
                            }
                        )) {
                            Text(l10n.t("settings.langAuto")).tag("auto")
                            Divider()
                            ForEach(l10n.availableLocales) { loc in
                                Text("\(loc.nativeName) (\(loc.code.uppercased()))").tag(loc.code)
                            }
                        }
                        .frame(width: 240)
                        Spacer()
                    }

                    Text(l10n.t("settings.langHint"))
                        .font(.system(size: 10))
                        .foregroundColor(DSTheme.textSecondary)
                }
                .padding(8)
            }

            // 2. Keyboard Layout & Key-Learn
            GroupBox(l10n.t("settings.layoutSection")) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(l10n.t("settings.layoutPicker"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.white)
                        Picker("", selection: Binding(
                            get: { keyboard.selectedLayoutID },
                            set: { newLayoutID in
                                keyboard.selectLayout(newLayoutID, persist: true)
                                if let def = keyboard.activeLayout {
                                    store.statusBanner = l10n.t("status.layoutChanged", def.name)
                                }
                            }
                        )) {
                            ForEach(keyboard.availableLayouts) { layout in
                                Text("\(layout.name) [\(layout.shortCode)]").tag(layout.id)
                            }
                        }
                        .frame(width: 250)

                        Spacer()

                        Button(l10n.t("settings.layoutReset")) {
                            keyboard.resetToDefaults()
                        }
                    }

                    Text(l10n.t("settings.layoutHint"))
                        .font(.system(size: 10.5))
                        .foregroundColor(DSTheme.textSecondary)

                    if let learning = keyboard.learningAction {
                        HStack {
                            Image(systemName: "keyboard")
                                .foregroundColor(DSTheme.focusGold)
                            Text(l10n.t("settings.learningWait", learning.localizedName(l10n)))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(DSTheme.focusGold)
                            Spacer()
                            Button(l10n.t("settings.cancel")) { keyboard.cancelLearning() }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DSTheme.focusGold.opacity(0.16)))
                    }

                    // Fixed modifier / navigation reference
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l10n.t("settings.modifiersTitle"))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(DSTheme.textPrimary)
                        Text(l10n.t("settings.modifiersLine1"))
                            .font(.system(size: 10.5))
                            .foregroundColor(DSTheme.textSecondary)
                        Text(l10n.t("settings.modifiersLine2"))
                            .font(.system(size: 10.5))
                            .foregroundColor(DSTheme.textSecondary)
                        Text(l10n.t("settings.modifiersLine3"))
                            .font(.system(size: 10.5))
                            .foregroundColor(DSTheme.textSecondary)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.28)))

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(KeyboardAction.allCases) { action in
                            let isLearning = (keyboard.learningAction == action)
                            HStack {
                                Text(action.localizedName(l10n))
                                    .font(.system(size: 11))
                                    .foregroundColor(DSTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    if isLearning {
                                        keyboard.cancelLearning()
                                    } else {
                                        keyboard.startLearning(action)
                                    }
                                } label: {
                                    Text(isLearning ? l10n.t("settings.pressKey") : keyboard.keyLabel(for: action))
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundColor(isLearning ? .black : .white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5)
                                                .fill(isLearning ? DSTheme.focusGold : Color(white: 0.24))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 5).fill(DSTheme.panelBg))
                        }
                    }
                }
                .padding(8)
            }
        }
        .foregroundColor(DSTheme.textPrimary)
    }

    // MARK: - Tab 1: Device & Sequencer Settings (MIDI Control Center equivalent!)
    private var deviceSettingsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox(l10n.t("settings.clockBox")) {
                VStack(alignment: .leading, spacing: 8) {
                    Picker(l10n.t("settings.syncLabel"), selection: Binding(
                        get: { store.settingsSnapshot.syncMode },
                        set: { store.settingsSnapshot.syncMode = $0; applySettings() }
                    )) {
                        Text(l10n.t("settings.syncInternal")).tag(DSSyncInternal)
                        Text(l10n.t("settings.syncHost")).tag(DSSyncHost)
                    }
                    .pickerStyle(.segmented)

                    Toggle(l10n.t("settings.globalBPM"), isOn: Binding(
                        get: { store.settingsSnapshot.globalBPM },
                        set: { store.settingsSnapshot.globalBPM = $0; applySettings() }
                    ))

                    Toggle(l10n.t("settings.waitToLoad"), isOn: Binding(
                        get: { store.settingsSnapshot.waitToLoadPattern },
                        set: { store.settingsSnapshot.waitToLoadPattern = $0; applySettings() }
                    ))

                    Toggle(l10n.t("settings.nextBank"), isOn: Binding(
                        get: { store.settingsSnapshot.nextBankImmediate },
                        set: { store.settingsSnapshot.nextBankImmediate = $0; applySettings() }
                    ))

                    Picker(l10n.t("settings.pauseMode"), selection: Binding(
                        get: { store.settingsSnapshot.pauseMode },
                        set: { store.settingsSnapshot.pauseMode = $0; applySettings() }
                    )) {
                        Text(l10n.t("settings.pauseBeginning")).tag(DSPauseFromBeginning)
                        Text(l10n.t("settings.pauseCurrent")).tag(DSPauseFromCurrent)
                    }

                    Picker(l10n.t("settings.metroDiv"), selection: Binding(
                        get: { store.settingsSnapshot.metroDivision },
                        set: { store.settingsSnapshot.metroDivision = $0; applySettings() }
                    )) {
                        Text("1/4").tag(DSMetroDiv1_4)
                        Text("1/4T").tag(DSMetroDiv1_4T)
                        Text("1/8").tag(DSMetroDiv1_8)
                        Text("1/8T").tag(DSMetroDiv1_8T)
                        Text("1/16").tag(DSMetroDiv1_16)
                        Text("1/16T").tag(DSMetroDiv1_16T)
                        Text("1/32").tag(DSMetroDiv1_32)
                    }
                }
                .padding(8)
            }

            GroupBox(l10n.t("settings.dynamicsBox")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(l10n.t("settings.accentThresh", store.settingsSnapshot.accentVelocityThreshold))
                        Slider(value: Binding(
                            get: { Double(store.settingsSnapshot.accentVelocityThreshold) },
                            set: { store.settingsSnapshot.accentVelocityThreshold = Int($0); applySettings() }
                        ), in: 1...127, step: 1)
                    }

                    Toggle(l10n.t("settings.srRand"), isOn: Binding(
                        get: { store.settingsSnapshot.stepRepeatRandomizer },
                        set: { store.settingsSnapshot.stepRepeatRandomizer = $0; applySettings() }
                    ))

                    HStack {
                        Text(l10n.t("settings.srProb", Int(store.settingsSnapshot.stepRepeatProbability)))
                        Slider(value: Binding(
                            get: { Double(store.settingsSnapshot.stepRepeatProbability) },
                            set: { store.settingsSnapshot.stepRepeatProbability = Float($0); applySettings() }
                        ), in: 0...100, step: 1)
                    }

                    Toggle(l10n.t("settings.unquantRec"), isOn: Binding(
                        get: { store.settingsSnapshot.unquantizedRecord },
                        set: { store.settingsSnapshot.unquantizedRecord = $0; applySettings() }
                    ))

                    Toggle(l10n.t("settings.localCtrl"), isOn: Binding(
                        get: { store.settingsSnapshot.localControl },
                        set: { store.settingsSnapshot.localControl = $0; applySettings() }
                    ))
                }
                .padding(8)
            }
        }
        .foregroundColor(DSTheme.textPrimary)
    }

    // MARK: - Tab 2: MIDI Drum Map
    private var midiDrumMapTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(l10n.t("settings.midiChannel"))
                    .foregroundColor(.white)
                Picker("", selection: Binding(
                    get: { store.settingsSnapshot.midiChannel },
                    set: { store.settingsSnapshot.midiChannel = $0; applySettings() }
                )) {
                    Text(l10n.t("settings.midiOmni")).tag(0)
                    ForEach(1...16, id: \.self) { ch in
                        Text(l10n.t("settings.midiChannelNum", ch)).tag(ch)
                    }
                }
                .frame(width: 140)
                Spacer()
                Button(l10n.t("settings.midiResetBtn")) {
                    store.settingsSnapshot.drumMapNormal = [36, 37, 38, 39, 40, 41, 42, 43, 44, 45].map { NSNumber(value: $0) }
                    store.settingsSnapshot.drumMapColor  = [48, 49, 50, 51, 52, 53, 54, 55, 56, 57].map { NSNumber(value: $0) }
                    applySettings()
                }
            }

            Text(l10n.t("settings.midiCompatHint"))
                .font(.system(size: 10.5))
                .foregroundColor(DSTheme.ledCyanPLock)

            ForEach(0..<10, id: \.self) { i in
                HStack {
                    Text(DrumSoupParameterCatalog.instrumentNames[i])
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 110, alignment: .leading)

                    Stepper(l10n.t("settings.midiNormal", store.settingsSnapshot.drumMapNormal[i].intValue), value: Binding(
                        get: { store.settingsSnapshot.drumMapNormal[i].intValue },
                        set: { val in
                            var arr = store.settingsSnapshot.drumMapNormal
                            arr[i] = NSNumber(value: max(0, min(127, val)))
                            store.settingsSnapshot.drumMapNormal = arr
                            applySettings()
                        }
                    ), in: 0...127)
                    .frame(width: 160)

                    Spacer()

                    Stepper(l10n.t("settings.midiColor", store.settingsSnapshot.drumMapColor[i].intValue), value: Binding(
                        get: { store.settingsSnapshot.drumMapColor[i].intValue },
                        set: { val in
                            var arr = store.settingsSnapshot.drumMapColor
                            arr[i] = NSNumber(value: max(0, min(127, val)))
                            store.settingsSnapshot.drumMapColor = arr
                            applySettings()
                        }
                    ), in: 0...127)
                    .frame(width: 160)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(DSTheme.panelBg))
            }
        }
        .foregroundColor(DSTheme.textPrimary)
    }

    // MARK: - Tab 3: Presets & Multi-Out
    private var presetsAndRoutingTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox(l10n.t("settings.multiOutBox")) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker(l10n.t("settings.multiOutMode"), selection: Binding(
                        get: { store.settingsSnapshot.multiOutExtendedMode },
                        set: { store.settingsSnapshot.multiOutExtendedMode = $0; applySettings() }
                    )) {
                        Text(l10n.t("settings.multiOutExtended")).tag(true)
                        Text(l10n.t("settings.multiOutClassic")).tag(false)
                    }
                    .pickerStyle(.segmented)

                    if store.settingsSnapshot.multiOutExtendedMode {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l10n.t("settings.multiOutExtDesc"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(DSTheme.ledCyanPLock)
                            Text(l10n.t("settings.multiOutExtMap"))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(DSTheme.textSecondary)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l10n.t("settings.multiOutClassicDesc"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(DSTheme.impactOrange)
                            Text(l10n.t("settings.multiOutClassicMap"))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(DSTheme.textSecondary)
                        }
                    }

                    Toggle(l10n.t("settings.removeMultiOut"), isOn: Binding(
                        get: { store.settingsSnapshot.removeMultiOutFromMix },
                        set: { store.settingsSnapshot.removeMultiOutFromMix = $0; applySettings() }
                    ))
                }
                .padding(8)
            }

            GroupBox(l10n.t("settings.presetsBox")) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Button(l10n.t("settings.exportPreset")) {
                            exportPresetDialog()
                        }
                        Button(l10n.t("settings.importPreset")) {
                            importPresetDialog()
                        }
                        Button(l10n.t("settings.loadFactory")) {
                            store.performUndoableEdit(l10n.t("settings.loadFactory")) {
                                store.resetFactoryPreset()
                            }
                            presetFeedback = PresetFeedback(message: l10n.t("settings.factoryLoadedMsg"))
                        }
                    }
                    .disabled(presetTransferInProgress)

                    if presetTransferInProgress {
                        ProgressView(l10n.t("settings.presetTransferProgress"))
                            .controlSize(.small)
                    }

                    if let feedback = presetFeedback {
                        Label(feedback.message, systemImage: feedback.isError ? "exclamationmark.triangle.fill" : "checkmark.circle")
                            .font(.system(size: 11))
                            .foregroundColor(feedback.isError ? DSTheme.ledRed : DSTheme.ledGreen)
                    }
                }
                .padding(8)
            }
        }
        .foregroundColor(DSTheme.textPrimary)
    }

    private func applySettings() {
        store.bridge.applyDeviceSettings(store.settingsSnapshot)
        store.refreshSnapshots()
    }

    private func exportPresetDialog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "DrumSoup-Kit.drumsoup.json"
        panel.allowedContentTypes = [.json]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                presetFeedback = nil
                presetTransferInProgress = true
                defer { presetTransferInProgress = false }
                do {
                    let data = try store.exportPresetJSON()
                    try await Task.detached(priority: .userInitiated) {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        try data.write(to: url, options: .atomic)
                    }.value
                    presetFeedback = PresetFeedback(message: l10n.t("settings.presetSavedTo", url.lastPathComponent))
                } catch {
                    presetFeedback = PresetFeedback(message: l10n.t("settings.presetSaveErr", error.localizedDescription), isError: true)
                }
            }
        }
    }

    private func importPresetDialog() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                presetFeedback = nil
                presetTransferInProgress = true
                defer { presetTransferInProgress = false }
                do {
                    let limit = DrumSoupStore.maximumPresetBytes
                    let data = try await Task.detached(priority: .userInitiated) {
                        try Self.readPreset(from: url, limit: limit)
                    }.value
                    try store.performUndoableEdit(l10n.t("settings.importPreset")) {
                        try store.importPresetJSON(data)
                    }
                    presetFeedback = PresetFeedback(message: l10n.t("settings.presetLoadedFrom", url.lastPathComponent))
                } catch {
                    let details: String
                    switch error {
                    case PresetFileError.notRegular: details = l10n.t("settings.presetRegularFile")
                    case PresetFileError.tooLarge: details = l10n.t("settings.presetTooLarge")
                    default: details = error.localizedDescription
                    }
                    presetFeedback = PresetFeedback(message: l10n.t("settings.presetLoadErr", details), isError: true)
                }
            }
        }
    }

    nonisolated private static func readPreset(from url: URL, limit: Int) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        }
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var attributes = stat()
        guard fstat(descriptor, &attributes) == 0 else { throw CocoaError(.fileReadUnknown) }
        guard attributes.st_mode & S_IFMT == S_IFREG else { throw PresetFileError.notRegular }
        guard attributes.st_size <= limit else { throw PresetFileError.tooLarge }
        var result = Data()
        while let chunk = try file.read(upToCount: min(64 * 1024, limit + 1 - result.count)), !chunk.isEmpty {
            result.append(chunk)
            if result.count > limit { throw PresetFileError.tooLarge }
        }
        return result
    }
}
