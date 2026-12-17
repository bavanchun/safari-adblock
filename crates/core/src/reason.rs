use adblock::content_blocking::CbRuleCreationFailure;

use crate::types::SkipReasonKind;

/// Maps the library's failure to this project's reason. The match has no wildcard arm on
/// purpose: a new variant in an adblock upgrade must fail to compile here.
pub(crate) fn from_failure(failure: &CbRuleCreationFailure) -> SkipReasonKind {
    use CbRuleCreationFailure as F;
    use SkipReasonKind as K;
    match failure {
        F::NeedsDebugMode => K::NeedsDebugMode,
        F::UnlessAndIfDomainTogetherUnsupported => K::IfAndUnlessDomainTogether,
        F::NoSupportedNetworkOptions(_) => K::NoSupportedNetworkOptions,
        F::NetworkRedirectUnsupported => K::NetworkRedirectUnsupported,
        F::NetworkGenerichideUnsupported => K::NetworkGenerichideUnsupported,
        F::NetworkBadFilterUnsupported => K::NetworkBadFilterUnsupported,
        F::NetworkCspUnsupported => K::NetworkCspUnsupported,
        F::NetworkRemoveparamUnsupported => K::NetworkRemoveparamUnsupported,
        F::FullRegexUnsupported => K::FullRegexUnsupported,
        F::OptimizedRulesUnsupported => K::OptimizedRulesUnsupported,
        F::CosmeticEntitiesUnsupported => K::CosmeticEntitiesUnsupported,
        F::CosmeticActionRulesNotSupported => K::CosmeticActionRulesUnsupported,
        F::ScriptletInjectionsNotSupported => K::ScriptletInjectionsUnsupported,
        F::RuleContainsNonASCII => K::RuleContainsNonAscii,
        F::FromNotSupported => K::FromNotSupported,
        F::ProceduralCosmeticFiltersUnsupported => K::ProceduralCosmeticFiltersUnsupported,
    }
}
