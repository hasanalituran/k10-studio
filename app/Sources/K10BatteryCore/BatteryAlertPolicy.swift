import Foundation

public enum BatteryAlertKind: String, Equatable, Codable, CaseIterable {
    /// Battery reached the Low Warn threshold (20% or below).
    case low
    /// Battery reached the critical threshold (10% or below).
    case critical
}

public struct BatteryAlertContent: Equatable {
    public let identifier: String
    public let title: String
    public let body: String
}

public extension BatteryAlertKind {
    /// Notification content for an alert observed at `percent`. Both kinds share one
    /// identifier so a critical alert replaces the earlier low-battery banner.
    func content(percent: Int) -> BatteryAlertContent {
        switch self {
        case .low:
            BatteryAlertContent(
                identifier: "k10-battery-alert",
                title: "K10 battery is low",
                body: "Keychron K10 is at \(percent)%. Consider charging it soon."
            )
        case .critical:
            BatteryAlertContent(
                identifier: "k10-battery-alert",
                title: "K10 battery is critically low",
                body: "Keychron K10 is at \(percent)%. Charge it soon."
            )
        }
    }
}

/// Decides when a verified battery percentage should raise a low / critically low
/// notification. Each alert fires at most once per discharge and re-arms only after the
/// battery recovers by the hysteresis margin (20% → 25% for low, 10% → 15% for critical).
public struct BatteryAlertPolicy: Equatable, Codable {
    public static let lowThreshold = 20
    public static let criticalThreshold = 10
    public static let hysteresis = 5

    public private(set) var lowFired: Bool
    public private(set) var criticalFired: Bool

    public init(lowFired: Bool = false, criticalFired: Bool = false) {
        self.lowFired = lowFired
        self.criticalFired = criticalFired
    }

    /// Observe a verified battery percentage and return the alerts to deliver now.
    public mutating func observe(percent: Int) -> [BatteryAlertKind] {
        let p = min(100, max(0, percent))

        // Recovery with hysteresis re-arms the alerts for the next discharge.
        if p >= Self.lowThreshold + Self.hysteresis { lowFired = false }
        if p >= Self.criticalThreshold + Self.hysteresis { criticalFired = false }

        guard p <= Self.lowThreshold else { return [] }

        if p <= Self.criticalThreshold {
            lowFired = true
            guard !criticalFired else { return [] }
            criticalFired = true
            return [.critical]
        }

        guard !lowFired else { return [] }
        lowFired = true
        return [.low]
    }

    public mutating func reset() {
        lowFired = false
        criticalFired = false
    }
}
