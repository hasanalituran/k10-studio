import XCTest
@testable import K10BatteryCore

final class BatteryHistoryTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testRecordMergesRepeatedValueWithinWindow() {
        var history = BatteryHistory()
        history.record(percent: 80, at: t0)
        history.record(percent: 80, at: t0.addingTimeInterval(120))
        XCTAssertEqual(history.samples.count, 1)
        XCTAssertEqual(history.samples[0].date, t0.addingTimeInterval(120))
        history.record(percent: 79, at: t0.addingTimeInterval(180))
        XCTAssertEqual(history.samples.map(\.percent), [80, 79])
    }

    func testSameValueAfterMergeWindowBecomesNewSample() {
        var history = BatteryHistory()
        history.record(percent: 80, at: t0)
        history.record(percent: 80, at: t0.addingTimeInterval(BatteryHistory.sameValueMergeWindow))
        XCTAssertEqual(history.samples.count, 2)
    }

    func testRecordClampsPercent() {
        var history = BatteryHistory()
        history.record(percent: -3, at: t0)
        XCTAssertEqual(history.samples.map(\.percent), [0])

        var high = BatteryHistory()
        high.record(percent: 140, at: t0)
        XCTAssertEqual(high.samples.map(\.percent), [100])
    }

    func testPruneByRetentionAndCount() {
        var history = BatteryHistory()
        history.record(percent: 90, at: t0)
        history.record(percent: 80, at: t0.addingTimeInterval(BatteryHistory.retention + 1))
        XCTAssertEqual(history.samples.count, 1)
        XCTAssertEqual(history.samples[0].percent, 80)

        var many = BatteryHistory()
        for i in 0..<(BatteryHistory.maxSamples + 20) {
            many.record(percent: 50, at: t0.addingTimeInterval(Double(i) * 1000))
        }
        XCTAssertEqual(many.samples.count, BatteryHistory.maxSamples)
    }

    func testRecentWindow() {
        var history = BatteryHistory()
        history.record(percent: 90, at: t0)
        history.record(percent: 80, at: t0.addingTimeInterval(3600))
        history.record(percent: 70, at: t0.addingTimeInterval(7200))
        let recent = history.recent(now: t0.addingTimeInterval(7200), window: 3600)
        XCTAssertEqual(recent.map(\.percent), [80, 70])
    }

    func testSparklineGeometry() {
        XCTAssertEqual(BatterySparkline.points(values: []), [])
        XCTAssertEqual(BatterySparkline.points(values: [50]), [SparklinePoint(x: 0, y: 0.5)])
        let points = BatterySparkline.points(values: [100, 0, 50])
        XCTAssertEqual(points, [
            SparklinePoint(x: 0, y: 1),
            SparklinePoint(x: 0.5, y: 0),
            SparklinePoint(x: 1, y: 0.5),
        ])
        // Out-of-range values clamp, custom bounds supported.
        XCTAssertEqual(BatterySparkline.points(values: [120, -10], minValue: 0, maxValue: 100), [
            SparklinePoint(x: 0, y: 1),
            SparklinePoint(x: 1, y: 0),
        ])
        XCTAssertEqual(BatterySparkline.points(values: [30, 30], minValue: 30, maxValue: 30), [
            SparklinePoint(x: 0, y: 0.5),
            SparklinePoint(x: 1, y: 0.5),
        ])
    }

    func testDrainEstimateRequiresEnoughData() {
        XCTAssertNil(BatteryDrain.estimate(samples: [], now: t0))
        XCTAssertNil(BatteryDrain.estimate(samples: [BatteryHistorySample(date: t0, percent: 80)], now: t0))
        // Too short a span.
        let short = [
            BatteryHistorySample(date: t0, percent: 80),
            BatteryHistorySample(date: t0.addingTimeInterval(600), percent: 79),
        ]
        XCTAssertNil(BatteryDrain.estimate(samples: short, now: t0.addingTimeInterval(600)))
    }

    func testDrainEstimateIgnoresRechargeAndFlatPeriods() {
        let flat = [
            BatteryHistorySample(date: t0, percent: 80),
            BatteryHistorySample(date: t0.addingTimeInterval(7200), percent: 80),
        ]
        XCTAssertNil(BatteryDrain.estimate(samples: flat, now: t0.addingTimeInterval(7200)))
        let charging = [
            BatteryHistorySample(date: t0, percent: 60),
            BatteryHistorySample(date: t0.addingTimeInterval(7200), percent: 90),
        ]
        XCTAssertNil(BatteryDrain.estimate(samples: charging, now: t0.addingTimeInterval(7200)))
    }

    func testDrainEstimateAndSummary() {
        let samples = [
            BatteryHistorySample(date: t0, percent: 80),
            BatteryHistorySample(date: t0.addingTimeInterval(3600), percent: 76),
            BatteryHistorySample(date: t0.addingTimeInterval(3 * 3600), percent: 68),
        ]
        let now = t0.addingTimeInterval(3 * 3600)
        let estimate = BatteryDrain.estimate(samples: samples, now: now)
        XCTAssertNotNil(estimate)
        XCTAssertEqual(estimate!.percentPerHour, 4.0, accuracy: 0.0001)
        XCTAssertEqual(estimate!.hoursRemaining, 17.0, accuracy: 0.0001)
        XCTAssertEqual(estimate!.span, 3 * 3600)
        XCTAssertEqual(estimate!.sampleCount, 3)
        XCTAssertEqual(BatteryDrain.summary(for: estimate!), "4.0%/h · ~17 h left")
    }

    func testDrainSummaryFormatsMinutes() {
        let estimate = DrainEstimate(percentPerHour: 5, hoursRemaining: 0.5, span: 3600, sampleCount: 2)
        XCTAssertEqual(BatteryDrain.summary(for: estimate), "5.0%/h · ~30 min left")
        let almostEmpty = DrainEstimate(percentPerHour: 10, hoursRemaining: 0.05, span: 3600, sampleCount: 2)
        XCTAssertEqual(BatteryDrain.summary(for: almostEmpty), "10.0%/h · ~3 min left")
        let mixed = DrainEstimate(percentPerHour: 2, hoursRemaining: 2.5, span: 3600, sampleCount: 2)
        XCTAssertEqual(BatteryDrain.summary(for: mixed), "2.0%/h · ~2 h 30 min left")
    }

    func testDrainEstimateIgnoresSamplesOutsideWindow() {
        let samples = [
            BatteryHistorySample(date: t0, percent: 95),
            BatteryHistorySample(date: t0.addingTimeInterval(30 * 3600), percent: 60),
            BatteryHistorySample(date: t0.addingTimeInterval(31 * 3600), percent: 58),
        ]
        let estimate = BatteryDrain.estimate(samples: samples, now: t0.addingTimeInterval(31 * 3600))
        XCTAssertNotNil(estimate)
        XCTAssertEqual(estimate!.sampleCount, 2)
        XCTAssertEqual(estimate!.percentPerHour, 2.0, accuracy: 0.0001)
    }

    func testHistoryCodableRoundTrip() throws {
        var history = BatteryHistory()
        history.record(percent: 81, at: t0)
        history.record(percent: 79, at: t0.addingTimeInterval(3600))
        let data = try JSONEncoder().encode(history)
        let restored = try JSONDecoder().decode(BatteryHistory.self, from: data)
        XCTAssertEqual(restored, history)
    }

    func testSampleDecodeClampsPercent() throws {
        for (raw, expected) in [("999", 100), ("-7", 0), ("42", 42)] {
            let sample = try JSONDecoder().decode(BatteryHistorySample.self, from: Data("{\"date\":0,\"percent\":\(raw)}".utf8))
            XCTAssertEqual(sample.percent, expected)
            XCTAssertEqual(sample.date, Date(timeIntervalSinceReferenceDate: 0))
        }
        let sample = BatteryHistorySample(date: t0, percent: 81)
        XCTAssertEqual(try JSONDecoder().decode(BatteryHistorySample.self, from: JSONEncoder().encode(sample)), sample)
    }

    func testDrainSummaryHandlesInvalidEstimatesWithoutTrapping() {
        let invalid = DrainEstimate(percentPerHour: .nan, hoursRemaining: 5, span: 1800, sampleCount: 2)
        XCTAssertEqual(BatteryDrain.summary(for: invalid), "Drain estimate unavailable")
        let bad = [
            invalid,
            DrainEstimate(percentPerHour: .infinity, hoursRemaining: 5, span: 1800, sampleCount: 2),
            DrainEstimate(percentPerHour: 2, hoursRemaining: .nan, span: 1800, sampleCount: 2),
            DrainEstimate(percentPerHour: 2, hoursRemaining: .infinity, span: 1800, sampleCount: 2),
            DrainEstimate(percentPerHour: -1, hoursRemaining: 5, span: 1800, sampleCount: 2),
            DrainEstimate(percentPerHour: 2, hoursRemaining: -1, span: 1800, sampleCount: 2),
            DrainEstimate(percentPerHour: 2, hoursRemaining: 1e300, span: 1800, sampleCount: 2),
        ]
        for estimate in bad {
            XCTAssertFalse(BatteryDrain.summary(for: estimate).isEmpty)
        }
        XCTAssertEqual(
            BatteryDrain.summary(for: DrainEstimate(percentPerHour: 2, hoursRemaining: 1e300, span: 1800, sampleCount: 2)),
            "2.0%/h · ~100000 h left"
        )
    }

    func testDecodingClampsPercentSortsAndCapsSamples() throws {
        let total = BatteryHistory.maxSamples + 50
        let samples = (0..<total).map { index in
            "{\"date\":\(Double(total - index)),\"percent\":42}"
        }.joined(separator: ",")
        let history = try JSONDecoder().decode(BatteryHistory.self, from: Data("{\"samples\":[\(samples)]}".utf8))
        XCTAssertEqual(history.samples.count, BatteryHistory.maxSamples)
        XCTAssertEqual(history.samples.first?.date, Date(timeIntervalSinceReferenceDate: 51))
        XCTAssertEqual(history.samples.last?.date, Date(timeIntervalSinceReferenceDate: Double(total)))
        XCTAssertEqual(history.samples.first?.percent, 42)
        XCTAssertEqual(history.samples.last?.percent, 42)
    }

    func testHistoryDecodeClampsPercentBeforeSanitizing() throws {
        let json = "{\"samples\":[{\"date\":0,\"percent\":999},{\"date\":1,\"percent\":-7}]}"
        let history = try JSONDecoder().decode(BatteryHistory.self, from: Data(json.utf8))
        XCTAssertEqual(history.samples.map(\.percent), [100, 0])
    }

    func testUpwardJumpOverOnePointIsIgnoredAndRecordsDiscontinuity() {
        var history = BatteryHistory()
        let jump = t0.addingTimeInterval(120)
        history.record(percent: 68, at: t0)
        history.record(percent: 69, at: t0.addingTimeInterval(60))
        history.record(percent: 72, at: jump)
        XCTAssertEqual(history.samples.map(\.percent), [68, 69])
        XCTAssertEqual(history.discontinuityAt, jump)
    }

    func testDischargeSamplesStartAfterDiscontinuity() {
        var history = BatteryHistory()
        history.record(percent: 80, at: t0)
        history.record(percent: 100, at: t0.addingTimeInterval(60))
        history.record(percent: 79, at: t0.addingTimeInterval(7200))
        let discharge = history.dischargeSamples(now: t0.addingTimeInterval(7200), window: 86400)
        XCTAssertEqual(discharge.map(\.percent), [79])
    }

    func testLegacyChargingHistoryIsSanitizedOnDecode() throws {
        let json = "{\"samples\":[{\"date\":0,\"percent\":68},{\"date\":120,\"percent\":100},{\"date\":180,\"percent\":100}]}"
        let history = try JSONDecoder().decode(BatteryHistory.self, from: Data(json.utf8))
        XCTAssertEqual(history.samples.map(\.percent), [68])
        XCTAssertEqual(history.discontinuityAt, Date(timeIntervalSinceReferenceDate: 120))
    }

    func testDiscontinuitySurvivesCodableRoundTrip() throws {
        var history = BatteryHistory()
        let jump = t0.addingTimeInterval(60)
        history.record(percent: 68, at: t0)
        history.record(percent: 100, at: jump)
        let restored = try JSONDecoder().decode(BatteryHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(restored, history)
        XCTAssertEqual(restored.discontinuityAt, jump)
    }

    func testSameValueDoesNotMergeAcrossDiscontinuity() {
        var history = BatteryHistory()
        history.record(percent: 68, at: t0)
        history.record(percent: 100, at: t0.addingTimeInterval(60))
        history.record(percent: 68, at: t0.addingTimeInterval(120))
        XCTAssertEqual(history.samples.map(\.date), [t0, t0.addingTimeInterval(120)])
        XCTAssertEqual(history.discontinuityAt, t0.addingTimeInterval(60))
    }
}
