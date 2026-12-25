import AppKit
import K10BatteryCore

final class StatusMenuController: NSObject, NSMenuDelegate {
    struct MenuContext: Equatable {
        let presentation: MenuPresentation
        let canRefresh: Bool
        let permissionGranted: Bool
        let loginEnabled: Bool
        let displayMode: MenuBarDisplayMode
        let autoSleep: AutoSleepViewState
        let history: HistoryViewState
        let tooltip: String
    }

    private let item: NSStatusItem
    private let onRefresh: () -> Void
    private let onToggleLogin: () -> Void
    private let onOpenInputMonitoring: () -> Void
    private let onMenuWillOpen: () -> Void
    private let onOpenLightingStudio: () -> Void
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    private var context: MenuContext?

    init(
        onRefresh: @escaping () -> Void,
        onToggleLogin: @escaping () -> Void,
        onOpenInputMonitoring: @escaping () -> Void,
        onMenuWillOpen: @escaping () -> Void,
        onOpenLightingStudio: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.onRefresh = onRefresh
        self.onToggleLogin = onToggleLogin
        self.onOpenInputMonitoring = onOpenInputMonitoring
        self.onMenuWillOpen = onMenuWillOpen
        self.onOpenLightingStudio = onOpenLightingStudio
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
        let mode = context.displayMode
        guard mode.showsStatusItem else {
            item.isVisible = false
            return
        }
        item.isVisible = true
        guard let button = item.button else { return }
        let presentation = context.presentation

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
        // Never set `button.toolTip`: on macOS 27.x AppKit can orphan a status-item tooltip
        // window on screen (it sticks mid-screen after the menu closes, especially when the
        // tooltip text changes while the menu is open). Keep the same detail for VoiceOver
        // via accessibility help; the full status is in the menu.
        button.setAccessibilityHelp(context.tooltip)
    }

    func menuWillOpen(_ menu: NSMenu) {
        // Kick a zero-drop live refresh so the battery is current while the menu is open.
        onMenuWillOpen()
        rebuild(menu)
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let context else { return }
        let presentation = context.presentation
        let autoSleep = context.autoSleep

        addDisabled(presentation.statusLine, to: menu)
        if let detail = presentation.detailLine { addDisabled(detail, to: menu) }
        if let note = presentation.note { addDisabled(note, to: menu) }
        // Read-only auto-sleep state lives with the other status lines; the setting itself
        // is changed in Settings… (no Auto-sleep submenu in the menu).
        addDisabled(autoSleep.statusLine, to: menu)

        if context.history.points.count >= 2 {
            menu.addItem(.separator())
            let historyTitle = context.history.summary ?? "Battery history (24 h)"
            menu.addItem(Self.makeInfoItem(
                title: historyTitle,
                image: Self.sparklineImage(points: context.history.points)
            ))
        }

        menu.addItem(.separator())
        let refresh = NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = context.canRefresh
        menu.addItem(refresh)

        menu.addItem(.separator())
        let lightingStudio = NSMenuItem(
            title: "Lighting Studio…",
            action: #selector(openLightingStudio),
            keyEquivalent: "l"
        )
        lightingStudio.target = self
        menu.addItem(lightingStudio)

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

    /// Builds a non-interactive info row rendered with a real label view so it draws in
    /// the normal menu text colour. (A disabled `NSMenuItem` title is dimmed by AppKit on
    /// macOS 27, which made the status lines look blurred; a custom item view is not.)
    private static func makeInfoItem(title: String, image: NSImage? = nil) -> NSMenuItem {
        let font = NSFont.menuFont(ofSize: 0)
        let label = NSTextField(labelWithString: title)
        label.font = font
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.sizeToFit()
        // sizeToFit includes the cell's text insets; add slack so the text never
        // truncates with an ellipsis.
        let labelWidth = ceil(label.frame.width) + 6
        let labelHeight = ceil(label.frame.height)

        let inset: CGFloat = 14
        let spacing: CGFloat = 8
        let imageSize = image?.size ?? .zero
        let imageWidth = image == nil ? 0 : imageSize.width + spacing
        let height = max(22, max(imageSize.height + 2, labelHeight))
        let width = ceil(inset * 2 + imageWidth + labelWidth)
        let row = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))

        var textX = inset
        if let image {
            let imageView = NSImageView(frame: NSRect(
                x: inset,
                y: ((height - imageSize.height) / 2).rounded(),
                width: imageSize.width,
                height: imageSize.height
            ))
            imageView.image = image
            imageView.imageScaling = .scaleNone
            row.addSubview(imageView)
            textX += imageWidth
        }
        label.frame = NSRect(
            x: textX,
            y: ((height - labelHeight) / 2).rounded(),
            width: labelWidth,
            height: labelHeight
        )
        row.addSubview(label)

        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.view = row
        return item
    }

    private func addDisabled(_ title: String, to menu: NSMenu) {
        menu.addItem(Self.makeInfoItem(title: title))
    }

    /// Opens the status-item menu programmatically (used by Settings' Done button to
    /// return to the main menu).
    func openMenu() {
        guard item.isVisible, let button = item.button else { return }
        button.performClick(nil)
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
    @objc private func openLightingStudio() { onOpenLightingStudio() }
    @objc private func openSettings() { onOpenSettings() }
    @objc private func quit() { onQuit() }
}
