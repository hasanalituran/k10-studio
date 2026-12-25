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

    func testPackedPerKeyEncodingShapeAndRoundTrip() throws {
        let yellowRun = [LightingColor](repeating: .yellow, count: 41)
        let blackRun = [LightingColor](repeating: .black, count: 103)
        let config = PerKeyConfig(colors: yellowRun + blackRun, brightness: 12)
        let data = try JSONEncoder().encode(config)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["brightness"] as? Int, 12)
        let packed = try XCTUnwrap(object["colors"] as? [String: Any])
        XCTAssertEqual(packed["palette"] as? [String], ["FFC800", "000000"])
        XCTAssertEqual(packed["runs"] as? String, "0:41 1:103")
        XCTAssertEqual(try JSONDecoder().decode(PerKeyConfig.self, from: data), config)
    }

    func testPackedRunsUseFirstSeenPaletteAndMergeAdjacent() throws {
        var colors: [LightingColor] = []
        colors += [LightingColor](repeating: .yellow, count: 2)
        colors += [LightingColor](repeating: .white, count: 3)
        colors += [LightingColor](repeating: .yellow, count: 4)
        colors += [LightingColor](repeating: .black, count: 135)
        let config = PerKeyConfig(colors: colors, brightness: 15)
        let data = try JSONEncoder().encode(config)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let packed = try XCTUnwrap(object["colors"] as? [String: Any])
        XCTAssertEqual(packed["palette"] as? [String], ["FFC800", "FFFFFF", "000000"])
        XCTAssertEqual(packed["runs"] as? String, "0:2 1:3 0:4 2:135")
        XCTAssertEqual(try JSONDecoder().decode(PerKeyConfig.self, from: data), config)
    }

    func testAllBlackPerKeyIsOneRun() throws {
        let config = PerKeyConfig(colors: [], brightness: 15)
        let data = try JSONEncoder().encode(config)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let packed = try XCTUnwrap(object["colors"] as? [String: Any])
        XCTAssertEqual(packed["palette"] as? [String], ["000000"])
        XCTAssertEqual(packed["runs"] as? String, "0:144")
    }

    func testPackedPaletteIsCappedAt144Entries() throws {
        let palette144 = (0..<144).map { String(format: "\"%06X\"", $0) }.joined(separator: ",")
        let atCap = "{\"brightness\":15,\"colors\":{\"palette\":[\(palette144)],\"runs\":\"0:144\"}}"
        let decoded = try JSONDecoder().decode(PerKeyConfig.self, from: Data(atCap.utf8))
        XCTAssertEqual(decoded.colors[0], .black)
        XCTAssertEqual(decoded.colors.count, 144)

        let palette145 = palette144 + ",\"FFFFFF\""
        let overCap = "{\"brightness\":15,\"colors\":{\"palette\":[\(palette145)],\"runs\":\"0:144\"}}"
        XCTAssertThrowsError(try JSONDecoder().decode(PerKeyConfig.self, from: Data(overCap.utf8)))
    }

    func testMutatedColourCountRoundTripsNormalised() throws {
        var short = PerKeyConfig(brightness: 15)
        short.colors = [LightingColor(r: 255, g: 0, b: 0)]
        let decodedShort = try JSONDecoder().decode(PerKeyConfig.self, from: JSONEncoder().encode(short))
        XCTAssertEqual(decodedShort.colors.count, 144)
        XCTAssertEqual(decodedShort.colors[0], LightingColor(r: 255, g: 0, b: 0))
        XCTAssertEqual(decodedShort.colors[1], .black)
        XCTAssertEqual(decodedShort.brightness, 15)

        var long = PerKeyConfig(brightness: 4)
        long.colors = [LightingColor](repeating: .white, count: 200)
        let decodedLong = try JSONDecoder().decode(PerKeyConfig.self, from: JSONEncoder().encode(long))
        XCTAssertEqual(decodedLong.colors, [LightingColor](repeating: .white, count: 144))
        XCTAssertEqual(decodedLong.brightness, 4)
    }

    func testPackedRunsRejectInvalidPayloads() {
        let valid = #"{"brightness":15,"colors":{"palette":["FFC800","000000"],"runs":"0:41 1:103"}}"#
        XCTAssertNoThrow(try JSONDecoder().decode(PerKeyConfig.self, from: Data(valid.utf8)))
        let whitespace = #"{"brightness":15,"colors":{"palette":["FFC800","000000"],"runs":" 0:41   1:103 "}}"#
        XCTAssertNoThrow(try JSONDecoder().decode(PerKeyConfig.self, from: Data(whitespace.utf8)))
        let bad = [
            #"{"brightness":15,"colors":{"palette":["FFC800","000000"],"runs":"0:41 1:102"}}"#, // 143
            #"{"brightness":15,"colors":{"palette":["FFC800","000000"],"runs":"0:41 1:104"}}"#, // 145
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0:0 0:144"}}"#,          // zero count
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0:144 0:0"}}"#,          // zero count
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":""}}"#,                   // empty
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0:144 x"}}"#,            // bad token
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"-1:144"}}"#,             // negative
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"1:144"}}"#,              // index out of range
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0"}}"#,                  // no count
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"0:1:2"}}"#,              // extra part
            #"{"brightness":15,"colors":{"palette":[],"runs":"0:144"}}"#,                       // empty palette
            #"{"brightness":15,"colors":{"palette":["FFC800"],"runs":"+0:144"}}"#,              // sign
        ]
        for payload in bad {
            XCTAssertThrowsError(try JSONDecoder().decode(PerKeyConfig.self, from: Data(payload.utf8)), payload)
        }
    }

    func testPackedRunsAllowDuplicatesAndUnusedPaletteThenCanonicalise() throws {
        let duplicate = #"{"brightness":15,"colors":{"palette":["FFC800","FFC800","000000"],"runs":"0:2 2:142"}}"#
        let config = try JSONDecoder().decode(PerKeyConfig.self, from: Data(duplicate.utf8))
        XCTAssertEqual(config.colors[0], .yellow)
        XCTAssertEqual(config.colors[2], .black)
        let data = try JSONEncoder().encode(config)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let packed = try XCTUnwrap(object["colors"] as? [String: Any])
        XCTAssertEqual(packed["palette"] as? [String], ["FFC800", "000000"])
        XCTAssertEqual(packed["runs"] as? String, "0:2 1:142")

        let unused = #"{"brightness":15,"colors":{"palette":["FFC800","000000","FFFFFF"],"runs":"0:144"}}"#
        let allYellow = try JSONDecoder().decode(PerKeyConfig.self, from: Data(unused.utf8))
        XCTAssertEqual(allYellow.colors, [LightingColor](repeating: .yellow, count: 144))
    }

    func testThemeLibraryFormatMarkerAndSize() throws {
        let library = ThemeLibrary.starters()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["format"] as? Int, 2)
        XCTAssertEqual(ThemeLibrary.formatVersion, 2)
        XCTAssertLessThan(data.count, 8_000)
        XCTAssertEqual(try JSONDecoder().decode(ThemeLibrary.self, from: data), library)
    }

    func testThemeLibraryRejectsMissingOrUnsupportedFormat() {
        for payload in [#"{"themes":[]}"#, #"{"format":1,"themes":[]}"#, #"{"format":3,"themes":[]}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ThemeLibrary.self, from: Data(payload.utf8)), payload)
        }
    }

    func testLegacyV1ColourArraysAreRejected() {
        let legacy = #"{"format":2,"selectedID":null,"themes":[{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Old","activeMode":"solid","solid":{"color":"000000","brightness":15},"perKey":{"colors":[{"r":255,"g":0,"b":0}],"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(ThemeLibrary.self, from: Data(legacy.utf8)))
    }

    func testThemeCountIsCapped() throws {
        let minimal = try XCTUnwrap(String(data: JSONEncoder().encode(LightingTheme(name: "T")), encoding: .utf8))
        let atCapJSON = "{\"format\":2,\"themes\":[" + Array(repeating: minimal, count: ThemeLibrary.maxThemes).joined(separator: ",") + "]}"
        XCTAssertEqual(try JSONDecoder().decode(ThemeLibrary.self, from: Data(atCapJSON.utf8)).themes.count, ThemeLibrary.maxThemes)
        let overJSON = "{\"format\":2,\"themes\":[" + Array(repeating: minimal, count: ThemeLibrary.maxThemes + 1).joined(separator: ",") + "]}"
        XCTAssertThrowsError(try JSONDecoder().decode(ThemeLibrary.self, from: Data(overJSON.utf8)))

        let atCap = ThemeLibrary(themes: (0..<ThemeLibrary.maxThemes).map { LightingTheme(name: "T\($0)") })
        XCTAssertNoThrow(try JSONEncoder().encode(atCap))
        let over = ThemeLibrary(themes: (0..<(ThemeLibrary.maxThemes + 1)).map { LightingTheme(name: "T\($0)") })
        XCTAssertThrowsError(try JSONEncoder().encode(over))
    }

    func testDuplicatedNameKeepsCopySuffixWithinLimit() {
        XCTAssertEqual(LightingTheme.duplicatedName("Yellow"), "Yellow Copy")
        let maxed = String(repeating: "a", count: LightingTheme.maxNameLength)
        let copy = LightingTheme.duplicatedName(maxed)
        XCTAssertEqual(copy.count, LightingTheme.maxNameLength)
        XCTAssertTrue(copy.hasSuffix(" Copy"))
        XCTAssertEqual(
            String(copy.dropLast(" Copy".count)),
            String(repeating: "a", count: LightingTheme.maxNameLength - " Copy".count)
        )
    }

    func testOverlongRunsStringIsRejected() throws {
        let pad = String(repeating: " ", count: PerKeyConfig.maxRunsLength)
        let payload = "{\"brightness\":15,\"colors\":{\"palette\":[\"000000\"],\"runs\":\"0:144\(pad)\"}}"
        XCTAssertThrowsError(try JSONDecoder().decode(PerKeyConfig.self, from: Data(payload.utf8)))

        // A legitimate 144-run payload (max possible token count) stays accepted.
        let palette = (0..<144).map { String(format: "\"%06X\"", $0) }.joined(separator: ",")
        let tokens = (0..<144).map { "\($0):1" }.joined(separator: " ")
        let maximal = "{\"brightness\":15,\"colors\":{\"palette\":[\(palette)],\"runs\":\"\(tokens)\"}}"
        let config = try JSONDecoder().decode(PerKeyConfig.self, from: Data(maximal.utf8))
        XCTAssertEqual(config.colors, (0..<144).map { LightingColor(hex: String(format: "%06X", $0)) })
    }

    func testDecodingClampsOutOfRangeScalarsAndUnknownEffect() throws {
        let json = #"{"format":2,"selectedID":null,"themes":[{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"Wild","activeMode":"effect","solid":{"color":"FFC800","brightness":300},"perKey":{"colors":{"palette":["000000"],"runs":"0:144"},"brightness":-1},"effect":{"value":300,"color":"FFFFFF","brightness":300,"speed":-1,"direction":99}}]}"#
        let library = try JSONDecoder().decode(ThemeLibrary.self, from: Data(json.utf8))
        let theme = try XCTUnwrap(library.themes.first)
        XCTAssertEqual(theme.solid.brightness, 15)
        XCTAssertEqual(theme.perKey.brightness, 0)
        XCTAssertEqual(theme.effect.value, EffectCatalog.offValue)
        XCTAssertEqual(theme.effect.color, .white)
        XCTAssertEqual(theme.effect.brightness, 15)
        XCTAssertEqual(theme.effect.speed, 0)
        XCTAssertEqual(theme.effect.direction, 3)

        // An unknown effect inside the UInt8 range also normalises to Off.
        let unknown = #"{"value":254,"brightness":15,"speed":0,"direction":0}"#
        XCTAssertEqual(try JSONDecoder().decode(BuiltInEffect.self, from: Data(unknown.utf8)).value, EffectCatalog.offValue)
    }

    func testEncodingClampsOutOfRangeScalarsInRawJSON() throws {
        let theme = LightingTheme(
            name: "Wild",
            activeMode: .effect,
            solid: SolidConfig(color: .yellow, brightness: 250),
            perKey: PerKeyConfig(colors: [], brightness: 200),
            effect: BuiltInEffect(value: 0xFE, color: .white, brightness: 250, speed: 200, direction: 99)
        )
        let data = try JSONEncoder().encode(theme)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let solid = try XCTUnwrap(object["solid"] as? [String: Any])
        XCTAssertEqual(solid["brightness"] as? Int, 15)
        let perKey = try XCTUnwrap(object["perKey"] as? [String: Any])
        XCTAssertEqual(perKey["brightness"] as? Int, 15)
        let effect = try XCTUnwrap(object["effect"] as? [String: Any])
        XCTAssertEqual(effect["value"] as? Int, Int(EffectCatalog.offValue))
        XCTAssertEqual(effect["brightness"] as? Int, 15)
        XCTAssertEqual(effect["speed"] as? Int, 15)
        XCTAssertEqual(effect["direction"] as? Int, 3)
    }

    func testThemeNameIsTruncatedWhenDecodingAndEncoding() throws {
        let long = String(repeating: "a", count: LightingTheme.maxNameLength + 50)
        let raw = #"{"id":"0B0F7A2E-0000-4000-8000-000000000001","name":"\#(long)","activeMode":"solid","solid":{"color":"000000","brightness":15},"perKey":{"colors":{"palette":["000000"],"runs":"0:144"},"brightness":15},"effect":{"value":1,"brightness":15,"speed":0,"direction":0}}"#
        let decoded = try JSONDecoder().decode(LightingTheme.self, from: Data(raw.utf8))
        XCTAssertEqual(decoded.name.count, LightingTheme.maxNameLength)
        XCTAssertEqual(decoded.name, String(repeating: "a", count: LightingTheme.maxNameLength))

        let encoded = try JSONEncoder().encode(LightingTheme(name: long))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual((object["name"] as? String)?.count, LightingTheme.maxNameLength)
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
