import AppKit
import Foundation
import IOKit.hid
import os

/// Owns the Input Monitoring permission flow: request once, open the settings pane, and
/// poll until macOS grants access (then start the HID reader).
final class InputMonitoringController {
    static let resetArguments = ["reset", "ListenEvent", AppConfig.bundleIdentifier]

    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "permission")
    private var permissionTimer: Timer?
    private var openedSettings = false
    private(set) var isGranted = false

    func start(onGranted: @escaping () -> Void) {
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted {
            isGranted = true
            onGranted()
            return
        }
        isGranted = false
        if !openedSettings {
            openedSettings = true
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            openSettings()
        }
        guard permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, !self.isGranted else { return }
            if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted {
                self.isGranted = true
                self.permissionTimer?.invalidate()
                self.permissionTimer = nil
                self.log.info("Input Monitoring granted")
                onGranted()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    /// Clears a stale TCC record (for example after switching from a development-signed
    /// build to an ad-hoc release build or updating between ad-hoc builds) so macOS can
    /// register the current app signature when the user grants Input Monitoring again.
    func resetPermission(completion: @escaping () -> Void) {
        isGranted = false
        openedSettings = true
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = Self.resetArguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        DispatchQueue.global(qos: .userInitiated).async {
            try? process.run()
            process.waitUntilExit()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.openSettings()
                completion()
            }
        }
    }

    func openSettings() {
        NSWorkspace.shared.open(AppConfig.inputMonitoringSettingsURL)
    }
}
