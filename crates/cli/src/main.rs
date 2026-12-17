//! `safari-adblock convert`: converts filter lists into Safari content blocker JSON files.
//!
//! Output goes to `<out>/current/`, replaced as a whole: files are written to a staging
//! directory first and swapped in by rename, so a failed run never leaves partial output and
//! the previous `current/` stays intact.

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
              value_parser = clap::value_parser!(u32).range(1..))]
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
        infos.push(SourceInfo {
            name: name.clone(),
            sha256: sha256_hex(text.as_bytes()),
            bytes: text.len() as u64,
        });
        sources.push(ListSource { name, text });
    }

    // Convert fully in memory before touching the output directory.
    let result = convert(
        sources,
        ConvertOptions {
            max_rules_per_blocker: max_rules,
        },
    )
    .map_err(|e| e.to_string())?;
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

/// Writes `files` to `<out>/.staging-<pid>/`, then swaps it in as `<out>/current/`.
fn publish(out: &Path, files: &[(String, Vec<u8>)]) -> Result<(), String> {
    fs::create_dir_all(out).map_err(|e| format!("cannot create {}: {e}", out.display()))?;
    let pid = std::process::id();
    let staging = out.join(format!(".staging-{pid}"));
    let previous = out.join(format!(".previous-{pid}"));
    let current = out.join("current");

    let staged = write_staging(&staging, files);
    if let Err(e) = staged {
        let _ = fs::remove_dir_all(&staging);
        return Err(e);
    }

    let had_current = current.exists();
    if had_current && let Err(e) = fs::rename(&current, &previous) {
        let _ = fs::remove_dir_all(&staging);
        return Err(format!("cannot move old output aside: {e}"));
    }
    if let Err(e) = fs::rename(&staging, &current) {
        if had_current {
            let _ = fs::rename(&previous, &current);
        }
        let _ = fs::remove_dir_all(&staging);
        return Err(format!("cannot move new output into place: {e}"));
    }
    sync_dir(out)?;
    if had_current {
        fs::remove_dir_all(&previous)
            .map_err(|e| format!("cannot remove {}: {e}", previous.display()))?;
    }
    Ok(())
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
