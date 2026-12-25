import Foundation

/// RGB colour for lighting themes (named `LightingColor` to avoid colliding with the
/// system SDK's `RGBColor`).
public struct LightingColor: Codable, Equatable, Hashable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// Parses `RRGGBB` with an optional leading `#`, trimming whitespace. Case-insensitive.
    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6,
              text.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            r: UInt8((value >> 16) & 0xFF),
            g: UInt8((value >> 8) & 0xFF),
            b: UInt8(value & 0xFF)
        )
    }

    public var hex: String {
        String(format: "%02X%02X%02X", r, g, b)
    }

    public static let black = LightingColor(r: 0, g: 0, b: 0)
    public static let white = LightingColor(r: 255, g: 255, b: 255)
    public static let yellow = LightingColor(r: 255, g: 200, b: 0)
}

extension LightingColor {
    /// JSON form is a single `RRGGBB` hex string.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let color = LightingColor(hex: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid RGB hex colour: \(raw)"
            )
        }
        self = color
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}
