import AppKit
import K10BatteryCore

final class StatusMenuController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let onRefresh: () -> Void
    private let onToggleLogin: () -> Void
    private let onOpenInputMonitoring: () -> Void
    private let onQuit: () -> Void

    private var presentation: MenuPresentation?
    private var canRefresh = false
    private var permissionGranted = false
    private var loginEnabled = false

    init(
        onRefresh: @escaping () -> Void,
        onToggleLogin: @escaping () -> Void,
        onOpenInputMonitoring: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.onRefresh = onRefresh
        self.onToggleLogin = onToggleLogin
        self.onOpenInputMonitoring = onOpenInputMonitoring
        self.onQuit = onQuit
        super.init()
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func update(
        _ presentation: MenuPresentation,
        canRefresh: Bool,
        permissionGranted: Bool,
        loginEnabled: Bool,
        tooltip: String
    ) {
        self.presentation = presentation
        self.canRefresh = canRefresh
        self.permissionGranted = permissionGranted
        self.loginEnabled = loginEnabled
        guard let button = item.button else { return }

        let image = NSImage(systemSymbolName: presentation.iconName, accessibilityDescription: "Battery")
        image?.isTemplate = true
        button.image = image
        button.appearsDisabled = presentation.isDimmed

        let title = " " + presentation.title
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
        button.toolTip = tooltip
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuild(menu)
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let presentation else { return }

        addDisabled(presentation.statusLine, to: menu)
        if let detail = presentation.detailLine { addDisabled(detail, to: menu) }
        if let note = presentation.note { addDisabled(note, to: menu) }

        menu.addItem(.separator())
        let refresh = NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = canRefresh
        menu.addItem(refresh)

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = loginEnabled ? .on : .off
        menu.addItem(login)

        if !permissionGranted {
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

    @objc private func refreshNow() { onRefresh() }
    @objc private func toggleLogin() { onToggleLogin() }
    @objc private func openInputMonitoring() { onOpenInputMonitoring() }
    @objc private func quit() { onQuit() }
}
