import Foundation
import K10BatteryCore
import IOKit.hid
import os

/// Reads and (after explicit user confirmation) changes the keyboard's own auto-sleep setting
/// through the vendor maintenance protocol documented in `docs/keep-awake-design.md`.
///
/// Read-only operations: `B2 25` version query and feature `0x71`/`0x72` memory reads.
/// Write operation: feature `0x70` enable, one or two feature `0x74` single-byte EEPROM
/// writes (`0x7e74` sleep enable, `0x7e76` timer mode) with readback, feature `0x75` restart,
/// then fresh read-only verification after reconnect. All steps run on the main thread;
/// waits are non-blocking so the menu stays responsive.
final class KeepAwakeController {
    enum Failure: Error, Equatable {
        case deviceUnavailable
        case ambiguousDevice
        case unsupportedDevice
        case versionQueryFailed
        case readFailed
        case guardRejected(KeepAwakeGuardFailure)
        case enableFailed
        case writeFailed
        case readbackFailed
        case restartTimeout
        case deviceChanged
        case verificationFailed(KeepAwakeGuardFailure)
        case busy

        var message: String {
            switch self {
            case .deviceUnavailable: return "The keyboard is not connected."
            case .ambiguousDevice: return "More than one matching keyboard was found."
            case .unsupportedDevice: return "The connected device does not look like a Keychron K10."
            case .versionQueryFailed: return "The keyboard did not answer the firmware version query."
            case .readFailed: return "Reading keyboard memory failed."
            case .guardRejected(let failure):
                return "Auto-sleep is not supported on this keyboard: \(failure.message)"
            case .enableFailed: return "The keyboard did not accept the maintenance enable command."
            case .writeFailed: return "The keyboard did not accept the setting write."
            case .readbackFailed: return "The saved setting could not be verified; nothing was restarted."
            case .restartTimeout: return "The keyboard did not reconnect in time — it may be asleep. Press a key to wake it; the setting is checked again when it connects."
            case .deviceChanged: return "A different device appeared after the restart."
            case .verificationFailed(let failure):
                return "The setting could not be verified after restart: \(failure.message)"
            case .busy: return "Another auto-sleep operation is already running."
            }
        }
    }

    struct OperationResult: Equatable {
        let state: KeepAwakeReadState
        let changed: Bool
    }

    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "keep-awake")
    private let versionTimeout: TimeInterval = 2.0
    private let reconnectTimeout: TimeInterval = 45
    private let reconnectPollInterval: TimeInterval = 0.3

    private(set) var isBusy = false

    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var connectedSerial: String?
    private var versionAnswer: [UInt8] = []

    // MARK: - Public API

    /// Read-only: version query + every guard + live and saved sleep byte and timer mode. No writes.
    func readState(completion: @escaping (Result<KeepAwakeReadState, Failure>) -> Void) {
        guard !isBusy else { completion(.failure(.busy)); return }
        isBusy = true
        connect { [weak self] result in
            guard let self else { return }
            if case .failure(let failure) = result {
                self.complete(completion, .failure(failure))
                return
            }
            self.readVersion { [weak self] versionOK in
                guard let self else { return }
                guard versionOK else {
                    self.disconnect()
                    self.complete(completion, .failure(.versionQueryFailed))
                    return
                }
                let guards = self.readGuards(versionReply: self.versionAnswer)
                self.disconnect()
                switch guards {
                case .success(let payload): self.complete(completion, .success(payload.state))
                case .failure(let failure): self.complete(completion, .failure(failure))
                }
            }
        }
    }

    /// Read-only diagnostic: raw 1–32 byte memory read at `address` (no interpretation, no writes).
    func readMemory(address: UInt32, length: Int, completion: @escaping (Result<[UInt8], Failure>) -> Void) {
        guard !isBusy else { completion(.failure(.busy)); return }
        guard length > 0, length <= 32 else { completion(.failure(.readFailed)); return }
        isBusy = true
        connect { [weak self] result in
            guard let self else { return }
            if case .failure(let failure) = result {
                self.complete(completion, .failure(failure))
                return
            }
            let data = self.memoryRead(address: address, length: length)
            self.disconnect()
            if let data {
                self.complete(completion, .success(data))
            } else {
                self.complete(completion, .failure(.readFailed))
            }
        }
    }

    /// Apply the keyboard's auto-sleep setting: 10/20/30 minutes or never (Keep Awake).
    /// Only call after explicit user consent. Writes only the bytes that differ.
    func apply(_ setting: AutoSleepSetting, completion: @escaping (Result<OperationResult, Failure>) -> Void) {
        guard !isBusy else { completion(.failure(.busy)); return }
        isBusy = true

        connect { [weak self] result in
            guard let self else { return }
            if case .failure(let failure) = result {
                self.complete(completion, .failure(failure))
                return
            }
            let originalSerial = self.connectedSerial ?? ""
            self.readVersion { [weak self] versionOK in
                guard let self else { return }
                guard versionOK else {
                    self.disconnect()
                    self.complete(completion, .failure(.versionQueryFailed))
                    return
                }
                let guards = self.readGuards(versionReply: self.versionAnswer)
                guard case .success(let payload) = guards else {
                    self.disconnect()
                    if case .failure(let failure) = guards {
                        self.complete(completion, .failure(failure))
                    }
                    return
                }
                let state = payload.state
                let beforeWindow = payload.input.eepromWindow
                let writes = KeepAwake.plannedWrites(from: state, to: setting)
                if writes.isEmpty {
                    self.disconnect()
                    self.complete(completion, .success(OperationResult(state: state, changed: false)))
                    return
                }

                self.log.info("auto-sleep write starting: setting=\(setting.rawValue, privacy: .public) writes=\(writes.count, privacy: .public) live=\(state.live, privacy: .public) timer=\(state.timerMode, privacy: .public)")
                // From here on an uncertain outcome is never retried automatically.
                guard self.setFeature(KeepAwake.enablePayload()) else {
                    self.disconnect()
                    self.complete(completion, .failure(.enableFailed))
                    return
                }
                for write in writes {
                    guard self.setFeature(KeepAwake.writeBytePayload(address: write.address, value: write.value)) else {
                        self.disconnect()
                        self.complete(completion, .failure(.writeFailed))
                        return
                    }
                }
                guard let afterWindow = self.memoryRead(
                    address: KeepAwake.eepromEscape | KeepAwake.eepromWindowAddress,
                    length: KeepAwake.eepromWindowLength
                ), KeepAwake.validateWindowReadback(before: beforeWindow, after: afterWindow, writes: writes) else {
                    self.log.error("auto-sleep readback failed after write")
                    self.disconnect()
                    self.complete(completion, .failure(.readbackFailed))
                    return
                }
                // The restart can drop its own acknowledgement; success is only proven by the
                // fresh post-reconnect verification.
                _ = self.setFeature(KeepAwake.restartPayload())
                self.disconnect()
                self.reconnectAttempt(
                    serial: originalSerial,
                    deadline: Date().addingTimeInterval(self.reconnectTimeout),
                    beforeWindow: beforeWindow,
                    writes: writes,
                    desired: setting,
                    lastFailure: nil,
                    completion: completion
                )
            }
        }
    }

    // MARK: - Connection

    private func connect(completion: (Result<Void, Failure>) -> Void) {
        disconnect()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: 0x05AC,
            kIOHIDProductIDKey: 0x024F,
            kIOHIDTransportKey: "Bluetooth",
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputReportCallback(manager, { ctx, _, _, _, reportID, report, length in
            guard let ctx else { return }
            Unmanaged<KeepAwakeController>.fromOpaque(ctx).takeUnretainedValue()
                .handleInputReport(reportID: reportID, report: report, length: length)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let kr = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard kr == kIOReturnSuccess else {
            close(manager)
            completion(.failure(.deviceUnavailable))
            return
        }
        self.manager = manager
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            disconnect()
            completion(.failure(.deviceUnavailable))
            return
        }
        guard devices.count == 1, let device = devices.first else {
            disconnect()
            completion(.failure(devices.isEmpty ? .deviceUnavailable : .ambiguousDevice))
            return
        }
        let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
        let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? ""
        let serial = IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String ?? ""
        let vendor = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue
        let productID = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue
        guard product == "Keychron K10", transport.lowercased() == "bluetooth", !serial.isEmpty,
              vendor == 0x05AC, productID == 0x024F else {
            disconnect()
            completion(.failure(.unsupportedDevice))
            return
        }
        self.device = device
        self.connectedSerial = serial
        completion(.success(()))
    }

    private func disconnect() {
        if let manager { close(manager) }
        manager = nil
        device = nil
        connectedSerial = nil
    }

    private func close(_ manager: IOHIDManager) {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func complete<T>(_ completion: @escaping (Result<T, Failure>) -> Void, _ result: Result<T, Failure>) {
        isBusy = false
        completion(result)
    }

    // MARK: - Version query

    private func readVersion(completion: @escaping (Bool) -> Void) {
        guard let device else { completion(false); return }
        var request = [UInt8](repeating: 0, count: 42)
        request[0] = 0xB2
        request[1] = 0x25
        versionAnswer = []
        let kr = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0xB2, request, request.count)
        guard kr == kIOReturnSuccess else { completion(false); return }
        waitForVersionAnswer(deadline: Date().addingTimeInterval(versionTimeout), completion: completion)
    }

    private func waitForVersionAnswer(deadline: Date, completion: @escaping (Bool) -> Void) {
        if !versionAnswer.isEmpty || Date() >= deadline {
            let expected = KeepAwake.expectedVersionReply
            let ok = versionAnswer.count >= expected.count && Array(versionAnswer.prefix(expected.count)) == expected
            completion(ok)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            self?.waitForVersionAnswer(deadline: deadline, completion: completion)
        }
    }

    private func handleInputReport(reportID: UInt32, report: UnsafePointer<UInt8>, length: CFIndex) {
        // Only the version reply is inspected; key reports are never read or stored here.
        guard reportID == 0xB1, length >= 2 else { return }
        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        if bytes[0] == 0xB1, bytes[1] == 0x25 {
            versionAnswer = bytes
        }
    }

    // MARK: - Feature memory reads

    private func memoryRead(address: UInt32, length: Int) -> [UInt8]? {
        guard let device, length > 0, length <= 32 else { return nil }
        var request = [UInt8](repeating: 0, count: 8)
        request[0] = 0x71
        request[1] = UInt8(address & 0xFF)
        request[2] = UInt8((address >> 8) & 0xFF)
        request[3] = UInt8((address >> 16) & 0xFF)
        request[4] = UInt8((address >> 24) & 0xFF)
        request[5] = UInt8(length)
        request[6] = 0
        request[7] = KeepAwake.checksum(Array(request[0..<7]))
        let sr = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0x71, request, request.count)
        guard sr == kIOReturnSuccess else { return nil }
        var response = [UInt8](repeating: 0, count: length + 8)
        var size = response.count
        let gr = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0x72, &response, &size)
        guard gr == kIOReturnSuccess, size >= length + 8 else { return nil }
        guard response[0] == 0x72,
              KeepAwake.le32(response, 1) == address,
              response[5] == UInt8(length),
              response[6] == 0 else { return nil }
        var sum = 0
        for index in 0..<size { sum = (sum + Int(response[index])) & 0xFF }
        guard sum == 0 else { return nil }
        return Array(response[7..<(7 + length)])
    }

    private func setFeature(_ payload: [UInt8]) -> Bool {
        guard let device, let reportID = payload.first else { return false }
        let kr = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(reportID), payload, payload.count)
        if kr != kIOReturnSuccess {
            log.error("feature 0x\(String(reportID, radix: 16), privacy: .public) failed: 0x\(String(UInt32(bitPattern: kr), radix: 16), privacy: .public)")
        }
        return kr == kIOReturnSuccess
    }

    // MARK: - Guard reads

    private struct GuardPayload {
        let input: KeepAwakeGuardInput
        let state: KeepAwakeReadState
    }

    private func readGuards(versionReply: [UInt8]) -> Result<GuardPayload, Failure> {
        guard let dispatcher = memoryRead(address: KeepAwake.dispatcherAddress, length: 32),
              let sleepHandler = memoryRead(address: KeepAwake.sleepHandlerAddress, length: 32),
              let bootSettings = memoryRead(address: KeepAwake.bootSettingsAddress, length: 32),
              let config = memoryRead(address: KeepAwake.configAddress, length: 4),
              let storageMap = memoryRead(address: KeepAwake.storageMapAddress, length: 9),
              let selector = memoryRead(address: KeepAwake.selectorAddress, length: 1),
              let callbacks = memoryRead(address: KeepAwake.callbacksAddress, length: 24),
              let singleton = memoryRead(address: KeepAwake.singletonAddress, length: 4) else {
            return .failure(.readFailed)
        }
        let maintenancePointer = KeepAwake.le32(singleton, 0)
        guard KeepAwake.isValidHeapPointer(maintenancePointer, size: 32) else {
            return .failure(.guardRejected(.singletonPointerOutOfRange))
        }
        guard let maintenanceObject = memoryRead(address: maintenancePointer, length: 32),
              let maintenanceVtable = memoryRead(address: KeepAwake.vtableAddress, length: 28),
              let appPointerBytes = memoryRead(address: KeepAwake.appObjectPointerAddress, length: 4) else {
            return .failure(.readFailed)
        }
        let appPointer = KeepAwake.le32(appPointerBytes, 0)
        guard KeepAwake.isValidHeapPointer(appPointer, size: KeepAwake.appObjectSize) else {
            return .failure(.guardRejected(.appObjectPointerOutOfRange))
        }
        guard let appObject = memoryRead(address: appPointer, length: 32),
              let liveSleep = memoryRead(address: appPointer + KeepAwake.sleepOffset, length: 1),
              let eepromWindow = memoryRead(
                  address: KeepAwake.eepromEscape | KeepAwake.eepromWindowAddress,
                  length: KeepAwake.eepromWindowLength
              ) else {
            return .failure(.readFailed)
        }
        let input = KeepAwakeGuardInput(
            versionReply: versionReply,
            dispatcherCode: dispatcher,
            sleepHandlerCode: sleepHandler,
            bootSettingsCode: bootSettings,
            config: config,
            storageMap: storageMap,
            selector: selector,
            callbacks: callbacks,
            singletonPointer: singleton,
            maintenanceObject: maintenanceObject,
            maintenanceVtable: maintenanceVtable,
            appObjectPointer: appPointerBytes,
            appObject: appObject,
            liveSleep: liveSleep,
            eepromWindow: eepromWindow
        )
        switch KeepAwake.evaluateGuards(input) {
        case .valid(let state):
            return .success(GuardPayload(input: input, state: state))
        case .invalid(let failure):
            return .failure(.guardRejected(failure))
        }
    }

    // MARK: - Post-restart verification

    private func reconnectAttempt(
        serial: String,
        deadline: Date,
        beforeWindow: [UInt8],
        writes: [KeepAwakeByteWrite],
        desired: AutoSleepSetting,
        lastFailure: Failure?,
        completion: @escaping (Result<OperationResult, Failure>) -> Void
    ) {
        guard Date() < deadline else {
            complete(completion, .failure(lastFailure ?? .restartTimeout))
            return
        }
        connect { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let failure):
                self.disconnect()
                if failure == .ambiguousDevice || failure == .unsupportedDevice {
                    self.complete(completion, .failure(failure))
                } else {
                    self.scheduleReconnectAttempt(
                        serial: serial, deadline: deadline, beforeWindow: beforeWindow,
                        writes: writes, desired: desired, lastFailure: lastFailure, completion: completion
                    )
                }
            case .success:
                guard self.connectedSerial == serial else {
                    self.disconnect()
                    self.complete(completion, .failure(.deviceChanged))
                    return
                }
                self.verifyAfterReconnect(
                    serial: serial, deadline: deadline, beforeWindow: beforeWindow,
                    writes: writes, desired: desired, lastFailure: lastFailure, completion: completion
                )
            }
        }
    }

    private func verifyAfterReconnect(
        serial: String,
        deadline: Date,
        beforeWindow: [UInt8],
        writes: [KeepAwakeByteWrite],
        desired: AutoSleepSetting,
        lastFailure: Failure?,
        completion: @escaping (Result<OperationResult, Failure>) -> Void
    ) {
        readVersion { [weak self] versionOK in
            guard let self else { return }
            guard versionOK else {
                self.disconnect()
                self.scheduleReconnectAttempt(
                    serial: serial, deadline: deadline, beforeWindow: beforeWindow,
                    writes: writes, desired: desired, lastFailure: lastFailure, completion: completion
                )
                return
            }
            let guards = self.readGuards(versionReply: self.versionAnswer)
            self.disconnect()
            switch guards {
            case .failure(.readFailed):
                self.scheduleReconnectAttempt(
                    serial: serial, deadline: deadline, beforeWindow: beforeWindow,
                    writes: writes, desired: desired, lastFailure: lastFailure, completion: completion
                )
            case .failure(let failure):
                self.complete(completion, .failure(.verificationFailed(Self.guardFailure(from: failure) ?? .versionMismatch)))
            case .success(let payload):
                let result = KeepAwake.verifyAfterRestart(
                    beforeWindow: beforeWindow, writes: writes, input: payload.input, desired: desired
                )
                switch result {
                case .valid(let state):
                    self.log.info("auto-sleep verified after restart: live=\(state.live, privacy: .public) timer=\(state.timerMode, privacy: .public)")
                    self.complete(completion, .success(OperationResult(state: state, changed: true)))
                case .invalid(let guardFailure):
                    switch guardFailure {
                    case .postRestartSettingMismatch, .postRestartNeighborMismatch, .eepromStateInconsistent:
                        // The module may still be settling; keep polling until the deadline.
                        self.scheduleReconnectAttempt(
                            serial: serial, deadline: deadline, beforeWindow: beforeWindow,
                            writes: writes, desired: desired, lastFailure: .verificationFailed(guardFailure),
                            completion: completion
                        )
                    default:
                        self.complete(completion, .failure(.verificationFailed(guardFailure)))
                    }
                }
            }
        }
    }

    private func scheduleReconnectAttempt(
        serial: String,
        deadline: Date,
        beforeWindow: [UInt8],
        writes: [KeepAwakeByteWrite],
        desired: AutoSleepSetting,
        lastFailure: Failure?,
        completion: @escaping (Result<OperationResult, Failure>) -> Void
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + reconnectPollInterval) { [weak self] in
            self?.reconnectAttempt(
                serial: serial, deadline: deadline, beforeWindow: beforeWindow,
                writes: writes, desired: desired, lastFailure: lastFailure, completion: completion
            )
        }
    }

    private static func guardFailure(from failure: Failure) -> KeepAwakeGuardFailure? {
        if case .guardRejected(let guardFailure) = failure { return guardFailure }
        return nil
    }
}
