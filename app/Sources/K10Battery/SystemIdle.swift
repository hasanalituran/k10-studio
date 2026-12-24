import Foundation
import IOKit

enum SystemIdle {
    /// Seconds since the last HID event (keyboard, mouse, trackpad) system-wide.
    /// Returns nil when the idle time cannot be read.
    static func secondsSinceLastHIDEvent() -> TimeInterval? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let property = IORegistryEntryCreateCFProperty(
            service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0
        ) else { return nil }
        let nanoseconds = (property.takeRetainedValue() as? NSNumber)?.uint64Value ?? 0
        return Double(nanoseconds) / 1_000_000_000.0
    }
}
