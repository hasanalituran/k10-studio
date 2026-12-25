import Foundation

/// JSON persistence for the lighting theme library.
public struct ThemeStore {
    public let directory: URL

    public var fileURL: URL {
        directory.appendingPathComponent("themes.json")
    }

    public init(directory: URL) {
        self.directory = directory
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("K10Battery", isDirectory: true)
    }

    /// Missing or unreadable/corrupt file → seeded starter library (never throws).
    public func load() -> ThemeLibrary {
        guard let data = try? Data(contentsOf: fileURL),
              let library = try? JSONDecoder().decode(ThemeLibrary.self, from: data) else {
            return ThemeLibrary.starters()
        }
        return library
    }

    public func save(_ library: ThemeLibrary) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        try data.write(to: fileURL, options: .atomic)
    }
}
