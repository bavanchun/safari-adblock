//! Converts adblock filter lists (EasyList syntax) into Safari content blocker JSON.
//!
//! Each filter is converted on its own with adblock-rust. Every blocker holds a slice of the
//! block and hide rules followed by all exception rules, all `$important` rules and the
//! first-party document exception, so exceptions and important rules behave the same in
//! every blocker. Rules are serialized canonically, so the same input yields the same bytes.

mod canonical;
mod chunk;
mod classify;
mod dedupe;
mod error;
mod pipeline;
mod reason;
mod types;

use std::collections::BTreeMap;

pub use error::CoreError;
pub use types::{
    ConversionResult, ConversionStats, ConvertOptions, ListSource, ReasonCount,
    SAFARI_MAX_RULES_PER_BLOCKER, SkipReasonKind, SkippedRule,
};

#[cfg(feature = "uniffi")]
uniffi::setup_scaffolding!();

// Bad filters are isolated with `catch_unwind`; with `panic = "abort"` one malformed line
// would kill the host process instead of being skipped.
#[cfg(panic = "abort")]
compile_error!("safari-adblock-core requires panic = \"unwind\"");

/// Options with Safari's per-blocker limit, for callers that cannot use `Default`.
#[cfg_attr(feature = "uniffi", uniffi::export)]
pub fn default_convert_options() -> ConvertOptions {
    ConvertOptions::default()
}

/// Version of this library, from the workspace `Cargo.toml`.
#[cfg_attr(feature = "uniffi", uniffi::export)]
pub fn core_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

/// Converts the given lists into Safari content blocker JSON documents.
#[cfg_attr(feature = "uniffi", uniffi::export)]
pub fn convert(
    sources: Vec<ListSource>,
    options: ConvertOptions,
) -> Result<ConversionResult, CoreError> {
    let max = options.max_rules_per_blocker;
    if max == 0 || max > SAFARI_MAX_RULES_PER_BLOCKER {
        return Err(CoreError::InvalidMaxRules {
            value: max,
            max: SAFARI_MAX_RULES_PER_BLOCKER,
        });
    }
    let converted = pipeline::run(&sources)?;

    let (exceptions, removed_exceptions) = dedupe::dedupe(converted.exceptions);
    let (important, removed_important) = dedupe::dedupe(converted.important);
    // A regular copy of an important rule is redundant: the important copy comes later in
    // every blocker and already blocks the same requests.
    let important_set: std::collections::HashSet<&str> =
        important.iter().map(String::as_str).collect();
    let regular_before = converted.regular.len();
    let regular: Vec<String> = converted
        .regular
        .into_iter()
        .filter(|r| !important_set.contains(r.as_str()))
        .collect();
    let removed_shadowed = (regular_before - regular.len()) as u32;
    let (regular, removed_regular) = dedupe::dedupe(regular);
    let trailer = if converted.any_network_converted {
        vec![canonical::canonical_json(
            &adblock::content_blocking::ignore_previous_fp_documents(),
        )?]
    } else {
        Vec::new()
    };

    let groups = chunk::Groups {
        regular,
        exceptions,
        important,
        trailer,
    };
    let chunks = chunk::chunk(&groups, max)?;
    let rules_per_blocker = chunks.iter().map(|rules| rules.len() as u32).collect();
    let blockers: Vec<String> = chunks
        .iter()
        .map(|rules| format!("[{}]", rules.join(",")))
        .collect();

    let mut by_reason: BTreeMap<SkipReasonKind, u32> = BTreeMap::new();
    for s in &converted.skipped {
        *by_reason.entry(s.kind).or_default() += 1;
    }

    let stats = ConversionStats {
        input_lines: converted.input_lines,
        filters: converted.filters,
        converted_filters: converted.converted_filters,
        skipped: converted.skipped.len() as u32,
        output_rules: (groups.regular.len()
            + groups.exceptions.len()
            + groups.important.len()
            + groups.trailer.len()) as u32,
        duplicates_removed: removed_regular
            + removed_exceptions
            + removed_important
            + removed_shadowed,
        blockers: blockers.len() as u32,
        rules_per_blocker,
        exception_rules: groups.exceptions.len() as u32,
        important_rules: groups.important.len() as u32,
        skipped_by_reason: by_reason
            .into_iter()
            .map(|(kind, count)| ReasonCount { kind, count })
            .collect(),
    };

    Ok(ConversionResult {
        blockers,
        skipped: converted.skipped,
        stats,
    })
}

#[cfg(test)]
mod tests {
    #[test]
    fn core_version_is_the_package_version() {
        assert_eq!(super::core_version(), env!("CARGO_PKG_VERSION"));
        assert!(!super::core_version().is_empty());
    }
}
