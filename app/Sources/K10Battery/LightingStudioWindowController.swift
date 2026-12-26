import AppKit
import SwiftUI

final class LightingStudioWindowController: NSWindowController, NSWindowDelegate {
    /// Called when the user closes the window so the owner can release this controller
    /// (tearing down the SwiftUI timelines instead of keeping them scheduled).
    var onClose: (() -> Void)?

    init(model: LightingStudioModel) {
        let hosting = NSHostingController(rootView: LightingStudioView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "K10 Studio — Lighting Studio"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 1280, height: 800))
        window.minSize = NSSize(width: 1140, height: 700)
        window.isReleasedWhenClosed = false
        window.backgroundColor = StudioTheme.windowNSColor
        window.titlebarAppearsTransparent = true
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func windowWillClose(_ notification: Notification) {
        let handler = onClose
        DispatchQueue.main.async { handler?() }
    }

    func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
