import XCTest
@testable import SafariAdblockKit

final class ListFetcherTests: XCTestCase {
    private let spec = ListSpec(name: "list", url: URL(string: "https://lists.example.test/list.txt")!, minimumLines: 3)

    override func tearDown() {
        StubURLProtocol.replies = [:]
    }

    private func fetcher(_ reply: StubURLProtocol.Reply) -> ListFetcher {
        StubURLProtocol.replies = [spec.url.absoluteString: reply]
        return ListFetcher(session: StubURLProtocol.session())
    }

    func testAcceptsCompleteList() async throws {
        let text = "[Adblock Plus 2.0]\n||a.test^\n||b.test^\n"
        let list = try await fetcher(.body(Data(text.utf8), status: 200)).fetch(spec)
        XCTAssertEqual(list.text, text)
        XCTAssertEqual(list.lines, 3)
        XCTAssertEqual(list.bytes, text.utf8.count)
    }

    func testRejectsMissingHeader() async {
        let reply = StubURLProtocol.Reply.body(Data("<html>\n<html>\n<html>\n".utf8), status: 200)
        await assertFetchError(fetcher(reply), .missingHeader(name: "list"))
    }

    func testRejectsTruncatedList() async {
        let reply = StubURLProtocol.Reply.body(Data("[Adblock Plus 2.0]\n".utf8), status: 200)
        await assertFetchError(fetcher(reply), .tooShort(name: "list", lines: 1, minimum: 3))
    }

    func testRejectsHTTPError() async {
        await assertFetchError(fetcher(.body(Data(), status: 503)), .httpStatus(name: "list", status: 503))
    }

    func testRejectsInvalidUTF8() async {
        let reply = StubURLProtocol.Reply.body(Data([0x5B, 0xFF, 0xFE, 0x0A]), status: 200)
        await assertFetchError(fetcher(reply), .notUTF8(name: "list"))
    }

    func testReportsTimeoutAsTransportError() async {
        let f = fetcher(.failure(.timedOut))
        do {
            _ = try await f.fetch(spec)
            XCTFail("expected a transport error")
        } catch let ListFetchError.transport(name, _) {
            XCTAssertEqual(name, "list")
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testRefusesPlainHTTP() async {
        let insecure = ListSpec(name: "list", url: URL(string: "http://lists.example.test/list.txt")!, minimumLines: 1)
        do {
            _ = try await ListFetcher(session: StubURLProtocol.session()).fetch(insecure)
            XCTFail("expected insecureURL")
        } catch {
            XCTAssertEqual(error as? ListFetchError, .insecureURL(insecure.url))
        }
    }

    func testDefaultsMatchFetchListsScript() throws {
        let script = try String(
            contentsOf: repoRoot.appendingPathComponent("scripts/fetch-lists.sh"), encoding: .utf8)
        for spec in ListSpec.defaults {
            XCTAssertTrue(
                script.contains("\(spec.name).txt|\(spec.url.absoluteString)|\(spec.minimumLines)"),
                "\(spec.name) differs from scripts/fetch-lists.sh")
        }
    }

    private func assertFetchError(
        _ fetcher: ListFetcher, _ expected: ListFetchError, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await fetcher.fetch(spec)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ListFetchError, expected, file: file, line: line)
        }
    }
}
