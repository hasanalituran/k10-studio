import AppKit
import IOKit.hid
import os

/// Owns the Input Monitoring permission flow: request once, open the settings pane, and
/// poll until macOS grants access (then start the HID reader).
final class InputMonitoringController {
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

    func openSettings() {
        NSWorkspace.shared.open(AppConfig.inputMonitoringSettingsURL)
    }
}
