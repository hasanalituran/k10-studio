import AppKit
import K10BatteryCore
import SwiftUI

final class SettingsStore: ObservableObject {
    @Published var notificationsEnabled: Bool
    @Published var disconnectNotificationsEnabled: Bool
    @Published var menuBarDisplayMode: MenuBarDisplayMode
    @Published var autoSleep: AutoSleepViewState
    @Published var appearance: AppAppearance

    var onNotificationsChange: ((Bool) -> Void)?
    var onDisconnectChange: ((Bool) -> Void)?
    var onMenuBarDisplayModeChange: ((MenuBarDisplayMode) -> Void)?
    var onSelectAutoSleep: ((AutoSleepSetting) -> Void)?
    var onAppearanceChange: ((AppAppearance) -> Void)?

    init(
        notificationsEnabled: Bool,
        disconnectNotificationsEnabled: Bool,
        menuBarDisplayMode: MenuBarDisplayMode,
        autoSleep: AutoSleepViewState,
        appearance: AppAppearance = .dark
    ) {
        self.notificationsEnabled = notificationsEnabled
        self.disconnectNotificationsEnabled = disconnectNotificationsEnabled
        self.menuBarDisplayMode = menuBarDisplayMode
        self.autoSleep = autoSleep
        self.appearance = appearance
    }

    func sync(
        notificationsEnabled: Bool,
        disconnectNotificationsEnabled: Bool,
        menuBarDisplayMode: MenuBarDisplayMode,
        autoSleep: AutoSleepViewState,
        appearance: AppAppearance = .dark
    ) {
        if self.notificationsEnabled != notificationsEnabled { self.notificationsEnabled = notificationsEnabled }
        if self.disconnectNotificationsEnabled != disconnectNotificationsEnabled {
            self.disconnectNotificationsEnabled = disconnectNotificationsEnabled
        }
        if self.menuBarDisplayMode != menuBarDisplayMode { self.menuBarDisplayMode = menuBarDisplayMode }
        if self.autoSleep != autoSleep { self.autoSleep = autoSleep }
        if self.appearance != appearance { self.appearance = appearance }
    }
}

final class SettingsWindowController: NSWindowController {
    let store: SettingsStore

    init(store: SettingsStore, onDone: @escaping () -> Void) {
        self.store = store
        let hosting = NSHostingController(rootView: SettingsView(store: store, onDone: onDone))
        let window = NSWindow(contentViewController: hosting)
        window.title = "K10 Studio Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.backgroundColor = StudioTheme.windowNSColor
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
