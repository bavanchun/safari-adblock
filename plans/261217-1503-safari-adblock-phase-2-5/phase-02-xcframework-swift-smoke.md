---
phase: 2
title: "XCFramework + Swift smoke test, cổng thoát giai đoạn 2"
status: completed
priority: P1
effort: "1d"
dependencies: [1]
---

# Phase 2: XCFramework + Swift smoke test

## Goal

`scripts/build-xcframework.sh` ra `build/SafariAdblockCore.xcframework` (macOS arm64 + x86_64) + file Swift binding; package Swift nhỏ gọi Rust và nhận đúng kết quả. Đóng giai đoạn 2.

## Files

- Create: `scripts/build-xcframework.sh`, `apple/CoreSmoke/Package.swift`, `apple/CoreSmoke/Sources/CoreBindings/` (symlink hoặc copy file Swift sinh ra do script đặt vào), `apple/CoreSmoke/Tests/CoreSmokeTests/CoreSmokeTests.swift`
- Modify: `docs/README.md` (mục "Swift / XCFramework"), `.gitignore`

## Steps

1. Script (`set -euo pipefail`, chạy từ gốc repo):
   - `cargo build -p safari-adblock-ffi --release --target aarch64-apple-darwin` và `--target x86_64-apple-darwin`; build thêm `cdylib` host để sinh binding.
   - Sinh binding Swift vào `build/swift/`; đổi tên `*FFI.modulemap` thành `module.modulemap` trong thư mục headers.
   - `lipo -create` 2 file `.a` thành `build/universal/libsafari_adblock_ffi.a`; `lipo -info` phải báo đủ `x86_64 arm64`.
   - `xcodebuild -create-xcframework -library build/universal/libsafari_adblock_ffi.a -headers build/headers -output build/SafariAdblockCore.xcframework` (xóa bản cũ trước).
   - Đặt `MACOSX_DEPLOYMENT_TARGET` khớp với app (14.0) để không cảnh báo link.
2. Package `CoreSmoke`: `binaryTarget(name: "SafariAdblockCoreFFI", path: "../../build/SafariAdblockCore.xcframework")`, target `CoreBindings` chứa file Swift sinh ra, test target phụ thuộc `CoreBindings`.
3. Test Swift (dùng fixture có sẵn ở `crates/core/tests/fixtures/golden.txt`, đọc bằng đường dẫn tương đối từ `#filePath`):
   - `convert` với `max_rules_per_blocker = 8` cho `blockers` giống byte với `crates/core/tests/golden/blocker-00.json`, `blocker-01.json`; `stats` khớp `stats.json` (so các trường số).
   - `default_convert_options().maxRulesPerBlocker == 150000`.
   - `max_rules = 0` ném `CoreError.InvalidMaxRules`.
   - `core_version()` khớp version workspace.
   - Danh sách thật (nếu `lists/` có và khớp SHA256SUMS): 1 blocker, 135.572 luật; thiếu thì `XCTSkip` có ghi lý do.
4. Chạy `swift test` cho cả kiến trúc hiện tại; chạy thêm `arch -x86_64 swift test` nếu Rosetta có, không có thì kiểm `lipo -info` + `nm -arch x86_64` thấy symbol `uniffi_safari_adblock_core_fn_func_convert`.
5. README: lệnh build, nơi ra sản phẩm, yêu cầu target Rust.
6. Review (code-reviewer subagent) phase 1 + 2, sửa phát hiện mức High trở lên.
7. Cổng thoát: commit tập trung, merge ff vào main, push `origin main`, journal "giai đoạn 2 xong".

## Verification

- `ak host gate -- scripts/build-xcframework.sh` thoát 0; `lipo -info` báo 2 kiến trúc.
- `cd apple/CoreSmoke && ak host gate -- swift test` xanh.
- `cargo test --workspace --all-features`, clippy, fmt, `cargo deny check`, gitleaks sạch.
