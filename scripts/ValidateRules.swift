// Compiles Safari content blocker JSON files with WebKit's content rule list compiler,
// the same compiler Safari uses, and reports rule counts, compile time and errors.
// A pass means "WebKit-compilable"; loading through a Safari extension is checked later.
//
// Usage: swift scripts/ValidateRules.swift [--expect-fail] <rules.json> [more.json ...]
// Exit status: 0 when every file compiles (with --expect-fail: when every file is rejected),
// 1 otherwise, 2 on bad usage, 3 when WebKit does not answer within the timeout.

import Foundation
import WebKit

struct Outcome {
    let path: String
    let rules: Int?
    let seconds: Double
    let error: String?
}

@MainActor
func compile(path: String) async -> Outcome {
    let url = URL(fileURLWithPath: path)
    let data: Data
    do {
        data = try Data(contentsOf: url)
    } catch {
        return Outcome(path: path, rules: nil, seconds: 0, error: "cannot read file: \(error.localizedDescription)")
    }
    guard let json = String(data: data, encoding: .utf8) else {
        return Outcome(path: path, rules: nil, seconds: 0, error: "file is not valid UTF-8")
    }
    let rules = (try? JSONSerialization.jsonObject(with: data) as? [Any])?.count

    let storeDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("validate-rules-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: storeDir) }
    do {
        try FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)
    } catch {
        return Outcome(path: path, rules: rules, seconds: 0, error: "cannot create store: \(error)")
    }
    guard let store = WKContentRuleListStore(url: storeDir) else {
        return Outcome(path: path, rules: rules, seconds: 0, error: "cannot open WKContentRuleListStore")
    }

    let start = Date()
    let result: (WKContentRuleList?, Error?) = await withCheckedContinuation { cont in
        store.compileContentRuleList(forIdentifier: "validate", encodedContentRuleList: json) { list, error in
            cont.resume(returning: (list, error))
        }
    }
    let seconds = Date().timeIntervalSince(start)

    if let error = result.1 {
        return Outcome(path: path, rules: rules, seconds: seconds, error: "\(error)")
    }
    if result.0 == nil {
        return Outcome(path: path, rules: rules, seconds: seconds, error: "compiler returned no rule list")
    }
    return Outcome(path: path, rules: rules, seconds: seconds, error: nil)
}

var arguments = Array(CommandLine.arguments.dropFirst())
let expectFail = arguments.first == "--expect-fail"
if expectFail { arguments.removeFirst() }
let paths = arguments
if paths.isEmpty || paths.contains(where: { $0.hasPrefix("--") }) {
    FileHandle.standardError.write("usage: swift scripts/ValidateRules.swift [--expect-fail] <rules.json> [...]\n".data(using: .utf8)!)
    exit(2)
}

// WebKit compiles through an XPC service; if it never answers, fail instead of hanging.
let timeoutSeconds = 600.0
DispatchQueue.main.asyncAfter(deadline: .now() + timeoutSeconds) {
    print("TIMEOUT: WebKit did not finish within \(Int(timeoutSeconds)) s")
    exit(3)
}

let os = ProcessInfo.processInfo.operatingSystemVersionString
print("macOS \(os)")

Task { @MainActor in
    var failed = 0
    var compiled = 0
    for path in paths {
        let o = await compile(path: path)
        let count = o.rules.map(String.init) ?? "?"
        if let error = o.error {
            failed += 1
            print("FAIL \(o.path): \(count) rules, \(String(format: "%.3f", o.seconds)) s: \(error)")
        } else {
            compiled += 1
            print("OK   \(o.path): \(count) rules, \(String(format: "%.3f", o.seconds)) s")
        }
    }
    if expectFail {
        exit(compiled == 0 ? 0 : 1)
    }
    exit(failed == 0 ? 0 : 1)
}
RunLoop.main.run()
