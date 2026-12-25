import Foundation

/// Keychron HFD lighting packet builder. Mirrors OpenRGB's `KeychronKeyboardController::SetMode`
/// write sequence (see `docs/lighting-studio.md`): 22 feature-report packets of 64 bytes each.
public enum HFDProtocol {
    public static let packetLength = 64
    public static let header: UInt8 = 0x04
    public static let commandCustomizationOn: UInt8 = 0x18
    public static let commandCustomizationOff: UInt8 = 0x19
    public static let commandStartEffectPage: UInt8 = 0x13
    public static let commandEndCommunication: UInt8 = 0x02
    public static let commandStartEffect: UInt8 = 0xF0
    public static let effectPacketCount: UInt8 = 0x12
    public static let effectPageLength = 16
    public static let effectSlotCount = 20
    public static let checkLow: UInt8 = 0xAA
    public static let checkHigh: UInt8 = 0x55
    /// Packets after which the device acknowledgement is read (OpenRGB `Read()` calls).
    public static let ackPacketIndices: Set<Int> = [0, 1, 20]

    public static func packets(for theme: LightingTheme) -> [[UInt8]] {
        let definitions = EffectCatalog.all
        var pages = definitions.map { defaultPage(for: $0) }
        let selectedPage: [UInt8]
        let blockColor: LightingColor

        switch theme.activeMode {
        case .solid:
            let definition = EffectCatalog.definition(for: 0x01)!
            let slot = definitions.firstIndex { $0.value == definition.value }!
            pages[slot] = configuredPage(
                definition: definition,
                color: theme.solid.color,
                brightness: theme.solid.brightness,
                speed: 0,
                direction: 0
            )
            selectedPage = pages[slot]
            blockColor = theme.solid.color

        case .perKey:
            let offSlot = definitions.firstIndex { $0.value == EffectCatalog.offValue }!
            var page = pages[offSlot]
            page[9] = ThemeGenerators.clampedBrightness(Int(theme.perKey.brightness))
            pages[offSlot] = page
            selectedPage = page
            blockColor = .black

        case .effect:
            let definition = EffectCatalog.definition(for: theme.effect.value)
                ?? EffectCatalog.definition(for: EffectCatalog.offValue)!
            let slot = definitions.firstIndex { $0.value == definition.value }!
            pages[slot] = configuredPage(
                definition: definition,
                color: theme.effect.color ?? .black,
                brightness: theme.effect.brightness,
                speed: theme.effect.speed,
                direction: theme.effect.direction
            )
            selectedPage = pages[slot]
            blockColor = definition.hasColor ? (theme.effect.color ?? .black) : .black
        }

        var packets: [[UInt8]] = []

        // 0: customisation on (Custom per-key mode) / off (Solid and Effect modes).
        var customization = [UInt8](repeating: 0, count: packetLength)
        customization[0] = header
        customization[1] = theme.activeMode == .perKey ? commandCustomizationOn : commandCustomizationOff
        packets.append(customization)

        // 1: start effect-page write (packet count 0x12 at byte 8).
        var startPage = [UInt8](repeating: 0, count: packetLength)
        startPage[0] = header
        startPage[1] = commandStartEffectPage
        startPage[8] = effectPacketCount
        packets.append(startPage)

        // 2...6: five effect-page packets (4 slots of 16 bytes each).
        for packetIndex in 0..<5 {
            var packet = [UInt8](repeating: 0, count: packetLength)
            for slotInPacket in 0..<4 {
                let page = pages[packetIndex * 4 + slotInPacket]
                let base = slotInPacket * effectPageLength
                for (offset, byte) in page.enumerated() {
                    packet[base + offset] = byte
                }
            }
            packets.append(packet)
        }

        // 7...9: three empty packets.
        for _ in 0..<3 {
            packets.append([UInt8](repeating: 0, count: packetLength))
        }

        // 10...18: nine colour blocks (144 slots x 4 bytes: 0x80 RR GG BB).
        let colors: [LightingColor]
        if theme.activeMode == .perKey {
            colors = PerKeyConfig(colors: theme.perKey.colors).colors
        } else {
            colors = [LightingColor](repeating: blockColor, count: K10Layout.slotCount)
        }
        for block in 0..<9 {
            var packet = [UInt8](repeating: 0, count: packetLength)
            for slotInBlock in 0..<16 {
                let color = colors[block * 16 + slotInBlock]
                let offset = slotInBlock * 4
                packet[offset] = 0x80
                packet[offset + 1] = color.r
                packet[offset + 2] = color.g
                packet[offset + 3] = color.b
            }
            packets.append(packet)
        }

        // 19: selected-mode page in the first 16 bytes.
        var selected = [UInt8](repeating: 0, count: packetLength)
        for (offset, byte) in selectedPage.enumerated() {
            selected[offset] = byte
        }
        packets.append(selected)

        // 20: end communication. 21: start effect.
        var end = [UInt8](repeating: 0, count: packetLength)
        end[0] = header
        end[1] = commandEndCommunication
        packets.append(end)

        var startEffect = [UInt8](repeating: 0, count: packetLength)
        startEffect[0] = header
        startEffect[1] = commandStartEffect
        packets.append(startEffect)

        return packets
    }

    private static func configuredPage(
        definition: EffectDefinition,
        color: LightingColor,
        brightness: UInt8,
        speed: UInt8,
        direction: UInt8
    ) -> [UInt8] {
        var page = [UInt8](repeating: 0, count: effectPageLength)
        page[0] = definition.value
        if definition.hasColor {
            page[1] = color.r
            page[2] = color.g
            page[3] = color.b
        }
        page[8] = 0
        page[9] = definition.hasBrightness ? ThemeGenerators.clampedBrightness(Int(brightness)) : 0
        page[10] = definition.hasSpeed ? ThemeGenerators.clampedSpeed(Int(speed)) : 0
        page[11] = definition.hasDirection ? ThemeGenerators.clampedDirection(Int(direction)) : 0
        page[14] = checkLow
        page[15] = checkHigh
        return page
    }

    private static func defaultPage(for definition: EffectDefinition) -> [UInt8] {
        configuredPage(
            definition: definition,
            color: .black,
            brightness: 0x0F,
            speed: 0,
            direction: 0
        )
    }
}
