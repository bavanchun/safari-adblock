//! Byte-for-byte comparison with reviewed output. Regenerate after an intended change with
//! `UPDATE_GOLDEN=1 cargo test -p safari-adblock-core --test golden_tests`, then review the diff.

use std::path::PathBuf;

use safari_adblock_core::{ConvertOptions, ListSource, convert};

fn dir(name: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("tests")
        .join(name)
}

fn check(name: &str, actual: &str) {
    let path = dir("golden").join(name);
    if std::env::var_os("UPDATE_GOLDEN").is_some() {
        std::fs::write(&path, actual).unwrap();
        return;
    }
    let expected = std::fs::read_to_string(&path)
        .unwrap_or_else(|e| panic!("{}: {e}; run with UPDATE_GOLDEN=1", path.display()));
    assert_eq!(actual, expected, "{name} differs from the golden file");
}

#[test]
fn golden_fixture_output_is_unchanged() {
    let text = std::fs::read_to_string(dir("fixtures").join("golden.txt")).unwrap();
    let result = convert(
        vec![ListSource {
            name: "golden".into(),
            text,
        }],
        ConvertOptions {
            max_rules_per_blocker: 8,
        },
    )
    .unwrap();

    for (i, blocker) in result.blockers.iter().enumerate() {
        check(&format!("blocker-{i:02}.json"), blocker);
    }
    check(
        "skipped.json",
        &serde_json::to_string_pretty(&result.skipped).unwrap(),
    );
    check(
        "stats.json",
        &serde_json::to_string_pretty(&result.stats).unwrap(),
    );
}
