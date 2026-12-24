import Foundation
import K10BatteryCore
import IOKit
import os

@_silgen_name("IOPSCreatePowerSource")
private func IOPSCreatePowerSource(_ out: UnsafeMutablePointer<OpaquePointer?>, _ type: CFString) -> IOReturn
@_silgen_name("IOPSSetPowerSourceDetails")
private func IOPSSetPowerSourceDetails(_ ps: OpaquePointer, _ details: CFDictionary) -> IOReturn
@_silgen_name("IOPSReleasePowerSource")
private func IOPSReleasePowerSource(_ ps: OpaquePointer) -> IOReturn

/// Publishes the keyboard as an accessory power source so macOS lists it in
/// Control Center → Batteries, the system Batteries widget and `pmset -g accps`.
final class PowerSourcePublisher {
    private let log = Logger(subsystem: "dev.hasanalituran.k10battery", category: "power-source")
    private var handle: OpaquePointer?
    private var serial: String?

    func publish(percent: Int, serial: String) {
        if handle == nil || self.serial != serial {
            withdraw()
            var ps: OpaquePointer?
            let kr = IOPSCreatePowerSource(&ps, "Accessory Source" as CFString)
            guard kr == kIOReturnSuccess, let ps else {
                log.error("IOPSCreatePowerSource failed: 0x\(String(UInt32(bitPattern: kr), radix: 16), privacy: .public)")
                return
            }
            handle = ps
            self.serial = serial
        }
        let details = PowerSourceDetails.make(percent: percent, serial: serial)
        let kr = IOPSSetPowerSourceDetails(handle!, details as CFDictionary)
        if kr == kIOReturnSuccess {
            log.info("published \(percent, privacy: .public)%")
        } else {
            log.error("IOPSSetPowerSourceDetails failed: 0x\(String(UInt32(bitPattern: kr), radix: 16), privacy: .public)")
        }
    }

    func withdraw() {
        guard let handle else { return }
        let kr = IOPSReleasePowerSource(handle)
        if kr != kIOReturnSuccess {
            log.error("IOPSReleasePowerSource failed: 0x\(String(UInt32(bitPattern: kr), radix: 16), privacy: .public)")
        }
        self.handle = nil
        serial = nil
    }

    deinit {
        if let handle { _ = IOPSReleasePowerSource(handle) }
    }
}
