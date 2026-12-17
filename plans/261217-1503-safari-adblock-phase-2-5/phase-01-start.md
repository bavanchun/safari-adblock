---
phase: 1
title: "Crate ffi + sinh binding Swift"
status: completed
priority: P1
effort: "1d"
dependencies: []
---

# Phase 1: Crate ffi + sinh binding Swift

## Goal

Có crate `crates/ffi` build ra `staticlib` + `cdylib` và binary `uniffi-bindgen` sinh được file Swift cho `convert`, `default_convert_options`, `core_version`.

## Context

- Nhánh `feature/phase-2-ffi` từ main.
- Core đã gắn `uniffi::export` / derive sau feature `uniffi`; scaffolding nằm trong core. Không viết lại API trong ffi.
- Trước khi code: đọc tài liệu UniFFI 0.33 (Context7 `/mozilla/uniffi-rs`) về library mode, nhiều crate, binary `uniffi-bindgen` trong workspace, `uniffi.toml` cho Swift (`module_name`, `ffi_module_name`).

## Files

- Create: `crates/ffi/Cargo.toml`, `crates/ffi/src/lib.rs`, `crates/ffi/uniffi.toml` (nếu cần), `crates/uniffi-bindgen/Cargo.toml`, `crates/uniffi-bindgen/src/main.rs` (hoặc `[[bin]]` trong ffi theo tài liệu)
- Modify: `Cargo.toml` (members), `crates/core/src/lib.rs` (thêm `core_version()` export), `.gitignore` (`apple/Generated/`, `build/`), `deny.toml` nếu uniffi kéo license mới

## Steps

1. Thêm `pub fn core_version() -> String` (trả `env!("CARGO_PKG_VERSION")`) vào core, gắn `cfg_attr(feature = "uniffi", uniffi::export)`; test đơn vị.
2. `crates/ffi`: `crate-type = ["staticlib", "cdylib", "lib"]`, phụ thuộc `safari-adblock-core` với `features = ["uniffi"]`, `lib.rs` chỉ `pub use safari_adblock_core::*;` (đủ để symbol scaffolding của core được link). Nếu library mode yêu cầu scaffolding ở crate ffi thì làm theo tài liệu, ghi lý do vào commit.
3. Binary `uniffi-bindgen` dùng `uniffi = { workspace = true, features = ["cli"] }`.
4. Sinh thử: `cargo build -p safari-adblock-ffi --release` rồi `cargo run -p uniffi-bindgen -- generate --library target/release/libsafari_adblock_ffi.dylib --language swift --out-dir apple/Generated`. Kiểm có file `.swift`, header `*FFI.h`, `*FFI.modulemap`.
5. Đọc file Swift sinh ra: `ConversionResult`, `ConversionStats`, `SkippedRule`, `SkipReasonKind`, `CoreError` đều có, `convert` là `throws`. Kiểu nào thiếu hoặc sai thì sửa derive trong core.
6. Kiểm panic=abort guard vẫn còn và profile release giữ `panic = "unwind"` (uniffi bắt panic thành lỗi nội bộ).
7. Chạy `cargo deny check`, clippy `-D warnings`, fmt.

## Verification

- `ak host gate -- cargo test --workspace --all-features` xanh.
- `ak host gate -- cargo clippy --workspace --all-targets --all-features -- -D warnings` sạch.
- Lệnh sinh binding ở bước 4 thoát 0 và tạo đủ 3 file.

## Failure Protocol

- Library mode không thấy metadata core: thử thêm `uniffi::setup_scaffolding!()` vào ffi và bỏ ở core (giữ feature cho test), chạy lại. Hai cách đều hỏng thì hỏi `kongming` kèm log.
