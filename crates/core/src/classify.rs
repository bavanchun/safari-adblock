/// True when a list line is a filter rather than a blank line, an Adblock Plus comment
/// (`!`), a list header (`[Adblock Plus 2.0]`) or a hosts-file style comment (`# `).
/// Only filter lines count toward `ConversionStats::filters`.
pub(crate) fn is_filter_line(line: &str) -> bool {
    let line = line.trim();
    !(line.is_empty() || line.starts_with('!') || line.starts_with('[') || line.starts_with("# "))
}

#[cfg(test)]
mod tests {
    use super::is_filter_line;

    #[test]
    fn comments_headers_and_blank_lines_are_not_filters() {
        for line in [
            "",
            "   ",
            "! comment",
            "[Adblock Plus 2.0]",
            "# hosts comment",
        ] {
            assert!(!is_filter_line(line), "{line:?}");
        }
    }

    #[test]
    fn filter_syntax_is_a_filter() {
        for line in [
            "||ads.test^",
            "##.ad",
            "example.test$$script",
            "@@||a.test^",
            "#@#.ad",
        ] {
            assert!(is_filter_line(line), "{line:?}");
        }
    }
}
