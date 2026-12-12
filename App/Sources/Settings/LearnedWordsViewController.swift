import AppKit
import YuanpinCore

/// The words the engine has learned, in a plain AppKit table that fills the pane and scrolls.
/// Remove deletes the selection (also ⌫); Reset Learning forgets everything after confirmation.
final class LearnedWordsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private var words: [Engine.UserWord] = []
    private let table = NSTableView()
    private let emptyLabel = NSTextField(labelWithString: String(localized: "No learned words yet"))
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private lazy var removeButton = NSButton(title: String(localized: "Remove"), target: self, action: #selector(removeSelected))

    override func loadView() {
        table.style = .inset
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        for (id, title, width) in [("word", String(localized: "Word"), 220.0), ("pinyin", String(localized: "Pinyin"), 260.0)] {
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
        scroll.automaticallyAdjustsContentInsets = false

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        errorLabel.textColor = .systemRed
        removeButton.isEnabled = false
        let reset = NSButton(title: String(localized: "Reset Learning…"), target: self, action: #selector(confirmReset))
        let bar = NSStackView(views: [removeButton, errorLabel, NSView(), reset])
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
            words = try EngineHost.shared.userWords()
            errorLabel.stringValue = ""
        } catch {
            words = []
            errorLabel.stringValue = String(describing: error)
        }
        sort()
        table.reloadData()
        emptyLabel.isHidden = !words.isEmpty
        removeButton.isEnabled = !table.selectedRowIndexes.isEmpty
    }

    private func sort() {
        guard let descriptor = table.sortDescriptors.first else { return }
        let ascending = descriptor.ascending
        words.sort { a, b in
            let (x, y) = descriptor.key == "pinyin" ? (a.key, b.key) : (a.value, b.value)
            return ascending ? x.localizedStandardCompare(y) == .orderedAscending : x.localizedStandardCompare(y) == .orderedDescending
        }
    }

    @objc private func removeSelected() {
        let doomed = table.selectedRowIndexes.map { words[$0] }
        guard !doomed.isEmpty else { return }
        perform { for word in doomed { try EngineHost.shared.remove(word) } }
    }

    @objc private func confirmReset() {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Reset everything Yuanpin has learned?")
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
            errorLabel.stringValue = String(describing: error)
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
        cell.textField?.stringValue = column.identifier.rawValue == "pinyin" ? word.key.replacingOccurrences(of: "'", with: " ") : word.value
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        removeButton.isEnabled = !table.selectedRowIndexes.isEmpty
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        sort()
        tableView.reloadData()
    }
}
