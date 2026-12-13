import Foundation

/// Yuanpin's input sources, as macOS lists them under Keyboard › Input Sources: how you type
/// (pinyin, shuangpin, wubi, jyutping) under the language it writes, like Apple's own input methods.
public enum InputMode: String, CaseIterable, Sendable {
    case pinyinSimplified = "Hans"
    case shuangpinSimplified = "Shuangpin.Hans"
    case wubi = "Wubi"
    case zhuyin = "Zhuyin"
    case pinyinTraditional = "Hant"
    case shuangpinTraditional = "Shuangpin.Hant"
    case jyutping = "Jyutping"

    public static let bundleID = "app.yuanpin.inputmethod.Yuanpin"

    /// The TIS input source / input mode identifier.
    public var id: String { "\(Self.bundleID).\(rawValue)" }

    public init?(id: String) {
        guard id.hasPrefix(Self.bundleID + "."), let mode = InputMode(rawValue: String(id.dropFirst(Self.bundleID.count + 1))) else { return nil }
        self = mode
    }

    public var scheme: Engine.Scheme {
        switch self {
        case .pinyinSimplified, .pinyinTraditional: .quanpin
        case .shuangpinSimplified, .shuangpinTraditional: .shuangpin
        case .wubi: .wubi
        case .jyutping: .cantonese
        case .zhuyin: .zhuyin
        }
    }

    /// Writes Traditional characters (shown in Traditional labels and fonts).
    public var writesTraditional: Bool {
        switch self {
        case .pinyinTraditional, .shuangpinTraditional, .jyutping, .zhuyin: true
        case .pinyinSimplified, .shuangpinSimplified, .wubi: false
        }
    }

    /// The engine writes Simplified for these; the host converts. (The Jyutping and Zhuyin
    /// dictionaries are already Traditional.)
    public var needsConversion: Bool { self == .pinyinTraditional || self == .shuangpinTraditional }

    /// Character forms for converted modes: Hong Kong where the user's region is Hong Kong or
    /// Macao, Taiwan elsewhere — the forms Apple's Traditional input methods follow too.
    public static func traditionalVariant(region: String? = Locale.current.region?.identifier) -> TraditionalVariant {
        region == "HK" || region == "MO" ? .hongKong : .taiwan
    }
}
