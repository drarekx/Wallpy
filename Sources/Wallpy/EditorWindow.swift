import AVKit
import SwiftUI

// MARK: - Window

/// Large, resizable editor window (dark, monitor + timeline + inspector).
/// Owns the temporary work folder and deletes it when the window closes.
@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private static var open: Set<EditorWindowController> = []

    private let model: EditorModel
    private let workDir: URL
    private var keyMonitor: Any?

    /// `canKeepOriginal`: the source is a temporary download that may be saved to Originals on close.
    static func open(url: URL, info: SourceInfo, name: String, workDir: URL, canKeepOriginal: Bool = false) {
        let controller = EditorWindowController(url: url, info: info, name: name, workDir: workDir,
                                                canKeepOriginal: canKeepOriginal)
        open.insert(controller)
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init(url: URL, info: SourceInfo, name: String, workDir: URL, canKeepOriginal: Bool) {
        self.workDir = workDir
        model = EditorModel(url: url, info: info, name: name, workDir: workDir, canKeepOriginal: canKeepOriginal)

        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: max(1100, visible.width * 0.85), height: max(720, visible.height * 0.85))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = tr("Editor de bucle — %@", name)
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 1000, height: 680)
        window.isReleasedWhenClosed = false
        super.init(window: window)

        window.delegate = self
        let hosting = NSHostingController(rootView: EditorRootView(model: model) { [weak window] in
            window?.performClose(nil)
        })
        // Let the window, not SwiftUI's ideal size, decide how big the editor is.
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(size)
        window.center()
        installKeyMonitor()
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        model.teardown()
        if model.canKeepOriginal && model.keepOriginal {
            OriginalsLibrary.shared.keep(file: model.url, name: model.baseName, info: model.info)
        }
        try? FileManager.default.removeItem(at: workDir)
        Self.open.remove(self)
    }

    /// Premiere-style shortcuts. Ignored while typing in a text field.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window,
                  !(self.window?.firstResponder is NSText) else { return event }
            let shift = event.modifierFlags.contains(.shift)
            if event.modifierFlags.contains(.command) { return event }
            if event.modifierFlags.contains(.option), event.keyCode == 123 || event.keyCode == 124 {
                // ⌥← ⌥→ move the whole clip by a frame (⇧ for one second).
                let step = shift ? 1 : model.frameDuration
                model.moveClip(by: event.keyCode == 123 ? -step : step)
                return nil
            }
            switch event.keyCode {
            case 49: model.togglePlay()                                  // space
            case 123: shift ? model.nudge(seconds: -1) : model.step(frames: -1)  // ←
            case 124: shift ? model.nudge(seconds: 1) : model.step(frames: 1)    // →
            case 126: model.goToIn()                                     // ↑
            case 125: model.goToOut()                                    // ↓
            default:
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "i": model.markIn()
                case "o": model.markOut()
                case "n": model.addClip()
                case "l": model.loopRange.toggle()
                case "j": model.nudge(seconds: -5)
                case "k": model.pause()
                case "+", "=": model.zoom(by: 1.5)
                case "-": model.zoom(by: 1 / 1.5)
                default: return event
                }
            }
            return nil
        }
    }
}
