import AppKit
import CedarCore

/// A list of personal dictionary entries — words (added or learned) or quick phrases — in a plain
/// AppKit table that fills the pane and scrolls. + adds, double-click edits, − or ⌫ removes.
final class UserWordsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    enum Kind {
        case words, quickPhrases

        var entryKind: String { self == .words ? "pinyin" : "quick_phrase" }
        /// Words also lists the English words the engine learned; those can be removed, not added.
        func rows(_ dictionary: [Engine.UserWord]) -> [PersonalWord] {
            self == .words ? PersonalWord.words(in: dictionary) : PersonalWord.quickPhrases(in: dictionary)
        }
        var valueTitle: String { self == .words ? String(localized: "Word") : String(localized: "Phrase") }
        var keyTitle: String { self == .words ? String(localized: "Pinyin") : String(localized: "Abbreviation") }
        var empty: String { self == .words ? String(localized: "No words yet") : String(localized: "No quick phrases yet") }
    }

    private let kind: Kind
    private var dictionary: [Engine.UserWord] = []
    private var words: [PersonalWord] = []
    private let table = NSTableView()
    private let emptyLabel = NSTextField(labelWithString: "")
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private let buttons = NSSegmentedControl()

    init(kind: Kind) {
        self.kind = kind
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        table.style = .inset
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(editClicked)
        for (id, title, width) in [("value", kind.valueTitle, 240.0), ("key", kind.keyTitle, 200.0)] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = width
            column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
            table.addTableColumn(column)
        }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        emptyLabel.stringValue = kind.empty
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        errorLabel.textColor = .systemRed

        // The +/− pair under macOS lists.
        buttons.segmentStyle = .smallSquare
        buttons.trackingMode = .momentary
        buttons.segmentCount = 2
        buttons.setImage(NSImage(systemSymbolName: "plus", accessibilityDescription: String(localized: "Add")), forSegment: 0)
        buttons.setImage(NSImage(systemSymbolName: "minus", accessibilityDescription: String(localized: "Remove")), forSegment: 1)
        buttons.setWidth(28, forSegment: 0)
        buttons.setWidth(28, forSegment: 1)
        buttons.target = self
        buttons.action = #selector(buttonClicked)
        var barViews: [NSView] = [buttons, errorLabel, NSView()]
        if kind == .words {
            barViews.append(NSButton(title: String(localized: "Reset Learning…"), target: self, action: #selector(confirmReset)))
        }
        let bar = NSStackView(views: barViews)
        bar.orientation = .horizontal
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)

        let root = NSView()
        for view in [scroll, emptyLabel, bar] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -12),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
        view = root
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        reload()
    }

    private func reload() {
        do {
            dictionary = try EngineHost.shared.userWords()
            errorLabel.stringValue = ""
        } catch {
            dictionary = []
            errorLabel.stringValue = String(describing: error)
        }
        words = kind.rows(dictionary)
        sort()
        table.reloadData()
        emptyLabel.isHidden = !words.isEmpty
        updateButtons()
    }

    private func updateButtons() {
        buttons.setEnabled(!table.selectedRowIndexes.isEmpty, forSegment: 1)
    }

    private func sort() {
        guard let descriptor = table.sortDescriptors.first else { return }
        let ascending = descriptor.ascending
        words.sort { a, b in
            let (x, y) = descriptor.key == "key" ? (a.key, b.key) : (a.value, b.value)
            return (x.localizedStandardCompare(y) == .orderedAscending) == ascending
        }
    }

    @objc private func buttonClicked() {
        if buttons.selectedSegment == 0 { presentEditor(for: nil) } else { removeSelected() }
    }

    @objc private func editClicked() {
        guard table.clickedRow >= 0, words[table.clickedRow].entry?.kind == kind.entryKind else { return }
        presentEditor(for: words[table.clickedRow])
    }

    private func presentEditor(for word: PersonalWord?) {
        let editor = UserWordEditor(kind: kind, editing: word?.entry) { [weak self] replacement in
            guard let self else { return }
            let edits = word?.replacing(with: replacement, in: dictionary) ?? [Engine.Edit(previous: nil, replacement: replacement)]
            perform { try EngineHost.shared.edit(edits) }
        }
        presentAsSheet(editor)
    }

    private func removeSelected() {
        let doomed = table.selectedRowIndexes.map { words[$0] }
        guard !doomed.isEmpty else { return }
        perform { try EngineHost.shared.edit(PersonalWord.removing(doomed, from: dictionary)) }
    }

    @objc private func confirmReset() {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Reset everything Cedar has learned?")
        alert.informativeText = String(localized: "Learned words and word frequencies are removed. This cannot be undone.")
        alert.addButton(withTitle: String(localized: "Reset Learning")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.perform { try EngineHost.shared.resetLearning() }
        }
    }

    private func perform(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            errorLabel.stringValue = (error as? Engine.Failure)?.message ?? String(describing: error)
        }
        table.deselectAll(nil)
        reload()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 { removeSelected() } else { super.keyDown(with: event) }
    }

    // MARK: NSTableViewDataSource, NSTableViewDelegate

    func numberOfRows(in tableView: NSTableView) -> Int { words.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column else { return nil }
        let cell = tableView.makeView(withIdentifier: column.identifier, owner: self) as? NSTableCellView ?? {
            let cell = NSTableCellView()
            cell.identifier = column.identifier
            let text = NSTextField(labelWithString: "")
            text.translatesAutoresizingMaskIntoConstraints = false
            text.lineBreakMode = .byTruncatingTail
            cell.addSubview(text)
            cell.textField = text
            NSLayoutConstraint.activate([
                text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }()
        let word = words[row]
        cell.textField?.stringValue = column.identifier.rawValue == "key" ? word.key : word.value
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        sort()
        tableView.reloadData()
    }
}

/// The sheet for adding or editing one entry. The engine checks it as it is typed, with the same
/// rules it applies when saving, and Add stays off until it passes.
private final class UserWordEditor: NSViewController, NSTextFieldDelegate {
    private let kind: UserWordsViewController.Kind
    private let original: Engine.UserWord?
    private let onSave: (Engine.UserWord) -> Void
    private let valueField = NSTextField()
    private let keyField = NSTextField()
    private let message = NSTextField(wrappingLabelWithString: "")
    private lazy var saveButton = NSButton(title: original == nil ? String(localized: "Add") : String(localized: "Save"),
                                           target: self, action: #selector(save))
    private var normalized: Engine.UserWord?

    init(kind: UserWordsViewController.Kind, editing word: Engine.UserWord?, onSave: @escaping (Engine.UserWord) -> Void) {
        self.kind = kind
        original = word
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        valueField.placeholderString = kind == .words ? "青杉" : "北京市海淀区…"
        keyField.placeholderString = kind == .words ? "qing shan" : "dz"
        valueField.stringValue = original?.value ?? ""
        keyField.stringValue = original.map { $0.key.replacingOccurrences(of: "'", with: " ") } ?? ""
        for field in [valueField, keyField] {
            field.delegate = self
            field.widthAnchor.constraint(equalToConstant: 260).isActive = true
        }
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        message.preferredMaxLayoutWidth = 340
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: kind.valueTitle + ":"), valueField],
            [NSTextField(labelWithString: kind.keyTitle + ":"), keyField],
            [NSGridCell.emptyContentView, message],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 10
        saveButton.keyEquivalent = "\r"
        let cancel = NSButton(title: String(localized: "Cancel"), target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views: [NSView(), cancel, saveButton])
        let stack = NSStackView(views: [grid, buttons])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
        ])
        view = root
        validate()
    }

    func controlTextDidChange(_ obj: Notification) { validate() }

    private func validate() {
        let entry = Engine.UserWord(kind: kind.entryKind, key: keyField.stringValue.trimmingCharacters(in: .whitespaces),
                                    value: valueField.stringValue.trimmingCharacters(in: .whitespaces), weight: original?.weight)
        guard !entry.key.isEmpty, !entry.value.isEmpty else {
            normalized = nil
            message.stringValue = kind == .words
                ? String(localized: "Pinyin in full syllables, separated by spaces.")
                : String(localized: "Type the abbreviation while composing to get the phrase as the first candidate.")
            message.textColor = .secondaryLabelColor
            saveButton.isEnabled = false
            return
        }
        do {
            normalized = try Engine.validate(entry)
            message.stringValue = kind == .words ? normalized!.key.replacingOccurrences(of: "'", with: " ") : ""
            message.textColor = .secondaryLabelColor
        } catch {
            normalized = nil
            // The engine's reasons are English; for words the one that matters is incomplete pinyin.
            message.stringValue = kind == .words
                ? String(localized: "Pinyin in full syllables, separated by spaces.")
                : (error as? Engine.Failure)?.message ?? String(describing: error)
            message.textColor = .systemRed
        }
        saveButton.isEnabled = normalized != nil
    }

    @objc private func save() {
        guard let normalized else { return }
        dismiss(nil)
        onSave(normalized)
    }

    @objc private func cancel() { dismiss(nil) }
}
