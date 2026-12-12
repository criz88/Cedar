import AppKit
import YuanpinCore

/// The input source menu (the menu-bar Input menu while Yuanpin is active). Like macOS Pinyin it
/// carries only quick toggles; everything else lives in the settings window.
enum PreferencesMenu {
    private enum Tag: Int {
        case halfWidth = 1
        case settings = 2
    }

    static func make(target: AnyObject, action: Selector) -> NSMenu {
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
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Open Yuanpin Settings…"), .settings))
        return menu
    }

    static func apply(_ item: NSMenuItem) {
        switch Tag(rawValue: item.tag) {
        case .halfWidth: EngineHost.shared.preferences.halfWidthPunctuation.toggle()
        case .settings: SettingsWindowController.shared.show()
        case nil: break
        }
    }
}
