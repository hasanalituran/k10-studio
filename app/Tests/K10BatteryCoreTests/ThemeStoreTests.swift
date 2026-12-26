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

    func testSavedStarterFileIsCompactV2() throws {
        let store = ThemeStore(directory: directory)
        try store.save(ThemeLibrary.starters())
        let data = try Data(contentsOf: store.fileURL)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["format"] as? Int, 2)
        XCTAssertLessThan(data.count, 8_000)
    }

    func testLegacyV1FileFallsBackToStarters() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ThemeStore(directory: directory)
        let legacy = #"{"themes":[{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Old","activeMode":"solid","solid":{"color":"000000","brightness":15},"perKey":{"colors":["FF0000"],"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}]}"#
        try Data(legacy.utf8).write(to: store.fileURL)
        let library = store.load()
        XCTAssertEqual(library.themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
        XCTAssertEqual(library.selected?.name, "Yellow")
    }

    func testFileAtSizeLimitLoadsAndOneByteOverFallsBackToStarters() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ThemeStore(directory: directory)
        let library = ThemeLibrary.starters()
        var data = try JSONEncoder().encode(library)
        XCTAssertLessThan(data.count, ThemeStore.maxFileSize)
        data.append(Data(repeating: 0x20, count: ThemeStore.maxFileSize - data.count))
        try data.write(to: store.fileURL)
        XCTAssertEqual(store.load(), library)

        var over = data
        over.append(0x20)
        try over.write(to: store.fileURL)
        XCTAssertEqual(store.load().themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
    }

    func testValidV2WithInvalidPaletteFallsBackToStarters() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ThemeStore(directory: directory)
        let bad = #"{"format":2,"themes":[{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Bad","activeMode":"solid","solid":{"color":"000000","brightness":15},"perKey":{"colors":{"palette":["GGGGGG"],"runs":"0:144"},"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}]}"#
        try Data(bad.utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load().themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
    }

    func testWorstCaseLibraryAtThemeCapFitsAndReloads() throws {
        let maxName = String(repeating: "\u{0001}", count: LightingTheme.maxNameLength)
        var colors: [LightingColor] = []
        colors.reserveCapacity(144)
        for index in 0..<144 {
            let r = UInt8(index)
            let g = UInt8(143 - index)
            let blueByte = (index * 7) & 0xFF
            let b = UInt8(blueByte)
            colors.append(LightingColor(r: r, g: g, b: b))
        }
        let perKey = PerKeyConfig(colors: colors, brightness: 15)
        let effect = BuiltInEffect(value: 0x13, color: .white, brightness: 15, speed: 15, direction: 3)
        let solid = SolidConfig(color: .white, brightness: 15)
        let worstCase = LightingTheme(
            name: maxName,
            activeMode: .effect,
            solid: solid,
            perKey: perKey,
            effect: effect
        )
        let repeatedThemes = [LightingTheme](repeating: worstCase, count: ThemeLibrary.maxThemes)
        let library = ThemeLibrary(
            themes: repeatedThemes,
            selectedID: worstCase.id
        )
        let store = ThemeStore(directory: directory)
        try store.save(library)
        let data = try Data(contentsOf: store.fileURL)
        XCTAssertLessThanOrEqual(data.count, ThemeStore.maxFileSize)
        XCTAssertEqual(store.load(), library)
    }

    func testSaveRejectsLibraryOverThemeCap() throws {
        let themes = (0..<(ThemeLibrary.maxThemes + 1)).map { LightingTheme(name: "T\($0)") }
        let store = ThemeStore(directory: directory)
        XCTAssertThrowsError(try store.save(ThemeLibrary(themes: themes)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }
}
