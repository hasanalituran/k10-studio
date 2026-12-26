import AppKit
import SwiftUI

final class LightingStudioWindowController: NSWindowController {
    init(model: LightingStudioModel) {
        let hosting = NSHostingController(rootView: LightingStudioView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "K10 Studio — Lighting Studio"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 960, height: 660))
        window.minSize = NSSize(width: 900, height: 600)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
