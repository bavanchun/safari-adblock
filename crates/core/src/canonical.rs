use adblock::content_blocking::{CbRule, CbType};
use serde_json::Value;

use crate::error::CoreError;

/// Serializes a rule to a canonical JSON string. The library stores `resource-type` in a
/// `HashSet`, whose iteration order changes from run to run; sorting it (and relying on
/// `serde_json::Map` keeping keys sorted) makes equal rules produce identical strings, which
/// both deduplication and byte-identical output depend on.
pub(crate) fn canonical_json(rule: &CbRule) -> Result<String, CoreError> {
    let mut value = serde_json::to_value(rule).map_err(serialize_error)?;
    if let Some(Value::Array(types)) = value.pointer_mut("/trigger/resource-type") {
        types.sort_by(|a, b| a.as_str().cmp(&b.as_str()));
    }
    if matches!(rule.action.typ, CbType::CssDisplayNone) {
        include_subdomains(&mut value);
    }
    serde_json::to_string(&value).map_err(serialize_error)
}

/// In filter syntax `example.test##.ad` also covers `www.example.test`, but WebKit matches a
/// bare `if-domain` entry against the exact host only. The library emits bare hostnames for
/// element hiding rules (it already adds `*` for network rules), so add the prefix here.
fn include_subdomains(value: &mut Value) {
    for key in ["/trigger/if-domain", "/trigger/unless-domain"] {
        if let Some(Value::Array(domains)) = value.pointer_mut(key) {
            for domain in domains.iter_mut() {
                if let Value::String(d) = domain
                    && !d.starts_with('*')
                {
                    d.insert(0, '*');
                }
            }
        }
    }
}

fn serialize_error(e: serde_json::Error) -> CoreError {
    CoreError::Serialize {
        message: e.to_string(),
    }
}
