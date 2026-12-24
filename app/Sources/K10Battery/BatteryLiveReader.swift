import Foundation
import K10BatteryCore
import IOKit.hid
import os

/// Zero-drop live battery read over the vendor maintenance memory read (features 0x71/0x72).
/// Read-only: never writes to the keyboard. See `docs/battery-monitor.md` for the reversed
/// ROM protocol and guard chain.
final class BatteryLiveReader {
    enum Failure: Error, Equatable {
        case deviceUnavailable
        case ambiguousDevice
        case unsupportedDevice
        case versionQueryFailed
        case readFailed
        case guardRejected(LiveBatteryGuardFailure)
        case busy

        var message: String {
            switch self {
            case .deviceUnavailable: return "The keyboard is not connected."
            case .ambiguousDevice: return "More than one matching keyboard was found."
            case .unsupportedDevice: return "The connected device does not look like a Keychron K10."
            case .versionQueryFailed: return "The keyboard did not answer the firmware version query."
            case .readFailed: return "Reading the live battery state failed."
            case .guardRejected(let failure):
                return "Live battery read is not supported on this keyboard: \(failure.message)"
            case .busy: return "A live battery read is already running."
            }
        }
    }

    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "live-battery")
    private let versionTimeout: TimeInterval = 2.0

    private(set) var isBusy = false
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var versionAnswer: [UInt8] = []

    /// Read the live percentage. Must be called on the main thread; the completion also runs
    /// on the main thread. No reboot, no Bluetooth drop.
    func readLiveBattery(completion: @escaping (Result<LiveBatteryState, Failure>) -> Void) {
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
                let result = self.readGuards(versionReply: self.versionAnswer)
                self.disconnect()
                switch result {
                case .success(let state): self.complete(completion, .success(state))
                case .failure(let failure): self.complete(completion, .failure(failure))
                }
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
            Unmanaged<BatteryLiveReader>.fromOpaque(ctx).takeUnretainedValue()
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
        completion(.success(()))
    }

    private func disconnect() {
        if let manager { close(manager) }
        manager = nil
        device = nil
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

    // MARK: - Feature memory reads and guards

    private func memoryRead(address: UInt32, length: Int) -> [UInt8]? {
        guard let device, let request = KeepAwake.memoryReadRequest(address: address, length: length) else {
            return nil
        }
        let sr = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0x71, request, request.count)
        guard sr == kIOReturnSuccess else { return nil }
        var response = [UInt8](repeating: 0, count: length + 8)
        var size = response.count
        let gr = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0x72, &response, &size)
        guard gr == kIOReturnSuccess else { return nil }
        return KeepAwake.parseMemoryReadResponse(response, size: size, address: address, length: length)
    }

    private func readGuards(versionReply: [UInt8]) -> Result<LiveBatteryState, Failure> {
        guard let appPointerBytes = memoryRead(address: LiveBattery.appObjectPointerAddress, length: 4) else {
            return .failure(.readFailed)
        }
        let appPointer = LiveBattery.le32(appPointerBytes, 0)
        guard LiveBattery.isValidHeapPointer(appPointer, size: LiveBattery.appObjectSize) else {
            return .failure(.guardRejected(.appObjectPointerOutOfRange))
        }
        guard let appObject = memoryRead(address: appPointer, length: 32) else {
            return .failure(.readFailed)
        }
        guard LiveBattery.le32(appObject, 0) == LiveBattery.appObjectVtable else {
            return .failure(.guardRejected(.appObjectVtableMismatch))
        }
        guard let batteryPointerBytes = memoryRead(address: appPointer + LiveBattery.batteryPointerOffset, length: 4) else {
            return .failure(.readFailed)
        }
        let batteryPointer = LiveBattery.le32(batteryPointerBytes, 0)
        guard LiveBattery.isValidHeapPointer(batteryPointer, size: LiveBattery.batteryObjectSize) else {
            return .failure(.guardRejected(.batteryPointerOutOfRange))
        }
        guard let batteryObject = memoryRead(address: batteryPointer, length: 32) else {
            return .failure(.readFailed)
        }
        guard let converterPointerBytes = memoryRead(address: batteryPointer + LiveBattery.converterPointerOffset, length: 4) else {
            return .failure(.readFailed)
        }
        let converterPointer = LiveBattery.le32(converterPointerBytes, 0)
        guard LiveBattery.isValidHeapPointer(converterPointer, size: LiveBattery.converterObjectSize) else {
            return .failure(.guardRejected(.converterPointerOutOfRange))
        }
        guard let converterVtable = memoryRead(address: converterPointer, length: 4) else {
            return .failure(.readFailed)
        }
        guard let config = memoryRead(address: LiveBattery.configAddress, length: 32) else {
            return .failure(.readFailed)
        }
        let input = LiveBatteryGuardInput(
            versionReply: versionReply,
            appObjectPointer: appPointerBytes,
            appObject: appObject,
            batteryPointer: batteryPointerBytes,
            batteryObject: batteryObject,
            converterPointer: converterPointerBytes,
            converterVtable: converterVtable,
            config: config
        )
        switch LiveBattery.evaluateGuards(input) {
        case .valid(let state):
            return .success(state)
        case .invalid(let failure):
            log.debug("live battery guards rejected: \(failure.rawValue, privacy: .public)")
            return .failure(.guardRejected(failure))
        }
    }
}
