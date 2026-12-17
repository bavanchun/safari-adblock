# safari-adblock

Ad and tracker blocker for Safari on macOS. A Rust core, built on Brave's
[adblock-rust](https://github.com/brave/adblock-rust), converts EasyList and
EasyPrivacy into Safari content blocker JSON. A Swift app and content blocker
extensions come in later stages.

## Layout

- `crates/core`: converts filter lists into Safari content blocker rules.
- `crates/cli`: command line front end (`safari-adblock`).
- `crates/ffi`: static and dynamic library that exposes the core to Swift through UniFFI.
- `crates/uniffi-bindgen`: generates the Swift bindings (`cargo run -p uniffi-bindgen`).
- `scripts/fetch-lists.sh`: downloads the filter lists into `lists/` (not committed).
- `scripts/build-xcframework.sh`: builds the XCFramework and Swift bindings (`build/`, `apple/Generated/`; not committed).
- `apple/CoreSmoke/`: Swift package that tests the core through the XCFramework.
- `scripts/ValidateRules.swift`: compiles rule JSON with WebKit's content rule list compiler.
- `apple/`: Swift packages and, in later stages, the Xcode project.
- `plans/`: implementation plans per stage.

## Requirements

- Rust toolchain pinned in `rust-toolchain.toml` (rustup installs it on first build),
  with the `aarch64-apple-darwin` and `x86_64-apple-darwin` targets.
- Xcode with command line tools (`xcode-select -p`).
- `cargo-deny` and `gitleaks` for the checks below.
- Safari: enable the Develop menu and "Allow unsigned extensions" to run
  development builds of the extension (needed from the app stage on).

## Build and check

```sh
cargo build --workspace
cargo build --workspace --target x86_64-apple-darwin
cargo deny check
git config core.hooksPath scripts/git-hooks   # gitleaks scan before each push
```

## Filter lists

```sh
scripts/fetch-lists.sh          # download and compare with lists/SHA256SUMS
scripts/fetch-lists.sh --pin    # record a new snapshot
```

The lists are licensed GPLv3 / CC BY-SA 3.0 and are not redistributed here; see `NOTICE`.

## Convert

```sh
cargo build --release
target/release/safari-adblock convert \
  --input lists/easylist.txt --input lists/easyprivacy.txt --out out [--max-rules 150000]
swift scripts/ValidateRules.swift out/current/blocker-*.json   # compile with WebKit
```

`out/current/` holds `blocker-NN.json` (Safari content blocker rules, at most `--max-rules`
each), `skipped.json` (every filter not converted, with source, line and reason),
`report.json` (counts) and `manifest.json` (sha256 of each file). A run writes to a staging
directory and exchanges it with `current/` in one atomic rename, so readers see either the
old or the new set and a failed run leaves the old set in place. Runs on the same `--out`
wait for each other (`--out/.lock`), and a run cleans up after an earlier one that was
killed. An input that converts to nothing is an error, not an empty output.

## Swift / XCFramework

```sh
scripts/build-xcframework.sh                 # needs both Rust targets and Xcode
cd apple/CoreSmoke && swift test             # smoke test of the Swift API
```

The script builds `safari-adblock-ffi` in release mode for `aarch64-apple-darwin` and
`x86_64-apple-darwin` (deployment target macOS 14.0), joins the static libraries with
`lipo` and writes `build/SafariAdblockCore.xcframework`. It also generates the Swift
bindings (`SafariAdblockCore.swift`) into `apple/Generated/`, which the `CoreSmoke` package
links to. Both directories are build products and stay out of git; rerun the script after any
change to the core API.

The smoke test compares the Swift output byte for byte with `crates/core/tests/golden/`,
checks the stats, the default options, the `InvalidMaxRules` error and `coreVersion()`, and
converts the pinned lists in `lists/` when they match `lists/SHA256SUMS` (skipped otherwise).
A Swift `throw` carries the Rust `CoreError`. The core must stay on `panic = "unwind"`: UniFFI
turns a Rust panic into an error only with unwinding.

## Tests and benchmarks

```sh
cargo test --workspace --all-features
cargo test -p safari-adblock-core --release -- --ignored   # full lists; needs lists/
cargo bench -p safari-adblock-core   # needs lists/; panics rather than skip when missing
UPDATE_GOLDEN=1 cargo test -p safari-adblock-core --test golden_tests   # after an intended output change
```

Measurements are in `metrics-phase-1.md`; stage 0 findings in `findings-phase-0.md`.
