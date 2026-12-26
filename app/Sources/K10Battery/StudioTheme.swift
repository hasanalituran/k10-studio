import AppKit
import K10BatteryCore
import SwiftUI

// MARK: - Colour bridging

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }

    init(lighting color: LightingColor) {
        self.init(
            .sRGB,
            red: Double(color.r) / 255.0,
            green: Double(color.g) / 255.0,
            blue: Double(color.b) / 255.0,
            opacity: 1
        )
    }
}

extension LightingColor {
    var swiftUIColor: Color {
        Color(lighting: self)
    }

    var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: 1
        )
    }

    init(nsColor: NSColor) {
        let converted = nsColor.usingColorSpace(.sRGB) ?? NSColor.black
        func channel(_ value: CGFloat) -> UInt8 {
            guard value.isFinite else { return 0 }
            let scaled = (Double(value) * 255).rounded()
            guard scaled.isFinite else { return 0 }
            return UInt8(min(255, max(0, scaled)))
        }
        self.init(
            r: channel(converted.redComponent),
            g: channel(converted.greenComponent),
            b: channel(converted.blueComponent)
        )
    }

    var luminance: Double {
        (0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)) / 255.0
    }

    var contrastTextColor: Color {
        luminance > 0.62 ? Color(hex: 0x111318) : Color(hex: 0xF4F5F7)
    }
}

// MARK: - Studio theme

extension NSColor {
    fileprivate convenience init(studioHex hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

/// Shared design tokens for Lighting Studio and Settings. Colours resolve dynamically
/// against the effective appearance, so one token covers both Light and Dark themes.
enum StudioTheme {
    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private static func hex(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(studioHex: isDark(appearance) ? dark : light)
        })
    }

    private static func veil(light: Double, dark: Double) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            isDark(appearance)
                ? NSColor.white.withAlphaComponent(dark)
                : NSColor.black.withAlphaComponent(light)
        })
    }

    private static func shadow(light: Double, dark: Double) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor.black.withAlphaComponent(isDark(appearance) ? dark : light)
        })
    }

    // MARK: Surfaces

    static let windowBackground = Color(nsColor: windowNSColor)
    static let sidebar = hex(light: 0xECEEF2, dark: 0x101217)
    static let stage = hex(light: 0xF6F7FA, dark: 0x111319)
    static let stageTop = hex(light: 0xF8F9FB, dark: 0x111319)
    static let stageBottom = hex(light: 0xEFF1F5, dark: 0x0E1014)
    static let inspector = hex(light: 0xF1F3F6, dark: 0x13151B)
    static let bottomBar = hex(light: 0xECEEF2, dark: 0x0D0F13)
    static let keyboardShell = hex(light: 0xE6E9EF, dark: 0x0C0D11)
    static let keyCap = hex(light: 0xFFFFFF, dark: 0x1A1D24)
    static let keyCapHover = hex(light: 0xF1F3F7, dark: 0x232833)

    static let windowNSColor: NSColor = NSColor(name: nil) { appearance in
        isDark(appearance) ? NSColor(studioHex: 0x0C0D11) : NSColor(studioHex: 0xF4F5F8)
    }

    static let surface = veil(light: 0.04, dark: 0.045)
    static let surfaceStrong = veil(light: 0.07, dark: 0.075)
    static let selectedSurface = veil(light: 0.07, dark: 0.075)
    static let insetSurface = veil(light: 0.024, dark: 0.022)
    static let stroke = veil(light: 0.085, dark: 0.08)
    static let strokeStrong = veil(light: 0.16, dark: 0.16)
    static let activeStroke = veil(light: 0.25, dark: 0.26)

    // MARK: Text & accents

    static let text = hex(light: 0x16181D, dark: 0xF2F3F5)
    static let secondary = hex(light: 0x5D6573, dark: 0x9AA1AD)
    static let muted = hex(light: 0x5F6672, dark: 0x7C8391)
    static let badgeText = hex(light: 0xFFFFFF, dark: 0x111318)
    static let selectedFill = hex(light: 0x1B1E25, dark: 0xEEF0F3)
    static let green = hex(light: 0x1E9E47, dark: 0x30D158)
    static let red = hex(light: 0xD93B3B, dark: 0xFF5C5C)
    static let successText = hex(light: 0x1B7F3B, dark: 0x6EDB8B)
    static let dangerText = hex(light: 0xB83232, dark: 0xFF8C8C)
    static let destructiveText = hex(light: 0xC42F2F, dark: 0xFF8B8B)
    static let defaultAccent = hex(light: 0x5B58D6, dark: 0x5856D6)
    static let switchOn = hex(light: 0x1B8F42, dark: 0x1F8F45)

    // MARK: Keyboard & controls

    static let keyCapDead = veil(light: 0.03, dark: 0.04)
    static let miniUnlitKey = veil(light: 0.16, dark: 0.11)
    static let litStroke = Color.white.opacity(0.2)
    static let sliderTrack = veil(light: 0.14, dark: 0.11)
    static let switchOff = hex(light: 0x7A8290, dark: 0x666E7C)
    static let iconShadow = shadow(light: 0.16, dark: 0.45)
    static let keyboardShadow = shadow(light: 0.14, dark: 0.32)

    static let cornerRadius: CGFloat = 8
    static let inspectorWidth: CGFloat = 300
    static let sidebarWidth: CGFloat = 240
}

// MARK: - Colour well (AppKit NSColorWell bridged into SwiftUI)

struct StudioColorWell: NSViewRepresentable {
    let color: LightingColor
    let onChange: (LightingColor) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> NSColorWell {
        let well = NSColorWell()
        well.color = color.nsColor
        well.isContinuous = true
        well.target = context.coordinator
        well.action = #selector(Coordinator.colorChanged(_:))
        return well
    }

    func updateNSView(_ nsView: NSColorWell, context: Context) {
        context.coordinator.onChange = onChange
        if !nsView.isActive, nsView.color != color.nsColor {
            nsView.color = color.nsColor
        }
    }

    final class Coordinator: NSObject {
        var onChange: (LightingColor) -> Void

        init(onChange: @escaping (LightingColor) -> Void) {
            self.onChange = onChange
        }

        @objc func colorChanged(_ sender: NSColorWell) {
            onChange(LightingColor(nsColor: sender.color))
        }
    }
}

// MARK: - Hex field

struct StudioHexField: View {
    let color: LightingColor
    let onCommit: (LightingColor) -> Void
    @State private var text: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("HEX", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .tracking(0.4)
            .foregroundStyle(StudioTheme.text)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: StudioTheme.cornerRadius, style: .continuous)
                    .fill(focused ? StudioTheme.surfaceStrong : StudioTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudioTheme.cornerRadius, style: .continuous)
                    .strokeBorder(focused ? StudioTheme.activeStroke : StudioTheme.stroke, lineWidth: 1)
            )
            .focused($focused)
            .onAppear { text = color.hex }
            .onChange(of: color) { _, newValue in
                // An external change (swatch, colour well, theme switch) always wins, even
                // while the field has focus, so blurring cannot restore stale text.
                if LightingColor(hex: text) != newValue {
                    text = newValue.hex
                }
            }
            .onChange(of: focused) { _, isFocused in
                if !isFocused { commit() }
            }
            .onSubmit { commit() }
    }

    private func commit() {
        if let parsed = LightingColor(hex: text) {
            text = parsed.hex
            if parsed != color {
                onCommit(parsed)
            }
        } else {
            text = color.hex
        }
    }
}

// MARK: - Palette swatches

struct StudioSwatches: View {
    let palette: [LightingColor]
    let selected: LightingColor
    let onPick: (LightingColor) -> Void

    private let columns = Array(repeating: GridItem(.fixed(24), spacing: 8), count: 8)

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(Array(palette.enumerated()), id: \.offset) { _, color in
                PaletteSwatch(color: color, isSelected: color == selected) {
                    onPick(color)
                }
            }
        }
    }
}

private struct PaletteSwatch: View {
    let color: LightingColor
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.swiftUIColor)
                .frame(width: 24, height: 24)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(StudioTheme.strokeStrong, lineWidth: 1)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(StudioTheme.selectedFill.opacity(0.95), lineWidth: isSelected ? 1.5 : 0)
                        .padding(-1.5)
                )
                .scaleEffect(hovering ? 1.04 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .help(color.hex)
        .accessibilityLabel("Colour \(color.hex)")
        .accessibilityValue(isSelected ? "Selected" : "")
    }
}

// MARK: - Slider

struct StudioSlider: View {
    let value: Int
    let range: ClosedRange<Int>
    var label: String = "Value"
    let onChange: (Int) -> Void
    @FocusState private var focused: Bool

    private var stepCount: Int {
        max(1, range.upperBound - range.lowerBound + 1)
    }

    private func adjust(by delta: Int) {
        let newValue = min(max(range.lowerBound, value + delta), range.upperBound)
        if newValue != value {
            onChange(newValue)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let steps = stepCount
            let gap: CGFloat = 3
            let barWidth = max(2, (width - gap * CGFloat(steps - 1)) / CGFloat(steps))
            let activeIndex = max(0, min(steps - 1, value - range.lowerBound))

            ZStack {
                HStack(spacing: gap) {
                    ForEach(0..<steps, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(index <= activeIndex ? StudioTheme.text.opacity(0.9) : StudioTheme.sliderTrack)
                            .frame(width: barWidth, height: 13)
                    }
                }
            }
            .frame(width: width, height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let fraction = min(max(0, gesture.location.x / width), 1)
                        let index = Int((fraction * CGFloat(steps - 1)).rounded())
                        let newValue = range.lowerBound + index
                        if newValue != value {
                            onChange(newValue)
                        }
                    }
            )
        }
        .frame(height: 24)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(focused ? StudioTheme.activeStroke : Color.clear, lineWidth: 1)
                .padding(-3)
        )
        .onKeyPress(.leftArrow) {
            adjust(by: -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            adjust(by: 1)
            return .handled
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(value)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjust(by: 1)
            case .decrement: adjust(by: -1)
            @unknown default: break
            }
        }
    }
}

// MARK: - Segmented control

struct StudioSegmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    let value: Value
    let onChange: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    onChange(option.value)
                } label: {
                    Text(option.title)
                        .font(.system(size: 11.5, weight: value == option.value ? .semibold : .regular))
                        .foregroundStyle(value == option.value ? StudioTheme.text : StudioTheme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(value == option.value ? StudioTheme.selectedSurface : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(value == option.value ? .isSelected : [])
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(StudioTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(StudioTheme.stroke, lineWidth: 1)
        )
    }
}

// MARK: - Inspector group & tool button

struct StudioInspectorGroup<Content: View>: View {
    let title: String
    var trailing: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioTheme.text)
                Spacer(minLength: 0)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(StudioTheme.secondary)
                }
            }
            content()
        }
    }
}

struct StudioToolButton: View {
    let title: String
    let systemImage: String
    var isActive: Bool = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                    .opacity(0.85)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(StudioTheme.text)
            .padding(.horizontal, 9)
            .frame(height: 31)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: StudioTheme.cornerRadius, style: .continuous)
                    .fill(isActive ? StudioTheme.selectedSurface : (hovering ? StudioTheme.surface : StudioTheme.insetSurface))
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudioTheme.cornerRadius, style: .continuous)
                    .strokeBorder(
                        isActive ? StudioTheme.activeStroke : (hovering ? StudioTheme.strokeStrong : StudioTheme.stroke),
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct StudioPressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Studio-styled switch used in Settings (green when on, quiet track when off).
struct StudioToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) {
                configuration.isOn.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                configuration.label
                    .font(.system(size: 13))
                    .foregroundStyle(StudioTheme.text)
                Spacer(minLength: 0)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? StudioTheme.switchOn : StudioTheme.switchOff)
                        .frame(width: 38, height: 22)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 18, height: 18)
                        .padding(2)
                        .shadow(color: .black.opacity(0.22), radius: 1.5, x: 0, y: 1)
                }
                .overlay(
                    Capsule()
                        .strokeBorder(StudioTheme.strokeStrong, lineWidth: configuration.isOn ? 0 : 1)
                )
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
            .toggleStyle(.switch)
        }
    }
}
