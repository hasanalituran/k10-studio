import Foundation
import K10BatteryCore
import IOKit.hid
import os

enum RefreshCommandError: Equatable {
    /// `kIOReturnNotPermitted`: macOS denies HID writes (for example while the screen is locked).
    case notPermitted
    /// The device is gone or not open; the detach callback drives the state instead.
    case deviceGone
    case other(IOReturn)
}

protocol HIDBatteryReaderDelegate: AnyObject {
    func hidReaderDeviceAttached(serial: String)
    func hidReaderDeviceDetached()
    func hidReaderActivity()
    func hidReaderRefreshAck()
    func hidReaderRefreshCommandFailed(_ error: RefreshCommandError)
    func hidReaderBatteryReadSucceeded(percent: Int)
    func hidReaderBatteryReadFailed()
}

/// Talks to the Keychron K10 over IOKit HID: reads Battery Strength (input report 3),
/// sends the verified `B2 30` module-refresh command and parses its `B1 30 01` ack.
/// Key/consumer reports (IDs 1, 2, 12, 17) only mark activity; their content is never inspected.
final class HIDBatteryReader {
    static let vendorID = 0x05AC
    static let productID = 0x024F
    static let productName = "Keychron K10"

    weak var delegate: HIDBatteryReaderDelegate?
    var serialNumber: String? { deviceSerial }

    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "hid")
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let ioQueue = DispatchQueue(label: "dev.hasanalituran.k10battery.io", qos: .utility)
    private var device: IOHIDDevice?
    private var deviceBuffer: UnsafeMutablePointer<UInt8>?
    private var deviceSerial: String?

    func start() {
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: Self.vendorID,
            kIOHIDProductIDKey: Self.productID,
            kIOHIDTransportKey: "Bluetooth",
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<HIDBatteryReader>.fromOpaque(ctx).takeUnretainedValue().attach(device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<HIDBatteryReader>.fromOpaque(ctx).takeUnretainedValue().detach(device)
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let kr = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        log.info("manager open: 0x\(String(UInt32(bitPattern: kr), radix: 16), privacy: .public)")
        if let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
            for device in devices { attach(device) }
        }
    }

    func stop() {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if let deviceBuffer { deviceBuffer.deallocate() }
        deviceBuffer = nil
        device = nil
        deviceSerial = nil
    }

    /// Sends the verified refresh command: 42-byte output report `B2 30 00…`.
    func sendRefreshCommand() {
        guard let device else {
            DispatchQueue.main.async { [weak self] in self?.delegate?.hidReaderRefreshCommandFailed(.deviceGone) }
            return
        }
        ioQueue.async { [weak self] in
            var command = [UInt8](repeating: 0, count: 42)
            command[0] = 0xB2
            command[1] = 0x30
            let kr = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0xB2, command, command.count)
            DispatchQueue.main.async {
                guard let self else { return }
                if kr == kIOReturnSuccess {
                    self.log.info("refresh command sent")
                } else {
                    let error = Self.classify(kr)
                    self.log.error("refresh SetReport failed: 0x\(String(UInt32(bitPattern: kr), radix: 16), privacy: .public)")
                    self.delegate?.hidReaderRefreshCommandFailed(error)
                }
            }
        }
    }

    /// Reads Battery Strength via GET_REPORT(input 3) on the I/O queue.
    func readBattery() {
        guard let device else {
            DispatchQueue.main.async { [weak self] in self?.delegate?.hidReaderBatteryReadFailed() }
            return
        }
        ioQueue.async { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 64)
            var length = buffer.count
            let kr = IOHIDDeviceGetReport(device, kIOHIDReportTypeInput, 3, &buffer, &length)
            let percent: Int? = kr == kIOReturnSuccess
                ? BatteryReportParser.parseGetReport(Array(buffer.prefix(max(0, length))))
                : nil
            DispatchQueue.main.async {
                guard let self else { return }
                if let percent {
                    self.delegate?.hidReaderBatteryReadSucceeded(percent: percent)
                } else {
                    self.log.error("battery read failed: 0x\(String(UInt32(bitPattern: kr), radix: 16), privacy: .public)")
                    self.delegate?.hidReaderBatteryReadFailed()
                }
            }
        }
    }

    private static func classify(_ code: IOReturn) -> RefreshCommandError {
        switch code {
        case kIOReturnNotPermitted:
            return .notPermitted
        case kIOReturnNotOpen, kIOReturnNoDevice, kIOReturnNotAttached, kIOReturnNotResponding, kIOReturnOffline:
            return .deviceGone
        default:
            return .other(code)
        }
    }

    private func attach(_ device: IOHIDDevice) {
        guard self.device == nil else { return }
        let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
        let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? ""
        guard product == Self.productName, transport.lowercased() == "bluetooth" else { return }
        let serial = IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String ?? ""
        guard !serial.isEmpty else { return }

        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
        buffer.initialize(repeating: 0, count: 64)
        self.device = device
        deviceBuffer = buffer
        deviceSerial = serial

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, { ctx, _, _, _, reportID, report, length in
            guard let ctx else { return }
            Unmanaged<HIDBatteryReader>.fromOpaque(ctx).takeUnretainedValue()
                .handleInputReport(reportID: reportID, report: report, length: length)
        }, ctx)

        log.info("attached serial=\(serial, privacy: .public)")
        delegate?.hidReaderDeviceAttached(serial: serial)
    }

    private func detach(_ device: IOHIDDevice) {
        guard let current = self.device, CFEqual(current, device) else { return }
        if let deviceBuffer { deviceBuffer.deallocate() }
        deviceBuffer = nil
        self.device = nil
        deviceSerial = nil
        log.info("detached")
        delegate?.hidReaderDeviceDetached()
    }

    private func handleInputReport(reportID: UInt32, report: UnsafePointer<UInt8>, length: CFIndex) {
        if reportID == 3 {
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            if let percent = BatteryReportParser.parseInputReport(reportID: reportID, bytes) {
                delegate?.hidReaderBatteryReadSucceeded(percent: percent)
            }
        } else if reportID == 0xB1 {
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            if BatteryReportParser.isRefreshAck(reportID: reportID, bytes) {
                log.info("refresh command acknowledged")
                delegate?.hidReaderRefreshAck()
            }
        } else if reportID == 1 || reportID == 2 || reportID == 12 || reportID == 17 {
            delegate?.hidReaderActivity()
        }
    }
}
