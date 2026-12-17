use safari_adblock_core::{
    ConversionResult, ConvertOptions, CoreError, ListSource, SAFARI_MAX_RULES_PER_BLOCKER,
    SkipReasonKind, convert,
};
use serde_json::Value;

fn source(name: &str, text: &str) -> ListSource {
    ListSource {
        name: name.to_string(),
        text: text.to_string(),
    }
}

fn run(text: &str) -> ConversionResult {
    convert(vec![source("test", text)], ConvertOptions::default()).expect("convert")
}

fn rules(result: &ConversionResult) -> Vec<Value> {
    result
        .blockers
        .iter()
        .flat_map(|b| serde_json::from_str::<Vec<Value>>(b).expect("blocker is a JSON array"))
        .collect()
}

fn kinds(result: &ConversionResult) -> Vec<SkipReasonKind> {
    result.skipped.iter().map(|s| s.kind).collect()
}

fn action_type(rule: &Value) -> &str {
    rule["action"]["type"].as_str().unwrap()
}

#[test]
fn network_filter_becomes_block_rule() {
    let result = run("||ads.example.test^");
    let rules = rules(&result);
    let block = rules.iter().find(|r| action_type(r) == "block").unwrap();
    assert_eq!(
        block["trigger"]["url-filter"],
        "^[^:]+:(//)?([^/]+\\.)?ads\\.example\\.test"
    );
    assert_eq!(result.stats.converted_filters, 1);
}

#[test]
fn element_hiding_filter_becomes_css_display_none_with_domain() {
    let result = run("news.example.test##.sidebar-ad");
    let rules = rules(&result);
    assert_eq!(rules.len(), 1, "no network rule, so no first-party trailer");
    assert_eq!(action_type(&rules[0]), "css-display-none");
    assert_eq!(rules[0]["action"]["selector"], ".sidebar-ad");
    assert_eq!(rules[0]["trigger"]["if-domain"][0], "*news.example.test");
}

#[test]
fn unsupported_filters_are_skipped_with_their_reason() {
    let result = run(concat!(
        "||r.example.test^$redirect=noopjs\n",
        "||c.example.test^$csp=script-src 'none'\n",
        "||p.example.test^$removeparam=utm_source\n",
        "example.test##+js(set-constant, x, true)\n",
        "example.test##div:has-text(Sponsored)\n",
        "example.test##.广告\n",
    ));
    assert_eq!(
        kinds(&result),
        [
            SkipReasonKind::NetworkRedirectUnsupported,
            SkipReasonKind::NetworkCspUnsupported,
            SkipReasonKind::NetworkRemoveparamUnsupported,
            SkipReasonKind::ScriptletInjectionsUnsupported,
            SkipReasonKind::ProceduralCosmeticFiltersUnsupported,
            SkipReasonKind::RuleContainsNonAscii,
        ]
    );
    assert!(result.blockers.is_empty());
}

#[test]
fn non_ascii_hostname_converts_to_punycode() {
    let result = run("||例え.jp^");
    let rules = rules(&result);
    assert!(
        rules[0]["trigger"]["url-filter"]
            .as_str()
            .unwrap()
            .contains("xn--r8jz45g\\.jp")
    );
}

#[test]
fn comments_and_headers_are_not_filters_but_html_filters_are_skipped() {
    let result = run("[Adblock Plus 2.0]\n! comment\n\n# hosts comment\nexample.test$$script\n");
    assert_eq!(result.stats.input_lines, 5);
    assert_eq!(result.stats.filters, 1);
    assert_eq!(kinds(&result), [SkipReasonKind::ParseError]);
    assert_eq!(result.skipped[0].line, 5);
}

#[test]
fn duplicates_across_sources_are_removed() {
    let result = convert(
        vec![
            source("one", "||dup.example.test^$script,image"),
            source("two", "||dup.example.test^$image,script"),
        ],
        ConvertOptions::default(),
    )
    .unwrap();
    assert_eq!(result.stats.duplicates_removed, 1);
    let blocks = rules(&result)
        .into_iter()
        .filter(|r| action_type(r) == "block")
        .count();
    assert_eq!(blocks, 1);
}

#[test]
fn badfilter_in_one_source_disables_a_rule_in_another() {
    let result = convert(
        vec![
            source("one", "||disabled.example.test^\n||kept.example.test^"),
            source("two", "||disabled.example.test^$badfilter"),
        ],
        ConvertOptions::default(),
    )
    .unwrap();
    let skipped: Vec<_> = result
        .skipped
        .iter()
        .map(|s| (s.source.as_str(), s.line, s.kind))
        .collect();
    assert_eq!(
        skipped,
        [
            ("one", 1, SkipReasonKind::DisabledByBadFilter),
            ("two", 1, SkipReasonKind::BadFilter),
        ]
    );
    assert_eq!(result.stats.converted_filters, 1);
}

#[test]
fn element_hiding_exception_is_skipped_and_generic_rule_kept() {
    let result = run("##.generic-ad\nsite.example.test#@#.generic-ad");
    assert_eq!(
        kinds(&result),
        [SkipReasonKind::CosmeticExceptionUnsupported]
    );
    let rules = rules(&result);
    assert_eq!(rules.len(), 1);
    assert!(rules[0]["trigger"].get("unless-domain").is_none());
}

#[test]
fn element_hiding_domains_cover_subdomains() {
    let result = run("example.test,~www.other.test##.ad\n~quiet.example.test##.noisy");
    let rules = rules(&result);
    assert_eq!(
        result.skipped[0].kind,
        SkipReasonKind::IfAndUnlessDomainTogether
    );
    assert_eq!(
        rules[0]["trigger"]["unless-domain"][0],
        "*quiet.example.test"
    );
}

#[test]
fn important_rules_follow_exceptions_in_every_blocker() {
    let mut text = String::from("||tracker.example.test^$important\n@@||tracker.example.test^\n");
    for i in 0..20 {
        text.push_str(&format!("||ad{i}.example.test^\n"));
    }
    let result = convert(
        vec![source("test", &text)],
        ConvertOptions {
            max_rules_per_blocker: 10,
        },
    )
    .unwrap();
    assert!(result.stats.blockers > 1);
    for blocker in &result.blockers {
        let rules: Vec<Value> = serde_json::from_str(blocker).unwrap();
        assert!(rules.len() <= 10);
        let n = rules.len();
        assert_eq!(action_type(&rules[n - 3]), "ignore-previous-rules");
        assert_eq!(
            action_type(&rules[n - 2]),
            "block",
            "important after exception"
        );
        assert!(
            rules[n - 2]["trigger"]["url-filter"]
                .as_str()
                .unwrap()
                .contains("tracker")
        );
        assert_eq!(rules[n - 1]["trigger"]["load-type"][0], "first-party");
    }
    assert_eq!(result.stats.exception_rules, 1);
    assert_eq!(result.stats.important_rules, 1);
}

#[test]
fn fixed_rules_filling_the_limit_is_an_error() {
    let text = "@@||a.example.test^\n@@||b.example.test^\n||c.example.test^";
    let err = convert(
        vec![source("test", text)],
        ConvertOptions {
            max_rules_per_blocker: 3,
        },
    )
    .unwrap_err();
    assert_eq!(err, CoreError::FixedRulesExceedLimit { fixed: 3, limit: 3 });
}

#[test]
fn output_is_deterministic() {
    let text = "||multi.example.test^$script,image,stylesheet,font,media\n##.ad\n";
    let first = run(text).blockers;
    for _ in 0..100 {
        assert_eq!(run(text).blockers, first);
    }
}

#[test]
fn hostile_input_is_skipped_instead_of_panicking() {
    let long = format!("||{}.example.test^", "a".repeat(10 * 1024 * 1024));
    let text = format!(
        "||bad.example.test^$domain=xn--a.test|a\u{FFFF}.test\n{long}\n||nul\u{0}.example.test^\n||ok.example.test^\n"
    );
    let result = run(&text);
    assert_eq!(result.stats.filters, 4);
    assert_eq!(
        result.stats.converted_filters + result.stats.skipped,
        result.stats.filters
    );
    assert!(kinds(&result).contains(&SkipReasonKind::ConverterPanic));
    assert!(result.skipped.iter().all(|s| s.text.len() <= 512));
    assert!(rules(&result).iter().any(|r| {
        r["trigger"]["url-filter"]
            .as_str()
            .unwrap()
            .contains("ok\\.example")
    }));
}

#[test]
fn counts_add_up() {
    let result = run(concat!(
        "||a.example.test^\n",
        "||a.example.test^$redirect=noopjs\n",
        "##.x\n",
        "site.example.test#@#.x\n",
        "! comment\n",
    ));
    let s = &result.stats;
    assert_eq!(s.filters, 4);
    assert_eq!(s.converted_filters + s.skipped, s.filters);
    let by_reason: u32 = s.skipped_by_reason.iter().map(|r| r.count).sum();
    assert_eq!(by_reason, s.skipped);
}

/// Per-line conversion must agree with the library's own batch conversion on input it can
/// handle (no `$badfilter`, `#@#`, `$important` or hostile lines).
#[test]
fn matches_the_library_batch_conversion() {
    use adblock::lists::{FilterSet, ParseOptions};
    let text = std::fs::read_to_string(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/tests/fixtures/oracle.txt"
    ))
    .unwrap();

    let mut set = FilterSet::new(true);
    set.add_filter_list(text.clone(), ParseOptions::default());
    let (batch_rules, used) = set.into_content_blocking().unwrap();

    let result = run(&text);
    assert_eq!(result.stats.converted_filters as usize, used.len());

    // Safari applies ignore-previous-rules only to earlier rules, so order matters: every
    // block or hide rule first, then the exceptions, then the first-party trailer.
    let ours_in_order = rules(&result);
    let first_exception = ours_in_order
        .iter()
        .position(|r| action_type(r) == "ignore-previous-rules")
        .unwrap();
    assert!(
        ours_in_order[first_exception..]
            .iter()
            .all(|r| action_type(r) == "ignore-previous-rules")
    );
    assert_eq!(
        ours_in_order.last().unwrap()["trigger"]["load-type"][0],
        "first-party"
    );

    // Mirror the two intended differences: sorted resource types, and `*` on element
    // hiding domains so they cover subdomains.
    let canonical = |v: &mut Value| {
        if let Some(Value::Array(t)) = v.pointer_mut("/trigger/resource-type") {
            t.sort_by(|a, b| a.as_str().cmp(&b.as_str()));
        }
        if v["action"]["type"] == "css-display-none" {
            for key in ["/trigger/if-domain", "/trigger/unless-domain"] {
                if let Some(Value::Array(domains)) = v.pointer_mut(key) {
                    for d in domains {
                        let s = d.as_str().unwrap();
                        if !s.starts_with('*') {
                            *d = Value::String(format!("*{s}"));
                        }
                    }
                }
            }
        }
        v.to_string()
    };
    let mut ours: Vec<String> = rules(&result).iter_mut().map(canonical).collect();
    let mut theirs: Vec<String> = batch_rules
        .iter()
        .map(|r| serde_json::to_value(r).unwrap())
        .map(|mut v| canonical(&mut v))
        .collect();
    ours.sort();
    theirs.sort();
    theirs.dedup();
    assert_eq!(ours, theirs);
}

#[test]
fn filters_whose_included_sites_are_all_dropped_are_skipped() {
    let result = run(concat!(
        "xn--a.test##body\n",
        "xn--zz.test,~ok.example.test##.p2\n",
        "example.*,~ok.example.test##.p3\n",
        "||q1.example.test^$domain=/re/|~b.example.test\n",
        "||q2.example.test^$~domain=/re/|~b.example.test\n",
        "||q3.example.test^$script,domain=/re/\n",
        "~ok.example.test##.kept\n",
        "||kept.example.test^$domain=~b.example.test\n",
    ));
    assert_eq!(
        kinds(&result)
            .iter()
            .filter(|k| **k == SkipReasonKind::SiteListInvalid)
            .count(),
        5
    );
    let rules = rules(&result);
    assert!(rules.iter().all(|r| {
        let t = &r["trigger"];
        t.get("if-domain").is_some()
            || t["url-filter"].as_str().unwrap().contains("kept")
            || r["action"]["selector"] == ".kept"
            || r["trigger"]["load-type"][0] == "first-party"
    }));
}

#[test]
fn regular_copy_of_an_important_rule_is_removed() {
    let result = run("||y.example.test^\n||y.example.test^$important");
    assert_eq!(result.stats.duplicates_removed, 1);
    assert_eq!(result.stats.important_rules, 1);
    let blocks = rules(&result)
        .into_iter()
        .filter(|r| action_type(r) == "block")
        .count();
    assert_eq!(blocks, 1);
}

#[test]
fn max_rules_outside_safari_limits_is_rejected() {
    for max in [0, SAFARI_MAX_RULES_PER_BLOCKER + 1] {
        let err = convert(
            vec![source("test", "||a.example.test^")],
            ConvertOptions {
                max_rules_per_blocker: max,
            },
        )
        .unwrap_err();
        assert!(matches!(err, CoreError::InvalidMaxRules { value, .. } if value == max));
    }
}
