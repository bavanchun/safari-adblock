import Foundation

public enum AppGroupError: Error, Equatable, CustomStringConvertible {
    case identifierMissing
    case containerUnavailable(String)

    public var description: String {
        switch self {
        case .identifierMissing:
            return "Info.plist has no SAAppGroupIdentifier"
        case .containerUnavailable(let id):
            return "App Group container \(id) is unavailable (missing entitlement or signing)"
        }
    }
}

/// Layout of the shared App Group container. The app writes, extensions read.
public struct AppGroup: Sendable {
    public static let infoPlistKey = "SAAppGroupIdentifier"

    public let root: URL

    /// Resolves the group container of `identifier`; fails when the process lacks the entitlement.
    public init(identifier: String) throws {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
            throw AppGroupError.containerUnavailable(identifier)
        }
        self.root = url
    }

    /// Uses an explicit directory, for tests.
    public init(root: URL) {
        self.root = root
    }

    /// Reads the group id from the bundle's Info.plist (`SAAppGroupIdentifier`), so the Team ID
    /// never appears in source.
    public static func identifier(in bundle: Bundle = .main) throws -> String {
        guard let id = bundle.object(forInfoDictionaryKey: infoPlistKey) as? String, !id.isEmpty else {
            throw AppGroupError.identifierMissing
        }
        return id
    }

    public static func fromBundle(_ bundle: Bundle = .main) throws -> AppGroup {
        try AppGroup(identifier: identifier(in: bundle))
    }

    /// Rules produced by the converter, one file per blocker.
    public var baseDirectory: URL { root.appendingPathComponent("base", isDirectory: true) }
    /// Rules the content blockers serve.
    public var activeDirectory: URL { root.appendingPathComponent("active", isDirectory: true) }
    /// Last good copy of each downloaded filter list.
    public var listsDirectory: URL { root.appendingPathComponent("lists", isDirectory: true) }
    /// Scratch space for staged output and rollback copies.
    public var workDirectory: URL { root.appendingPathComponent("work", isDirectory: true) }
    public var statusFile: URL { root.appendingPathComponent("status.json") }

    public static func blockerFileName(_ number: Int) -> String { "blocker-\(number).json" }

    public func activeFile(_ number: Int) -> URL {
        activeDirectory.appendingPathComponent(Self.blockerFileName(number))
    }

    public func baseFile(_ number: Int) -> URL {
        baseDirectory.appendingPathComponent(Self.blockerFileName(number))
    }
}
