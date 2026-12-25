import XCTest
@testable import K10BatteryCore

final class LightingThemeTests: XCTestCase {
    func testStarterThemes() {
        let library = ThemeLibrary.starters()
        XCTAssertEqual(library.themes.map(\.name), ["Yellow", "Warm White", "Ocean", "Sunset", "Off"])
        XCTAssertEqual(library.selected?.name, "Yellow")
        XCTAssertEqual(library.selected?.solid.color, LightingColor(r: 0xFF, g: 0xC8, b: 0x00))
        XCTAssertEqual(library.selected?.solid.brightness, 15)
        XCTAssertEqual(library.themes.first { $0.name == "Ocean" }?.effect.value, 0x0B)
        XCTAssertEqual(library.themes.first { $0.name == "Sunset" }?.effect.value, 0x07)
        XCTAssertEqual(library.themes.first { $0.name == "Off" }?.effect.value, 0x80)
        for theme in library.themes {
            XCTAssertEqual(theme.perKey.colors.count, 144)
            XCTAssertEqual(theme.perKey.colors, [LightingColor](repeating: .black, count: 144))
        }
    }

    func testPerKeyConfigNormalisesColourCount() {
        let two = PerKeyConfig(colors: [LightingColor(r: 1, g: 2, b: 3), LightingColor(r: 4, g: 5, b: 6)], brightness: 15)
        XCTAssertEqual(two.colors.count, 144)
        XCTAssertEqual(two.colors[0].r, 1)
        XCTAssertEqual(two.colors[1].g, 5)
        XCTAssertEqual(two.colors[2], .black)
        let many = PerKeyConfig(colors: [LightingColor](repeating: .white, count: 200), brightness: 15)
        XCTAssertEqual(many.colors.count, 144)
    }

    func testThemeCodableRoundTripKeepsAllThreeConfigs() throws {
        let theme = LightingTheme(
            name: "Studio",
            activeMode: .effect,
            solid: SolidConfig(color: .yellow, brightness: 9),
            perKey: PerKeyConfig(colors: [LightingColor](repeating: .white, count: 144), brightness: 7),
            effect: BuiltInEffect(value: 0x07, color: LightingColor(r: 1, g: 2, b: 3), brightness: 12, speed: 5, direction: 1)
        )
        let decoded = try JSONDecoder().decode(LightingTheme.self, from: JSONEncoder().encode(theme))
        XCTAssertEqual(decoded, theme)
        XCTAssertEqual(decoded.solid.brightness, 9)
        XCTAssertEqual(decoded.perKey.brightness, 7)
        XCTAssertEqual(decoded.effect.speed, 5)
    }

    func testDecodingShortPerKeyColoursPadsTo144() throws {
        let json = #"{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Short","activeMode":"perKey","solid":{"color":{"r":0,"g":0,"b":0},"brightness":15},"perKey":{"colors":[{"r":255,"g":0,"b":0}],"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}"#
        let theme = try JSONDecoder().decode(LightingTheme.self, from: Data(json.utf8))
        XCTAssertEqual(theme.perKey.colors.count, 144)
        XCTAssertEqual(theme.perKey.colors[0].r, 255)
        XCTAssertEqual(theme.perKey.colors[143], .black)
        XCTAssertNil(theme.effect.color)
    }

    func testEffectResolvedColorDefaultsToBlack() {
        XCTAssertEqual(BuiltInEffect(value: 0x07, color: nil).resolvedColor, .black)
        XCTAssertEqual(BuiltInEffect(value: 0x07, color: .white).resolvedColor, .white)
    }

    func testModeKindTitlesAndCases() {
        XCTAssertEqual(ThemeModeKind.allCases, [.solid, .perKey, .effect])
        XCTAssertEqual(ThemeModeKind.solid.title, "Solid")
        XCTAssertEqual(ThemeModeKind.perKey.title, "Per-key")
        XCTAssertEqual(ThemeModeKind.effect.title, "Effect")
    }
}
