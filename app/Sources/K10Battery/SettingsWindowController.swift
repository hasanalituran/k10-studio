import AppKit
import K10BatteryCore
import SwiftUI

final class SettingsStore: ObservableObject {
    @Published var notificationsEnabled: Bool
    @Published var disconnectNotificationsEnabled: Bool
    @Published var menuBarDisplayMode: MenuBarDisplayMode
    @Published var keepAwake: KeepAwakeViewState

    var onNotificationsChange: ((Bool) -> Void)?
    var onDisconnectChange: ((Bool) -> Void)?
    var onMenuBarDisplayModeChange: ((MenuBarDisplayMode) -> Void)?
    var onKeepAwakeToggle: (() -> Void)?

    init(
        notificationsEnabled: Bool,
        disconnectNotificationsEnabled: Bool,
        menuBarDisplayMode: MenuBarDisplayMode,
        keepAwake: KeepAwakeViewState
    ) {
        self.notificationsEnabled = notificationsEnabled
        self.disconnectNotificationsEnabled = disconnectNotificationsEnabled
        self.menuBarDisplayMode = menuBarDisplayMode
        self.keepAwake = keepAwake
    }

    func sync(
        notificationsEnabled: Bool,
        disconnectNotificationsEnabled: Bool,
        menuBarDisplayMode: MenuBarDisplayMode,
        keepAwake: KeepAwakeViewState
    ) {
        if self.notificationsEnabled != notificationsEnabled { self.notificationsEnabled = notificationsEnabled }
        if self.disconnectNotificationsEnabled != disconnectNotificationsEnabled {
            self.disconnectNotificationsEnabled = disconnectNotificationsEnabled
        }
        if self.menuBarDisplayMode != menuBarDisplayMode { self.menuBarDisplayMode = menuBarDisplayMode }
        if self.keepAwake != keepAwake { self.keepAwake = keepAwake }
    }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("Notifications") {
                Toggle("Low battery (20% and 10%)", isOn: Binding(
                    get: { store.notificationsEnabled },
                    set: { value in
                        store.notificationsEnabled = value
                        store.onNotificationsChange?(value)
                    }
                ))
                Toggle("Keyboard disconnected", isOn: Binding(
                    get: { store.disconnectNotificationsEnabled },
                    set: { value in
                        store.disconnectNotificationsEnabled = value
                        store.onDisconnectChange?(value)
                    }
                ))
                Text("Low battery warnings fire once per discharge and respect Focus modes. Disconnect alerts fire only after the keyboard has been gone for a minute.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Menu Bar") {
                Picker("Show", selection: Binding(
                    get: { store.menuBarDisplayMode },
                    set: { value in
                        store.menuBarDisplayMode = value
                        store.onMenuBarDisplayModeChange?(value)
                    }
                )) {
                    ForEach(MenuBarDisplayMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
            }

            Section("Keyboard") {
                HStack(spacing: 8) {
                    Toggle("Keep Awake (disable auto-sleep)", isOn: Binding(
                        get: { store.keepAwake.isOn ?? false },
                        set: { _ in store.onKeepAwakeToggle?() }
                    ))
                    .disabled(!store.keepAwake.canToggle || store.keepAwake.isBusy)
                    if store.keepAwake.isBusy {
                        ProgressView().controlSize(.small)
                    }
                }
                Text(store.keepAwake.statusLine)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("Keep Awake writes the keyboard's own auto-sleep setting over Bluetooth and restarts its Bluetooth module (reconnecting in a few seconds). Battery drains faster while Keep Awake is on.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

final class SettingsWindowController: NSWindowController {
    let store: SettingsStore

    init(store: SettingsStore) {
        self.store = store
        let hosting = NSHostingController(rootView: SettingsView(store: store))
        let window = NSWindow(contentViewController: hosting)
        window.title = "K10 Battery Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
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
