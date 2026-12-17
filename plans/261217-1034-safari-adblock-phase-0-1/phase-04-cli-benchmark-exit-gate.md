---
phase: 4
title: "Phase 4: cli, benchmark, cổng thoát giai đoạn 1"
status: todo
priority: P1
effort: "2d"
dependencies: [3]
---

# Phase 4: cli, benchmark, cổng thoát giai đoạn 1

## Goal

Chương trình dòng lệnh đổi trọn EasyList + EasyPrivacy ra thư mục file JSON + báo cáo, ghi an toàn, có benchmark và số đo lặp lại được, và qua cổng thoát giai đoạn 1.

## Files to Create / Modify

- Modify: `crates/cli/src/main.rs` (clap, một lệnh `convert`)
- Create: `crates/core/benches/convert_bench.rs` (criterion; nhóm `fixture` luôn chạy; nhóm `full_lists` đọc `lists/`, thiếu file hoặc sai sha256 thì panic với thông báo rõ, không lặng lẽ bỏ qua) (red-team #13)
- Modify: `crates/core/Cargo.toml` (`[dev-dependencies] criterion` ghim chính xác, `[[bench]] harness = false`)
- Create: `crates/cli/tests/cli_tests.rs`
- Create: `docs/metrics-phase-1.md` (số đo, ngày tải danh sách, sha256, máy đo, phiên bản macOS/WebKit/rustc; không trích nội dung EasyList) (red-team #15)
- Modify: `docs/README.md` (cách chạy cli)
- Xóa `crates/cli/examples/spike_convert.rs` nếu `convert` đã thay thế hoàn toàn; giữ fixture biên làm fixture test.

## Giao diện cli

```
safari-adblock convert --input lists/easylist.txt --input lists/easyprivacy.txt \
  --out out/ [--max-rules 150000]
```

- Tên nguồn = tên file không đuôi.
- Ghi an toàn (red-team #7):
  1. Chạy `convert` xong hoàn toàn trong bộ nhớ trước khi chạm vào `--out`.
  2. Ghi mọi file vào `out/.staging-<pid>/`: `blocker-01.json` … `blocker-NN.json`, `skipped.json`, `report.json`, rồi `manifest.json` (danh sách file + sha256 + phiên bản core) ghi cuối cùng; `fsync` từng file.
  3. Đổi tên thư mục cũ thành `out/.previous-<pid>/`, đổi `out/.staging-<pid>/` thành thư mục đích (`out/current/`), xóa `.previous` sau khi thành công. `--out` trỏ tới thư mục cha, đầu ra hợp lệ luôn ở `out/current/`.
  4. Lỗi ở bất kỳ bước nào: xóa staging, giữ nguyên `out/current/` cũ, exit khác 0.
- In tóm tắt một màn hình: số filter, đổi được, bỏ qua theo lý do, số file, luật mỗi file, thời gian.

## Tasks & Steps

1. Viết cli và `cli_tests.rs`:
   - fixture → đúng số file, JSON hợp lệ, `report.json` đủ trường, `manifest.json` khớp sha256 từng file;
   - chạy binary 2 lần (2 tiến trình) trên cùng đầu vào → các file giống nhau từng byte (red-team #1);
   - ép `CoreError` (`--max-rules 2` với fixture có ngoại lệ) → exit khác 0, `out/current/` của lần chạy trước còn nguyên (red-team #7).
2. Viết benchmark; chạy `cargo bench -p safari-adblock-core`, ghi khoảng tin cậy criterion.
3. Đổi thật: `scripts/fetch-lists.sh` (so với `SHA256SUMS`) → `cargo build --release` → chạy 1 lần làm nóng, rồi 5 lần `/usr/bin/time -l target/release/safari-adblock convert ...`, lấy trung vị thời gian thực và maximum resident set size; ghi tải máy lúc đo (red-team #13).
4. `swift scripts/ValidateRules.swift out/current/blocker-*.json` 3 lần, mỗi lần store mới; mọi file WebKit-compilable; ghi trung vị thời gian biên dịch từng file.
5. Ghi `docs/metrics-phase-1.md`: thời gian đổi, số filter vào / luật ra / bỏ theo lý do, số file và luật mỗi file, số luật E và I, bộ nhớ đỉnh cli, thời gian WebKit biên dịch. Ghi rõ "150.000 là giới hạn tạm thời, xác nhận ở giai đoạn 3 bằng SFContentBlockerManager" (red-team #14).
6. Chạy `cargo test --workspace --all-features -- --include-ignored`, clippy, fmt, `cargo deny check`, `gitleaks git`.
7. Review (ak-code-review) trên nhánh `feature/phase-1-core`.
8. Kiểm cổng thoát; đạt thì merge `main`, ghi journal (lưu ngoài repo). Chưa đạt thì không sang giai đoạn 2.

## Cổng thoát giai đoạn 1

- [ ] `cargo test --workspace --all-features -- --include-ignored` xanh, gồm golden JSON, badfilter, `#@#`, `$important`, đầu vào độc hại.
- [ ] cli đổi xong EasyList + EasyPrivacy đúng snapshot trong `lists/SHA256SUMS`, exit 0.
- [ ] Mọi `blocker-*.json` ≤ `--max-rules` và WebKit-compilable (`ValidateRules.swift` exit 0).
- [ ] `skipped.json` có `kind` cho từng luật bỏ qua; `converted_filters + skipped == filters`.
- [ ] Hai lần chạy cho cùng byte; lần chạy lỗi không làm hỏng đầu ra cũ.
- [ ] `docs/metrics-phase-1.md` đủ: thời gian đổi, số luật, bộ nhớ đỉnh, thời gian biên dịch.
- [ ] `cargo deny check` và `gitleaks git` sạch.

## Risks

- WebKit biên dịch một file 150.000 luật chậm hoặc từ chối: ghi số đo, chạy lại với `--max-rules` nhỏ hơn để so, đưa vào quyết định số content blocker ở giai đoạn 3/4.
- Snapshot danh sách cũ dần: cổng thoát dựa trên snapshot đã ghim; cập nhật snapshot là một thay đổi có chủ đích (chạy `fetch-lists.sh --pin`, đo lại).
