import SwiftUI

@main
struct DrumSoupApp: App {
    @StateObject private var host = StandaloneAudioHost()
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some Scene {
        WindowGroup(l10n.t("app.windowTitle")) {
            Group {
                if let err = host.audioError {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 32))
                            .foregroundColor(DSTheme.impactOrange)
                        Text(err)
                            .foregroundColor(.white)
                    }
                    .frame(width: 520, height: 240)
                    .background(DSTheme.chassisBg)
                } else if let store = host.store {
                    DrumSoupMainView(store: store, standalone: true)
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(l10n.t("app.startingEngine"))
                            .foregroundColor(DSTheme.textSecondary)
                    }
                    .frame(width: 520, height: 240)
                    .background(DSTheme.chassisBg)
                }
            }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1260, height: 735)
    }
}
