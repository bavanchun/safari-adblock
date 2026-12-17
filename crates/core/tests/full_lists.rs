//! Converts the pinned EasyList and EasyPrivacy snapshot. Needs `scripts/fetch-lists.sh`
//! first; run with `cargo test -p safari-adblock-core --release -- --ignored`.

use std::path::PathBuf;
use std::process::Command;

use safari_adblock_core::{ConvertOptions, ListSource, SAFARI_MAX_RULES_PER_BLOCKER, convert};

fn lists_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../lists")
}

#[test]
#[ignore = "needs lists/ from scripts/fetch-lists.sh"]
fn pinned_lists_convert_within_safari_limits() {
    let dir = lists_dir();
    let status = Command::new("shasum")
        .args(["-a", "256", "-c", "SHA256SUMS", "--quiet"])
        .current_dir(&dir)
        .status()
        .expect("run shasum");
    assert!(
        status.success(),
        "lists/ does not match lists/SHA256SUMS; run scripts/fetch-lists.sh (or --pin and re-measure)"
    );

    let sources = ["easylist", "easyprivacy"]
        .map(|name| ListSource {
            name: name.into(),
            text: std::fs::read_to_string(dir.join(format!("{name}.txt"))).unwrap(),
        })
        .to_vec();
    let result = convert(sources, ConvertOptions::default()).unwrap();
    let s = &result.stats;

    assert!(s.blockers >= 1);
    assert!(
        s.rules_per_blocker
            .iter()
            .all(|&n| n <= SAFARI_MAX_RULES_PER_BLOCKER)
    );
    assert_eq!(s.converted_filters + s.skipped, s.filters);
    assert!(s.important_rules > 0, "EasyPrivacy has $important filters");
    eprintln!("{s:#?}");
}
