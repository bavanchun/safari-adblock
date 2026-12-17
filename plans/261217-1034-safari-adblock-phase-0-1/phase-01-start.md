---
phase: 1
title: "Phase 1: Setup máy và repo"
status: todo
priority: P1
effort: "0.75d"
dependencies: []
---

# Phase 1: Setup máy và repo (giai đoạn 0)

## Goal

Máy đủ công cụ, repo `safari-adblock` có Cargo workspace build được, đúng cấu trúc trong đặc tả, an toàn để đưa lên GitHub public.

## Context

- Đặc tả mục 4 (Setup máy Mac, cấu trúc repo, lệnh đầu tiên).
- Hiện trạng: rustc 1.100.1, Xcode 27.3, target chỉ có `aarch64-apple-darwin`.
- Repo: `~/Codes/My-projects/safari-adblock`, remote GitHub public (đã chốt 2026-12-17).
- Giấy phép code riêng: `MIT OR Apache-2.0` (đã chốt).

## Files to Create

- `Cargo.toml` (workspace, `resolver = "3"`, members `crates/core`, `crates/cli`; `[workspace.package] license = "MIT OR Apache-2.0"`; `[workspace.dependencies]` ghim chính xác (`=x.y.z`) mọi dependency: `adblock = { version = "=0.13.7", features = ["content-blocking"] }`, `serde`, `serde_json`, `thiserror`, `clap`, `uniffi` (chỉ dùng qua feature `uniffi` của core, bản hiện tại trên crates.io là 0.33.0))
- `Cargo.lock` (commit, vì repo build ra binary) (red-team #13)
- `rust-toolchain.toml` (`channel = "1.100.1"`, targets `aarch64-apple-darwin`, `x86_64-apple-darwin`) (red-team #13)
- `deny.toml` (licenses cho phép MIT/Apache-2.0/BSD/ISC/Unicode/MPL-2.0/Zlib; bans; sources chỉ crates.io; advisories) (red-team #13)
- `crates/core/Cargo.toml` (package `safari-adblock-core`), `crates/core/src/lib.rs` (rỗng, chỉ khai báo module)
- `crates/cli/Cargo.toml` (package `safari-adblock-cli`, `[[bin]] name = "safari-adblock"`), `crates/cli/src/main.rs` (in version)
- `scripts/fetch-lists.sh` (xem bước 5)
- `lists/SHA256SUMS` (commit; ghim snapshot danh sách dùng cho cổng thoát; chỉ chứa hash, không chứa nội dung danh sách) (red-team #12)
- `.gitignore`: `/target`, `/lists/*` trừ `.gitkeep` và `SHA256SUMS`, `/out`, `.env*`, `.claude/`, `.run/`, `.DS_Store`, `plans/reports/`, `plans/journals/` (red-team #15)
- `lists/.gitkeep`, `apple/.gitkeep`
- `docs/README.md` (mục tiêu, cách build, cách tải danh sách; KHÔNG link tới đặc tả riêng tư)
- `plans/261217-1034-safari-adblock-phase-0-1/`: bản đã làm sạch của plan này (bỏ link tới đặc tả riêng tư, đường dẫn tuyệt đối trong thư mục home, thư mục tạm của phiên làm việc) (red-team #15)
- `LICENSE-MIT`, `LICENSE-APACHE`
- `NOTICE`: dùng adblock-rust theo MPL-2.0 (không sửa, không vendor); EasyList/EasyPrivacy theo GPLv3 / CC BY-SA 3.0, KHÔNG phân phối trong repo, chỉ tải lúc chạy (red-team #15)

`crates/ffi` và `apple/` thật chưa tạo: thuộc giai đoạn 2, 3.

## Tasks & Steps

1. `rustup toolchain install 1.100.1 --target aarch64-apple-darwin x86_64-apple-darwin`; `xcode-select -p` để chắc công cụ dòng lệnh trỏ đúng Xcode. Cài `cargo-deny` (`cargo install cargo-deny --locked`) và `gitleaks` (`brew install gitleaks`) nếu chưa có.
2. Safari: bật Developer menu, bật "Allow unsigned extensions" (cần cho giai đoạn 3; ghi vào docs).
3. Tạo repo, `git init`, nhánh `main` có commit rỗng, rồi nhánh `feature/phase-0-setup`.
4. Tạo workspace và 2 crate. Dùng `cargo add` để biết phiên bản hiện tại, rồi ghim chính xác trong `[workspace.dependencies]`, crate con dùng `{ workspace = true }`.
5. Viết `scripts/fetch-lists.sh`:
   - `set -euo pipefail`; `curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL --max-filesize 20M` (red-team #12).
   - Tải vào file tạm cùng thư mục, kiểm dòng đầu bắt đầu bằng `[Adblock Plus` và số dòng ≥ ngưỡng (EasyList ≥ 30.000, EasyPrivacy ≥ 10.000), rồi mới `mv` vào `lists/`. Lỗi thì xóa file tạm, giữ file cũ.
   - In sha256 và ngày tải. Cờ `--pin` ghi `lists/SHA256SUMS`; mặc định chỉ so với `SHA256SUMS` và báo khác.
6. Hook `pre-push` (trong `scripts/git-hooks/pre-push`, cài bằng `git config core.hooksPath scripts/git-hooks`): chạy `gitleaks git --redact` trên commit sắp đẩy (red-team #15).
7. Chép bản đã làm sạch của plan vào `plans/`; quét `plans/` phải không còn link đặc tả riêng tư, đường dẫn tuyệt đối trong home, thư mục tạm.
8. Trước khi đẩy: `git ls-files` không có nội dung danh sách, `out/`, file bí mật. `gh repo create safari-adblock --public --source . --remote origin`, bật secret scanning + push protection (`gh api -X PATCH repos/{owner}/safari-adblock -f security_and_analysis[secret_scanning][status]=enabled -f security_and_analysis[secret_scanning_push_protection][status]=enabled`), đẩy `main`; nhánh feature đẩy khi mở PR.

## Verification

- `cargo build --workspace` và `cargo build --workspace --target x86_64-apple-darwin` thành công.
- `cargo tree -p safari-adblock-core -e features | grep content-blocking` có kết quả.
- `cargo deny check` xanh.
- `scripts/fetch-lists.sh` tạo 2 file hợp lệ; chạy với URL sai thì exit khác 0 và file cũ còn nguyên.
- `git status` không hiện file danh sách; `gitleaks git` không báo gì.
- `gh repo view safari-adblock --json visibility` trả `PUBLIC`.

## Risks

- Tải EasyList bị chặn hoặc chậm: script lỗi rõ, không ghi đè file cũ.
- Một dependency bắc cầu có giấy phép không hợp: `cargo deny` chặn từ phase 1.
- Phiên bản adblock mới ra giữa chừng: đã ghim `=0.13.7`, nâng có chủ đích sau.
