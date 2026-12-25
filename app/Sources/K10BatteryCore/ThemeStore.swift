import Foundation

/// JSON persistence for the lighting theme library.
public struct ThemeStore {
    /// Hard cap on `themes.json` size so a corrupt or hostile file cannot exhaust memory.
    public static let maxFileSize = 1_048_576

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

    /// Missing, unreadable, oversized or corrupt file → seeded starter library (never throws).
    public func load() -> ThemeLibrary {
        guard let data = readBounded(),
              let library = try? JSONDecoder().decode(ThemeLibrary.self, from: data) else {
            return ThemeLibrary.starters()
        }
        return library
    }

    /// Reads at most `maxFileSize` bytes without trusting the file's size attribute;
    /// returns nil when the file is missing, unreadable or larger than the cap.
    private func readBounded() -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.maxFileSize + 1),
              data.count <= Self.maxFileSize else {
            return nil
        }
        return data
    }

    public enum SaveError: Error, Equatable {
        case tooManyThemes(Int)
        case fileTooLarge(Int)
    }

    /// Refuses to write anything `load()` would reject: more than
    /// `ThemeLibrary.maxThemes` themes or more than `maxFileSize` encoded bytes.
    public func save(_ library: ThemeLibrary) throws {
        guard library.themes.count <= ThemeLibrary.maxThemes else {
            throw SaveError.tooManyThemes(library.themes.count)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        guard data.count <= Self.maxFileSize else {
            throw SaveError.fileTooLarge(data.count)
        }
        try data.write(to: fileURL, options: .atomic)
    }
}
