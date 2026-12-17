import Foundation
import SafariAdblockShared

public struct ListSpec: Equatable, Sendable {
    public let name: String
    public let url: URL
    /// Fewer lines than this means a truncated download.
    public let minimumLines: Int

    public init(name: String, url: URL, minimumLines: Int) {
        self.name = name
        self.url = url
        self.minimumLines = minimumLines
    }

    /// Same sources and thresholds as scripts/fetch-lists.sh.
    public static let defaults: [ListSpec] = [
        ListSpec(name: "easylist", url: URL(string: "https://easylist.to/easylist/easylist.txt")!, minimumLines: 30_000),
        ListSpec(name: "easyprivacy", url: URL(string: "https://easylist.to/easylist/easyprivacy.txt")!, minimumLines: 10_000),
    ]
}

public struct FetchedList: Equatable, Sendable {
    public let name: String
    public let text: String
    public let lines: Int
    public let bytes: Int
}

public enum ListFetchError: Error, Equatable, CustomStringConvertible {
    case insecureURL(URL)
    case httpStatus(name: String, status: Int)
    case notUTF8(name: String)
    case missingHeader(name: String)
    case tooShort(name: String, lines: Int, minimum: Int)
    case tooLarge(name: String, bytes: Int)
    case transport(name: String, message: String)

    public var description: String {
        switch self {
        case .insecureURL(let url): return "refusing non-https URL \(url.absoluteString)"
        case .httpStatus(let name, let status): return "\(name): HTTP \(status)"
        case .notUTF8(let name): return "\(name): not valid UTF-8"
        case .missingHeader(let name): return "\(name): does not start with an [Adblock Plus] header"
        case .tooShort(let name, let lines, let minimum): return "\(name): \(lines) lines, expected at least \(minimum) (truncated?)"
        case .tooLarge(let name, let bytes): return "\(name): \(bytes) bytes exceeds the size limit"
        case .transport(let name, let message): return "\(name): \(message)"
        }
    }
}

/// Downloads one filter list over https and checks that it is a complete Adblock Plus list.
public struct ListFetcher: Sendable {
    public static let maxBytes = 20 * 1024 * 1024

    private let session: URLSession

    /// Pass a session configured with a `URLProtocol` stub in tests.
    public init(session: URLSession = ListFetcher.makeSession()) {
        self.session = session
    }

    public static func makeSession(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 300
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }

    public func fetch(_ spec: ListSpec) async throws -> FetchedList {
        guard spec.url.scheme == "https" else { throw ListFetchError.insecureURL(spec.url) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: spec.url)
        } catch {
            throw ListFetchError.transport(name: spec.name, message: error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ListFetchError.httpStatus(name: spec.name, status: http.statusCode)
        }
        guard data.count <= Self.maxBytes else { throw ListFetchError.tooLarge(name: spec.name, bytes: data.count) }
        guard let text = String(data: data, encoding: .utf8) else { throw ListFetchError.notUTF8(name: spec.name) }
        guard text.hasPrefix("[Adblock Plus") else { throw ListFetchError.missingHeader(name: spec.name) }

        let lines = data.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
        guard lines >= spec.minimumLines else {
            throw ListFetchError.tooShort(name: spec.name, lines: lines, minimum: spec.minimumLines)
        }
        return FetchedList(name: spec.name, text: text, lines: lines, bytes: data.count)
    }
}
