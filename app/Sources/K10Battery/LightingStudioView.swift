import AppKit
import K10BatteryCore
import SwiftUI

extension ThemeModeKind {
    var iconName: String {
        switch self {
        case .solid: return "circle.fill"
        case .perKey: return "keyboard"
        case .effect: return "sparkles"
        }
    }

    var subtitle: String {
        switch self {
        case .solid: return "Solid colour theme"
        case .perKey: return "Per-key custom theme"
        case .effect: return "Built-in effect theme"
        }
    }
}

struct LightingStudioView: View {
    @ObservedObject var model: LightingStudioModel
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar
                Rectangle()
                    .fill(StudioTheme.stroke)
                    .frame(width: 1)
                mainPane
                Rectangle()
                    .fill(StudioTheme.stroke)
                    .frame(width: 1)
                LightingStudioInspector(model: model)
            }
        }
        .background(StudioTheme.windowBackground)
        .frame(minWidth: 1140, minHeight: 700)
        .alert("Delete “\(model.selectedTheme?.name ?? "theme")”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { model.deleteSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This theme will be removed from your library.")
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
            HStack(spacing: 8) {
                Text("Themes")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(StudioTheme.secondary)
                Spacer(minLength: 0)
                Text("\(model.library.themes.count) / \(ThemeLibrary.maxThemes)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(StudioTheme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(model.library.themes) { theme in
                        SidebarThemeCard(theme: theme, isSelected: theme.id == model.library.selectedID) {
                            model.selectTheme(theme.id)
                            model.erasing = false
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }

            sidebarFooter
        }
        .frame(width: StudioTheme.sidebarWidth)
        .background(StudioTheme.sidebar)
    }

    private var brandHeader: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: StudioTheme.iconShadow, radius: 8, x: 0, y: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text("K10 Studio")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(StudioTheme.text)
                Text("Lighting Studio")
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private var sidebarFooter: some View {
        HStack(spacing: 6) {
            SidebarActionButton(title: "New", systemImage: "plus") {
                model.addTheme()
            }
            .disabled(model.library.themes.count >= ThemeLibrary.maxThemes)
            SidebarActionButton(title: "Duplicate", systemImage: "plus.square.on.square") {
                model.duplicateSelected()
            }
            .disabled(model.library.themes.count >= ThemeLibrary.maxThemes)
            SidebarActionButton(title: "Delete", systemImage: "trash", isDestructive: true) {
                confirmDelete = true
            }
            .disabled(model.library.themes.count <= 1)
        }
        .padding(.horizontal, 12)
        .frame(height: 58)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            Rectangle().fill(StudioTheme.stroke).frame(height: 1)
        }
    }

    // MARK: - Main pane

    private var mainPane: some View {
        VStack(spacing: 0) {
            header
            stageArea
            bottomBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StudioTheme.stage)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            if let theme = model.selectedTheme {
                VStack(alignment: .leading, spacing: 2) {
                    TextField("Theme name", text: Binding(
                        get: { theme.name },
                        set: { newValue in model.updateSelected { $0.name = newValue } }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(StudioTheme.text)
                    .frame(maxWidth: 420)
                    Text(theme.activeMode.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.secondary)
                }
            }
            Spacer(minLength: 0)
            modeTabs
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 16)
    }

    private var modeTabs: some View {
        HStack(spacing: 2) {
            ForEach(ThemeModeKind.allCases, id: \.self) { kind in
                let selected = model.selectedTheme?.activeMode == kind
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        model.updateSelected { $0.activeMode = kind }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: kind.iconName)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(kind.title)
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    }
                    .foregroundStyle(selected ? StudioTheme.text : StudioTheme.secondary)
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(selected ? StudioTheme.selectedSurface : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(StudioTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(StudioTheme.stroke, lineWidth: 1)
        )
    }

    private var stageArea: some View {
        ZStack {
            LinearGradient(
                colors: [StudioTheme.stageTop, StudioTheme.stageBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            if let theme = model.selectedTheme {
                KeyboardStageContent(model: model, theme: theme)
            } else {
                Text("No theme selected")
                    .font(.system(size: 13))
                    .foregroundStyle(StudioTheme.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(model.usbReady ? StudioTheme.green : StudioTheme.muted)
                    .frame(width: 7, height: 7)
                Text(model.usbReady ? "USB cable ready" : "USB-C cable required")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.usbReady ? StudioTheme.text : StudioTheme.secondary)
                Text("·")
                    .foregroundStyle(StudioTheme.muted)
                Text(model.usbReady ? "Keychron K10 connected in Cable mode" : "Plug in USB-C in Cable mode to apply")
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(0)
            }
            .layoutPriority(0)

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                if let result = model.lastResult {
                    switch result {
                    case .applied:
                        Text("Applied ✓")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioTheme.successText)
                            .transition(.opacity)
                    case .failed(let message):
                        Text(message)
                            .font(.system(size: 11.5))
                            .foregroundStyle(StudioTheme.dangerText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 190, alignment: .trailing)
                            .transition(.opacity)
                    }
                }
                if model.isApplying {
                    ProgressView()
                        .controlSize(.small)
                }
                Text("⌘↩")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(StudioTheme.muted)
                Button {
                    model.applySelected()
                } label: {
                    Text(model.isApplying ? "Applying…" : "Apply to Keyboard")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(StudioTheme.badgeText)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(StudioTheme.selectedFill.opacity(0.95))
                        )
                }
                .buttonStyle(StudioPressableButtonStyle())
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(!model.usbReady || model.isApplying)
                .opacity(model.usbReady && !model.isApplying ? 1 : 0.45)
                .fixedSize()
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 20)
        .frame(height: 58)
        .background(StudioTheme.bottomBar)
        .overlay(alignment: .top) {
            Rectangle().fill(StudioTheme.stroke).frame(height: 1)
        }
        .animation(.easeOut(duration: 0.2), value: model.lastResult)
    }
}

// MARK: - Sidebar pieces

private struct SidebarThemeCard: View {
    let theme: LightingTheme
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                MiniThemePreview(theme: theme)
                    .frame(width: 54, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(isSelected ? StudioTheme.activeStroke : StudioTheme.stroke, lineWidth: 1)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.name.isEmpty ? "Untitled" : theme.name)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? StudioTheme.text : StudioTheme.text.opacity(0.86))
                        .lineLimit(1)
                    Text(theme.activeMode.title)
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioTheme.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? StudioTheme.selectedSurface : (hovering ? StudioTheme.surface : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? StudioTheme.strokeStrong : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.16), value: hovering)
        .animation(.easeOut(duration: 0.16), value: isSelected)
    }
}

private struct SidebarActionButton: View {
    let title: String
    let systemImage: String
    var isDestructive: Bool = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 10.5, weight: .medium))
                    .opacity(0.85)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isDestructive && hovering && isEnabled ? StudioTheme.destructiveText : StudioTheme.text)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering && isEnabled ? StudioTheme.surfaceStrong : StudioTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        isDestructive && hovering && isEnabled
                            ? StudioTheme.red.opacity(0.3)
                            : (hovering && isEnabled ? StudioTheme.strokeStrong : StudioTheme.stroke),
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.16), value: hovering)
    }
}
