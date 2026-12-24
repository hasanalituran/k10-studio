import AppKit
import K10BatteryCore
import os

final class AppDelegate: NSObject, NSApplicationDelegate, HIDBatteryReaderDelegate {
    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "app")
    private var state: RefreshStateMachine
    private let reader = HIDBatteryReader()
    private let publisher = PowerSourcePublisher()
    private let inputMonitoring = InputMonitoringController()
    private let notifier = BatteryNotifier()
    private let keepAwake = KeepAwakeController()
    private var idleGate = IdleRefreshGate(idleThreshold: AppConfig.idleRefreshDelay)
    private var alertPolicy: BatteryAlertPolicy
    private var history: BatteryHistory
    private var disconnectPolicy: DisconnectNotificationPolicy
    private var menuBarDisplayMode: MenuBarDisplayMode
    private var notificationsEnabled: Bool
    private var disconnectNotificationsEnabled: Bool
    private var keepAwakeAutoSleep: Bool?
    private var keepAwakeTimerMode: UInt8?
    private var keepAwakeQueryInFlight = false
    private var keepAwakePromptOpen = false
    private var menuController: StatusMenuController!
    private var settingsWindow: SettingsWindowController?
    private var settingsStore: SettingsStore?
    private var tickTimer: Timer?
    private var startedReader = false
    private var loginEnabled = LoginItem.isEnabled
    private var lastRendered: StatusMenuController.MenuContext?

    override init() {
        state = RefreshStateMachine(now: Date())
        let defaults = UserDefaults.standard
        notificationsEnabled = defaults.object(forKey: AppConfig.DefaultsKey.lowBatteryNotifications) as? Bool ?? true
        disconnectNotificationsEnabled = defaults.object(forKey: AppConfig.DefaultsKey.disconnectNotifications) as? Bool ?? false
        menuBarDisplayMode = defaults.string(forKey: AppConfig.DefaultsKey.menuBarDisplayMode)
            .flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .iconAndPercent
        alertPolicy = Self.load(BatteryAlertPolicy.self, key: AppConfig.DefaultsKey.alertPolicy) ?? BatteryAlertPolicy()
        history = Self.load(BatteryHistory.self, key: AppConfig.DefaultsKey.history) ?? BatteryHistory()
        disconnectPolicy = DisconnectNotificationPolicy(
            enabled: disconnectNotificationsEnabled,
            delay: AppConfig.disconnectNotificationDelay
        )
        keepAwakeAutoSleep = defaults.object(forKey: AppConfig.DefaultsKey.keepAwakeAutoSleep) as? Bool
        keepAwakeTimerMode = (defaults.object(forKey: AppConfig.DefaultsKey.keepAwakeTimerMode) as? Int)
            .map { UInt8(clamping: $0) }
        super.init()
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
            onToggleKeepAwake: { [weak self] in self?.keepAwakeToggled() },
            onOpenSettings: { [weak self] in self?.openSettings() },
            onQuit: { [weak self] in self?.quit() }
        )
        reader.delegate = self

        notifier.configure()
        notifier.onRefreshNow = { [weak self] in self?.refreshNow() }
        notifier.onAuthorizationChange = { [weak self] _ in
            guard let self, self.notificationsEnabled, self.state.verified, let percent = self.state.percent else { return }
            self.deliverBatteryAlertIfNeeded(percent: percent)
        }
        if notificationsEnabled {
            notifier.requestAuthorizationIfNeeded()
        } else {
            notifier.refreshAuthorization()
        }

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

    private var isRefreshing: Bool {
        if case .idle = state.phase { return false }
        return true
    }

    private func tick() {
        let now = Date()
        let away = AwayDetector.isAwayFromMac()
        let threshold = IdleRefreshGate.adaptiveThreshold(lastKnownPercent: state.percent)
        if idleGate.update(systemIdle: SystemIdle.secondsSinceLastHIDEvent(), away: away, threshold: threshold) {
            // Refresh only after the user has been completely idle (no keyboard or mouse
            // input) long enough, while the session is unlocked and the keyboard is awake
            // (a sleeping keyboard would not auto-reattach after the module reboot).
            if state.connected, state.isKeyboardAwake(at: now), case .idle = state.phase,
               !keepAwake.isBusy, !keepAwakePromptOpen {
                apply(state.requestRefresh(.idle, at: now))
                return
            }
        }
        if disconnectPolicy.tick(at: now) {
            log.info("disconnect notification fired")
            notifier.postDisconnect(lastPercent: state.percent, lastUpdated: state.updatedAt)
        }
        apply(state.tick(at: now))
    }

    private func refreshNow() {
        guard !keepAwake.isBusy, !keepAwakePromptOpen else { return }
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
                // Any refresh (manual or idle) consumes the current idle period, so a manual
                // refresh while already idle cannot be followed immediately by an idle refresh.
                idleGate.markAttempted()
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

    // MARK: - Persistence

    private static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func persistLastKnown() {
        guard let percent = state.percent, let updatedAt = state.updatedAt else { return }
        let defaults = UserDefaults.standard
        defaults.set(percent, forKey: AppConfig.DefaultsKey.lastPercent)
        defaults.set(updatedAt, forKey: AppConfig.DefaultsKey.lastUpdated)
    }

    private func persistAlertPolicy() {
        if let data = try? JSONEncoder().encode(alertPolicy) {
            UserDefaults.standard.set(data, forKey: AppConfig.DefaultsKey.alertPolicy)
        }
    }

    private func persistHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: AppConfig.DefaultsKey.history)
        }
    }

    private func persistKeepAwakeState() {
        let defaults = UserDefaults.standard
        if let keepAwakeAutoSleep {
            defaults.set(keepAwakeAutoSleep, forKey: AppConfig.DefaultsKey.keepAwakeAutoSleep)
        }
        if let keepAwakeTimerMode {
            defaults.set(Int(keepAwakeTimerMode), forKey: AppConfig.DefaultsKey.keepAwakeTimerMode)
        }
    }

    // MARK: - Notifications

    private func deliverBatteryAlertIfNeeded(percent: Int) {
        guard notificationsEnabled, notifier.isAuthorized else { return }
        let before = alertPolicy
        let alerts = alertPolicy.observe(percent: percent)
        if alertPolicy != before { persistAlertPolicy() }
        for alert in alerts {
            log.info("battery alert: \(alert.rawValue, privacy: .public) at \(percent, privacy: .public)%")
            notifier.postBatteryAlert(alert, percent: percent)
        }
    }

    private func setNotificationsEnabled(_ enabled: Bool) {
        notificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: AppConfig.DefaultsKey.lowBatteryNotifications)
        if enabled {
            notifier.requestAuthorizationIfNeeded()
            if state.verified, let percent = state.percent {
                deliverBatteryAlertIfNeeded(percent: percent)
            }
        }
        render()
    }

    private func setDisconnectNotificationsEnabled(_ enabled: Bool) {
        disconnectNotificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: AppConfig.DefaultsKey.disconnectNotifications)
        disconnectPolicy.setEnabled(enabled, at: Date())
        if enabled { notifier.requestAuthorizationIfNeeded() }
        render()
    }

    private func setMenuBarDisplayMode(_ mode: MenuBarDisplayMode) {
        menuBarDisplayMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: AppConfig.DefaultsKey.menuBarDisplayMode)
        render()
    }

    // MARK: - Settings window

    private func openSettings() {
        if let settingsWindow {
            queryKeepAwakeState()
            settingsWindow.present()
            return
        }
        let store = SettingsStore(
            notificationsEnabled: notificationsEnabled,
            disconnectNotificationsEnabled: disconnectNotificationsEnabled,
            menuBarDisplayMode: menuBarDisplayMode,
            keepAwake: effectiveKeepAwakeState()
        )
        store.onNotificationsChange = { [weak self] enabled in self?.setNotificationsEnabled(enabled) }
        store.onDisconnectChange = { [weak self] enabled in self?.setDisconnectNotificationsEnabled(enabled) }
        store.onMenuBarDisplayModeChange = { [weak self] mode in self?.setMenuBarDisplayMode(mode) }
        store.onKeepAwakeToggle = { [weak self] in self?.keepAwakeToggled() }
        let controller = SettingsWindowController(store: store)
        settingsStore = store
        settingsWindow = controller
        queryKeepAwakeState()
        controller.present()
    }

    // MARK: - Keep Awake

    private func effectiveKeepAwakeState() -> KeepAwakeViewState {
        KeepAwakeViewState(
            isOn: keepAwakeAutoSleep.map { !$0 },
            timerMinutes: keepAwakeTimerMode.map { KeepAwake.timerMinutes(timerMode: $0) },
            isBusy: keepAwake.isBusy,
            canToggle: state.connected && !isRefreshing && !keepAwake.isBusy
        )
    }

    /// Read-only state query; never writes to the keyboard.
    private func queryKeepAwakeState() {
        guard !keepAwake.isBusy, !keepAwakeQueryInFlight, state.connected else { return }
        keepAwakeQueryInFlight = true
        keepAwake.readState { [weak self] result in
            guard let self else { return }
            self.keepAwakeQueryInFlight = false
            switch result {
            case .success(let readState):
                self.applyKeepAwakeState(readState)
            case .failure(let failure):
                self.log.debug("keep-awake read failed: \(failure.message, privacy: .public)")
            }
            self.render()
        }
    }

    private func applyKeepAwakeState(_ readState: KeepAwakeReadState) {
        keepAwakeAutoSleep = readState.autoSleepEnabled
        keepAwakeTimerMode = readState.timerMode
        persistKeepAwakeState()
    }

    private func keepAwakeToggled() {
        guard !keepAwake.isBusy, !keepAwakePromptOpen else { return }
        guard state.connected, case .idle = state.phase else { return }
        let turningOn = !(keepAwakeAutoSleep.map { !$0 } ?? false)
        let alert = NSAlert()
        alert.messageText = turningOn ? "Turn on Keep Awake?" : "Turn off Keep Awake?"
        alert.informativeText = turningOn
            ? "This writes the keyboard's own auto-sleep setting so it stays awake. The keyboard's Bluetooth module restarts and reconnects in a few seconds. Battery drains faster while Keep Awake is on."
            : "This restores the keyboard's auto-sleep setting. The keyboard's Bluetooth module restarts and reconnects in a few seconds."
        alert.addButton(withTitle: turningOn ? "Turn On Keep Awake" : "Turn Off Keep Awake")
        alert.addButton(withTitle: "Cancel")
        keepAwakePromptOpen = true
        NSApp.activate()
        let response = alert.runModal()
        keepAwakePromptOpen = false
        guard response == .alertFirstButtonReturn else { render(); return }
        guard state.connected, case .idle = state.phase, !keepAwake.isBusy else { render(); return }
        setKeepAwake(turningOn)
    }

    private func setKeepAwake(_ on: Bool) {
        guard !keepAwake.isBusy else { return }
        render()
        keepAwake.setKeepAwake(on) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let operation):
                self.log.info("keep-awake result: keepAwake=\(operation.state.keepAwake, privacy: .public) changed=\(operation.changed, privacy: .public)")
                self.applyKeepAwakeState(operation.state)
            case .failure(let failure):
                self.log.error("keep-awake failed: \(failure.message, privacy: .public)")
                self.render()
                self.presentKeepAwakeFailure(failure)
            }
            self.queryKeepAwakeState()
            self.render()
        }
        render()
    }

    private func presentKeepAwakeFailure(_ failure: KeepAwakeController.Failure) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn't change Keep Awake"
        alert.informativeText = failure.message + "\n\nNothing was retried automatically. Re-checking the keyboard state is safe."
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }

    // MARK: - Rendering

    private func makeHistoryViewState(now: Date) -> HistoryViewState {
        let recent = history.recent(now: now, window: BatteryDrain.window)
        let points = recent.count >= 2 ? BatterySparkline.points(values: recent.map(\.percent)) : []
        let summary = BatteryDrain.estimate(samples: history.samples, now: now).map(BatteryDrain.summary(for:))
        return HistoryViewState(points: points, summary: summary, sampleCount: recent.count)
    }

    private func render() {
        let now = Date()
        let snapshot = state.snapshot(now: now, permissionGranted: inputMonitoring.isGranted)
        let sleepState = AsleepPolicy.state(
            connected: snapshot.connected,
            lastActivityAt: state.lastActivityAt,
            lastAttachAt: state.lastAttachAt,
            now: now,
            autoSleepEnabled: keepAwakeAutoSleep,
            timerMode: keepAwakeTimerMode
        )
        var displaySnapshot = snapshot
        displaySnapshot.isAsleep = sleepState.isAsleep
        let presentation = BatteryPresentation.menu(displaySnapshot, now: now)
        let tooltipParts = ["Keychron K10 — \(presentation.title)", presentation.detailLine, presentation.note]
        let keepAwakeView = effectiveKeepAwakeState()
        let context = StatusMenuController.MenuContext(
            presentation: presentation,
            canRefresh: snapshot.connected && !snapshot.isRefreshing && !keepAwake.isBusy && !keepAwakePromptOpen,
            permissionGranted: inputMonitoring.isGranted,
            loginEnabled: loginEnabled,
            displayMode: menuBarDisplayMode,
            keepAwake: keepAwakeView,
            history: makeHistoryViewState(now: now),
            tooltip: tooltipParts.compactMap { $0 }.joined(separator: " · ")
        )
        settingsStore?.sync(
            notificationsEnabled: notificationsEnabled,
            disconnectNotificationsEnabled: disconnectNotificationsEnabled,
            menuBarDisplayMode: menuBarDisplayMode,
            keepAwake: keepAwakeView
        )
        guard context != lastRendered else { return }
        lastRendered = context
        menuController.update(context)
    }

    // MARK: - HIDBatteryReaderDelegate

    func hidReaderDeviceAttached(serial: String) {
        log.info("device attached")
        disconnectPolicy.deviceAttached()
        notifier.removeDisconnectNotification()
        apply(state.deviceAttached(at: Date()))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.queryKeepAwakeState()
        }
    }

    func hidReaderDeviceDetached() {
        log.info("device detached")
        disconnectPolicy.deviceDetached(at: Date())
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
        let now = Date()
        let effects = state.batteryReadSucceeded(percent, at: now)
        if state.verified {
            persistLastKnown()
            history.record(percent: percent, at: now)
            persistHistory()
            deliverBatteryAlertIfNeeded(percent: percent)
        }
        apply(effects)
    }

    func hidReaderBatteryReadFailed() {
        apply(state.batteryReadFailed(at: Date()))
    }
}
