import Foundation
@testable import K10BatteryCore

/// Live-captured K10 read-only snapshot (2026-12-24) used as the golden fixture for guards.
/// Every value comes from a real `B2 25` / feature `0x71`/`0x72` read on the keyboard and
/// matches the analyzed `K10_OTA_V01.06` image.
enum KeepAwakeGolden {
    static let maintenanceObject: [UInt8] = [
        0x94, 0x67, 0x20, 0x00, 0x70, 0x71, 0x72, 0x73, 0x74, 0x75, 0xF3, 0xCD, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x0A, 0x00, 0x15, 0x3D, 0x1C, 0xCB, 0x20, 0x00, 0x20, 0x00, 0x00, 0x1B,
    ]

    /// EEPROM window 0x7e70..0x7e8f on the factory-default keyboard: 0x7e71 = 0x08, sleep = 0x00.
    static let eepromWindow: [UInt8] = [0x00, 0x08] + [UInt8](repeating: 0, count: 30)

    static func input() -> KeepAwakeGuardInput {
        KeepAwakeGuardInput(
            versionReply: KeepAwake.expectedVersionReply + [UInt8](repeating: 0, count: 27),
            dispatcherCode: KeepAwake.dispatcherFingerprint,
            sleepHandlerCode: KeepAwake.sleepHandlerFingerprint,
            bootSettingsCode: KeepAwake.bootSettingsFingerprint,
            config: [0x11, 0x07, 0x02, 0x0E],
            storageMap: [0x40, 0x00, 0x7E, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00],
            selector: [0xA0],
            callbacks: [UInt8](repeating: 0, count: 24),
            singletonPointer: [0x1C, 0xCB, 0x20, 0x00],
            maintenanceObject: maintenanceObject,
            maintenanceVtable: KeepAwake.vtableFingerprint,
            appObjectPointer: [0x6C, 0xC8, 0x20, 0x00],
            appObject: [0x5C, 0x8D, 0x20, 0x00] + [UInt8](repeating: 0, count: 28),
            liveSleep: [0x55],
            eepromWindow: eepromWindow
        )
    }
}
