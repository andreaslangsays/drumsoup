import CoreAudioKit
import SwiftUI
import AudioToolbox

public final class DrumSoupAUViewController: AUViewController, AUAudioUnitFactory {

    public var audioUnit: DrumSoupAudioUnit? {
        didSet {
            DispatchQueue.main.async { [weak self] in
                self?.embedSwiftUIIfReady()
            }
        }
    }

    private var hostingController: NSHostingController<DrumSoupMainView>?

    public override func loadView() {
        self.view = NSView(frame: NSRect(x: 0, y: 0, width: 1240, height: 700))
        self.preferredContentSize = NSSize(width: 1240, height: 700)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        embedSwiftUIIfReady()
    }

    public func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        let au = try DrumSoupAudioUnit(componentDescription: componentDescription, options: [])
        self.audioUnit = au
        return au
    }

    @MainActor
    private func embedSwiftUIIfReady() {
        guard isViewLoaded, let au = audioUnit else { return }
        if hostingController != nil { return }

        let store = DrumSoupStore(audioUnit: au)
        let rootView = DrumSoupMainView(store: store)
        let hc = NSHostingController(rootView: rootView)
        addChild(hc)
        hc.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hc.view)
        NSLayoutConstraint.activate([
            hc.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hc.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hc.view.topAnchor.constraint(equalTo: view.topAnchor),
            hc.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hostingController = hc
    }
}
