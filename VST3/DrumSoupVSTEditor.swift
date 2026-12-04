import AppKit
import AudioToolbox
import SwiftUI

typealias AddParameter = @convention(c) (
    UnsafeMutableRawPointer, UInt64, UnsafePointer<CChar>, UnsafePointer<CChar>,
    UnsafePointer<CChar>, Float, Float, Float, Int32
) -> Void
typealias AddChoice = @convention(c) (UnsafeMutableRawPointer, UInt64, UnsafePointer<CChar>) -> Void

// The AU and VST3 adapters read the same parameter catalog.
@_cdecl("DrumSoupVSTRegisterParameters")
func registerParameters(_ context: UnsafeMutableRawPointer, _ add: AddParameter, _ addChoice: AddChoice) {
    for spec in DrumSoupParameterCatalog.allSpecs {
        let units: String
        switch spec.unit {
        case .BPM: units = "BPM"
        case .percent: units = "%"
        default: units = ""
        }
        let choices = spec.valueStrings ?? (spec.isSwitch ? ["Off", "On"] : [])
        spec.name.withCString { name in
            spec.shortLabel.withCString { shortName in
                units.withCString { unit in
                    add(context, spec.id.rawValue, name, shortName, unit, spec.min, spec.max,
                        spec.defaultValue, Int32(max(0, choices.count - 1)))
                }
            }
        }
        for choice in choices {
            choice.withCString { addChoice(context, spec.id.rawValue, $0) }
        }
    }
}

typealias EditorGesture = @convention(c) (UnsafeMutableRawPointer, UInt64) -> Void
typealias EditorChange = @convention(c) (UnsafeMutableRawPointer, UInt64, Float) -> Void
typealias EditorRevision = @convention(c) (UnsafeMutableRawPointer) -> UInt64
typealias EditorDirty = @convention(c) (UnsafeMutableRawPointer) -> Void

@MainActor
private final class VSTEditorBackend: DrumSoupEditorBackend {
    let bridge: DrumSoupEngineBridge
    var parameterTree: AUParameterTree? { nil }

    init(bridge: DrumSoupEngineBridge) {
        self.bridge = bridge
    }

}

@MainActor
private final class VSTEditor: NSViewController {
    private let store: DrumSoupStore
    private let hostingView: NSHostingController<DrumSoupMainView>
    private var timer: Timer?
    private var restoreRevision: UInt64
    private var lastProjectRevision: UInt64
    private let readRestoreRevision: () -> UInt64
    private let markDirty: () -> Void

    init(
        bridge: DrumSoupEngineBridge,
        context: UnsafeMutableRawPointer,
        begin: EditorGesture,
        change: EditorChange,
        end: EditorGesture,
        revision: EditorRevision,
        dirty: EditorDirty
    ) {
        let backend = VSTEditorBackend(bridge: bridge)
        let store = DrumSoupStore(backend: backend)
        self.store = store
        self.hostingView = NSHostingController(rootView: DrumSoupMainView(store: store))
        self.restoreRevision = revision(context)
        self.lastProjectRevision = bridge.projectRevision()
        self.readRestoreRevision = { revision(context) }
        self.markDirty = { dirty(context) }
        super.init(nibName: nil, bundle: nil)

        store.externalBeginParameterGesture = { begin(context, $0.rawValue) }
        store.externalParameterChange = { change(context, $0.rawValue, $1) }
        store.externalEndParameterGesture = { end(context, $0.rawValue) }

        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshFromProcessor()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        timer?.invalidate()
    }

    override func loadView() {
        addChild(hostingView)
        view = hostingView.view
    }

    func refreshFromProcessor() {
        let revision = readRestoreRevision()
        let projectRevision = store.bridge.projectRevision()
        let edited = projectRevision != lastProjectRevision && projectRevision != revision
        lastProjectRevision = projectRevision
        if restoreRevision != revision {
            restoreRevision = revision
            store.refreshFromBackend()
        }
        if edited { markDirty() }
    }
}

@_cdecl("DrumSoupVSTCreateEditor")
func createEditor(
    _ bridge: UnsafeMutableRawPointer,
    _ context: UnsafeMutableRawPointer,
    _ begin: EditorGesture,
    _ change: EditorChange,
    _ end: EditorGesture,
    _ revision: EditorRevision,
    _ dirty: EditorDirty
) -> UnsafeMutableRawPointer {
    let address = MainActor.assumeIsolated {
        let engineBridge = Unmanaged<DrumSoupEngineBridge>.fromOpaque(bridge).takeUnretainedValue()
        let editor = VSTEditor(bridge: engineBridge, context: context, begin: begin, change: change,
                               end: end, revision: revision, dirty: dirty)
        return UInt(bitPattern: Unmanaged.passRetained(editor).toOpaque())
    }
    return UnsafeMutableRawPointer(bitPattern: address)!
}

@_cdecl("DrumSoupVSTEditorView")
func editorView(_ editor: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer {
    let address = MainActor.assumeIsolated {
        let controller = Unmanaged<VSTEditor>.fromOpaque(editor).takeUnretainedValue()
        return UInt(bitPattern: Unmanaged.passUnretained(controller.view).toOpaque())
    }
    return UnsafeMutableRawPointer(bitPattern: address)!
}

@_cdecl("DrumSoupVSTDestroyEditor")
func destroyEditor(_ editor: UnsafeMutableRawPointer) {
    MainActor.assumeIsolated {
        let retained = Unmanaged<VSTEditor>.fromOpaque(editor)
        retained.takeUnretainedValue().refreshFromProcessor()
        retained.release()
    }
}

@_cdecl("DrumSoupVSTMinimumEditorSize")
func minimumEditorSize(_ width: UnsafeMutablePointer<Int32>, _ height: UnsafeMutablePointer<Int32>) {
    MainActor.assumeIsolated {
        width.pointee = Int32(DrumSoupMainView.minimumWidth)
        height.pointee = Int32(DrumSoupMainView.minimumHeight)
    }
}
