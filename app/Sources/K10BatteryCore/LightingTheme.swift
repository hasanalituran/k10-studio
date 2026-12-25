import Foundation

public enum ThemeModeKind: String, Codable, CaseIterable {
    case solid
    case perKey
    case effect

    public var title: String {
        switch self {
        case .solid: return "Solid"
        case .perKey: return "Per-key"
        case .effect: return "Effect"
        }
    }
}

public struct SolidConfig: Codable, Equatable {
    public var color: LightingColor
    public var brightness: UInt8

    public init(color: LightingColor = .black, brightness: UInt8 = 15) {
        self.color = color
        self.brightness = brightness
    }

    private enum CodingKeys: String, CodingKey {
        case color
        case brightness
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let color = try container.decode(LightingColor.self, forKey: .color)
        // Decode as Int so negative or >255 hand edits clamp instead of failing the
        // whole library (which would fall back to starters).
        let brightness = try container.decode(Int.self, forKey: .brightness)
        self.init(color: color, brightness: ThemeGenerators.clampedBrightness(brightness))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(color, forKey: .color)
        try container.encode(ThemeGenerators.clampedBrightness(Int(brightness)), forKey: .brightness)
    }
}

public struct PerKeyConfig: Codable, Equatable {
    public static let slotCount = 144
    /// Hard cap on the `runs` string length before splitting (the longest valid
    /// 144-token run list is ~900 characters).
    public static let maxRunsLength = 2_048

    public var colors: [LightingColor]
    public var brightness: UInt8

    public init(colors: [LightingColor] = [], brightness: UInt8 = 15) {
        self.colors = Self.normalized(colors)
        self.brightness = brightness
    }

    private static func normalized(_ colors: [LightingColor]) -> [LightingColor] {
        var result = Array(colors.prefix(slotCount))
        if result.count < slotCount {
            result.append(contentsOf: [LightingColor](repeating: .black, count: slotCount - result.count))
        }
        return result
    }

    /// On-disk colour payload: a first-seen palette plus run-length tokens
    /// (`"<paletteIndex>:<count>"`) covering exactly 144 slots.
    private struct PackedColors: Codable {
        var palette: [LightingColor]
        var runs: String
    }

    private enum CodingKeys: String, CodingKey {
        case colors
        case brightness
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let packed = try container.decode(PackedColors.self, forKey: .colors)
        let brightness = try container.decode(Int.self, forKey: .brightness)
        let colors = try Self.unpack(packed, container: container)
        self.init(colors: colors, brightness: ThemeGenerators.clampedBrightness(brightness))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // `colors` is a public var: normalise so the encoder never emits a payload its
        // own decoder would reject (must cover exactly 144 slots).
        try container.encode(Self.pack(Self.normalized(colors)), forKey: .colors)
        try container.encode(ThemeGenerators.clampedBrightness(Int(brightness)), forKey: .brightness)
    }

    private static func pack(_ colors: [LightingColor]) -> PackedColors {
        var palette: [LightingColor] = []
        var paletteIndex: [LightingColor: Int] = [:]
        var tokens: [String] = []
        var currentColor: LightingColor?
        var currentIndex = 0
        var currentCount = 0

        func flush() {
            guard currentCount > 0 else { return }
            tokens.append("\(currentIndex):\(currentCount)")
        }

        for color in colors {
            if color == currentColor {
                currentCount += 1
            } else {
                flush()
                let index: Int
                if let existing = paletteIndex[color] {
                    index = existing
                } else {
                    index = palette.count
                    palette.append(color)
                    paletteIndex[color] = index
                }
                currentColor = color
                currentIndex = index
                currentCount = 1
            }
        }
        flush()
        return PackedColors(palette: palette, runs: tokens.joined(separator: " "))
    }

    private static func unpack(
        _ packed: PackedColors,
        container: KeyedDecodingContainer<CodingKeys>
    ) throws -> [LightingColor] {
        func corrupt(_ reason: String) -> DecodingError {
            DecodingError.dataCorruptedError(forKey: .colors, in: container, debugDescription: reason)
        }

        guard packed.palette.count <= slotCount else {
            throw corrupt("Palette has \(packed.palette.count) entries, maximum is \(slotCount)")
        }
        guard packed.runs.count <= maxRunsLength else {
            throw corrupt("Colour runs string exceeds \(maxRunsLength) characters")
        }
        let tokens = packed.runs.split(whereSeparator: { $0.isWhitespace })
        guard !tokens.isEmpty else { throw corrupt("Empty colour runs") }

        var colors: [LightingColor] = []
        colors.reserveCapacity(slotCount)
        for token in tokens {
            let parts = token.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let index = decimal(parts[0]),
                  let count = decimal(parts[1]),
                  index < packed.palette.count,
                  count >= 1,
                  count <= slotCount - colors.count else {
                throw corrupt("Invalid colour run '\(token)'")
            }
            colors.append(contentsOf: [LightingColor](repeating: packed.palette[index], count: count))
        }
        guard colors.count == slotCount else {
            throw corrupt("Colour runs cover \(colors.count) slots, expected \(slotCount)")
        }
        return colors
    }

    /// Strict unsigned ASCII decimal (no sign, no whitespace).
    private static func decimal(_ part: Substring) -> Int? {
        guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(part)
    }
}

public struct BuiltInEffect: Codable, Equatable {
    public var value: UInt8
    public var color: LightingColor?
    public var brightness: UInt8
    public var speed: UInt8
    public var direction: UInt8

    public init(
        value: UInt8 = 0x01,
        color: LightingColor? = nil,
        brightness: UInt8 = 15,
        speed: UInt8 = 0,
        direction: UInt8 = 0
    ) {
        self.value = value
        self.color = color
        self.brightness = brightness
        self.speed = speed
        self.direction = direction
    }

    /// Concrete colour used on the wire and shown in the editor: a missing colour is black.
    public var resolvedColor: LightingColor {
        color ?? .black
    }

    private enum CodingKeys: String, CodingKey {
        case value
        case color
        case brightness
        case speed
        case direction
    }

    /// Unknown or out-of-UInt8 mode values are treated as Off everywhere (matches `HFDProtocol`).
    private static func canonicalValue(_ value: Int) -> UInt8 {
        guard let byte = UInt8(exactly: value), EffectCatalog.definition(for: byte) != nil else {
            return EffectCatalog.offValue
        }
        return byte
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let value = try container.decode(Int.self, forKey: .value)
        let color = try container.decodeIfPresent(LightingColor.self, forKey: .color)
        let brightness = try container.decode(Int.self, forKey: .brightness)
        let speed = try container.decode(Int.self, forKey: .speed)
        let direction = try container.decode(Int.self, forKey: .direction)
        self.init(
            value: Self.canonicalValue(value),
            color: color,
            brightness: ThemeGenerators.clampedBrightness(brightness),
            speed: ThemeGenerators.clampedSpeed(speed),
            direction: ThemeGenerators.clampedDirection(direction)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.canonicalValue(Int(value)), forKey: .value)
        try container.encodeIfPresent(color, forKey: .color)
        try container.encode(ThemeGenerators.clampedBrightness(Int(brightness)), forKey: .brightness)
        try container.encode(ThemeGenerators.clampedSpeed(Int(speed)), forKey: .speed)
        try container.encode(ThemeGenerators.clampedDirection(Int(direction)), forKey: .direction)
    }
}

public struct LightingTheme: Codable, Equatable, Identifiable {
    /// Longest theme name kept on disk/decoded (hand-edited files cannot make the
    /// sidebar/text fields render unbounded strings).
    public static let maxNameLength = 200

    public var id: UUID
    public var name: String
    public var activeMode: ThemeModeKind
    public var solid: SolidConfig
    public var perKey: PerKeyConfig
    public var effect: BuiltInEffect

    public init(
        id: UUID = UUID(),
        name: String,
        activeMode: ThemeModeKind = .solid,
        solid: SolidConfig = SolidConfig(),
        perKey: PerKeyConfig = PerKeyConfig(),
        effect: BuiltInEffect = BuiltInEffect()
    ) {
        self.id = id
        self.name = name
        self.activeMode = activeMode
        self.solid = solid
        self.perKey = perKey
        self.effect = effect
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case activeMode
        case solid
        case perKey
        case effect
    }

    /// Truncates a theme name to `maxNameLength` characters.
    public static func cappedName(_ name: String) -> String {
        String(name.prefix(maxNameLength))
    }

    /// Name for a duplicated theme: always keeps the " Copy" suffix, shortening the
    /// base name when needed to stay within `maxNameLength`.
    public static func duplicatedName(_ name: String) -> String {
        let suffix = " Copy"
        let base = name.prefix(max(0, maxNameLength - suffix.count))
        return String(base) + suffix
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let name = try container.decode(String.self, forKey: .name)
        let activeMode = try container.decode(ThemeModeKind.self, forKey: .activeMode)
        let solid = try container.decode(SolidConfig.self, forKey: .solid)
        let perKey = try container.decode(PerKeyConfig.self, forKey: .perKey)
        let effect = try container.decode(BuiltInEffect.self, forKey: .effect)
        self.init(
            id: id,
            name: Self.cappedName(name),
            activeMode: activeMode,
            solid: solid,
            perKey: perKey,
            effect: effect
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(Self.cappedName(name), forKey: .name)
        try container.encode(activeMode, forKey: .activeMode)
        try container.encode(solid, forKey: .solid)
        try container.encode(perKey, forKey: .perKey)
        try container.encode(effect, forKey: .effect)
    }
}

public struct ThemeLibrary: Codable, Equatable {
    /// On-disk format marker. Version 2 = hex colours + packed per-key palette/runs;
    /// older files are intentionally rejected (they fall back to starters).
    public static let formatVersion = 2
    /// Hard cap on themes per library so a huge file cannot build an unbounded list/UI,
    /// and chosen so a worst-case library (144-colour gradients, max-length names)
    /// still encodes within `ThemeStore.maxFileSize`.
    public static let maxThemes = 150

    public var themes: [LightingTheme]
    public var selectedID: UUID?

    public init(themes: [LightingTheme] = [], selectedID: UUID? = nil) {
        self.themes = themes
        self.selectedID = selectedID
    }

    private enum CodingKeys: String, CodingKey {
        case format
        case themes
        case selectedID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let format = try container.decode(Int.self, forKey: .format)
        guard format == Self.formatVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .format,
                in: container,
                debugDescription: "Unsupported theme format \(format)"
            )
        }
        let themes = try container.decode([LightingTheme].self, forKey: .themes)
        guard themes.count <= Self.maxThemes else {
            throw DecodingError.dataCorruptedError(
                forKey: .themes,
                in: container,
                debugDescription: "Too many themes (\(themes.count)), maximum is \(Self.maxThemes)"
            )
        }
        self.themes = themes
        self.selectedID = try container.decodeIfPresent(UUID.self, forKey: .selectedID)
    }

    public func encode(to encoder: Encoder) throws {
        guard themes.count <= Self.maxThemes else {
            throw EncodingError.invalidValue(
                themes,
                EncodingError.Context(
                    codingPath: [CodingKeys.themes],
                    debugDescription: "Too many themes (\(themes.count)), maximum is \(Self.maxThemes)"
                )
            )
        }
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.formatVersion, forKey: .format)
        try container.encode(themes, forKey: .themes)
        try container.encodeIfPresent(selectedID, forKey: .selectedID)
    }

    public var selected: LightingTheme? {
        guard let selectedID else { return nil }
        return themes.first { $0.id == selectedID }
    }

    /// Seeded on first run (and when the stored file is missing/corrupt).
    public static func starters() -> ThemeLibrary {
        let yellow = LightingTheme(
            name: "Yellow",
            activeMode: .solid,
            solid: SolidConfig(color: LightingColor(r: 0xFF, g: 0xC8, b: 0x00), brightness: 15)
        )
        let warmWhite = LightingTheme(
            name: "Warm White",
            activeMode: .solid,
            solid: SolidConfig(color: LightingColor(r: 0xFF, g: 0xE9, b: 0xC4), brightness: 12)
        )
        let ocean = LightingTheme(
            name: "Ocean",
            activeMode: .effect,
            effect: BuiltInEffect(
                value: 0x0B,
                color: LightingColor(r: 0x1E, g: 0x90, b: 0xFF),
                brightness: 15,
                speed: 8,
                direction: 0
            )
        )
        let sunset = LightingTheme(
            name: "Sunset",
            activeMode: .effect,
            effect: BuiltInEffect(
                value: 0x07,
                color: LightingColor(r: 0xFF, g: 0x6B, b: 0x35),
                brightness: 15,
                speed: 6,
                direction: 0
            )
        )
        let off = LightingTheme(
            name: "Off",
            activeMode: .effect,
            effect: BuiltInEffect(value: 0x80, color: nil, brightness: 15, speed: 0, direction: 0)
        )
        return ThemeLibrary(themes: [yellow, warmWhite, ocean, sunset, off], selectedID: yellow.id)
    }
}
