import K10BatteryCore

/// App-layer seam so `LightingStudioModel` can be tested without USB HID writes.
protocol LightingWriting: AnyObject {
    func apply(_ theme: LightingTheme, completion: @escaping (Result<Void, HFDWriteError>) -> Void)
}

/// App-layer seam so `LightingStudioModel` can be tested without `IOHIDManager`.
protocol USBPresenceMonitoring: AnyObject {
    var onChange: ((Bool) -> Void)? { get set }
    func start()
}

extension LightingWriter: LightingWriting {}
extension USBKeyboardMonitor: USBPresenceMonitoring {}
