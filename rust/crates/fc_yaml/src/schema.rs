pub const CLASH_SCHEMA_JSON: &str = include_str!("../data/clash_schema.json");

#[cfg(test)]
mod tests {
    use super::CLASH_SCHEMA_JSON;
    use serde_json::{Map, Value};
    use std::collections::HashSet;

    fn validate_refs<'a>(
        node: &'a Value,
        defs: &'a Map<String, Value>,
        visiting: &mut HashSet<&'a str>,
        visited: &mut HashSet<&'a str>,
    ) {
        let Some(obj) = node.as_object() else {
            return;
        };
        if let Some(target) = obj.get("$ref").and_then(Value::as_str) {
            assert!(defs.contains_key(target), "missing $ref target: {target}");
            if visited.contains(target) {
                return;
            }
            assert!(visiting.insert(target), "cycle detected at $ref: {target}");
            validate_refs(&defs[target], defs, visiting, visited);
            visiting.remove(target);
            visited.insert(target);
            return;
        }
        if let Some(fields) = obj.get("fields").and_then(Value::as_object) {
            for field in fields.values() {
                validate_refs(field, defs, visiting, visited);
            }
        }
        if let Some(variants) = obj.get("variants").and_then(Value::as_object) {
            for fields in variants.values().filter_map(Value::as_object) {
                for field in fields.values() {
                    validate_refs(field, defs, visiting, visited);
                }
            }
        }
        if let Some(entry) = obj.get("entry") {
            validate_refs(entry, defs, visiting, visited);
        }
    }

    #[test]
    fn embedded_schema_is_valid_acyclic_json() {
        let root: Value = serde_json::from_str(CLASH_SCHEMA_JSON).expect("valid schema json");
        let defs = root["defs"].as_object().expect("defs object");
        let rule_types = root["ruleTypes"].as_object().expect("ruleTypes object");
        assert_eq!(rule_types.len(), 37);
        assert_eq!(
            root["noResolveRuleTypes"]
                .as_array()
                .expect("noResolveRuleTypes")
                .len(),
            6
        );
        assert_eq!(
            root["rulePayloadValues"]
                .as_object()
                .expect("rulePayloadValues")
                .len(),
            5
        );
        assert_eq!(
            root["ruleOptions"].as_array().expect("ruleOptions").len(),
            2
        );

        let schemas = root["schemas"].as_object().expect("schemas object");
        let expected_keys = [
            "config",
            "dns",
            "ntp",
            "sniffer",
            "proxy",
            "proxyGroup",
            "rules",
            "shareLinks",
            "provider",
        ];
        assert_eq!(schemas.len(), expected_keys.len());

        let mut visiting = HashSet::new();
        let mut visited = HashSet::new();
        for key in expected_keys {
            let entry = schemas[key].as_object().expect("schema entry object");
            validate_refs(&entry["root"], defs, &mut visiting, &mut visited);
        }
        for name in defs.keys() {
            validate_refs(&defs[name], defs, &mut visiting, &mut visited);
        }
    }
}
