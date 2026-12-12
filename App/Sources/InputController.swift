import AppKit
import Carbon.HIToolbox
import InputMethodKit
import YuanpinCore

/// IMK entry point, one instance per client text view. IMK always calls in on the main thread;
/// every override forwards to `ClientHandler`.
@objc(YuanpinInputController)
final class InputController: IMKInputController {
    private lazy var handler = ClientHandler(controller: self)

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        handler.activate()
    }

    override func deactivateServer(_ sender: Any!) {
        handler.deactivate(client: sender as? any IMKTextInput)
        super.deactivateServer(sender)
    }

    /// Called when the user clicks elsewhere or the client otherwise forces a commit.
    override func commitComposition(_ sender: Any!) {
        handler.commitRaw(to: sender as? any IMKTextInput)
    }

    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask.keyDown.rawValue)
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event else { return false }
        return handler.handle(event, client: sender as? any IMKTextInput)
    }

    override func menu() -> NSMenu! {
        PreferencesMenu.make(target: self, action: #selector(menuItemSelected(_:)))
    }

    @objc private func menuItemSelected(_ sender: Any?) {
        let item = (sender as? [String: Any])?[kIMKCommandMenuItemName] as? NSMenuItem ?? sender as? NSMenuItem
        guard let item else { return }
        handler.commitRaw(to: nil)
        PreferencesMenu.apply(item)
    }
}

/// Translates between IMK and the shared `InputSession`, and drives the candidate panel.
final class ClientHandler: CandidatePanelDelegate {
    private unowned let controller: IMKInputController
    private var hasMarkedText = false

    init(controller: IMKInputController) {
        self.controller = controller
    }

    private var session: InputSession? { EngineHost.shared.session }
    private var currentClient: (any IMKTextInput)? { controller.client() }

    func activate() {
        EngineHost.shared.start()
        session?.resetContext()
        CandidatePanel.shared.delegate = self
    }

    func deactivate(client: (any IMKTextInput)?) {
        commitRaw(to: client)
        CandidatePanel.shared.hide()
    }

    func handle(_ event: NSEvent, client sender: (any IMKTextInput)?) -> Bool {
        guard event.type == .keyDown, let session, let client = sender ?? currentClient else { return false }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // ⌥⇧H toggles half-width punctuation, same shortcut as the system Chinese input methods.
        if modifiers.subtracting(.capsLock) == [.option, .shift], Int(event.keyCode) == kVK_ANSI_H {
            commitRaw(to: client)
            EngineHost.shared.preferences.halfWidthPunctuation.toggle()
            return true
        }

        if !modifiers.isDisjoint(with: [.command, .control, .option]) {
            // Shortcuts belong to the app; finish an open composition first so nothing is lost.
            if modifiers.contains(.command), session.isComposing { commitRaw(to: client) }
            return false
        }

        // Caps Lock held on (system switching disabled, or long press): type letters as ABC would.
        if modifiers.contains(.capsLock), let chars = event.characters, chars.first?.isLetter == true {
            guard session.isComposing else { return false }
            render(Update(handled: true, commit: session.commitRaw() + chars), client: client)
            return true
        }

        guard let key = Key(event: event) else { return session.isComposing }
        if !session.isComposing {
            session.contextProvider = { [weak client] in client.flatMap(Self.textBeforeCaret) }
        }
        let update = session.handle(key)
        render(update, client: client)
        return update.handled
    }

    func commitRaw(to client: (any IMKTextInput)?) {
        guard let session, session.isComposing, let client = client ?? currentClient else { return }
        render(Update(handled: true, commit: session.commitRaw()), client: client)
    }

    private func render(_ update: Update, client: any IMKTextInput) {
        guard let session else { return }
        let notFound = NSRange(location: NSNotFound, length: NSNotFound)
        if !update.commit.isEmpty {
            client.insertText(update.commit, replacementRange: notFound)
            hasMarkedText = false
        }
        if let composition = session.composition {
            let range = NSRange(location: 0, length: composition.text.utf16.count)
            let attributes = controller.mark(forStyle: kTSMHiliteSelectedRawText, at: range) as? [NSAttributedString.Key: Any]
            let text = NSAttributedString(string: composition.text, attributes: attributes)
            client.setMarkedText(text, selectionRange: NSRange(location: composition.caret, length: 0), replacementRange: notFound)
            hasMarkedText = true
        } else if hasMarkedText {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: notFound)
            hasMarkedText = false
        }
        if let window = session.window {
            CandidatePanel.shared.delegate = self
            CandidatePanel.shared.show(window, below: Self.caretRect(client))
        } else {
            CandidatePanel.shared.hide()
        }
    }

    private static func caretRect(_ client: any IMKTextInput) -> NSRect {
        var rect = NSRect.zero
        client.attributes(forCharacterIndex: 0, lineHeightRectangle: &rect)
        return rect
    }

    private static func textBeforeCaret(_ client: any IMKTextInput) -> String? {
        let selection = client.selectedRange()
        guard selection.location != NSNotFound, selection.location > 0 else { return nil }
        let start = max(0, selection.location - 64)
        var actual = NSRange()
        return client.string(from: NSRange(location: start, length: selection.location - start), actualRange: &actual)
    }

    // MARK: CandidatePanelDelegate

    func candidatePanel(didSelectRow row: Int, column: Int) {
        guard let session, let client = currentClient else { return }
        render(session.select(row: row, column: column), client: client)
    }

    func candidatePanel(didScroll direction: Int) {
        guard let session, let client = currentClient else { return }
        render(session.handle(direction > 0 ? .pageDown : .pageUp), client: client)
    }

    func candidatePanelDidToggleExpansion() {
        guard let session, let client = currentClient else { return }
        render(session.handle(session.window?.isExpanded == true ? .escape : .down), client: client)
    }
}
