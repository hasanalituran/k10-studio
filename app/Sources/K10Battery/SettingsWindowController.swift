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
    var onDone: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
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
                    footnote("Low battery alerts fire once per discharge; disconnect alerts wait 60 seconds. Focus modes are respected.")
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
                    .pickerStyle(.menu)
                    if store.menuBarDisplayMode == .none {
                        footnote("Menu bar item hidden. Reopen K10 Battery from Applications or Spotlight to get back to Settings. The Batteries widget stays updated.")
                    }
                }

                Section("Keyboard") {
                    Picker("Auto-sleep", selection: Binding(
                        get: { store.autoSleep.setting ?? .tenMinutes },
                        set: { value in store.onSelectAutoSleep?(value) }
                    )) {
                        ForEach(AutoSleepSetting.allCases, id: \.self) { setting in
                            Text(setting.title).tag(setting)
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(!store.autoSleep.canChange || store.autoSleep.isBusy)

                    // Only show a status row while it adds information (updating,
                    // waiting for verification, or not read yet); once the setting is
                    // known the picker above already shows it.
                    if store.autoSleep.isBusy || store.autoSleep.pendingVerification || store.autoSleep.setting == nil {
                        HStack(spacing: 6) {
                            if store.autoSleep.isBusy {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: store.autoSleep.statusSymbol)
                                    .foregroundStyle(store.autoSleep.isKeepAwake ? Color.orange : Color.secondary)
                            }
                            Text(store.autoSleep.statusLine)
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)

            Divider()

            HStack {
                Spacer()
                Button("Done") { onDone() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 440)
        .onExitCommand { onDone() }
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

final class SettingsWindowController: NSWindowController {
    let store: SettingsStore

    init(store: SettingsStore, onDone: @escaping () -> Void) {
        self.store = store
        let hosting = NSHostingController(rootView: SettingsView(store: store, onDone: onDone))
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
