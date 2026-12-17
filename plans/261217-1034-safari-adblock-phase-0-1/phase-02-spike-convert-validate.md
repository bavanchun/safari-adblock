---
phase: 2
title: "Phase 2: Spike đổi 100 luật + kiểm bằng WebKit"
status: done
priority: P1
effort: "1d"
dependencies: [1]
---

# Phase 2: Spike đổi 100 luật + kiểm bằng WebKit (giai đoạn 0)

## Goal

Chứng minh adblock-rust đổi được luật EasyList sang JSON mà trình biên dịch content blocker của WebKit chấp nhận, xác nhận các hành vi thư viện mà phase 3 dựa vào, và có validator dùng lại cho giai đoạn 1.

## Key Insights

- Nạp bằng `FilterSet::add_filter_list(text, ParseOptions::default())`; `add_filters` chỉ có khi test, không gọi được (red-team #4).
- `FilterSet::new(true)` bắt buộc cho `into_content_blocking`.
- Lượt từng dòng (`parse_filter` + `CbRuleEquivalent::try_from`) KHÔNG được gọi `try_from` trên luật `$badfilter` (chạm `debug_assert!`) (red-team #2).
- `WKContentRuleListStore.compileContentRuleList` dùng cùng trình biên dịch với Safari nhưng không cùng giới hạn bộ nhớ/thời gian của extension. Kết quả gọi là "WebKit-compilable" (red-team #14).

## Files to Create

- `crates/cli/examples/spike_convert.rs`: đọc N dòng có nội dung đầu tiên của một file danh sách (bỏ dòng trống, `!`, `[Adblock`), chạy cả hai cách: (1) `into_content_blocking`, (2) từng dòng với tiền xử lý `$badfilter`; in JSON cách 1 ra stdout, in số đếm của cả hai cách và lý do bỏ ra stderr.
- `crates/cli/examples/fixtures/spike-edge-cases.txt`: luật tự viết (không chép EasyList): 1 cặp `||a.test^` + `||a.test^$badfilter`, 1 `site.test#@#.ad` + `##.ad`, 1 `||b.test^$important` + `@@||b.test^`, 1 luật nhiều loại `$script,image,stylesheet`, 1 `$domain=` non-ASCII sai.
- `scripts/ValidateRules.swift`: nhận 1..N đường dẫn JSON; với mỗi file tạo `WKContentRuleListStore(url:)` ở thư mục tạm mới, gọi `compileContentRuleList(forIdentifier:encodedContentRuleList:)`, kiểm cả `error != nil` lẫn `list == nil`; in số luật, thời gian biên dịch, lỗi; exit khác 0 nếu có file lỗi; xóa store sau khi chạy.
- `scripts/validator-fixtures/`: JSON hợp lệ về cú pháp nhưng sai ngữ nghĩa: cả `if-domain` và `unless-domain` trong một trigger; `url-filter` dùng `{2}`; một file 150.001 luật (sinh bằng script, không commit file lớn) (red-team #14).
- `docs/findings-phase-0.md`: API đã xác nhận; kết quả từng trường hợp biên trong `spike-edge-cases.txt`; thứ tự `resource-type` qua 2 lần chạy; phiên bản macOS/WebKit; giới hạn luật tối đa WebKit chấp nhận đo được. Chỉ dùng ví dụ từ fixture tự viết, không trích luật EasyList (red-team #15).

## Tasks & Steps

1. Chọn 100 luật có nội dung từ đầu `lists/easylist.txt`; ghi số luật mạng / ẩn phần tử / ngoại lệ có trong đó.
2. Viết `spike_convert.rs` theo mô tả. Tiền xử lý `$badfilter`: parse từng dòng, gom `get_id()` của luật có `is_badfilter()`, rồi bỏ cả luật badfilter lẫn luật trùng id trước khi gọi `try_from`.
3. Chạy trên 100 luật EasyList và trên `spike-edge-cases.txt`. Xác nhận và ghi lại: `$badfilter` không panic; `#@#` sinh `unless-domain`; `$important` không đổi gì trong JSON; `$domain=` sai có panic không; `resource-type` đổi thứ tự giữa 2 lần chạy.
4. Viết `ValidateRules.swift`, chạy `swift scripts/ValidateRules.swift out/spike.json`. Chạy trên từng fixture sai ngữ nghĩa, mỗi cái phải exit khác 0. Tìm số luật tối đa một file được chấp nhận (thử 150.000 và 150.001).
5. Ghi `docs/findings-phase-0.md`.
6. Cổng thoát giai đoạn 0: review (ak-code-review), merge `feature/phase-0-setup` vào `main`, ghi journal (journal lưu ngoài repo).

## Verification

- `cargo run -p safari-adblock-cli --example spike_convert -- lists/easylist.txt 100 > out/spike.json` exit 0, ở profile debug (để `debug_assert` có hiệu lực).
- `python3 -c 'import json; json.load(open("out/spike.json"))'` thành công.
- `swift scripts/ValidateRules.swift out/spike.json` exit 0, in số luật > 0.
- Mỗi file trong `scripts/validator-fixtures/` → exit khác 0.
- Số luật gốc đổi được: cách 1 (`filters_used.len()`) bằng cách 2 (sau tiền xử lý badfilter). Lệch thì ghi nguyên nhân vào findings và chặn phase 3 cho tới khi rõ.

## Risks

- `compileContentRuleList` cần run loop: script dùng `RunLoop.main.run(until:)` hoặc `@main` async; nếu `swift` script không chạy được WebKit thì chuyển sang một target command-line nhỏ trong `apple/RuleValidator/` (vẫn không phải app UI).
- WebKit chấp nhận file mà extension Safari không nạp được (giới hạn bộ nhớ/thời gian): ghi rõ là rủi ro mở cho giai đoạn 3, giới hạn 150.000 là tạm thời.
