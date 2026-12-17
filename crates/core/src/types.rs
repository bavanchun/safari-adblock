//! Public types of the conversion API. They are plain owned data (no lifetimes, generics,
//! tuples or adblock types) so the FFI layer can export them unchanged.

use serde::Serialize;

/// One filter list to convert, e.g. EasyList.
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "uniffi", derive(uniffi::Record))]
pub struct ListSource {
    /// Name used in reports, e.g. `easylist`.
    pub name: String,
    /// Full text of the list in Adblock Plus syntax.
    pub text: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "uniffi", derive(uniffi::Record))]
pub struct ConvertOptions {
    /// Maximum rules in one content blocker JSON file. WebKit rejects more than 150,000.
    pub max_rules_per_blocker: u32,
}

/// WebKit's limit for one content rule list, measured on macOS 27.3.
pub const SAFARI_MAX_RULES_PER_BLOCKER: u32 = 150_000;

impl Default for ConvertOptions {
    fn default() -> Self {
        Self {
            max_rules_per_blocker: SAFARI_MAX_RULES_PER_BLOCKER,
        }
    }
}

/// Why a filter was not converted. Owned by this project so reports stay stable when the
/// adblock crate renames its internal error variants.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "snake_case")]
#[cfg_attr(feature = "uniffi", derive(uniffi::Enum))]
pub enum SkipReasonKind {
    /// The adblock parser rejected the line (unsupported or malformed syntax).
    ParseError,
    /// A `$badfilter` rule; it only disables other rules.
    BadFilter,
    /// A rule disabled by a `$badfilter` rule from any source.
    DisabledByBadFilter,
    /// An element hiding exception (`#@#`). The library would turn it into a hide rule for
    /// every other site, so it is skipped.
    CosmeticExceptionUnsupported,
    /// An element hiding filter for given sites whose site names are all invalid; converted,
    /// it would apply on every site.
    CosmeticDomainsInvalid,
    /// A `$domain=` entry written as a regular expression, which Safari cannot express.
    RegexDomainUnsupported,
    /// The adblock library panicked on this line.
    ConverterPanic,
    NeedsDebugMode,
    IfAndUnlessDomainTogether,
    NoSupportedNetworkOptions,
    NetworkRedirectUnsupported,
    NetworkGenerichideUnsupported,
    NetworkBadFilterUnsupported,
    NetworkCspUnsupported,
    NetworkRemoveparamUnsupported,
    FullRegexUnsupported,
    OptimizedRulesUnsupported,
    CosmeticEntitiesUnsupported,
    CosmeticActionRulesUnsupported,
    ScriptletInjectionsUnsupported,
    RuleContainsNonAscii,
    FromNotSupported,
    ProceduralCosmeticFiltersUnsupported,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "uniffi", derive(uniffi::Record))]
pub struct SkippedRule {
    /// `ListSource::name` of the list the line came from.
    pub source: String,
    /// 1-based line number in that list.
    pub line: u32,
    /// The filter text, truncated to `MAX_REPORTED_TEXT` bytes.
    pub text: String,
    pub kind: SkipReasonKind,
    /// Human-readable detail from the library; for reading only, not for matching.
    pub detail: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "uniffi", derive(uniffi::Record))]
pub struct ReasonCount {
    pub kind: SkipReasonKind,
    pub count: u32,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "uniffi", derive(uniffi::Record))]
pub struct ConversionStats {
    /// All lines in all sources, comments and blank lines included.
    pub input_lines: u32,
    /// Lines that are filters: not blank, not a comment, not a list header.
    pub filters: u32,
    /// Filters that produced at least one rule. `converted_filters + skipped == filters`.
    pub converted_filters: u32,
    pub skipped: u32,
    /// Unique rules after deduplication, each counted once even though exception and
    /// important rules are repeated in every blocker.
    pub output_rules: u32,
    pub duplicates_removed: u32,
    pub blockers: u32,
    pub rules_per_blocker: Vec<u32>,
    /// `ignore-previous-rules` rules, repeated in every blocker.
    pub exception_rules: u32,
    /// Rules from `$important` filters, repeated in every blocker after the exceptions.
    pub important_rules: u32,
    /// Sorted by kind.
    pub skipped_by_reason: Vec<ReasonCount>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "uniffi", derive(uniffi::Record))]
pub struct ConversionResult {
    /// One Safari content blocker JSON document per blocker, in order.
    pub blockers: Vec<String>,
    pub skipped: Vec<SkippedRule>,
    pub stats: ConversionStats,
}
