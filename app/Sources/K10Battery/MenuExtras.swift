import Foundation
import K10BatteryCore

/// Keyboard auto-sleep setting display state. `setting == nil` means it has not been read yet.
struct AutoSleepViewState: Equatable {
    var setting: AutoSleepSetting?
    var isBusy: Bool = false
    var canChange: Bool = false
    /// A write+restart completed but the keyboard was asleep, so the result waits for the next connect.
    var pendingVerification: Bool = false

    var isKeepAwake: Bool { setting == .never }

    var statusSymbol: String {
        if isBusy { return "arrow.triangle.2.circlepath" }
        if pendingVerification { return "hourglass" }
        guard let setting else { return "questionmark.circle" }
        return setting == .never ? "moon.zzz.fill" : "moon.zzz"
    }

    var statusLine: String {
        if isBusy { return "Auto-sleep — updating…" }
        if pendingVerification { return "Auto-sleep — waiting for the keyboard to wake to verify" }
        guard let setting else { return "Auto-sleep: not checked yet" }
        switch setting {
        case .never:
            return "Keep Awake on — battery drains faster"
        case .tenMinutes, .twentyMinutes, .thirtyMinutes:
            return "Auto-sleep: on — after \(setting.minutes ?? 10) min"
        }
    }
}

/// Battery history + drain summary shown in the menu.
struct HistoryViewState: Equatable {
    var points: [SparklinePoint] = []
    var summary: String?
    var sampleCount: Int = 0
}
