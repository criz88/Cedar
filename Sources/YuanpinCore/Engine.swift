import CMSIMEEngine
#if canImport(Darwin)
import Darwin
#endif
import Foundation

/// Thin Swift wrapper over the msime-engine C ABI. Every string the C side lends us is copied
/// out immediately, so nothing borrowed outlives the call that produced it.
public final class Engine {
    public struct Paths: Sendable, Equatable {
        public var resources: URL
        public var userData: URL
        public var cache: URL

        public init(resources: URL, userData: URL, cache: URL) {
            self.resources = resources
            self.userData = userData
            self.cache = cache
        }
    }

    public struct Failure: Error, CustomStringConvertible {
        public let step: String
        public let status: Int32
        public let message: String
        public var description: String { "\(step) failed (\(status)): \(message)" }
        /// Another session holds the data (dictionary edits need it to themselves).
        public var isBusy: Bool { status == MSIME_ENGINE_BUSY }
    }

    public struct Result: Equatable, Sendable {
        public var handled: Bool
        public var commit: String?
        public var revision: UInt64

        static let unhandled = Result(handled: false, commit: nil, revision: 0)

        public init(handled: Bool, commit: String?, revision: UInt64) {
            self.handled = handled
            self.commit = commit
            self.revision = revision
        }
    }

    public struct State: Equatable, Sendable {
        public var revision: UInt64 = 0
        public var candidateCount = 0
        public var isPrediction = false
        public var takesSeparator = false
        public var preedit = ""
        public var editingText = ""
        public var caretByte = 0
        public var conversion = ""
        /// While correcting a sentence: the characters of `conversion` the candidates replace.
        public var conversionFocus: Range<Int> = 0..<0
        public var spellingSymbols = ""

        public var isComposing: Bool { !editingText.isEmpty || (candidateCount > 0 && !isPrediction) }
    }

    public struct Candidate: Equatable, Sendable {
        public var word: String
        public var code: String
        public var annotation: String
        /// `MSIME_ENGINE_SOURCE_*`.
        public var source: UInt32

        /// The raw-input row the decoder offers when it has nothing better.
        public var isFallback: Bool { source == UInt32(MSIME_ENGINE_SOURCE_FALLBACK) }
    }

    public enum Command: UInt32 {
        case backspace = 0
        case commitCandidate = 1
        case commitRaw = 2
        case cancel = 3
        case moveLeft = 4
        case moveRight = 5
        case moveHome = 6
        case moveEnd = 7
        case deleteForward = 8
        case openCandidateList = 11
        case conversionLeft = 12
        case conversionRight = 13
        case commitRawWithoutLearning = 14
    }

    /// The engine schemes Yuanpin's input modes use.
    public enum Scheme: UInt32, CaseIterable, Sendable {
        case quanpin = 0, shuangpin = 1, wubi = 2, cantonese = 5, zhuyin = 6

        /// The name session options use.
        public var name: String {
            switch self {
            case .quanpin: "quanpin"
            case .shuangpin: "shuangpin"
            case .wubi: "wubi"
            case .cantonese: "cantonese"
            case .zhuyin: "zhuyin"
            }
        }
    }

    public enum IntOption: UInt32 {
        case chinesePunctuation = 1
        case pairedPunctuation = 2
        case punctuationLock = 3
        case predictionAllowed = 8
        case firstPageRows = 9
    }

    public static var version: String { String(cString: msime_engine_version()) }

    /// Writes learning that is still queued (it is normally written about two seconds later).
    public static func flushLearning() { msime_engine_flush_learning(0) }

    private let session: OpaquePointer

    /// Prepares the runtime generation for `contentID` and opens a session.
    /// `options` is merged into the session options JSON (`version` and `paths` are filled in here).
    public init(paths: Paths, contentID: String, options: [String: Any]) throws {
        let abi = msime_engine_abi_version()
        guard abi >> 16 == MSIME_ENGINE_ABI_MAJOR, abi & 0xFFFF >= MSIME_ENGINE_ABI_MINOR else {
            throw Failure(step: "abi", status: -1, message: "library ABI \(abi >> 16).\(abi & 0xFFFF) is incompatible")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: paths.userData, withIntermediateDirectories: true)
        try fm.createDirectory(at: paths.cache, withIntermediateDirectories: true)

        let dictionaries = try Self.prepareRuntime(paths: paths, contentID: contentID)
        var json = options
        json["version"] = 1
        // 粤拼 and 注音 read their own databases next to the main data, if they are there.
        if json["language_dictionaries"] == nil {
            var languages: [String: String] = [:]
            for (scheme, file) in [("cantonese", "msime-cantonese.db"), ("zhuyin", "msime-zhuyin.db")] {
                let url = paths.resources.appendingPathComponent(file)
                if fm.fileExists(atPath: url.path) { languages[scheme] = url.path }
            }
            json["language_dictionaries"] = languages
        }
        json["paths"] = [
            "resources": paths.resources.path,
            "user_data": paths.userData.path,
            "cache": paths.cache.path,
            "dictionaries": dictionaries,
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        var handle: OpaquePointer?
        let status = data.withUnsafeBytes { raw in
            msime_engine_session_new(raw.baseAddress?.assumingMemoryBound(to: CChar.self), raw.count, &handle)
        }
        try Self.check("session_new", status)
        guard let handle else { throw Failure(step: "session_new", status: -1, message: "no session") }
        session = handle
    }

    deinit {
        msime_engine_session_free(session)
        msime_engine_flush_learning(0)
    }

    /// Every scheme a session may switch to; the runtime is prepared for exactly these (it must
    /// match the sessions' `enabled_schemes`).
    private static let schemes = Scheme.allCases.reduce(UInt32(0)) { $0 | (1 << $1.rawValue) }

    /// Prepares the runtime generation for `contentID` without opening a session.
    public static func prepare(paths: Paths, contentID: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: paths.userData, withIntermediateDirectories: true)
        try fm.createDirectory(at: paths.cache, withIntermediateDirectories: true)
        _ = try prepareRuntime(paths: paths, contentID: contentID)
    }

    private static func prepareRuntime(paths: Paths, contentID: String) throws -> String {
        seedGeneration(paths: paths, contentID: contentID)
        return try withPaths(paths) { cPaths in
            var out: UnsafeMutablePointer<CChar>?
            let status = contentID.withCString {
                msime_engine_prepare_runtime_for(&cPaths, $0, strlen($0), schemes, &out)
            }
            try check("prepare_runtime", status)
            defer { msime_engine_string_free(out) }
            return out.map { String(cString: $0) } ?? ""
        }
    }

    /// Pre-stages a cold generation via APFS copy-on-write (`clonefile`) before handing off to
    /// `msime_engine_prepare_runtime_for`, which validates the directory and replays `msime_user.db`.
    /// Silently does nothing on non-APFS, cross-volume, split `msime-wubi.db`, or any error so the
    /// engine's own byte-copy path handles it.
    private static func seedGeneration(paths: Paths, contentID: String) {
        #if canImport(Darwin)
        guard (1...128).contains(contentID.count),
              contentID.utf8.allSatisfy({
                  ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x5A)
                      || ($0 >= 0x61 && $0 <= 0x7A) || $0 == 0x2D || $0 == 0x5F
              }) else { return }
        let res = paths.resources.standardizedFileURL
        let user = paths.userData.standardizedFileURL
        let cache = paths.cache.standardizedFileURL
        guard res.path.hasPrefix("/"), user.path.hasPrefix("/"), cache.path.hasPrefix("/"),
              !pathsOverlap(res, user), !pathsOverlap(res, cache), !pathsOverlap(user, cache) else { return }

        let fm = FileManager.default
        guard fm.fileExists(atPath: user.path),
              !fm.fileExists(atPath: res.appendingPathComponent("msime-wubi.db").path) else { return }

        let dictionaries = user.appendingPathComponent("dictionaries")
        let generation = dictionaries.appendingPathComponent(contentID)
        guard !fm.fileExists(atPath: generation.path) else { return }

        let required = ["msime-pinyin.db", "msime-english.db"]
        let optional = ["msime-bigram.bin", "msime-trigram.bin"]
        guard required.allSatisfy({ isRegularFile(res.appendingPathComponent($0).path) }) else { return }
        let files = required + optional.filter { isRegularFile(res.appendingPathComponent($0).path) }

        do {
            try fm.createDirectory(at: dictionaries, withIntermediateDirectories: true)
            let stage = dictionaries.appendingPathComponent(".seed.\(getpid()).\(UUID().uuidString)")
            try fm.createDirectory(at: stage, withIntermediateDirectories: false)
            var published = false
            defer { if !published { try? fm.removeItem(at: stage) } }

            for file in files {
                let src = res.appendingPathComponent(file).path
                let dst = stage.appendingPathComponent(file).path
                guard clonefile(src, dst, UInt32(CLONE_NOFOLLOW)) == 0, chmod(dst, 0o644) == 0 else { return }
            }
            let ready = stage.appendingPathComponent(".ready")
            try Data("\(contentID)\n".utf8).write(to: ready, options: .atomic)
            _ = chmod(ready.path, 0o644)
            if rename(stage.path, generation.path) == 0 {
                published = true
            }
        } catch {
            return
        }
        #endif
    }

    #if canImport(Darwin)
    private static func isRegularFile(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG
    }

    private static func pathsOverlap(_ a: URL, _ b: URL) -> Bool {
        let pa = a.path.hasSuffix("/") ? a.path : a.path + "/"
        let pb = b.path.hasSuffix("/") ? b.path : b.path + "/"
        return pa.hasPrefix(pb) || pb.hasPrefix(pa)
    }
    #endif

    private static func withPaths<T>(_ paths: Paths, dictionaries: String = "", _ body: (inout msime_engine_paths) throws -> T) throws -> T {
        try paths.resources.path.withCString { res in
            try paths.userData.path.withCString { user in
                try paths.cache.path.withCString { cache in
                    try dictionaries.withCString { dicts in
                        var p = msime_engine_paths()
                        p.struct_size = UInt32(MemoryLayout<msime_engine_paths>.size)
                        p.resources = msime_engine_str(ptr: res, len: strlen(res))
                        p.user_data = msime_engine_str(ptr: user, len: strlen(user))
                        p.cache = msime_engine_str(ptr: cache, len: strlen(cache))
                        p.dictionaries = msime_engine_str(ptr: dicts, len: strlen(dicts))
                        return try body(&p)
                    }
                }
            }
        }
    }

    // MARK: Personal dictionary (no session needed to list; editing needs every session closed)

    /// Checks an entry as adding it would and returns it normalised (`NI HAO` → `ni'hao`), or
    /// throws with the engine's reason, which is fit to show (in English).
    public static func validate(_ word: UserWord) throws -> UserWord {
        let json = try JSONEncoder().encode(word)
        var out: UnsafeMutablePointer<CChar>?
        let status = json.withUnsafeBytes { raw in
            msime_engine_user_dict_validate(raw.baseAddress?.assumingMemoryBound(to: CChar.self), raw.count, &out)
        }
        try check("user_dict_validate", status)
        defer { msime_engine_string_free(out) }
        return try JSONDecoder().decode(UserWord.self, from: Data(String(cString: out!).utf8))
    }

    /// Adds `replacement`, deletes `previous`, or replaces one with the other. Fails with
    /// `MSIME_ENGINE_BUSY` while any session on these paths is open.
    public static func edit(previous: UserWord?, replacement: UserWord?, paths: Paths, contentID: String) throws {
        let dictionaries = try prepareRuntime(paths: paths, contentID: contentID)
        struct Edit: Encodable { var previous: UserWord?; var replacement: UserWord? }
        let json = try JSONEncoder().encode(Edit(previous: previous, replacement: replacement))
        try withPaths(paths, dictionaries: dictionaries) { cPaths in
            try json.withUnsafeBytes { raw in
                try check("user_dict_edit", msime_engine_user_dict_edit(&cPaths, raw.baseAddress?.assumingMemoryBound(to: CChar.self), raw.count))
            }
        }
    }

    /// A word the user added or the engine learned as new.
    public struct UserWord: Codable, Equatable, Hashable, Sendable {
        public var kind: String
        public var key: String
        public var value: String
        public var weight: Int?

        public init(kind: String, key: String, value: String, weight: Int? = nil) {
            self.kind = kind
            self.key = key
            self.value = value
            self.weight = weight
        }
    }

    private struct UserWordPage: Decodable {
        var entries: [UserWord]
        var has_more: Bool
    }

    public static func userWords(paths: Paths, contentID: String) throws -> [UserWord] {
        let dictionaries = try prepareRuntime(paths: paths, contentID: contentID)
        var words: [UserWord] = []
        while true {
            let page: UserWordPage = try withPaths(paths, dictionaries: dictionaries) { cPaths in
                var out: UnsafeMutablePointer<CChar>?
                try check("user_dict_list", msime_engine_user_dict_list(&cPaths, UInt32(words.count), 500, 0, &out))
                defer { msime_engine_string_free(out) }
                return try JSONDecoder().decode(UserWordPage.self, from: Data(String(cString: out!).utf8))
            }
            words += page.entries
            if !page.has_more || page.entries.isEmpty { return words }
        }
    }

    /// Fails with `MSIME_ENGINE_BUSY` while any session on these paths is open.
    public static func remove(_ word: UserWord, paths: Paths, contentID: String) throws {
        try edit(previous: word, replacement: nil, paths: paths, contentID: contentID)
    }

    /// Forgets everything learned: restores the shipped dictionaries and clears the learning log.
    /// Fails with `MSIME_ENGINE_BUSY` while any session on these paths is open.
    public static func resetLearning(paths: Paths, contentID: String) throws {
        let dictionaries = try prepareRuntime(paths: paths, contentID: contentID)
        try withPaths(paths, dictionaries: dictionaries) { cPaths in
            try check("reset_learning", msime_engine_reset_learning_for(&cPaths, schemes))
        }
    }

    static func check(_ step: String, _ status: Int32) throws {
        guard status == MSIME_ENGINE_OK else {
            throw Failure(step: step, status: status, message: String(cString: msime_engine_last_error()))
        }
    }

    // MARK: Keys and commands

    public func keyChar(_ ascii: UInt8, shiftOnly: Bool = false) -> Result {
        call { msime_engine_key_char(session, ascii, shiftOnly ? UInt32(MSIME_ENGINE_KEY_SHIFT_ONLY) : 0, $0) }
    }

    public func keyPunct(_ ascii: UInt8) -> Result {
        call { msime_engine_key_punct(session, ascii, $0) }
    }

    /// Switches scheme (the composition is dropped). Throws if its dictionary cannot be opened.
    public func switchScheme(_ scheme: Scheme) throws {
        try Self.check("switch_scheme", msime_engine_switch_scheme(session, scheme.rawValue))
    }

    public func command(_ command: Command) -> Result {
        call { msime_engine_command(session, command.rawValue, $0) }
    }

    public func select(_ index: Int, revision: UInt64) -> Result {
        call { msime_engine_select(session, revision, UInt32(index), $0) }
    }

    public func finish(from index: Int, revision: UInt64) -> Result {
        call { msime_engine_finish(session, revision, UInt32(index), $0) }
    }

    /// Forgets row `index`: a personal word is deleted, a shipped word stops appearing.
    public func remove(_ index: Int, revision: UInt64) -> Result {
        call { msime_engine_remove(session, revision, UInt32(index), $0) }
    }

    /// Asks the engine for the rest of a deliberately short candidate list. Returns whether it grew.
    public func expandCandidates() -> Bool {
        var grew: UInt32 = 0
        msime_engine_expand_candidates(session, &grew)
        return grew != 0
    }

    public func set(_ option: IntOption, _ value: Int) {
        msime_engine_set_int(session, option.rawValue, Int64(value))
    }

    /// Text before the caret, used by the sentence model to rescore readings.
    public func setContext(_ text: String) {
        _ = text.withCString { msime_engine_set_string(session, UInt32(MSIME_ENGINE_OPTION_RESCORING_CONTEXT), $0, strlen($0)) }
    }

    public func resetContext() {
        msime_engine_reset_context(session)
    }

    // MARK: Reading state

    public func state() -> State {
        var s = msime_engine_state()
        s.struct_size = UInt32(MemoryLayout<msime_engine_state>.size)
        guard msime_engine_state_get(session, &s) == MSIME_ENGINE_OK else { return State() }
        return State(
            revision: s.revision,
            candidateCount: Int(s.candidate_count),
            isPrediction: s.flags & UInt32(MSIME_ENGINE_STATE_PREDICTION) != 0,
            takesSeparator: s.flags & UInt32(MSIME_ENGINE_STATE_TAKES_SEPARATOR) != 0,
            preedit: Self.string(s.preedit),
            editingText: Self.string(s.editing_text),
            caretByte: Int(s.caret_byte),
            conversion: Self.string(s.conversion),
            conversionFocus: Int(s.conversion_focus_start_scalar)..<Int(max(s.conversion_focus_start_scalar, s.conversion_focus_end_scalar)),
            spellingSymbols: Self.string(s.spelling_symbols)
        )
    }

    public func candidate(_ index: Int, revision: UInt64) -> Candidate? {
        var c = msime_engine_candidate()
        c.struct_size = UInt32(MemoryLayout<msime_engine_candidate>.size)
        guard msime_engine_candidate_get(session, revision, UInt32(index), &c) == MSIME_ENGINE_OK else { return nil }
        return Candidate(word: Self.string(c.word), code: Self.string(c.code), annotation: Self.string(c.annotation), source: c.source)
    }

    public func debugJSON() -> String {
        var out: UnsafeMutablePointer<CChar>?
        guard msime_engine_state_json(session, &out) == MSIME_ENGINE_OK, let out else { return "{}" }
        defer { msime_engine_string_free(out) }
        return String(cString: out)
    }

    private func call(_ body: (UnsafeMutablePointer<msime_engine_result>) -> Int32) -> Result {
        var r = msime_engine_result()
        r.struct_size = UInt32(MemoryLayout<msime_engine_result>.size)
        guard body(&r) == MSIME_ENGINE_OK else { return .unhandled }
        return Result(
            handled: r.handled != 0,
            commit: r.has_commit != 0 ? Self.string(r.commit) : nil,
            revision: r.revision
        )
    }

    private static func string(_ s: msime_engine_str) -> String {
        guard let ptr = s.ptr, s.len > 0 else { return "" }
        return String(decoding: UnsafeRawBufferPointer(start: ptr, count: s.len), as: UTF8.self)
    }
}
