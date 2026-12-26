import AppKit
import K10BatteryCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    var onDone: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                brandHeader

                StudioSettingsSection(title: "Notifications") {
                    Toggle("Low battery (20% and 10%)", isOn: Binding(
                        get: { store.notificationsEnabled },
                        set: { value in
                            store.notificationsEnabled = value
                            store.onNotificationsChange?(value)
                        }
                    ))
                    .toggleStyle(StudioToggleStyle())
                    .padding(.horizontal, 14)
                    StudioSettingsDivider()
                    Toggle("Keyboard disconnected", isOn: Binding(
                        get: { store.disconnectNotificationsEnabled },
                        set: { value in
                            store.disconnectNotificationsEnabled = value
                            store.onDisconnectChange?(value)
                        }
                    ))
                    .toggleStyle(StudioToggleStyle())
                    .padding(.horizontal, 14)
                    StudioSettingsDivider()
                    StudioSettingsFootnote(
                        text: "Low battery alerts fire once per discharge; disconnect alerts wait 60 seconds. Focus modes are respected."
                    )
                }

                StudioSettingsSection(title: "Menu Bar") {
                    StudioSettingsRow(title: "Show") {
                        StudioMenuPicker(
                            options: MenuBarDisplayMode.allCases.map { ($0, $0.title) },
                            value: store.menuBarDisplayMode,
                            label: "Show"
                        ) { value in
                            store.menuBarDisplayMode = value
                            store.onMenuBarDisplayModeChange?(value)
                        }
                    }
                    if store.menuBarDisplayMode == .none {
                        StudioSettingsDivider()
                        StudioSettingsFootnote(
                            text: "Menu bar item hidden. Reopen K10 Studio from Applications or Spotlight to get back to Settings. The Batteries widget stays updated."
                        )
                    }
                }

                StudioSettingsSection(title: "Keyboard") {
                    StudioSettingsRow(title: "Auto-sleep") {
                        StudioMenuPicker(
                            options: AutoSleepSetting.allCases.map { ($0, $0.title) },
                            value: store.autoSleep.setting,
                            label: "Auto-sleep"
                        ) { value in
                            store.onSelectAutoSleep?(value)
                        }
                        .disabled(!store.autoSleep.canChange || store.autoSleep.isBusy)
                    }
                    if store.autoSleep.isBusy || store.autoSleep.pendingVerification || store.autoSleep.setting == nil {
                        StudioSettingsDivider()
                        StudioAutoSleepStatusRow(autoSleep: store.autoSleep)
                    }
                }

                StudioSettingsSection(title: "Appearance") {
                    StudioSettingsRow(title: "Theme") {
                        StudioSegmented(
                            options: AppAppearance.allCases.map { ($0, $0.title) },
                            value: store.appearance
                        ) { value in
                            store.appearance = value
                            store.onAppearanceChange?(value)
                        }
                        .frame(width: 186)
                    }
                    StudioSettingsDivider()
                    StudioSettingsFootnote(text: "Applies to K10 Studio windows and menu. System follows macOS.")
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 20)

            footer
        }
        .frame(width: 500)
        .background(StudioTheme.windowBackground)
        .onExitCommand { onDone() }
    }

    private var brandHeader: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text("K10 Studio")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(StudioTheme.text)
                Text("Settings")
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                onDone()
            } label: {
                Text("Done")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(StudioTheme.badgeText)
                    .padding(.horizontal, 18)
                    .frame(height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(StudioTheme.selectedFill.opacity(0.95))
                    )
            }
            .buttonStyle(StudioPressableButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .frame(height: 58)
        .background(StudioTheme.bottomBar)
        .overlay(alignment: .top) {
            Rectangle().fill(StudioTheme.stroke).frame(height: 1)
        }
    }
}

// MARK: - Settings building blocks

private struct StudioSettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(StudioTheme.text)
            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(StudioTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(StudioTheme.stroke, lineWidth: 1)
            )
        }
    }
}

private struct StudioSettingsRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(StudioTheme.text)
            Spacer(minLength: 0)
            content()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
    }
}

private struct StudioSettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(StudioTheme.stroke)
            .frame(height: 1)
            .padding(.horizontal, 14)
    }
}

private struct StudioSettingsFootnote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(StudioTheme.muted)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
    }
}

private struct StudioAutoSleepStatusRow: View {
    let autoSleep: AutoSleepViewState

    var body: some View {
        HStack(spacing: 7) {
            if autoSleep.isBusy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: autoSleep.statusSymbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(autoSleep.isKeepAwake ? StudioTheme.green : StudioTheme.muted)
            }
            Text(autoSleep.statusLine)
                .font(.system(size: 11.5))
                .foregroundStyle(StudioTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

/// Compact menu-style picker styled like the Studio controls.
struct StudioMenuPicker<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    let value: Value?
    var label: String? = nil
    let onChange: (Value) -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    private var selectedTitle: String {
        guard let value else { return "—" }
        return options.first(where: { $0.value == value })?.title ?? "—"
    }

    var body: some View {
        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    onChange(option.value)
                } label: {
                    if let value, option.value == value {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selectedTitle)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isEnabled ? StudioTheme.text : StudioTheme.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(StudioTheme.muted)
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(StudioTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        hovering && isEnabled ? StudioTheme.strokeStrong : StudioTheme.stroke,
                        lineWidth: 1
                    )
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text(label ?? selectedTitle))
        .accessibilityValue(Text(selectedTitle))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.72)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
    }
}
