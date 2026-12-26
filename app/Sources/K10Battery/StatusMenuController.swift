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
    private let onResetInputMonitoring: () -> Void
    private let onMenuWillOpen: () -> Void
    private let onOpenLightingStudio: () -> Void
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    private var context: MenuContext?
    private var isMenuOpen = false

    init(
        onRefresh: @escaping () -> Void,
        onToggleLogin: @escaping () -> Void,
        onOpenInputMonitoring: @escaping () -> Void,
        onResetInputMonitoring: @escaping () -> Void,
        onMenuWillOpen: @escaping () -> Void,
        onOpenLightingStudio: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.onRefresh = onRefresh
        self.onToggleLogin = onToggleLogin
        self.onOpenInputMonitoring = onOpenInputMonitoring
        self.onResetInputMonitoring = onResetInputMonitoring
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
        updateStatusItem(context)
        if isMenuOpen, let menu = item.menu {
            rebuild(menu)
        }
    }

    private func updateStatusItem(_ context: MenuContext) {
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
        isMenuOpen = true
        rebuild(menu)
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let context else { return }
        let presentation = context.presentation
        let autoSleep = context.autoSleep

        addDisabled(presentation.statusLine, to: menu)
        if let detail = presentation.detailLine { addDisabled(detail, to: menu) }
        if let note = presentation.note { addDisabled(note, to: menu) }
        if let caveat = presentation.caveat { addDisabled(caveat, to: menu) }
        // Read-only auto-sleep state lives with the other status lines; the setting itself
        // is changed in Settings (no Auto-sleep submenu in the menu).
        addDisabled(autoSleep.statusLine, to: menu)

        var historyGraph: HistoryGraphView?
        if context.history.points.count >= 2 {
            menu.addItem(.separator())
            let historyTitle = context.history.summary ?? "Battery history (24 h)"
            addDisabled(historyTitle, to: menu)
            // A real menu separator under the heading, so it matches the other separators.
            menu.addItem(.separator())
            let view = HistoryGraphView(points: context.history.points)
            historyGraph = view
            let graphItem = NSMenuItem(title: "Battery history graph", action: nil, keyEquivalent: "")
            graphItem.isEnabled = false
            graphItem.view = view
            menu.addItem(graphItem)
        }

        menu.addItem(.separator())
        let refresh = NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = context.canRefresh
        menu.addItem(refresh)

        menu.addItem(.separator())
        let lightingStudio = NSMenuItem(
            title: "Lighting Studio",
            action: #selector(openLightingStudio),
            keyEquivalent: "l"
        )
        lightingStudio.target = self
        menu.addItem(lightingStudio)

        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings", action: #selector(openSettings), keyEquivalent: ",")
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

            let reset = NSMenuItem(
                title: "Reset Input Monitoring Permission…",
                action: #selector(resetInputMonitoring),
                keyEquivalent: ""
            )
            reset.target = self
            menu.addItem(reset)
        }

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit K10 Studio", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        // AppKit sizes the menu after all items; stretch the history graph across the
        // full inner menu width (~14 pt is the menu's horizontal padding around views).
        if let historyGraph {
            menu.update()
            let fullWidth = menu.size.width - 14
            if fullWidth > historyGraph.frame.width {
                historyGraph.frame.size.width = fullWidth
                historyGraph.needsDisplay = true
                menu.update()
            }
        }
    }

    /// Builds a non-interactive info row rendered with a real label view so it draws in
    /// the normal menu text colour. (A disabled `NSMenuItem` title is dimmed by AppKit on
    /// macOS 27, which made the status lines look blurred; a custom item view is not.)
    private static func makeInfoItem(title: String) -> NSMenuItem {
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

        // Align info rows with the clickable items' title column (past the icon gutter).
        let inset = MenuLayout.leadingInset
        let height = max(22, labelHeight)
        let width = ceil(inset + labelWidth + MenuLayout.trailingInset)
        let row = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        label.frame = NSRect(
            x: inset,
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

    @objc private func refreshNow() { onRefresh() }
    @objc private func toggleLogin() { onToggleLogin() }
    @objc private func openInputMonitoring() { onOpenInputMonitoring() }
    @objc private func resetInputMonitoring() { onResetInputMonitoring() }
    @objc private func openLightingStudio() { onOpenLightingStudio() }
    @objc private func openSettings() { onOpenSettings() }
    @objc private func quit() { onQuit() }
}

/// Shared column insets: text starts at the clickable items' title column, and the
/// trailing edge matches the key-equivalent column / info rows.
private enum MenuLayout {
    static let leadingInset: CGFloat = 29
    static let trailingInset: CGFloat = 10
}

/// Non-interactive sparkline row drawn to the full width of the menu item view, with
/// dotted percentage reference lines and a right-side axis label column (right-aligned
/// with the key equivalents).
private final class HistoryGraphView: NSView {
    private let points: [SparklinePoint]

    private static let topInset: CGFloat = 8
    private static let bottomInset: CGFloat = 4
    private static let graphHeight: CGFloat = 36
    private static let graphVerticalPadding: CGFloat = 2
    private static let axisLabelGap: CGFloat = 4
    private static let labelFont = NSFont.systemFont(ofSize: 8.5, weight: .medium)
    private static let totalHeight: CGFloat = topInset + graphHeight + bottomInset

    init(points: [SparklinePoint]) {
        self.points = points
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: Self.totalHeight))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let left = MenuLayout.leadingInset
        let right = bounds.width - MenuLayout.trailingInset
        let graphTop = Self.topInset
        let labelAttributes: [NSAttributedString.Key: Any] = [
            .font: Self.labelFont,
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let labelWidth = ([100, 50, 0].map { "\($0)%" as NSString }
            .map { $0.size(withAttributes: labelAttributes).width }
            .max() ?? 0)
        let graphWidth = max(1, right - left - labelWidth - Self.axisLabelGap)
        let usableHeight = Self.graphHeight - Self.graphVerticalPadding * 2
        func y(forPercent percent: CGFloat) -> CGFloat {
            graphTop + Self.graphVerticalPadding + (1 - percent / 100) * usableHeight
        }

        // Dotted reference lines at 0/25/50/75/100 %, with a right-aligned axis.
        for level in [CGFloat(0), 25, 50, 75, 100] {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: left, y: y(forPercent: level)))
            line.line(to: NSPoint(x: left + graphWidth, y: y(forPercent: level)))
            line.lineWidth = 1
            line.setLineDash([2, 3], count: 2, phase: 0)
            NSColor.separatorColor.withAlphaComponent(level == 50 ? 0.75 : 0.5).setStroke()
            line.stroke()
        }

        for level in [100, 50, 0] {
            let text = "\(level)%" as NSString
            let size = text.size(withAttributes: labelAttributes)
            let labelY = min(
                max(y(forPercent: CGFloat(level)) - size.height / 2, graphTop),
                graphTop + Self.graphHeight - size.height
            )
            text.draw(
                at: NSPoint(x: right - size.width, y: labelY),
                withAttributes: labelAttributes
            )
        }

        guard points.count >= 2 else { return }
        let path = NSBezierPath()
        path.lineWidth = 1.6
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        for (index, point) in points.enumerated() {
            let x = left + CGFloat(point.x) * graphWidth
            let pointY = graphTop + Self.graphVerticalPadding + (1 - CGFloat(point.y)) * usableHeight
            if index == 0 {
                path.move(to: NSPoint(x: x, y: pointY))
            } else {
                path.line(to: NSPoint(x: x, y: pointY))
            }
        }
        NSColor.labelColor.setStroke()
        path.stroke()
    }
}
