import AppKit
import K10BatteryCore
import os

/// Persists keyboard-activity timestamps at most once per interval so typing does not
/// rewrite UserDefaults on every HID input report.
struct ActivityPersistThrottle {
    let interval: TimeInterval
    private(set) var lastPersistAt: Date?

    init(interval: TimeInterval = 30) {
        self.interval = interval
    }

    mutating func shouldPersist(at now: Date) -> Bool {
        if let last = lastPersistAt, now.timeIntervalSince(last) < interval { return false }
        lastPersistAt = now
        return true
    }

    mutating func reset() {
        lastPersistAt = nil
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, HIDBatteryReaderDelegate {
    private let log = Logger(subsystem: AppConfig.logSubsystem, category: "app")
    private var state: RefreshStateMachine
    private let reader = HIDBatteryReader()
    private let publisher = PowerSourcePublisher()
    private let inputMonitoring = InputMonitoringController()
    private let notifier = BatteryNotifier()
    private let liveReader = BatteryLiveReader()
    private let keepAwake = KeepAwakeController()
    private let lightingModel = LightingStudioModel()
    private var lightingWindow: LightingStudioWindowController?
    private var idleGate = IdleRefreshGate(idleThreshold: AppConfig.idleRefreshDelay)
    private var alertPolicy: BatteryAlertPolicy
    private var history: BatteryHistory
    private var disconnectPolicy: DisconnectNotificationPolicy
    private var menuBarDisplayMode: MenuBarDisplayMode
    private var appearance: AppAppearance
    private var notificationsEnabled: Bool
    private var disconnectNotificationsEnabled: Bool
    private var keepAwakeAutoSleep: Bool?
    private var keepAwakeTimerMode: UInt8?
    private var keepAwakeQueryInFlight = false
    private var keepAwakePromptOpen = false
    private var autoSleepPendingVerification = false
    private var keepAwakeReadStatus: AutoSleepReadStatus = .unknown
    private var lastAutoRefreshAt: Date?
    private var menuController: StatusMenuController!
    private var settingsWindow: SettingsWindowController?
    private var settingsStore: SettingsStore?
    private var tickTimer: Timer?
    private var startedReader = false
    private var loginEnabled = LoginItem.isEnabled
    private var lastRendered: StatusMenuController.MenuContext?
    private var activityThrottle = ActivityPersistThrottle()
    private let cableMonitor = USBKeyboardMonitor()
    private var usbCablePresent = false

    override init() {
        state = RefreshStateMachine(now: Date())
        let defaults = UserDefaults.standard
        notificationsEnabled = defaults.object(forKey: AppConfig.DefaultsKey.lowBatteryNotifications) as? Bool ?? true
        disconnectNotificationsEnabled = defaults.object(forKey: AppConfig.DefaultsKey.disconnectNotifications) as? Bool ?? false
        menuBarDisplayMode = defaults.string(forKey: AppConfig.DefaultsKey.menuBarDisplayMode)
            .flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .iconAndPercent
        appearance = AppAppearance.load(from: defaults)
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
        Self.seedState(&state, from: defaults)
    }

    /// Restores the persisted last-known battery and last-seen time on launch. Older builds
    /// only stored `lastUpdated`, so that value seeds `lastSeen` until the next device event.
    static func seedState(_ state: inout RefreshStateMachine, from defaults: UserDefaults) {
        let lastUpdated = defaults.object(forKey: AppConfig.DefaultsKey.lastUpdated) as? Date
        if let percent = defaults.object(forKey: AppConfig.DefaultsKey.lastPercent) as? Int,
           let updated = lastUpdated {
            state.seedLastKnown(percent: percent, at: updated)
        }
        if let lastSeen = defaults.object(forKey: AppConfig.DefaultsKey.lastSeen) as? Date {
            state.seedLastSeen(at: lastUpdated.map { max(lastSeen, $0) } ?? lastSeen)
        } else if let updated = lastUpdated {
            state.seedLastSeen(at: updated)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyAppearance()
        menuController = StatusMenuController(
            onRefresh: { [weak self] in self?.refreshNow() },
            onToggleLogin: { [weak self] in self?.toggleLogin() },
            onOpenInputMonitoring: { [weak self] in self?.inputMonitoring.openSettings() },
            onResetInputMonitoring: { [weak self] in self?.resetInputMonitoringPermission() },
            onMenuWillOpen: { [weak self] in self?.menuWillOpen() },
            onOpenLightingStudio: { [weak self] in self?.openLightingStudio() },
            onOpenSettings: { [weak self] in self?.openSettings() },
            onQuit: { [weak self] in self?.quit() }
        )
        lightingModel.start()
        reader.delegate = self
        cableMonitor.onChange = { [weak self] present in
            guard let self else { return }
            self.usbCablePresent = present
            self.render()
        }
        cableMonitor.start()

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
        persistLastKnown()
        publisher.withdraw()
    }

    /// Reopening the app (Finder, Spotlight, `open`) while it is already running opens
    /// Settings. This is the way back to Settings when the menu bar item is hidden ("None").
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        log.info("reopen requested")
        openSettings()
        return true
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
            notifier.postDisconnect(
                lastPercent: state.percent,
                lastSeenAt: state.lastSeenAt ?? state.updatedAt
            )
        }
        apply(state.tick(at: now))
        maybeAutoLiveRefresh(at: now)
    }

    /// Periodic zero-drop live refresh (60 s normally, 30 s at ≤20%). Never sends B2 30, so it
    /// is safe during active use and does not need the idle/awake gating used by the legacy
    /// fallback path.
    private func maybeAutoLiveRefresh(at now: Date) {
        guard state.connected, case .idle = state.phase else { return }
        guard !keepAwake.isBusy, !keepAwakePromptOpen else { return }
        guard !AwayDetector.isAwayFromMac() else { return }
        let interval = RefreshConfig.liveRefreshInterval(for: state.percent)
        if let last = lastAutoRefreshAt, now.timeIntervalSince(last) < interval { return }
        lastAutoRefreshAt = now
        apply(state.requestRefresh(.auto, at: now))
    }

    /// Opening the menu kicks a live refresh so the displayed value is current.
    private func menuWillOpen() {
        guard state.connected, case .idle = state.phase, !keepAwake.isBusy, !keepAwakePromptOpen else { return }
        lastAutoRefreshAt = Date()
        apply(state.requestRefresh(.auto, at: Date()))
    }

    private func refreshNow() {
        guard !keepAwake.isBusy, !keepAwakePromptOpen else { return }
        lastAutoRefreshAt = Date()
        apply(state.requestRefresh(.manual, at: Date()))
    }

    private func toggleLogin() {
        LoginItem.toggle()
        loginEnabled = LoginItem.isEnabled
        render()
    }

    private func resetInputMonitoringPermission() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Reset Input Monitoring permission?"
        alert.informativeText = "This removes K10 Studio's stale Input Monitoring permission record so macOS can register the current app signature. You will need to switch K10 Studio back on in System Settings."
        alert.addButton(withTitle: "Reset Permission")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        inputMonitoring.resetPermission { [weak self] in self?.render() }
    }

    private func quit() {
        apply(state.quit())
        publisher.withdraw()
        NSApp.terminate(nil)
    }

    private func apply(_ effects: [RefreshEffect]) {
        for effect in effects {
            switch effect {
            case .readLiveBattery:
                requestLiveBatteryRead()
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

    /// Zero-drop live percentage via the vendor maintenance memory read. Success completes
    /// the refresh instantly; failure lets the state machine fall back (B2 30 on manual/idle,
    /// plain stored-report read on connect).
    private func requestLiveBatteryRead() {
        liveReader.readLiveBattery { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let state):
                self.log.info("live battery: \(state.livePercent, privacy: .public)% (cached report \(state.cachedPercent, privacy: .public)%)")
                self.apply(self.state.liveReadSucceeded(state.livePercent, at: Date()))
                if self.state.verified {
                    self.persistLastKnown()
                }
            case .failure(let failure):
                let (kind, reason) = Self.liveFailureClassification(failure)
                self.log.info("live battery unavailable (\(reason, privacy: .public)); falling back")
                self.apply(self.state.liveReadFailed(at: Date(), kind: kind, reason: reason))
            }
        }
    }

    static func liveFailureClassification(
        _ failure: BatteryLiveReader.Failure
    ) -> (LiveReadFailureKind, String) {
        let kind: LiveReadFailureKind
        switch failure {
        case .guardRejected, .versionQueryFailed, .unsupportedDevice, .ambiguousDevice:
            kind = .unsupported
        case .deviceUnavailable, .readFailed, .busy:
            kind = .temporary
        }
        return (kind, failure.message)
    }

    // MARK: - Persistence

    static func load<T: Decodable>(_ type: T.Type, key: String, defaults: UserDefaults = .standard) -> T? {
        guard let data = defaults.data(forKey: key), data.count <= AppConfig.maxStoredJSONBytes else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func persistLastKnown() {
        Self.persistLastKnown(from: state, to: .standard)
    }

    /// Persists the known percentage and the connection time together, so a relaunch while
    /// disconnected can never pair a fresh `lastSeen` with a stale percentage.
    static func persistLastKnown(from state: RefreshStateMachine, to defaults: UserDefaults) {
        if let lastSeen = state.lastSeenAt {
            defaults.set(lastSeen, forKey: AppConfig.DefaultsKey.lastSeen)
        }
        guard let percent = state.percent, let updatedAt = state.updatedAt else { return }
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

    private func setAppearance(_ value: AppAppearance) {
        appearance = value
        value.save(to: .standard)
        applyAppearance()
        render()
    }

    private func applyAppearance() {
        NSApp.appearance = appearance.nsAppearance
    }

    // MARK: - Lighting Studio window

    private func openLightingStudio() {
        if let lightingWindow {
            lightingWindow.present()
            return
        }
        let controller = LightingStudioWindowController(model: lightingModel)
        controller.onClose = { [weak self] in self?.lightingWindow = nil }
        lightingWindow = controller
        controller.present()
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
            autoSleep: effectiveAutoSleepState(),
            appearance: appearance
        )
        store.onNotificationsChange = { [weak self] enabled in self?.setNotificationsEnabled(enabled) }
        store.onDisconnectChange = { [weak self] enabled in self?.setDisconnectNotificationsEnabled(enabled) }
        store.onMenuBarDisplayModeChange = { [weak self] mode in self?.setMenuBarDisplayMode(mode) }
        store.onSelectAutoSleep = { [weak self] setting in self?.autoSleepSelected(setting) }
        store.onAppearanceChange = { [weak self] value in self?.setAppearance(value) }
        let controller = SettingsWindowController(store: store) { [weak self] in
            self?.finishSettings()
        }
        settingsStore = store
        settingsWindow = controller
        queryKeepAwakeState()
        controller.present()
    }

    /// Done in Settings: close the window and return to the main (status) menu.
    private func finishSettings() {
        settingsWindow?.window?.performClose(nil)
        DispatchQueue.main.async { [weak self] in
            self?.menuController.openMenu()
        }
    }

    // MARK: - Auto-sleep setting

    private func currentAutoSleepSetting() -> AutoSleepSetting? {
        guard let keepAwakeAutoSleep else { return nil }
        if !keepAwakeAutoSleep { return .never }
        return AutoSleepSetting.from(timerMode: keepAwakeTimerMode ?? 0)
    }

    private func effectiveAutoSleepState() -> AutoSleepViewState {
        Self.effectiveAutoSleepState(
            usbCablePresent: usbCablePresent,
            connected: state.connected,
            readStatus: keepAwakeReadStatus,
            cachedSetting: currentAutoSleepSetting(),
            isBusy: keepAwake.isBusy,
            isRefreshing: isRefreshing,
            queryInFlight: keepAwakeQueryInFlight,
            pendingVerification: autoSleepPendingVerification
        )
    }

    static func effectiveAutoSleepState(
        usbCablePresent: Bool,
        connected: Bool,
        readStatus: AutoSleepReadStatus,
        cachedSetting: AutoSleepSetting?,
        isBusy: Bool,
        isRefreshing: Bool,
        queryInFlight: Bool,
        pendingVerification: Bool
    ) -> AutoSleepViewState {
        let status: AutoSleepReadStatus
        if usbCablePresent && !connected {
            status = .cableMode
        } else if readStatus == .cableMode {
            status = .unknown
        } else {
            status = readStatus
        }
        let verified = status == .verified
        return AutoSleepViewState(
            setting: verified ? cachedSetting : nil,
            isBusy: isBusy,
            canChange: connected && !isRefreshing && !isBusy && !queryInFlight
                && !pendingVerification && verified,
            pendingVerification: pendingVerification,
            readStatus: status
        )
    }

    static func displaySnapshot(
        _ snapshot: BatterySnapshot,
        usbCablePresent: Bool,
        isAsleep: Bool
    ) -> BatterySnapshot {
        var display = snapshot
        display.isAsleep = isAsleep
        display.isUSBCableMode = usbCablePresent && !snapshot.connected
        return display
    }

    static func autoSleepFailureStatus(_ failure: KeepAwakeController.Failure) -> AutoSleepReadStatus {
        switch failure {
        case .guardRejected, .versionQueryFailed, .unsupportedDevice:
            return .unsupported(failure.message)
        default:
            return .failed(failure.message)
        }
    }

    /// Read-only state query; never writes to the keyboard.
    private func queryKeepAwakeState() {
        if usbCablePresent && !state.connected {
            keepAwakeReadStatus = .unknown
            render()
            return
        }
        guard !keepAwake.isBusy, !keepAwakeQueryInFlight, state.connected else { return }
        keepAwakeQueryInFlight = true
        keepAwake.readState { [weak self] result in
            guard let self else { return }
            self.keepAwakeQueryInFlight = false
            switch result {
            case .success(let readState):
                self.applyKeepAwakeState(readState)
            case .failure(let failure):
                let status = Self.autoSleepFailureStatus(failure)
                self.keepAwakeReadStatus = status
                if case .unsupported = status {
                    self.autoSleepPendingVerification = false
                }
                self.log.info("keep-awake read failed: \(failure.message, privacy: .public)")
            }
            self.render()
        }
    }

    private func applyKeepAwakeState(_ readState: KeepAwakeReadState) {
        keepAwakeAutoSleep = readState.autoSleepEnabled
        keepAwakeTimerMode = readState.timerMode
        keepAwakeReadStatus = .verified
        autoSleepPendingVerification = false
        persistKeepAwakeState()
    }

    private func autoSleepSelected(_ setting: AutoSleepSetting) {
        guard !keepAwake.isBusy, !keepAwakePromptOpen else { return }
        guard state.connected, case .idle = state.phase else { return }
        guard keepAwakeReadStatus == .verified else { render(); return }
        if currentAutoSleepSetting() == setting {
            render()
            return
        }
        let alert = NSAlert()
        switch setting {
        case .never:
            alert.messageText = "Turn on Keep Awake?"
            alert.informativeText = "This disables the keyboard's auto-sleep (sets it to never sleep). The keyboard's Bluetooth module restarts and reconnects in a few seconds. Battery drains faster while Keep Awake is on."
        case .tenMinutes, .twentyMinutes, .thirtyMinutes:
            let minutes = setting.minutes ?? 10
            alert.messageText = "Set auto-sleep to \(minutes) minutes?"
            let extra = currentAutoSleepSetting() == .never ? " This also turns Keep Awake off." : ""
            alert.informativeText = "This writes the keyboard's own auto-sleep setting.\(extra) The keyboard's Bluetooth module restarts and reconnects in a few seconds."
        }
        switch setting {
        case .never: alert.addButton(withTitle: "Turn On Keep Awake")
        case .tenMinutes, .twentyMinutes, .thirtyMinutes:
            alert.addButton(withTitle: "Set \(setting.minutes ?? 10) Minutes")
        }
        alert.addButton(withTitle: "Cancel")
        keepAwakePromptOpen = true
        NSApp.activate()
        let response = alert.runModal()
        keepAwakePromptOpen = false
        guard response == .alertFirstButtonReturn else { render(); return }
        guard state.connected, case .idle = state.phase, !keepAwake.isBusy else { render(); return }
        setAutoSleep(setting)
    }

    private func setAutoSleep(_ setting: AutoSleepSetting) {
        guard !keepAwake.isBusy else { return }
        render()
        keepAwake.apply(setting) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let operation):
                self.log.info("auto-sleep result: setting=\(operation.state.setting.rawValue, privacy: .public) changed=\(operation.changed, privacy: .public)")
                self.applyKeepAwakeState(operation.state)
            case .failure(let failure):
                self.log.error("auto-sleep failed: \(failure.message, privacy: .public)")
                if failure == .restartTimeout {
                    // Write+readback already succeeded; the keyboard is just asleep after the
                    // restart. Wait for the next connect to verify — no modal, no retry.
                    self.autoSleepPendingVerification = true
                    self.render()
                } else {
                    self.render()
                    self.presentKeepAwakeFailure(failure)
                }
            }
            self.queryKeepAwakeState()
            self.render()
        }
        render()
    }

    private func presentKeepAwakeFailure(_ failure: KeepAwakeController.Failure) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn't change auto-sleep"
        alert.informativeText = failure.message + "\n\nNothing was retried automatically. Re-checking the keyboard state is safe."
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }

    // MARK: - Rendering

    static func makeHistoryViewState(history: BatteryHistory, now: Date) -> HistoryViewState {
        let recent = history.recent(now: now, window: BatteryDrain.window)
        let points = recent.count >= 2 ? BatterySparkline.points(values: recent.map(\.percent)) : []
        let discharge = history.dischargeSamples(now: now, window: BatteryDrain.window)
        let summary = BatteryDrain.estimate(samples: discharge, now: now).map(BatteryDrain.summary(for:))
        return HistoryViewState(points: points, summary: summary, sampleCount: recent.count)
    }

    private func makeHistoryViewState(now: Date) -> HistoryViewState {
        Self.makeHistoryViewState(history: history, now: now)
    }

    private func render() {
        let now = Date()
        let snapshot = state.snapshot(now: now, permissionGranted: inputMonitoring.isGranted)
        let sleepState = AsleepPolicy.state(
            connected: snapshot.connected,
            lastActivityAt: state.lastActivityAt,
            lastAttachAt: state.lastAttachAt,
            now: now,
            autoSleepEnabled: keepAwakeReadStatus == .verified ? keepAwakeAutoSleep : nil,
            timerMode: keepAwakeReadStatus == .verified ? keepAwakeTimerMode : nil
        )
        let displaySnapshot = Self.displaySnapshot(
            snapshot,
            usbCablePresent: usbCablePresent,
            isAsleep: sleepState.isAsleep
        )
        let presentation = BatteryPresentation.menu(displaySnapshot, now: now)
        let tooltipParts = ["Keychron K10 — \(presentation.title)", presentation.detailLine, presentation.note, presentation.caveat]
        let autoSleepView = effectiveAutoSleepState()
        let context = StatusMenuController.MenuContext(
            presentation: presentation,
            canRefresh: snapshot.connected && !snapshot.isRefreshing && !keepAwake.isBusy && !keepAwakePromptOpen,
            permissionGranted: inputMonitoring.isGranted,
            loginEnabled: loginEnabled,
            displayMode: menuBarDisplayMode,
            autoSleep: autoSleepView,
            history: makeHistoryViewState(now: now),
            tooltip: tooltipParts.compactMap { $0 }.joined(separator: " · ")
        )
        settingsStore?.sync(
            notificationsEnabled: notificationsEnabled,
            disconnectNotificationsEnabled: disconnectNotificationsEnabled,
            menuBarDisplayMode: menuBarDisplayMode,
            autoSleep: autoSleepView,
            appearance: appearance
        )
        guard context != lastRendered else { return }
        lastRendered = context
        menuController.update(context)
    }

    // MARK: - HIDBatteryReaderDelegate

    func hidReaderDeviceAttached(serial: String) {
        log.info("device attached")
        let now = Date()
        disconnectPolicy.deviceAttached()
        notifier.removeDisconnectNotification()
        lastAutoRefreshAt = now
        apply(state.deviceAttached(at: now))
        activityThrottle.reset()
        persistLastKnown()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.queryKeepAwakeState()
        }
    }

    func hidReaderDeviceDetached() {
        log.info("device detached")
        let now = Date()
        keepAwakeReadStatus = .unknown
        disconnectPolicy.deviceDetached(at: now)
        apply(state.deviceDetached(at: now))
        activityThrottle.reset()
        persistLastKnown()
    }

    func hidReaderActivity() {
        let now = Date()
        state.noteActivity(at: now)
        if activityThrottle.shouldPersist(at: now) {
            persistLastKnown()
        }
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
