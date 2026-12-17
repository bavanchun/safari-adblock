# safari-adblock

Ad and tracker blocker for Safari on macOS. A Rust core, built on Brave's
[adblock-rust](https://github.com/brave/adblock-rust), converts EasyList and
EasyPrivacy into Safari content blocker JSON. A macOS app downloads the lists, runs the
core and feeds the result to a Safari content blocker extension.

## Layout

- `crates/core`: converts filter lists into Safari content blocker rules.
- `crates/cli`: command line front end (`safari-adblock`).
- `crates/ffi`: static and dynamic library that exposes the core to Swift through UniFFI.
- `crates/uniffi-bindgen`: generates the Swift bindings (`cargo run -p uniffi-bindgen`).
- `scripts/fetch-lists.sh`: downloads the filter lists into `lists/` (not committed).
- `scripts/build-xcframework.sh`: builds the XCFramework and Swift bindings (`build/`, `apple/Generated/`; not committed).
- `apple/CoreSmoke/`: Swift package that tests the core through the XCFramework.
- `scripts/ValidateRules.swift`: compiles rule JSON with WebKit's content rule list compiler.
- `apple/`: the macOS app (`App/`), the content blocker extension (`ContentBlocker1/`), the shared
  Swift package (`Kit/`) and `project.yml`, from which XcodeGen generates the Xcode project.
- `scripts/build-app.sh`: builds and installs the app to `~/Applications`.
- `scripts/pick-test-targets.py`, `testpages/`: the page that measures blocking in Safari.
- `plans/`: implementation plans per stage.

## Requirements

- Rust toolchain pinned in `rust-toolchain.toml` (rustup installs it on first build),
  with the `aarch64-apple-darwin` and `x86_64-apple-darwin` targets.
- Xcode with command line tools (`xcode-select -p`).
- `cargo-deny` and `gitleaks` for the checks below.
- `xcodegen` (`brew install xcodegen`) and an "Apple Development" certificate (Xcode > Settings >
  Accounts creates one for a free or paid team).
- Safari: enable the Develop menu and "Allow unsigned extensions" to run
  development builds of the extension (see "macOS app" below).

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
cd apple/Kit && swift test                   # app logic: fetch checks, pipeline, store, update flow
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

## macOS app

The app `SafariAdblock` (bundle id `io.github.bavanchun.safariadblock`) downloads EasyList and
EasyPrivacy, converts them with the Rust core, checks the result with WebKit's rule compiler,
stores it in an App Group container and asks Safari to reload the content blocker extension
`ContentBlocker1`. Both app and extension are sandboxed and share the group
`<team prefix>.io.github.bavanchun.safariadblock`; the group id is read from `Info.plist`
(`SAAppGroupIdentifier`), so no team id is in the source.

### Build and install

```sh
cp apple/Local.xcconfig.example apple/Local.xcconfig   # then put your team id in it (gitignored)
scripts/build-app.sh
```

The team id is the `OU` field of the certificate subject:
`security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject`.
`scripts/build-app.sh` builds the core, generates `apple/SafariAdblock.xcodeproj` (not committed),
builds Release and installs `~/Applications/SafariAdblock.app`. Safari tracks extensions by
registration, so the script removes the registrations of this app's earlier copies (the build
folder, old installs) and fails unless `pluginkit -m -v -i io.github.bavanchun.safariadblock.ContentBlocker1`
lists exactly one path, under `~/Applications`. Other apps' extensions are not touched.

### Enable in Safari

1. Safari > Settings > Advanced: tick "Show features for web developers".
2. Develop menu > "Allow Unsigned Extensions" (asks for the administrator password; Safari
   turns it off again each time it restarts).
3. Run `~/Applications/SafariAdblock.app` once, then Safari > Settings > Extensions and tick
   "Safari Adblock Blocker 1". Grant it access to all websites if asked.

### Update rules

The window has an "Update now" button. The same flow runs without a window:

```sh
~/Applications/SafariAdblock.app/Contents/MacOS/SafariAdblock --update-now --exit [--max-rules N]
```

It downloads both lists, converts (default `--max-rules` 149000 per blocker, leaving room for
allowlist rules), compiles the JSON with WebKit, writes `base/` and `active/` and `status.json`
in the group container, reloads the extension, prints the status as JSON on stdout and exits:

| Exit | Meaning |
|------|---------|
| 0 | Rules updated and the extension reloaded (`"result": "ok"`) |
| 1 | Failed (`failure.stage`). `setup`, `fetch`, `convert`, `validate`, `busy`, `store`: the previous rules are untouched. `reload`: they were restored. `rollback`: the reload failed and restoring failed too, the rules may be inconsistent and the backup is kept in `work/backup-*` of the container |
| 2 | Bad arguments |
| 3 | Rules updated, but the extension is missing or not enabled in Safari (`"result": "extension_not_enabled"`); they load once it is enabled |

`setup` means the App Group container could not be opened (signing or entitlement); `validate`
means WebKit rejected the generated JSON; `busy` means another update holds the lock
(`work/update.lock`, an `flock` that anything rewriting `base/` or `active/` takes; a second
update fails at once instead of waiting); `reload` means Safari knows the extension but could not
load it. `activeBytes` in the status shows the size of each served file, since the
shell cannot read `~/Library/Group Containers`. A lists download that fails a check (no
`[Adblock Plus` header, fewer lines than `scripts/fetch-lists.sh` requires, HTTP error,
timeout, over 20 MB) stops the run before anything is written.

### Empty blocker placeholder

WebKit rejects `[]` ("Empty extension"; checked with `scripts/ValidateRules.swift`), but compiles
a single rule for a URL that cannot occur: `^https?://safari-adblock\.invalid/` with action
`block`. A blocker with no rules, and `ContentBlocker1` before the first update, serve that rule.

### Test page

```sh
python3 -I scripts/pick-test-targets.py        # only to refresh testpages/targets.json
python3 -I testpages/serve.py [PORT]           # http://127.0.0.1:8765 by default, stop with Ctrl-C
open -a Safari "http://127.0.0.1:8765/blocking.html?label=on"
```

`blocking.html` fetches 20 hostnames that the pinned lists block with a plain `||host^` filter
(each reachable over TLS when picked) and creates 20 elements whose class or id matches a
generic hide rule. A blocked fetch rejects, a visible element keeps `display` other than
`none`. The page shows the counts and POSTs them to the server, which writes
`testpages/results/<time>-<n>-<label>.json` (not committed; it accepts only a JSON object sent as `application/json`). Run it once with the extension on
(`?label=on`: expect at least 95% of both blocked) and once with it off (`?label=control`:
expect close to 0%). Two canary hosts that are on no list set `networkOk`; a run with
`networkOk: false` says nothing. `targets.json` holds only hostnames and selectors;
`pick-test-targets.py --verify-rules FILE` checks that each one appears in converter output.

## Tests and benchmarks

```sh
cargo test --workspace --all-features
cargo test -p safari-adblock-core --release -- --ignored   # full lists; needs lists/
cargo bench -p safari-adblock-core   # needs lists/; panics rather than skip when missing
UPDATE_GOLDEN=1 cargo test -p safari-adblock-core --test golden_tests   # after an intended output change
```

`xcodebuild -project apple/SafariAdblock.xcodeproj -scheme SafariAdblock -destination 'platform=macOS' test`
runs the Kit tests and `AppTests`, which run inside the signed app and check the App Group
container and the embedded extension (run `xcodegen generate --spec apple/project.yml` first).

Measurements are in `metrics-phase-1.md`; stage 0 findings in `findings-phase-0.md`.
