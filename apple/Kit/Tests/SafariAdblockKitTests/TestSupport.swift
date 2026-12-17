import Foundation
import SafariAdblockKit
import SafariAdblockShared
import XCTest

let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()  // SafariAdblockKitTests
    .deletingLastPathComponent()  // Tests
    .deletingLastPathComponent()  // Kit
    .deletingLastPathComponent()  // apple
    .deletingLastPathComponent()  // repo root

func goldenFixtureText() throws -> String {
    try String(contentsOf: repoRoot.appendingPathComponent("crates/core/tests/fixtures/golden.txt"), encoding: .utf8)
}

extension XCTestCase {
    func makeTemporaryGroup() throws -> AppGroup {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("kit-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return AppGroup(root: root)
    }
}

/// Serves canned responses for https URLs so fetch tests never touch the network.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    enum Reply {
        case body(Data, status: Int)
        case failure(URLError.Code)
    }

    nonisolated(unsafe) static var replies: [String: Reply] = [:]

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return ListFetcher.makeSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let reply = Self.replies[url.absoluteString] else {
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
            return
        }
        switch reply {
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .body(let data, let status):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
