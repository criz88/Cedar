import AppKit
import SwiftUI
import CedarCore

/// Cedar Settings, laid out like System Settings: a sidebar of sections and a detail area.
///
/// The window is AppKit (split view, sidebar, menus, lists); simple option pages are SwiftUI
/// grouped forms, the only way to get System Settings' grouped look. It runs in its own process
/// (`--settings`), a regular app with a Dock icon and menu bar, quitting when the window closes.
final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    static let shared = SettingsWindowController()
    static let size = NSSize(width: 720, height: 540)
    static let sidebarWidth: CGFloat = 220

    struct Section {
        let title: String
        let icon: String
        let color: NSColor
        let make: () -> NSViewController
    }

    static let sections: [Section] = [
        Section(title: String(localized: "General"), icon: "Settings01", color: .systemGray) { form(GeneralPane()) },
        Section(title: String(localized: "Candidates"), icon: "AlphabetChinese", color: .systemBlue) { form(CandidatesPane()) },
        Section(title: String(localized: "Punctuation"), icon: "QuoteDown", color: .systemIndigo) { form(PunctuationPane()) },
        Section(title: String(localized: "Fuzzy Pinyin"), icon: "Ear", color: .systemOrange) { form(FuzzyPinyinPane()) },
        Section(title: String(localized: "Learning"), icon: "Books01", color: .systemGreen) { form(LearningPane()) },
        Section(title: String(localized: "Words"), icon: "BookOpen01", color: .systemTeal) { UserWordsViewController(kind: .words) },
        Section(title: String(localized: "Quick Phrases"), icon: "Flash", color: .systemPink) { UserWordsViewController(kind: .quickPhrases) },
    ]

    private static func form(_ view: some View) -> NSViewController {
        NSHostingController(rootView: view.environmentObject(SettingsModel.shared))
    }

    private let detail = DetailViewController()
    private let sidebar = SidebarViewController()

    private init() {
        let split = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.canCollapse = false
        sidebarItem.minimumThickness = Self.sidebarWidth
        sidebarItem.maximumThickness = Self.sidebarWidth
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(NSSplitViewItem(viewController: detail))

        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.contentViewController = split
        window.setContentSize(Self.size)
        // Fixed width, free height; the green button stretches to the screen's height (no full
        // screen), like System Settings.
        window.contentMinSize = NSSize(width: Self.size.width, height: 420)
        window.contentMaxSize = NSSize(width: Self.size.width, height: .greatestFiniteMagnitude)
        window.collectionBehavior.insert(.fullScreenNone)
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("CedarSettings")
        // A saved frame keeps its position and height; the width is always the fixed one.
        let restored = window.frame
        window.setFrame(NSRect(x: restored.minX, y: restored.minY, width: window.frameRect(forContentRect: NSRect(origin: .zero, size: Self.size)).width,
                               height: restored.height), display: false)
        super.init(window: window)
        window.delegate = self
        let toolbar = NSToolbar(identifier: "settings")
        toolbar.delegate = self
        // Without labels the unified toolbar is 52pt, the System Settings height (66pt with them).
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        sidebar.onSelect = { [weak self] index in self?.select(index) }
        select(0)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(section: Int? = nil) {
        if let section, Self.sections.indices.contains(section) { sidebar.select(section) }
        NSApp.setActivationPolicy(.regular)
        AppMenu.install()
        if window?.isVisible != true, window?.isMiniaturized != true,
           UserDefaults.standard.string(forKey: "NSWindow Frame CedarSettings") == nil {
            window?.center()
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func select(_ index: Int) {
        let section = Self.sections[index]
        window?.title = section.title
        detail.show(key: index, make: section.make)
    }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame: NSRect) -> NSRect {
        guard let screen = window.screen?.visibleFrame else { return window.frame }
        return NSRect(x: window.frame.minX, y: screen.minY, width: window.frame.width, height: screen.height)
    }

    // The window title sits in the toolbar over the detail area, as in System Settings.
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }

}

/// Hosts one section's controller at a time; each is built on first use and kept. Panes fill the
/// whole area, under the toolbar, so they scroll beneath its glass.
private final class DetailViewController: NSViewController {
    private var controllers: [Int: NSViewController] = [:]
    private var current: NSViewController?

    override func loadView() { view = NSView() }

    func show(key: Int, make: () -> NSViewController) {
        let controller = controllers[key] ?? make()
        controllers[key] = controller
        guard controller !== current else { return }
        current?.view.removeFromSuperview()
        current?.removeFromParent()
        addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        current = controller
    }
}

/// The section list: System Settings-style rows with a coloured icon tile.
private final class SidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let table = NSTableView()
    var onSelect: ((Int) -> Void)?
    /// Icon inset in a row, set so the icon column centres under the close button.
    private var iconLeading: CGFloat = 4

    override func loadView() {
        table.style = .sourceList
        table.headerView = nil
        table.rowHeight = 30
        table.addTableColumn(NSTableColumn(identifier: .init("section")))
        table.dataSource = self
        table.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        view = scroll
        table.selectRowIndexes([0], byExtendingSelection: false)
    }

    func select(_ index: Int) {
        table.selectRowIndexes([index], byExtendingSelection: false)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        alignIconsWithTrafficLights()
    }

    private func alignIconsWithTrafficLights() {
        guard let close = view.window?.standardWindowButton(.closeButton),
              let cell = table.view(atColumn: 0, row: 0, makeIfNecessary: false) else { return }
        let lightX = close.convert(NSPoint(x: close.bounds.midX, y: 0), to: nil).x
        let cellX = cell.convert(NSPoint.zero, to: nil).x
        let leading = (lightX - cellX - 11).rounded()
        guard abs(leading - iconLeading) > 0.5 else { return }
        iconLeading = leading
        let selected = table.selectedRowIndexes
        table.reloadData()
        table.selectRowIndexes(selected, byExtendingSelection: false)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { SettingsWindowController.sections.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let section = SettingsWindowController.sections[row]
        let cell = NSTableCellView()
        let icon = NSImageView(image: Self.tile(section.icon, color: section.color))
        let label = NSTextField(labelWithString: section.title)
        for view in [icon, label] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
        }
        cell.imageView = icon
        cell.textField = label
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: iconLeading),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if table.selectedRow >= 0 { onSelect?(table.selectedRow) }
    }

    /// A rounded colour tile with the Hugeicons glyph in white, like System Settings' sidebar icons.
    static func tile(_ name: String, color: NSColor) -> NSImage {
        let glyph = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Icons").flatMap(NSImage.init(contentsOf:))
        return NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5.5, yRadius: 5.5).fill()
            guard let glyph else { return true }
            let inner = rect.insetBy(dx: 3.5, dy: 3.5)
            let white = NSImage(size: inner.size, flipped: false) { r in
                glyph.draw(in: r)
                NSColor.white.set()
                r.fill(using: .sourceAtop)
                return true
            }
            white.draw(in: inner)
            return true
        }
    }
}

/// The Settings app's menu bar: About, Hide, Edit, Window, Quit (the input method, a separate
/// process, keeps running).
enum AppMenu {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        let name = Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String ?? "Cedar"
        let main = NSMenu()

        let app = NSMenu(title: name)
        app.addItem(withTitle: String(localized: "About \(name)"), action: #selector(AppMenuActions.about), keyEquivalent: "").target = AppMenuActions.shared
        app.addItem(withTitle: String(localized: "Check for Updates…"), action: #selector(AppMenuActions.checkForUpdates), keyEquivalent: "").target = AppMenuActions.shared
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Hide \(name)"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: String(localized: "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: String(localized: "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Quit Settings"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu(app))

        let edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu(edit))

        let window = NSMenu(title: String(localized: "Window"))
        window.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(submenu(window))
        NSApp.windowsMenu = window

        NSApp.mainMenu = main
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

final class AppMenuActions: NSObject {
    static let shared = AppMenuActions()

    @objc func about() {
        let credits = NSMutableAttributedString()
        let lines = [
            "msime-engine \(Engine.version)",
            "rime-ice · GPL-3.0   zhwiki · CC BY-SA 4.0",
            "Unicode · Unicode License v3   Hugeicons · MIT",
            "",
            String(localized: "Cedar is free software under the GNU General Public License v3. License texts are in the app bundle under Contents/Resources/Licenses."),
        ]
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        credits.append(NSAttributedString(string: lines.joined(separator: "\n"), attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate()
    }

    @objc func checkForUpdates() {
        SettingsWindowController.shared.show(section: 0)
        UpdateManager.shared.checkForUpdates(userInitiated: true)
    }
}
