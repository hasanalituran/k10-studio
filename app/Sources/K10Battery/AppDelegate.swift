import AppKit
import CoreGraphics
import K10BatteryCore
import IOKit.hid
import os

final class AppDelegate: NSObject, NSApplicationDelegate, HIDBatteryReaderDelegate {
    private let log = Logger(subsystem: "dev.hasanalituran.k10battery", category: "app")
    private var state: RefreshStateMachine
    private let reader = HIDBatteryReader()
    private let publisher = PowerSourcePublisher()
    private var menuController: StatusMenuController!
    private var tickTimer: Timer?
    private var permissionTimer: Timer?
    private var permissionGranted = false
    private var startedReader = false
    private var openedSettingsForPermission = false
    private static let awaySettleDelay: TimeInterval = 20
    private var awaySince: Date?
    private var awayRefreshAttempted = false

    override init() {
        state = RefreshStateMachine(now: Date())
        super.init()
        if let percent = UserDefaults.standard.object(forKey: "lastPercent") as? Int,
           let updated = UserDefaults.standard.object(forKey: "lastUpdated") as? Date {
            state.seedLastKnown(percent: percent, at: updated)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuController = StatusMenuController(
            onRefresh: { [weak self] in self?.refreshNow() },
            onToggleLogin: { [weak self] in self?.toggleLogin() },
            onOpenInputMonitoring: { [weak self] in self?.openInputMonitoringSettings() },
            onQuit: { [weak self] in self?.quit() }
        )
        reader.delegate = self

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer

        startPermissionFlow()
        render()
    }

    func applicationWillTerminate(_ notification: Notification) {
        publisher.withdraw()
    }

    // MARK: - Input Monitoring

    private func startPermissionFlow() {
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted {
            permissionGranted = true
            startReaderIfNeeded()
            return
        }
        permissionGranted = false
        if !openedSettingsForPermission {
            openedSettingsForPermission = true
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            openInputMonitoringSettings()
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted {
                self.permissionTimer?.invalidate()
                self.permissionTimer = nil
                self.permissionGranted = true
                self.startReaderIfNeeded()
                self.render()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    private func startReaderIfNeeded() {
        guard !startedReader else { return }
        startedReader = true
        reader.start()
    }

    private func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - State machine glue

    private func tick() {
        let now = Date()
        if isAwayFromMac() {
            if awaySince == nil {
                awaySince = now
                awayRefreshAttempted = false
            }
            // Refresh only after the user has been away for a while, so an accidental
            // lock/unlock cannot put the module reboot in the middle of typing.
            if !awayRefreshAttempted, let awaySince,
               now.timeIntervalSince(awaySince) >= Self.awaySettleDelay,
               state.connected, state.isKeyboardAwake(at: now),
               case .idle = state.phase {
                awayRefreshAttempted = true
                apply(state.requestRefresh(.away, at: now))
                return
            }
        } else {
            awaySince = nil
            awayRefreshAttempted = false
        }
        apply(state.tick(at: now))
    }

    /// Screen locked, display asleep, or the user session is no longer on the console.
    private func isAwayFromMac() -> Bool {
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return true }
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if let locked = session["CGSSessionScreenIsLocked"] as? Bool, locked { return true }
            if let onConsole = session["kCGSSessionOnConsoleKey"] as? Bool, !onConsole { return true }
        }
        return false
    }

    private func refreshNow() {
        apply(state.requestRefresh(.manual, at: Date()))
    }

    private func toggleLogin() {
        LoginItem.toggle()
        render()
    }

    private func quit() {
        apply(state.quit())
        publisher.withdraw()
        NSApp.terminate(nil)
    }

    private func apply(_ effects: [RefreshEffect]) {
        for effect in effects {
            switch effect {
            case .sendRefreshCommand:
                reader.sendRefreshCommand()
            case .readBattery:
                reader.readBattery()
            case .publishPowerSource(let percent):
                if let serial = reader.serialNumber {
                    publisher.publish(percent: percent, serial: serial)
                }
            case .withdrawPowerSource:
                publisher.withdraw()
            }
        }
        render()
    }

    private func persistLastKnown() {
        guard let percent = state.percent, let updatedAt = state.updatedAt else { return }
        UserDefaults.standard.set(percent, forKey: "lastPercent")
        UserDefaults.standard.set(updatedAt, forKey: "lastUpdated")
    }

    private func render() {
        let now = Date()
        let snapshot = state.snapshot(now: now, permissionGranted: permissionGranted)
        let presentation = BatteryPresentation.menu(snapshot, now: now)
        let tooltipParts = ["Keychron K10 — \(presentation.title)", presentation.detailLine, presentation.note]
        let tooltip = tooltipParts.compactMap { $0 }.joined(separator: " · ")
        menuController.update(
            presentation,
            canRefresh: snapshot.connected && !snapshot.isRefreshing,
            permissionGranted: permissionGranted,
            loginEnabled: LoginItem.isEnabled,
            tooltip: tooltip
        )
    }

    // MARK: - HIDBatteryReaderDelegate

    func hidReaderDeviceAttached(serial: String) {
        apply(state.deviceAttached(at: Date()))
    }

    func hidReaderDeviceDetached() {
        apply(state.deviceDetached(at: Date()))
    }

    func hidReaderActivity() {
        state.noteActivity(at: Date())
    }

    func hidReaderRefreshAck() {
        apply(state.refreshAckReceived(at: Date()))
    }

    func hidReaderRefreshCommandFailed() {
        apply(state.refreshCommandFailed(at: Date()))
    }

    func hidReaderBatteryReadSucceeded(percent: Int) {
        let effects = state.batteryReadSucceeded(percent, at: Date())
        if state.verified { persistLastKnown() }
        apply(effects)
    }

    func hidReaderBatteryReadFailed() {
        apply(state.batteryReadFailed(at: Date()))
    }
}
