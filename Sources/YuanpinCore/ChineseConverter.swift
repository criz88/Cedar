import Foundation

/// Which Traditional Chinese the Traditional input mode writes (OpenCC's configurations).
public enum TraditionalVariant: String, Codable, CaseIterable, Sendable {
    /// OpenCC standard characters (`s2t`).
    case standard
    /// Taiwan character forms (`s2tw`).
    case taiwan
    /// Taiwan character forms and vocabulary, e.g. 软件 → 軟體 (`s2twp`).
    case taiwanPhrases
    /// Hong Kong character forms (`s2hk`).
    case hongKong
}

/// Simplified → Traditional conversion with OpenCC's dictionaries, following OpenCC's conversion
/// chains: each step segments the text by longest match, trying its dictionaries in order
/// (phrases before characters), and the regional step runs on the result of the first.
/// The engine only knows Simplified, so the host converts what it shows and commits.
public final class ChineseConverter: @unchecked Sendable {
    private struct Dictionary {
        var entries: [String: String] = [:]
        var maxLength = 0

        init(_ url: URL) throws {
            for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
                let fields = line.split(separator: "\t", maxSplits: 1)
                guard fields.count == 2, let value = fields[1].split(separator: " ").first else { continue }
                let key = String(fields[0])
                entries[key] = String(value)
                maxLength = max(maxLength, key.count)
            }
        }
    }

    private let directory: URL
    private var loaded: [String: Dictionary] = [:]
    private var cache: [TraditionalVariant: [String: String]] = [:]
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
    }

    private static func chain(_ variant: TraditionalVariant) -> [[String]] {
        let base = ["STPhrases", "STCharacters"]
        switch variant {
        case .standard: return [base]
        case .taiwan: return [base, ["TWVariantsPhrases", "TWVariants"]]
        case .taiwanPhrases: return [base, ["TWPhrases", "TWVariantsPhrases", "TWVariants"]]
        case .hongKong: return [base, ["HKVariantsPhrases", "HKVariants"]]
        }
    }

    public func traditional(_ text: String, _ variant: TraditionalVariant) -> String {
        guard text.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) else { return text }
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[variant]?[text] { return hit }
        var result = text
        for step in Self.chain(variant) {
            result = convert(result, with: step.compactMap(dictionary))
        }
        if cache[variant, default: [:]].count > 20_000 { cache[variant] = [:] }
        cache[variant, default: [:]][text] = result
        return result
    }

    /// Traditional → Simplified, character by character; good enough for the sentence model's
    /// context, which is all it is used for.
    public func simplified(_ text: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        guard let characters = dictionary("TSCharacters") else { return text }
        return text.map { characters.entries[String($0)] ?? String($0) }.joined()
    }

    private func dictionary(_ name: String) -> Dictionary? {
        if let dictionary = loaded[name] { return dictionary }
        guard let dictionary = try? Dictionary(directory.appendingPathComponent("\(name).txt")) else { return nil }
        loaded[name] = dictionary
        return dictionary
    }

    private func convert(_ text: String, with dictionaries: [Dictionary]) -> String {
        let characters = Array(text)
        var output = ""
        var i = 0
        outer: while i < characters.count {
            for dictionary in dictionaries {
                for length in stride(from: min(dictionary.maxLength, characters.count - i), through: 1, by: -1) {
                    if let value = dictionary.entries[String(characters[i..<i + length])] {
                        output += value
                        i += length
                        continue outer
                    }
                }
            }
            output.append(characters[i])
            i += 1
        }
        return output
    }
}
