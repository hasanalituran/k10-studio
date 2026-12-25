import Foundation

public struct EffectDefinition: Equatable {
    public let value: UInt8
    public let title: String
    public let hasColor: Bool
    public let hasBrightness: Bool
    public let hasSpeed: Bool
    public let hasDirection: Bool

    public init(
        value: UInt8,
        title: String,
        hasColor: Bool,
        hasBrightness: Bool,
        hasSpeed: Bool,
        hasDirection: Bool
    ) {
        self.value = value
        self.title = title
        self.hasColor = hasColor
        self.hasBrightness = hasBrightness
        self.hasSpeed = hasSpeed
        self.hasDirection = hasDirection
    }
}

/// Keychron HFD lighting modes (OpenRGB's Keychron mode table order and capabilities).
public enum EffectCatalog {
    public static let offValue: UInt8 = 0x80

    public static let all: [EffectDefinition] = [
        EffectDefinition(value: 0x01, title: "Static", hasColor: true, hasBrightness: true, hasSpeed: false, hasDirection: false),
        EffectDefinition(value: 0x02, title: "Keystroke light up", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x03, title: "Keystroke dim", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x04, title: "Sparkle", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x05, title: "Rain", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x06, title: "Random colours", hasColor: false, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x07, title: "Breathing", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x08, title: "Spectrum cycle", hasColor: false, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x09, title: "Ring gradient", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x0A, title: "Vertical gradient", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: true),
        EffectDefinition(value: 0x0B, title: "Horizontal gradient", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: true),
        EffectDefinition(value: 0x0C, title: "Around edges", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x0D, title: "Keystroke horizontal lines", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x0E, title: "Keystroke tilted lines", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x0F, title: "Keystroke ripples", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x10, title: "Sequence", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: true),
        EffectDefinition(value: 0x11, title: "Wave line", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x12, title: "Tilted lines", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: false),
        EffectDefinition(value: 0x13, title: "Back and forth", hasColor: true, hasBrightness: true, hasSpeed: true, hasDirection: true),
        EffectDefinition(value: 0x80, title: "Off", hasColor: false, hasBrightness: false, hasSpeed: false, hasDirection: false),
    ]

    public static func definition(for value: UInt8) -> EffectDefinition? {
        all.first { $0.value == value }
    }
}
