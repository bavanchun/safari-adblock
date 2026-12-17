# Findings: stage 0 conversion spike

Date: 2026-12-17. adblock 0.13.7, rustc 1.100.1, macOS 27.3 (26C62), Xcode 27.3.
Lists: snapshot pinned in `lists/SHA256SUMS`. Examples below come from the
hand-written fixture `crates/cli/examples/fixtures/spike-edge-cases.txt`, never from EasyList.

## Confirmed API

- Load rules with `FilterSet::add_filter_list(String, ParseOptions)`. `add_filters` and
  `add_filter` are `#[cfg(test)]` only.
- `FilterSet::new(true)` + `into_content_blocking()` returns `(Vec<CbRule>, Vec<String>)`.
  Output order: all block / css-display-none rules, then all `ignore-previous-rules`, then one
  `ignore_previous_fp_documents()` rule.
- Per line: `adblock::lists::parse_filter(line, true, opts)` then
  `CbRuleEquivalent::try_from(ParsedLine)`; errors are `CbRuleCreationFailure` (16 variants).
- Public accessors used: `NetworkFilter::is_badfilter()`, `get_id()`,
  `NetworkFilterMaskHelper::is_important()`, `CosmeticFilter.mask` with `CosmeticFilterMask::UNHIDE`.

## Feature `css-validation` is required

Without it the parser treats procedural selectors such as `div:has-text(Sponsored)` as plain CSS
and emits a `css-display-none` rule with that selector. WebKit compiles it without error, so the
validator cannot catch it. With `css-validation` the same line is rejected as
`ProceduralCosmeticFiltersUnsupported`. The workspace now enables
`features = ["content-blocking", "css-validation"]` (adds MPL-2.0 `cssparser`/`selectors`).

## Edge cases (fixture, debug profile)

| Input | Result |
|---|---|
| One `$domain=` value containing U+FFFF | `into_content_blocking` panics and the whole batch is lost (`idna ... unwrap()`); per-line conversion isolates it to one line |
| `$badfilter` pair | per-line pre-scan removes both lines; no `debug_assert` hit |
| `site.example.test#@#.generic-ad` | becomes `css-display-none .generic-ad` with `unless-domain: [site.example.test]`, a hide rule on every other site |
| `$important` block + `@@` exception | nothing in the JSON marks the block as important; the exception wins in Safari |
| `$script,image,stylesheet,font` | `resource-type` order changes between runs: 3 runs gave 3 different output hashes |
| `\|\|例え.jp^` | converted to punycode `xn--r8jz45g.jp` |
| `$redirect`, `+js(...)`, `$$script` | skipped (redirect unsupported, scriptlet unsupported, parse error) |

## Full lists (debug profile)

| List | Filters | Converted (batch = per-line) | Rules (batch) | ignore-previous-rules | `#@#` filters |
|---|---|---|---|---|---|
| EasyList | 82,353 | 78,847 | 78,964 | 550 | 339 |
| EasyPrivacy | 57,094 | 56,939 | 56,968 | 865 | 0 |

The batch has exactly one more rule than per-line: the trailing `ignore_previous_fp_documents()`.
EasyList has no `$badfilter` or `$important` filters in this snapshot. EasyPrivacy has
10 `$important` filters and one `$badfilter` rule that disables one other rule. The per-line
spike output keeps list order, so the comparison above is of counts only.
Both lists together come to about 136k rules before deduplication, under one blocker's limit.

## WebKit validator (`scripts/ValidateRules.swift`)

| File | Result |
|---|---|
| 100 EasyList filters (117 rules) | OK, 0.007 s |
| EasyList full (78,964 rules) | OK, 1.23 s |
| EasyPrivacy full (56,968 rules) | OK, 1.10 s |
| 150,000 synthetic rules | OK, 0.39 s |
| 150,001 synthetic rules | FAIL: "Too many rules in JSON array" |
| `if-domain` and `unless-domain` together | FAIL: "A trigger cannot have more than one condition" |
| `url-filter` with `{2}` | FAIL: "Invalid or unsupported regular expression" |
| Malformed JSON | FAIL: "Failed to parse the JSON String" |

Run the negative fixtures with `swift scripts/ValidateRules.swift --expect-fail <file>`, one
file per call, so a fixture that starts compiling after an OS update is noticed.

The 150,000-rule limit holds for the WebKit compiler on this macOS. Loading through a Safari
content blocker extension (memory and time limits) is still unverified until stage 3.

## Tooling note

`/usr/bin/curl` 8.14.1 exits 0 on an HTTP 404 when `--retry` is set, so `fetch-lists.sh` does not
use `--retry`; the header and line-count checks remain as a second guard.

## Consequences for stage 1

- Keep per-line conversion as the main path; use `into_content_blocking` only as a test oracle.
- Canonicalise `resource-type` before dedupe and output.
- Skip `#@#` with `CosmeticExceptionUnsupported`; 339 such filters in the current EasyList.
- Put `$important` rules in their own group after the exceptions in every blocker (EasyPrivacy
  has 10), and handle `$badfilter` across sources (EasyPrivacy has one).
- Keep `css-validation` on.
