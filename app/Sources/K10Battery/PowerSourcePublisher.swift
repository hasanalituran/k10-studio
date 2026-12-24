import Foundation
import IOKit
import K10BatteryCore
import os

#if !APP_STORE_BUILD
@_silgen_name("IOPSCreatePowerSource")
private func IOPSCreatePowerSource(_ out: UnsafeMutablePointer<OpaquePointer?>, _ type: CFString) -> IOReturn
@_silgen_name("IOPSSetPowerSourceDetails")
private func IOPSSetPowerSourceDetails(_ ps: OpaquePointer, _ details: CFDictionary) -> IOReturn
@_silgen_name("IOPSReleasePowerSource")
private func IOPSReleasePowerSource(_ ps: OpaquePointer) -> IOReturn
#endif

/// Publishes the keyboard as an accessory power source so macOS lists it in
/// Control Center → Batteries, the system Batteries widget and `pmset -g accps`.
///
/// `IOPSCreatePowerSource` and friends are IOKit SPI (not public API). The default
/// developer build uses them; the `APP_STORE_BUILD` build compiles them out and this
/// type becomes a no-op so the menu bar app can still ship without private API use.
final class PowerSourcePublisher {
    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "power-source")

#if APP_STORE_BUILD
    func publish(percent: Int, serial: String) {
        log.debug("power source publishing disabled in App Store build")
    }

    func withdraw() {}
#else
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
#endif
}
