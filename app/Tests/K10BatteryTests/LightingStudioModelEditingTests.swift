import XCTest
import K10BatteryCore
@testable import K10Battery

final class LightingStudioModelEditingTests: XCTestCase {
    func testAddThemePersistsAndSelectsIt() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.addTheme()
        XCTAssertEqual(model.library.themes.count, 6)
        XCTAssertEqual(model.selectedTheme?.name, "New Theme")
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testDuplicateSelectedCopiesWithNewIDAndPersists() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        let original = try XCTUnwrap(model.selectedTheme)
        model.duplicateSelected()
        XCTAssertEqual(model.library.themes.count, 6)
        XCTAssertEqual(model.selectedTheme?.name, "Yellow Copy")
        XCTAssertNotEqual(model.selectedTheme?.id, original.id)
        XCTAssertEqual(model.selectedTheme?.solid, original.solid)
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testSelectThemePersistsSelection() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        let ocean = try XCTUnwrap(model.library.themes.first { $0.name == "Ocean" })
        model.selectTheme(ocean.id)
        XCTAssertEqual(model.selectedTheme?.name, "Ocean")
        XCTAssertEqual(harness.savedLibrary().selectedID, ocean.id)
    }

    func testDeleteSelectedRemovesThemeSelectsAnotherAndKeepsOne() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.deleteSelected()
        XCTAssertEqual(model.library.themes.count, 4)
        XCTAssertEqual(model.selectedTheme?.name, "Warm White")
        XCTAssertFalse(model.library.themes.contains { $0.name == "Yellow" })
        XCTAssertEqual(harness.savedLibrary(), model.library)
        model.deleteSelected()
        model.deleteSelected()
        model.deleteSelected()
        XCTAssertEqual(model.library.themes.count, 1)
        let last = model.selectedTheme
        model.deleteSelected()
        XCTAssertEqual(model.library.themes.count, 1)
        XCTAssertEqual(model.selectedTheme, last)
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testUpdateSelectedPersistsEdits() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.updateSelected {
            $0.name = "Renamed"
            $0.solid.brightness = 9
            $0.solid.color = LightingColor(r: 1, g: 2, b: 3)
        }
        XCTAssertEqual(model.selectedTheme?.name, "Renamed")
        XCTAssertEqual(model.selectedTheme?.solid.brightness, 9)
        XCTAssertEqual(model.selectedTheme?.solid.color, LightingColor(r: 1, g: 2, b: 3))
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testModeSwitchKeepsAllThreeConfigs() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.updateSelected {
            $0.solid = SolidConfig(color: LightingColor(r: 255, g: 0, b: 0), brightness: 9)
            $0.perKey.brightness = 7
            $0.effect = BuiltInEffect(value: 0x0B, color: .white, brightness: 12, speed: 5, direction: 2)
            $0.activeMode = .perKey
        }
        model.updateSelected { $0.activeMode = .effect }
        model.updateSelected { $0.activeMode = .solid }
        XCTAssertEqual(model.selectedTheme?.activeMode, .solid)
        XCTAssertEqual(model.selectedTheme?.solid, SolidConfig(color: LightingColor(r: 255, g: 0, b: 0), brightness: 9))
        XCTAssertEqual(model.selectedTheme?.perKey.brightness, 7)
        XCTAssertEqual(model.selectedTheme?.effect, BuiltInEffect(value: 0x0B, color: .white, brightness: 12, speed: 5, direction: 2))
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testPaintAndEraseUpdateSlotsAndPersist() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.brushColor = LightingColor(r: 255, g: 0, b: 0)
        model.paint(keyIndex: 0)
        XCTAssertEqual(model.selectedTheme?.perKey.colors[1], LightingColor(r: 255, g: 0, b: 0))
        XCTAssertEqual(model.selectedTheme?.perKey.colors[0], .black)
        let before = model.selectedTheme?.perKey.colors
        model.paint(keyIndex: 62)
        XCTAssertEqual(model.selectedTheme?.perKey.colors, before)
        model.erasing = true
        model.paint(keyIndex: 0)
        XCTAssertEqual(model.selectedTheme?.perKey.colors[1], .black)
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testFillGradientRandomiseAndReset() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        let red = LightingColor(r: 255, g: 0, b: 0)
        let blue = LightingColor(r: 0, g: 0, b: 255)

        model.brushColor = red
        model.fillAll()
        XCTAssertEqual(model.selectedTheme?.perKey.colors, [LightingColor](repeating: red, count: 144))

        model.gradientStart = red
        model.gradientEnd = blue
        model.horizontalGradient = true
        model.applyGradient()
        let horizontal = try XCTUnwrap(model.selectedTheme?.perKey.colors)
        XCTAssertEqual(horizontal[1], red)
        XCTAssertEqual(horizontal[K10Layout.ledSlot(forKey: 101)!], blue)

        model.horizontalGradient = false
        model.applyGradient()
        let vertical = try XCTUnwrap(model.selectedTheme?.perKey.colors)
        XCTAssertEqual(vertical[1], red)
        XCTAssertEqual(vertical[K10Layout.ledSlot(forKey: 5)!], blue)

        model.randomise()
        let randomised = try XCTUnwrap(model.selectedTheme?.perKey.colors)
        XCTAssertEqual(randomised.count, 144)
        for color in randomised {
            XCTAssertTrue(color == .black || model.palette.contains(color))
        }

        model.resetPerKey()
        XCTAssertEqual(model.selectedTheme?.perKey.colors, [LightingColor](repeating: .black, count: 144))
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testUpdateSelectedCapsThemeNameAndPersists() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        let tooLong = String(repeating: "x", count: LightingTheme.maxNameLength + 25)
        model.updateSelected { $0.name = tooLong }
        XCTAssertEqual(model.selectedTheme?.name.count, LightingTheme.maxNameLength)
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testDuplicateAtMaxNameLengthKeepsCopySuffix() throws {
        let harness = StudioTestHarness()
        let model = try harness.makeModel()
        model.updateSelected { $0.name = String(repeating: "y", count: LightingTheme.maxNameLength) }
        model.duplicateSelected()
        let name = try XCTUnwrap(model.selectedTheme?.name)
        XCTAssertEqual(name.count, LightingTheme.maxNameLength)
        XCTAssertTrue(name.hasSuffix(" Copy"))
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testAddAndDuplicateStopAtThemeCap() throws {
        let harness = StudioTestHarness()
        let themes = (0..<ThemeLibrary.maxThemes).map { LightingTheme(name: "T\($0)") }
        let seed = ThemeLibrary(themes: themes, selectedID: themes.last?.id)
        let model = try harness.makeModel(seed: seed)
        XCTAssertEqual(model.library.themes.count, ThemeLibrary.maxThemes)
        let selected = model.library.selectedID

        model.addTheme()
        XCTAssertEqual(model.library.themes.count, ThemeLibrary.maxThemes)
        XCTAssertEqual(model.library.selectedID, selected)
        model.duplicateSelected()
        XCTAssertEqual(model.library.themes.count, ThemeLibrary.maxThemes)
        XCTAssertEqual(model.library.selectedID, selected)

        model.deleteSelected()
        XCTAssertEqual(model.library.themes.count, ThemeLibrary.maxThemes - 1)
        model.addTheme()
        XCTAssertEqual(model.library.themes.count, ThemeLibrary.maxThemes)
        XCTAssertEqual(model.selectedTheme?.name, "New Theme")
        XCTAssertEqual(harness.savedLibrary(), model.library)
    }

    func testCorruptOrLegacyFileLoadsStarters() throws {
        let expected = ["Yellow", "Warm White", "Ocean", "Sunset", "Off"]

        let corrupt = StudioTestHarness()
        try FileManager.default.createDirectory(at: corrupt.directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: corrupt.store.fileURL)
        XCTAssertEqual(try corrupt.makeModel().library.themes.map(\.name), expected)

        let legacy = StudioTestHarness()
        try FileManager.default.createDirectory(at: legacy.directory, withIntermediateDirectories: true)
        try Data(#"{"themes":[{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Old","activeMode":"solid","solid":{"color":"000000","brightness":15},"perKey":{"colors":["FF0000"],"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}]}"#.utf8)
            .write(to: legacy.store.fileURL)
        XCTAssertEqual(try legacy.makeModel().library.themes.map(\.name), expected)
    }
}
