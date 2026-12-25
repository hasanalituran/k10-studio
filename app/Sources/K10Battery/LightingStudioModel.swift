import Combine
import Foundation
import K10BatteryCore

/// State and editing logic for the Lighting Studio window.
final class LightingStudioModel: ObservableObject {
    enum ApplyResult: Equatable {
        case applied
        case failed(String)
    }

    @Published private(set) var library: ThemeLibrary
    @Published private(set) var usbReady = false
    @Published private(set) var isApplying = false
    @Published private(set) var lastResult: ApplyResult?
    @Published var brushColor: LightingColor
    @Published var palette: [LightingColor]
    @Published var gradientStart: LightingColor
    @Published var gradientEnd: LightingColor
    @Published var horizontalGradient = true
    @Published var erasing = false

    private let store: ThemeStore
    private let writer: any LightingWriting
    private let monitor: any USBPresenceMonitoring

    init(
        store: ThemeStore = ThemeStore(directory: ThemeStore.defaultDirectory()),
        writer: any LightingWriting = LightingWriter(),
        monitor: any USBPresenceMonitoring = USBKeyboardMonitor()
    ) {
        self.store = store
        self.writer = writer
        self.monitor = monitor
        self.library = store.load()

        let yellow = LightingColor.yellow
        let orange = LightingColor(hex: "#FF6B35") ?? yellow
        self.brushColor = yellow
        self.gradientStart = yellow
        self.gradientEnd = orange
        self.palette = [
            yellow,
            orange,
            LightingColor(hex: "#FF3B30") ?? yellow,
            LightingColor(hex: "#FF2D92") ?? yellow,
            LightingColor(hex: "#AF52DE") ?? yellow,
            LightingColor(hex: "#1E90FF") ?? yellow,
            LightingColor(hex: "#32D0D0") ?? yellow,
            LightingColor(hex: "#34C759") ?? yellow,
            .white,
            LightingColor(hex: "#FFE9C4") ?? yellow,
        ]
        monitor.onChange = { [weak self] ready in self?.usbReady = ready }
    }

    func start() {
        monitor.start()
    }

    var selectedTheme: LightingTheme? {
        library.selected
    }

    func selectTheme(_ id: UUID) {
        library.selectedID = id
        save()
    }

    func updateSelected(_ mutate: (inout LightingTheme) -> Void) {
        guard let id = library.selectedID,
              let index = library.themes.firstIndex(where: { $0.id == id }) else { return }
        var theme = library.themes[index]
        mutate(&theme)
        // Keep in-memory values (display/editing) identical to what the file stores.
        theme.name = LightingTheme.cappedName(theme.name)
        library.themes[index] = theme
        save()
    }

    func addTheme() {
        guard library.themes.count < ThemeLibrary.maxThemes else { return }
        let theme = LightingTheme(name: "New Theme")
        library.themes.append(theme)
        library.selectedID = theme.id
        save()
    }

    func duplicateSelected() {
        guard library.themes.count < ThemeLibrary.maxThemes, var copy = selectedTheme else { return }
        copy.id = UUID()
        copy.name = LightingTheme.duplicatedName(copy.name)
        library.themes.append(copy)
        library.selectedID = copy.id
        save()
    }

    func deleteSelected() {
        guard library.themes.count > 1, let id = library.selectedID else { return }
        library.themes.removeAll { $0.id == id }
        library.selectedID = library.themes.first?.id
        save()
    }

    // MARK: - Per-key editing

    func paint(keyIndex: Int) {
        updateSelected { theme in
            theme.perKey.colors = ThemeGenerators.painted(
                theme.perKey.colors,
                keyIndex: keyIndex,
                color: erasing ? .black : brushColor
            )
        }
    }

    func fillAll() {
        updateSelected { $0.perKey.colors = ThemeGenerators.filled(brushColor) }
    }

    func applyGradient() {
        updateSelected { theme in
            theme.perKey.colors = ThemeGenerators.gradient(
                from: gradientStart,
                to: gradientEnd,
                horizontal: horizontalGradient
            )
        }
    }

    func randomise() {
        let seed = UInt64.random(in: 0...UInt64.max)
        updateSelected { theme in
            theme.perKey.colors = ThemeGenerators.randomized(palette: palette, seed: seed)
        }
    }

    func resetPerKey() {
        updateSelected { $0.perKey.colors = ThemeGenerators.filled(.black) }
    }

    // MARK: - Apply

    func applySelected() {
        guard !isApplying, usbReady, let theme = selectedTheme else { return }
        isApplying = true
        lastResult = nil
        writer.apply(theme) { [weak self] result in
            guard let self else { return }
            self.isApplying = false
            switch result {
            case .success:
                self.lastResult = .applied
            case .failure(let error):
                self.lastResult = .failed(error.message)
            }
        }
    }

    private func save() {
        do {
            try store.save(library)
        } catch {
            // Editing must never crash; the next successful save rewrites the file.
        }
    }
}
