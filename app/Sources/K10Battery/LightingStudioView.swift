import AppKit
import K10BatteryCore
import SwiftUI

// MARK: - Colour bridging

extension LightingColor {
    var swiftUIColor: Color {
        Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
    }

    init(_ color: Color) {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.black
        // Clamp before converting to UInt8: extended-sRGB picker values can leave 0…1,
        // and non-finite components would trap in Int conversion.
        func channel(_ value: CGFloat) -> UInt8 {
            guard value.isFinite else { return 0 }
            let scaled = (Double(value) * 255).rounded()
            guard scaled.isFinite else { return 0 }
            return UInt8(min(255, max(0, scaled)))
        }
        self.init(
            r: channel(nsColor.redComponent),
            g: channel(nsColor.greenComponent),
            b: channel(nsColor.blueComponent)
        )
    }
}

// MARK: - Studio view

struct LightingStudioView: View {
    @ObservedObject var model: LightingStudioModel
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar
                Divider()
                detail
            }
            Divider()
            bottomBar
        }
        .frame(minWidth: 900, minHeight: 600)
        .alert("Delete “\(model.selectedTheme?.name ?? "theme")”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { model.deleteSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This theme will be removed from your library.")
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Themes")
                .font(.headline)
                .padding(.horizontal, 12)
                .padding(.top, 12)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(model.library.themes) { theme in
                        Button {
                            model.selectTheme(theme.id)
                        } label: {
                            HStack(spacing: 8) {
                                ThemeSwatch(theme: theme)
                                Text(theme.name.isEmpty ? "Untitled" : theme.name)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(theme.id == model.library.selectedID ? Color.accentColor.opacity(0.25) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
            Divider()
            HStack(spacing: 6) {
                Button("New") { model.addTheme() }
                    .disabled(model.library.themes.count >= ThemeLibrary.maxThemes)
                Button("Duplicate") { model.duplicateSelected() }
                    .disabled(model.library.themes.count >= ThemeLibrary.maxThemes)
                Button("Delete") { confirmDelete = true }
                    .disabled(model.library.themes.count <= 1)
            }
            .padding(8)
        }
        .frame(width: 220)
    }

    // MARK: Detail

    private var detail: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let theme = model.selectedTheme {
                HStack(spacing: 14) {
                    TextField("Theme name", text: Binding(
                        get: { theme.name },
                        set: { newValue in model.updateSelected { $0.name = newValue } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)

                    Picker("Mode", selection: Binding(
                        get: { theme.activeMode },
                        set: { newValue in model.updateSelected { $0.activeMode = newValue } }
                    )) {
                        ForEach(ThemeModeKind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 260)

                    Spacer()
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch theme.activeMode {
                        case .solid: solidEditor(theme)
                        case .perKey: perKeyEditor(theme)
                        case .effect: effectEditor(theme)
                        }
                    }
                    .padding(.bottom, 8)
                }
            } else {
                Spacer()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func solidEditor(_ theme: LightingTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ColorPicker("Colour", selection: Binding(
                    get: { theme.solid.color.swiftUIColor },
                    set: { newValue in model.updateSelected { $0.solid.color = LightingColor(newValue) } }
                ))
                .frame(width: 160)
                HexColorField(color: Binding(
                    get: { theme.solid.color },
                    set: { newValue in model.updateSelected { $0.solid.color = newValue } }
                ))
                RoundedRectangle(cornerRadius: 6)
                    .fill(theme.solid.color.swiftUIColor)
                    .frame(width: 44, height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            }
            sliderRow("Brightness", value: Int(theme.solid.brightness), range: 0...15) { value in
                model.updateSelected { $0.solid.brightness = ThemeGenerators.clampedBrightness(value) }
            }
        }
    }

    private func perKeyEditor(_ theme: LightingTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ColorPicker("Brush", selection: Binding(
                    get: { model.brushColor.swiftUIColor },
                    set: { newValue in
                        model.brushColor = LightingColor(newValue)
                        model.erasing = false
                    }
                ))
                .frame(width: 130)
                HexColorField(color: Binding(
                    get: { model.brushColor },
                    set: { newValue in
                        model.brushColor = newValue
                        model.erasing = false
                    }
                ))
                ForEach(Array(model.palette.enumerated()), id: \.offset) { _, swatch in
                    Button {
                        model.brushColor = swatch
                        model.erasing = false
                    } label: {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(swatch.swiftUIColor)
                            .frame(width: 22, height: 22)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(
                                        model.brushColor == swatch && !model.erasing ? Color.accentColor : Color.secondary.opacity(0.4),
                                        lineWidth: model.brushColor == swatch && !model.erasing ? 2 : 0.5
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
                Toggle("Erase", isOn: $model.erasing)
            }
            KeyboardMapView(model: model)
                .frame(height: 250)
            HStack(spacing: 8) {
                Button("Fill") { model.fillAll() }
                HStack(spacing: 6) {
                    ColorPicker("", selection: Binding(
                        get: { model.gradientStart.swiftUIColor },
                        set: { model.gradientStart = LightingColor($0) }
                    ))
                    .labelsHidden()
                    Text("→")
                    ColorPicker("", selection: Binding(
                        get: { model.gradientEnd.swiftUIColor },
                        set: { model.gradientEnd = LightingColor($0) }
                    ))
                    .labelsHidden()
                    Button("Gradient") { model.applyGradient() }
                    Toggle("Horizontal", isOn: $model.horizontalGradient)
                        .toggleStyle(.checkbox)
                }
                Button("Randomise") { model.randomise() }
                Button("Reset") { model.resetPerKey() }
                Spacer()
            }
            sliderRow("Brightness", value: Int(theme.perKey.brightness), range: 0...15) { value in
                model.updateSelected { $0.perKey.brightness = ThemeGenerators.clampedBrightness(value) }
            }
        }
    }

    private func effectEditor(_ theme: LightingTheme) -> some View {
        let definition = EffectCatalog.definition(for: theme.effect.value)
        return VStack(alignment: .leading, spacing: 12) {
            Picker("Effect", selection: Binding(
                get: { theme.effect.value },
                set: { newValue in
                    model.updateSelected { current in
                        current.effect.value = newValue
                        if EffectCatalog.definition(for: newValue)?.hasColor == true, current.effect.color == nil {
                            current.effect.color = .white
                        }
                    }
                }
            )) {
                ForEach(EffectCatalog.all, id: \.value) { effect in
                    Text(effect.title).tag(effect.value)
                }
            }
            .frame(width: 300)

            if let definition {
                if definition.hasColor {
                    HStack(spacing: 10) {
                        ColorPicker("Colour", selection: Binding(
                            get: { theme.effect.resolvedColor.swiftUIColor },
                            set: { newValue in model.updateSelected { $0.effect.color = LightingColor(newValue) } }
                        ))
                        .frame(width: 140)
                        HexColorField(color: Binding(
                            get: { theme.effect.resolvedColor },
                            set: { newValue in model.updateSelected { $0.effect.color = newValue } }
                        ))
                    }
                }
                if definition.hasBrightness {
                    sliderRow("Brightness", value: Int(theme.effect.brightness), range: 0...15) { value in
                        model.updateSelected { $0.effect.brightness = ThemeGenerators.clampedBrightness(value) }
                    }
                }
                if definition.hasSpeed {
                    sliderRow("Speed", value: Int(theme.effect.speed), range: 0...15) { value in
                        model.updateSelected { $0.effect.speed = ThemeGenerators.clampedSpeed(value) }
                    }
                }
                if definition.hasDirection {
                    Picker("Direction", selection: Binding(
                        get: { theme.effect.direction },
                        set: { newValue in model.updateSelected { $0.effect.direction = ThemeGenerators.clampedDirection(Int(newValue)) } }
                    )) {
                        Text("Left → Right").tag(UInt8(0))
                        Text("Right → Left").tag(UInt8(1))
                        Text("Down → Up").tag(UInt8(2))
                        Text("Up → Down").tag(UInt8(3))
                    }
                    .frame(width: 240)
                }
                if !definition.hasColor && !definition.hasBrightness && !definition.hasSpeed && !definition.hasDirection {
                    Text("This mode has no options.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(model.usbReady ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 8, height: 8)
            Text(model.usbReady ? "USB cable ready" : "Bluetooth — plug in USB-C in Cable mode to apply")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            if let result = model.lastResult {
                switch result {
                case .applied:
                    Text("Applied ✓")
                        .foregroundStyle(.green)
                        .font(.callout)
                case .failed(let message):
                    Text(message)
                        .foregroundStyle(.red)
                        .font(.callout)
                        .lineLimit(1)
                }
            }
            if model.isApplying {
                ProgressView()
                    .controlSize(.small)
            }
            Button {
                model.applySelected()
            } label: {
                Text("Apply to Keyboard")
                    .frame(width: 140)
            }
            .keyboardShortcut(.return, modifiers: [.command])
            .disabled(!model.usbReady || model.isApplying)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func sliderRow(_ title: String, value: Int, range: ClosedRange<Int>, onChange: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .frame(width: 80, alignment: .leading)
            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { onChange(Int($0.rounded())) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: 1
            )
            .frame(width: 220)
            Text("\(value)")
                .font(.system(.body, design: .monospaced))
                .frame(width: 26, alignment: .trailing)
        }
    }
}

// MARK: - Swatch

private struct ThemeSwatch: View {
    let theme: LightingTheme

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(LinearGradient(colors: swatchColors, startPoint: .leading, endPoint: .trailing))
            .frame(width: 28, height: 16)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.4), lineWidth: 0.5))
    }

    private var swatchColors: [Color] {
        switch theme.activeMode {
        case .solid:
            return [theme.solid.color.swiftUIColor, theme.solid.color.swiftUIColor]
        case .perKey:
            let picks = [0, 35, 101].map { keyIndex -> LightingColor in
                guard let slot = K10Layout.ledSlot(forKey: keyIndex), slot < theme.perKey.colors.count else { return .black }
                return theme.perKey.colors[slot]
            }
            return picks.map { $0.swiftUIColor }
        case .effect:
            let definition = EffectCatalog.definition(for: theme.effect.value)
            let base: LightingColor = definition?.hasColor == true ? theme.effect.resolvedColor : .black
            return [base.swiftUIColor, base.swiftUIColor]
        }
    }
}

// MARK: - Hex field

private struct HexColorField: View {
    @Binding var color: LightingColor
    @State private var text = ""

    var body: some View {
        TextField("Hex", text: $text)
            .textFieldStyle(.roundedBorder)
            .font(.system(.body, design: .monospaced))
            .frame(width: 84)
            .onAppear { text = color.hex }
            .onChange(of: color) { _, newValue in text = newValue.hex }
            .onSubmit {
                if let parsed = LightingColor(hex: text) {
                    color = parsed
                } else {
                    text = color.hex
                }
            }
    }
}

// MARK: - Keyboard map

private struct KeyboardMapView: View {
    @ObservedObject var model: LightingStudioModel

    var body: some View {
        GeometryReader { geometry in
            let columns = K10Layout.columns
            let rows = K10Layout.rows
            let spacing: CGFloat = 3
            let cellWidth = max(4, (geometry.size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
            let cellHeight = max(4, (geometry.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows))

            ZStack(alignment: .topLeading) {
                ForEach(0..<rows, id: \.self) { row in
                    ForEach(0..<columns, id: \.self) { column in
                        if let keyIndex = K10Layout.grid[row][column] {
                            keyView(keyIndex: keyIndex, width: cellWidth, height: cellHeight)
                                .offset(
                                    x: CGFloat(column) * (cellWidth + spacing),
                                    y: CGFloat(row) * (cellHeight + spacing)
                                )
                        }
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = value.location.x
                        let y = value.location.y
                        let stepX = cellWidth + spacing
                        let stepY = cellHeight + spacing
                        guard stepX.isFinite, stepY.isFinite, stepX > 0, stepY > 0,
                              x.isFinite, y.isFinite, x >= 0, y >= 0,
                              x < CGFloat(columns) * stepX, y < CGFloat(rows) * stepY else { return }
                        let column = Int(x / stepX)
                        let row = Int(y / stepY)
                        guard column < columns, row < rows,
                              let keyIndex = K10Layout.grid[row][column] else { return }
                        model.paint(keyIndex: keyIndex)
                    }
            )
        }
    }

    private func keyView(keyIndex: Int, width: CGFloat, height: CGFloat) -> some View {
        let key = K10Layout.keys[keyIndex]
        let controllable = key.ledSlot != nil
        let color: LightingColor = {
            if let slot = key.ledSlot, let theme = model.selectedTheme, slot < theme.perKey.colors.count {
                return theme.perKey.colors[slot]
            }
            return .black
        }()
        let luminance = Double(color.r) * 0.299 + Double(color.g) * 0.587 + Double(color.b) * 0.114
        let foreground: Color = luminance > 140 ? .black : .white

        return RoundedRectangle(cornerRadius: 4)
            .fill(controllable ? color.swiftUIColor : Color.secondary.opacity(0.25))
            .frame(width: width, height: height)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.primary.opacity(0.18), lineWidth: 0.5))
            .overlay(
                Text(key.label)
                    .font(.system(size: max(7, min(10, height * 0.36)), weight: .medium))
                    .foregroundStyle(controllable ? foreground : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 1)
            )
    }
}
