import SwiftUI

@main
struct DrumSoupApp: App {
    @StateObject private var host = StandaloneAudioHost()

    var body: some Scene {
        WindowGroup("DrumSoup Impact — Analog Drum Synthesizer") {
            Group {
                if let store = host.store {
                    DrumSoupMainView(store: store)
                } else if let err = host.audioError {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 32))
                            .foregroundColor(DSTheme.impactOrange)
                        Text(err)
                            .foregroundColor(.white)
                    }
                    .frame(width: 520, height: 240)
                    .background(DSTheme.chassisBg)
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Starte DrumSoup Analog-Engine…")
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
