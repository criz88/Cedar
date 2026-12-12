import AppKit
import SwiftUI
import YuanpinCore

/// Yuanpin Settings, laid out like System Settings: a sidebar of sections and a detail area.
///
/// The window is AppKit (split view, sidebar, menus, lists); simple option pages are SwiftUI
/// grouped forms, the only way to get System Settings' grouped look. While it is open the IME
/// process behaves like an app — Dock icon, menu bar with About — and goes back to the background
/// when it closes.
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()

    struct Section {
        let title: String
        let icon: String
        let color: NSColor
        let make: () -> NSViewController
    }

    static let sections: [Section] = [
        Section(title: String(localized: "General"), icon: "Settings01", color: .systemGray) { form(GeneralPane()) },
        Section(title: String(localized: "Candidates"), icon: "AlphabetChinese", color: .systemBlue) { form(CandidatesPane()) },
        Section(title: String(localized: "Fuzzy Pinyin"), icon: "Ear", color: .systemOrange) { form(FuzzyPinyinPane()) },
        Section(title: String(localized: "Learning"), icon: "Books01", color: .systemGreen) { form(LearningPane()) },
        Section(title: String(localized: "Learned words"), icon: "BookOpen01", color: .systemTeal) { LearnedWordsViewController() },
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
        sidebarItem.minimumThickness = 200
        sidebarItem.maximumThickness = 260
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(NSSplitViewItem(viewController: detail))

        let window = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                    backing: .buffered, defer: true)
        window.contentViewController = split
        window.setContentSize(NSSize(width: 760, height: 540))
        window.contentMinSize = NSSize(width: 640, height: 420)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("YuanpinSettings")
        super.init(window: window)
        window.delegate = self
        sidebar.onSelect = { [weak self] index in self?.select(index) }
        select(0)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(section: Int? = nil) {
        if let section, Self.sections.indices.contains(section) { sidebar.select(section) }
        NSApp.setActivationPolicy(.regular)
        AppMenu.install()
        NSApp.activate()
        if window?.isVisible != true, UserDefaults.standard.string(forKey: "NSWindow Frame YuanpinSettings") == nil {
            window?.center()
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func select(_ index: Int) {
        let section = Self.sections[index]
        window?.title = section.title
        detail.title = section.title
        detail.show(key: index, make: section.make)
    }

    func windowWillClose(_ notification: Notification) {
        // Back to a background input method: no Dock icon, no menu bar.
        DispatchQueue.main.async { NSApp.setActivationPolicy(.accessory) }
    }
}

/// A window whose title bar is `headerHeight` tall with the traffic lights centred in it. The
/// standard toolbar styles are fixed heights (unified is too tall, compact too short), so there is
/// no toolbar: the title bar is transparent, the header is drawn by the panes' container, and the
/// buttons are re-centred whenever AppKit lays the title bar out.
final class SettingsWindow: NSWindow {
    static let headerHeight: CGFloat = 52

    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
    }

    override func layoutIfNeeded() {
        super.layoutIfNeeded()
        centreTrafficLights()
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        centreTrafficLights()
    }

    private func centreTrafficLights() {
        guard let close = standardWindowButton(.closeButton), let titlebar = close.superview,
              let container = titlebar.superview, !styleMask.contains(.fullScreen) else { return }
        let height = Self.headerHeight
        if container.frame.height != height {
            container.frame = NSRect(x: 0, y: frame.height - height, width: frame.width, height: height)
            titlebar.frame = container.bounds
        }
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = standardWindowButton(type) else { continue }
            let y = ((height - button.frame.height) / 2).rounded()
            if button.frame.origin.y != y { button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: y)) }
        }
    }
}

/// The header with the section title, above one section's controller at a time; each controller
/// is built on first use and kept.
private final class DetailViewController: NSViewController {
    private var controllers: [Int: NSViewController] = [:]
    private var current: NSViewController?
    private let titleLabel = NSTextField(labelWithString: "")
    private let body = NSView()

    override var title: String? {
        didSet { titleLabel.stringValue = title ?? "" }
    }

    override func loadView() {
        let root = NSView()
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .labelColor
        for view in [titleLabel, body] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            titleLabel.centerYAnchor.constraint(equalTo: root.topAnchor, constant: SettingsWindow.headerHeight / 2),
            body.topAnchor.constraint(equalTo: root.topAnchor, constant: SettingsWindow.headerHeight),
            body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])
        view = root
    }

    func show(key: Int, make: () -> NSViewController) {
        _ = view
        let controller = controllers[key] ?? make()
        controllers[key] = controller
        guard controller !== current else { return }
        current?.view.removeFromSuperview()
        current?.removeFromParent()
        addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: body.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            controller.view.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: body.trailingAnchor),
        ])
        current = controller
    }
}

/// The section list: System Settings-style rows with a coloured icon tile.
private final class SidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let table = NSTableView()
    var onSelect: ((Int) -> Void)?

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
        // The list starts below the window's header, level with the panes.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: SettingsWindow.headerHeight, left: 0, bottom: 0, right: 0)
        view = scroll
        table.selectRowIndexes([0], byExtendingSelection: false)
    }

    func select(_ index: Int) {
        table.selectRowIndexes([index], byExtendingSelection: false)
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
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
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

/// The menu bar while Settings is open: About, Hide, Edit, Window, and ⌘Q closing Settings
/// (the input method itself keeps running).
enum AppMenu {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        let name = Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String ?? "Yuanpin"
        let main = NSMenu()

        let app = NSMenu(title: name)
        app.addItem(withTitle: String(localized: "About \(name)"), action: #selector(AppMenuActions.about), keyEquivalent: "").target = AppMenuActions.shared
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Hide \(name)"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: String(localized: "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: String(localized: "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Quit Settings"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "q")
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
            String(localized: "Yuanpin is free software under the GNU General Public License v3. License texts are in the app bundle under Contents/Resources/Licenses."),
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
}
