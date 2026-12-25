import Foundation

private struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Pure helpers for building per-key colour arrays (144 LED slots, device order).
public enum ThemeGenerators {
    public static func filled(_ color: LightingColor) -> [LightingColor] {
        [LightingColor](repeating: color, count: K10Layout.slotCount)
    }

    /// Linear two-colour gradient across the keyboard: by key column (horizontal) or row (vertical).
    public static func gradient(from: LightingColor, to: LightingColor, horizontal: Bool) -> [LightingColor] {
        var colors = filled(.black)
        for key in K10Layout.keys {
            guard let slot = key.ledSlot, let position = K10Layout.gridPosition(forKey: key.index) else { continue }
            let t: Double
            if horizontal {
                t = Double(position.column) / Double(K10Layout.columns - 1)
            } else {
                t = Double(position.row) / Double(K10Layout.rows - 1)
            }
            colors[slot] = LightingColor(
                r: interpolate(from.r, to.r, t),
                g: interpolate(from.g, to.g, t),
                b: interpolate(from.b, to.b, t)
            )
        }
        return colors
    }

    /// Deterministic pseudo-random fill from a palette (same seed → same result).
    public static func randomized(palette: [LightingColor], seed: UInt64) -> [LightingColor] {
        var colors = filled(.black)
        guard !palette.isEmpty else { return colors }
        var generator = SplitMix64(state: seed)
        for key in K10Layout.keys {
            guard let slot = key.ledSlot else { continue }
            let index = Int(generator.next() % UInt64(palette.count))
            colors[slot] = palette[index]
        }
        return colors
    }

    /// Returns a 144-slot copy with the key's LED slot set (uncontrollable/unknown keys ignored).
    public static func painted(_ colors: [LightingColor], keyIndex: Int, color: LightingColor) -> [LightingColor] {
        var result = PerKeyConfig(colors: colors).colors
        guard let slot = K10Layout.ledSlot(forKey: keyIndex), slot >= 0, slot < result.count else {
            return result
        }
        result[slot] = color
        return result
    }

    public static func clampedBrightness(_ value: Int) -> UInt8 {
        UInt8(min(15, max(0, value)))
    }

    public static func clampedSpeed(_ value: Int) -> UInt8 {
        UInt8(min(15, max(0, value)))
    }

    public static func clampedDirection(_ value: Int) -> UInt8 {
        UInt8(min(3, max(0, value)))
    }

    private static func interpolate(_ from: UInt8, _ to: UInt8, _ t: Double) -> UInt8 {
        let value = Double(from) + (Double(to) - Double(from)) * t
        return UInt8(min(255, max(0, Int(value.rounded()))))
    }
}
