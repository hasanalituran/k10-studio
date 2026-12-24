import Foundation

/// K10 Keep Awake protocol knowledge. Everything here is firmware-build specific and fails
/// closed: any guard mismatch rejects the device instead of interpreting or writing it.
///
/// Firmware under test: Keychron K10 (K10-J1), CYW20730A2 Bluetooth module,
/// `ITCFDsc"F.20730A2.SFKKHD009.K10_OTA_V01.06`, SHA-256 of the OTA hex
/// `d1f6dbb69609166011adaf8cc6f84eae6f3a9cd5ca7805d71315674322990c22`.
/// See `docs/keep-awake-design.md` for the full evidence trail.
public enum KeepAwake {
    // MARK: Identity

    /// Exact first 14 bytes of the `B2 25` version query reply: `b1 25 05 0a c0 02 "20191025"`.
    public static let expectedVersionReply: [UInt8] = [
        0xB1, 0x25, 0x05, 0x0A, 0xC0, 0x02,
    ] + Array("20191025".utf8)

    // MARK: Firmware fingerprints (32-byte windows)

    public static let dispatcherAddress: UInt32 = 0x2066A4
    public static let dispatcherFingerprint: [UInt8] = [
        0x7C, 0xB5, 0x15, 0x46, 0x1C, 0x46, 0xDD, 0xE9, 0x06, 0x23, 0x03, 0x2D, 0x0E, 0xD1, 0x06, 0x79,
        0xA6, 0x42, 0x0D, 0xD0, 0x46, 0x79, 0xA6, 0x42, 0x0A, 0xD0, 0xC6, 0x79, 0xA6, 0x42, 0x07, 0xD0,
    ]

    public static let sleepHandlerAddress: UInt32 = 0x206EBE
    public static let sleepHandlerFingerprint: [UInt8] = [
        0x94, 0xF8, 0x24, 0x01, 0xAA, 0x28, 0x63, 0xD0, 0xAA, 0x20, 0x84, 0xF8, 0x24, 0x01, 0x01, 0x22,
        0x74, 0x21, 0x18, 0x46, 0x10, 0xF6, 0x12, 0xFB, 0x4E, 0xE0, 0x94, 0xF8, 0x24, 0x01, 0x55, 0x28,
    ]

    public static let bootSettingsAddress: UInt32 = 0x206B34
    public static let bootSettingsFingerprint: [UInt8] = [
        0x70, 0xB5, 0x04, 0x46, 0xFA, 0xF5, 0x29, 0xFD, 0xAD, 0x4D, 0x00, 0x21, 0x68, 0x6A, 0x01, 0xF0,
        0x09, 0xF9, 0x01, 0x22, 0x74, 0x21, 0x04, 0xF5, 0x92, 0x70, 0x10, 0xF6, 0xB1, 0xFC, 0x94, 0xF8,
    ]

    public static let configAddress: UInt32 = 0x205E10
    public static let storageMapAddress: UInt32 = 0x200A02
    public static let selectorAddress: UInt32 = 0x20101C
    public static let callbacksAddress: UInt32 = 0x201858
    public static let singletonAddress: UInt32 = 0x2005C0
    public static let vtableAddress: UInt32 = 0x206794
    public static let vtableFingerprint: [UInt8] = [
        0xA5, 0x66, 0x20, 0x00, 0x45, 0x25, 0x00, 0x00, 0x59, 0x26, 0x00, 0x00, 0xA5, 0x26, 0x00, 0x00,
        0xC7, 0x26, 0x00, 0x00, 0x2B, 0x27, 0x00, 0x00, 0x79, 0x27, 0x00, 0x00,
    ]

    // MARK: Object layout and storage map

    public static let maintenanceVtable: UInt32 = 0x206794
    /// Global pointer to the app-state object (the object whose `+0x124` is the live sleep byte).
    public static let appObjectPointerAddress: UInt32 = 0x200414
    public static let appObjectVtable: UInt32 = 0x208D5C
    public static let appObjectSize: UInt32 = 0x168
    public static let sleepOffset: UInt32 = 0x124
    public static let heapLowerBound: UInt32 = 0x20B000
    public static let heapUpperBound: UInt32 = 0x210000

    public static let eepromBase: UInt32 = 0x7E00
    public static let eepromSize: UInt32 = 0xFF
    public static let eepromSleepOffset: UInt32 = 0x74
    public static let eepromSleepAddress: UInt32 = 0x7E74
    /// 32-byte EEPROM window read; the sleep byte is at index 4 (0x7e74), the timer mode at index 6.
    public static let eepromWindowAddress: UInt32 = 0x7E70
    public static let eepromWindowLength = 32
    public static let eepromWindowSleepIndex = 4
    public static let eepromWindowTimerIndex = 6
    /// Set the top byte to address the keyboard's EEPROM through feature 0x71 reads.
    public static let eepromEscape: UInt32 = 0xFF000000

    // MARK: Values

    /// Auto-sleep ON (keyboard sleeps after its idle timer).
    public static let sleepOn: UInt8 = 0x55
    /// Auto-sleep OFF = Keep Awake.
    public static let sleepOff: UInt8 = 0xAA

    public static func isValidSleepValue(_ value: UInt8) -> Bool {
        value == sleepOn || value == sleepOff
    }

    /// Desired live/saved byte for the Keep Awake toggle.
    public static func desiredValue(keepAwake: Bool) -> UInt8 {
        keepAwake ? sleepOff : sleepOn
    }

    /// Auto-sleep timeout minutes from the saved timer mode byte (0 → 10, 1 → 20, 2 → 30).
    public static func timerMinutes(timerMode: UInt8) -> Int {
        switch timerMode {
        case 1: return 20
        case 2: return 30
        default: return 10
        }
    }

    // MARK: Maintenance payloads (feature reports)

    public static let featureEnable: UInt8 = 0x70
    public static let featureWrite: UInt8 = 0x74
    public static let featureRestart: UInt8 = 0x75

    /// Two's-complement checksum: adding the checksum byte makes the byte sum zero.
    public static func checksum(_ bytes: [UInt8]) -> UInt8 {
        var sum: UInt8 = 0
        for byte in bytes { sum &+= byte }
        return 0 &- sum
    }

    /// Feature 0x70 enable payload: `[0x70]`.
    public static func enablePayload() -> [UInt8] {
        [featureEnable]
    }

    /// Feature 0x74 single-byte EEPROM write: `[0x74, 0x74, 0x7e, 0x00, 0x00, 0x01, 0x00, desired, checksum]`.
    public static func writeSleepPayload(desired: UInt8) -> [UInt8] {
        let address = eepromSleepAddress
        var payload: [UInt8] = [
            featureWrite,
            UInt8(address & 0xFF),
            UInt8((address >> 8) & 0xFF),
            UInt8((address >> 16) & 0xFF),
            UInt8((address >> 24) & 0xFF),
            0x01,
            0x00,
            desired,
        ]
        payload.append(checksum(payload))
        return payload
    }

    /// Feature 0x75 restart payload: `[0x75, 0, 0, 0, 0, 0, 0, 0x8b]`.
    public static func restartPayload() -> [UInt8] {
        var payload: [UInt8] = [featureRestart, 0, 0, 0, 0, 0, 0]
        payload.append(checksum(payload))
        return payload
    }

    // MARK: Helpers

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

// MARK: - Guard evaluation

public enum KeepAwakeGuardFailure: String, Equatable {
    case versionMismatch
    case dispatcherMismatch
    case sleepHandlerMismatch
    case bootSettingsMismatch
    case configMismatch
    case storageMapMismatch
    case selectorMismatch
    case callbacksMismatch
    case singletonPointerOutOfRange
    case maintenanceObjectMismatch
    case maintenanceBusy
    case maintenanceVtableMismatch
    case appObjectPointerOutOfRange
    case appObjectVtableMismatch
    case liveSleepInvalid
    case eepromWindowInvalid
    case eepromStateInconsistent
    case postRestartLiveMismatch
    case postRestartSavedMismatch
    case postRestartNeighborMismatch

    public var message: String {
        switch self {
        case .versionMismatch: return "Firmware version does not match the supported K10 build."
        case .dispatcherMismatch, .sleepHandlerMismatch, .bootSettingsMismatch:
            return "Keyboard firmware code does not match the analyzed build."
        case .configMismatch, .storageMapMismatch, .selectorMismatch, .callbacksMismatch:
            return "Keyboard storage layout does not match the analyzed build."
        case .singletonPointerOutOfRange, .maintenanceObjectMismatch, .maintenanceVtableMismatch:
            return "Maintenance protocol object does not match the analyzed build."
        case .maintenanceBusy: return "Keyboard maintenance protocol is busy."
        case .appObjectPointerOutOfRange, .appObjectVtableMismatch:
            return "Keyboard settings object does not match the analyzed build."
        case .liveSleepInvalid: return "Keyboard sleep setting has an unexpected value."
        case .eepromWindowInvalid: return "Saved sleep setting has an unexpected value."
        case .eepromStateInconsistent: return "Saved and live sleep settings disagree."
        case .postRestartLiveMismatch: return "Sleep setting did not change after restart."
        case .postRestartSavedMismatch: return "Saved sleep setting did not change after restart."
        case .postRestartNeighborMismatch: return "Adjacent settings changed unexpectedly after restart."
        }
    }
}

public struct KeepAwakeReadState: Equatable {
    public let live: UInt8
    public let saved: UInt8
    public let timerMode: UInt8
    public let appObjectAddress: UInt32
    public let maintenanceObjectAddress: UInt32

    public init(
        live: UInt8,
        saved: UInt8,
        timerMode: UInt8,
        appObjectAddress: UInt32,
        maintenanceObjectAddress: UInt32
    ) {
        self.live = live
        self.saved = saved
        self.timerMode = timerMode
        self.appObjectAddress = appObjectAddress
        self.maintenanceObjectAddress = maintenanceObjectAddress
    }

    /// True when auto-sleep is enabled (the keyboard sleeps after its timer).
    public var autoSleepEnabled: Bool { live == KeepAwake.sleepOn }
    /// True when Keep Awake is active (auto-sleep disabled).
    public var keepAwake: Bool { live == KeepAwake.sleepOff }
    public var timerMinutes: Int { KeepAwake.timerMinutes(timerMode: timerMode) }
}

public enum KeepAwakeGuardResult: Equatable {
    case valid(KeepAwakeReadState)
    case invalid(KeepAwakeGuardFailure)
}

public struct KeepAwakeGuardInput: Equatable {
    public var versionReply: [UInt8]
    public var dispatcherCode: [UInt8]
    public var sleepHandlerCode: [UInt8]
    public var bootSettingsCode: [UInt8]
    public var config: [UInt8]
    public var storageMap: [UInt8]
    public var selector: [UInt8]
    public var callbacks: [UInt8]
    public var singletonPointer: [UInt8]
    public var maintenanceObject: [UInt8]
    public var maintenanceVtable: [UInt8]
    public var appObjectPointer: [UInt8]
    public var appObject: [UInt8]
    public var liveSleep: [UInt8]
    public var eepromWindow: [UInt8]

    public init(
        versionReply: [UInt8],
        dispatcherCode: [UInt8],
        sleepHandlerCode: [UInt8],
        bootSettingsCode: [UInt8],
        config: [UInt8],
        storageMap: [UInt8],
        selector: [UInt8],
        callbacks: [UInt8],
        singletonPointer: [UInt8],
        maintenanceObject: [UInt8],
        maintenanceVtable: [UInt8],
        appObjectPointer: [UInt8],
        appObject: [UInt8],
        liveSleep: [UInt8],
        eepromWindow: [UInt8]
    ) {
        self.versionReply = versionReply
        self.dispatcherCode = dispatcherCode
        self.sleepHandlerCode = sleepHandlerCode
        self.bootSettingsCode = bootSettingsCode
        self.config = config
        self.storageMap = storageMap
        self.selector = selector
        self.callbacks = callbacks
        self.singletonPointer = singletonPointer
        self.maintenanceObject = maintenanceObject
        self.maintenanceVtable = maintenanceVtable
        self.appObjectPointer = appObjectPointer
        self.appObject = appObject
        self.liveSleep = liveSleep
        self.eepromWindow = eepromWindow
    }
}

public extension KeepAwake {
    /// True when the 32-byte EEPROM window differs from `before` in exactly the sleep byte,
    /// and that byte equals `desired`.
    static func validateWriteReadback(before: [UInt8], after: [UInt8], desired: UInt8) -> Bool {
        guard before.count == eepromWindowLength,
              after.count == eepromWindowLength,
              isValidSleepValue(desired) else { return false }
        guard after[eepromWindowSleepIndex] == desired else { return false }
        for index in 0..<eepromWindowLength where index != eepromWindowSleepIndex {
            guard after[index] == before[index] else { return false }
        }
        return true
    }

    /// Evaluate every read-only guard of the analyzed K10 build. Order is intentional: the
    /// first mismatch is reported, so a partially broken layout is never interpreted.
    static func evaluateGuards(_ input: KeepAwakeGuardInput) -> KeepAwakeGuardResult {
        let versionLength = expectedVersionReply.count
        guard input.versionReply.count >= versionLength,
              Array(input.versionReply.prefix(versionLength)) == expectedVersionReply else {
            return .invalid(.versionMismatch)
        }
        guard input.dispatcherCode == dispatcherFingerprint else { return .invalid(.dispatcherMismatch) }
        guard input.sleepHandlerCode == sleepHandlerFingerprint else { return .invalid(.sleepHandlerMismatch) }
        guard input.bootSettingsCode == bootSettingsFingerprint else { return .invalid(.bootSettingsMismatch) }

        guard input.config.count == 4, (input.config[0] & 0x7F) >> 4 == 1 else {
            return .invalid(.configMismatch)
        }
        guard input.storageMap.count == 9,
              le32(input.storageMap, 1) == eepromBase,
              le32(input.storageMap, 5) == eepromSize else {
            return .invalid(.storageMapMismatch)
        }
        guard input.selector == [0xA0] else { return .invalid(.selectorMismatch) }
        guard input.callbacks.count == 24, input.callbacks.allSatisfy({ $0 == 0 }) else {
            return .invalid(.callbacksMismatch)
        }

        guard input.singletonPointer.count == 4 else { return .invalid(.singletonPointerOutOfRange) }
        let maintenancePointer = le32(input.singletonPointer, 0)
        guard isValidHeapPointer(maintenancePointer, size: 32) else {
            return .invalid(.singletonPointerOutOfRange)
        }
        guard input.maintenanceObject.count == 32 else { return .invalid(.maintenanceObjectMismatch) }
        guard le32(input.maintenanceObject, 0) == maintenanceVtable,
              Array(input.maintenanceObject[4..<10]) == [0x70, 0x71, 0x72, 0x73, 0x74, 0x75],
              le32(input.maintenanceObject, 12) == 0,
              le32(input.maintenanceObject, 16) == 0,
              input.maintenanceObject[20] == 10,
              input.maintenanceObject[21] == 0 else {
            return .invalid(.maintenanceObjectMismatch)
        }
        guard input.maintenanceObject[30] == 0 else { return .invalid(.maintenanceBusy) }
        guard input.maintenanceVtable == vtableFingerprint else {
            return .invalid(.maintenanceVtableMismatch)
        }

        guard input.appObjectPointer.count == 4 else { return .invalid(.appObjectPointerOutOfRange) }
        let appPointer = le32(input.appObjectPointer, 0)
        guard isValidHeapPointer(appPointer, size: appObjectSize) else {
            return .invalid(.appObjectPointerOutOfRange)
        }
        guard input.appObject.count >= 4, le32(input.appObject, 0) == appObjectVtable else {
            return .invalid(.appObjectVtableMismatch)
        }

        guard input.liveSleep.count == 1, isValidSleepValue(input.liveSleep[0]) else {
            return .invalid(.liveSleepInvalid)
        }
        let live = input.liveSleep[0]
        guard input.eepromWindow.count == eepromWindowLength else {
            return .invalid(.eepromWindowInvalid)
        }
        let saved = input.eepromWindow[eepromWindowSleepIndex]
        let timerMode = input.eepromWindow[eepromWindowTimerIndex]
        guard saved == 0x00 || isValidSleepValue(saved) else {
            return .invalid(.eepromWindowInvalid)
        }
        let consistent: Bool
        if live == sleepOff {
            consistent = saved == sleepOff
        } else {
            consistent = saved == 0x00 || saved == sleepOn
        }
        guard consistent else { return .invalid(.eepromStateInconsistent) }

        return .valid(KeepAwakeReadState(
            live: live,
            saved: saved,
            timerMode: timerMode,
            appObjectAddress: appPointer,
            maintenanceObjectAddress: maintenancePointer
        ))
    }

    /// Verify the state after the module restart: guards valid, live and saved bytes equal
    /// `desired`, and the EEPROM window changed only in the sleep byte.
    static func verifyAfterRestart(
        beforeWindow: [UInt8],
        input: KeepAwakeGuardInput,
        desired: UInt8
    ) -> KeepAwakeGuardResult {
        guard case .valid(let state) = evaluateGuards(input) else {
            return evaluateGuards(input)
        }
        guard state.live == desired else { return .invalid(.postRestartLiveMismatch) }
        guard state.saved == desired else { return .invalid(.postRestartSavedMismatch) }
        guard validateWriteReadback(before: beforeWindow, after: input.eepromWindow, desired: desired) else {
            return .invalid(.postRestartNeighborMismatch)
        }
        return .valid(state)
    }
}
