import AppKit
import Carbon
import SwiftUI
import YuanpinCore

/// Bridges `EngineHost.preferences` to SwiftUI. Setting a value applies it immediately.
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

// Each pane is a grouped form, the System Settings layout; the form fills and scrolls the detail area.

struct GeneralPane: View {
    @EnvironmentObject var model: SettingsModel
    @State private var sources = InputSources.modes()

    var body: some View {
        Form {
            Section {
                ForEach(sources, id: \.id) { mode in
                    Toggle(mode.name, isOn: Binding(
                        get: { mode.isEnabled },
                        set: { InputSources.setEnabled($0, id: mode.id); sources = InputSources.modes() }
                    ))
                    .disabled(mode.isEnabled && sources.filter(\.isEnabled).count == 1)
                }
                Picker("Traditional Chinese", selection: model.binding(\.traditionalVariant)) {
                    ForEach(TraditionalVariant.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Input sources")
            } footer: {
                Text("The same as adding them in System Settings › Keyboard › Input Sources. Traditional converts what you type with OpenCC.")
                    .foregroundStyle(.secondary)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                sources = InputSources.modes()
            }
            Section {
                Picker("Input method", selection: model.binding(\.layout)) {
                    ForEach(Preferences.Layout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if model.preferences.layout.isShuangpin {
                    Toggle("Show typed keys instead of pinyin", isOn: model.binding(\.shuangpinShowsKeys))
                }
            }
            Section("Typing") {
                Toggle(isOn: model.binding(\.sentenceCorrection)) {
                    Text("Correct sentences word by word")
                    Text("While typing, ← and → pick a word in the converted sentence to replace. Return enters the sentence.")
                }
                Toggle(isOn: model.binding(\.forgetWordShortcut)) {
                    Text("Forget words with ⇧⌫")
                    Text("Removes the highlighted candidate: a learned word is deleted, a dictionary word no longer appears.")
                }
            }
            Section("Candidate window") {
                Picker("Font size", selection: model.binding(\.candidateFontSize)) {
                    ForEach(Preferences.fontSizes, id: \.self) { Text("\(Int($0))").tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct CandidatesPane: View {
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
                Toggle(isOn: model.binding(\.symbolCandidates)) {
                    Text("Symbols")
                    Text("Typing duihao offers ✓, jiantou offers →.")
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
    }
}

struct FuzzyPinyinPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: model.binding(\.fuzzyPinyinEnabled)) {
                    Text("Fuzzy Pinyin")
                    Text("Treat these sounds as the same when matching what you type.")
                }
            }
            if model.preferences.fuzzyPinyinEnabled {
                Section {
                    ForEach(Preferences.allFuzzyRules, id: \.self) { rule in
                        Toggle(rule.replacingOccurrences(of: "_", with: " = "), isOn: model.binding(\.fuzzyPinyin, contains: rule))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct LearningPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Picker("Adjust word frequency", selection: model.binding(\.frequencyMode)) {
                    ForEach(Preferences.FrequencyMode.offered, id: \.self) { Text($0.title).tag($0) }
                }
                if model.preferences.frequencyMode == .linear {
                    Stepper(value: model.binding(\.frequencyLinearStep), in: 1...10) {
                        Text("Places moved per pick: \(model.preferences.frequencyLinearStep)")
                    }
                }
                if model.preferences.frequencyMode != .disabled {
                    Stepper(value: model.binding(\.frequencyTriggerCount), in: 1...10) {
                        Text("Picks before a word moves: \(model.preferences.frequencyTriggerCount)")
                    }
                }
            }
            Section {
                Toggle(isOn: model.binding(\.learning)) {
                    Text("Learn new words")
                    Text("Remember sentences and words you pick that are not in the dictionary.")
                }
                Toggle(isOn: model.binding(\.personalContext)) {
                    Text("Learn word combinations")
                    Text("Rank words by what you usually type next to them.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Half-width mode, the quotation-mark style, and a replacement for any Chinese punctuation mark.
struct PunctuationPane: View {
    @EnvironmentObject var model: SettingsModel

    private enum QuoteStyle: Hashable { case curly, corner, custom }

    private var quoteStyle: Binding<QuoteStyle> {
        Binding(
            get: {
                let overrides = model.preferences.punctuationOverrides
                let quotes = Preferences.cornerQuotes.keys
                if quotes.allSatisfy({ overrides[$0] == nil }) { return .curly }
                if quotes.allSatisfy({ overrides[$0] == Preferences.cornerQuotes[$0] }) { return .corner }
                return .custom
            },
            set: { style in
                var overrides = EngineHost.shared.preferences.punctuationOverrides
                for (curly, corner) in Preferences.cornerQuotes {
                    overrides[curly] = style == .corner ? corner : nil
                }
                EngineHost.shared.preferences.punctuationOverrides = overrides
            }
        )
    }

    private func replacement(for output: String) -> Binding<String> {
        Binding(
            get: { model.preferences.punctuationOverrides[output] ?? "" },
            set: { text in
                var overrides = EngineHost.shared.preferences.punctuationOverrides
                overrides[output] = text.isEmpty || text == output ? nil : text
                EngineHost.shared.preferences.punctuationOverrides = overrides
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: model.binding(\.halfWidthPunctuation)) {
                    Text("Use halfwidth punctuation")
                    Text("Shortcut: ⌥⇧H")
                }
                Picker("Quotation marks", selection: quoteStyle) {
                    Text(verbatim: "“ ” ‘ ’").tag(QuoteStyle.curly)
                    Text(verbatim: "「 」『 』").tag(QuoteStyle.corner)
                    if quoteStyle.wrappedValue == .custom { Text("Custom").tag(QuoteStyle.custom) }
                }
            }
            Section {
                ForEach(Array(Preferences.punctuation.enumerated()), id: \.offset) { _, mark in
                    LabeledContent {
                        TextField("", text: replacement(for: mark.output), prompt: Text(verbatim: mark.output))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.center)
                            .frame(width: 90)
                    } label: {
                        HStack(spacing: 12) {
                            Text(verbatim: mark.output).frame(minWidth: 28, alignment: .leading)
                            Text(verbatim: mark.key)
                                .font(.callout.monospaced())
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
                Button("Restore Defaults") { EngineHost.shared.preferences.punctuationOverrides = [:] }
                    .disabled(model.preferences.punctuationOverrides.isEmpty)
            } header: {
                Text("Replacements")
            } footer: {
                Text("Type what a key should produce instead. Leave a field empty to keep the standard mark.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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

extension TraditionalVariant {
    var title: String {
        switch self {
        case .standard: String(localized: "Standard (OpenCC)")
        case .taiwan: String(localized: "Taiwan")
        case .taiwanPhrases: String(localized: "Taiwan, with local vocabulary")
        case .hongKong: String(localized: "Hong Kong")
        }
    }
}

extension Preferences.FrequencyMode {
    static let offered: [Self] = [.disabled, .promote, .linear, .halve, .pin]

    var title: String {
        switch self {
        case .disabled: String(localized: "Don't adjust")
        case .promote: String(localized: "Move up one place each time")
        case .halve: String(localized: "Move halfway to the top")
        case .pin: String(localized: "Move straight to the top")
        case .linear: String(localized: "Move up a set number of places")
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

/// Yuanpin's input modes as macOS lists them under Keyboard › Input Sources.
enum InputSources {
    struct Mode {
        let id: String
        let name: String
        let isEnabled: Bool
    }

    private static func source(_ id: String) -> TISInputSource? {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        return (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource])?.first
    }

    static func modes() -> [Mode] {
        [EngineHost.simplifiedModeID, EngineHost.traditionalModeID].compactMap { id in
            guard let source = source(id) else { return nil }
            let name = TISGetInputSourceProperty(source, kTISPropertyLocalizedName)
                .map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? id
            let enabled = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled)
                .map { CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue()) } ?? false
            return Mode(id: id, name: name, isEnabled: enabled)
        }
    }

    static func setEnabled(_ enabled: Bool, id: String) {
        guard let source = source(id) else { return }
        _ = enabled ? TISEnableInputSource(source) : TISDisableInputSource(source)
    }
}
