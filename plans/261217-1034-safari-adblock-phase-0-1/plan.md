---
title: "Safari Adblock (Rust): giai đoạn 0 và 1"
description: "Setup repo, thử đổi 100 luật bằng adblock-rust, rồi làm lõi Rust + cli đổi trọn EasyList/EasyPrivacy sang luật Safari, chia nhỏ, báo luật bỏ qua, có test và số đo."
status: pending
priority: P1
effort: 7d
branch: feature/phase-0-setup, feature/phase-1-core
tags: [feature, rust, safari, infra]
blockedBy: []
blocks: []
created: 2026-12-17
---

# Safari Adblock (Rust): giai đoạn 0 và 1

## Overview

Đặc tả gốc: tài liệu "Safari Adblock (Rust) – Đặc tả và lộ trình" (Claude Doc riêng tư, không đưa link vào repo public). Plan này phủ giai đoạn 0 (setup + spike) và giai đoạn 1 (lõi Rust + cli). Giai đoạn 2 trở đi lập plan riêng khi giai đoạn 1 qua cổng thoát.

Scope: HOLD. Không làm FFI, app Swift, nhiều content blocker trong Xcode, tự cập nhật, allowlist, WASM.

## Sự thật đã xác minh (mã nguồn adblock 0.13.7)

- Feature `content-blocking` không nằm trong default. Crate dùng edition 2024; rustc máy 1.100.1.
- Nạp luật: `FilterSet::add_filter_list(String, ParseOptions)` (lists.rs:240). `add_filters`/`add_filter` chỉ có khi `#[cfg(test)]`, KHÔNG dùng được.
- `FilterSet::into_content_blocking()` (lists.rs:292): cần `FilterSet::new(true)`; tự bỏ luật `$badfilter` và luật bị nó vô hiệu; xếp toàn bộ luật thường trước, rồi mọi `ignore-previous-rules`, rồi `ignore_previous_fp_documents()`; không trả lý do bỏ luật.
- Đổi từng dòng: `adblock::lists::parse_filter(line, true, opts)` → `ParsedLine` → `CbRuleEquivalent::try_from` → `Err(CbRuleCreationFailure)` (16 lý do). Gọi `try_from` trên luật `$badfilter` sẽ chạm `debug_assert!` (content_blocking.rs:318).
- Hành động sinh ra chỉ có `block`, `css-display-none`, `ignore-previous-rules`.
- `CbTrigger.resource_type` là `HashSet` (content_blocking.rs:160): thứ tự khi serialize thay đổi mỗi lần.
- `site#@#.sel` bị đổi thành `css-display-none` với `unless-domain: [site]` (content_blocking.rs:656), tức ẩn ở mọi trang khác. `$important` bị bỏ qua khi đổi. `$domain=` non-ASCII sai có thể làm `idna ... unwrap()` panic (content_blocking.rs:477). Hostname non-ASCII của luật mạng được punycode khi parse, không bị bỏ.
- Accessor công khai: `NetworkFilter::is_badfilter()`, `get_id()`, trait `NetworkFilterMaskHelper::{is_important, is_exception}`, `CosmeticFilter.mask` có `UNHIDE`.
- Máy: Xcode 27.3, rustup chỉ có `aarch64-apple-darwin`.

## Phases

| # | Phase | Giai đoạn | Nhánh | Status |
|---|-------|-----------|-------|--------|
| 1 | [Setup máy và repo](./phase-01-start.md) | 0 | feature/phase-0-setup | Pending |
| 2 | [Spike đổi 100 luật + kiểm bằng WebKit](./phase-02-spike-convert-validate.md) | 0 | feature/phase-0-setup | Pending |
| 3 | [Lõi Rust (crate core)](./phase-03-core-library.md) | 1 | feature/phase-1-core | Pending |
| 4 | [cli, benchmark, cổng thoát giai đoạn 1](./phase-04-cli-benchmark-exit-gate.md) | 1 | feature/phase-1-core | Pending |

Phụ thuộc: 1 → 2 → 3 → 4, tuần tự. Phase 2 đóng giai đoạn 0 (merge main + journal); phase 4 đóng giai đoạn 1.

## Quyết định thiết kế chính

1. Kiểm luật không cần app: `scripts/ValidateRules.swift` gọi `WKContentRuleListStore.compileContentRuleList` (trình biên dịch WebKit). Kết quả gọi là "WebKit-compilable", chưa phải "Safari nạp được"; nạp qua `SFContentBlockerManager` ở giai đoạn 3. Giới hạn 150.000 luật/file là tạm thời cho tới khi giai đoạn 3 thử nạp thật.
2. Core tự đổi từng dòng (`parse_filter` + `CbRuleEquivalent::try_from`, mỗi dòng bọc `catch_unwind`), tự xử lý `$badfilter`, `#@#`, `$important`, tự xếp nhóm. `into_content_blocking` chỉ làm đối chứng trong test. Lý do: giữ được nguồn + số dòng cho từng luật, cô lập panic, sửa được các chỗ thư viện đổi sai.
3. Mỗi file con = lát luật thường (A) + toàn bộ ngoại lệ mạng (E) + luật `$important` (I) + `ignore_previous_fp_documents`. Safari chỉ áp `ignore-previous-rules` cho luật đứng trước trong cùng content blocker, nên I đặt sau E để ngoại lệ không gỡ được luật important.
4. `#@#` đưa vào skipped với lý do `CosmeticExceptionUnsupported` (đã chốt 2026-12-17).
5. Chuẩn hóa `CbRule` (sắp `resource-type`) trước khi bỏ trùng và serialize, để cùng đầu vào cho cùng byte ra.
6. API công khai của core chỉ dùng struct/enum của dự án, không tuple, không lifetime, không lộ kiểu adblock; feature `uniffi` gắn derive để chứng minh bọc được ngay ở giai đoạn 1.
7. Không sửa, không vendor mã adblock-rust (MPL-2.0); lỗi thư viện thì báo upstream.

## Success Criteria (cổng thoát)

- [ ] Giai đoạn 0: JSON từ 100 luật EasyList hợp lệ và WebKit-compilable; validator báo lỗi đúng với các fixture sai ngữ nghĩa.
- [ ] Giai đoạn 1: `cargo test --workspace` xanh (gồm feature `uniffi`); cli đổi trọn EasyList + EasyPrivacy theo snapshot đã ghim sha256; mọi file con ≤ giới hạn và WebKit-compilable; mọi luật bị bỏ có lý do; chạy 2 lần cho cùng byte; có số đo thời gian đổi, số luật, bộ nhớ đỉnh cli, thời gian WebKit biên dịch.

## Quyết định đã chốt (2026-12-17)

Repo `~/Codes/My-projects/safari-adblock`, GitHub public, giấy phép `MIT OR Apache-2.0`, kiểm luật bằng WKContentRuleListStore thay app mẫu, `#@#` bỏ qua + báo cáo.

## Red Team Review

### Session — 2026-12-17
**Findings:** 15 sau khi gộp (15 accepted, 0 rejected; 2 đề xuất con bị loại vì ngoài scope: báo cáo luật quá rộng, harness WKWebView)
**Severity breakdown:** 3 Critical, 5 High, 7 Medium

| # | Finding | Severity | Disposition | Applied To |
|---|---------|----------|-------------|------------|
| 1 | `resource_type` HashSet làm JSON không xác định, bỏ trùng sót | Critical | Accept | plan, Phase 3 |
| 2 | `$badfilter` panic ở debug, hai lượt đếm lệch | Critical | Accept | plan, Phase 2, 3 |
| 3 | `#@#` thành luật ẩn toàn cục | Critical | Accept (bỏ qua + báo cáo) | plan, Phase 2, 3 |
| 4 | Sai sự thật: `add_filters`, 17 lý do, hành động, non-ASCII | High | Accept | plan, Phase 2, 3 |
| 5 | Panic `idna unwrap` từ dữ liệu danh sách | High | Accept | plan, Phase 3 |
| 6 | API chưa bọc được bằng UniFFI | High | Accept | plan, Phase 3 |
| 7 | cli xóa trước ghi sau, không nguyên tử | High | Accept | Phase 4 |
| 8 | Cổng thoát chỉ kiểm biên dịch | High | Accept (sửa: golden JSON, không WKWebView) | Phase 3, 4 |
| 9 | `$important` bị mất | Medium | Accept | plan, Phase 3 |
| 10 | Rủi ro thứ tự A/E dựa trên hiểu sai | Medium | Accept | Phase 3 |
| 11 | Comment lẫn luật không hỗ trợ; "filters" chưa định nghĩa | Medium | Accept | Phase 3 |
| 12 | Danh sách không ghim, tải có thể cụt, chưa ép https | Medium | Accept | Phase 1, 3, 4 |
| 13 | Toolchain/lock/deny, benchmark lặng lẽ bỏ qua | Medium | Accept | Phase 1, 4 |
| 14 | WebKit ≠ Safari extension, 150k tạm thời, thiếu fixture sai ngữ nghĩa | Medium | Accept (sửa) | plan, Phase 2, 4 |
| 15 | Vệ sinh repo public: giấy phép EasyList, plan riêng tư, .gitignore, quét bí mật | Medium | Accept | Phase 1, 2, 4 |

### Whole-Plan Consistency Sweep
- Files reread: plan.md, phase-01-start.md, phase-02-spike-convert-validate.md, phase-03-core-library.md, phase-04-cli-benchmark-exit-gate.md
- Decision deltas checked: 9 (add_filter_list, pipeline từng dòng thay into_content_blocking, nhóm A/E/I, `#@#` skipped, chuẩn hóa JSON, API ReasonCount/SkipReasonKind + feature uniffi, ghi nguyên tử `out/current/`, snapshot SHA256SUMS, ghim toolchain/lock/deny)
- Reconciled stale references: 1 (workspace thiếu dependency `uniffi` mà phase 3 dùng → thêm vào phase 1)
- Unresolved contradictions: 0
