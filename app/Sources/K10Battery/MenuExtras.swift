import Foundation
import K10BatteryCore

enum AutoSleepReadStatus: Equatable {
    case unknown
    case verified
    case unsupported(String)
    case failed(String)
    case cableMode
}

/// Keyboard auto-sleep setting display state. `setting == nil` means it has not been read yet.
struct AutoSleepViewState: Equatable {
    var setting: AutoSleepSetting?
    var isBusy: Bool = false
    var canChange: Bool = false
    /// A write+restart completed but the keyboard was asleep, so the result waits for the next connect.
    var pendingVerification: Bool = false
    var readStatus: AutoSleepReadStatus = .unknown

    var isKeepAwake: Bool { readStatus == .verified && setting == .never }

    var statusSymbol: String {
        if isBusy { return "arrow.triangle.2.circlepath" }
        if pendingVerification { return "hourglass" }
        switch readStatus {
        case .cableMode: return "cable.connector"
        case .unsupported: return "exclamationmark.triangle"
        case .failed: return "exclamationmark.circle"
        case .unknown: return "questionmark.circle"
        case .verified:
            guard let setting else { return "questionmark.circle" }
            return setting == .never ? "moon.zzz.fill" : "moon.zzz"
        }
    }

    var statusLine: String {
        if isBusy { return "Auto-sleep — updating…" }
        if pendingVerification { return "Auto-sleep — waiting for the keyboard to wake to verify" }
        switch readStatus {
        case .cableMode:
            return "Auto-sleep unavailable in USB cable mode"
        case .unsupported:
            return "Auto-sleep unsupported on this keyboard firmware"
        case .failed:
            return "Couldn't read auto-sleep — reopen Settings to retry"
        case .unknown:
            return "Auto-sleep: not checked yet"
        case .verified:
            guard let setting else { return "Auto-sleep: not checked yet" }
            switch setting {
            case .never:
                return "Keep Awake on — battery drains faster"
            case .tenMinutes, .twentyMinutes, .thirtyMinutes:
                return "Auto-sleep: on — after \(setting.minutes ?? 10) min"
            }
        }
    }
}

/// Battery history + drain summary shown in the menu.
struct HistoryViewState: Equatable {
    var points: [SparklinePoint] = []
    var summary: String?
    var sampleCount: Int = 0
}
