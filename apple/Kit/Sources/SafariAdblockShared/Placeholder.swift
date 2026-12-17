import Foundation

public enum Placeholder {
    /// WebKit rejects an empty rule list ("Empty extension"), so a blocker with nothing to do
    /// serves one rule that no real URL can match.
    public static let rules = """
    [{"trigger":{"url-filter":"^https?://safari-adblock\\\\.invalid/"},"action":{"type":"block"}}]
    """

    public static var data: Data { Data(rules.utf8) }
}
