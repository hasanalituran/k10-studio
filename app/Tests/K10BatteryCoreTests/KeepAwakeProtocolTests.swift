import XCTest
@testable import K10BatteryCore

final class KeepAwakeProtocolTests: XCTestCase {
    // MARK: Golden snapshot

    func testGoldenLiveSnapshotIsValid() {
        let result = KeepAwake.evaluateGuards(KeepAwakeGolden.input())
        guard case .valid(let state) = result else {
            return XCTFail("expected valid golden snapshot, got \(result)")
        }
        XCTAssertEqual(state.live, 0x55)
        XCTAssertEqual(state.saved, 0x00)
        XCTAssertEqual(state.timerMode, 0)
        XCTAssertEqual(state.appObjectAddress, 0x20C86C)
        XCTAssertEqual(state.maintenanceObjectAddress, 0x20CB1C)
        XCTAssertTrue(state.autoSleepEnabled)
        XCTAssertFalse(state.keepAwake)
        XCTAssertEqual(state.timerMinutes, 10)
    }

    func testVersionGuard() {
        var input = KeepAwakeGolden.input()
        input.versionReply[0] ^= 1
        XCTAssertEqual(KeepAwake.evaluateGuards(input), .invalid(.versionMismatch))

        var k2Version = KeepAwakeGolden.input()
        k2Version.versionReply = [0xB1, 0x25, 0x08, 0x0A, 0xC0, 0x03] + Array("20210820".utf8)
        XCTAssertEqual(KeepAwake.evaluateGuards(k2Version), .invalid(.versionMismatch))

        var short = KeepAwakeGolden.input()
        short.versionReply = Array(KeepAwake.expectedVersionReply.prefix(13))
        XCTAssertEqual(KeepAwake.evaluateGuards(short), .invalid(.versionMismatch))
    }

    func testVersionReplyWithTrailingGarbageIsAcceptedWhenPrefixMatches() {
        var input = KeepAwakeGolden.input()
        input.versionReply = KeepAwake.expectedVersionReply + [UInt8](repeating: 0xEE, count: 28)
        guard case .valid = KeepAwake.evaluateGuards(input) else {
            return XCTFail("only the 14-byte prefix should matter")
        }
    }

    // MARK: Code fingerprints

    func testCodeFingerprintGuards() {
        var dispatcher = KeepAwakeGolden.input()
        dispatcher.dispatcherCode[31] ^= 0x01
        XCTAssertEqual(KeepAwake.evaluateGuards(dispatcher), .invalid(.dispatcherMismatch))

        var sleepHandler = KeepAwakeGolden.input()
        sleepHandler.sleepHandlerCode[15] ^= 0x80
        XCTAssertEqual(KeepAwake.evaluateGuards(sleepHandler), .invalid(.sleepHandlerMismatch))

        var boot = KeepAwakeGolden.input()
        boot.bootSettingsCode[0] ^= 0x01
        XCTAssertEqual(KeepAwake.evaluateGuards(boot), .invalid(.bootSettingsMismatch))

        var truncated = KeepAwakeGolden.input()
        truncated.sleepHandlerCode = Array(KeepAwake.sleepHandlerFingerprint.prefix(31))
        XCTAssertEqual(KeepAwake.evaluateGuards(truncated), .invalid(.sleepHandlerMismatch))
    }

    // MARK: Storage layout guards

    func testConfigGuard() {
        var shifted = KeepAwakeGolden.input()
        shifted.config = [0x21, 0x07, 0x02, 0x0E]
        XCTAssertEqual(KeepAwake.evaluateGuards(shifted), .invalid(.configMismatch))

        var short = KeepAwakeGolden.input()
        short.config = [0x11, 0x07, 0x02]
        XCTAssertEqual(KeepAwake.evaluateGuards(short), .invalid(.configMismatch))
    }

    func testStorageMapGuardRejectsK2Layout() {
        // K2 firmware uses a 0x1ff-byte region; the K10 build must require 0xff.
        var k2 = KeepAwakeGolden.input()
        k2.storageMap = [0x40, 0x00, 0x7E, 0x00, 0x00, 0xFF, 0x01, 0x00, 0x00]
        XCTAssertEqual(KeepAwake.evaluateGuards(k2), .invalid(.storageMapMismatch))

        var wrongBase = KeepAwakeGolden.input()
        wrongBase.storageMap = [0x40, 0x01, 0x7E, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00]
        XCTAssertEqual(KeepAwake.evaluateGuards(wrongBase), .invalid(.storageMapMismatch))
    }

    func testSelectorAndCallbacksGuards() {
        var selector = KeepAwakeGolden.input()
        selector.selector = [0xA1]
        XCTAssertEqual(KeepAwake.evaluateGuards(selector), .invalid(.selectorMismatch))

        var callbacks = KeepAwakeGolden.input()
        callbacks.callbacks[23] = 1
        XCTAssertEqual(KeepAwake.evaluateGuards(callbacks), .invalid(.callbacksMismatch))

        var shortCallbacks = KeepAwakeGolden.input()
        shortCallbacks.callbacks = [UInt8](repeating: 0, count: 23)
        XCTAssertEqual(KeepAwake.evaluateGuards(shortCallbacks), .invalid(.callbacksMismatch))
    }

    // MARK: Maintenance object guards

    func testSingletonPointerGuard() {
        for pointer: UInt32 in [0x20AFFC, 0x20FFE4, 0x20CB1D, 0x210000] {
            var input = KeepAwakeGolden.input()
            input.singletonPointer = le32(pointer)
            XCTAssertEqual(KeepAwake.evaluateGuards(input), .invalid(.singletonPointerOutOfRange), "0x\(String(pointer, radix: 16))")
        }
        // Top of the heap range is still valid: 0x210000 - 32 = 0x20ffe0.
        var top = KeepAwakeGolden.input()
        top.singletonPointer = le32(0x20FFE0)
        guard case .valid(let state) = KeepAwake.evaluateGuards(top) else {
            return XCTFail("0x20ffe0 should be an allowed maintenance pointer")
        }
        XCTAssertEqual(state.maintenanceObjectAddress, 0x20FFE0)
    }

    func testMaintenanceObjectMismatches() {
        var vtable = KeepAwakeGolden.input()
        vtable.maintenanceObject[0] ^= 1
        XCTAssertEqual(KeepAwake.evaluateGuards(vtable), .invalid(.maintenanceObjectMismatch))

        var featureID = KeepAwakeGolden.input()
        featureID.maintenanceObject[9] = 0x76
        XCTAssertEqual(KeepAwake.evaluateGuards(featureID), .invalid(.maintenanceObjectMismatch))

        var nonzero12 = KeepAwakeGolden.input()
        nonzero12.maintenanceObject[12] = 1
        XCTAssertEqual(KeepAwake.evaluateGuards(nonzero12), .invalid(.maintenanceObjectMismatch))

        var nonzero16 = KeepAwakeGolden.input()
        nonzero16.maintenanceObject[16] = 1
        XCTAssertEqual(KeepAwake.evaluateGuards(nonzero16), .invalid(.maintenanceObjectMismatch))

        var wrong20 = KeepAwakeGolden.input()
        wrong20.maintenanceObject[20] = 11
        XCTAssertEqual(KeepAwake.evaluateGuards(wrong20), .invalid(.maintenanceObjectMismatch))

        var wrong21 = KeepAwakeGolden.input()
        wrong21.maintenanceObject[21] = 1
        XCTAssertEqual(KeepAwake.evaluateGuards(wrong21), .invalid(.maintenanceObjectMismatch))

        var busy = KeepAwakeGolden.input()
        busy.maintenanceObject[30] = 1
        XCTAssertEqual(KeepAwake.evaluateGuards(busy), .invalid(.maintenanceBusy))

        var short = KeepAwakeGolden.input()
        short.maintenanceObject = Array(KeepAwakeGolden.maintenanceObject.prefix(31))
        XCTAssertEqual(KeepAwake.evaluateGuards(short), .invalid(.maintenanceObjectMismatch))
    }

    func testMaintenanceVtableGuard() {
        var input = KeepAwakeGolden.input()
        input.maintenanceVtable[27] ^= 1
        XCTAssertEqual(KeepAwake.evaluateGuards(input), .invalid(.maintenanceVtableMismatch))
        var short = KeepAwakeGolden.input()
        short.maintenanceVtable = Array(KeepAwake.vtableFingerprint.prefix(24))
        XCTAssertEqual(KeepAwake.evaluateGuards(short), .invalid(.maintenanceVtableMismatch))
    }

    // MARK: App-state object guards

    func testAppObjectPointerGuard() {
        for pointer: UInt32 in [0x20A000, 0x20C86D, 0x20FE9A, 0x20FF9C, 0x210000] {
            var input = KeepAwakeGolden.input()
            input.appObjectPointer = le32(pointer)
            XCTAssertEqual(KeepAwake.evaluateGuards(input), .invalid(.appObjectPointerOutOfRange), "0x\(String(pointer, radix: 16))")
        }
        // 0x210000 - 0x168 = 0x20fe98 is the highest allowed app object address.
        var top = KeepAwakeGolden.input()
        top.appObjectPointer = le32(0x20FE98)
        guard case .valid(let state) = KeepAwake.evaluateGuards(top) else {
            return XCTFail("0x20fe98 should be an allowed app object pointer")
        }
        XCTAssertEqual(state.appObjectAddress, 0x20FE98)
    }

    func testAppObjectVtableGuard() {
        var input = KeepAwakeGolden.input()
        input.appObject[0] = 0xF8
        input.appObject[1] = 0x8B
        // The constructor vtable 0x208bf8 is not the live runtime vtable (0x208d5c).
        XCTAssertEqual(KeepAwake.evaluateGuards(input), .invalid(.appObjectVtableMismatch))

        var short = KeepAwakeGolden.input()
        short.appObject = [0x5C, 0x8D, 0x20]
        XCTAssertEqual(KeepAwake.evaluateGuards(short), .invalid(.appObjectVtableMismatch))
    }

    // MARK: Sleep value guards

    func testLiveSleepValueGuard() {
        for value: UInt8 in [0x00, 0x01, 0x54, 0x56, 0xAB, 0xFF] {
            var input = KeepAwakeGolden.input()
            input.liveSleep = [value]
            XCTAssertEqual(KeepAwake.evaluateGuards(input), .invalid(.liveSleepInvalid))
        }
        var empty = KeepAwakeGolden.input()
        empty.liveSleep = []
        XCTAssertEqual(KeepAwake.evaluateGuards(empty), .invalid(.liveSleepInvalid))
    }

    func testEEPROMWindowGuards() {
        var badSaved = KeepAwakeGolden.input()
        badSaved.eepromWindow[4] = 0x77
        XCTAssertEqual(KeepAwake.evaluateGuards(badSaved), .invalid(.eepromWindowInvalid))

        var short = KeepAwakeGolden.input()
        short.eepromWindow = Array(KeepAwakeGolden.eepromWindow.prefix(31))
        XCTAssertEqual(KeepAwake.evaluateGuards(short), .invalid(.eepromWindowInvalid))

        // live 0x55 with saved 0xaa is inconsistent.
        var onLiveOffSaved = KeepAwakeGolden.input()
        onLiveOffSaved.eepromWindow[4] = 0xAA
        XCTAssertEqual(KeepAwake.evaluateGuards(onLiveOffSaved), .invalid(.eepromStateInconsistent))

        // live 0xaa with saved 0x00 (factory default) is inconsistent.
        var offLiveUnset = KeepAwakeGolden.input()
        offLiveUnset.liveSleep = [0xAA]
        XCTAssertEqual(KeepAwake.evaluateGuards(offLiveUnset), .invalid(.eepromStateInconsistent))

        // live 0xaa with saved 0x55 is inconsistent.
        var offLiveOnSaved = KeepAwakeGolden.input()
        offLiveOnSaved.liveSleep = [0xAA]
        offLiveOnSaved.eepromWindow[4] = 0x55
        XCTAssertEqual(KeepAwake.evaluateGuards(offLiveOnSaved), .invalid(.eepromStateInconsistent))
    }

    func testValidStateCombinationsAndTimerModes() {
        var savedOn = KeepAwakeGolden.input()
        savedOn.eepromWindow[4] = 0x55
        guard case .valid(let onState) = KeepAwake.evaluateGuards(savedOn) else {
            return XCTFail("live 0x55 + saved 0x55 must be valid")
        }
        XCTAssertTrue(onState.autoSleepEnabled)

        var keepAwake = KeepAwakeGolden.input()
        keepAwake.liveSleep = [0xAA]
        keepAwake.eepromWindow[4] = 0xAA
        keepAwake.eepromWindow[6] = 1
        guard case .valid(let offState) = KeepAwake.evaluateGuards(keepAwake) else {
            return XCTFail("live 0xaa + saved 0xaa must be valid")
        }
        XCTAssertTrue(offState.keepAwake)
        XCTAssertFalse(offState.autoSleepEnabled)
        XCTAssertEqual(offState.timerMinutes, 20)

        keepAwake.eepromWindow[6] = 2
        if case .valid(let timed) = KeepAwake.evaluateGuards(keepAwake) {
            XCTAssertEqual(timed.timerMinutes, 30)
        } else {
            XCTFail("timer mode 2 should be valid")
        }
    }

    func testTimerMinutesMapping() {
        XCTAssertEqual(KeepAwake.timerMinutes(timerMode: 0), 10)
        XCTAssertEqual(KeepAwake.timerMinutes(timerMode: 1), 20)
        XCTAssertEqual(KeepAwake.timerMinutes(timerMode: 2), 30)
        XCTAssertEqual(KeepAwake.timerMinutes(timerMode: 3), 10)
        XCTAssertEqual(KeepAwake.timerMinutes(timerMode: 255), 10)
    }

    // MARK: Payloads

    func testExactPayloads() {
        XCTAssertEqual(KeepAwake.enablePayload(), [0x70])
        XCTAssertEqual(
            KeepAwake.writeSleepPayload(desired: 0xAA),
            [0x74, 0x74, 0x7E, 0x00, 0x00, 0x01, 0x00, 0xAA, 0xEF]
        )
        XCTAssertEqual(
            KeepAwake.writeSleepPayload(desired: 0x55),
            [0x74, 0x74, 0x7E, 0x00, 0x00, 0x01, 0x00, 0x55, 0x44]
        )
        XCTAssertEqual(KeepAwake.restartPayload(), [0x75, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x8B])
        XCTAssertEqual(KeepAwake.desiredValue(keepAwake: true), 0xAA)
        XCTAssertEqual(KeepAwake.desiredValue(keepAwake: false), 0x55)
    }

    func testPayloadChecksumsCloseAtZero() {
        for payload in [KeepAwake.writeSleepPayload(desired: 0xAA), KeepAwake.writeSleepPayload(desired: 0x55), KeepAwake.restartPayload()] {
            XCTAssertEqual(payload.reduce(0) { ($0 + Int($1)) & 0xFF }, 0)
        }
        XCTAssertEqual(KeepAwake.checksum([0x75]), 0x8B)
        XCTAssertEqual(KeepAwake.checksum([0x74, 0x74, 0x7E, 0, 0, 1, 0, 0xAA]), 0xEF)
    }

    // MARK: Write readback

    func testWriteReadbackValidation() {
        let before = KeepAwakeGolden.eepromWindow
        var after = before
        after[4] = 0xAA
        XCTAssertTrue(KeepAwake.validateWriteReadback(before: before, after: after, desired: 0xAA))
        XCTAssertFalse(KeepAwake.validateWriteReadback(before: before, after: after, desired: 0x55))
        XCTAssertFalse(KeepAwake.validateWriteReadback(before: before, after: before, desired: 0xAA))

        var neighbor = after
        neighbor[0] = 0x01
        XCTAssertFalse(KeepAwake.validateWriteReadback(before: before, after: neighbor, desired: 0xAA))

        var wrongLength = after
        wrongLength.removeLast()
        XCTAssertFalse(KeepAwake.validateWriteReadback(before: before, after: wrongLength, desired: 0xAA))
        XCTAssertFalse(KeepAwake.validateWriteReadback(before: before, after: after, desired: 0x00))
    }

    // MARK: Post-restart verification

    func testVerifyAfterRestartSuccess() {
        var after = KeepAwakeGolden.input()
        after.liveSleep = [0xAA]
        after.eepromWindow[4] = 0xAA
        let writes = [KeepAwakeByteWrite(address: KeepAwake.eepromSleepAddress, offset: 4, value: 0xAA)]
        let result = KeepAwake.verifyAfterRestart(
            beforeWindow: KeepAwakeGolden.eepromWindow,
            writes: writes,
            input: after,
            desired: .never
        )
        guard case .valid(let state) = result else { return XCTFail("expected valid, got \(result)") }
        XCTAssertTrue(state.keepAwake)
        XCTAssertEqual(state.saved, 0xAA)
        XCTAssertEqual(state.setting, .never)
    }

    func testVerifyAfterRestartFailures() {
        let sleepWrite = [KeepAwakeByteWrite(address: KeepAwake.eepromSleepAddress, offset: 4, value: 0xAA)]

        var neighbor = KeepAwakeGolden.input()
        neighbor.liveSleep = [0xAA]
        neighbor.eepromWindow[4] = 0xAA
        neighbor.eepromWindow[2] = 0x01
        XCTAssertEqual(
            KeepAwake.verifyAfterRestart(beforeWindow: KeepAwakeGolden.eepromWindow, writes: sleepWrite, input: neighbor, desired: .never),
            .invalid(.postRestartNeighborMismatch)
        )

        // The keyboard rebooted but still reports the old setting.
        var oldSetting = KeepAwakeGolden.input()
        oldSetting.liveSleep = [0x55]
        oldSetting.eepromWindow[4] = 0x00
        XCTAssertEqual(
            KeepAwake.verifyAfterRestart(beforeWindow: KeepAwakeGolden.eepromWindow, writes: sleepWrite, input: oldSetting, desired: .never),
            .invalid(.postRestartSettingMismatch)
        )

        // Keep Awake is active but a 20-minute timer was requested.
        var keepAwakeStillOn = KeepAwakeGolden.input()
        keepAwakeStillOn.liveSleep = [0xAA]
        keepAwakeStillOn.eepromWindow[4] = 0xAA
        let twoWrites = [
            KeepAwakeByteWrite(address: KeepAwake.eepromSleepAddress, offset: 4, value: 0x55),
            KeepAwakeByteWrite(address: KeepAwake.eepromTimerAddress, offset: 6, value: 1),
        ]
        XCTAssertEqual(
            KeepAwake.verifyAfterRestart(beforeWindow: KeepAwakeGolden.eepromWindow, writes: twoWrites, input: keepAwakeStillOn, desired: .twentyMinutes),
            .invalid(.postRestartSettingMismatch)
        )

        // Timer write did not persist: live is fine but the window still has the old timer byte.
        var timerNotPersisted = KeepAwakeGolden.input()
        timerNotPersisted.eepromWindow[6] = 2
        let timerWrites = [KeepAwakeByteWrite(address: KeepAwake.eepromTimerAddress, offset: 6, value: 1)]
        XCTAssertEqual(
            KeepAwake.verifyAfterRestart(
                beforeWindow: KeepAwakeGolden.eepromWindow,
                writes: timerWrites,
                input: timerNotPersisted,
                desired: .twentyMinutes
            ),
            .invalid(.postRestartSettingMismatch)
        )
        // Live state says 10 minutes but the EEPROM window still holds the old timer byte:
        // the planned write is not visible, so the readback check rejects it.
        var windowStale = KeepAwakeGolden.input()
        windowStale.eepromWindow[6] = 0
        XCTAssertEqual(
            KeepAwake.verifyAfterRestart(
                beforeWindow: KeepAwakeGolden.eepromWindow,
                writes: timerWrites,
                input: windowStale,
                desired: .tenMinutes
            ),
            .invalid(.postRestartNeighborMismatch)
        )

        var guardBroken = KeepAwakeGolden.input()
        guardBroken.versionReply[3] ^= 1
        XCTAssertEqual(
            KeepAwake.verifyAfterRestart(beforeWindow: KeepAwakeGolden.eepromWindow, writes: sleepWrite, input: guardBroken, desired: .never),
            .invalid(.versionMismatch)
        )
    }

    // MARK: Auto-sleep setting planning

    private func state(live: UInt8, saved: UInt8, timer: UInt8) -> KeepAwakeReadState {
        KeepAwakeReadState(live: live, saved: saved, timerMode: timer, appObjectAddress: 0x20C86C, maintenanceObjectAddress: 0x20CB1C)
    }

    func testAutoSleepSettingMapping() {
        XCTAssertEqual(AutoSleepSetting.from(timerMode: 0), .tenMinutes)
        XCTAssertEqual(AutoSleepSetting.from(timerMode: 1), .twentyMinutes)
        XCTAssertEqual(AutoSleepSetting.from(timerMode: 2), .thirtyMinutes)
        XCTAssertEqual(AutoSleepSetting.from(timerMode: 9), .tenMinutes)
        XCTAssertEqual(AutoSleepSetting.tenMinutes.minutes, 10)
        XCTAssertEqual(AutoSleepSetting.twentyMinutes.minutes, 20)
        XCTAssertEqual(AutoSleepSetting.thirtyMinutes.minutes, 30)
        XCTAssertNil(AutoSleepSetting.never.minutes)
        XCTAssertEqual(AutoSleepSetting.tenMinutes.timerMode, 0)
        XCTAssertEqual(AutoSleepSetting.twentyMinutes.timerMode, 1)
        XCTAssertEqual(AutoSleepSetting.thirtyMinutes.timerMode, 2)
        XCTAssertNil(AutoSleepSetting.never.timerMode)
        XCTAssertEqual(AutoSleepSetting.tenMinutes.sleepByte, 0x55)
        XCTAssertEqual(AutoSleepSetting.never.sleepByte, 0xAA)
        XCTAssertEqual(AutoSleepSetting.allCases.count, 4)
        XCTAssertEqual(AutoSleepSetting.tenMinutes.title, "After 10 minutes")
        XCTAssertEqual(AutoSleepSetting.never.title, "Never (Keep Awake)")
        XCTAssertEqual(state(live: 0x55, saved: 0x00, timer: 1).setting, .twentyMinutes)
        XCTAssertEqual(state(live: 0xAA, saved: 0xAA, timer: 1).setting, .never)
    }

    func testPlannedWritesForTimerChangeOnly() {
        let current = state(live: 0x55, saved: 0x00, timer: 0)
        XCTAssertEqual(KeepAwake.plannedWrites(from: current, to: .twentyMinutes), [
            KeepAwakeByteWrite(address: 0x7E76, offset: 6, value: 1),
        ])
        XCTAssertEqual(KeepAwake.plannedWrites(from: current, to: .thirtyMinutes), [
            KeepAwakeByteWrite(address: 0x7E76, offset: 6, value: 2),
        ])
        XCTAssertEqual(KeepAwake.plannedWrites(from: current, to: .tenMinutes), [])
        XCTAssertEqual(KeepAwake.plannedWrites(from: state(live: 0x55, saved: 0x55, timer: 1), to: .twentyMinutes), [])
    }

    func testPlannedWritesForKeepAwakeAndBack() {
        let on = state(live: 0x55, saved: 0x00, timer: 0)
        XCTAssertEqual(KeepAwake.plannedWrites(from: on, to: .never), [
            KeepAwakeByteWrite(address: 0x7E74, offset: 4, value: 0xAA),
        ])
        let keepAwake = state(live: 0xAA, saved: 0xAA, timer: 0)
        XCTAssertEqual(KeepAwake.plannedWrites(from: keepAwake, to: .never), [])
        // Leaving Keep Awake for a timer writes both the sleep byte and the timer byte.
        XCTAssertEqual(KeepAwake.plannedWrites(from: keepAwake, to: .twentyMinutes), [
            KeepAwakeByteWrite(address: 0x7E74, offset: 4, value: 0x55),
            KeepAwakeByteWrite(address: 0x7E76, offset: 6, value: 1),
        ])
        // The timer byte already matches: only the sleep byte is written.
        XCTAssertEqual(KeepAwake.plannedWrites(from: state(live: 0xAA, saved: 0xAA, timer: 2), to: .thirtyMinutes), [
            KeepAwakeByteWrite(address: 0x7E74, offset: 4, value: 0x55),
        ])
    }

    func testTimerWritePayload() {
        let payload = KeepAwake.writeBytePayload(address: KeepAwake.eepromTimerAddress, value: 1)
        XCTAssertEqual(payload, [0x74, 0x76, 0x7E, 0x00, 0x00, 0x01, 0x00, 0x01, 0x96])
        XCTAssertEqual(payload.reduce(0) { ($0 + Int($1)) & 0xFF }, 0)
        XCTAssertEqual(KeepAwake.eepromTimerAddress, 0x7E76)
        XCTAssertEqual(KeepAwake.eepromTimerAddress, KeepAwake.eepromBase + KeepAwake.eepromTimerOffset)
        // One-byte write with a different address keeps the same shape.
        let sleep = KeepAwake.writeBytePayload(address: KeepAwake.eepromSleepAddress, value: 0xAA)
        XCTAssertEqual(sleep, KeepAwake.writeSleepPayload(desired: 0xAA))
    }

    func testWindowReadbackWithMultipleWrites() {
        let before = KeepAwakeGolden.eepromWindow
        let writes = [
            KeepAwakeByteWrite(address: 0x7E74, offset: 4, value: 0x55),
            KeepAwakeByteWrite(address: 0x7E76, offset: 6, value: 1),
        ]
        var after = before
        after[4] = 0x55
        after[6] = 1
        XCTAssertTrue(KeepAwake.validateWindowReadback(before: before, after: after, writes: writes))
        // Only one of the two writes landed.
        var partial = before
        partial[4] = 0x55
        XCTAssertFalse(KeepAwake.validateWindowReadback(before: before, after: partial, writes: writes))
        // An unplanned byte changed.
        var extra = after
        extra[1] = 0x09
        XCTAssertFalse(KeepAwake.validateWindowReadback(before: before, after: extra, writes: writes))
        // Wrong value.
        var wrong = before
        wrong[4] = 0x55
        wrong[6] = 2
        XCTAssertFalse(KeepAwake.validateWindowReadback(before: before, after: wrong, writes: writes))
        // Invalid write offset or length is rejected.
        let badOffset = [KeepAwakeByteWrite(address: 0x7E00, offset: 32, value: 0)]
        XCTAssertFalse(KeepAwake.validateWindowReadback(before: before, after: before, writes: badOffset))
        XCTAssertFalse(KeepAwake.validateWindowReadback(before: Array(before.dropLast()), after: after, writes: writes))
        // Empty writes require an unchanged window.
        XCTAssertTrue(KeepAwake.validateWindowReadback(before: before, after: before, writes: []))
    }

    func testHeapPointerValidation() {
        XCTAssertTrue(KeepAwake.isValidHeapPointer(0x20B000, size: 32))
        XCTAssertFalse(KeepAwake.isValidHeapPointer(0x20AFFC, size: 32))
        XCTAssertFalse(KeepAwake.isValidHeapPointer(0x20B001, size: 32))
        XCTAssertTrue(KeepAwake.isValidHeapPointer(0x210000 - 32, size: 32))
        XCTAssertFalse(KeepAwake.isValidHeapPointer(0x210000 - 28, size: 32))
    }

    func testFailureMessagesAreNonEmpty() {
        let failures: [KeepAwakeGuardFailure] = [
            .versionMismatch, .dispatcherMismatch, .sleepHandlerMismatch, .bootSettingsMismatch,
            .configMismatch, .storageMapMismatch, .selectorMismatch, .callbacksMismatch,
            .singletonPointerOutOfRange, .maintenanceObjectMismatch, .maintenanceBusy,
            .maintenanceVtableMismatch, .appObjectPointerOutOfRange, .appObjectVtableMismatch,
            .liveSleepInvalid, .eepromWindowInvalid, .eepromStateInconsistent,
            .postRestartSettingMismatch, .postRestartNeighborMismatch,
        ]
        for failure in failures {
            XCTAssertFalse(failure.message.isEmpty)
        }
    }

    private func le32(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
    }
}
