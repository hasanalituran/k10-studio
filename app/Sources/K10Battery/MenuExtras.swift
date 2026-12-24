import Foundation
import K10BatteryCore

/// Keep Awake menu/settings display state. `isOn == nil` means the setting has not been read yet.
struct KeepAwakeViewState: Equatable {
    var isOn: Bool?
    var timerMinutes: Int?
    var isBusy: Bool = false
    var canToggle: Bool = false

    var statusLine: String {
        if isBusy { return "Keep Awake — updating…" }
        guard let isOn else { return "Auto-sleep: not checked yet" }
        if isOn { return "Keep Awake on — battery drains faster" }
        let minutes = timerMinutes ?? 10
        return "Auto-sleep: on — after \(minutes) min"
    }
}

/// Battery history + drain summary shown in the menu.
struct HistoryViewState: Equatable {
    var points: [SparklinePoint] = []
    var summary: String?
    var sampleCount: Int = 0
}
