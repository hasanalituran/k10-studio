import Foundation
import IOKit.hid

/// Tracks whether the Keychron K10 is present in USB cable mode with its HFD interface
/// (transport USB, usage page 1, usage 6, max feature report >= 64).
final class USBKeyboardMonitor {
    private(set) var isPresent = false
    var onChange: ((Bool) -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: 0x05AC,
            kIOHIDProductIDKey: 0x024F,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, _ in
            guard let ctx else { return }
            Unmanaged<USBKeyboardMonitor>.fromOpaque(ctx).takeUnretainedValue().recompute()
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, _ in
            guard let ctx else { return }
            Unmanaged<USBKeyboardMonitor>.fromOpaque(ctx).takeUnretainedValue().recompute()
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        _ = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        recompute()
    }

    private func recompute() {
        var present = false
        if let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
            for device in devices {
                let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? ""
                let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
                let usagePage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber)?.intValue ?? -1
                let usage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? NSNumber)?.intValue ?? -1
                let maxFeature = (IOHIDDeviceGetProperty(device, kIOHIDMaxFeatureReportSizeKey as CFString) as? NSNumber)?.intValue ?? -1
                if transport.lowercased() == "usb", product == "Keychron K10",
                   usagePage == 1, usage == 6, maxFeature >= 64 {
                    present = true
                }
            }
        }
        if present != isPresent {
            isPresent = present
            onChange?(present)
        }
    }
}
