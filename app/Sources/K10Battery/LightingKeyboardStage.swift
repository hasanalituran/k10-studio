import K10BatteryCore
import SwiftUI

// MARK: - Key colour helpers

private func mixColor(_ a: LightingColor, with b: LightingColor, amount: Double) -> LightingColor {
    func channel(_ x: UInt8, _ y: UInt8) -> UInt8 {
        let value = Double(x) + (Double(y) - Double(x)) * amount
        return UInt8(max(0, min(255, value.rounded())))
    }
    return LightingColor(r: channel(a.r, b.r), g: channel(a.g, b.g), b: channel(a.b, b.b))
}

private func scaledColor(_ color: LightingColor, by factor: Double) -> LightingColor {
    let clamped = max(0, min(1, factor))
    return LightingColor(
        r: UInt8(max(0, min(255, (Double(color.r) * clamped).rounded()))),
        g: UInt8(max(0, min(255, (Double(color.g) * clamped).rounded()))),
        b: UInt8(max(0, min(255, (Double(color.b) * clamped).rounded())))
    )
}

// MARK: - Stage keyboard

struct KeyboardStageContent: View {
    @ObservedObject var model: LightingStudioModel
    let theme: LightingTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let keyboardWidth = min(max(geometry.size.width - 24, 340), 860)
            let innerWidth = max(200, keyboardWidth - 44)
            let canvasHeight = innerWidth * CGFloat(K10Layout.layoutHeight / K10Layout.layoutWidth)
            let shellHeight = canvasHeight + 44
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                VStack(spacing: 18) {
                    keyboardShell(width: keyboardWidth, height: shellHeight)
                    caption
                }
                Spacer(minLength: 0)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private var accent: Color {
        switch theme.activeMode {
        case .solid:
            return theme.solid.color.swiftUIColor
        case .perKey:
            var r = 0.0, g = 0.0, b = 0.0, count = 0.0
            for color in theme.perKey.colors where color != .black {
                r += Double(color.r); g += Double(color.g); b += Double(color.b); count += 1
            }
            guard count > 0 else { return StudioTheme.selectedFill.opacity(0.3) }
            return Color(.sRGB, red: r / count / 255, green: g / count / 255, blue: b / count / 255, opacity: 1)
        case .effect:
            let definition = EffectCatalog.definition(for: theme.effect.value)
            if let definition, definition.hasColor {
                return theme.effect.resolvedColor.swiftUIColor
            }
            return StudioTheme.defaultAccent
        }
    }

    @ViewBuilder
    private func keyboardShell(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(StudioTheme.keyboardShell)
            RadialGradient(
                colors: [accent.opacity(0.13), Color.clear],
                center: .center,
                startRadius: 10,
                endRadius: max(width, height) * 0.58
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            switch theme.activeMode {
            case .solid:
                if reduceMotion {
                    KeyboardCanvas(colors: LightingPreview.solidColors(
                        color: theme.solid.color,
                        brightness: theme.solid.brightness,
                        time: 0
                    ))
                    .padding(22)
                } else {
                    TimelineView(.periodic(from: .now, by: 1.0 / 12.0)) { timeline in
                        KeyboardCanvas(colors: LightingPreview.solidColors(
                            color: theme.solid.color,
                            brightness: theme.solid.brightness,
                            time: timeline.date.timeIntervalSinceReferenceDate
                        ))
                    }
                    .padding(22)
                }
            case .perKey:
                PerKeyKeyboardView(model: model, theme: theme)
                    .padding(22)
            case .effect:
                if reduceMotion {
                    KeyboardCanvas(colors: LightingPreview.effectColors(theme.effect, time: 0.37))
                        .padding(22)
                } else {
                    TimelineView(.periodic(from: .now, by: 1.0 / 24.0)) { timeline in
                        KeyboardCanvas(colors: LightingPreview.effectColors(
                            theme.effect,
                            time: timeline.date.timeIntervalSinceReferenceDate
                        ))
                    }
                    .padding(22)
                }
            }
        }
        .frame(width: width, height: height)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(StudioTheme.stroke, lineWidth: 1)
        )
        .shadow(color: StudioTheme.keyboardShadow, radius: 18, x: 0, y: 10)
    }

    @ViewBuilder
    private var caption: some View {
        switch theme.activeMode {
        case .solid:
            VStack(spacing: 3) {
                Text("\(theme.solid.color.hex) · brightness \(theme.solid.brightness)/15")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(StudioTheme.text)
                Text("Static colour on all 104 keys")
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioTheme.muted)
            }
        case .perKey:
            HStack(spacing: 8) {
                Text("Click or drag to paint")
                Text("·")
                Text(model.erasing ? "Eraser active" : "Brush \(model.brushColor.hex)")
                Text("·")
                Text("RWin has no LED")
            }
            .font(.system(size: 11))
            .foregroundStyle(StudioTheme.muted)
        case .effect:
            let definition = EffectCatalog.definition(for: theme.effect.value)
            VStack(spacing: 3) {
                Text(definition?.title ?? "Off")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StudioTheme.text)
                Text(effectMeta(definition))
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.muted)
            }
        }
    }

    private func effectMeta(_ definition: EffectDefinition?) -> String {
        guard let definition else { return "Illustrative preview" }
        var parts: [String] = []
        if definition.hasColor {
            parts.append(theme.effect.resolvedColor.hex)
        }
        if definition.hasBrightness { parts.append("brightness \(theme.effect.brightness)/15") }
        if definition.hasSpeed { parts.append("speed \(theme.effect.speed)/15") }
        if definition.hasDirection {
            let directions = ["L → R", "R → L", "D → U", "U → D"]
            parts.append("direction \(directions[min(Int(theme.effect.direction), 3)])")
        }
        if parts.isEmpty { parts.append("No options") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Canvas keyboard renderer (animated solid/effect previews)

struct KeyboardCanvas: View {
    let colors: [LightingColor]

    var body: some View {
        Canvas { context, size in
            let layoutW = CGFloat(K10Layout.layoutWidth)
            let layoutH = CGFloat(K10Layout.layoutHeight)
            let unit = min(size.width / layoutW, size.height / layoutH)
            guard unit > 0 else { return }
            let originX = (size.width - layoutW * unit) / 2
            let originY = (size.height - layoutH * unit) / 2
            let gap = max(2, unit * 0.13)

            for frame in K10Layout.keyFrames {
                let index = frame.keyIndex
                let rect = CGRect(
                    x: originX + CGFloat(frame.x) * unit + gap / 2,
                    y: originY + CGFloat(frame.y) * unit + gap / 2,
                    width: max(1, CGFloat(frame.width) * unit - gap),
                    height: max(1, CGFloat(frame.height) * unit - gap)
                )
                let radius = min(rect.height * 0.22, 7)
                let path = Path(roundedRect: rect, cornerRadius: radius)
                let dead = K10Layout.ledSlot(forKey: index) == nil
                let color = index < colors.count ? colors[index] : LightingColor.black
                let isLit = !dead && color != .black && color.luminance > 0.01

                if dead {
                    context.fill(path, with: .color(StudioTheme.keyCapDead))
                    context.stroke(
                        path,
                        with: .color(StudioTheme.strokeStrong),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                    )
                } else if isLit {
                    let top = mixColor(color, with: .white, amount: 0.14)
                    let bottom = scaledColor(color, by: 0.72)
                    let gradient = Gradient(colors: [top.swiftUIColor, color.swiftUIColor, bottom.swiftUIColor])
                    context.fill(
                        path,
                        with: .linearGradient(
                            gradient,
                            startPoint: CGPoint(x: rect.midX, y: rect.minY),
                            endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                        )
                    )
                    context.stroke(path, with: .color(StudioTheme.litStroke), lineWidth: 1)
                } else {
                    context.fill(path, with: .color(StudioTheme.keyCap))
                    context.stroke(path, with: .color(StudioTheme.stroke), lineWidth: 1)
                }

                let label = K10Layout.keys[index].label
                let fontSize = max(5.5, min(10, rect.height * 0.34))
                let textColor: Color = dead ? StudioTheme.muted : (isLit ? color.contrastTextColor : StudioTheme.secondary)
                context.draw(
                    Text(label)
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundStyle(textColor),
                    at: CGPoint(x: rect.midX, y: rect.midY),
                    anchor: .center
                )
            }
        }
    }
}

// MARK: - Interactive per-key keyboard

struct PerKeyKeyboardView: View {
    @ObservedObject var model: LightingStudioModel
    let theme: LightingTheme
    @State private var hoveredKey: Int?
    @State private var lastPaintedKey: Int?

    var body: some View {
        GeometryReader { geometry in
            let layoutW = CGFloat(K10Layout.layoutWidth)
            let layoutH = CGFloat(K10Layout.layoutHeight)
            let unit = min(geometry.size.width / layoutW, geometry.size.height / layoutH)
            let originX = (geometry.size.width - layoutW * unit) / 2
            let originY = (geometry.size.height - layoutH * unit) / 2
            let gap = max(2, unit * 0.13)

            ZStack(alignment: .topLeading) {
                ForEach(K10Layout.keyFrames, id: \.keyIndex) { frame in
                    keyCap(for: frame, unit: unit, gap: gap)
                        .frame(
                            width: max(1, CGFloat(frame.width) * unit - gap),
                            height: max(1, CGFloat(frame.height) * unit - gap)
                        )
                        .offset(
                            x: originX + CGFloat(frame.x) * unit + gap / 2,
                            y: originY + CGFloat(frame.y) * unit + gap / 2
                        )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard let key = keyIndex(at: value.location, unit: unit, originX: originX, originY: originY) else { return }
                        if key != lastPaintedKey {
                            lastPaintedKey = key
                            model.paint(keyIndex: key)
                        }
                    }
                    .onEnded { _ in lastPaintedKey = nil }
            )
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hoveredKey = keyIndex(at: location, unit: unit, originX: originX, originY: originY)
                case .ended:
                    hoveredKey = nil
                }
            }
        }
    }

    private func keyIndex(at point: CGPoint, unit: CGFloat, originX: CGFloat, originY: CGFloat) -> Int? {
        guard unit > 0 else { return nil }
        let x = Double((point.x - originX) / unit)
        let y = Double((point.y - originY) / unit)
        return K10Layout.keyIndex(atUnitX: x, unitY: y)
    }

    @ViewBuilder
    private func keyCap(for frame: KeyFrame, unit: CGFloat, gap: CGFloat) -> some View {
        let key = K10Layout.keys[frame.keyIndex]
        let dead = key.ledSlot == nil
        let color: LightingColor = {
            if let slot = key.ledSlot, slot >= 0, slot < theme.perKey.colors.count {
                return theme.perKey.colors[slot]
            }
            return .black
        }()
        let isLit = !dead && color != .black && color.luminance > 0.01
        let radius = min(max(4, unit * 0.2), 7)
        let fontSize = max(5.5, min(10, unit * 0.32))
        let hovered = hoveredKey == frame.keyIndex && !dead

        ZStack {
            if isLit {
                let top = mixColor(color, with: .white, amount: 0.14)
                let bottom = scaledColor(color, by: 0.72)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [top.swiftUIColor, color.swiftUIColor, bottom.swiftUIColor],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(dead ? StudioTheme.keyCapDead : (hovered ? StudioTheme.keyCapHover : StudioTheme.keyCap))
            }

            Text(key.label)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(dead ? StudioTheme.muted : (isLit ? color.contrastTextColor : StudioTheme.secondary))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 1)
        }
        .overlay {
            if dead {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(StudioTheme.strokeStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(isLit ? StudioTheme.litStroke : StudioTheme.stroke, lineWidth: 1)
            }
        }
        .scaleEffect(hovered ? 1.045 : 1)
        .offset(y: hovered ? -1 : 0)
        .shadow(color: isLit ? color.swiftUIColor.opacity(0.34) : .clear, radius: isLit ? 5 : 0)
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

// MARK: - Sidebar mini preview

struct MiniThemePreview: View {
    let theme: LightingTheme

    var body: some View {
        Canvas { context, size in
            let colors = previewColors()
            let layoutW = CGFloat(K10Layout.layoutWidth)
            let layoutH = CGFloat(K10Layout.layoutHeight)
            let pad: CGFloat = 3
            let unit = min((size.width - pad * 2) / layoutW, (size.height - pad * 2) / layoutH)
            guard unit > 0 else { return }
            let ox = (size.width - layoutW * unit) / 2
            let oy = (size.height - layoutH * unit) / 2
            let gap = max(0.6, unit * 0.12)
            for frame in K10Layout.keyFrames {
                let rect = CGRect(
                    x: ox + CGFloat(frame.x) * unit + gap / 2,
                    y: oy + CGFloat(frame.y) * unit + gap / 2,
                    width: max(0.8, CGFloat(frame.width) * unit - gap),
                    height: max(0.8, CGFloat(frame.height) * unit - gap)
                )
                let dead = K10Layout.ledSlot(forKey: frame.keyIndex) == nil
                let color = frame.keyIndex < colors.count ? colors[frame.keyIndex] : LightingColor.black
                let isLit = !dead && color != .black && color.luminance > 0.01
                let fill: Color
                if dead {
                    fill = StudioTheme.miniUnlitKey
                } else if isLit {
                    fill = color.swiftUIColor
                } else {
                    fill = StudioTheme.miniUnlitKey
                }
                context.fill(Path(roundedRect: rect, cornerRadius: max(0.5, unit * 0.18)), with: .color(fill))
            }
        }
    }

    private func previewColors() -> [LightingColor] {
        switch theme.activeMode {
        case .solid:
            return LightingPreview.solidColors(color: theme.solid.color, brightness: theme.solid.brightness, time: 0)
        case .perKey:
            return (0..<K10Layout.keys.count).map { keyIndex in
                if let slot = K10Layout.ledSlot(forKey: keyIndex), slot >= 0, slot < theme.perKey.colors.count {
                    return theme.perKey.colors[slot]
                }
                return .black
            }
        case .effect:
            return LightingPreview.effectColors(theme.effect, time: 0.37)
        }
    }
}
