import Foundation
import K10BatteryCore

/// Pure per-key colour sampling for the animated Lighting Studio stage previews.
/// Returns 104 colours in key-index order (0…103) for a given moment in time.
enum LightingPreview {
    private static let tau = Double.pi * 2

    static func solidColors(color: LightingColor, brightness: UInt8, time: TimeInterval) -> [LightingColor] {
        let clamped = ThemeGenerators.clampedBrightness(Int(brightness))
        let pulse = 0.985 + 0.015 * sin(time * 1.3)
        let sample = scaled(color, by: brightnessFactor(clamped) * pulse)
        return [LightingColor](repeating: sample, count: K10Layout.keys.count)
    }

    static func effectColors(_ effect: BuiltInEffect, time: TimeInterval) -> [LightingColor] {
        guard let definition = EffectCatalog.definition(for: effect.value),
              definition.value != EffectCatalog.offValue else {
            return [LightingColor](repeating: .black, count: K10Layout.keys.count)
        }
        let brightness = brightnessFactor(ThemeGenerators.clampedBrightness(Int(effect.brightness)))
        let speed = 0.45 + Double(ThemeGenerators.clampedSpeed(Int(effect.speed))) / 15.0 * 2.2
        let t = time * speed
        let directionValue = effect.direction
        let sign: Double = (directionValue == 1 || directionValue == 3) ? -1 : 1
        let base = definition.hasColor ? effect.resolvedColor : .white
        let centerX = K10Layout.layoutWidth / 2
        let centerY = K10Layout.layoutHeight / 2
        let radialScale = K10Layout.layoutWidth / 2

        var colors: [LightingColor] = []
        colors.reserveCapacity(K10Layout.keyFrames.count)
        for frame in K10Layout.keyFrames {
            let unitX = frame.x + frame.width / 2
            let unitY = frame.y + frame.height / 2
            let nx = unitX / K10Layout.layoutWidth
            let ny = unitY / K10Layout.layoutHeight
            let radial = hypot(unitX - centerX, unitY - centerY) / radialScale
            colors.append(sampleColor(
                value: definition.value,
                key: frame.keyIndex,
                nx: nx,
                ny: ny,
                radial: radial,
                t: t,
                sign: sign,
                directionValue: directionValue,
                brightness: brightness,
                base: base
            ))
        }
        return colors
    }

    // MARK: - Effect sampling

    private static func sampleColor(
        value: UInt8,
        key: Int,
        nx: Double,
        ny: Double,
        radial: Double,
        t: Double,
        sign: Double,
        directionValue: UInt8,
        brightness: Double,
        base: LightingColor
    ) -> LightingColor {
        func scaledBase(_ factor: Double) -> LightingColor {
            scaled(base, by: factor)
        }
        switch value {
        case 0x01: // Static
            return scaledBase(brightness)

        case 0x02, 0x03: // Keystroke light up / dim
            let wave = pulse(nx * 2.2 + ny * 1.25 - sign * t * 0.9, power: 10)
            let factor = value == 0x02 ? 0.16 + 0.84 * wave : 0.86 - 0.56 * wave
            return scaledBase(brightness * factor)

        case 0x04: // Sparkle
            let seed = hash(Double(key) * 1.37 + 0.4)
            let twinkle = pow(max(0, sin(t * (1.5 + seed * 2.6) + seed * 9.7)), 8)
            return scaledBase(brightness * (0.12 + 0.88 * twinkle))

        case 0x05: // Rain
            let columnSeed = hash(floor(nx * 22) + 1.3)
            let wave = pulse(ny * 1.4 - sign * t * 1.1 + columnSeed, power: 6)
            return scaledBase(brightness * (0.16 + 0.84 * wave))

        case 0x06: // Random colours
            let k = Double(key)
            let segment = floor(t * 0.9 + hash(k * 1.7) * 8)
            let hue = fract(hash(k * 2.7 + segment * 3.1))
            let level = brightness * (0.45 + 0.55 * hash(k * 5.1 + segment * 1.3))
            return hueColor(hue, saturation: 0.9, value: level)

        case 0x07: // Breathing
            let wave = 0.5 + 0.5 * sin(t * 1.8)
            return scaledBase(brightness * (0.28 + 0.72 * wave))

        case 0x08: // Spectrum cycle
            let hue = fract(nx * 0.32 + ny * 0.12 + t * 0.28)
            return hueColor(hue, saturation: 0.92, value: brightness)

        case 0x09: // Ring gradient
            let wave = 0.5 + 0.5 * sin(radial * 10 - sign * t * 2.0)
            return scaledBase(brightness * (0.35 + 0.65 * wave))

        case 0x0A: // Vertical gradient
            let wave = 0.5 + 0.5 * sin((ny * 1.5 - sign * t * 0.55) * tau)
            return scaledBase(brightness * (0.32 + 0.68 * wave))

        case 0x0B: // Horizontal gradient
            let wave = 0.5 + 0.5 * sin((nx * 1.5 - sign * t * 0.5) * tau)
            return scaledBase(brightness * (0.32 + 0.68 * wave))

        case 0x0C: // Around edges
            let edge = min(nx, 1 - nx, ny, 1 - ny) * 2
            let wave = 0.5 + 0.5 * sin((1 - edge) * 3.2 - sign * t * 1.4)
            return scaledBase(brightness * (0.3 + 0.7 * wave))

        case 0x0D: // Keystroke horizontal lines
            let wave = pulse(ny * 2.4 - sign * t * 1.2, power: 8)
            return scaledBase(brightness * (0.16 + 0.84 * wave))

        case 0x0E: // Keystroke tilted lines
            let wave = pulse((nx + ny) * 1.5 - sign * t * 1.1, power: 8)
            return scaledBase(brightness * (0.16 + 0.84 * wave))

        case 0x0F: // Keystroke ripples
            let wave = pulse(radial * 2.4 - t * 1.1, power: 8)
            return scaledBase(brightness * (0.16 + 0.84 * wave))

        case 0x10: // Sequence
            let axis = (directionValue == 2 || directionValue == 3) ? ny : nx
            let wave = pulse(axis * 1.8 - sign * t * 1.0, power: 5)
            return scaledBase(brightness * (0.16 + 0.84 * wave))

        case 0x11: // Wave line
            let wave = 0.5 + 0.5 * sin((nx * 2.2 - sign * t * 1.5) * tau)
            return scaledBase(brightness * (0.3 + 0.7 * wave))

        case 0x12: // Tilted lines
            let wave = 0.5 + 0.5 * sin(((nx + ny) * 1.5 - sign * t * 1.3) * tau)
            return scaledBase(brightness * (0.3 + 0.7 * wave))

        case 0x13: // Back and forth
            let axis = (directionValue == 2 || directionValue == 3) ? ny : nx
            let phase = 0.5 - 0.5 * cos(t * 1.5)
            let position = sign < 0 ? 1 - phase : phase
            let band = max(0, 1 - abs(axis - position) * 6)
            return scaledBase(brightness * (0.14 + 0.86 * band * band))

        default:
            return scaledBase(brightness)
        }
    }

    // MARK: - Helpers

    private static func brightnessFactor(_ brightness: UInt8) -> Double {
        0.15 + 0.85 * Double(brightness) / 15.0
    }

    private static func pulse(_ phase: Double, power: Double) -> Double {
        pow(max(0, sin(phase * tau)), power)
    }

    private static func scaled(_ color: LightingColor, by factor: Double) -> LightingColor {
        let clamped = max(0, min(1, factor))
        return LightingColor(
            r: byte(Double(color.r) * clamped),
            g: byte(Double(color.g) * clamped),
            b: byte(Double(color.b) * clamped)
        )
    }

    private static func hueColor(_ hue: Double, saturation: Double, value: Double) -> LightingColor {
        let h = fract(hue) * 6
        let sector = Int(h) % 6
        let f = h - floor(h)
        let p = value * (1 - saturation)
        let q = value * (1 - f * saturation)
        let t = value * (1 - (1 - f) * saturation)
        let rgb: (Double, Double, Double)
        switch sector {
        case 0: rgb = (value, t, p)
        case 1: rgb = (q, value, p)
        case 2: rgb = (p, value, t)
        case 3: rgb = (p, q, value)
        case 4: rgb = (t, p, value)
        default: rgb = (value, p, q)
        }
        return LightingColor(r: byte(rgb.0 * 255), g: byte(rgb.1 * 255), b: byte(rgb.2 * 255))
    }

    private static func byte(_ value: Double) -> UInt8 {
        UInt8(max(0, min(255, value.rounded())))
    }

    private static func fract(_ value: Double) -> Double {
        value - floor(value)
    }

    private static func hash(_ value: Double) -> Double {
        let x = sin(value * 12.9898 + 78.233) * 43758.5453
        return fract(x)
    }
}
