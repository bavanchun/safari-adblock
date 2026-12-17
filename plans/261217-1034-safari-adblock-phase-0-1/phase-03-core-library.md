---
phase: 3
title: "Phase 3: Lõi Rust (crate core)"
status: done
priority: P1
effort: "3d"
dependencies: [2]
---

# Phase 3: Lõi Rust (crate core) (giai đoạn 1)

## Goal

Crate `safari-adblock-core` đổi nhiều danh sách lọc thành các file JSON Safari ≤ giới hạn luật: xác định (cùng đầu vào → cùng byte), bỏ trùng, giữ đúng ngữ nghĩa ngoại lệ và `$important`, không panic vì dữ liệu danh sách, báo mọi luật bỏ qua kèm nguồn, số dòng, lý do. Test viết cùng code.

## Context

- Nhánh `feature/phase-1-core` tạo từ `main` sau khi giai đoạn 0 merge.
- Đọc `docs/findings-phase-0.md` trước. Nếu findings mâu thuẫn với thiết kế dưới đây, dừng và cập nhật plan trước khi code.

## Pipeline (red-team #2, #3, #5, #9, #10, #11)

1. **Phân loại dòng** (`classify.rs`): dòng trống, bắt đầu bằng `!`, `[Adblock`, hoặc `# ` (comment kiểu hosts) → bỏ, không đếm. Mọi dòng còn lại là **filter** (định nghĩa dùng cho mọi số đếm).
2. **Parse** từng filter: `parse_filter(line, true, ParseOptions::default())` trong `catch_unwind`. `Err(e)` → skipped `ParseError` (gồm luật `$$` không hỗ trợ). Panic → skipped `ConverterPanic`.
3. **Badfilter**: gom `get_id()` của mọi luật mạng `is_badfilter()` trên TẤT CẢ nguồn. Luật badfilter → skipped `BadFilter`; luật mạng có id trùng → skipped `DisabledByBadFilter`. Không gọi `try_from` với hai loại này.
4. **Ngoại lệ ẩn phần tử**: `ParsedLine::Cosmetic(f)` có `f.mask` chứa `UNHIDE` → skipped `CosmeticExceptionUnsupported` (đã chốt).
5. **Đổi**: `CbRuleEquivalent::try_from(parsed)` trong `catch_unwind`. `Err(reason)` → skipped với lý do map từ `CbRuleCreationFailure`; panic → skipped `ConverterPanic`; `Ok` → 1 hoặc 2 `CbRule`, gắn nhóm:
   - E: `action.type == ignore-previous-rules`
   - I: luật mạng không phải ngoại lệ và `is_important()`
   - A: còn lại
6. **Chuẩn hóa** (`canonical.rs`): đổi mỗi `CbRule` sang struct của dự án `CanonicalRule` có `resource_type: Option<BTreeSet<..>>` (và các mảng tập hợp khác sắp xếp), serialize bằng serde theo thứ tự trường cố định (red-team #1).
7. **Bỏ trùng** trong từng nhóm theo `CanonicalRule` (derive `Eq + Hash`), giữ lần đầu xuất hiện, giữ thứ tự nguồn rồi số dòng.
8. **Chia** (`chunk.rs`): mỗi file con = lát liên tiếp của A dài tối đa `max - |E| - |I| - 1`, rồi toàn bộ E, rồi toàn bộ I, rồi `ignore_previous_fp_documents()` (nếu có luật mạng nào đổi được). Nếu `|E| + |I| + 1 >= max` → `CoreError::FixedRulesExceedLimit`. A rỗng → vẫn ra 1 file (E + I + fp) nếu E hoặc I khác rỗng.

`into_content_blocking` không dùng trong đường chạy chính, chỉ làm đối chứng trong test 10.

## API công khai (hợp đồng cho giai đoạn 2) (red-team #6)

```rust
pub struct ListSource { pub name: String, pub text: String }
pub struct ConvertOptions { pub max_rules_per_blocker: u32 } // mặc định 150_000, tạm thời tới giai đoạn 3
pub enum SkipReasonKind { ParseError, BadFilter, DisabledByBadFilter, CosmeticExceptionUnsupported,
    ConverterPanic, /* một nhánh cho mỗi biến thể CbRuleCreationFailure, ví dụ */ NetworkRedirectUnsupported, ... }
pub struct SkippedRule { pub source: String, pub line: u32, pub text: String, pub kind: SkipReasonKind, pub detail: String }
pub struct ReasonCount { pub kind: SkipReasonKind, pub count: u32 }
pub struct ConversionStats { pub input_lines: u32, pub filters: u32, pub converted_filters: u32,
    pub skipped: u32, pub output_rules: u32, pub duplicates_removed: u32, pub blockers: u32,
    pub rules_per_blocker: Vec<u32>, pub exception_rules: u32, pub important_rules: u32,
    pub skipped_by_reason: Vec<ReasonCount> }
pub struct ConversionResult { pub blockers: Vec<String> /* JSON */, pub skipped: Vec<SkippedRule>, pub stats: ConversionStats }
pub enum CoreError { FixedRulesExceedLimit { fixed: u32, limit: u32 }, Serialize { message: String } }
pub fn convert(sources: Vec<ListSource>, opts: ConvertOptions) -> Result<ConversionResult, CoreError>;
```

- Map `CbRuleCreationFailure` → `SkipReasonKind` bằng `match` đủ nhánh, KHÔNG có nhánh `_`, để nâng adblock mà có biến thể mới thì lỗi biên dịch. `detail` mới chứa chuỗi `Debug` (chỉ để đọc, không dùng để khớp).
- Feature `uniffi` (tắt mặc định): `#[cfg_attr(feature = "uniffi", derive(uniffi::Record/Enum/Error))]` trên các kiểu trên, `uniffi::setup_scaffolding!()` có điều kiện. Giai đoạn 2 chỉ cần bật feature.

## Files to Create

- `crates/core/src/lib.rs` (re-export API), `types.rs` (kiểu công khai), `classify.rs`, `pipeline.rs` (bước 2–5), `canonical.rs`, `dedupe.rs`, `chunk.rs`, `reason.rs` (map lý do), `error.rs`
- `crates/core/Cargo.toml`: `uniffi = { workspace = true, optional = true }`, feature `uniffi = ["dep:uniffi"]`
- `crates/core/tests/fixtures/*.txt` (luật tự viết, mỗi file một nhóm: mạng, ẩn phần tử, ngoại lệ mạng, `#@#`, `$important`, `$badfilter` qua 2 nguồn, không hỗ trợ, đầu vào độc hại)
- `crates/core/tests/golden/*.json` (JSON mong đợi cho các fixture, so từng byte) (red-team #8)
- `crates/core/tests/convert_tests.rs`, `chunk_tests.rs`, `golden_tests.rs`, `full_lists.rs` (`#[ignore]`)

## Tests (viết cùng code)

1. `||ads.test^` → 1 rule `block`, `url-filter` đúng.
2. `example.test##.ad` → `css-display-none`, `if-domain: ["*example.test"]` (golden).
3. `$redirect`, `$csp`, `$removeparam`, `+js(...)`, `:has-text(...)`, selector non-ASCII → skipped với đúng `SkipReasonKind`; `||例.jp^` → đổi được (punycode) (red-team #4).
4. Dòng trống, `!`, `[Adblock Plus 2.0]`, `# x` → không phải filter, không skipped. `example.test$$script` → skipped `ParseError` (red-team #11).
5. Hai nguồn chứa cùng luật → `duplicates_removed == 1`.
6. `||a.test^$badfilter` ở nguồn 2 vô hiệu `||a.test^` ở nguồn 1: cả hai vào skipped (`BadFilter`, `DisabledByBadFilter`), không panic ở profile debug (red-team #2).
7. `site.test#@#.ad` → skipped `CosmeticExceptionUnsupported`; `##.ad` vẫn đổi bình thường (red-team #3).
8. `||b.test^$important` + `@@||b.test^`: trong mỗi file con, luật I đứng sau luật E (red-team #9).
9. Chia: `max = 10`, 20 luật A + 3 E + 2 I → mỗi file ≤ 10, mỗi file kết thúc bằng đủ E, rồi I, rồi fp_documents; `|E| + |I| + 1 >= max` → `FixedRulesExceedLimit`.
10. Đối chứng: với fixture không có badfilter, `#@#`, `$important`, đầu vào độc hại, tập luật ra (đã chuẩn hóa) bằng tập luật `into_content_blocking` sinh ra, và `converted_filters == filters_used.len()`.
11. Xác định: luật `$script,image,stylesheet,font` serialize 100 lần cho cùng chuỗi; `convert` 2 lần cho cùng `blockers` (red-team #1). Kiểm giữa 2 tiến trình làm ở phase 4.
12. Đầu vào độc hại: `$domain=` non-ASCII sai, dòng 10 MB, byte NUL → không panic ra ngoài `convert`; vào skipped `ConverterPanic` hoặc `ParseError` (red-team #5).
13. Hợp đồng: `cargo test -p safari-adblock-core --features uniffi` build và chạy được (red-team #6).
14. Bất biến số đếm: `converted_filters + skipped == filters`.
15. `full_lists.rs` (`#[ignore]`): kiểm sha256 của `lists/*.txt` khớp `lists/SHA256SUMS`, sai thì fail với thông báo rõ; đổi EasyList + EasyPrivacy, mọi file con ≤ 150.000, bất biến 14 đúng (red-team #12).

## Verification

- `cargo test -p safari-adblock-core` (profile debug)
- `cargo test -p safari-adblock-core --features uniffi`
- `cargo test -p safari-adblock-core -- --ignored` (sau `scripts/fetch-lists.sh`)
- `cargo clippy --workspace --all-targets --all-features -- -D warnings`, `cargo fmt --check`, `cargo deny check`

## Risks

- `catch_unwind` cần dữ liệu `UnwindSafe`: bọc từng dòng bằng `AssertUnwindSafe`, không chia sẻ trạng thái giữa các dòng; tắt in panic mặc định bằng `panic::set_hook` cục bộ trong `convert` rồi khôi phục.
- Luật `css-display-none` chung (không domain) rất nhiều có thể làm Safari biên dịch chậm: chỉ đo ở phase 4, chưa gộp bộ chọn (không có trong yêu cầu).
- Bỏ `#@#` làm trang được EasyList miễn vẫn có thể bị ẩn nhầm bởi luật chung: chấp nhận ở giai đoạn 1, số luật bị bỏ ghi trong báo cáo.
- Ngoại lệ mạng (E) áp cho mọi luật A trong cùng file, bất kể nguồn: giống hành vi khi gộp danh sách, chấp nhận.
