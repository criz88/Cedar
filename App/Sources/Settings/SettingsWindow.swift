import AppKit
import SwiftUI
import YuanpinCore

/// The settings window: a toolbar of panes, like most Mac apps' Settings. Switching panes swaps
/// the content at once and lets AppKit animate the window to the new pane's size from a fixed top
/// edge, which is how the system's own settings windows behave. Every pane edits
/// `EngineHost.preferences`, which applies changes immediately.
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    static let shared = SettingsWindowController()

    private struct Pane {
        let id: NSToolbarItem.Identifier
        let title: String
        let symbol: String
        let make: () -> AnyView
    }

    private let panes: [Pane] = [
        Pane(id: .init("general"), title: String(localized: "General"), symbol: "gearshape") { AnyView(GeneralPane()) },
        Pane(id: .init("candidates"), title: String(localized: "Candidates"), symbol: "character.textbox") { AnyView(CandidatesPane()) },
        Pane(id: .init("fuzzy"), title: String(localized: "Fuzzy Pinyin"), symbol: "ear") { AnyView(FuzzyPinyinPane()) },
        Pane(id: .init("dictionary"), title: String(localized: "Dictionary"), symbol: "books.vertical") { AnyView(DictionaryPane()) },
        Pane(id: .init("about"), title: String(localized: "About"), symbol: "info.circle") { AnyView(AboutPane()) },
    ]
    /// Panes are built the first time they are shown.
    private var controllers: [NSToolbarItem.Identifier: NSHostingController<AnyView>] = [:]
    private var current: NSHostingController<AnyView>?

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 300),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.contentView = NSView()
        super.init(window: window)
        let toolbar = NSToolbar(identifier: "settings")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        select(panes[0].id, animate: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(pane: Int? = nil) {
        if let pane, panes.indices.contains(pane) { select(panes[pane].id, animate: window?.isVisible == true) }
        NSApp.activate()
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func toolbarItemClicked(_ sender: NSToolbarItem) {
        select(sender.itemIdentifier, animate: true)
    }

    private func select(_ id: NSToolbarItem.Identifier, animate: Bool) {
        guard let window, let pane = panes.first(where: { $0.id == id }), let content = window.contentView else { return }
        window.toolbar?.selectedItemIdentifier = id
        window.title = pane.title
        let controller = controllers[id] ?? {
            let host = NSHostingController(rootView: AnyView(pane.make().environmentObject(SettingsModel.shared)))
            host.sizingOptions = [.preferredContentSize]
            controllers[id] = host
            return host
        }()
        guard controller !== current else { return }
        current?.view.removeFromSuperview()
        current = controller
        let size = controller.view.fittingSize
        // Pinned to the top edge: while the window grows or shrinks, only its bottom moves.
        controller.view.frame = NSRect(x: 0, y: content.bounds.height - size.height, width: size.width, height: size.height)
        controller.view.autoresizingMask = [.minYMargin]
        content.addSubview(controller.view)
        resize(to: size, animate: animate)
    }

    /// For panes that change height themselves (fuzzy pinyin's list): animate to the new height.
    func fitCurrentPane() {
        DispatchQueue.main.async { [self] in
            guard let view = current?.view else { return }
            view.layoutSubtreeIfNeeded()
            resize(to: view.fittingSize, animate: true)
        }
    }

    private func resize(to size: NSSize, animate: Bool) {
        guard let window, let view = current?.view, size.height > 0 else { return }
        let target = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        var frame = window.frame
        guard abs(frame.height - target.height) > 0.5 || abs(frame.width - target.width) > 0.5 else { return }
        frame.origin.y += frame.height - target.height
        frame.size = target.size
        view.setFrameSize(size)
        window.setFrame(frame, display: true, animate: animate && window.isVisible)
        view.setFrameOrigin(NSPoint(x: 0, y: 0))
        // The animation runs its own event loop; catch up if the pane changed size meanwhile.
        let settled = view.fittingSize
        if settled != size { resize(to: settled, animate: animate) }
    }

    // MARK: NSToolbarDelegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { panes.map(\.id) }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { panes.map(\.id) }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { panes.map(\.id) }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let pane = panes.first(where: { $0.id == id }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = pane.title
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
        item.target = self
        item.action = #selector(toolbarItemClicked(_:))
        return item
    }
}

/// Bridges `EngineHost.preferences` to SwiftUI.
final class SettingsModel: ObservableObject {
    static let shared = SettingsModel()

    @Published private(set) var preferences = EngineHost.shared.preferences

    private init() {
        NotificationCenter.default.addObserver(forName: .preferencesDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.preferences = EngineHost.shared.preferences
        }
    }

    func binding<Value>(_ keyPath: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(
            get: { self.preferences[keyPath: keyPath] },
            set: { EngineHost.shared.preferences[keyPath: keyPath] = $0 }
        )
    }

    /// A toggle for membership of `element` in the set at `keyPath`.
    func binding<Element: Hashable>(_ keyPath: WritableKeyPath<Preferences, Set<Element>>, contains element: Element) -> Binding<Bool> {
        Binding(
            get: { self.preferences[keyPath: keyPath].contains(element) },
            set: { on in
                var set = EngineHost.shared.preferences[keyPath: keyPath]
                if on { set.insert(element) } else { set.remove(element) }
                EngineHost.shared.preferences[keyPath: keyPath] = set
            }
        )
    }
}

// MARK: Panes

private let paneWidth: CGFloat = 520

private struct GeneralPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Picker("Input method", selection: model.binding(\.layout)) {
                    ForEach(Preferences.Layout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if model.preferences.layout.isShuangpin {
                    Toggle("Show typed keys instead of pinyin", isOn: model.binding(\.shuangpinShowsKeys))
                }
            }
            Section {
                Toggle(isOn: model.binding(\.halfWidthPunctuation)) {
                    Text("Use halfwidth punctuation")
                    Text("Shortcut: ⌥⇧H")
                }
            }
            Section("Candidate window") {
                Picker("Font size", selection: model.binding(\.candidateFontSize)) {
                    Text("Same as Pinyin (\(Int(CandidateWindow.systemFontSize)))").tag(Double?.none)
                    ForEach(Preferences.fontSizes, id: \.self) { Text("\(Int($0))").tag(Double?.some($0)) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 330)
    }
}

private struct CandidatesPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: model.binding(\.englishCandidates)) {
                    Text("English words")
                    Text("Typing hello or github also offers the English word.")
                }
                Toggle(isOn: model.binding(\.emojiCandidates)) {
                    Text("Emoji")
                    Text("Typing nihao also offers 👋.")
                }
                Toggle(isOn: model.binding(\.dateTimeCandidates)) {
                    Text("Date and time")
                    Text("Typing riqi, shijian or xingqi offers today's date, the time or the weekday.")
                }
                Toggle(isOn: model.binding(\.nextWordPrediction)) {
                    Text("Show predictions")
                    Text("After a word is entered, suggest the next one. Pick one with a number key.")
                }
            }
            Section("Correct typing mistakes") {
                ForEach(Preferences.Autocorrect.allCases, id: \.self) { rule in
                    Toggle(rule.title, isOn: model.binding(\.autocorrect, contains: rule))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 470)
    }
}

private struct FuzzyPinyinPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        let enabled = model.preferences.fuzzyPinyinEnabled
        Form {
            Section {
                Toggle(isOn: model.binding(\.fuzzyPinyinEnabled)) {
                    Text("Fuzzy Pinyin")
                    Text("Treat these sounds as the same when matching what you type.")
                }
            }
            if enabled {
                Section {
                    ForEach(Preferences.allFuzzyRules, id: \.self) { rule in
                        Toggle(rule.replacingOccurrences(of: "_", with: " = "), isOn: model.binding(\.fuzzyPinyin, contains: rule))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: enabled ? 600 : 110)
        .onChange(of: enabled) { SettingsWindowController.shared.fitCurrentPane() }
    }
}

private struct DictionaryPane: View {
    @EnvironmentObject var model: SettingsModel
    @State private var words: [Engine.UserWord] = []
    @State private var selection = Set<Engine.UserWord>()
    @State private var confirmingReset = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("Learning") {
                Picker("Adjust word frequency", selection: model.binding(\.frequencyMode)) {
                    ForEach(Preferences.FrequencyMode.offered, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle(isOn: model.binding(\.learning)) {
                    Text("Learn new words")
                    Text("Remember sentences and words you pick that are not in the dictionary.")
                }
                Toggle(isOn: model.binding(\.personalContext)) {
                    Text("Learn word combinations")
                    Text("Rank words by what you usually type next to them.")
                }
            }
            Section {
                Table(words, selection: $selection) {
                    TableColumn("Word", value: \.value)
                    TableColumn("Pinyin") { Text($0.key.replacingOccurrences(of: "'", with: " ")) }
                }
                .frame(height: 160)
                HStack {
                    Button("Remove") { remove() }.disabled(selection.isEmpty)
                    Spacer()
                    Button("Reset Learning…", role: .destructive) { confirmingReset = true }
                }
            } header: {
                Text("Learned words")
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 520)
        .onAppear(perform: reload)
        .confirmationDialog("Reset everything Yuanpin has learned?", isPresented: $confirmingReset) {
            Button("Reset Learning", role: .destructive) { perform { try EngineHost.shared.resetLearning() } }
        } message: {
            Text("Learned words and word frequencies are removed. This cannot be undone.")
        }
    }

    private func reload() {
        do {
            words = try EngineHost.shared.userWords()
            error = nil
        } catch let failure {
            error = String(describing: failure)
        }
        selection = selection.intersection(words)
    }

    private func remove() {
        let doomed = selection
        perform { for word in doomed { try EngineHost.shared.remove(word) } }
    }

    private func perform(_ body: () throws -> Void) {
        do { try body(); error = nil } catch let failure { error = String(describing: failure) }
        reload()
    }
}

private struct AboutPane: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: version)
                LabeledContent("Engine", value: "msime-engine \(Engine.version)")
            }
            Section("Data") {
                LabeledContent("Dictionary and emoji", value: "rime-ice · GPL-3.0")
                LabeledContent("Language model", value: "zhwiki · CC BY-SA 4.0")
                LabeledContent("Radicals, strokes, emoji order", value: "Unicode · Unicode License v3")
            }
            Section {
                Text("Yuanpin is free software under the GNU General Public License v3. License texts are in the app bundle under Contents/Resources/Licenses.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 330)
    }
}

// MARK: Titles

extension Preferences.Layout {
    var title: String {
        switch self {
        case .quanpin: String(localized: "Full Pinyin")
        case .xiaohe: String(localized: "Shuangpin – Xiaohe")
        case .ziranma: String(localized: "Shuangpin – Ziranma")
        case .microsoft: String(localized: "Shuangpin – Microsoft")
        case .smartABC: String(localized: "Shuangpin – Smart ABC")
        case .shoudao: String(localized: "Shuangpin – Shoudao")
        }
    }
}

extension Preferences.FrequencyMode {
    /// `linear` with its default step behaves like `promote` without the cap; not worth a choice.
    static let offered: [Self] = [.disabled, .promote, .halve, .pin]

    var title: String {
        switch self {
        case .disabled: String(localized: "Don't adjust")
        case .promote: String(localized: "Move up one place each time")
        case .halve: String(localized: "Move halfway to the top")
        case .pin: String(localized: "Move straight to the top")
        case .linear: String(localized: "Move up step by step")
        }
    }
}

extension Preferences.Autocorrect {
    var title: String {
        switch self {
        case .transposition: String(localized: "Swapped letters")
        case .neighbor: String(localized: "Neighboring keys")
        case .deletion: String(localized: "Missing letters")
        case .insertion: String(localized: "Extra letters")
        }
    }
}

extension Engine.UserWord: @retroactive Identifiable {
    public var id: Self { self }
}
