import AppKit

if CommandLine.arguments.contains("--hfd-probe") {
    HFDProbe.run()
    exit(0)
}

if CommandLine.arguments.contains("--hfd-yellow") {
    HFDProbe.writeStaticColor()
    exit(0)
}

if CommandLine.arguments.contains("--hfd-effect") {
    HFDProbe.writeEffect()
    exit(0)
}

if CommandLine.arguments.contains("--hfd-test-key") {
    HFDProbe.writeTestKey()
    exit(0)
}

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
