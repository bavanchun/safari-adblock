//! Per-line conversion. Each filter is parsed and converted on its own, inside
//! `catch_unwind`, so one malformed line cannot abort the whole list (the library's batch
//! `into_content_blocking` panics on some `$domain=` values) and every skipped line keeps
//! its source and line number.

use std::collections::HashSet;
use std::panic::{self, AssertUnwindSafe};

use adblock::content_blocking::{CbRuleEquivalent, CbType};
use adblock::filters::cosmetic::CosmeticFilterMask;
use adblock::filters::network::NetworkFilterMaskHelper;
use adblock::lists::{ParseOptions, ParsedLine, parse_filter};

use crate::canonical::canonical_json;
use crate::classify::is_filter_line;
use crate::error::CoreError;
use crate::reason;
use crate::types::{ListSource, SkipReasonKind, SkippedRule};

/// Longest filter text copied into a `SkippedRule`, in bytes.
pub(crate) const MAX_REPORTED_TEXT: usize = 512;

/// Canonical rules in list order, before deduplication.
#[derive(Default)]
pub(crate) struct Converted {
    pub regular: Vec<String>,
    pub exceptions: Vec<String>,
    pub important: Vec<String>,
    pub skipped: Vec<SkippedRule>,
    pub input_lines: u32,
    pub filters: u32,
    pub converted_filters: u32,
    /// The library appends a first-party document exception when any network filter
    /// converted; the caller mirrors that.
    pub any_network_converted: bool,
}

/// Where a filter came from; copied into every `SkippedRule`.
#[derive(Clone, Copy)]
struct Origin<'a> {
    source: &'a str,
    number: u32,
    text: &'a str,
}

struct Line<'a> {
    origin: Origin<'a>,
    parsed: Result<ParsedLine<'a>, (SkipReasonKind, String)>,
}

pub(crate) fn run(sources: &[ListSource]) -> Result<Converted, CoreError> {
    let mut out = Converted::default();
    let opts = ParseOptions::default();

    let mut lines = Vec::new();
    for source in sources {
        for (index, raw) in source.text.lines().enumerate() {
            out.input_lines += 1;
            if !is_filter_line(raw) {
                continue;
            }
            out.filters += 1;
            let text = raw.trim();
            let parsed =
                match panic::catch_unwind(AssertUnwindSafe(|| parse_filter(text, true, opts))) {
                    Ok(Ok(parsed)) => Ok(parsed),
                    Ok(Err(e)) => Err((SkipReasonKind::ParseError, e.to_string())),
                    Err(payload) => Err((SkipReasonKind::ConverterPanic, panic_message(&payload))),
                };
            lines.push(Line {
                origin: Origin {
                    source: &source.name,
                    number: index as u32 + 1,
                    text,
                },
                parsed,
            });
        }
    }

    // A `$badfilter` rule disables matching rules from every source, as in the library.
    let bad_ids: HashSet<_> = lines
        .iter()
        .filter_map(|l| match &l.parsed {
            Ok(ParsedLine::Network(f)) if f.is_badfilter() => Some(f.get_id()),
            _ => None,
        })
        .collect();

    for Line { origin, parsed } in lines {
        let line = origin;
        let parsed = match parsed {
            Ok(parsed) => parsed,
            Err((kind, detail)) => {
                out.skipped.push(skipped(&line, kind, detail));
                continue;
            }
        };

        let (is_network, is_important) = match &parsed {
            ParsedLine::Network(f) if f.is_badfilter() => {
                out.skipped
                    .push(skipped(&line, SkipReasonKind::BadFilter, String::new()));
                continue;
            }
            ParsedLine::Network(f) if bad_ids.contains(&f.get_id()) => {
                out.skipped.push(skipped(
                    &line,
                    SkipReasonKind::DisabledByBadFilter,
                    String::new(),
                ));
                continue;
            }
            ParsedLine::Network(f) => (true, f.is_important() && !f.is_exception()),
            ParsedLine::Cosmetic(f) if f.mask.contains(CosmeticFilterMask::UNHIDE) => {
                out.skipped.push(skipped(
                    &line,
                    SkipReasonKind::CosmeticExceptionUnsupported,
                    String::new(),
                ));
                continue;
            }
            ParsedLine::Cosmetic(_) => (false, false),
        };

        let rules =
            match panic::catch_unwind(AssertUnwindSafe(|| CbRuleEquivalent::try_from(parsed))) {
                Ok(Ok(equivalent)) => equivalent,
                Ok(Err(failure)) => {
                    let kind = reason::from_failure(&failure);
                    out.skipped
                        .push(skipped(&line, kind, format!("{failure:?}")));
                    continue;
                }
                Err(payload) => {
                    out.skipped.push(skipped(
                        &line,
                        SkipReasonKind::ConverterPanic,
                        panic_message(&payload),
                    ));
                    continue;
                }
            };

        out.converted_filters += 1;
        out.any_network_converted |= is_network;
        for rule in rules {
            let json = canonical_json(&rule)?;
            if matches!(rule.action.typ, CbType::IgnorePreviousRules) {
                out.exceptions.push(json);
            } else if is_important {
                out.important.push(json);
            } else {
                out.regular.push(json);
            }
        }
    }
    Ok(out)
}

fn skipped(line: &Origin<'_>, kind: SkipReasonKind, detail: String) -> SkippedRule {
    SkippedRule {
        source: line.source.to_string(),
        line: line.number,
        text: truncate(line.text, MAX_REPORTED_TEXT).to_string(),
        kind,
        detail,
    }
}

fn truncate(text: &str, max: usize) -> &str {
    if text.len() <= max {
        return text;
    }
    let mut end = max;
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    &text[..end]
}

fn panic_message(payload: &Box<dyn std::any::Any + Send>) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|s| s.to_string())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "panic".to_string())
}

#[cfg(test)]
mod tests {
    use super::truncate;

    #[test]
    fn truncate_respects_char_boundaries() {
        assert_eq!(truncate("abc", 5), "abc");
        assert_eq!(truncate("例え", 4), "例");
    }
}
