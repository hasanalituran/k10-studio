import Foundation
import K10BatteryCore

/// Headless entry points for exercising `KeepAwakeController` from the command line:
/// `--keep-awake-state` (read-only), `--keep-awake-on` (never sleep),
/// `--keep-awake-off` (10 minutes), `--auto-sleep-10|20|30|never`.
/// Results are written to `/tmp/k10-keep-awake.log`; the process exits when done.
enum KeepAwakeCLI {
    private static let logPath = "/tmp/k10-keep-awake.log"

    static func run(arguments: [String]) {
        let mode = arguments.first ?? ""
        try? FileManager.default.removeItem(atPath: logPath)
        log("mode: \(arguments.joined(separator: " "))")
        let controller = KeepAwakeController()
        let liveReader = BatteryLiveReader()
        let finish: () -> Void = { CFRunLoopStop(CFRunLoopGetMain()) }

        switch mode {
        case "--live-battery":
            liveReader.readLiveBattery { result in
                switch result {
                case .success(let state):
                    log("live: ok live=\(state.livePercent) cached=\(state.cachedPercent)")
                case .failure(let failure):
                    log("live: FAILED \(failure) — \(failure.message)")
                }
                finish()
            }
        case "--dump-ram":
            guard arguments.count >= 3,
                  let address = UInt32(arguments[1].replacingOccurrences(of: "0x", with: ""), radix: 16),
                  let length = Int(arguments[2]) else {
                log("usage: --dump-ram <hex-address> <length 1...32>")
                finish()
                CFRunLoopRun()
                return
            }
            controller.readMemory(address: address, length: length) { result in
                switch result {
                case .success(let bytes):
                    log(String(format: "ram 0x%08x: %@", address, bytes.map { String(format: "%02x", $0) }.joined(separator: " ")))
                case .failure(let failure):
                    log("ram 0x\(String(address, radix: 16)): FAILED \(failure) — \(failure.message)")
                }
                finish()
            }
        case "--keep-awake-state":
            controller.readState { result in
                switch result {
                case .success(let state):
                    log(describe("state: ok", state))
                case .failure(let failure):
                    log("state: FAILED \(failure) — \(failure.message)")
                }
                finish()
            }
        case "--keep-awake-on", "--auto-sleep-never":
            apply(controller, setting: .never, finish: finish)
        case "--auto-sleep-10":
            apply(controller, setting: .tenMinutes, finish: finish)
        case "--auto-sleep-20":
            apply(controller, setting: .twentyMinutes, finish: finish)
        case "--auto-sleep-30":
            apply(controller, setting: .thirtyMinutes, finish: finish)
        case "--keep-awake-off":
            // Restore auto-sleep at the shortest timer (10 minutes); keeps Keep Awake semantics simple.
            apply(controller, setting: .tenMinutes, finish: finish)
        default:
            log("unknown mode")
            finish()
        }
        CFRunLoopRun()
    }

    private static func apply(_ controller: KeepAwakeController, setting: AutoSleepSetting, finish: @escaping () -> Void) {
        let started = Date()
        controller.apply(setting) { result in
            let elapsed = Date().timeIntervalSince(started)
            switch result {
            case .success(let operation):
                log(String(
                    format: "set %@: ok changed=%@ elapsed=%.1fs %@",
                    setting.rawValue,
                    operation.changed ? "true" : "false",
                    elapsed,
                    describe("", operation.state)
                ))
            case .failure(let failure):
                log(String(
                    format: "set %@: FAILED %@ — %@ elapsed=%.1fs",
                    setting.rawValue,
                    String(describing: failure),
                    failure.message,
                    elapsed
                ))
            }
            finish()
        }
    }

    private static func describe(_ prefix: String, _ state: KeepAwakeReadState) -> String {
        String(
            format: "%@ setting=%@ live=0x%02x saved=0x%02x timerMode=%u keepAwake=%@ autoSleep=%@ appObj=0x%08x maint=0x%08x",
            prefix,
            state.setting.rawValue,
            state.live,
            state.saved,
            state.timerMode,
            state.keepAwake ? "true" : "false",
            state.autoSleepEnabled ? "true" : "false",
            state.appObjectAddress,
            state.maintenanceObjectAddress
        )
    }

    private static func log(_ line: String) {
        let text = line + "\n"
        if let handle = FileHandle(forWritingAtPath: logPath) {
            handle.seekToEndOfFile()
            handle.write(text.data(using: .utf8)!)
            try? handle.close()
        } else {
            try? text.write(toFile: logPath, atomically: true, encoding: .utf8)
        }
    }
}
