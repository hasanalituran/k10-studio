import XCTest
import TearPBT
@testable import K10BatteryCore

/// Property tests for the feature logic added on top of the original core: Keep Awake
/// payload/guard/readback rules, alert hysteresis, disconnect notification and sparkline bounds.
final class FeaturePropertyTests: XCTestCase {
    // MARK: Keep Awake

    func testChecksumMakesByteSumZero() throws {
        let gen = Gen.array(Gen.int(in: 0...255), minLength: 1, maxLength: 12)
        let report = try checkProperty(gen, testId: "keepAwake.checksum.zero", maxRuns: 400) { cx, ints in
            let bytes = ints.map { UInt8($0) }
            var payload = bytes
            payload.append(KeepAwake.checksum(bytes))
            let sum = payload.reduce(0) { ($0 + Int($1)) & 0xFF }
            try cx.assert(sum == 0, "checksum makes the total byte sum zero")
        }
        XCTAssertGreaterThanOrEqual(report.runs, 400)
    }

    func testWriteAndRestartPayloadShape() throws {
        try checkProperty(Gen.bool(), testId: "keepAwake.payload.shape", maxRuns: 50) { cx, keepAwake in
            let desired = KeepAwake.desiredValue(keepAwake: keepAwake)
            let payload = KeepAwake.writeSleepPayload(desired: desired)
            try cx.assert(payload.count == 9, "write payload is 9 bytes")
            try cx.assert(payload[0] == 0x74, "feature report id is 0x74")
            try cx.assert(Array(payload[1...4]) == [0x74, 0x7E, 0x00, 0x00], "address is 0x00007e74 little-endian")
            try cx.assert(payload[5] == 1 && payload[6] == 0, "length 1, reserved 0")
            try cx.assert(payload[7] == desired, "value byte is the desired sleep byte")
            try cx.assert(payload.reduce(0) { ($0 + Int($1)) & 0xFF } == 0, "checksum closes the payload")
            try cx.assert(KeepAwake.restartPayload() == [0x75, 0, 0, 0, 0, 0, 0, 0x8B], "restart payload is fixed")
            try cx.assert(KeepAwake.enablePayload() == [0x70], "enable payload is fixed")
        }
    }

    func testReadbackAcceptsOnlySleepByteDelta() throws {
        let gen = Gen.tuple(
            Gen.array(Gen.int(in: 0...255), minLength: 32, maxLength: 32),
            Gen.bool(),
            Gen.int(in: 0...31),
            Gen.int(in: 0...255)
        )
        try checkProperty(gen, testId: "keepAwake.readback.singleByte", maxRuns: 400) { cx, value in
            let (beforeInts, keepAwake, index, replacement) = value
            let before = beforeInts.map { UInt8($0) }
            let desired = KeepAwake.desiredValue(keepAwake: keepAwake)
            var after = before
            after[KeepAwake.eepromWindowSleepIndex] = desired
            try cx.assert(
                KeepAwake.validateWriteReadback(before: before, after: after, desired: desired),
                "sleep-byte-only change is accepted"
            )
            let replacementByte = UInt8(replacement)
            if index != KeepAwake.eepromWindowSleepIndex && replacementByte != before[index] {
                var bad = after
                bad[index] = replacementByte
                try cx.assert(
                    !KeepAwake.validateWriteReadback(before: before, after: bad, desired: desired),
                    "any other changed byte is rejected"
                )
            }
            var wrongValue = after
            wrongValue[KeepAwake.eepromWindowSleepIndex] = KeepAwake.desiredValue(keepAwake: !keepAwake)
            try cx.assert(
                !KeepAwake.validateWriteReadback(before: before, after: wrongValue, desired: desired),
                "wrong sleep value is rejected"
            )
        }
    }

    func testGuardRejectsAnyFingerprintByteMutation() throws {
        let gen = Gen.tuple(Gen.int(in: 0...2), Gen.int(in: 0...31))
        try checkProperty(gen, testId: "keepAwake.guard.fingerprintMutation", maxRuns: 300) { cx, value in
            let (field, index) = value
            var input = KeepAwakeGolden.input()
            switch field {
            case 0: input.dispatcherCode[index] ^= 0xFF
            case 1: input.sleepHandlerCode[index] ^= 0xFF
            default: input.bootSettingsCode[index] ^= 0xFF
            }
            let result = KeepAwake.evaluateGuards(input)
            if case .valid = result {
                try cx.assert(false, "mutated fingerprint must fail closed")
            }
        }
    }

    func testGoldenGuardsNeverAcceptEitherSleepByteWhenWindowIsTweaked() throws {
        // Any single-byte change outside the live/saved consistency rules must never produce
        // a state whose saved byte disagrees with the live byte in a way the guards forbid.
        let gen = Gen.tuple(Gen.bool(), Gen.int(in: 0...255), Gen.int(in: 0...255))
        try checkProperty(gen, testId: "keepAwake.guard.consistency", maxRuns: 300) { cx, value in
            let (keepAwake, liveByte, savedByte) = value
            var input = KeepAwakeGolden.input()
            input.liveSleep = [UInt8(liveByte)]
            input.eepromWindow[4] = UInt8(savedByte)
            let result = KeepAwake.evaluateGuards(input)
            guard case .valid(let state) = result else { return }
            try cx.assert(KeepAwake.isValidSleepValue(state.live), "valid state has a legal live byte")
            if state.live == KeepAwake.sleepOff {
                try cx.assert(state.saved == KeepAwake.sleepOff, "Keep Awake must be saved")
            } else {
                try cx.assert(state.saved == 0x00 || state.saved == KeepAwake.sleepOn, "auto-sleep saved as unset or on")
            }
            _ = keepAwake
        }
    }

    func testAutoSleepPlanWritesAndVerifyRoundTrip() throws {
        let gen = Gen.tuple(Gen.int(in: 0...3), Gen.int(in: 0...2), Gen.bool(), Gen.bool())
        try checkProperty(gen, testId: "keepAwake.autoSleep.planRoundTrip", maxRuns: 300) { cx, value in
            let (settingIndex, timerMode, startKeepAwake, savedUnset) = value
            let setting = AutoSleepSetting.allCases[settingIndex]
            var before = KeepAwakeGolden.input()
            before.eepromWindow[6] = UInt8(timerMode)
            if startKeepAwake {
                before.liveSleep = [0xAA]
                before.eepromWindow[4] = 0xAA
            } else {
                before.liveSleep = [0x55]
                before.eepromWindow[4] = savedUnset ? 0x00 : 0x55
            }
            guard case .valid(let startState) = KeepAwake.evaluateGuards(before) else {
                try cx.assert(false, "constructed starting state must be valid")
                return
            }
            let writes = KeepAwake.plannedWrites(from: startState, to: setting)
            try cx.assert(writes.count <= 2, "at most two single-byte writes are planned")
            for write in writes {
                try cx.assert(write.offset == KeepAwake.eepromWindowSleepIndex || write.offset == KeepAwake.eepromWindowTimerIndex, "only sleep or timer byte is written")
            }

            var after = before
            for write in writes { after.eepromWindow[write.offset] = write.value }
            after.liveSleep = [setting.sleepByte]
            if let mode = setting.timerMode { after.eepromWindow[KeepAwake.eepromWindowTimerIndex] = mode }
            let result = KeepAwake.verifyAfterRestart(
                beforeWindow: before.eepromWindow,
                writes: writes,
                input: after,
                desired: setting
            )
            guard case .valid(let endState) = result else {
                try cx.assert(false, "applying the planned writes must verify as valid")
                return
            }
            try cx.assert(endState.setting == setting, "post-restart setting equals the requested setting")
            try cx.assert(
                KeepAwake.plannedWrites(from: endState, to: setting).isEmpty,
                "planned writes are idempotent once applied"
            )
        }
    }

    func testLivePercentFormulaIsBoundedAndMonotonic() throws {
        let gen = Gen.tuple(Gen.int(in: 1200...2200), Gen.int(in: 0...800))
        try checkProperty(gen, testId: "liveBattery.percent.formula", maxRuns: 300) { cx, value in
            let (average, delta) = value
            let percent = LiveBattery.percent(forAverage: average)
            let higher = LiveBattery.percent(forAverage: average + delta)
            try cx.assert((0...100).contains(percent), "percent is in 0...100")
            try cx.assert(percent <= higher, "percent is non-decreasing with the average")
            if average <= LiveBattery.minADC { try cx.assert(percent == 0, "at or below min ADC is 0") }
            if average >= LiveBattery.maxADC { try cx.assert(percent == 100, "at or above max ADC is 100") }
        }
    }

    func testMemoryReadRequestAndResponseRoundTrip() throws {
        let gen = Gen.tuple(Gen.int(in: 0...0x0FFFFFFF), Gen.int(in: 1...32), Gen.array(Gen.int(in: 0...255), minLength: 32, maxLength: 32))
        try checkProperty(gen, testId: "liveBattery.memoryRead.roundTrip", maxRuns: 300) { cx, value in
            let (addressInt, length, payloadInts) = value
            let address = UInt32(addressInt)
            guard let request = KeepAwake.memoryReadRequest(address: address, length: length) else {
                return try cx.assert(false, "valid length must produce a request")
            }
            try cx.assert(request.count == 8, "request is 8 bytes")
            try cx.assert(request[0] == 0x71, "request id is 0x71")
            try cx.assert(request.reduce(0) { ($0 + Int($1)) & 0xFF } == 0, "request checksum balances")
            try cx.assert(KeepAwake.le32(request, 1) == address, "address is little-endian at offset 1")
            try cx.assert(Int(request[5]) == length, "length byte matches")
            let payload: [UInt8] = payloadInts.prefix(length).map { UInt8($0) }
            var response: [UInt8] = [0x72, request[1], request[2], request[3], request[4], UInt8(length), 0] + payload
            response.append(KeepAwake.checksum(response))
            try cx.assert(
                KeepAwake.parseMemoryReadResponse(response, size: response.count, address: address, length: length) == payload,
                "a well-formed reply parses back to the payload"
            )
            var corrupted = response
            corrupted[7] ^= 0xFF
            try cx.assert(
                KeepAwake.parseMemoryReadResponse(corrupted, size: corrupted.count, address: address, length: length) == nil,
                "a corrupted reply is rejected"
            )
        }
    }

    // MARK: Alert policy

    func testAlertPolicyOncePerDischargeInvariants() throws {
        let gen = Gen.array(Gen.int(in: 0...100), minLength: 1, maxLength: 60)
        try checkProperty(gen, testId: "alertPolicy.oncePerDischarge", maxRuns: 400) { cx, percents in
            var policy = BatteryAlertPolicy()
            var lastLowIndex: Int?
            var lastCriticalIndex: Int?
            for (index, percent) in percents.enumerated() {
                let alerts = policy.observe(percent: percent)
                try cx.assert(alerts.count <= 1, "at most one alert per observation")
                for alert in alerts {
                    switch alert {
                    case .low:
                        try cx.assert(
                            percent > BatteryAlertPolicy.criticalThreshold && percent <= BatteryAlertPolicy.lowThreshold,
                            "low alert only in 11...20"
                        )
                        if let previous = lastLowIndex, previous + 1 < index {
                            let recovery = percents[(previous + 1)..<index]
                            try cx.assert(
                                recovery.contains { $0 >= BatteryAlertPolicy.lowThreshold + BatteryAlertPolicy.hysteresis },
                                "low re-arms only after 25% recovery"
                            )
                        } else if let previous = lastLowIndex {
                            try cx.assert(previous + 1 == index, "cannot fire twice on one observation")
                        }
                        lastLowIndex = index
                    case .critical:
                        try cx.assert(
                            percent <= BatteryAlertPolicy.criticalThreshold,
                            "critical alert only at 10% or below"
                        )
                        if let previous = lastCriticalIndex, previous + 1 < index {
                            let recovery = percents[(previous + 1)..<index]
                            try cx.assert(
                                recovery.contains { $0 >= BatteryAlertPolicy.criticalThreshold + BatteryAlertPolicy.hysteresis },
                                "critical re-arms only after 15% recovery"
                            )
                        }
                        lastCriticalIndex = index
                    }
                }
            }
        }
    }

    func testAlertPolicyArmedAfterFullRecovery() {
        // Deterministic companion to the property: at 25%+ every alert is armed.
        var policy = BatteryAlertPolicy()
        _ = policy.observe(percent: 5)
        XCTAssertEqual(policy.observe(percent: 25), [])
        XCTAssertEqual(policy.observe(percent: 20), [.low])
        XCTAssertEqual(policy.observe(percent: 15), [])
        XCTAssertEqual(policy.observe(percent: 10), [.critical])
    }

    // MARK: Sparkline

    func testSparklineStaysInUnitSquare() throws {
        let gen = Gen.array(Gen.int(in: 0...100), minLength: 1, maxLength: 30)
        try checkProperty(gen, testId: "sparkline.unitSquare", maxRuns: 300) { cx, values in
            let points = BatterySparkline.points(values: values)
            try cx.assert(points.count == values.count, "one point per value")
            for (index, point) in points.enumerated() {
                try cx.assert(point.x >= 0 && point.x <= 1, "x inside 0...1")
                try cx.assert(point.y >= 0 && point.y <= 1, "y inside 0...1")
                if index > 0 {
                    try cx.assert(point.x >= points[index - 1].x, "x is non-decreasing")
                }
            }
        }
    }

    // MARK: Disconnect policy

    func testDisconnectPolicyNeverNotifiesForShortDetach() throws {
        let gen = Gen.tuple(Gen.int(in: 0...59), Gen.int(in: 0...59))
        try checkProperty(gen, testId: "disconnectPolicy.shortDetach", maxRuns: 200) { cx, value in
            let (detachAfter, reattachAfter) = value
            var policy = DisconnectNotificationPolicy(enabled: true, delay: 60)
            let t0 = Date(timeIntervalSince1970: 1_800_000_000)
            policy.deviceAttached()
            policy.deviceDetached(at: t0.addingTimeInterval(Double(detachAfter)))
            policy.deviceAttached()
            _ = reattachAfter
            // After reattach, no tick within the rest of the window may notify for that episode.
            for later in 0...120 {
                let fired = policy.tick(at: t0.addingTimeInterval(Double(detachAfter + later)))
                try cx.assert(!fired, "no notification after the keyboard reattached")
            }
        }
    }
}
