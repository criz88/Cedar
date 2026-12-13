import AppKit
import CedarCore

/// The input source menu (the menu-bar Input menu while Cedar is active). Like macOS Pinyin it
/// carries only quick toggles; everything else lives in the settings window.
enum PreferencesMenu {
    private enum Tag: Int {
        case halfWidth = 1
        case settings = 2
        case forget = 3
        case update = 4
    }

    static func make(target: AnyObject, action: Selector, canForget: Bool) -> NSMenu {
        let menu = NSMenu()
        func item(_ title: String, _ tag: Tag) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            item.tag = tag.rawValue
            return item
        }
        let halfWidth = item(String(localized: "Use Halfwidth Punctuation"), .halfWidth)
        halfWidth.state = EngineHost.shared.preferences.halfWidthPunctuation ? .on : .off
        halfWidth.keyEquivalent = "h"
        halfWidth.keyEquivalentModifierMask = [.option, .shift]
        menu.addItem(halfWidth)
        if EngineHost.shared.preferences.forgetWordShortcut {
            // As macOS Pinyin's Forget Selected Word: the shortcut is shown, the key does the work.
            let forget = item(String(localized: "Forget Selected Word"), .forget)
            forget.keyEquivalent = "\u{8}"
            forget.keyEquivalentModifierMask = [.shift]
            forget.isEnabled = canForget
            menu.autoenablesItems = false
            menu.addItem(forget)
        }
        menu.addItem(.separator())
        if let version = UpdateManager.availableUpdateVersion {
            menu.addItem(item(String(localized: "Update Available (\(version))…"), .update))
        }
        menu.addItem(item(String(localized: "Open Cedar Settings…"), .settings))
        return menu
    }

    static func isForget(_ item: NSMenuItem) -> Bool { item.tag == Tag.forget.rawValue }

    static func apply(_ item: NSMenuItem) {
        switch Tag(rawValue: item.tag) {
        case .halfWidth: EngineHost.shared.preferences.halfWidthPunctuation.toggle()
        case .settings, .update: SettingsLauncher.open()
        case .forget, nil: break
        }
    }
}
