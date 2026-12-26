import K10BatteryCore
import SwiftUI

struct LightingStudioInspector: View {
    @ObservedObject var model: LightingStudioModel
    private let twoColumns = [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Inspector")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(StudioTheme.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 12)

            ScrollView {
                if let theme = model.selectedTheme {
                    VStack(alignment: .leading, spacing: 18) {
                        switch theme.activeMode {
                        case .solid:
                            solidInspector(theme)
                        case .perKey:
                            perKeyInspector(theme)
                        case .effect:
                            effectInspector(theme)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(width: StudioTheme.inspectorWidth)
        .background(StudioTheme.inspector)
    }

    // MARK: - Shared pieces

    private var rangeEnds: some View {
        HStack {
            Text("Dim")
            Spacer()
            Text("Max")
        }
        .font(.system(size: 10))
        .foregroundStyle(StudioTheme.muted)
    }

    private func brightnessGroup(title: String, value: UInt8, onChange: @escaping (Int) -> Void) -> some View {
        StudioInspectorGroup(title: title, trailing: "\(value)") {
            StudioSlider(value: Int(value), range: 0...15, label: title, onChange: onChange)
            rangeEnds
        }
    }

    // MARK: - Solid

    @ViewBuilder
    private func solidInspector(_ theme: LightingTheme) -> some View {
        StudioInspectorGroup(title: "Colour") {
            HStack(spacing: 10) {
                StudioColorWell(color: theme.solid.color) { color in
                    model.updateSelected { $0.solid.color = color }
                }
                .frame(width: 46, height: 46)
                StudioHexField(color: theme.solid.color) { color in
                    model.updateSelected { $0.solid.color = color }
                }
            }
            StudioSwatches(palette: model.palette, selected: theme.solid.color) { color in
                model.updateSelected { $0.solid.color = color }
            }
        }
        brightnessGroup(title: "Brightness", value: theme.solid.brightness) { value in
            model.updateSelected { $0.solid.brightness = ThemeGenerators.clampedBrightness(value) }
        }
        StudioInspectorGroup(title: "Tip") {
            Text("Solid themes push one static colour to all 104 keys. Pick a colour or type a hex code, then apply when the keyboard is on USB-C Cable mode.")
                .font(.system(size: 11))
                .foregroundStyle(StudioTheme.muted)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Per-key

    @ViewBuilder
    private func perKeyInspector(_ theme: LightingTheme) -> some View {
        StudioInspectorGroup(title: "Brush") {
            HStack(spacing: 10) {
                StudioColorWell(color: model.brushColor) { color in
                    model.brushColor = color
                    model.erasing = false
                }
                .frame(width: 46, height: 46)
                StudioHexField(color: model.brushColor) { color in
                    model.brushColor = color
                    model.erasing = false
                }
            }
            StudioSwatches(palette: model.palette, selected: model.brushColor) { color in
                model.brushColor = color
                model.erasing = false
            }
        }

        StudioInspectorGroup(title: "Tools") {
            LazyVGrid(columns: twoColumns, spacing: 7) {
                StudioToolButton(
                    title: model.erasing ? "Erasing" : "Erase",
                    systemImage: "eraser",
                    isActive: model.erasing
                ) {
                    model.erasing.toggle()
                }
                StudioToolButton(title: "Fill", systemImage: "paintbrush.pointed.fill") {
                    if model.erasing {
                        model.resetPerKey()
                    } else {
                        model.fillAll()
                    }
                }
                StudioToolButton(title: "Randomise", systemImage: "dice") {
                    model.randomise()
                }
                StudioToolButton(title: "Reset", systemImage: "arrow.counterclockwise") {
                    model.resetPerKey()
                }
            }
        }

        StudioInspectorGroup(title: "Gradient") {
            HStack(spacing: 8) {
                StudioColorWell(color: model.gradientStart) { color in
                    model.gradientStart = color
                }
                .frame(width: 32, height: 32)
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StudioTheme.muted)
                StudioColorWell(color: model.gradientEnd) { color in
                    model.gradientEnd = color
                }
                .frame(width: 32, height: 32)
                Spacer(minLength: 0)
                Button("Apply") {
                    model.applyGradient()
                }
                .buttonStyle(StudioPressableButtonStyle())
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(StudioTheme.text)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(StudioTheme.surfaceStrong)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(StudioTheme.strokeStrong, lineWidth: 1)
                )
            }
            StudioSegmented(
                options: [(true, "Horizontal"), (false, "Vertical")],
                value: model.horizontalGradient
            ) { horizontal in
                model.horizontalGradient = horizontal
            }
        }

        brightnessGroup(title: "Brightness", value: theme.perKey.brightness) { value in
            model.updateSelected { $0.perKey.brightness = ThemeGenerators.clampedBrightness(value) }
        }
    }

    // MARK: - Effect

    @ViewBuilder
    private func effectInspector(_ theme: LightingTheme) -> some View {
        let definition = EffectCatalog.definition(for: theme.effect.value)
        StudioInspectorGroup(title: "Effect") {
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(EffectCatalog.all, id: \.value) { effect in
                        EffectListRow(effect: effect, isSelected: effect.value == theme.effect.value) {
                            model.updateSelected { current in
                                current.effect.value = effect.value
                                if effect.hasColor, current.effect.color == nil {
                                    current.effect.color = .white
                                }
                            }
                        }
                    }
                }
                .padding(4)
            }
            .frame(height: 178)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(StudioTheme.insetSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(StudioTheme.stroke, lineWidth: 1)
            )
        }

        if let definition {
            if definition.hasColor {
                StudioInspectorGroup(title: "Colour") {
                    HStack(spacing: 10) {
                        StudioColorWell(color: theme.effect.resolvedColor) { color in
                            model.updateSelected { $0.effect.color = color }
                        }
                        .frame(width: 46, height: 46)
                        StudioHexField(color: theme.effect.resolvedColor) { color in
                            model.updateSelected { $0.effect.color = color }
                        }
                    }
                    StudioSwatches(palette: model.palette, selected: theme.effect.resolvedColor) { color in
                        model.updateSelected { $0.effect.color = color }
                    }
                }
            }
            if definition.hasBrightness {
                brightnessGroup(title: "Brightness", value: theme.effect.brightness) { value in
                    model.updateSelected { $0.effect.brightness = ThemeGenerators.clampedBrightness(value) }
                }
            }
            if definition.hasSpeed {
                brightnessGroup(title: "Speed", value: theme.effect.speed) { value in
                    model.updateSelected { $0.effect.speed = ThemeGenerators.clampedSpeed(value) }
                }
            }
            if definition.hasDirection {
                StudioInspectorGroup(title: "Direction") {
                    LazyVGrid(columns: twoColumns, spacing: 6) {
                        ForEach(Array(directionTitles.enumerated()), id: \.offset) { index, title in
                            DirectionButton(title: title, isSelected: theme.effect.direction == UInt8(index)) {
                                model.updateSelected { $0.effect.direction = ThemeGenerators.clampedDirection(index) }
                            }
                        }
                    }
                }
            }
            if !definition.hasColor && !definition.hasBrightness && !definition.hasSpeed && !definition.hasDirection {
                Text("This mode has no options. Pick another effect to light the keys.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioTheme.muted)
            }
        }
    }

    private var directionTitles: [String] {
        ["Left → Right", "Right → Left", "Down → Up", "Up → Down"]
    }
}

private struct EffectListRow: View {
    let effect: EffectDefinition
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(effect.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? StudioTheme.text : (hovering ? StudioTheme.text : StudioTheme.secondary))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? StudioTheme.surfaceStrong : (hovering ? StudioTheme.surface : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering = $0 }
    }
}

private struct DirectionButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? StudioTheme.text : StudioTheme.secondary)
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? StudioTheme.selectedSurface : (hovering ? StudioTheme.surface : StudioTheme.insetSurface))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isSelected ? StudioTheme.strokeStrong : (hovering ? StudioTheme.strokeStrong : StudioTheme.stroke),
                            lineWidth: 1
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering = $0 }
    }
}
