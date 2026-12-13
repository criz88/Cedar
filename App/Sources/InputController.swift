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

    /// IMK reports the input mode (Simplified or Traditional) the user switched to.
    override func setValue(_ value: Any!, forTag tag: Int, client sender: Any!) {
        if tag == kTextServiceInputModePropertyTag, let mode = value as? String {
            handler.select(mode: mode, client: sender as? any IMKTextInput)
        }
        super.setValue(value, forTag: tag, client: sender)
    }

    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask.keyDown.rawValue)
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event else { return false }
        return handler.handle(event, client: sender as? any IMKTextInput)
    }

    override func menu() -> NSMenu! {
        PreferencesMenu.make(target: self, action: #selector(menuItemSelected(_:)),
                             canForget: EngineHost.shared.session?.isComposing == true)
    }

    @objc private func menuItemSelected(_ sender: Any?) {
        let item = (sender as? [String: Any])?[kIMKCommandMenuItemName] as? NSMenuItem ?? sender as? NSMenuItem
        guard let item else { return }
        if PreferencesMenu.isForget(item) { return handler.forgetHighlighted() }
        handler.commitRaw(to: nil)
        PreferencesMenu.apply(item)
    }
}

/// Translates between IMK and the shared `InputSession`, and drives the candidate window.
final class ClientHandler: CandidateWindowDelegate {
    private unowned let controller: IMKInputController
    /// What the client currently shows inline; unchanged compositions are not re-sent, so moving
    /// through candidates never makes the client relayout under the animating window.
    private var shownComposition: Composition?

    init(controller: IMKInputController) {
        self.controller = controller
    }

    private var session: InputSession? { EngineHost.shared.session }
    private var currentClient: (any IMKTextInput)? { controller.client() }
    private var window: CandidateWindow? { CandidateWindow.shared(server: controller.server()) }

    func activate() {
        EngineHost.shared.start()
        if let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
           let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) {
            let mode = Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String
            if mode.hasPrefix(Bundle.main.bundleIdentifier ?? "") { EngineHost.shared.isTraditionalMode = mode == EngineHost.traditionalModeID }
        }
        session?.resetContext()
        window?.delegate = self
    }

    func select(mode: String, client: (any IMKTextInput)?) {
        let traditional = mode == EngineHost.traditionalModeID
        guard traditional != EngineHost.shared.isTraditionalMode else { return }
        commitRaw(to: client)
        EngineHost.shared.isTraditionalMode = traditional
    }

    func deactivate(client: (any IMKTextInput)?) {
        commitRaw(to: client)
        session?.dismissPrediction()
        window?.hide()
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
        session.isWindowExpanded = window?.isExpanded ?? false
        let update = session.handle(key)
        if let command = update.command {
            // The window moves its own highlight and reports back through CandidateWindowDelegate.
            window?.perform(command)
        } else {
            render(update, client: client)
        }
        return update.handled
    }

    /// The input menu's Forget Selected Word (⇧⌫ is handled as a key by the session).
    func forgetHighlighted() {
        guard let session, let client = currentClient, session.forgetHighlighted() else { return }
        render(Update(handled: true), client: client)
    }

    func commitRaw(to client: (any IMKTextInput)?) {
        if let session, session.isPredicting {
            session.dismissPrediction()
            window?.hide()
        }
        guard let session, session.isComposing, let client = client ?? currentClient else { return }
        render(Update(handled: true, commit: session.commitRaw()), client: client)
    }

    private func render(_ update: Update, client: any IMKTextInput) {
        guard let session else { return }
        let notFound = NSRange(location: NSNotFound, length: NSNotFound)
        if !update.commit.isEmpty {
            client.insertText(update.commit, replacementRange: notFound)
            shownComposition = nil
        }
        let composition = session.composition
        if let composition, composition != shownComposition {
            client.setMarkedText(markedText(composition), selectionRange: NSRange(location: composition.caret, length: 0), replacementRange: notFound)
        } else if composition == nil, shownComposition != nil {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: notFound)
        }
        shownComposition = composition
        if let list = session.candidates, let window {
            window.delegate = self
            window.setTraditional(session.traditional != nil)
            window.show(list, inlineText: session.composition?.text ?? "", client: client)
        } else {
            window?.hide()
        }
    }

    /// Pinyin is marked as raw input. A sentence being corrected is converted text, with the part
    /// the candidates would replace marked as selected, as the system shows clause conversion.
    private func markedText(_ composition: Composition) -> NSAttributedString {
        let text = NSMutableAttributedString(string: composition.text)
        func mark(_ style: Int, _ range: NSRange) {
            guard range.length > 0, let attributes = controller.mark(forStyle: style, at: range) as? [NSAttributedString.Key: Any] else { return }
            text.addAttributes(attributes, range: range)
        }
        let all = NSRange(location: 0, length: text.length)
        guard let focus = composition.focus else {
            mark(kTSMHiliteSelectedRawText, all)
            return text
        }
        mark(kTSMHiliteConvertedText, all)
        mark(kTSMHiliteSelectedConvertedText, NSRange(location: focus.lowerBound, length: focus.count))
        return text
    }

    private static func textBeforeCaret(_ client: any IMKTextInput) -> String? {
        let selection = client.selectedRange()
        guard selection.location != NSNotFound, selection.location > 0 else { return nil }
        let start = max(0, selection.location - 64)
        var actual = NSRange()
        return client.string(from: NSRange(location: start, length: selection.location - start), actualRange: &actual)
    }

    // MARK: CandidateWindowDelegate

    func candidateWindow(didHighlight index: Int) {
        session?.highlightedIndex = index
    }

    func candidateWindow(didSelectSortingMode mode: SortingMode) {
        guard let session, let client = currentClient, session.isComposing else { return }
        session.sortingMode = mode
        render(Update(handled: true), client: client)
    }

    func candidateWindow(didSelect index: Int) {
        guard let session, let client = currentClient else { return }
        render(session.select(index: index), client: client)
    }
}
