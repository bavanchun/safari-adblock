use std::path::{Path, PathBuf};
use std::process::{Command, Output};

use serde_json::Value;
use sha2::{Digest, Sha256};

fn fixture() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/edge-cases.txt")
}

fn temp_dir(name: &str) -> PathBuf {
    let dir =
        std::env::temp_dir().join(format!("safari-adblock-cli-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    dir
}

fn convert(out: &Path, extra: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_safari-adblock"))
        .arg("convert")
        .arg("--input")
        .arg(fixture())
        .arg("--out")
        .arg(out)
        .args(extra)
        .output()
        .expect("run safari-adblock")
}

fn read_json(path: &Path) -> Value {
    serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap()
}

fn entry_names(dir: &Path) -> Vec<String> {
    std::fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().file_name().into_string().unwrap())
        .collect()
}

fn files(dir: &Path) -> Vec<(String, Vec<u8>)> {
    let mut entries: Vec<_> = std::fs::read_dir(dir)
        .unwrap()
        .map(|e| {
            let e = e.unwrap();
            (
                e.file_name().into_string().unwrap(),
                std::fs::read(e.path()).unwrap(),
            )
        })
        .collect();
    entries.sort();
    entries
}

#[test]
fn writes_blockers_reports_and_a_matching_manifest() {
    let out = temp_dir("manifest");
    let run = convert(&out, &["--max-rules", "5"]);
    assert!(
        run.status.success(),
        "{}",
        String::from_utf8_lossy(&run.stderr)
    );

    let current = out.join("current");
    let report = read_json(&current.join("report.json"));
    let stats = &report["stats"];
    let blockers = stats["blockers"].as_u64().unwrap();
    assert!(
        blockers > 1,
        "fixture should need several blockers at --max-rules 5"
    );
    for i in 1..=blockers {
        let rules = read_json(&current.join(format!("blocker-{i:02}.json")));
        assert!(rules.as_array().unwrap().len() <= 5);
    }
    assert_eq!(
        stats["converted_filters"].as_u64().unwrap() + stats["skipped"].as_u64().unwrap(),
        stats["filters"].as_u64().unwrap()
    );
    assert_eq!(report["sources"][0]["name"], "edge-cases");

    let skipped = read_json(&current.join("skipped.json"));
    assert!(
        skipped
            .as_array()
            .unwrap()
            .iter()
            .all(|s| s["kind"].is_string())
    );

    let manifest = read_json(&current.join("manifest.json"));
    let listed = manifest["files"].as_array().unwrap();
    assert_eq!(listed.len() as u64, blockers + 2);
    for entry in listed {
        let bytes = std::fs::read(current.join(entry["file"].as_str().unwrap())).unwrap();
        let hex: String = Sha256::digest(&bytes)
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect();
        assert_eq!(entry["sha256"], hex);
    }
    assert_eq!(
        entry_names(&out),
        ["current"],
        "no staging or previous directory left behind"
    );
    std::fs::remove_dir_all(&out).unwrap();
}

#[test]
fn two_processes_write_identical_bytes() {
    let a = temp_dir("det-a");
    let b = temp_dir("det-b");
    assert!(convert(&a, &[]).status.success());
    assert!(convert(&b, &[]).status.success());
    assert_eq!(files(&a.join("current")), files(&b.join("current")));
    std::fs::remove_dir_all(&a).unwrap();
    std::fs::remove_dir_all(&b).unwrap();
}

#[test]
fn a_failed_run_keeps_the_previous_output() {
    let out = temp_dir("failure");
    assert!(convert(&out, &[]).status.success());
    let before = files(&out.join("current"));

    // The fixture has exception rules plus the first-party trailer, which cannot fit in two.
    let run = convert(&out, &["--max-rules", "2"]);
    assert!(!run.status.success());
    assert!(String::from_utf8_lossy(&run.stderr).contains("limit is 2"));
    assert_eq!(files(&out.join("current")), before);
    assert_eq!(
        entry_names(&out),
        ["current"],
        "no staging directory left behind"
    );
    std::fs::remove_dir_all(&out).unwrap();
}

#[test]
fn a_missing_input_fails_without_output() {
    let out = temp_dir("missing");
    let run = Command::new(env!("CARGO_BIN_EXE_safari-adblock"))
        .args(["convert", "--input", "no-such-list.txt", "--out"])
        .arg(&out)
        .output()
        .unwrap();
    assert!(!run.status.success());
    assert!(!out.exists());
}
