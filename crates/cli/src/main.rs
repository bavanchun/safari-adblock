//! `safari-adblock convert`: converts filter lists into Safari content blocker JSON files.
//!
//! Output goes to `<out>/current/`, replaced as a whole: files are written to a staging
//! directory first and exchanged with `current/` in one atomic rename (macOS `RENAME_SWAP`),
//! so readers see either the old or the new set, a failed run leaves the old set in place,
//! and runs on the same `<out>` are serialized by a lock on `<out>/.lock`.

use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::Instant;

use clap::{Parser, Subcommand};
use safari_adblock_core::{
    ConversionResult, ConvertOptions, ListSource, SAFARI_MAX_RULES_PER_BLOCKER, convert,
};
use serde::Serialize;
use sha2::{Digest, Sha256};

const CORE_VERSION: &str = env!("CARGO_PKG_VERSION");

#[derive(Parser)]
#[command(name = "safari-adblock", version, about)]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Convert filter lists into Safari content blocker JSON files in <OUT>/current/.
    Convert {
        /// Filter list file; repeat for several lists. The file name without extension
        /// names the source in reports.
        #[arg(long = "input", required = true)]
        inputs: Vec<PathBuf>,
        /// Parent directory; the result is written to <OUT>/current/.
        #[arg(long)]
        out: PathBuf,
        /// Maximum rules in one blocker file.
        #[arg(long, default_value_t = SAFARI_MAX_RULES_PER_BLOCKER,
              value_parser = clap::value_parser!(u32).range(1..=SAFARI_MAX_RULES_PER_BLOCKER as i64))]
        max_rules: u32,
    },
}

#[derive(Serialize)]
struct SourceInfo {
    name: String,
    sha256: String,
    bytes: u64,
}

#[derive(Serialize)]
struct Report<'a> {
    core_version: &'a str,
    max_rules_per_blocker: u32,
    sources: &'a [SourceInfo],
    stats: &'a safari_adblock_core::ConversionStats,
}

#[derive(Serialize)]
struct ManifestEntry {
    file: String,
    sha256: String,
    bytes: u64,
}

#[derive(Serialize)]
struct Manifest<'a> {
    core_version: &'a str,
    files: Vec<ManifestEntry>,
}

fn main() -> ExitCode {
    let Command::Convert {
        inputs,
        out,
        max_rules,
    } = Cli::parse().command;
    match run(&inputs, &out, max_rules) {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("error: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run(inputs: &[PathBuf], out: &Path, max_rules: u32) -> Result<(), String> {
    let started = Instant::now();
    let mut sources = Vec::with_capacity(inputs.len());
    let mut infos = Vec::with_capacity(inputs.len());
    for path in inputs {
        let text =
            fs::read_to_string(path).map_err(|e| format!("cannot read {}: {e}", path.display()))?;
        let name = path
            .file_stem()
            .and_then(|s| s.to_str())
            .ok_or_else(|| format!("cannot name source {}", path.display()))?
            .to_string();
        if infos.iter().any(|i: &SourceInfo| i.name == name) {
            return Err(format!(
                "two inputs are named {name}; source names come from file names and must differ"
            ));
        }
        infos.push(SourceInfo {
            name: name.clone(),
            sha256: sha256_hex(text.as_bytes()),
            bytes: text.len() as u64,
        });
        sources.push(ListSource { name, text });
    }

    // Convert fully in memory before touching the output directory. The core skips filters
    // that make the adblock library panic; keep the default hook from printing each one.
    let default_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    let result = convert(
        sources,
        ConvertOptions {
            max_rules_per_blocker: max_rules,
        },
    );
    std::panic::set_hook(default_hook);
    let result = result.map_err(|e| e.to_string())?;
    if result.blockers.is_empty() {
        return Err(
            "no filter converted; refusing to replace the output with an empty set \
             (is the input a filter list?)"
                .into(),
        );
    }
    let files = render(&result, &infos, max_rules)?;

    publish(out, &files)?;
    print_summary(&result, out, started.elapsed().as_secs_f64());
    Ok(())
}

/// Every output file as (name, bytes), `manifest.json` last.
fn render(
    result: &ConversionResult,
    sources: &[SourceInfo],
    max_rules: u32,
) -> Result<Vec<(String, Vec<u8>)>, String> {
    let mut files: Vec<(String, Vec<u8>)> = result
        .blockers
        .iter()
        .enumerate()
        .map(|(i, json)| {
            (
                format!("blocker-{:02}.json", i + 1),
                json.clone().into_bytes(),
            )
        })
        .collect();
    files.push(("skipped.json".into(), to_json(&result.skipped)?));
    files.push((
        "report.json".into(),
        to_json(&Report {
            core_version: CORE_VERSION,
            max_rules_per_blocker: max_rules,
            sources,
            stats: &result.stats,
        })?,
    ));
    let manifest = Manifest {
        core_version: CORE_VERSION,
        files: files
            .iter()
            .map(|(name, bytes)| ManifestEntry {
                file: name.clone(),
                sha256: sha256_hex(bytes),
                bytes: bytes.len() as u64,
            })
            .collect(),
    };
    files.push(("manifest.json".into(), to_json(&manifest)?));
    Ok(files)
}

/// Writes `files` to `<out>/.staging-<pid>/`, then makes it `<out>/current/`.
fn publish(out: &Path, files: &[(String, Vec<u8>)]) -> Result<(), String> {
    match fs::symlink_metadata(out) {
        Ok(m) if !m.is_dir() => return Err(format!("--out {} is not a directory", out.display())),
        Ok(_) => {}
        Err(_) => {
            fs::create_dir_all(out).map_err(|e| format!("cannot create {}: {e}", out.display()))?
        }
    }
    let lock = File::create(out.join(".lock"))
        .map_err(|e| format!("cannot create {}: {e}", out.join(".lock").display()))?;
    lock.lock()
        .map_err(|e| format!("cannot lock {}: {e}", out.display()))?;

    let current = out.join("current");
    recover(out, &current)?;
    let has_current = match fs::symlink_metadata(&current) {
        Ok(m) if m.is_dir() => true,
        Ok(_) => {
            return Err(format!(
                "{} is not a directory; move it away first",
                current.display()
            ));
        }
        Err(_) => false,
    };

    let staging = out.join(format!(".staging-{}", std::process::id()));
    if let Err(e) = write_staging(&staging, files) {
        let _ = fs::remove_dir_all(&staging);
        return Err(e);
    }

    let swapped = if has_current {
        swap(&staging, &current)
    } else {
        fs::rename(&staging, &current)
    };
    if let Err(e) = swapped {
        let _ = fs::remove_dir_all(&staging);
        return Err(format!("cannot move new output into place: {e}"));
    }

    // The new output is live; what follows is cleanup and must not turn into a failure.
    if let Err(e) = sync_dir(out) {
        eprintln!("warning: {e}");
    }
    if has_current && let Err(e) = fs::remove_dir_all(&staging) {
        eprintln!(
            "warning: cannot remove the previous output at {}: {e}",
            staging.display()
        );
    }
    Ok(())
}

/// Cleans up after a run that was killed: deletes leftover staging directories, and
/// directories left by the earlier two-rename scheme, restoring one as `current` if
/// `current` is missing. Runs under the lock, so no other run is using them.
fn recover(out: &Path, current: &Path) -> Result<(), String> {
    let entries = fs::read_dir(out).map_err(|e| format!("cannot read {}: {e}", out.display()))?;
    let mut leftovers: Vec<PathBuf> = entries
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.starts_with(".staging-") || n.starts_with(".previous-"))
        })
        .collect();
    leftovers.sort();
    if fs::symlink_metadata(current).is_err()
        && let Some(previous) = leftovers.iter().position(|p| {
            p.file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.starts_with(".previous-"))
        })
    {
        let previous = leftovers.remove(previous);
        fs::rename(&previous, current).map_err(|e| {
            format!(
                "cannot restore {} as {}: {e}",
                previous.display(),
                current.display()
            )
        })?;
        eprintln!(
            "warning: restored {} from an interrupted run",
            current.display()
        );
    }
    for path in leftovers {
        fs::remove_dir_all(&path)
            .map_err(|e| format!("cannot remove leftover {}: {e}", path.display()))?;
    }
    Ok(())
}

/// Exchanges two directories in one atomic step.
#[cfg(target_os = "macos")]
fn swap(a: &Path, b: &Path) -> std::io::Result<()> {
    use std::ffi::CString;
    use std::os::raw::{c_char, c_int, c_uint};
    use std::os::unix::ffi::OsStrExt;

    unsafe extern "C" {
        fn renamex_np(from: *const c_char, to: *const c_char, flags: c_uint) -> c_int;
    }
    const RENAME_SWAP: c_uint = 0x2;

    let a = CString::new(a.as_os_str().as_bytes())?;
    let b = CString::new(b.as_os_str().as_bytes())?;
    // SAFETY: both pointers are valid NUL-terminated strings that outlive the call.
    if unsafe { renamex_np(a.as_ptr(), b.as_ptr(), RENAME_SWAP) } == 0 {
        Ok(())
    } else {
        Err(std::io::Error::last_os_error())
    }
}

/// Elsewhere (development builds only; the product targets macOS): two renames, with a short
/// window where `b` is missing that `recover` repairs on the next run.
#[cfg(not(target_os = "macos"))]
fn swap(a: &Path, b: &Path) -> std::io::Result<()> {
    let previous = b.with_file_name(format!(".previous-{}", std::process::id()));
    fs::rename(b, &previous)?;
    if let Err(e) = fs::rename(a, b) {
        fs::rename(&previous, b)?;
        return Err(e);
    }
    fs::rename(&previous, a)
}

fn write_staging(staging: &Path, files: &[(String, Vec<u8>)]) -> Result<(), String> {
    fs::create_dir(staging).map_err(|e| format!("cannot create {}: {e}", staging.display()))?;
    for (name, bytes) in files {
        let path = staging.join(name);
        let mut file =
            File::create(&path).map_err(|e| format!("cannot create {}: {e}", path.display()))?;
        file.write_all(bytes)
            .and_then(|()| file.sync_all())
            .map_err(|e| format!("cannot write {}: {e}", path.display()))?;
    }
    sync_dir(staging)
}

fn sync_dir(dir: &Path) -> Result<(), String> {
    File::open(dir)
        .and_then(|d| d.sync_all())
        .map_err(|e| format!("cannot sync {}: {e}", dir.display()))
}

fn to_json<T: Serialize + ?Sized>(value: &T) -> Result<Vec<u8>, String> {
    let mut bytes = serde_json::to_vec_pretty(value).map_err(|e| e.to_string())?;
    bytes.push(b'\n');
    Ok(bytes)
}

fn sha256_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

fn print_summary(result: &ConversionResult, out: &Path, seconds: f64) {
    let s = &result.stats;
    println!(
        "filters {}  converted {}  skipped {}  rules {}  duplicates removed {}",
        s.filters, s.converted_filters, s.skipped, s.output_rules, s.duplicates_removed
    );
    println!(
        "exception rules {} (in every blocker)  important rules {}",
        s.exception_rules, s.important_rules
    );
    for r in &s.skipped_by_reason {
        let kind = serde_json::to_value(r.kind).unwrap_or_default();
        println!("  skipped {:>6}  {}", r.count, kind.as_str().unwrap_or("?"));
    }
    println!(
        "blockers {}  rules per blocker {:?}",
        s.blockers, s.rules_per_blocker
    );
    println!("wrote {} in {seconds:.2} s", out.join("current").display());
}
