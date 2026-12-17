use crate::error::CoreError;

/// Canonical rules grouped by where they must sit in every blocker.
pub(crate) struct Groups {
    /// Block and hide rules; split across blockers.
    pub regular: Vec<String>,
    /// `ignore-previous-rules` rules. Safari only applies them to rules earlier in the same
    /// blocker, so every blocker repeats all of them after its regular rules.
    pub exceptions: Vec<String>,
    /// Rules from `$important` filters, placed after the exceptions so no exception can
    /// cancel them.
    pub important: Vec<String>,
    /// Trailing rules for every blocker (the first-party document exception).
    pub trailer: Vec<String>,
}

/// Splits the groups into blockers of at most `max` rules each:
/// `regular slice + exceptions + important + trailer`.
pub(crate) fn chunk(groups: &Groups, max: u32) -> Result<Vec<Vec<&str>>, CoreError> {
    let fixed = groups.exceptions.len() + groups.important.len() + groups.trailer.len();
    let max = max as usize;
    let fits = if groups.regular.is_empty() {
        fixed <= max
    } else {
        fixed < max
    };
    if !fits {
        return Err(CoreError::FixedRulesExceedLimit {
            fixed: fixed as u32,
            limit: max as u32,
        });
    }
    if groups.regular.is_empty() && fixed == 0 {
        return Ok(Vec::new());
    }

    let tail = || {
        groups
            .exceptions
            .iter()
            .chain(&groups.important)
            .chain(&groups.trailer)
            .map(String::as_str)
    };
    if groups.regular.is_empty() {
        return Ok(vec![tail().collect()]);
    }
    Ok(groups
        .regular
        .chunks(max - fixed)
        .map(|slice| slice.iter().map(String::as_str).chain(tail()).collect())
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn strings(prefix: &str, n: usize) -> Vec<String> {
        (0..n).map(|i| format!("{prefix}{i}")).collect()
    }

    #[test]
    fn every_blocker_ends_with_exceptions_then_important_then_trailer() {
        let groups = Groups {
            regular: strings("a", 20),
            exceptions: strings("e", 3),
            important: strings("i", 2),
            trailer: strings("t", 1),
        };
        let blockers = chunk(&groups, 10).unwrap();
        assert_eq!(blockers.len(), 5); // 20 regular rules, 4 per blocker
        for b in &blockers {
            assert!(b.len() <= 10);
            assert_eq!(&b[b.len() - 6..], ["e0", "e1", "e2", "i0", "i1", "t0"]);
        }
        let regular: Vec<_> = blockers.iter().flat_map(|b| &b[..b.len() - 6]).collect();
        assert_eq!(regular.len(), 20);
    }

    #[test]
    fn fixed_rules_at_the_limit_fail() {
        let groups = Groups {
            regular: strings("a", 1),
            exceptions: strings("e", 9),
            important: Vec::new(),
            trailer: strings("t", 1),
        };
        assert_eq!(
            chunk(&groups, 10).unwrap_err(),
            CoreError::FixedRulesExceedLimit {
                fixed: 10,
                limit: 10
            }
        );
    }

    #[test]
    fn only_fixed_rules_make_one_blocker() {
        let groups = Groups {
            regular: Vec::new(),
            exceptions: strings("e", 2),
            important: Vec::new(),
            trailer: Vec::new(),
        };
        assert_eq!(chunk(&groups, 2).unwrap(), vec![vec!["e0", "e1"]]);
    }

    #[test]
    fn nothing_to_convert_makes_no_blocker() {
        let groups = Groups {
            regular: Vec::new(),
            exceptions: Vec::new(),
            important: Vec::new(),
            trailer: Vec::new(),
        };
        assert!(chunk(&groups, 10).unwrap().is_empty());
    }
}
