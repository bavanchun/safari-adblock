use thiserror::Error;

#[derive(Debug, Clone, PartialEq, Eq, Error)]
#[cfg_attr(feature = "uniffi", derive(uniffi::Error))]
pub enum CoreError {
    /// Exception, important and fixed rules are repeated in every blocker, so they alone
    /// must leave room under the per-blocker limit.
    #[error(
        "{fixed} rules must appear in every blocker but the limit is {limit} rules per blocker"
    )]
    FixedRulesExceedLimit { fixed: u32, limit: u32 },
    #[error("max_rules_per_blocker must be between 1 and {max}, got {value}")]
    InvalidMaxRules { value: u32, max: u32 },
    #[error("cannot serialize rules: {message}")]
    Serialize { message: String },
}
