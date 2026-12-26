import Foundation
import K10BatteryCore
@testable import K10Battery

final class FakeLightingWriter: LightingWriting {
    private(set) var themes: [LightingTheme] = []
    private var completions: [(Result<Void, HFDWriteError>) -> Void] = []

    var applyCount: Int { themes.count }
    var lastTheme: LightingTheme? { themes.last }

    func apply(_ theme: LightingTheme, completion: @escaping (Result<Void, HFDWriteError>) -> Void) {
        themes.append(theme)
        completions.append(completion)
    }

    func completeLast(with result: Result<Void, HFDWriteError>) {
        completions[completions.count - 1](result)
    }
}

final class FakeUSBMonitor: USBPresenceMonitoring {
    var onChange: ((Bool) -> Void)?
    var isPresent: Bool

    init(isPresent: Bool = false) {
        self.isPresent = isPresent
    }

    func start() {
        onChange?(isPresent)
    }

    func setPresent(_ present: Bool) {
        isPresent = present
        onChange?(present)
    }
}

final class StudioTestHarness {
    let directory: URL
    let store: ThemeStore
    let writer = FakeLightingWriter()
    let monitor = FakeUSBMonitor()

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("K10BatteryTests-\(UUID().uuidString)", isDirectory: true)
        store = ThemeStore(directory: directory)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    func makeModel(
        usbPresent: Bool = false,
        seed: ThemeLibrary? = nil,
        resultDismissDelay: TimeInterval = 2.5
    ) throws -> LightingStudioModel {
        if let seed { try store.save(seed) }
        monitor.isPresent = usbPresent
        let model = LightingStudioModel(
            store: store,
            writer: writer,
            monitor: monitor,
            resultDismissDelay: resultDismissDelay
        )
        model.start()
        return model
    }

    func savedLibrary() -> ThemeLibrary {
        store.load()
    }
}
