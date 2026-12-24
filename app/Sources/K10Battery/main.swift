import AppKit

if let mode = CommandLine.arguments.first(where: { $0.hasPrefix("--keep-awake") || $0.hasPrefix("--auto-sleep") }) {
    KeepAwakeCLI.run(mode: mode)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
