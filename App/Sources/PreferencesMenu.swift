import AppKit
import YuanpinCore

/// The input source menu (the menu-bar Input menu while Yuanpin is active).
enum PreferencesMenu {
    private enum Tag: Int {
        case halfWidth = 1
        case layoutBase = 100
        case fuzzyBase = 200
    }

    private static let layoutTitles: [(Preferences.Layout, String)] = [
        (.quanpin, "全拼"),
        (.xiaohe, "双拼 · 小鹤"),
        (.ziranma, "双拼 · 自然码"),
        (.microsoft, "双拼 · 微软"),
        (.smartABC, "双拼 · 智能 ABC"),
        (.shoudao, "双拼 · 首道"),
    ]

    private static let fuzzyTitles = [
        "z_zh": "z = zh", "c_ch": "c = ch", "s_sh": "s = sh", "n_l": "n = l", "f_h": "f = h", "r_l": "r = l",
        "an_ang": "an = ang", "en_eng": "en = eng", "in_ing": "in = ing", "ian_iang": "ian = iang", "uan_uang": "uan = uang",
    ]

    static func make(target: AnyObject, action: Selector) -> NSMenu {
        let prefs = EngineHost.shared.preferences
        let menu = NSMenu()
        func item(_ title: String, tag: Int, on: Bool) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            item.tag = tag
            item.state = on ? .on : .off
            return item
        }
        for (index, (layout, title)) in layoutTitles.enumerated() {
            menu.addItem(item(title, tag: Tag.layoutBase.rawValue + index, on: prefs.layout == layout))
        }
        menu.addItem(.separator())
        menu.addItem(item("使用半角标点", tag: Tag.halfWidth.rawValue, on: prefs.halfWidthPunctuation))

        let fuzzy = NSMenuItem(title: "模糊拼音", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for (index, rule) in Preferences.allFuzzyRules.enumerated() {
            submenu.addItem(item(fuzzyTitles[rule] ?? rule, tag: Tag.fuzzyBase.rawValue + index, on: prefs.fuzzyPinyin.contains(rule)))
        }
        fuzzy.submenu = submenu
        menu.addItem(fuzzy)
        return menu
    }

    static func apply(_ item: NSMenuItem) {
        var prefs = EngineHost.shared.preferences
        switch item.tag {
        case Tag.halfWidth.rawValue:
            prefs.halfWidthPunctuation.toggle()
        case Tag.layoutBase.rawValue..<Tag.layoutBase.rawValue + layoutTitles.count:
            prefs.layout = layoutTitles[item.tag - Tag.layoutBase.rawValue].0
        case Tag.fuzzyBase.rawValue..<Tag.fuzzyBase.rawValue + Preferences.allFuzzyRules.count:
            let rule = Preferences.allFuzzyRules[item.tag - Tag.fuzzyBase.rawValue]
            if prefs.fuzzyPinyin.remove(rule) == nil { prefs.fuzzyPinyin.insert(rule) }
        default:
            return
        }
        EngineHost.shared.preferences = prefs
    }
}
