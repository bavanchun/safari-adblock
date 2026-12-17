import Foundation

/// Arguments of the headless mode: `--update-now --exit [--max-rules N]`.
public struct UpdateCommand: Equatable, Sendable {
    public var maxRulesPerBlocker: UInt32?
    public var exitWhenDone: Bool

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case unknownArgument(String)
        case invalidMaxRules(String)
        case exitWithoutUpdate

        public var description: String {
            switch self {
            case .unknownArgument(let a): return "unknown argument \(a)"
            case .invalidMaxRules(let v): return "--max-rules needs a positive integer, got \(v)"
            case .exitWithoutUpdate: return "--exit only makes sense together with --update-now"
            }
        }
    }

    public static let usage = "usage: SafariAdblock [--update-now [--exit] [--max-rules N]]"

    /// Returns nil when the app was started normally (no arguments), the command when
    /// `--update-now` is present, or throws on anything it does not understand.
    /// Arguments Cocoa adds itself (`-NS...`, `-Apple...`) and their values are ignored.
    public static func parse(_ arguments: [String]) throws -> UpdateCommand? {
        var update = false
        var exit = false
        var maxRules: UInt32?
        var i = 0
        while i < arguments.count {
            let a = arguments[i]
            switch a {
            case "--update-now": update = true
            case "--exit": exit = true
            case "--max-rules":
                i += 1
                guard i < arguments.count, let n = UInt32(arguments[i]), n > 0 else {
                    throw ParseError.invalidMaxRules(i < arguments.count ? arguments[i] : "(missing)")
                }
                maxRules = n
            case _ where a.hasPrefix("-NS") || a.hasPrefix("-Apple"):
                i += 1  // Cocoa user-default override: skip its value too
            default:
                throw ParseError.unknownArgument(a)
            }
            i += 1
        }
        if exit && !update { throw ParseError.exitWithoutUpdate }
        if maxRules != nil && !update { throw ParseError.unknownArgument("--max-rules") }
        return update ? UpdateCommand(maxRulesPerBlocker: maxRules, exitWhenDone: exit) : nil
    }
}
