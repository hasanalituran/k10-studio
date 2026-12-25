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
}

public struct PerKeyConfig: Codable, Equatable {
    public static let slotCount = 144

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

    private enum CodingKeys: String, CodingKey {
        case colors
        case brightness
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([LightingColor].self, forKey: .colors)
        let brightness = try container.decode(UInt8.self, forKey: .brightness)
        self.init(colors: raw, brightness: brightness)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(colors, forKey: .colors)
        try container.encode(brightness, forKey: .brightness)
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
}

public struct LightingTheme: Codable, Equatable, Identifiable {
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
}

public struct ThemeLibrary: Codable, Equatable {
    public var themes: [LightingTheme]
    public var selectedID: UUID?

    public init(themes: [LightingTheme] = [], selectedID: UUID? = nil) {
        self.themes = themes
        self.selectedID = selectedID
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
