use std::collections::HashSet;

/// Removes repeated canonical rules, keeping the first occurrence and the original order.
/// Returns the unique rules and how many were removed.
pub(crate) fn dedupe(rules: Vec<String>) -> (Vec<String>, u32) {
    let mut seen = HashSet::with_capacity(rules.len());
    let before = rules.len();
    let unique: Vec<String> = rules
        .into_iter()
        .filter(|r| seen.insert(r.clone()))
        .collect();
    let removed = before - unique.len();
    (unique, removed as u32)
}

#[cfg(test)]
mod tests {
    use super::dedupe;

    #[test]
    fn keeps_first_occurrence_and_order() {
        let input = ["b", "a", "b", "c", "a"].map(String::from).to_vec();
        let (unique, removed) = dedupe(input);
        assert_eq!(unique, ["b", "a", "c"]);
        assert_eq!(removed, 2);
    }
}
