import XCTest
import CoreFoundation
import TearPBT
@testable import K10BatteryCore

/// Property-based tests written with tear's Swift engine (`TearPBT`).
/// Each property runs the pinned examples, random cases and shrinking; failures print a
/// `PBT_REPLAY=tpbt2_…` token that reproduces the minimal counterexample.
final class TearPropertyTests: XCTestCase {
    // MARK: - BatteryReportParser

    func testParserGetReportMatchesContract() throws {
        let report = try checkProperty(
            Gen.array(Gen.int(in: 0...255), maxLength: 12),
            testId: "parser.getReport.contract",
            maxRuns: 500
        ) { cx, ints in
            let bytes = ints.map { UInt8($0) }
            guard let parsed = BatteryReportParser.parseGetReport(bytes) else { return }
            try cx.assert((0...100).contains(parsed), "parseGetReport result is in 0...100")
            let viaReportID = bytes.count >= 2 && bytes[0] == 0x03 && Int(bytes[1]) == parsed
            let viaBare = bytes.count == 1 && bytes[0] != 0x03 && Int(bytes[0]) == parsed
            try cx.assert(viaReportID || viaBare, "parseGetReport result comes from a report-shaped buffer")
        }
        XCTAssertGreaterThanOrEqual(report.runs, 500, "tear should have executed the requested random runs")
    }

    func testParserGetReportRoundTripsAnyPercentWithArbitrarySuffix() throws {
        let gen = Gen.tuple(
            Gen.int(in: 0...100),
            Gen.array(Gen.int(in: 0...255), maxLength: 8)
        )
        let report = try checkProperty(gen, testId: "parser.getReport.roundtrip", maxRuns: 500) { cx, value in
            let (percent, suffix) = value
            let bytes: [UInt8] = [0x03, UInt8(percent)] + suffix.map { UInt8($0) }
            try cx.assert(
                BatteryReportParser.parseGetReport(bytes) == percent,
                "reported percent parses back exactly"
            )
        }
        XCTAssertGreaterThanOrEqual(report.runs, 500)
    }

    func testParserGetReportSingleBareByte() throws {
        try checkProperty(Gen.int(in: 0...100), testId: "parser.getReport.bare", maxRuns: 200) { cx, percent in
            // A lone 0x03 is treated as a report-ID prefix without a value, never as 3%.
            let expected: Int? = percent == 3 ? nil : percent
            try cx.assert(
                BatteryReportParser.parseGetReport([UInt8(percent)]) == expected,
                "bare single byte parses unless it is the report ID"
            )
        }
    }

    func testParserRejectsValuesAboveHundred() throws {
        let gen = Gen.tuple(Gen.int(in: 101...255), Gen.bool())
        try checkProperty(gen, testId: "parser.getReport.rejects", maxRuns: 200) { cx, value in
            let (value, bare) = value
            let bytes: [UInt8] = bare ? [UInt8(value)] : [0x03, UInt8(value)]
            try cx.assert(BatteryReportParser.parseGetReport(bytes) == nil, "values above 100 are rejected")
        }
    }

    func testInputReportParserOnlyAcceptsBatteryReportID() throws {
        let gen = Gen.tuple(
            Gen.int(in: 0...300),
            Gen.array(Gen.int(in: 0...255), minLength: 1, maxLength: 3)
        )
        try checkProperty(gen, testId: "parser.inputReport.contract", maxRuns: 400) { cx, value in
            let (rawID, ints) = value
            let reportID = UInt32(rawID)
            let bytes = ints.map { UInt8($0) }
            let parsed = BatteryReportParser.parseInputReport(reportID: reportID, bytes)
            if reportID != 3 {
                try cx.assert(parsed == nil, "non-battery report IDs are ignored")
            } else if let parsed {
                try cx.assert((0...100).contains(parsed), "battery input report parses to 0...100")
            }
        }
    }

    func testRefreshAckMatchesB1_30_01Only() throws {
        let gen = Gen.tuple(Gen.int(in: 0...400), Gen.array(Gen.int(in: 0...255), maxLength: 5))
        try checkProperty(gen, testId: "parser.ack.contract", maxRuns: 500) { cx, value in
            let (rawID, ints) = value
            let reportID = UInt32(rawID)
            let bytes = ints.map { UInt8($0) }
            let expected = reportID == 0xB1 && bytes.count >= 3 && bytes[1] == 0x30 && bytes[2] == 0x01
            try cx.assert(
                BatteryReportParser.isRefreshAck(reportID: reportID, bytes) == expected,
                "ack requires report ID 0xB1 and bytes 0x30 0x01"
            )
        }
    }

    // MARK: - PowerSourceDetails

    func testPowerSourceAlwaysClampsAndKeepsRequiredKeys() throws {
        try checkProperty(Gen.int(in: -2000...2000), testId: "powerSource.contract", maxRuns: 400) { cx, percent in
            let details = PowerSourceDetails.make(percent: percent, serial: "DC:2C:26:D1:3C:D6")
            try cx.assert(
                details["Current Capacity"] as? Int == min(100, max(0, percent)),
                "capacity is clamped to 0...100"
            )
            try cx.assert(details["Name"] as? String == "Keychron K10", "name is fixed")
            try cx.assert(details["Max Capacity"] as? Int == 100, "max capacity is 100")
            try cx.assert(
                CFGetTypeID(details["Is Charging"] as AnyObject) == CFBooleanGetTypeID(),
                "Is Charging is a CFBoolean"
            )
            try cx.assert(
                CFGetTypeID(details["Is Present"] as AnyObject) == CFBooleanGetTypeID(),
                "Is Present is a CFBoolean"
            )
        }
    }

    // MARK: - BatteryPresentation

    private struct SnapInput: Sendable {
        let permissionGranted: Bool
        let connected: Bool
        let verified: Bool
        let isRefreshing: Bool
        let failure: Bool
        let percent: Int?
        let hasUpdatedAt: Bool
        let ageSeconds: Int
    }

    private let snapInputGen = Gen.record { d in
        SnapInput(
            permissionGranted: try d.draw(Gen.bool()),
            connected: try d.draw(Gen.bool()),
            verified: try d.draw(Gen.bool()),
            isRefreshing: try d.draw(Gen.bool()),
            failure: try d.draw(Gen.bool()),
            percent: try d.draw(Gen.option(Gen.int(in: -5...105))),
            hasUpdatedAt: try d.draw(Gen.bool()),
            ageSeconds: try d.draw(Gen.int(in: -30...300_000))
        )
    }

    func testPresentationInvariantsForAllSnapshotCombinations() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try checkProperty(snapInputGen, testId: "presentation.invariants", maxRuns: 800) { cx, input in
            let snapshot = BatterySnapshot(
                permissionGranted: input.permissionGranted,
                connected: input.connected,
                percent: input.percent,
                updatedAt: input.hasUpdatedAt ? now.addingTimeInterval(-Double(input.ageSeconds)) : nil,
                verified: input.verified,
                isRefreshing: input.isRefreshing,
                failure: input.failure
            )
            let menu = BatteryPresentation.menu(snapshot, now: now)

            try cx.assert(!menu.title.isEmpty, "title is never empty")
            try cx.assert(!menu.statusLine.isEmpty, "status line is never empty")

            if !input.permissionGranted {
                try cx.assert(menu.title == "—", "permission missing title is —")
                try cx.assert(menu.isDimmed && !menu.isLow, "permission missing is dimmed, never low")
                try cx.assert(menu.statusLine == "Input Monitoring needed", "permission status line")
                try cx.assert(menu.detailLine == nil && menu.note == nil, "permission state has no detail or note")
                return
            }

            if !input.connected {
                try cx.assert(menu.statusLine == "Keychron K10 — not connected", "disconnected status line")
                try cx.assert(menu.isDimmed && !menu.isLow, "disconnected is dimmed, never low")
                try cx.assert(menu.note == nil, "disconnected never shows a note (silent pending reconnect)")
                try cx.assert(menu.caveat == nil, "disconnected has no voltage caveat")
                return
            }

            if input.verified, let percent = input.percent, input.percent != nil, let _ = snapshot.updatedAt {
                try cx.assert(menu.title == "\(percent)%", "verified title is percent")
                try cx.assert(menu.isLow == (percent <= 20), "low only at 20% or below")
                try cx.assert(!menu.isDimmed, "verified connected value is not dimmed")
                try cx.assert(menu.statusLine == "Keychron K10 — \(percent)%", "verified status line")
                try cx.assert(menu.detailLine?.hasPrefix("Updated: ") == true, "verified menu shows Updated detail line")
                try cx.assert(menu.caveat == "Voltage-based estimate — reads high while charging", "verified menu shows voltage estimate caveat")
                if input.isRefreshing {
                    try cx.assert(menu.note == nil, "refreshing shows no note")
                } else if input.failure {
                    try cx.assert(menu.note == "Couldn't refresh — try Refresh Now", "failure note")
                } else {
                    try cx.assert(menu.note == nil, "idle verified value has no note")
                }
            } else {
                try cx.assert(menu.isDimmed && !menu.isLow, "unverified value is dimmed, never low")
                if input.isRefreshing {
                    try cx.assert(menu.note == nil, "refreshing unverified value has no extra note")
                }
            }

            if menu.isLow {
                try cx.assert(input.connected && input.verified, "isLow implies connected and verified")
            }
        }
    }

    // MARK: - RefreshStateMachine

    private enum SMEvent: Sendable {
        case attach
        case detach
        case activity
        case manual
        case idle
        case auto
        case ack
        case commandFailed
        case readSucceeded(Int)
        case readFailed
        case liveSucceeded(Int)
        case liveFailed
        case tick(Int)
        case quit

        var isReadSucceeded: Bool {
            if case .readSucceeded = self { return true }
            if case .liveSucceeded = self { return true }
            return false
        }

        var isLiveRequest: Bool {
            switch self {
            case .manual, .idle, .auto, .attach: return true
            default: return false
            }
        }

        var isQuit: Bool {
            if case .quit = self { return true }
            return false
        }
    }

    private let smEventGen: Gen<SMEvent> = Gen.oneOf([
        Gen.constant(.attach),
        Gen.constant(.detach),
        Gen.constant(.activity),
        Gen.constant(.manual),
        Gen.constant(.idle),
        Gen.constant(.auto),
        Gen.constant(.ack),
        Gen.constant(.commandFailed),
        Gen.int(in: -10...140).map { SMEvent.readSucceeded($0) },
        Gen.constant(.readFailed),
        Gen.int(in: -10...140).map { SMEvent.liveSucceeded($0) },
        Gen.constant(.liveFailed),
        Gen.int(in: 0...40).map { SMEvent.tick($0) },
        Gen.constant(.quit),
    ])

    func testStateMachineInvariantsUnderRandomEventSequences() throws {
        let sequenceGen = Gen.array(smEventGen, minLength: 1, maxLength: 45)
        let report = try checkProperty(sequenceGen, testId: "stateMachine.invariants", maxRuns: 400) { cx, events in
            let t0 = Date(timeIntervalSince1970: 1_800_000_000)
            var now = t0
            var machine = RefreshStateMachine(now: t0)

            for (step, event) in events.enumerated() {
                let pre = machine
                let effects: [RefreshEffect]
                switch event {
                case .attach:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.deviceAttached(at: now)
                case .detach:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.deviceDetached(at: now)
                case .activity:
                    now = now.addingTimeInterval(0.25)
                    machine.noteActivity(at: now)
                    effects = []
                case .manual:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.requestRefresh(.manual, at: now)
                case .idle:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.requestRefresh(.idle, at: now)
                case .auto:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.requestRefresh(.auto, at: now)
                case .ack:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.refreshAckReceived(at: now)
                case .commandFailed:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.refreshCommandFailed(at: now)
                case .readSucceeded(let percent):
                    now = now.addingTimeInterval(0.25)
                    effects = machine.batteryReadSucceeded(percent, at: now)
                case .readFailed:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.batteryReadFailed(at: now)
                case .liveSucceeded(let percent):
                    now = now.addingTimeInterval(0.25)
                    effects = machine.liveReadSucceeded(percent, at: now)
                case .liveFailed:
                    now = now.addingTimeInterval(0.25)
                    effects = machine.liveReadFailed(at: now)
                case .tick(let delta):
                    now = now.addingTimeInterval(Double(delta))
                    effects = machine.tick(at: now)
                case .quit:
                    effects = machine.quit()
                }

                let label = "step \(step) after \(event)"

                try cx.assert(effects.count <= 2, "at most two effects per event — \(label)")
                for effect in effects {
                    switch effect {
                    case .readLiveBattery:
                        try cx.assert(machine.connected, "live read requires a connected device — \(label)")
                        try cx.assert(pre.phase == .idle, "live read starts from idle — \(label)")
                        try cx.assert(event.isLiveRequest, "live read only from a refresh request or attach — \(label)")
                        guard case .awaitingLiveRead = machine.phase else {
                            return try cx.assert(false, "live read leaves phase awaitingLiveRead — \(label)")
                        }
                    case .sendRefreshCommand:
                        try cx.assert(pre.connected, "send requires a connected device — \(label)")
                        guard case .awaitingLiveRead(_, .refreshCommand) = pre.phase else {
                            return try cx.assert(false, "send only from a refreshCommand live-read fallback — \(label)")
                        }
                        if case .liveFailed = event {
                            // Live read failed: fallback to the verified B2 30 refresh.
                        } else if case .tick = event {
                            // Live read timed out: fallback to the verified B2 30 refresh.
                        } else {
                            try cx.assert(false, "send only after a live-read failure or timeout — \(label)")
                        }
                        guard case .awaitingAck = machine.phase else {
                            return try cx.assert(false, "send moves to awaitingAck — \(label)")
                        }
                    case .readBattery:
                        try cx.assert(machine.connected, "read requires a connected device — \(label)")
                        guard case .awaitingRead = machine.phase else {
                            return try cx.assert(false, "read leaves phase awaitingRead — \(label)")
                        }
                    case .publishPowerSource(let percent):
                        try cx.assert(event.isReadSucceeded, "publish only follows a read success — \(label)")
                        try cx.assert(percent == machine.percent, "published percent matches state — \(label)")
                        try cx.assert((0...100).contains(percent), "published percent is valid — \(label)")
                        try cx.assert(machine.verified, "published value is verified — \(label)")
                    case .withdrawPowerSource:
                        let wasQuit = event.isQuit
                        try cx.assert(wasQuit || !machine.connected, "withdraw only when quit or detached — \(label)")
                    }
                }

                if case .readSucceeded(let raw) = event {
                    if case .awaitingRead = pre.phase {
                        try cx.assert(
                            machine.percent == min(100, max(0, raw)),
                            "read success clamps to 0...100 — \(label)"
                        )
                    } else {
                        try cx.assert(effects.isEmpty, "stray read success has no effects — \(label)")
                        try cx.assert(machine.percent == pre.percent, "stray read success does not change percent — \(label)")
                        try cx.assert(machine.verified == pre.verified, "stray read success does not verify — \(label)")
                    }
                }
                if case .liveSucceeded(let raw) = event {
                    if case .awaitingLiveRead = pre.phase {
                        try cx.assert(
                            machine.percent == min(100, max(0, raw)),
                            "live success clamps to 0...100 — \(label)"
                        )
                    } else {
                        try cx.assert(effects.isEmpty, "stray live success has no effects — \(label)")
                        try cx.assert(machine.percent == pre.percent, "stray live success does not change percent — \(label)")
                        try cx.assert(machine.verified == pre.verified, "stray live success does not verify — \(label)")
                    }
                }
                if case .liveFailed = event {
                    switch pre.phase {
                    case .awaitingLiveRead(_, .none):
                        try cx.assert(effects.isEmpty, "auto live failure has no effects — \(label)")
                        try cx.assert(machine.phase == .idle, "auto live failure returns to idle — \(label)")
                        try cx.assert(!machine.failure, "auto live failure is not a failure — \(label)")
                    case .awaitingLiveRead:
                        try cx.assert(!effects.isEmpty, "live failure in live phase must fall back or time out — \(label)")
                    default:
                        try cx.assert(effects.isEmpty, "stray live failure has no effects — \(label)")
                        try cx.assert(machine.phase == pre.phase, "stray live failure keeps the phase — \(label)")
                    }
                }
                // Ticks may only trigger a fallback (already in awaitingLiveRead), never a fresh refresh.
                if case .tick = event, case .sendRefreshCommand = effects.first {
                    if case .awaitingLiveRead = pre.phase {} else {
                        try cx.assert(false, "tick must never start a refresh from idle — \(label)")
                    }
                }

                // State invariants after every step.
                if let percent = machine.percent {
                    try cx.assert((0...100).contains(percent), "percent stays in 0...100 — \(label)")
                }
                if machine.verified {
                    try cx.assert(machine.connected, "verified implies connected — \(label)")
                    try cx.assert(machine.percent != nil && machine.updatedAt != nil, "verified has value and timestamp — \(label)")
                }
                if machine.lastRefreshAt != nil {
                    try cx.assert(machine.updatedAt != nil, "lastRefreshAt implies updatedAt — \(label)")
                }
                if case .awaitingRead(_, let attemptsLeft) = machine.phase {
                    try cx.assert((1...pre.config.readRetryLimit).contains(attemptsLeft), "retry count in range — \(label)")
                }
                if case .pendingReconnect = machine.phase {
                    try cx.assert(!machine.connected, "pendingReconnect implies disconnected — \(label)")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(report.runs, 400)
    }

    // MARK: - IdleRefreshGate

    func testIdleRefreshGateOnlyTriggersAfterIdleThresholdWhilePresent() throws {
        struct Step: Sendable {
            let idle: Int?
            let away: Bool
        }
        let stepGen = Gen.record { d in
            Step(
                idle: try d.draw(Gen.option(Gen.int(in: 0...400))),
                away: try d.draw(Gen.bool())
            )
        }
        let sequenceGen = Gen.array(stepGen, minLength: 1, maxLength: 25)
        try checkProperty(sequenceGen, testId: "idleRefreshGate.invariants", maxRuns: 400) { cx, steps in
            let threshold = 300
            var gate = IdleRefreshGate(idleThreshold: TimeInterval(threshold))
            for (index, step) in steps.enumerated() {
                let before = gate
                let triggered = gate.update(systemIdle: step.idle.map(Double.init), away: step.away)
                let label = "step \(index)"
                if triggered {
                    try cx.assert(!step.away, "never triggers while away — \(label)")
                    try cx.assert((step.idle ?? 0) >= threshold, "trigger only at or after threshold — \(label)")
                    try cx.assert(!before.didAttempt, "trigger only once per idle period — \(label)")
                    gate.markAttempted()
                }
                if step.away || step.idle == nil || (step.idle ?? 0) < threshold {
                    try cx.assert(!triggered, "no trigger when away, unknown or below threshold — \(label)")
                    try cx.assert(!gate.didAttempt, "gate resets when away/unknown/below threshold — \(label)")
                }
            }
        }
    }
}
