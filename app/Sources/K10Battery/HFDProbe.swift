import Foundation
import IOKit.hid

/// Keychron HFD feature-report diagnostics over USB cable mode (feature report ID 0,
/// 64-byte bare packets starting with header 0x04). Logs to `/tmp/k10-hfd-probe.log`.
/// `run()` is read-only; `writeStaticColor()` mirrors OpenRGB's SetMode write sequence.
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

    private static func openKeyboard() -> (manager: IOHIDManager, device: IOHIDDevice)? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: 0x05AC,
            kIOHIDProductIDKey: 0x024F,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let kr = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        log("manager open: \(hex(kr))")
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            log("no matching devices")
            return nil
        }
        for device in devices {
            let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? "?"
            let usagePage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber)?.intValue ?? -1
            let usage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? NSNumber)?.intValue ?? -1
            let maxFeature = (IOHIDDeviceGetProperty(device, kIOHIDMaxFeatureReportSizeKey as CFString) as? NSNumber)?.intValue ?? -1
            log("device: transport=\(transport) usagePage=0x\(String(usagePage, radix: 16)) usage=0x\(String(usage, radix: 16)) maxFeature=\(maxFeature)")
            if transport.lowercased() == "usb", usagePage == 1, usage == 6, maxFeature >= 64 {
                return (manager, device)
            }
        }
        log("no USB keyboard HFD interface found")
        return nil
    }

    private static func sendPacket(_ device: IOHIDDevice, _ data: [UInt8]) -> IOReturn {
        var packet = [UInt8](repeating: 0, count: 64)
        for (index, byte) in data.prefix(64).enumerated() { packet[index] = byte }
        let result = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet, 64)
        usleep(12_000)
        return result
    }

    private static func read64(_ device: IOHIDDevice) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: 64)
        var length = 64
        let result = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &buffer, &length)
        guard result == kIOReturnSuccess else {
            log("  read failed \(hex(result))")
            return nil
        }
        return Array(buffer.prefix(max(0, min(length, 64))))
    }

    private static func readAck(_ device: IOHIDDevice, _ label: String) {
        if let reply = read64(device) {
            let nonZero = reply.enumerated().filter { $0.element != 0 }.map { "\($0.offset):\(String(format: "%02x", $0.element))" }
            log("  \(label) ack: \(nonZero.isEmpty ? "(zero)" : nonZero.joined(separator: " "))")
        }
        usleep(10_000)
    }

    // MARK: - Read-only probe

    static func run() {
        try? FileManager.default.removeItem(atPath: logPath)
        guard let (_, device) = openKeyboard() else { return }
        let initial = read64(device).map { $0.enumerated().filter { $0.element != 0 }.map { "\($0.offset):\(String(format: "%02x", $0.element))" } } ?? []
        log("initial feature report: \(initial.joined(separator: " "))")
        for (name, payload) in [("GET_BASIC_INFO", [0x04, 0x05]), ("READ_LED_EFFECT_DEFINITION", [0x04, 0x12])] {
            let sr = sendPacket(device, payload.map { UInt8($0) })
            log("\(name) send \(hex(sr))")
            readAck(device, name)
        }
    }

    // MARK: - Static colour write (OpenRGB KeychronKeyboardController::SetMode equivalent)

    /// Writes a Static lighting mode with the given colour and applies it. Mirrors
    /// OpenRGB's `SetMode` packet flow byte-for-byte; other effect slots get OpenRGB's
    /// defaults (brightness max, speed min, no mode-specific colour, check bytes AA 55).
    static func writeStaticColor(red: UInt8, green: UInt8, blue: UInt8) {
        try? FileManager.default.removeItem(atPath: logPath)
        guard let (_, device) = openKeyboard() else { return }
        log(String(format: "writing Static colour (colour mode 0, RGB %02x %02x %02x, brightness 0x0f)", red, green, blue))

        // 1. Turn customisation off (Static is not the Custom mode).
        log("customisation off send \(hex(sendPacket(device, [0x04, 0x19])))")
        readAck(device, "customisation off")

        // 2. Start the effect-area write: header 0x04, command 0x13, packet count 0x12 at byte 8.
        var start = [UInt8](repeating: 0, count: 64)
        start[0] = 0x04
        start[1] = 0x13
        start[8] = 0x12
        log("start effect page send \(hex(sendPacket(device, start)))")
        readAck(device, "start effect page")

        // 3. Five effect-page packets (20 effects x 16 bytes; slot 0 = Static 0x01).
        let modeValues: [UInt8] = (0x01...0x13).map { UInt8($0) } + [0x80]
        let colorModes: Set<UInt8> = [0x01, 0x02, 0x03, 0x04, 0x05, 0x07, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13]
        let brightnessModes: Set<UInt8> = Set((0x01...0x13).map { UInt8($0) })
        var selectedMode = [UInt8](repeating: 0, count: 16)
        for packetIndex in 0..<5 {
            var packet = [UInt8](repeating: 0, count: 64)
            for slot in 0..<4 {
                let value = modeValues[packetIndex * 4 + slot]
                let offset = slot * 16
                packet[offset] = value
                if colorModes.contains(value) {
                    packet[offset + 1] = value == 0x01 ? red : 0
                    packet[offset + 2] = value == 0x01 ? green : 0
                    packet[offset + 3] = value == 0x01 ? blue : 0
                }
                packet[offset + 8] = 0 // colour mode: mode-specific / none (not random)
                packet[offset + 9] = brightnessModes.contains(value) ? 0x0F : 0
                packet[offset + 10] = 0 // speed min
                packet[offset + 11] = 0 // direction
                packet[offset + 14] = 0xAA
                packet[offset + 15] = 0x55
                if value == 0x01 {
                    selectedMode = Array(packet[offset..<(offset + 16)])
                }
            }
            log("effect page \(packetIndex) send \(hex(sendPacket(device, packet)))")
        }

        // 4. Three empty packets (OpenRGB sends them between effect pages and colours).
        for index in 0..<3 {
            log("empty packet \(index) send \(hex(sendPacket(device, [])))")
        }

        // 5. Nine 64-byte per-key colour blocks: 144 x "0x80 RR GG BB".
        var colorBuffer = [UInt8](repeating: 0, count: 576)
        for index in stride(from: 0, to: 576, by: 4) {
            colorBuffer[index] = 0x80
            colorBuffer[index + 1] = red
            colorBuffer[index + 2] = green
            colorBuffer[index + 3] = blue
        }
        for block in 0..<9 {
            let chunk = Array(colorBuffer[(block * 64)..<(block * 64 + 64)])
            log("colour block \(block) send \(hex(sendPacket(device, chunk)))")
        }

        // 6. Selected (active) mode page: Static with the colour and brightness.
        log("selected mode send \(hex(sendPacket(device, selectedMode)))")

        // 7. End communication (0x02) with ack read, then apply (0xF0).
        log("end communication send \(hex(sendPacket(device, [0x04, 0x02])))")
        readAck(device, "end communication")
        log("start effect send \(hex(sendPacket(device, [0x04, 0xF0])))")
        log("done")
    }
}
