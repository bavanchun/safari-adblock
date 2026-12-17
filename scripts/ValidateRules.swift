// Compiles Safari content blocker JSON files with WebKit's content rule list compiler,
// the same compiler Safari uses, and reports rule counts, compile time and errors.
// A pass means "WebKit-compilable"; loading through a Safari extension is checked later.
//
// Usage: swift scripts/ValidateRules.swift <rules.json> [more.json ...]
// Exit status: 0 when every file compiles, 1 otherwise.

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
    guard let data = try? Data(contentsOf: url),
          let json = String(data: data, encoding: .utf8)
    else {
        return Outcome(path: path, rules: nil, seconds: 0, error: "cannot read file as UTF-8")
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

let paths = Array(CommandLine.arguments.dropFirst())
if paths.isEmpty {
    FileHandle.standardError.write("usage: swift scripts/ValidateRules.swift <rules.json> [...]\n".data(using: .utf8)!)
    exit(2)
}

let os = ProcessInfo.processInfo.operatingSystemVersionString
print("macOS \(os)")

Task { @MainActor in
    var failed = 0
    for path in paths {
        let o = await compile(path: path)
        let count = o.rules.map(String.init) ?? "?"
        if let error = o.error {
            failed += 1
            print("FAIL \(o.path): \(count) rules, \(String(format: "%.3f", o.seconds)) s: \(error)")
        } else {
            print("OK   \(o.path): \(count) rules, \(String(format: "%.3f", o.seconds)) s")
        }
    }
    exit(failed == 0 ? 0 : 1)
}
RunLoop.main.run()
