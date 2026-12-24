import AppKit
import K10BatteryCore
import SwiftUI

final class SettingsStore: ObservableObject {
    @Published var notificationsEnabled: Bool
    @Published var disconnectNotificationsEnabled: Bool
    @Published var menuBarDisplayMode: MenuBarDisplayMode
    @Published var autoSleep: AutoSleepViewState

    var onNotificationsChange: ((Bool) -> Void)?
    var onDisconnectChange: ((Bool) -> Void)?
    var onMenuBarDisplayModeChange: ((MenuBarDisplayMode) -> Void)?
    var onSelectAutoSleep: ((AutoSleepSetting) -> Void)?

    init(
        notificationsEnabled: Bool,
        disconnectNotificationsEnabled: Bool,
        menuBarDisplayMode: MenuBarDisplayMode,
        autoSleep: AutoSleepViewState
    ) {
        self.notificationsEnabled = notificationsEnabled
        self.disconnectNotificationsEnabled = disconnectNotificationsEnabled
        self.menuBarDisplayMode = menuBarDisplayMode
        self.autoSleep = autoSleep
    }

    func sync(
        notificationsEnabled: Bool,
        disconnectNotificationsEnabled: Bool,
        menuBarDisplayMode: MenuBarDisplayMode,
        autoSleep: AutoSleepViewState
    ) {
        if self.notificationsEnabled != notificationsEnabled { self.notificationsEnabled = notificationsEnabled }
        if self.disconnectNotificationsEnabled != disconnectNotificationsEnabled {
            self.disconnectNotificationsEnabled = disconnectNotificationsEnabled
        }
        if self.menuBarDisplayMode != menuBarDisplayMode { self.menuBarDisplayMode = menuBarDisplayMode }
        if self.autoSleep != autoSleep { self.autoSleep = autoSleep }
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
                if store.menuBarDisplayMode == .none {
                    Text("The menu bar item is hidden. The app keeps running and the Batteries widget stays updated. Reopen K10 Battery from Applications (or Spotlight) to show Settings again.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Keyboard Auto-Sleep") {
                if store.autoSleep.isBusy {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Updating…").foregroundStyle(.secondary)
                    }
                }
                Picker("Auto-sleep", selection: Binding(
                    get: { store.autoSleep.setting ?? .tenMinutes },
                    set: { value in store.onSelectAutoSleep?(value) }
                )) {
                    ForEach(AutoSleepSetting.allCases, id: \.self) { setting in
                        Text(setting.title).tag(setting)
                    }
                }
                .pickerStyle(.radioGroup)
                .disabled(!store.autoSleep.canChange || store.autoSleep.isBusy)
                Text(store.autoSleep.statusLine)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("Changing this writes the keyboard's own auto-sleep setting over Bluetooth and restarts its Bluetooth module (reconnecting in a few seconds). Never (Keep Awake) disables auto-sleep and drains the battery faster.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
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
