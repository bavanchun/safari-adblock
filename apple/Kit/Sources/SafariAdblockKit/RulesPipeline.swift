import Foundation
import SafariAdblockCore
import SafariAdblockShared

public enum RulesPipelineError: Error, CustomStringConvertible {
    case tooManyBlockers(produced: Int, available: Int)
    case convert(String)

    public var description: String {
        switch self {
        case .tooManyBlockers(let produced, let available):
            return "conversion needs \(produced) blockers but only \(available) are installed; previous rules kept"
        case .convert(let message):
            return "conversion failed: \(message)"
        }
    }
}

/// Converted rules, ready to be staged on disk.
public struct PipelineOutput: Sendable {
    /// One JSON document per installed blocker, padded with the placeholder.
    public let blockers: [String]
    public let skipped: [SkippedRule]
    public let stats: ConversionStats
}

public enum RulesPipeline {
    /// Headroom in each file for the allowlist rules that are added after conversion.
    public static let defaultMaxRulesPerBlocker: UInt32 = 149_000

    /// Runs the Rust converter off the calling thread.
    public static func convert(
        lists: [FetchedList], maxRulesPerBlocker: UInt32, blockerCount: Int
    ) async throws -> PipelineOutput {
        try await Task.detached(priority: .utility) {
            let sources = lists.map { ListSource(name: $0.name, text: $0.text) }
            let result: ConversionResult
            do {
                result = try SafariAdblockCore.convert(
                    sources: sources, options: ConvertOptions(maxRulesPerBlocker: maxRulesPerBlocker))
            } catch {
                throw RulesPipelineError.convert("\(error)")
            }
            guard result.blockers.count <= blockerCount else {
                throw RulesPipelineError.tooManyBlockers(produced: result.blockers.count, available: blockerCount)
            }
            var blockers = result.blockers
            while blockers.count < blockerCount { blockers.append(Placeholder.rules) }
            return PipelineOutput(blockers: blockers, skipped: result.skipped, stats: result.stats)
        }.value
    }

    /// Writes the output into a fresh staging directory under `group.workDirectory`.
    public static func stage(_ output: PipelineOutput, in group: AppGroup) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: group.workDirectory, withIntermediateDirectories: true)
        let staging = group.workDirectory.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            for (index, json) in output.blockers.enumerated() {
                let file = staging.appendingPathComponent(AppGroup.blockerFileName(index + 1))
                try Data(json.utf8).write(to: file, options: .atomic)
            }
            try encode(output.skipped.map(SkippedEntry.init)).write(
                to: staging.appendingPathComponent("skipped.json"), options: .atomic)
            try encode(ReportEntry(output.stats)).write(
                to: staging.appendingPathComponent("report.json"), options: .atomic)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        return staging
    }

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(value)
    }
}

private struct SkippedEntry: Encodable {
    let source: String
    let line: UInt32
    let text: String
    let kind: String
    let detail: String

    init(_ rule: SkippedRule) {
        source = rule.source
        line = rule.line
        text = rule.text
        kind = String(describing: rule.kind)
        detail = rule.detail
    }
}

private struct ReportEntry: Encodable {
    let inputLines: UInt32
    let filters: UInt32
    let convertedFilters: UInt32
    let skipped: UInt32
    let outputRules: UInt32
    let duplicatesRemoved: UInt32
    let blockers: UInt32
    let rulesPerBlocker: [UInt32]
    let exceptionRules: UInt32
    let importantRules: UInt32
    let skippedByReason: [String: UInt32]

    init(_ s: ConversionStats) {
        inputLines = s.inputLines
        filters = s.filters
        convertedFilters = s.convertedFilters
        skipped = s.skipped
        outputRules = s.outputRules
        duplicatesRemoved = s.duplicatesRemoved
        blockers = s.blockers
        rulesPerBlocker = s.rulesPerBlocker
        exceptionRules = s.exceptionRules
        importantRules = s.importantRules
        skippedByReason = Dictionary(
            s.skippedByReason.map { (String(describing: $0.kind), $0.count) }, uniquingKeysWith: +)
    }
}
