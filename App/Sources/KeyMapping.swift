import AppKit
import Carbon.HIToolbox
import YuanpinCore

extension Key {
    /// Decodes a keyDown into a `Key`. Returns nil for keys the IME never handles.
    init?(event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: self = .enter(shift: shift)
        case kVK_Tab: self = .tab(shift: shift)
        case kVK_Space: self = .space
        case kVK_Delete: self = shift ? .shiftBackspace : .backspace
        case kVK_ForwardDelete: self = .forwardDelete
        case kVK_Escape: self = .escape
        case kVK_LeftArrow: self = .left
        case kVK_RightArrow: self = .right
        case kVK_UpArrow: self = .up
        case kVK_DownArrow: self = .down
        case kVK_Home: self = .home
        case kVK_End: self = .end
        case kVK_PageUp: self = .pageUp
        case kVK_PageDown: self = .pageDown
        default:
            guard let chars = event.characters, chars.count == 1, let c = chars.first,
                  let ascii = c.asciiValue, (0x21...0x7E).contains(ascii) else { return nil }
            self = .char(c)
        }
    }
}
