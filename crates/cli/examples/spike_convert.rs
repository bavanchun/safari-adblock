//! Conversion spike: converts the first N filters of a list with adblock-rust in two ways
//! and compares them.
//!
//! - batch: `FilterSet::into_content_blocking`, the library's own pipeline.
//! - per-line: `parse_filter` + `CbRuleEquivalent::try_from` for every line, after removing
//!   `$badfilter` rules and the rules they cancel (calling `try_from` on a `$badfilter` rule
//!   trips a `debug_assert!` inside the library).
//!
//! Usage: `spike_convert <list> [N] [--emit batch|per-line]`. The chosen JSON goes to stdout,
//! the comparison summary to stderr.

use std::collections::{BTreeMap, HashSet};
use std::panic::{self, AssertUnwindSafe};

use adblock::content_blocking::{CbRule, CbRuleEquivalent, CbType};
use adblock::filters::cosmetic::CosmeticFilterMask;
use adblock::lists::{FilterSet, ParseOptions, ParsedLine, parse_filter};

fn is_filter_line(line: &str) -> bool {
    let line = line.trim();
    !(line.is_empty()
        || line.starts_with('!')
        || line.starts_with("[Adblock")
        || line.starts_with("# "))
}

struct PerLine {
    rules: Vec<CbRule>,
    converted: usize,
    skipped: BTreeMap<String, usize>,
    important: usize,
    unhide: usize,
}

fn per_line(filters: &[&str]) -> PerLine {
    let opts = ParseOptions::default();
    let mut out = PerLine {
        rules: Vec::new(),
        converted: 0,
        skipped: BTreeMap::new(),
        important: 0,
        unhide: 0,
    };

    let parsed: Vec<Result<ParsedLine, String>> = filters
        .iter()
        .map(
            |line| match panic::catch_unwind(|| parse_filter(line, true, opts)) {
                Ok(Ok(p)) => Ok(p),
                Ok(Err(e)) => Err(format!("parse error: {e}")),
                Err(_) => Err("panic while parsing".to_string()),
            },
        )
        .collect();

    let bad_ids: HashSet<_> = parsed
        .iter()
        .filter_map(|p| match p {
            Ok(ParsedLine::Network(f)) if f.is_badfilter() => Some(f.get_id()),
            _ => None,
        })
        .collect();

    for p in parsed {
        let line = match p {
            Ok(line) => line,
            Err(reason) => {
                *out.skipped.entry(reason).or_default() += 1;
                continue;
            }
        };
        match &line {
            ParsedLine::Network(f) if f.is_badfilter() => {
                *out.skipped.entry("badfilter".into()).or_default() += 1;
                continue;
            }
            ParsedLine::Network(f) if bad_ids.contains(&f.get_id()) => {
                *out.skipped
                    .entry("disabled by badfilter".into())
                    .or_default() += 1;
                continue;
            }
            ParsedLine::Network(f) => {
                use adblock::filters::network::NetworkFilterMaskHelper;
                if f.is_important() {
                    out.important += 1;
                }
            }
            ParsedLine::Cosmetic(f) if f.mask.contains(CosmeticFilterMask::UNHIDE) => {
                out.unhide += 1;
            }
            ParsedLine::Cosmetic(_) => {}
        }
        match panic::catch_unwind(AssertUnwindSafe(|| CbRuleEquivalent::try_from(line))) {
            Ok(Ok(eq)) => {
                out.converted += 1;
                out.rules.extend(eq);
            }
            Ok(Err(reason)) => *out.skipped.entry(format!("{reason:?}")).or_default() += 1,
            Err(_) => {
                *out.skipped
                    .entry("panic while converting".into())
                    .or_default() += 1
            }
        }
    }
    out
}

fn action_counts(rules: &[CbRule]) -> BTreeMap<String, usize> {
    let mut counts = BTreeMap::new();
    for r in rules {
        let key = match r.action.typ {
            CbType::Block => "block",
            CbType::CssDisplayNone => "css-display-none",
            CbType::IgnorePreviousRules => "ignore-previous-rules",
            _ => "other",
        };
        *counts.entry(key.to_string()).or_default() += 1;
    }
    counts
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let path = args
        .first()
        .expect("usage: spike_convert <list> [N] [--emit batch|per-line]");
    let limit = match args.get(1).filter(|a| !a.starts_with("--")) {
        Some(n) => n.parse::<usize>().expect("N must be a positive integer"),
        None => usize::MAX,
    };
    let emit_per_line = args
        .windows(2)
        .any(|w| w[0] == "--emit" && w[1] == "per-line");

    let text = std::fs::read_to_string(path).expect("read list");
    let filters: Vec<&str> = text
        .lines()
        .filter(|l| is_filter_line(l))
        .take(limit)
        .collect();

    // Silence the default panic printer; panics are counted instead.
    panic::set_hook(Box::new(|_| {}));

    let mut set = FilterSet::new(true);
    set.add_filter_list(filters.join("\n"), ParseOptions::default());
    let batch = panic::catch_unwind(AssertUnwindSafe(|| set.into_content_blocking()));
    let per = per_line(&filters);
    let _ = panic::take_hook();

    eprintln!("filters read: {}", filters.len());
    match &batch {
        Ok(Ok((rules, used))) => eprintln!(
            "batch: {} filters converted, {} rules {:?}",
            used.len(),
            rules.len(),
            action_counts(rules)
        ),
        Ok(Err(())) => eprintln!("batch: into_content_blocking returned Err(())"),
        Err(_) => eprintln!("batch: PANIC inside into_content_blocking"),
    }
    eprintln!(
        "per-line: {} filters converted, {} rules {:?}",
        per.converted,
        per.rules.len(),
        action_counts(&per.rules)
    );
    eprintln!(
        "per-line: $important network filters: {}, #@# filters: {}",
        per.important, per.unhide
    );
    for (reason, n) in &per.skipped {
        eprintln!("per-line skipped {n:>6}  {reason}");
    }

    let rules = if emit_per_line {
        eprintln!(
            "warning: per-line output keeps list order, so exceptions do not follow the rules \
             they cancel and there is no first-party trailer; use it for counts, not in Safari"
        );
        &per.rules
    } else {
        match &batch {
            Ok(Ok((rules, _))) => rules,
            _ => std::process::exit(1),
        }
    };
    println!(
        "{}",
        serde_json::to_string_pretty(rules).expect("serialize")
    );
}
