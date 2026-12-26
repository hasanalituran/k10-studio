import AppKit
import SwiftUI

final class LightingStudioWindowController: NSWindowController {
    init(model: LightingStudioModel) {
        let hosting = NSHostingController(rootView: LightingStudioView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "K10 Studio — Lighting Studio"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 1280, height: 800))
        window.minSize = NSSize(width: 1140, height: 700)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.047, green: 0.051, blue: 0.067, alpha: 1)
        window.titlebarAppearsTransparent = true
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
