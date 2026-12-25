import Foundation
import IOKit.hid
import K10BatteryCore

/// CLI diagnostics for the Keychron HFD feature-report interface (USB cable mode).
/// Logs to `/tmp/k10-hfd-probe.log`. `run()` is read-only; the `write*` helpers send
/// lighting packets built by `HFDProtocol` through `HFDSession`.
enum HFDProbe {
    private static let logPath = "/tmp/k10-hfd-probe.log"

    private static func log(_ line: String) {
        let text = line + "\n"
        if let handle = FileHandle(forWritingAtPath: logPath) {
            handle.seekToEndOfFile()
            handle.write(text.data(using: .utf8)!)
            try? handle.close()
        } else {
            try? text.write(toFile: logPath, atomically: true, encoding: .utf8)
        }
    }

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func hex(_ code: IOReturn) -> String {
        String(format: "0x%08x", UInt32(bitPattern: code))
    }

    // MARK: - Read-only probe

    static func run() {
        try? FileManager.default.removeItem(atPath: logPath)
        guard let opened = HFDSession.openKeyboard() else {
            log("no USB keyboard HFD interface found")
            return
        }
        let device = opened.device
        _ = opened.manager
        var buffer = [UInt8](repeating: 0, count: 64)
        var length = 64
        let initial = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &buffer, &length)
        log("initial read \(hex(initial)): \(hex(Array(buffer.prefix(max(0, min(length, 64))))))")
        for (name, payload) in [("GET_BASIC_INFO", [UInt8(0x04), 0x05]), ("READ_LED_EFFECT_DEFINITION", [UInt8(0x04), 0x12])] {
            var packet = [UInt8](repeating: 0, count: 64)
            packet[0] = payload[0]
            packet[1] = payload[1]
            let sr = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet, 64)
            log("\(name) send \(hex(sr))")
            usleep(60_000)
            var reply = [UInt8](repeating: 0, count: 64)
            var size = 64
            let gr = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &reply, &size)
            log("\(name) reply \(hex(gr)): \(hex(Array(reply.prefix(max(0, min(size, 64))))))")
        }
    }

    // MARK: - Lighting writes (hardware gate + diagnostics)

    private static func apply(_ theme: LightingTheme) {
        try? FileManager.default.removeItem(atPath: logPath)
        log("theme: \(theme.name) mode=\(theme.activeMode.rawValue)")
        guard let opened = HFDSession.openKeyboard() else {
            log("no USB keyboard HFD interface found")
            return
        }
        let packets = HFDProtocol.packets(for: theme)
        let result = HFDSession.send(packets: packets, to: opened.device) { line in log(line) }
        _ = opened.manager
        switch result {
        case .success:
            log("done (\(packets.count) packets)")
        case .failure(let error):
            log("FAILED: \(error.message)")
        }
    }

    static func writeStaticColor() {
        apply(LightingTheme(
            name: "Yellow",
            activeMode: .solid,
            solid: SolidConfig(color: LightingColor(r: 0xFF, g: 0xC8, b: 0x00), brightness: 15)
        ))
    }

    static func writeEffect() {
        apply(LightingTheme(
            name: "Breathing",
            activeMode: .effect,
            effect: BuiltInEffect(
                value: 0x07,
                color: LightingColor(r: 0xFF, g: 0x6B, b: 0x35),
                brightness: 15,
                speed: 6,
                direction: 0
            )
        ))
    }

    static func writeTestKey() {
        let colors = ThemeGenerators.painted(
            ThemeGenerators.filled(.yellow),
            keyIndex: 0,
            color: LightingColor(r: 0xFF, g: 0, b: 0)
        )
        apply(LightingTheme(
            name: "Test key",
            activeMode: .perKey,
            perKey: PerKeyConfig(colors: colors, brightness: 15)
        ))
    }
}
