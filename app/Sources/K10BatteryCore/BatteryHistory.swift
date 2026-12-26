import Foundation

public struct BatteryHistorySample: Equatable, Codable {
    public var date: Date
    public var percent: Int

    public init(date: Date, percent: Int) {
        self.date = date
        self.percent = min(100, max(0, percent))
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case percent
    }

    /// Decoding goes through the clamping initialiser so no standalone decode can hold
    /// an out-of-range percentage.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let date = try container.decode(Date.self, forKey: .date)
        let percent = try container.decode(Int.self, forKey: .percent)
        self.init(date: date, percent: percent)
    }
}

/// Local record of verified battery readings. Used for the history sparkline and the drain
/// estimate. Bounded in count and age so it stays small in UserDefaults.
public struct BatteryHistory: Equatable, Codable {
    public private(set) var samples: [BatteryHistorySample]
    /// Start of the most recent discontinuity where an upward gauge jump was rejected as
    /// charging-inflated. Drain estimates use only samples at/after this time.
    public private(set) var discontinuityAt: Date?

    public static let maxSamples = 500
    public static let retention: TimeInterval = 14 * 24 * 3600
    /// Consecutive readings with the same percent closer than this are merged into one sample
    /// (the sample date moves to the latest reading) so the curve reflects value changes.
    public static let sameValueMergeWindow: TimeInterval = 300
    /// Normal voltage-gauge jitter is ±1 point; larger upward jumps are treated as
    /// charging-inflated readings rather than discharge history.
    public static let jitterTolerance = 1

    public init(samples: [BatteryHistorySample] = [], discontinuityAt: Date? = nil) {
        self.samples = samples.sorted { $0.date < $1.date }
        self.discontinuityAt = discontinuityAt
        sanitize()
    }

    private enum CodingKeys: String, CodingKey {
        case samples
        case discontinuityAt
    }

    /// Persisted history is sanitised on decode: percents clamped to 0…100, samples
    /// sorted by date, charging-inflated upward jumps dropped, and capped/pruned.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([BatteryHistorySample].self, forKey: .samples)
        let discontinuity = try container.decodeIfPresent(Date.self, forKey: .discontinuityAt)
        self.init(samples: raw, discontinuityAt: discontinuity)
    }

    public mutating func record(percent: Int, at date: Date) {
        let value = min(100, max(0, percent))
        if let last = samples.last {
            if value > last.percent + Self.jitterTolerance {
                if discontinuityAt == nil || last.date >= discontinuityAt! {
                    discontinuityAt = date
                }
                prune(now: date)
                return
            }
            let mergeAllowed = discontinuityAt == nil || last.date >= discontinuityAt!
            if last.percent == value,
               date >= last.date,
               date.timeIntervalSince(last.date) < Self.sameValueMergeWindow,
               mergeAllowed {
                samples[samples.count - 1].date = date
            } else {
                samples.append(BatteryHistorySample(date: date, percent: value))
            }
        } else {
            samples.append(BatteryHistorySample(date: date, percent: value))
        }
        prune(now: date)
    }

    public mutating func prune(now: Date) {
        let cutoff = now.addingTimeInterval(-Self.retention)
        samples.removeAll { $0.date < cutoff }
        if samples.count > Self.maxSamples {
            samples.removeFirst(samples.count - Self.maxSamples)
        }
    }

    public func recent(now: Date, window: TimeInterval) -> [BatteryHistorySample] {
        let start = now.addingTimeInterval(-window)
        return samples.filter { $0.date >= start && $0.date <= now }
    }

    /// Samples safe to use for discharge-rate calculations: recent samples after the
    /// most recent rejected charging-inflated jump.
    public func dischargeSamples(now: Date, window: TimeInterval) -> [BatteryHistorySample] {
        let recent = recent(now: now, window: window)
        guard let discontinuityAt else { return recent }
        return recent.filter { $0.date >= discontinuityAt }
    }

    private mutating func sanitize() {
        let sorted = samples.sorted { $0.date < $1.date }
        var accepted: [BatteryHistorySample] = []
        for sample in sorted {
            if let last = accepted.last, sample.percent > last.percent + Self.jitterTolerance {
                if discontinuityAt == nil || last.date >= discontinuityAt! {
                    discontinuityAt = sample.date
                }
                continue
            }
            accepted.append(sample)
        }
        samples = accepted
        prune(now: accepted.last?.date ?? Date(timeIntervalSince1970: 0))
    }

    public var isEmpty: Bool { samples.isEmpty }
}

public struct SparklinePoint: Equatable {
    /// Normalized horizontal position, 0 (oldest) … 1 (newest).
    public let x: Double
    /// Normalized vertical position, 0 (bottom / minValue) … 1 (top / maxValue).
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum BatterySparkline {
    /// Normalizes values into points in the unit square for drawing a sparkline.
    /// A single value becomes one point at the left edge.
    public static func points(values: [Int], minValue: Double = 0, maxValue: Double = 100) -> [SparklinePoint] {
        guard !values.isEmpty else { return [] }
        let span = maxValue - minValue
        func normalized(_ value: Int) -> Double {
            guard span > 0 else { return 0.5 }
            return min(1, max(0, (Double(value) - minValue) / span))
        }
        if values.count == 1 {
            return [SparklinePoint(x: 0, y: normalized(values[0]))]
        }
        let lastIndex = Double(values.count - 1)
        return values.enumerated().map { index, value in
            SparklinePoint(x: Double(index) / lastIndex, y: normalized(value))
        }
    }
}

public struct DrainEstimate: Equatable {
    public let percentPerHour: Double
    public let hoursRemaining: Double
    public let span: TimeInterval
    public let sampleCount: Int

    public init(percentPerHour: Double, hoursRemaining: Double, span: TimeInterval, sampleCount: Int) {
        self.percentPerHour = percentPerHour
        self.hoursRemaining = hoursRemaining
        self.span = span
        self.sampleCount = sampleCount
    }
}

public enum BatteryDrain {
    /// Minimum history span before a drain estimate is shown.
    public static let minimumSpan: TimeInterval = 30 * 60
    /// Default window used for the estimate and the sparkline.
    public static let window: TimeInterval = 24 * 3600

    /// Estimates the drain rate from the oldest and newest samples in the recent window.
    /// Returns nil until there are at least two samples spanning `minimumSpan` and a net
    /// discharge (positive drain). Recharging periods yield no estimate.
    public static func estimate(
        samples: [BatteryHistorySample],
        now: Date,
        window: TimeInterval = BatteryDrain.window,
        minimumSpan: TimeInterval = BatteryDrain.minimumSpan
    ) -> DrainEstimate? {
        let recent = samples
            .filter { $0.date >= now.addingTimeInterval(-window) && $0.date <= now }
            .sorted { $0.date < $1.date }
        guard recent.count >= 2, let first = recent.first, let last = recent.last else { return nil }
        let span = last.date.timeIntervalSince(first.date)
        guard span >= minimumSpan else { return nil }
        let drop = Double(first.percent) - Double(last.percent)
        guard drop > 0 else { return nil }
        let perHour = drop / (span / 3600)
        guard perHour > 0 else { return nil }
        let hours = Double(last.percent) / perHour
        return DrainEstimate(percentPerHour: perHour, hoursRemaining: hours, span: span, sampleCount: recent.count)
    }

    /// Compact menu-friendly summary, e.g. "2.1%/h · ~22 h left".
    public static func summary(for estimate: DrainEstimate) -> String {
        let rateValue = estimate.percentPerHour
        let hours = estimate.hoursRemaining
        guard rateValue.isFinite, rateValue >= 0, hours.isFinite, hours >= 0 else {
            return "Drain estimate unavailable"
        }
        let rate = String(format: "%.1f%%/h", rateValue)
        // Cap hours before any Int conversion (a non-finite or astronomically large value
        // must not trap).
        let cappedHours = min(hours, 100_000)
        let remaining: String
        if cappedHours >= 1 {
            let whole = Int(cappedHours)
            let minutes = Int((cappedHours - Double(whole)) * 60)
            remaining = minutes >= 10 ? "~\(whole) h \(minutes) min left" : "~\(whole) h left"
        } else {
            remaining = "~\(max(1, Int((cappedHours * 60).rounded()))) min left"
        }
        return "\(rate) · \(remaining)"
    }
}
