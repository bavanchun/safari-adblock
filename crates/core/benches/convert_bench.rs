//! `fixture` always runs. `full_lists` needs the pinned snapshot from
//! `scripts/fetch-lists.sh` and panics when it is missing or differs, so a benchmark run can
//! never silently measure other data.

use std::path::PathBuf;
use std::process::Command;

use criterion::{Criterion, criterion_group, criterion_main};
use safari_adblock_core::{ConvertOptions, ListSource, convert};

fn load(path: PathBuf, name: &str) -> ListSource {
    ListSource {
        name: name.into(),
        text: std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display())),
    }
}

fn fixture(c: &mut Criterion) {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures");
    let sources = vec![load(dir.join("golden.txt"), "golden")];
    c.bench_function("fixture", |b| {
        b.iter(|| convert(sources.clone(), ConvertOptions::default()).unwrap())
    });
}

fn full_lists(c: &mut Criterion) {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../lists");
    let ok = Command::new("shasum")
        .args(["-a", "256", "-c", "SHA256SUMS", "--quiet"])
        .current_dir(&dir)
        .status()
        .is_ok_and(|s| s.success());
    assert!(
        ok,
        "lists/ is missing or differs from lists/SHA256SUMS; run scripts/fetch-lists.sh"
    );
    let sources = vec![
        load(dir.join("easylist.txt"), "easylist"),
        load(dir.join("easyprivacy.txt"), "easyprivacy"),
    ];
    let mut group = c.benchmark_group("full_lists");
    group.sample_size(10);
    group.bench_function("easylist+easyprivacy", |b| {
        b.iter(|| convert(sources.clone(), ConvertOptions::default()).unwrap())
    });
    group.finish();
}

criterion_group!(benches, fixture, full_lists);
criterion_main!(benches);
