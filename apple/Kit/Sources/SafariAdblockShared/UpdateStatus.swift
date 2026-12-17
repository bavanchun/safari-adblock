import Foundation

/// Outcome of one update run. Written to `status.json` and printed by `--update-now`.
public struct UpdateStatus: Codable, Equatable, Sendable {
    public enum Result: String, Codable, Sendable {
        /// Rules updated and every blocker reloaded.
        case ok
        /// Rules updated, but Safari does not know the extension or it is not enabled.
        case extensionNotEnabled = "extension_not_enabled"
        /// Nothing changed: a stage failed and the previous rules stay active.
        case failed
    }

    public struct ListInfo: Codable, Equatable, Sendable {
        public var name: String
        public var lines: Int
        public var bytes: Int
        public init(name: String, lines: Int, bytes: Int) {
            self.name = name
            self.lines = lines
            self.bytes = bytes
        }
    }

    public struct Validation: Codable, Equatable, Sendable {
        public var blocker: Int
        public var rules: Int
        public var seconds: Double
        public var error: String?
        public init(blocker: Int, rules: Int, seconds: Double, error: String?) {
            self.blocker = blocker
            self.rules = rules
            self.seconds = seconds
            self.error = error
        }
    }

    public struct Reload: Codable, Equatable, Sendable {
        public enum Outcome: String, Codable, Sendable {
            case ok
            /// Safari does not know the extension (not installed or not registered).
            case extensionNotFound = "extension_not_found"
            /// Safari knows the extension but the user has not enabled it.
            case notEnabled = "extension_not_enabled"
            case failed
        }

        public var identifier: String
        public var outcome: Outcome
        public var message: String?
        public init(identifier: String, outcome: Outcome, message: String? = nil) {
            self.identifier = identifier
            self.outcome = outcome
            self.message = message
        }
    }

    public struct Failure: Codable, Equatable, Sendable {
        /// setup, fetch, convert, validate, busy, store, reload or rollback (reload failed and the
        /// previous rules could not be put back; the backup is kept)
        public var stage: String
        public var message: String
        public init(stage: String, message: String) {
            self.stage = stage
            self.message = message
        }
    }

    public var result: Result
    public var startedAt: Date
    public var finishedAt: Date
    public var lists: [ListInfo]
    public var outputRules: Int?
    public var rulesPerBlocker: [Int]
    public var skippedRules: Int?
    public var validation: [Validation]
    /// Size in bytes of each `active/blocker-N.json` after the update, to confirm what the
    /// extensions will serve without reading the container.
    public var activeBytes: [Int]
    public var reload: [Reload]
    public var failure: Failure?

    public init(
        result: Result, startedAt: Date, finishedAt: Date, lists: [ListInfo] = [],
        outputRules: Int? = nil, rulesPerBlocker: [Int] = [], skippedRules: Int? = nil,
        validation: [Validation] = [], activeBytes: [Int] = [], reload: [Reload] = [], failure: Failure? = nil
    ) {
        self.result = result
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.lists = lists
        self.outputRules = outputRules
        self.rulesPerBlocker = rulesPerBlocker
        self.skippedRules = skippedRules
        self.validation = validation
        self.activeBytes = activeBytes
        self.reload = reload
        self.failure = failure
    }

    /// Process exit code of `--update-now`: 0 ok, 1 failed, 3 rules updated but the extension
    /// is not enabled in Safari (2 is reserved for bad usage).
    public var exitCode: Int32 {
        switch result {
        case .ok: return 0
        case .failed: return 1
        case .extensionNotEnabled: return 3
        }
    }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public func write(to url: URL) throws {
        try Self.encoder().encode(self).write(to: url, options: .atomic)
    }

    public static func read(from url: URL) throws -> UpdateStatus {
        try decoder().decode(UpdateStatus.self, from: Data(contentsOf: url))
    }
}
