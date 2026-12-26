import Foundation

public struct BatterySnapshot: Equatable {
    public var permissionGranted: Bool
    public var connected: Bool
    public var percent: Int?
    public var updatedAt: Date?
    public var verified: Bool
    public var isRefreshing: Bool
    public var failure: Bool
    /// True when the keyboard is connected but presumed asleep (no input since its auto-sleep timeout).
    public var isAsleep: Bool
    /// Last moment the keyboard was connected / seen (attach, detach, activity or read),
    /// independent of when the battery value was last refreshed.
    public var lastSeenAt: Date?
    public var liveRefreshStatus: LiveRefreshStatus
    public var lastReadWasLive: Bool?
    public var isUSBCableMode: Bool

    public init(
        permissionGranted: Bool = false,
        connected: Bool = false,
        percent: Int? = nil,
        updatedAt: Date? = nil,
        verified: Bool = false,
        isRefreshing: Bool = false,
        failure: Bool = false,
        isAsleep: Bool = false,
        lastSeenAt: Date? = nil,
        liveRefreshStatus: LiveRefreshStatus = .unknown,
        lastReadWasLive: Bool? = nil,
        isUSBCableMode: Bool = false
    ) {
        self.permissionGranted = permissionGranted
        self.connected = connected
        self.percent = percent
        self.updatedAt = updatedAt
        self.verified = verified
        self.isRefreshing = isRefreshing
        self.failure = failure
        self.isAsleep = isAsleep
        self.lastSeenAt = lastSeenAt
        self.liveRefreshStatus = liveRefreshStatus
        self.lastReadWasLive = lastReadWasLive
        self.isUSBCableMode = isUSBCableMode
    }
}

public struct MenuPresentation: Equatable {
    public let title: String
    public let iconName: String
    public let isLow: Bool
    public let isDimmed: Bool
    public let statusLine: String
    public let detailLine: String?
    public let note: String?
    public let caveat: String?

    public init(
        title: String,
        iconName: String,
        isLow: Bool,
        isDimmed: Bool,
        statusLine: String,
        detailLine: String?,
        note: String?,
        caveat: String? = nil
    ) {
        self.title = title
        self.iconName = iconName
        self.isLow = isLow
        self.isDimmed = isDimmed
        self.statusLine = statusLine
        self.detailLine = detailLine
        self.note = note
        self.caveat = caveat
    }
}

public enum BatteryPresentation {
    public static let voltageEstimateCaveat = "Voltage-based estimate — reads high while charging"

    private static func capabilityNote(for snapshot: BatterySnapshot) -> String? {
        switch snapshot.liveRefreshStatus {
        case .unsupported:
            return "Fast live refresh unsupported on this firmware — Refresh Now uses fallback"
        case .failed:
            return "Live refresh failed — showing last reading"
        case .unknown, .live:
            if snapshot.lastReadWasLive == false {
                return "Showing fallback reading — live refresh unavailable"
            }
            return nil
        }
    }

    public static func iconName(for percent: Int?) -> String {
        guard let percent else { return "battery.0" }
        switch percent {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }

    public static func relativeTime(from date: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 10 { return "just now" }
        if seconds < 60 { return "\(seconds) sec ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) hr ago" }
        return "\(hours / 24) d ago"
    }

    public static func menu(_ snapshot: BatterySnapshot, now: Date) -> MenuPresentation {
        guard snapshot.permissionGranted else {
            return MenuPresentation(
                title: "—",
                iconName: "battery.0",
                isLow: false,
                isDimmed: true,
                statusLine: "Input Monitoring needed",
                detailLine: nil,
                note: nil
            )
        }

        let title = snapshot.percent.map { "\($0)%" } ?? "—"
        let icon = iconName(for: snapshot.percent)

        guard snapshot.connected else {
            if snapshot.isUSBCableMode {
                let lastKnown: String? = {
                    guard let percent = snapshot.percent, let updatedAt = snapshot.updatedAt else {
                        return nil
                    }
                    return "Last known: \(percent)%, \(relativeTime(from: updatedAt, to: now))"
                }()
                return MenuPresentation(
                    title: "—",
                    iconName: "battery.0",
                    isLow: false,
                    isDimmed: true,
                    statusLine: "Keychron K10 — USB cable mode",
                    detailLine: "Battery level unavailable over USB",
                    note: lastKnown
                )
            }
            let detail: String? = {
                if let percent = snapshot.percent {
                    guard let seenAt = snapshot.lastSeenAt ?? snapshot.updatedAt else { return nil }
                    return "Last seen: \(percent)%, \(relativeTime(from: seenAt, to: now))"
                }
                guard let seenAt = snapshot.lastSeenAt ?? snapshot.updatedAt else { return nil }
                return "Last seen: \(relativeTime(from: seenAt, to: now))"
            }()
            return MenuPresentation(
                title: title,
                iconName: icon,
                isLow: false,
                isDimmed: true,
                statusLine: "Keychron K10 — not connected",
                detailLine: detail,
                note: nil
            )
        }

        if snapshot.verified, let percent = snapshot.percent, snapshot.updatedAt != nil {
            let note: String?
            if snapshot.isRefreshing {
                // Live reads are near-instant; never flash a "refreshing" note in the menu
                // (an open menu does not re-render, so a transient note would look stuck).
                note = nil
            } else if snapshot.failure {
                note = "Couldn't refresh — try Refresh Now"
            } else if snapshot.isAsleep {
                note = "Asleep — press a key to wake"
            } else {
                note = capabilityNote(for: snapshot)
            }
            return MenuPresentation(
                title: title,
                iconName: icon,
                isLow: percent <= 20,
                isDimmed: false,
                statusLine: "Keychron K10 — \(percent)%",
                detailLine: snapshot.updatedAt.map { "Updated: \(relativeTime(from: $0, to: now))" },
                note: note,
                caveat: voltageEstimateCaveat
            )
        }

        let detail: String? = {
            guard let percent = snapshot.percent, let updatedAt = snapshot.updatedAt else { return nil }
            return "Last known: \(percent)%, \(relativeTime(from: updatedAt, to: now))"
        }()
        let status: String
        if snapshot.isRefreshing {
            status = "Keychron K10 — refreshing…"
        } else if snapshot.failure {
            status = "Keychron K10 — couldn't refresh"
        } else {
            status = "Keychron K10 — reading battery…"
        }
        let note: String?
        if snapshot.failure {
            note = snapshot.isRefreshing ? nil : "Press Refresh Now to retry"
        } else {
            note = capabilityNote(for: snapshot)
        }
        return MenuPresentation(
            title: title,
            iconName: icon,
            isLow: false,
            isDimmed: true,
            statusLine: status,
            detailLine: detail,
            note: note,
            caveat: snapshot.percent == nil ? nil : voltageEstimateCaveat
        )
    }
}
