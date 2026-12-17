---
title: "Safari Adblock (Rust): giai đoạn 2 đến 5"
description: "FFI UniFFI + XCFramework, app macOS chặn quảng cáo thật trong Safari, nhiều content blocker, tự cập nhật, allowlist, giao diện SwiftUI, đo và báo cáo hiệu năng. Một lần cook chạy hết."
status: pending
priority: P1
effort: 10d
branch: feature/phase-2-ffi, feature/phase-3-macos-app, feature/phase-4-features, feature/phase-5-measure
tags: [feature, rust, swift, safari, macos]
blockedBy: []
blocks: []
created: 2026-12-17
---

# Safari Adblock (Rust): giai đoạn 2 đến 5

## Overview

Đặc tả gốc: tài liệu "Safari Adblock (Rust) – Đặc tả và lộ trình" (Claude Doc riêng tư, không đưa link vào repo public). Giai đoạn 0 và 1 đã xong (plan `261217-1034-safari-adblock-phase-0-1`, main `57ca82c`). Plan này phủ trọn giai đoạn 2, 3, 4, 5 để một lần `/ak-cook --auto` chạy hết, mỗi giai đoạn vẫn đi đủ quy trình: nhánh riêng, code + test, review, cổng thoát, merge main + push, journal.

Ngoài scope: giai đoạn 6 (Web Extension WASM, scriptlet, iPhone/iPad, App Store), so sánh với AdGuard (người dùng bỏ, 2026-12-17), CI, notarization, cloud sync.

## Trạng thái đầu vào (đã kiểm 2026-12-17)

- Core có `convert(sources, options) -> Result<ConversionResult, CoreError>` và `default_convert_options()`, gắn `uniffi::export` sau feature `uniffi`; `uniffi::setup_scaffolding!()` nằm trong core. Workspace ghim `uniffi = "=0.33.0"`.
- `rust-toolchain.toml` 1.100.1, targets aarch64 + x86_64 apple-darwin.
- Máy: Xcode 27.3, `xcodegen` có ở `/opt/homebrew/bin`, 1 chứng chỉ "Apple Development" hợp lệ (có thể là personal team; chưa xác nhận team trả phí). Không có AdGuard cho Safari.
- Danh sách thật: 135.572 luật, vừa 1 file. CLI 0,18 s, WebKit biên dịch 2,5 s.

## Phases

| # | Phase | Giai đoạn | Nhánh | Status |
|---|-------|-----------|-------|--------|
| 1 | [Crate ffi + sinh binding Swift](./phase-01-start.md) | 2 | feature/phase-2-ffi | Pending |
| 2 | [XCFramework + Swift smoke test, cổng thoát giai đoạn 2](./phase-02-xcframework-swift-smoke.md) | 2 | feature/phase-2-ffi | Pending |
| 3 | [App macOS + 1 content blocker, chặn thật trong Safari](./phase-03-macos-app-one-blocker.md) | 3 | feature/phase-3-macos-app | Pending |
| 4 | [Nhiều content blocker + tự cập nhật](./phase-04-multi-blocker-auto-update.md) | 4 | feature/phase-4-features | Pending |
| 5 | [Allowlist, nút toolbar, giao diện SwiftUI, cổng thoát giai đoạn 4](./phase-05-allowlist-toolbar-ui.md) | 4 | feature/phase-4-features | Pending |
| 6 | [Đo, sửa chỗ chậm, báo cáo, cổng thoát giai đoạn 5](./phase-06-measure-report.md) | 5 | feature/phase-5-measure | Pending |

Phụ thuộc tuần tự 1 → 2 → 3 → 4 → 5 → 6. Phase 2, 3, 5, 6 đóng giai đoạn (merge main, push, journal). Mỗi nhánh tạo từ main mới nhất.

## Quyết định thiết kế chính

1. **FFI:** crate `crates/ffi` (`staticlib` + `cdylib`) phụ thuộc core với feature `uniffi`, chỉ re-export; không viết lại API. Binding Swift sinh ở library mode bằng binary `uniffi-bindgen` trong workspace (cùng phiên bản 0.33.0), đọc metadata từ `cdylib`; app link `staticlib`.
2. **XCFramework:** build staticlib cho 2 kiến trúc, `lipo` thành 1 thư viện universal macOS, `xcodebuild -create-xcframework` kèm header + `module.modulemap`. Sản phẩm build không commit; `scripts/build-xcframework.sh` sinh lại.
3. **Xcode project** sinh bằng XcodeGen từ `apple/project.yml` (commit `project.yml`, không commit `.xcodeproj`). Team ID không vào repo: `apple/Local.xcconfig` (gitignore) chứa `DEVELOPMENT_TEAM`; App Group dùng `$(TeamIdentifierPrefix)io.github.bavanchun.safariadblock`, Swift đọc group id từ Info.plist.
4. **Định danh (chốt 2026-12-17):** app `SafariAdblock`, bundle id `io.github.bavanchun.safariadblock`, extension `….ContentBlocker1…4`, `….Toolbar`.
5. **Số content blocker cố định N = 4** (target Xcode là tĩnh). Core chạy với `max_rules_per_blocker = 149_000`, chừa 1.000 chỗ cho allowlist. Blocker thừa nhận 1 luật no-op (hoặc `[]` nếu WebKit chấp nhận, kiểm ở phase 3). Cần nhiều hơn N file thì cập nhật thất bại, giữ luật cũ, báo lỗi.
6. **Allowlist không cần gọi Rust lại:** app lưu luật nền `base/blocker-N.json` từ core; `BlockerAssembler` (Swift, package dùng chung) ghép `active/blocker-N.json` = luật nền + mỗi domain một luật `ignore-previous-rules` với `if-domain: ["*domain"]` đặt cuối mọi file (Safari chỉ áp `ignore-previous-rules` trong cùng file). Toolbar extension dùng chung assembler, nên bật/tắt allowlist không cần app chạy.
7. **Nút allowlist** là Safari App Extension (`SFSafariExtensionHandler`, popover SwiftUI) đọc domain trang hiện tại. Content blocker không có UI nên cần thêm target này.
8. **Tự cập nhật:** app đăng ký login item (`SMAppService.mainApp`), `NSBackgroundActivityScheduler` mỗi 24 h + kiểm khi mở app. GET có điều kiện (ETag/Last-Modified), kiểm header `[Adblock Plus` và số dòng tối thiểu như `fetch-lists.sh`, nội dung không đổi thì không đổi luật. Lỗi bất kỳ giữ bộ luật cũ.
9. **Chạy không GUI để kiểm:** app nhận `--update-now --exit [--max-rules N]`: chạy trọn luồng tải → đổi → ghép → nạp lại, in JSON trạng thái ra stdout và `status.json` trong App Group, mã thoát ≠ 0 khi lỗi. Cook dùng chế độ này làm bằng chứng; GUI chỉ dùng cho các bước Safari bắt buộc.
10. **Thao tác Safari GUI** (Develop menu, Allow Unsigned Extensions, bật extension) do cook làm bằng computer-use (chốt 2026-12-17). Mở trang thử bằng `open -a Safari <url>`.
11. Ghi file nguyên tử (ghi tạm + rename) trong App Group; nạp lại từng blocker bằng `SFContentBlockerManager.reloadContentBlocker(withIdentifier:)`, lỗi nạp lại thì khôi phục bản trước.

## Rủi ro chính và cách xử lý

| Rủi ro | Xử lý |
|--------|-------|
| Personal team không dùng được App Group / ký extension | Phase 3 bước 1 dựng project tối thiểu và chứng minh app + extension cùng đọc App Group trước khi viết tính năng. Không được thì dừng, hỏi người dùng (đổi team trả phí hay hướng khác). |
| `[]` hoặc luật no-op bị Safari từ chối | Phase 3 kiểm cả hai bằng `ValidateRules.swift` và nạp thật, chọn cái chạy được. |
| Safari không thấy extension do nhiều bản app ở nhiều chỗ | Luôn cài vào `~/Applications/SafariAdblock.app`, xóa bản build cũ đã đăng ký (`pluginkit -m`) trước khi chạy. |
| "Allow Unsigned Extensions" tự tắt khi Safari khởi động lại | Ghi trong docs; cook bật lại bằng computer-use trước mỗi lần kiểm. |
| UniFFI 0.33 đổi cú pháp so với trí nhớ | Đọc tài liệu UniFFI 0.33 (Context7) trước khi viết phase 1. |

## Success Criteria (cổng thoát theo đặc tả)

- [ ] Giai đoạn 2: một package Swift nhỏ gọi `convert` qua XCFramework (arm64 + x86_64) và nhận đúng kết quả: so bằng byte với cli trên fixture golden, lỗi `CoreError` thành Swift `throw`.
- [ ] Giai đoạn 3: app ghi JSON vào App Group, nạp lại không lỗi; trang thử có quảng cáo bị chặn trong Safari (ảnh chụp + số đếm từ trang thử).
- [ ] Giai đoạn 4: đủ tính năng mục 1: chặn mạng + ẩn CSS, tự cập nhật theo lịch, allowlist bằng nút toolbar, màn hình bật tắt danh sách / xem số luật / cập nhật tay. Không file nào vượt 150.000 luật, kể cả khi ép chia 3 file.
- [ ] Giai đoạn 5: báo cáo `docs/performance-report.md` có thời gian đổi luật, thời gian Safari nạp, bộ nhớ app, tỉ lệ chặn trên trang thử, kết quả trang thường không vỡ; các ngưỡng ở phase 6 đạt hoặc có lý do ghi rõ. Không có số so sánh AdGuard (đã bỏ).

## Quyết định đã chốt (2026-12-17)

Bundle id `io.github.bavanchun.safariadblock`, ký bằng chứng chỉ Apple Development trên máy; cook dùng computer-use cho thao tác Safari GUI; bỏ so sánh AdGuard. Giữ quy tắc cũ: repo public không chứa link đặc tả, đường dẫn `/Users`, Team ID, nội dung EasyList.
