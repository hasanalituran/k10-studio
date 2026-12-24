import AppKit
import K10BatteryCore

final class StatusMenuController: NSObject, NSMenuDelegate {
    struct MenuContext: Equatable {
        let presentation: MenuPresentation
        let canRefresh: Bool
        let permissionGranted: Bool
        let loginEnabled: Bool
        let displayMode: MenuBarDisplayMode
        let keepAwake: KeepAwakeViewState
        let history: HistoryViewState
        let tooltip: String
    }

    private let item: NSStatusItem
    private let onRefresh: () -> Void
    private let onToggleLogin: () -> Void
    private let onOpenInputMonitoring: () -> Void
    private let onToggleKeepAwake: () -> Void
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    private var context: MenuContext?

    init(
        onRefresh: @escaping () -> Void,
        onToggleLogin: @escaping () -> Void,
        onOpenInputMonitoring: @escaping () -> Void,
        onToggleKeepAwake: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.onRefresh = onRefresh
        self.onToggleLogin = onToggleLogin
        self.onOpenInputMonitoring = onOpenInputMonitoring
        self.onToggleKeepAwake = onToggleKeepAwake
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        super.init()
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func update(_ context: MenuContext) {
        self.context = context
        guard let button = item.button else { return }
        let presentation = context.presentation
        let mode = context.displayMode

        if mode.showsIcon {
            let image = NSImage(systemSymbolName: presentation.iconName, accessibilityDescription: "Battery")
            image?.isTemplate = true
            button.image = image
        } else {
            button.image = nil
        }
        button.appearsDisabled = presentation.isDimmed

        if mode.showsPercent {
            let title = mode.showsIcon ? " " + presentation.title : presentation.title
            if presentation.isLow {
                button.attributedTitle = NSAttributedString(
                    string: title,
                    attributes: [.foregroundColor: NSColor.systemRed]
                )
                button.contentTintColor = .systemRed
            } else {
                // Plain title lets macOS apply the menu bar's active/inactive (other display)
                // dimming and vibrancy. An explicit attributed foreground color stays bright.
                button.title = title
                button.contentTintColor = nil
            }
        } else {
            button.title = ""
            button.attributedTitle = NSAttributedString(string: "")
            button.contentTintColor = nil
        }
        button.toolTip = context.tooltip
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuild(menu)
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let context else { return }
        let presentation = context.presentation
        let keepAwake = context.keepAwake

        addDisabled(presentation.statusLine, to: menu)
        if let detail = presentation.detailLine { addDisabled(detail, to: menu) }
        if let note = presentation.note { addDisabled(note, to: menu) }

        if context.history.points.count >= 2 {
            menu.addItem(.separator())
            let historyItem = NSMenuItem(
                title: context.history.summary ?? "Battery history (24 h)",
                action: nil,
                keyEquivalent: ""
            )
            historyItem.image = Self.sparklineImage(points: context.history.points)
            historyItem.isEnabled = false
            menu.addItem(historyItem)
        }

        menu.addItem(.separator())
        let refresh = NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = context.canRefresh
        menu.addItem(refresh)

        let keepAwakeItem = NSMenuItem(title: "Keep Awake", action: #selector(toggleKeepAwake), keyEquivalent: "")
        keepAwakeItem.target = self
        keepAwakeItem.isEnabled = keepAwake.canToggle && !keepAwake.isBusy
        switch keepAwake.isOn {
        case .some(true): keepAwakeItem.state = .on
        case .some(false): keepAwakeItem.state = .off
        case .none: keepAwakeItem.state = .mixed
        }
        menu.addItem(keepAwakeItem)
        addDisabled(keepAwake.statusLine, to: menu)

        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = context.loginEnabled ? .on : .off
        menu.addItem(login)

        if !context.permissionGranted {
            let grant = NSMenuItem(title: "Grant Input Monitoring…", action: #selector(openInputMonitoring), keyEquivalent: "")
            grant.target = self
            menu.addItem(grant)
        }

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit K10 Battery", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func addDisabled(_ title: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    /// Draws the normalized battery history points as a small template image for a menu item.
    static func sparklineImage(points: [SparklinePoint]) -> NSImage {
        let size = NSSize(width: 160, height: 22)
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }
        let inset: CGFloat = 3
        let width = size.width - inset * 2
        let height = size.height - inset * 2

        let path = NSBezierPath()
        path.lineWidth = 1.6
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        for (index, point) in points.enumerated() {
            let x = inset + CGFloat(point.x) * width
            let y = inset + CGFloat(point.y) * height
            if index == 0 {
                path.move(to: NSPoint(x: x, y: y))
            } else {
                path.line(to: NSPoint(x: x, y: y))
            }
        }
        NSColor.black.setStroke()
        path.stroke()
        image.isTemplate = true
        return image
    }

    @objc private func refreshNow() { onRefresh() }
    @objc private func toggleLogin() { onToggleLogin() }
    @objc private func openInputMonitoring() { onOpenInputMonitoring() }
    @objc private func toggleKeepAwake() { onToggleKeepAwake() }
    @objc private func openSettings() { onOpenSettings() }
    @objc private func quit() { onQuit() }
}
