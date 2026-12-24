import Foundation
import IOKit.hid

/// Read-only probe of the Keychron HFD feature-report interface (USB cable mode).
/// Logs to `/tmp/k10-hfd-probe.log`. Sends only query/read commands; never writes LED,
/// keymap or macro state.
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

    private static func send(_ device: IOHIDDevice, data: [UInt8]) -> IOReturn {
        var packet = [UInt8](repeating: 0, count: 64)
        for (index, byte) in data.prefix(64).enumerated() { packet[index] = byte }
        return IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet, packet.count)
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

    /// Compact representation: command echo bytes + any non-zero bytes with index.
    private static func summary(_ bytes: [UInt8]) -> String {
        var parts: [String] = []
        for (index, byte) in bytes.enumerated() where byte != 0 {
            parts.append("\(index):\(String(format: "%02x", byte))")
        }
        return parts.isEmpty ? "(all zero)" : parts.joined(separator: " ")
    }

    private static func exchange(_ device: IOHIDDevice, _ name: String, _ request: [UInt8], reads: Int = 4) {
        let sr = send(device, data: request)
        log("\(name) send \(hex(sr)): \(hex(Array(request.prefix(16)))) …")
        usleep(80_000)
        for index in 0..<reads {
            guard let reply = read64(device) else { return }
            log("\(name) read[\(index)]: \(summary(reply))")
            usleep(40_000)
        }
    }

    static func run() {
        try? FileManager.default.removeItem(atPath: logPath)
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
            return
        }
        var keyboard: IOHIDDevice?
        for device in devices {
            let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? "?"
            let usagePage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber)?.intValue ?? -1
            let usage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? NSNumber)?.intValue ?? -1
            let maxFeature = (IOHIDDeviceGetProperty(device, kIOHIDMaxFeatureReportSizeKey as CFString) as? NSNumber)?.intValue ?? -1
            if transport.lowercased() == "usb", usagePage == 1, usage == 6, maxFeature >= 64 {
                keyboard = device
            }
        }
        guard let device = keyboard else {
            log("no USB keyboard HFD interface found")
            return
        }

        // GET_BASIC_INFO with repeated reads.
        exchange(device, "GET_BASIC_INFO", [0x04, 0x05], reads: 4)
        // Read area commands with repeated reads (default arguments).
        exchange(device, "READ_LED_EFFECT_DEF(default)", [0x04, 0x12], reads: 6)
        // Try page-count parameter similar to the write path (byte 8 = 0x12).
        var readLed = [UInt8](repeating: 0, count: 64)
        readLed[0] = 0x04
        readLed[1] = 0x12
        readLed[8] = 0x12
        exchange(device, "READ_LED_EFFECT_DEF(count=0x12)", readLed, reads: 20)
        // Try an offset/start parameter (byte 2 = start, byte 3 = count).
        var readLed2 = [UInt8](repeating: 0, count: 64)
        readLed2[0] = 0x04
        readLed2[1] = 0x12
        readLed2[2] = 0x00
        readLed2[3] = 0x01
        exchange(device, "READ_LED_EFFECT_DEF(start=0,count=1)", readLed2, reads: 4)
        exchange(device, "READ_GAME_MODE(default)", [0x04, 0x16], reads: 2)
        exchange(device, "READ_MACRO(default)", [0x04, 0x14], reads: 2)
    }
}
