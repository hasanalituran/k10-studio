import Foundation

/// Zero-drop live battery percentage over the vendor maintenance memory read (features
/// `0x71`/`0x72`). Reversed from the CYW20730 ROM battery monitor (`hidd/app/hidbattmonitor.cpp`);
/// full evidence and the algorithm write-up are in `docs/battery-monitor.md`.
///
/// Chain: global pointer `0x200414` → app-state object (vtable `0x208d5c`) → battery-service
/// pointer at `+0x74` → battery object (ROM vtable `0x0004c2f4`, heap) → live percentage at
/// `+0x14`, cached HID report 3 buffer at `+0x04`, converter object pointer at `+0x64`
/// (ROM vtable `0x0004bd28`) → config at `0x2005c8` (copy of EEPROM TLV `0xB9`).
///
/// Everything fails closed: any mismatch means the app should fall back to the verified
/// `B2 30` refresh path instead of trusting a byte.
public enum LiveBattery {
    // MARK: Addresses and object layout

    public static let appObjectPointerAddress: UInt32 = 0x200414
    public static let appObjectVtable: UInt32 = 0x208D5C
    public static let appObjectSize: UInt32 = 0x168
    public static let batteryPointerOffset: UInt32 = 0x74
    public static let batteryObjectSize: UInt32 = 0x80
    public static let batteryObjectVtable: UInt32 = 0x0004C2F4
    public static let cachedReportOffset = 4
    public static let cachedReportID: UInt8 = 0x03
    public static let cachedReportLength = 8
    public static let livePercentOffset = 0x14
    public static let converterPointerOffset: UInt32 = 0x64
    public static let converterObjectSize: UInt32 = 0x34
    public static let converterObjectVtable: UInt32 = 0x0004BD28
    public static let configAddress: UInt32 = 0x2005C8

    // MARK: Battery-monitor config (runtime copy of EEPROM TLV 0xB9)

    public static let intervalMilliseconds: UInt32 = 3000
    public static let sampleCount: Int = 8
    public static let maxADC: Int = 1810      // u16 at config + 0x0a
    public static let minADC: Int = 1545      // u16 at config + 0x0c
    public static let maxLevel: Int = 100     // config[0x10]
    public static let reportID: UInt8 = 3     // config[0x11]
    public static let reportLength: Int = 8   // config[0x12]
    public static let heapLowerBound: UInt32 = 0x20B000
    public static let heapUpperBound: UInt32 = 0x210000

    /// ROM percent mapping (`computePercent` → converter `0x1b3ac`):
    /// `(avg − 1545) × 100 / (1810 − 1545)`, integer division, clamped to 0…100.
    public static func percent(forAverage average: Int) -> Int {
        if average <= minADC { return 0 }
        if average >= maxADC { return maxLevel }
        return (average - minADC) * maxLevel / (maxADC - minADC)
    }

    public static func le16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= bytes.count else { return 0 }
        return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    public static func le32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[offset])
            | UInt32(bytes[offset + 1]) << 8
            | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }

    public static func isValidHeapPointer(_ pointer: UInt32, size: UInt32) -> Bool {
        guard pointer & 3 == 0, pointer >= heapLowerBound else { return false }
        return UInt64(pointer) + UInt64(size) <= UInt64(heapUpperBound)
    }
}

public enum LiveBatteryGuardFailure: String, Equatable {
    case versionMismatch
    case appObjectPointerOutOfRange
    case appObjectVtableMismatch
    case batteryPointerOutOfRange
    case batteryVtableMismatch
    case cachedReportInvalid
    case livePercentInvalid
    case converterPointerOutOfRange
    case converterVtableMismatch
    case configMismatch

    public var message: String {
        switch self {
        case .versionMismatch: return "Firmware version does not match the supported K10 build."
        case .appObjectPointerOutOfRange, .appObjectVtableMismatch:
            return "Keyboard state object does not match the analyzed build."
        case .batteryPointerOutOfRange, .batteryVtableMismatch:
            return "Battery service object does not match the analyzed build."
        case .cachedReportInvalid: return "Cached battery report has an unexpected layout."
        case .livePercentInvalid: return "Live battery percentage is out of range."
        case .converterPointerOutOfRange, .converterVtableMismatch:
            return "Battery converter object does not match the analyzed build."
        case .configMismatch: return "Battery monitor config does not match the analyzed build."
        }
    }
}

public struct LiveBatteryState: Equatable {
    /// The continuously updated percentage at battery object `+0x14` (fresh, zero-drop).
    public let livePercent: Int
    /// The cached HID report 3 percentage at battery object `+0x05` (frozen between reboots).
    public let cachedPercent: Int

    public init(livePercent: Int, cachedPercent: Int) {
        self.livePercent = livePercent
        self.cachedPercent = cachedPercent
    }
}

public enum LiveBatteryGuardResult: Equatable {
    case valid(LiveBatteryState)
    case invalid(LiveBatteryGuardFailure)
}

public struct LiveBatteryGuardInput: Equatable {
    public var versionReply: [UInt8]
    public var appObjectPointer: [UInt8]
    public var appObject: [UInt8]
    public var batteryPointer: [UInt8]
    public var batteryObject: [UInt8]
    public var converterPointer: [UInt8]
    public var converterVtable: [UInt8]
    public var config: [UInt8]

    public init(
        versionReply: [UInt8],
        appObjectPointer: [UInt8],
        appObject: [UInt8],
        batteryPointer: [UInt8],
        batteryObject: [UInt8],
        converterPointer: [UInt8],
        converterVtable: [UInt8],
        config: [UInt8]
    ) {
        self.versionReply = versionReply
        self.appObjectPointer = appObjectPointer
        self.appObject = appObject
        self.batteryPointer = batteryPointer
        self.batteryObject = batteryObject
        self.converterPointer = converterPointer
        self.converterVtable = converterVtable
        self.config = config
    }
}

public extension LiveBattery {
    /// Validate every guard of the analyzed K10 build before trusting the live byte.
    static func evaluateGuards(_ input: LiveBatteryGuardInput) -> LiveBatteryGuardResult {
        let versionLength = KeepAwake.expectedVersionReply.count
        guard input.versionReply.count >= versionLength,
              Array(input.versionReply.prefix(versionLength)) == KeepAwake.expectedVersionReply else {
            return .invalid(.versionMismatch)
        }

        guard input.appObjectPointer.count == 4 else { return .invalid(.appObjectPointerOutOfRange) }
        let appPointer = le32(input.appObjectPointer, 0)
        guard isValidHeapPointer(appPointer, size: appObjectSize) else {
            return .invalid(.appObjectPointerOutOfRange)
        }
        guard input.appObject.count >= 4, le32(input.appObject, 0) == appObjectVtable else {
            return .invalid(.appObjectVtableMismatch)
        }

        guard input.batteryPointer.count == 4 else { return .invalid(.batteryPointerOutOfRange) }
        let batteryPointer = le32(input.batteryPointer, 0)
        guard isValidHeapPointer(batteryPointer, size: batteryObjectSize) else {
            return .invalid(.batteryPointerOutOfRange)
        }
        guard input.batteryObject.count >= 32, le32(input.batteryObject, 0) == batteryObjectVtable else {
            return .invalid(.batteryVtableMismatch)
        }
        let cachedID = input.batteryObject[cachedReportOffset]
        let cachedPercent = Int(input.batteryObject[cachedReportOffset + 1])
        let livePercent = Int(input.batteryObject[livePercentOffset])
        guard cachedID == cachedReportID, cachedPercent <= 100 else {
            return .invalid(.cachedReportInvalid)
        }
        guard livePercent <= 100 else { return .invalid(.livePercentInvalid) }

        guard input.converterPointer.count == 4 else { return .invalid(.converterPointerOutOfRange) }
        let converterPointer = le32(input.converterPointer, 0)
        guard isValidHeapPointer(converterPointer, size: converterObjectSize) else {
            return .invalid(.converterPointerOutOfRange)
        }
        guard input.converterVtable.count >= 4, le32(input.converterVtable, 0) == converterObjectVtable else {
            return .invalid(.converterVtableMismatch)
        }

        guard input.config.count >= 32,
              le32(input.config, 1) == intervalMilliseconds,
              Int(input.config[9]) == sampleCount,
              Int(le16(input.config, 0x0a)) == maxADC,
              Int(le16(input.config, 0x0c)) == minADC,
              Int(input.config[0x10]) == maxLevel,
              input.config[0x11] == reportID,
              Int(input.config[0x12]) == reportLength else {
            return .invalid(.configMismatch)
        }

        return .valid(LiveBatteryState(livePercent: livePercent, cachedPercent: cachedPercent))
    }
}
