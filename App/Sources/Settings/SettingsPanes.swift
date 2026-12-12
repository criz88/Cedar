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

    var body: some View {
        Form {
            Section {
                Picker("Input method", selection: model.binding(\.layout)) {
                    ForEach(Preferences.Layout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if model.preferences.layout.isShuangpin {
                    Toggle("Show typed keys instead of pinyin", isOn: model.binding(\.shuangpinShowsKeys))
                }
            }
            Section {
                Toggle(isOn: model.binding(\.halfWidthPunctuation)) {
                    Text("Use halfwidth punctuation")
                    Text("Shortcut: ⌥⇧H")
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

extension Preferences.FrequencyMode {
    /// `linear` with its default step behaves like `promote` without the cap; not worth a choice.
    static let offered: [Self] = [.disabled, .promote, .halve, .pin]

    var title: String {
        switch self {
        case .disabled: String(localized: "Don't adjust")
        case .promote: String(localized: "Move up one place each time")
        case .halve: String(localized: "Move halfway to the top")
        case .pin: String(localized: "Move straight to the top")
        case .linear: String(localized: "Move up step by step")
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
