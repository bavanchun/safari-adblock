# Stage 1 metrics: converting EasyList and EasyPrivacy

Measured 2026-12-17 on the pinned list snapshot. Rerun after `scripts/fetch-lists.sh --pin`
and update this page; numbers from another snapshot are not comparable.

## Setup

| Item | Value |
|---|---|
| Machine | Apple M5, 16 GB RAM, load average 3 to 5 during measurement |
| OS / WebKit | macOS 27.3 (26C62), WebKit 22626.1.17.11.6 |
| Toolchain | rustc 1.100.1, release profile, adblock 0.13.7 |
| EasyList | fetched 2026-12-17, sha256 `9bf96d281e90086d56eb36663bf34afd20ac7ee53d2b6a5616ed51ebcedb3530` |
| EasyPrivacy | fetched 2026-12-17, sha256 `5da492603035047431304564fd92d88d26e894e358db037a68f90d709fb3f9f4` |

Two runs on the same input produce byte-identical files.

Command:

```sh
target/release/safari-adblock convert \
  --input lists/easylist.txt --input lists/easyprivacy.txt --out out
```

## Conversion

| Measure | Value |
|---|---|
| Input lines | 140,505 |
| Filters | 139,447 |
| Converted filters | 135,447 |
| Skipped filters | 4,000 |
| Output rules (unique) | 135,572 |
| Duplicates removed | 20 |
| Exception rules (`ignore-previous-rules`, repeated in every blocker) | 1,411 |
| `$important` rules (after the exceptions in every blocker) | 4 |
| Blockers at the default limit of 150,000 | 1 (135,572 rules, 14 MB) |
| Wall time, median of 5 runs after 1 warm-up | 0.18 s |
| Peak resident memory, median of 5 runs | 97.4 MB |
| criterion `full_lists` (convert only, no I/O) | 130.7 ms [130.3, 131.1] |

Skipped filters by reason (`skipped.json` lists each one with source, line and kind):

| Kind | Count | Main cause |
|---|---|---|
| `parse_error` | 2,776 | 2,766 are EasyList `$popup` filters, an option adblock-rust does not support |
| `cosmetic_exception_unsupported` | 339 | `#@#` element hiding exceptions, skipped by design |
| `cosmetic_entities_unsupported` | 266 | `domain.*##` entity filters |
| `procedural_cosmetic_filters_unsupported` | 212 | `:has-text()` and other procedural selectors |
| `network_generichide_unsupported` | 167 | `$generichide` |
| `no_supported_network_options` | 65 | |
| `cosmetic_action_rules_unsupported` | 49 | `:style()` and `:remove()` |
| `scriptlet_injections_unsupported` | 45 | `##+js(...)` |
| `network_redirect_unsupported` | 38 | `$redirect`, including several of EasyPrivacy's `$important` filters |
| `full_regex_unsupported` | 27 | regular expressions WebKit cannot express |
| `rule_contains_non_ascii` | 10 | |
| `network_csp_unsupported` | 4 | |
| `bad_filter`, `disabled_by_bad_filter` | 1 each | one EasyPrivacy `$badfilter` pair |
| `site_list_invalid` | 0 | guard: a filter limited to sites Safari cannot express would otherwise apply on every site |

## WebKit compile time

`swift scripts/ValidateRules.swift out/current/blocker-*.json`, three runs, each with a new
rule list store:

| Output | Rules | Compile time, median of 3 |
|---|---|---|
| Default limit, 1 blocker | 135,572 | 2.54 s (2.45, 2.54, 2.71) |
| `--max-rules 70000`, blocker 1 | 70,000 | 1.18 s (one run) |
| `--max-rules 70000`, blocker 2 | 66,988 | 1.47 s (one run) |

Every file compiled, including 555 `$document` exception rules with an empty
`resource-type` array (the library's output for `$document`). The 150,000 limit comes from WebKit's rule list compiler (150,001 rules
fail with "Too many rules in JSON array", see `findings-phase-0.md`). It is provisional:
loading through a Safari content blocker extension with `SFContentBlockerManager` may impose
other limits, which stage 3 confirms.
