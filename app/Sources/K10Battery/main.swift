import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())
if let first = arguments.first,
   first.hasPrefix("--keep-awake") || first.hasPrefix("--auto-sleep")
    || first == "--dump-ram" || first == "--live-battery" {
    KeepAwakeCLI.run(arguments: arguments)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
