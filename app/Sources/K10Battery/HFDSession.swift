import Foundation
import IOKit.hid
import K10BatteryCore

enum HFDWriteError: Error, Equatable {
    case deviceUnavailable
    case writeFailed(packet: Int, code: Int32)
    case busy

    var message: String {
        switch self {
        case .deviceUnavailable:
            return "Keyboard not found on USB (plug in a USB-C cable in Cable mode)."
        case .writeFailed(let packet, let code):
            return String(format: "Lighting write failed at packet %d (0x%08x).", packet, UInt32(bitPattern: code))
        case .busy:
            return "A lighting write is already running."
        }
    }
}

/// Opens the keychron K10 USB HFD interface and sends feature-report packets.
enum HFDSession {
    /// Finds the USB cable-mode HFD interface: Keychron K10, transport USB, usage page 1,
    /// usage 6, max feature report >= 64. Returns the manager too so it stays alive.
    static func openKeyboard() -> (manager: IOHIDManager, device: IOHIDDevice)? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: 0x05AC,
            kIOHIDProductIDKey: 0x024F,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let kr = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard kr == kIOReturnSuccess,
              let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            close(manager)
            return nil
        }
        for device in devices {
            let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? ""
            let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
            let usagePage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber)?.intValue ?? -1
            let usage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? NSNumber)?.intValue ?? -1
            let maxFeature = (IOHIDDeviceGetProperty(device, kIOHIDMaxFeatureReportSizeKey as CFString) as? NSNumber)?.intValue ?? -1
            if transport.lowercased() == "usb", product == "Keychron K10",
               usagePage == 1, usage == 6, maxFeature >= 64 {
                return (manager, device)
            }
        }
        close(manager)
        return nil
    }

    /// Unschedules and closes a manager created by `openKeyboard()`. Call on the main thread.
    static func close(_ manager: IOHIDManager) {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Sends each packet as a bare 64-byte feature report ID 0 with pacing; reads acks at
    /// `HFDProtocol.ackPacketIndices` when `readAcks` is true.
    static func send(
        packets: [[UInt8]],
        to device: IOHIDDevice,
        pacingMicroseconds: UInt32 = 12_000,
        readAcks: Bool = true,
        log: ((String) -> Void)? = nil
    ) -> Result<Void, HFDWriteError> {
        for (index, packet) in packets.enumerated() {
            var buffer = [UInt8](repeating: 0, count: HFDProtocol.packetLength)
            for (offset, byte) in packet.prefix(HFDProtocol.packetLength).enumerated() {
                buffer[offset] = byte
            }
            let result = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, buffer, buffer.count)
            guard result == kIOReturnSuccess else {
                log?("packet \(index) failed: \(String(format: "0x%08x", UInt32(bitPattern: result)))")
                return .failure(.writeFailed(packet: index, code: result))
            }
            usleep(pacingMicroseconds)
            if readAcks, HFDProtocol.ackPacketIndices.contains(index) {
                var reply = [UInt8](repeating: 0, count: HFDProtocol.packetLength)
                var size = HFDProtocol.packetLength
                let gr = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &reply, &size)
                if gr == kIOReturnSuccess {
                    let summary = reply.prefix(max(0, min(size, HFDProtocol.packetLength)))
                        .enumerated()
                        .filter { $0.element != 0 }
                        .map { String(format: "%d:%02x", $0.offset, $0.element) }
                        .joined(separator: " ")
                    log?("ack[\(index)]: \(summary.isEmpty ? "(zero)" : summary)")
                } else {
                    log?("ack[\(index)] read failed: \(String(format: "0x%08x", UInt32(bitPattern: gr)))")
                }
            }
        }
        return .success(())
    }
}
