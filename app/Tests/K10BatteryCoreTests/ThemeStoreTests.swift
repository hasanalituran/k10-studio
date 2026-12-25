import XCTest
@testable import K10BatteryCore

final class ThemeStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("K10ThemeStoreTests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testMissingFileLoadsStarters() {
        let library = ThemeStore(directory: directory).load()
        XCTAssertEqual(library.themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
        XCTAssertEqual(library.selected?.name, "Yellow")
    }

    func testSaveThenLoadRoundTrips() throws {
        let store = ThemeStore(directory: directory)
        var library = ThemeLibrary.starters()
        let mine = LightingTheme(
            name: "Mine",
            activeMode: .perKey,
            perKey: PerKeyConfig(colors: [LightingColor](repeating: LightingColor(r: 10, g: 20, b: 30), count: 144), brightness: 5)
        )
        library.themes.append(mine)
        library.selectedID = mine.id
        try store.save(library)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path))
        XCTAssertEqual(store.load(), library)
    }

    func testCorruptFileFallsBackToStarters() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ThemeStore(directory: directory)
        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load().themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
    }

    func testSaveCreatesNestedDirectory() throws {
        let nested = directory.appendingPathComponent("a/b")
        let store = ThemeStore(directory: nested)
        try store.save(ThemeLibrary.starters())
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path))
    }
}
