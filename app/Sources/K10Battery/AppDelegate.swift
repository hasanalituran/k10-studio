import AppKit
import K10BatteryCore
import os

final class AppDelegate: NSObject, NSApplicationDelegate, HIDBatteryReaderDelegate {
    private struct RenderState: Equatable {
        let presentation: MenuPresentation
        let canRefresh: Bool
        let permissionGranted: Bool
        let loginEnabled: Bool
        let tooltip: String
    }

    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "app")
    private var state: RefreshStateMachine
    private let reader = HIDBatteryReader()
    private let publisher = PowerSourcePublisher()
    private let inputMonitoring = InputMonitoringController()
    private var idleGate = IdleRefreshGate(idleThreshold: AppConfig.idleRefreshDelay)
    private var menuController: StatusMenuController!
    private var tickTimer: Timer?
    private var startedReader = false
    private var loginEnabled = LoginItem.isEnabled
    private var lastRendered: RenderState?

    override init() {
        state = RefreshStateMachine(now: Date())
        super.init()
        let defaults = UserDefaults.standard
        if let percent = defaults.object(forKey: AppConfig.DefaultsKey.lastPercent) as? Int,
           let updated = defaults.object(forKey: AppConfig.DefaultsKey.lastUpdated) as? Date {
            state.seedLastKnown(percent: percent, at: updated)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuController = StatusMenuController(
            onRefresh: { [weak self] in self?.refreshNow() },
            onToggleLogin: { [weak self] in self?.toggleLogin() },
            onOpenInputMonitoring: { [weak self] in self?.inputMonitoring.openSettings() },
            onQuit: { [weak self] in self?.quit() }
        )
        reader.delegate = self

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer

        inputMonitoring.start { [weak self] in
            self?.startReaderIfNeeded()
            self?.render()
        }
        render()
    }

    func applicationWillTerminate(_ notification: Notification) {
        publisher.withdraw()
    }

    private func startReaderIfNeeded() {
        guard !startedReader else { return }
        startedReader = true
        reader.start()
    }

    // MARK: - State machine glue

    private func tick() {
        let now = Date()
        let away = AwayDetector.isAwayFromMac()
        if idleGate.update(systemIdle: SystemIdle.secondsSinceLastHIDEvent(), away: away) {
            // Refresh only after the user has been completely idle (no keyboard or mouse
            // input) long enough, while the session is unlocked and the keyboard is awake
            // (a sleeping keyboard would not auto-reattach after the module reboot).
            if state.connected, state.isKeyboardAwake(at: now), case .idle = state.phase {
                idleGate.markAttempted()
                apply(state.requestRefresh(.idle, at: now))
                return
            }
        }
        apply(state.tick(at: now))
    }

    private func refreshNow() {
        apply(state.requestRefresh(.manual, at: Date()))
    }

    private func toggleLogin() {
        LoginItem.toggle()
        loginEnabled = LoginItem.isEnabled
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
        let defaults = UserDefaults.standard
        defaults.set(percent, forKey: AppConfig.DefaultsKey.lastPercent)
        defaults.set(updatedAt, forKey: AppConfig.DefaultsKey.lastUpdated)
    }

    private func render() {
        let now = Date()
        let snapshot = state.snapshot(now: now, permissionGranted: inputMonitoring.isGranted)
        let presentation = BatteryPresentation.menu(snapshot, now: now)
        let tooltipParts = ["Keychron K10 — \(presentation.title)", presentation.detailLine, presentation.note]
        let next = RenderState(
            presentation: presentation,
            canRefresh: snapshot.connected && !snapshot.isRefreshing,
            permissionGranted: inputMonitoring.isGranted,
            loginEnabled: loginEnabled,
            tooltip: tooltipParts.compactMap { $0 }.joined(separator: " · ")
        )
        guard next != lastRendered else { return }
        lastRendered = next
        menuController.update(
            presentation,
            canRefresh: next.canRefresh,
            permissionGranted: next.permissionGranted,
            loginEnabled: next.loginEnabled,
            tooltip: next.tooltip
        )
    }

    // MARK: - HIDBatteryReaderDelegate

    func hidReaderDeviceAttached(serial: String) {
        log.info("device attached")
        apply(state.deviceAttached(at: Date()))
    }

    func hidReaderDeviceDetached() {
        log.info("device detached")
        apply(state.deviceDetached(at: Date()))
    }

    func hidReaderActivity() {
        state.noteActivity(at: Date())
    }

    func hidReaderRefreshAck() {
        apply(state.refreshAckReceived(at: Date()))
    }

    func hidReaderRefreshCommandFailed(_ error: RefreshCommandError) {
        let now = Date()
        switch error {
        case .notPermitted:
            if AwayDetector.isAwayFromMac() {
                // macOS denies HID writes while the screen is locked; defer without failure.
                log.info("refresh deferred: HID writes not permitted while away")
                apply(state.refreshDeferred(at: now))
            } else {
                log.error("refresh failed: HID writes not permitted")
                apply(state.refreshCommandFailed(at: now))
            }
        case .deviceGone:
            log.info("refresh deferred: device gone")
            apply(state.refreshDeferred(at: now))
        case .other(let code):
            log.error("refresh failed: 0x\(String(UInt32(bitPattern: code), radix: 16), privacy: .public)")
            apply(state.refreshCommandFailed(at: now))
        }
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
