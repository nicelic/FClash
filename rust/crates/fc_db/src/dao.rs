use crate::store::AppDatabase;
use fc_types::BackendError;
use rusqlite::{params, OptionalExtension, Row};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

pub const SEEN_PROCESSES_MAX_ENTRIES: i64 = 65_535;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProfileRow {
    pub id: i64,
    #[serde(rename = "type")]
    pub kind: String,
    pub label: String,
    pub current_group_name: Option<String>,
    pub url: String,
    pub age_secret_key: Option<String>,
    pub last_update_date: Option<i64>,
    pub extend_type: String,
    pub script_id: Option<i64>,
    pub match_target: Option<String>,
    pub proxy_fallback_group: Option<String>,
    pub auto_update_duration_millis: i64,
    pub subscription_info: Option<String>,
    pub auto_update: bool,
    pub selected_map: String,
    pub unfold_set: String,
    pub order: Option<i64>,
    pub overrides: Option<String>,
    pub proxy_chain_defaults: Option<String>,
    pub group_members: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptRow {
    pub id: i64,
    pub label: String,
    pub last_update_time: i64,
    pub url: Option<String>,
    pub order: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RuleRow {
    pub id: i64,
    pub profile_id: Option<i64>,
    pub rule_action: String,
    pub content: Option<String>,
    pub rule_target: Option<String>,
    pub rule_provider: Option<String>,
    pub sub_rule: Option<String>,
    pub no_resolve: bool,
    pub src: bool,
    pub order: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DisabledRuleRow {
    pub profile_id: i64,
    pub rule_id: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyGroupRow {
    pub id: i64,
    pub profile_id: i64,
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub proxies: Option<String>,
    #[serde(rename = "use")]
    pub use_providers: Option<String>,
    pub definition: String,
    pub order: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IconSetRow {
    pub id: i64,
    pub name: String,
    pub url: String,
    pub icons: String,
    pub last_update_time: Option<i64>,
    pub order: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClashProviderRow {
    pub id: i64,
    pub kind: String,
    pub label: String,
    pub url: String,
    pub behavior: Option<String>,
    pub format: Option<String>,
    pub order: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomProxyRow {
    pub id: i64,
    pub definition: String,
    pub order: Option<String>,
    pub empty_options: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyDialerRow {
    pub profile_id: i64,
    pub proxy_id: i64,
    pub target: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyChainRow {
    pub id: i64,
    pub profile_id: i64,
    pub name: String,
    pub relay_nodes: String,
    pub extra_relay_hops: String,
    pub landing_nodes: String,
    pub strategy: String,
    pub test_url: String,
    pub interval: i64,
    pub timeout: i64,
    pub max_failed_times: i64,
    pub lazy: bool,
    pub tolerance: i64,
    pub expected_status: String,
    pub order: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProtocolParamOverrideRow {
    pub id: i64,
    pub profile_id: i64,
    pub protocol: String,
    pub values: String,
    pub fast_open: bool,
    pub zero_rtt: bool,
    pub disable_mtu_discovery: bool,
    pub order: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SeenProcessRow {
    pub process_key: String,
    pub payload_json: String,
    pub last_seen_ms: i64,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DatabaseSnapshot {
    pub profiles: Vec<ProfileRow>,
    pub scripts: Vec<ScriptRow>,
    pub rules: Vec<RuleRow>,
    pub disabled_rules: Vec<DisabledRuleRow>,
    pub proxy_groups: Vec<ProxyGroupRow>,
    pub icon_sets: Vec<IconSetRow>,
    pub clash_providers: Vec<ClashProviderRow>,
    pub custom_proxies: Vec<CustomProxyRow>,
    pub proxy_dialers: Vec<ProxyDialerRow>,
    pub proxy_chains: Vec<ProxyChainRow>,
    pub protocol_param_overrides: Vec<ProtocolParamOverrideRow>,
    pub kv_settings: BTreeMap<String, String>,
}

fn map_profile(row: &Row<'_>) -> rusqlite::Result<ProfileRow> {
    Ok(ProfileRow {
        id: row.get(0)?,
        kind: row.get(1)?,
        label: row.get(2)?,
        current_group_name: row.get(3)?,
        url: row.get(4)?,
        age_secret_key: row.get(5)?,
        last_update_date: row.get(6)?,
        extend_type: row.get(7)?,
        script_id: row.get(8)?,
        match_target: row.get(9)?,
        proxy_fallback_group: row.get(10)?,
        auto_update_duration_millis: row.get(11)?,
        subscription_info: row.get(12)?,
        auto_update: row.get::<_, i64>(13)? != 0,
        selected_map: row.get(14)?,
        unfold_set: row.get(15)?,
        order: row.get(16)?,
        overrides: row.get(17)?,
        proxy_chain_defaults: row.get(18)?,
        group_members: row.get(19)?,
    })
}

fn map_rule(row: &Row<'_>) -> rusqlite::Result<RuleRow> {
    Ok(RuleRow {
        id: row.get(0)?,
        profile_id: row.get(1)?,
        rule_action: row.get(2)?,
        content: row.get(3)?,
        rule_target: row.get(4)?,
        rule_provider: row.get(5)?,
        sub_rule: row.get(6)?,
        no_resolve: row.get::<_, i64>(7)? != 0,
        src: row.get::<_, i64>(8)? != 0,
        order: row.get(9)?,
    })
}

fn map_proxy_chain(row: &Row<'_>) -> rusqlite::Result<ProxyChainRow> {
    Ok(ProxyChainRow {
        id: row.get(0)?,
        profile_id: row.get(1)?,
        name: row.get(2)?,
        relay_nodes: row.get(3)?,
        extra_relay_hops: row.get(4)?,
        landing_nodes: row.get(5)?,
        strategy: row.get(6)?,
        test_url: row.get(7)?,
        interval: row.get(8)?,
        timeout: row.get(9)?,
        max_failed_times: row.get(10)?,
        lazy: row.get::<_, i64>(11)? != 0,
        tolerance: row.get(12)?,
        expected_status: row.get(13)?,
        order: row.get(14)?,
    })
}

fn map_protocol_override(row: &Row<'_>) -> rusqlite::Result<ProtocolParamOverrideRow> {
    Ok(ProtocolParamOverrideRow {
        id: row.get(0)?,
        profile_id: row.get(1)?,
        protocol: row.get(2)?,
        values: row.get(3)?,
        fast_open: row.get::<_, i64>(4)? != 0,
        zero_rtt: row.get::<_, i64>(5)? != 0,
        disable_mtu_discovery: row.get::<_, i64>(6)? != 0,
        order: row.get(7)?,
    })
}

impl AppDatabase {
    pub fn list_profiles(&self) -> Result<Vec<ProfileRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, type, label, current_group_name, url, age_secret_key,
                 last_update_date, extend_type, script_id, match_target, proxy_fallback_group,
                 auto_update_duration_millis, subscription_info, auto_update, selected_map,
                 unfold_set, \"order\", overrides, proxy_chain_defaults, group_members
                 FROM profiles ORDER BY \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt.query_map([], map_profile)?.collect();
            rows
        })
    }

    pub fn upsert_profile(&self, row: &ProfileRow) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO profiles (
                   id, type, label, current_group_name, url, age_secret_key,
                   last_update_date, extend_type, script_id, match_target, proxy_fallback_group,
                   auto_update_duration_millis, subscription_info, auto_update, selected_map,
                   unfold_set, \"order\", overrides, proxy_chain_defaults, group_members
                 ) VALUES (
                   ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10,
                   ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20
                 ) ON CONFLICT(id) DO UPDATE SET
                   type = excluded.type,
                   label = excluded.label,
                   current_group_name = excluded.current_group_name,
                   url = excluded.url,
                   age_secret_key = excluded.age_secret_key,
                   last_update_date = excluded.last_update_date,
                   extend_type = excluded.extend_type,
                   script_id = excluded.script_id,
                   match_target = excluded.match_target,
                   proxy_fallback_group = excluded.proxy_fallback_group,
                   auto_update_duration_millis = excluded.auto_update_duration_millis,
                   subscription_info = excluded.subscription_info,
                   auto_update = excluded.auto_update,
                   selected_map = excluded.selected_map,
                   unfold_set = excluded.unfold_set,
                   \"order\" = excluded.\"order\",
                   overrides = excluded.overrides,
                   proxy_chain_defaults = excluded.proxy_chain_defaults,
                   group_members = excluded.group_members",
                params![
                    row.id,
                    row.kind,
                    row.label,
                    row.current_group_name,
                    row.url,
                    row.age_secret_key,
                    row.last_update_date,
                    row.extend_type,
                    row.script_id,
                    row.match_target,
                    row.proxy_fallback_group,
                    row.auto_update_duration_millis,
                    row.subscription_info,
                    i64::from(row.auto_update),
                    row.selected_map,
                    row.unfold_set,
                    row.order,
                    row.overrides,
                    row.proxy_chain_defaults,
                    row.group_members
                ],
            )?;
            Ok(())
        })
    }

    pub fn delete_profile(&self, id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM profiles WHERE id = ?1", params![id])?;
            Ok(())
        })
    }

    pub fn list_scripts(&self) -> Result<Vec<ScriptRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, label, last_update_time, url, \"order\"
                 FROM scripts ORDER BY \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(ScriptRow {
                        id: row.get(0)?,
                        label: row.get(1)?,
                        last_update_time: row.get(2)?,
                        url: row.get(3)?,
                        order: row.get(4)?,
                    })
                })?
                .collect();
            rows
        })
    }

    pub fn upsert_script(&self, row: &ScriptRow) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO scripts (id, label, last_update_time, url, \"order\")
                 VALUES (?1, ?2, ?3, ?4, ?5)
                 ON CONFLICT(id) DO UPDATE SET
                   label = excluded.label,
                   last_update_time = excluded.last_update_time,
                   url = excluded.url,
                   \"order\" = excluded.\"order\"",
                params![row.id, row.label, row.last_update_time, row.url, row.order],
            )?;
            Ok(())
        })
    }

    pub fn delete_script(&self, id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM scripts WHERE id = ?1", params![id])?;
            Ok(())
        })
    }

    pub fn list_rules(&self, profile_id: Option<i64>) -> Result<Vec<RuleRow>, BackendError> {
        self.with_read_conn(|conn| match profile_id {
            None => {
                let mut stmt = conn.prepare(
                    "SELECT id, profile_id, rule_action, content, rule_target,
                     rule_provider, sub_rule, no_resolve, src, \"order\"
                     FROM rules WHERE profile_id IS NULL
                     ORDER BY \"order\" ASC NULLS LAST",
                )?;
                let rows = stmt.query_map([], map_rule)?.collect();
                rows
            }
            Some(pid) => {
                let mut stmt = conn.prepare(
                    "SELECT id, profile_id, rule_action, content, rule_target,
                     rule_provider, sub_rule, no_resolve, src, \"order\"
                     FROM rules WHERE profile_id = ?1
                     ORDER BY \"order\" ASC NULLS LAST",
                )?;
                let rows = stmt.query_map(params![pid], map_rule)?.collect();
                rows
            }
        })
    }

    pub fn list_added_rules(&self, profile_id: i64) -> Result<Vec<RuleRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, profile_id, rule_action, content, rule_target,
                 rule_provider, sub_rule, no_resolve, src, \"order\"
                 FROM rules
                 WHERE (profile_id IS NULL OR profile_id = ?1)
                   AND id NOT IN (
                     SELECT rule_id FROM disabled_rules WHERE profile_id = ?1
                   )
                 ORDER BY (profile_id IS NULL) ASC, \"order\" ASC NULLS LAST",
            )?;
            let rows = stmt.query_map(params![profile_id], map_rule)?.collect();
            rows
        })
    }

    pub fn upsert_rule(&self, row: &RuleRow) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO rules (
                   id, profile_id, rule_action, content, rule_target,
                   rule_provider, sub_rule, no_resolve, src, \"order\"
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
                 ON CONFLICT(id) DO UPDATE SET
                   profile_id = excluded.profile_id,
                   rule_action = excluded.rule_action,
                   content = excluded.content,
                   rule_target = excluded.rule_target,
                   rule_provider = excluded.rule_provider,
                   sub_rule = excluded.sub_rule,
                   no_resolve = excluded.no_resolve,
                   src = excluded.src,
                   \"order\" = excluded.\"order\"",
                params![
                    row.id,
                    row.profile_id,
                    row.rule_action,
                    row.content,
                    row.rule_target,
                    row.rule_provider,
                    row.sub_rule,
                    i64::from(row.no_resolve),
                    i64::from(row.src),
                    row.order
                ],
            )?;
            Ok(())
        })
    }

    pub fn delete_rule(&self, rule_id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM rules WHERE id = ?1", params![rule_id])?;
            Ok(())
        })
    }

    pub fn set_rule_disabled(
        &self,
        profile_id: i64,
        rule_id: i64,
        disabled: bool,
    ) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            if disabled {
                conn.execute(
                    "INSERT OR IGNORE INTO disabled_rules (profile_id, rule_id)
                     VALUES (?1, ?2)",
                    params![profile_id, rule_id],
                )?;
            } else {
                conn.execute(
                    "DELETE FROM disabled_rules WHERE profile_id = ?1 AND rule_id = ?2",
                    params![profile_id, rule_id],
                )?;
            }
            Ok(())
        })
    }

    pub fn list_disabled_rule_ids(&self, profile_id: i64) -> Result<BTreeSet<i64>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt =
                conn.prepare("SELECT rule_id FROM disabled_rules WHERE profile_id = ?1")?;
            let rows = stmt.query_map(params![profile_id], |r| r.get::<_, i64>(0))?;
            rows.collect()
        })
    }

    pub fn list_proxy_groups(&self, profile_id: i64) -> Result<Vec<ProxyGroupRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, profile_id, name, type, proxies, use, definition, \"order\"
                 FROM proxy_groups WHERE profile_id = ?1
                 ORDER BY \"order\" ASC NULLS LAST",
            )?;
            let rows = stmt
                .query_map(params![profile_id], |row| {
                    Ok(ProxyGroupRow {
                        id: row.get(0)?,
                        profile_id: row.get(1)?,
                        name: row.get(2)?,
                        kind: row.get(3)?,
                        proxies: row.get(4)?,
                        use_providers: row.get(5)?,
                        definition: row.get(6)?,
                        order: row.get(7)?,
                    })
                })?
                .collect();
            rows
        })
    }

    pub fn upsert_proxy_group(&self, row: &ProxyGroupRow) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO proxy_groups (
                   id, profile_id, name, type, proxies, use, definition, \"order\"
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                 ON CONFLICT(id) DO UPDATE SET
                   profile_id = excluded.profile_id,
                   name = excluded.name,
                   type = excluded.type,
                   proxies = excluded.proxies,
                   use = excluded.use,
                   definition = excluded.definition,
                   \"order\" = excluded.\"order\"",
                params![
                    row.id,
                    row.profile_id,
                    row.name,
                    row.kind,
                    row.proxies,
                    row.use_providers,
                    row.definition,
                    row.order
                ],
            )?;
            Ok(())
        })
    }

    pub fn delete_proxy_group(&self, id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM proxy_groups WHERE id = ?1", params![id])?;
            Ok(())
        })
    }

    pub fn list_clash_providers(&self) -> Result<Vec<ClashProviderRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, kind, label, url, behavior, format, \"order\"
                 FROM clash_providers WHERE kind = 'rule'
                 ORDER BY \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(ClashProviderRow {
                        id: row.get(0)?,
                        kind: row.get(1)?,
                        label: row.get(2)?,
                        url: row.get(3)?,
                        behavior: row.get(4)?,
                        format: row.get(5)?,
                        order: row.get(6)?,
                    })
                })?
                .collect();
            rows
        })
    }

    pub fn upsert_clash_provider(&self, row: &ClashProviderRow) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO clash_providers (id, kind, label, url, behavior, format, \"order\")
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
                 ON CONFLICT(id) DO UPDATE SET
                   kind = excluded.kind,
                   label = excluded.label,
                   url = excluded.url,
                   behavior = excluded.behavior,
                   format = excluded.format,
                   \"order\" = excluded.\"order\"",
                params![
                    row.id,
                    row.kind,
                    row.label,
                    row.url,
                    row.behavior,
                    row.format,
                    row.order
                ],
            )?;
            Ok(())
        })
    }

    pub fn list_custom_proxies(&self) -> Result<Vec<CustomProxyRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, definition, \"order\", empty_options
                 FROM custom_proxies ORDER BY \"order\" ASC NULLS LAST",
            )?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(CustomProxyRow {
                        id: row.get(0)?,
                        definition: row.get(1)?,
                        order: row.get(2)?,
                        empty_options: row.get(3)?,
                    })
                })?
                .collect();
            rows
        })
    }

    pub fn upsert_custom_proxy(&self, row: &CustomProxyRow) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO custom_proxies (id, definition, \"order\", empty_options)
                 VALUES (?1, ?2, ?3, ?4)
                 ON CONFLICT(id) DO UPDATE SET
                   definition = excluded.definition,
                   \"order\" = excluded.\"order\",
                   empty_options = excluded.empty_options",
                params![row.id, row.definition, row.order, row.empty_options],
            )?;
            Ok(())
        })
    }

    pub fn delete_custom_proxy(&self, id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM custom_proxies WHERE id = ?1", params![id])?;
            Ok(())
        })
    }

    pub fn list_proxy_dialers(&self, profile_id: i64) -> Result<Vec<ProxyDialerRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT profile_id, proxy_id, target
                 FROM proxy_dialers WHERE profile_id = ?1",
            )?;
            let rows = stmt
                .query_map(params![profile_id], |row| {
                    Ok(ProxyDialerRow {
                        profile_id: row.get(0)?,
                        proxy_id: row.get(1)?,
                        target: row.get(2)?,
                    })
                })?
                .collect();
            rows
        })
    }

    pub fn set_proxy_dialer(
        &self,
        profile_id: i64,
        proxy_id: i64,
        target: Option<&str>,
    ) -> Result<(), BackendError> {
        self.with_conn(|conn| match target {
            None => {
                conn.execute(
                    "DELETE FROM proxy_dialers WHERE profile_id = ?1 AND proxy_id = ?2",
                    params![profile_id, proxy_id],
                )?;
                Ok(())
            }
            Some(t) => {
                conn.execute(
                    "INSERT INTO proxy_dialers (profile_id, proxy_id, target)
                     VALUES (?1, ?2, ?3)
                     ON CONFLICT(profile_id, proxy_id) DO UPDATE SET
                       target = excluded.target",
                    params![profile_id, proxy_id, t],
                )?;
                Ok(())
            }
        })
    }

    pub fn list_proxy_chains(&self, profile_id: i64) -> Result<Vec<ProxyChainRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, profile_id, name, relay_nodes, extra_relay_hops,
                 landing_nodes, strategy, test_url, interval, timeout,
                 max_failed_times, lazy, tolerance, expected_status, \"order\"
                 FROM proxy_chains WHERE profile_id = ?1
                 ORDER BY \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt
                .query_map(params![profile_id], map_proxy_chain)?
                .collect();
            rows
        })
    }

    pub fn upsert_proxy_chain(&self, row: &ProxyChainRow) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO proxy_chains (
                   id, profile_id, name, relay_nodes, extra_relay_hops,
                   landing_nodes, strategy, test_url, interval, timeout,
                   max_failed_times, lazy, tolerance, expected_status, \"order\"
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15)
                 ON CONFLICT(id) DO UPDATE SET
                   profile_id = excluded.profile_id,
                   name = excluded.name,
                   relay_nodes = excluded.relay_nodes,
                   extra_relay_hops = excluded.extra_relay_hops,
                   landing_nodes = excluded.landing_nodes,
                   strategy = excluded.strategy,
                   test_url = excluded.test_url,
                   interval = excluded.interval,
                   timeout = excluded.timeout,
                   max_failed_times = excluded.max_failed_times,
                   lazy = excluded.lazy,
                   tolerance = excluded.tolerance,
                   expected_status = excluded.expected_status,
                   \"order\" = excluded.\"order\"",
                params![
                    row.id,
                    row.profile_id,
                    row.name,
                    row.relay_nodes,
                    row.extra_relay_hops,
                    row.landing_nodes,
                    row.strategy,
                    row.test_url,
                    row.interval,
                    row.timeout,
                    row.max_failed_times,
                    i64::from(row.lazy),
                    row.tolerance,
                    row.expected_status,
                    row.order
                ],
            )?;
            Ok(())
        })
    }

    pub fn delete_proxy_chain(&self, id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM proxy_chains WHERE id = ?1", params![id])?;
            Ok(())
        })
    }

    pub fn list_protocol_param_overrides(
        &self,
        profile_id: i64,
    ) -> Result<Vec<ProtocolParamOverrideRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, profile_id, protocol, \"values\", fast_open,
                 zero_rtt, disable_mtu_discovery, \"order\"
                 FROM protocol_param_overrides WHERE profile_id = ?1
                 ORDER BY \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt
                .query_map(params![profile_id], map_protocol_override)?
                .collect();
            rows
        })
    }

    pub fn upsert_protocol_param_override(
        &self,
        row: &ProtocolParamOverrideRow,
    ) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO protocol_param_overrides (
                   id, profile_id, protocol, \"values\", fast_open,
                   zero_rtt, disable_mtu_discovery, \"order\"
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                 ON CONFLICT(id) DO UPDATE SET
                   profile_id = excluded.profile_id,
                   protocol = excluded.protocol,
                   \"values\" = excluded.\"values\",
                   fast_open = excluded.fast_open,
                   zero_rtt = excluded.zero_rtt,
                   disable_mtu_discovery = excluded.disable_mtu_discovery,
                   \"order\" = excluded.\"order\"",
                params![
                    row.id,
                    row.profile_id,
                    row.protocol,
                    row.values,
                    i64::from(row.fast_open),
                    i64::from(row.zero_rtt),
                    i64::from(row.disable_mtu_discovery),
                    row.order
                ],
            )?;
            Ok(())
        })
    }

    pub fn delete_protocol_param_override(&self, id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "DELETE FROM protocol_param_overrides WHERE id = ?1",
                params![id],
            )?;
            Ok(())
        })
    }

    pub fn list_icon_sets(&self) -> Result<Vec<IconSetRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, name, url, icons, last_update_time, \"order\"
                 FROM icon_sets ORDER BY \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(IconSetRow {
                        id: row.get(0)?,
                        name: row.get(1)?,
                        url: row.get(2)?,
                        icons: row.get(3)?,
                        last_update_time: row.get(4)?,
                        order: row.get(5)?,
                    })
                })?
                .collect();
            rows
        })
    }

    pub fn upsert_icon_set(&self, row: &IconSetRow) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO icon_sets (id, name, url, icons, last_update_time, \"order\")
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                 ON CONFLICT(id) DO UPDATE SET
                   name = excluded.name,
                   url = excluded.url,
                   icons = excluded.icons,
                   last_update_time = excluded.last_update_time,
                   \"order\" = excluded.\"order\"",
                params![
                    row.id,
                    row.name,
                    row.url,
                    row.icons,
                    row.last_update_time,
                    row.order
                ],
            )?;
            Ok(())
        })
    }

    pub fn seen_process_get(&self, key: &str) -> Result<Option<SeenProcessRow>, BackendError> {
        self.with_read_conn(|conn| {
            conn.query_row(
                "SELECT process_key, payload_json, last_seen_ms
                 FROM seen_processes WHERE process_key = ?1",
                params![key],
                |row| {
                    Ok(SeenProcessRow {
                        process_key: row.get(0)?,
                        payload_json: row.get(1)?,
                        last_seen_ms: row.get(2)?,
                    })
                },
            )
            .optional()
        })
    }

    pub fn seen_processes_upsert_batch(
        &self,
        items: &[SeenProcessRow],
        max_entries: i64,
    ) -> Result<(), BackendError> {
        let cap = if max_entries <= 0 {
            SEEN_PROCESSES_MAX_ENTRIES
        } else {
            max_entries
        };
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO seen_processes (process_key, payload_json, last_seen_ms)
                     VALUES (?1, ?2, ?3)
                     ON CONFLICT(process_key) DO UPDATE SET
                       payload_json = excluded.payload_json,
                       last_seen_ms = excluded.last_seen_ms",
                )?;
                for item in items {
                    stmt.execute(params![
                        item.process_key,
                        item.payload_json,
                        item.last_seen_ms
                    ])?;
                }
            }
            let count: i64 =
                tx.query_row("SELECT COUNT(*) FROM seen_processes", [], |r| r.get(0))?;
            if count > cap {
                tx.execute(
                    "DELETE FROM seen_processes WHERE process_key IN (
                       SELECT process_key FROM seen_processes
                       ORDER BY last_seen_ms ASC LIMIT ?1
                     )",
                    params![count - cap],
                )?;
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn seen_processes_list_all(&self) -> Result<Vec<SeenProcessRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT process_key, payload_json, last_seen_ms
                 FROM seen_processes ORDER BY last_seen_ms DESC",
            )?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(SeenProcessRow {
                        process_key: row.get(0)?,
                        payload_json: row.get(1)?,
                        last_seen_ms: row.get(2)?,
                    })
                })?
                .collect();
            rows
        })
    }

    pub fn seen_processes_replace_all(
        &self,
        items: &[SeenProcessRow],
        max_entries: i64,
    ) -> Result<(), BackendError> {
        let cap = if max_entries <= 0 {
            SEEN_PROCESSES_MAX_ENTRIES
        } else {
            max_entries
        };
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            tx.execute("DELETE FROM seen_processes", [])?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO seen_processes (process_key, payload_json, last_seen_ms)
                     VALUES (?1, ?2, ?3)
                     ON CONFLICT(process_key) DO UPDATE SET
                       payload_json = excluded.payload_json,
                       last_seen_ms = excluded.last_seen_ms",
                )?;
                for item in items.iter().take(cap as usize) {
                    stmt.execute(params![
                        item.process_key,
                        item.payload_json,
                        item.last_seen_ms
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn export_snapshot(&self) -> Result<DatabaseSnapshot, BackendError> {
        self.with_read_conn(|conn| {
            struct ReadTxGuard<'a>(&'a rusqlite::Connection);
            impl Drop for ReadTxGuard<'_> {
                fn drop(&mut self) {
                    let _ = self.0.execute_batch("ROLLBACK");
                }
            }
            conn.execute_batch("BEGIN")?;
            let _tx = ReadTxGuard(conn);

            let profiles: Vec<ProfileRow> = conn
                .prepare(
                    "SELECT id, type, label, current_group_name, url, age_secret_key,
                     last_update_date, extend_type, script_id, match_target, proxy_fallback_group,
                     auto_update_duration_millis, subscription_info, auto_update, selected_map,
                     unfold_set, \"order\", overrides, proxy_chain_defaults, group_members
                     FROM profiles ORDER BY \"order\" ASC NULLS LAST, id ASC",
                )?
                .query_map([], map_profile)?
                .collect::<rusqlite::Result<_>>()?;
            let scripts: Vec<ScriptRow> = conn
                .prepare(
                    "SELECT id, label, last_update_time, url, \"order\"
                     FROM scripts ORDER BY \"order\" ASC NULLS LAST, id ASC",
                )?
                .query_map([], |row| {
                    Ok(ScriptRow {
                        id: row.get(0)?,
                        label: row.get(1)?,
                        last_update_time: row.get(2)?,
                        url: row.get(3)?,
                        order: row.get(4)?,
                    })
                })?
                .collect::<rusqlite::Result<_>>()?;
            let rules: Vec<RuleRow> = conn
                .prepare(
                    "SELECT id, profile_id, rule_action, content, rule_target,
                     rule_provider, sub_rule, no_resolve, src, \"order\"
                     FROM rules ORDER BY \"order\" ASC NULLS LAST",
                )?
                .query_map([], map_rule)?
                .collect::<rusqlite::Result<_>>()?;
            let disabled_rules: Vec<DisabledRuleRow> = conn
                .prepare("SELECT profile_id, rule_id FROM disabled_rules")?
                .query_map([], |r| {
                    Ok(DisabledRuleRow {
                        profile_id: r.get(0)?,
                        rule_id: r.get(1)?,
                    })
                })?
                .collect::<rusqlite::Result<_>>()?;
            let proxy_groups: Vec<ProxyGroupRow> = conn
                .prepare(
                    "SELECT id, profile_id, name, type, proxies, use, definition, \"order\"
                     FROM proxy_groups ORDER BY \"order\" ASC NULLS LAST",
                )?
                .query_map([], |r| {
                    Ok(ProxyGroupRow {
                        id: r.get(0)?,
                        profile_id: r.get(1)?,
                        name: r.get(2)?,
                        kind: r.get(3)?,
                        proxies: r.get(4)?,
                        use_providers: r.get(5)?,
                        definition: r.get(6)?,
                        order: r.get(7)?,
                    })
                })?
                .collect::<rusqlite::Result<_>>()?;
            let icon_sets: Vec<IconSetRow> = conn
                .prepare(
                    "SELECT id, name, url, icons, last_update_time, \"order\"
                     FROM icon_sets ORDER BY \"order\" ASC NULLS LAST, id ASC",
                )?
                .query_map([], |row| {
                    Ok(IconSetRow {
                        id: row.get(0)?,
                        name: row.get(1)?,
                        url: row.get(2)?,
                        icons: row.get(3)?,
                        last_update_time: row.get(4)?,
                        order: row.get(5)?,
                    })
                })?
                .collect::<rusqlite::Result<_>>()?;
            let clash_providers: Vec<ClashProviderRow> = conn
                .prepare(
                    "SELECT id, kind, label, url, behavior, format, \"order\"
                     FROM clash_providers WHERE kind = 'rule'
                     ORDER BY \"order\" ASC NULLS LAST, id ASC",
                )?
                .query_map([], |row| {
                    Ok(ClashProviderRow {
                        id: row.get(0)?,
                        kind: row.get(1)?,
                        label: row.get(2)?,
                        url: row.get(3)?,
                        behavior: row.get(4)?,
                        format: row.get(5)?,
                        order: row.get(6)?,
                    })
                })?
                .collect::<rusqlite::Result<_>>()?;
            let custom_proxies: Vec<CustomProxyRow> = conn
                .prepare(
                    "SELECT id, definition, \"order\", empty_options
                     FROM custom_proxies ORDER BY \"order\" ASC NULLS LAST",
                )?
                .query_map([], |row| {
                    Ok(CustomProxyRow {
                        id: row.get(0)?,
                        definition: row.get(1)?,
                        order: row.get(2)?,
                        empty_options: row.get(3)?,
                    })
                })?
                .collect::<rusqlite::Result<_>>()?;
            let proxy_dialers: Vec<ProxyDialerRow> = conn
                .prepare("SELECT profile_id, proxy_id, target FROM proxy_dialers")?
                .query_map([], |r| {
                    Ok(ProxyDialerRow {
                        profile_id: r.get(0)?,
                        proxy_id: r.get(1)?,
                        target: r.get(2)?,
                    })
                })?
                .collect::<rusqlite::Result<_>>()?;
            let proxy_chains: Vec<ProxyChainRow> = conn
                .prepare(
                    "SELECT id, profile_id, name, relay_nodes, extra_relay_hops,
                     landing_nodes, strategy, test_url, interval, timeout,
                     max_failed_times, lazy, tolerance, expected_status, \"order\"
                     FROM proxy_chains ORDER BY profile_id ASC, \"order\" ASC NULLS LAST,
                     id ASC",
                )?
                .query_map([], map_proxy_chain)?
                .collect::<rusqlite::Result<_>>()?;
            let overrides: Vec<ProtocolParamOverrideRow> = conn
                .prepare(
                    "SELECT id, profile_id, protocol, \"values\", fast_open,
                     zero_rtt, disable_mtu_discovery, \"order\"
                     FROM protocol_param_overrides
                     ORDER BY profile_id ASC, \"order\" ASC NULLS LAST, id ASC",
                )?
                .query_map([], map_protocol_override)?
                .collect::<rusqlite::Result<_>>()?;
            let mut kv_stmt =
                conn.prepare("SELECT key, value_json FROM kv_settings ORDER BY key ASC")?;
            let kv_rows = kv_stmt.query_map([], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })?;
            let mut kv_settings = BTreeMap::new();
            for row in kv_rows {
                let (k, v) = row?;
                kv_settings.insert(k, v);
            }
            drop(kv_stmt);

            Ok(DatabaseSnapshot {
                profiles,
                scripts,
                rules,
                disabled_rules,
                proxy_groups,
                icon_sets,
                clash_providers,
                custom_proxies,
                proxy_dialers,
                proxy_chains,
                protocol_param_overrides: overrides,
                kv_settings,
            })
        })
    }

    pub fn delete_clash_provider(&self, id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM clash_providers WHERE id = ?1", params![id])?;
            Ok(())
        })
    }

    pub fn delete_icon_set(&self, id: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM icon_sets WHERE id = ?1", params![id])?;
            Ok(())
        })
    }

    pub fn list_profile_ids(&self) -> Result<Vec<i64>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt =
                conn.prepare("SELECT id FROM profiles ORDER BY \"order\" ASC NULLS LAST, id ASC")?;
            let rows = stmt.query_map([], |r| r.get::<_, i64>(0))?.collect();
            rows
        })
    }

    pub fn list_custom_profile_ids(&self) -> Result<Vec<i64>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id FROM profiles WHERE type = 'custom' ORDER BY \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt.query_map([], |r| r.get::<_, i64>(0))?.collect();
            rows
        })
    }

    pub fn list_script_ids(&self) -> Result<Vec<i64>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt =
                conn.prepare("SELECT id FROM scripts ORDER BY \"order\" ASC NULLS LAST, id ASC")?;
            let rows = stmt.query_map([], |r| r.get::<_, i64>(0))?.collect();
            rows
        })
    }

    pub fn list_all_proxy_chains(&self) -> Result<Vec<ProxyChainRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, profile_id, name, relay_nodes, extra_relay_hops,
                 landing_nodes, strategy, test_url, interval, timeout,
                 max_failed_times, lazy, tolerance, expected_status, \"order\"
                 FROM proxy_chains
                 ORDER BY profile_id ASC, \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt.query_map([], map_proxy_chain)?.collect();
            rows
        })
    }

    pub fn list_all_protocol_param_overrides(
        &self,
    ) -> Result<Vec<ProtocolParamOverrideRow>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, profile_id, protocol, \"values\", fast_open,
                 zero_rtt, disable_mtu_discovery, \"order\"
                 FROM protocol_param_overrides
                 ORDER BY profile_id ASC, \"order\" ASC NULLS LAST, id ASC",
            )?;
            let rows = stmt.query_map([], map_protocol_override)?.collect();
            rows
        })
    }

    pub fn proxy_group_names(
        &self,
        except_profile_id: Option<i64>,
    ) -> Result<Vec<String>, BackendError> {
        self.with_read_conn(|conn| match except_profile_id {
            Some(pid) => {
                let mut stmt =
                    conn.prepare("SELECT DISTINCT name FROM proxy_groups WHERE profile_id != ?1")?;
                let rows = stmt
                    .query_map(params![pid], |r| r.get::<_, String>(0))?
                    .collect();
                rows
            }
            None => {
                let mut stmt = conn.prepare("SELECT DISTINCT name FROM proxy_groups")?;
                let rows = stmt.query_map([], |r| r.get::<_, String>(0))?.collect();
                rows
            }
        })
    }

    pub fn proxy_groups_profile_ids_using(&self, provider: &str) -> Result<Vec<i64>, BackendError> {
        self.with_read_conn(|conn| {
            let mut stmt =
                conn.prepare("SELECT profile_id, use FROM proxy_groups WHERE use IS NOT NULL")?;
            let rows = stmt.query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))?;
            let mut ids = BTreeSet::new();
            for row in rows {
                let (pid, raw) = row?;
                if let Ok(list) = serde_json::from_str::<Vec<String>>(&raw) {
                    if list.iter().any(|item| item == provider) {
                        ids.insert(pid);
                    }
                }
            }
            Ok(ids.into_iter().collect())
        })
    }

    pub fn proxy_dialers_targets_naming(
        &self,
        names: &[String],
    ) -> Result<BTreeMap<i64, Vec<String>>, BackendError> {
        if names.is_empty() {
            return Ok(BTreeMap::new());
        }
        let name_set: BTreeSet<&str> = names.iter().map(String::as_str).collect();
        self.with_read_conn(|conn| {
            let mut stmt = conn.prepare("SELECT DISTINCT profile_id, target FROM proxy_dialers")?;
            let rows = stmt.query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))?;
            let mut grouped: BTreeMap<i64, BTreeSet<String>> = BTreeMap::new();
            for row in rows {
                let (pid, target) = row?;
                if name_set.contains(target.as_str()) {
                    grouped.entry(pid).or_default().insert(target);
                }
            }
            Ok(grouped
                .into_iter()
                .map(|(k, v)| (k, v.into_iter().collect()))
                .collect())
        })
    }

    pub fn reorder_profiles(&self, ids: &[i64]) -> Result<(), BackendError> {
        self.reorder_int_column("profiles", ids)
    }

    pub fn reorder_scripts(&self, ids: &[i64]) -> Result<(), BackendError> {
        self.reorder_int_column("scripts", ids)
    }

    pub fn reorder_clash_providers(&self, ids: &[i64]) -> Result<(), BackendError> {
        self.reorder_int_column("clash_providers", ids)
    }

    pub fn reorder_icon_sets(&self, ids: &[i64]) -> Result<(), BackendError> {
        self.reorder_int_column("icon_sets", ids)
    }

    fn reorder_int_column(&self, table: &str, ids: &[i64]) -> Result<(), BackendError> {
        let sql = format!("UPDATE {table} SET \"order\" = ?1 WHERE id = ?2");
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(&sql)?;
                for (index, id) in ids.iter().enumerate() {
                    stmt.execute(params![index as i64, id])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn upsert_rules_batch(&self, rows: &[RuleRow]) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO rules (
                       id, profile_id, rule_action, content, rule_target,
                       rule_provider, sub_rule, no_resolve, src, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
                     ON CONFLICT(id) DO UPDATE SET
                       profile_id = excluded.profile_id,
                       rule_action = excluded.rule_action,
                       content = excluded.content,
                       rule_target = excluded.rule_target,
                       rule_provider = excluded.rule_provider,
                       sub_rule = excluded.sub_rule,
                       no_resolve = excluded.no_resolve,
                       src = excluded.src,
                       \"order\" = excluded.\"order\"",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.profile_id,
                        row.rule_action,
                        row.content,
                        row.rule_target,
                        row.rule_provider,
                        row.sub_rule,
                        i64::from(row.no_resolve),
                        i64::from(row.src),
                        row.order
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn set_rules_for_profile(
        &self,
        profile_id: Option<i64>,
        rows: &[RuleRow],
    ) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            match profile_id {
                Some(pid) => {
                    tx.execute("DELETE FROM rules WHERE profile_id = ?1", params![pid])?;
                }
                None => {
                    tx.execute("DELETE FROM rules WHERE profile_id IS NULL", [])?;
                }
            }
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO rules (
                       id, profile_id, rule_action, content, rule_target,
                       rule_provider, sub_rule, no_resolve, src, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.profile_id,
                        row.rule_action,
                        row.content,
                        row.rule_target,
                        row.rule_provider,
                        row.sub_rule,
                        i64::from(row.no_resolve),
                        i64::from(row.src),
                        row.order
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn del_rules(&self, ids: &[i64]) -> Result<(), BackendError> {
        self.delete_ids("rules", ids)
    }

    pub fn del_proxy_groups(&self, ids: &[i64]) -> Result<(), BackendError> {
        self.delete_ids("proxy_groups", ids)
    }

    pub fn del_custom_proxies(&self, ids: &[i64]) -> Result<(), BackendError> {
        self.delete_ids("custom_proxies", ids)
    }

    fn delete_ids(&self, table: &str, ids: &[i64]) -> Result<(), BackendError> {
        if ids.is_empty() {
            return Ok(());
        }
        let sql = format!("DELETE FROM {table} WHERE id = ?1");
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(&sql)?;
                for id in ids {
                    stmt.execute(params![id])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn update_rule_orders(
        &self,
        entries: &[(i64, Option<String>)],
    ) -> Result<(), BackendError> {
        self.update_str_orders("rules", entries)
    }

    pub fn update_proxy_group_orders(
        &self,
        entries: &[(i64, Option<String>)],
    ) -> Result<(), BackendError> {
        self.update_str_orders("proxy_groups", entries)
    }

    pub fn update_custom_proxy_orders(
        &self,
        entries: &[(i64, Option<String>)],
    ) -> Result<(), BackendError> {
        self.update_str_orders("custom_proxies", entries)
    }

    fn update_str_orders(
        &self,
        table: &str,
        entries: &[(i64, Option<String>)],
    ) -> Result<(), BackendError> {
        if entries.is_empty() {
            return Ok(());
        }
        let sql = format!("UPDATE {table} SET \"order\" = ?1 WHERE id = ?2");
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(&sql)?;
                for (id, order) in entries {
                    stmt.execute(params![order, id])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn rename_rule_target(&self, old_name: &str, new_name: &str) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "UPDATE rules SET rule_target = ?1 WHERE rule_target = ?2",
                params![new_name, old_name],
            )?;
            Ok(())
        })
    }

    pub fn rename_rule_provider(&self, old_name: &str, new_name: &str) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "UPDATE rules SET rule_provider = ?1 WHERE rule_provider = ?2",
                params![new_name, old_name],
            )?;
            Ok(())
        })
    }

    pub fn rename_proxy_dialer_target(
        &self,
        old_name: &str,
        new_name: &str,
    ) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "UPDATE proxy_dialers SET target = ?1 WHERE target = ?2",
                params![new_name, old_name],
            )?;
            Ok(())
        })
    }

    pub fn rename_proxy_group_use(
        &self,
        old_name: &str,
        new_name: &str,
    ) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            let updates: Vec<(i64, String)> = {
                let mut stmt =
                    tx.prepare("SELECT id, use FROM proxy_groups WHERE use IS NOT NULL")?;
                let rows =
                    stmt.query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))?;
                let mut changed = Vec::new();
                for row in rows {
                    let (id, raw) = row?;
                    let Ok(mut list) = serde_json::from_str::<Vec<String>>(&raw) else {
                        continue;
                    };
                    let mut touched = false;
                    for item in &mut list {
                        if item == old_name {
                            *item = new_name.to_string();
                            touched = true;
                        }
                    }
                    if touched {
                        if let Ok(encoded) = serde_json::to_string(&list) {
                            changed.push((id, encoded));
                        }
                    }
                }
                changed
            };
            {
                let mut stmt = tx.prepare("UPDATE proxy_groups SET use = ?1 WHERE id = ?2")?;
                for (id, encoded) in updates {
                    stmt.execute(params![encoded, id])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn set_proxy_groups_for_profile(
        &self,
        profile_id: i64,
        rows: &[ProxyGroupRow],
    ) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            tx.execute(
                "DELETE FROM proxy_groups WHERE profile_id = ?1",
                params![profile_id],
            )?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO proxy_groups (
                       id, profile_id, name, type, proxies, use, definition, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.profile_id,
                        row.name,
                        row.kind,
                        row.proxies,
                        row.use_providers,
                        row.definition,
                        row.order
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn upsert_custom_proxies_batch(&self, rows: &[CustomProxyRow]) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO custom_proxies (id, definition, \"order\", empty_options)
                     VALUES (?1, ?2, ?3, ?4)
                     ON CONFLICT(id) DO UPDATE SET
                       definition = excluded.definition,
                       \"order\" = excluded.\"order\",
                       empty_options = excluded.empty_options",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.definition,
                        row.order,
                        row.empty_options
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn set_all_custom_proxies(&self, rows: &[CustomProxyRow]) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            tx.execute("DELETE FROM custom_proxies", [])?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO custom_proxies (id, definition, \"order\", empty_options)
                     VALUES (?1, ?2, ?3, ?4)",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.definition,
                        row.order,
                        row.empty_options
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn set_proxy_dialers_for_profile(
        &self,
        profile_id: i64,
        rows: &[ProxyDialerRow],
    ) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            tx.execute(
                "DELETE FROM proxy_dialers WHERE profile_id = ?1",
                params![profile_id],
            )?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO proxy_dialers (profile_id, proxy_id, target)
                     VALUES (?1, ?2, ?3)",
                )?;
                for row in rows {
                    stmt.execute(params![row.profile_id, row.proxy_id, row.target])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn set_proxy_chains_for_profile(
        &self,
        profile_id: i64,
        rows: &[ProxyChainRow],
    ) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            tx.execute(
                "DELETE FROM proxy_chains WHERE profile_id = ?1",
                params![profile_id],
            )?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO proxy_chains (
                       id, profile_id, name, relay_nodes, extra_relay_hops,
                       landing_nodes, strategy, test_url, interval, timeout,
                       max_failed_times, lazy, tolerance, expected_status, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15)",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.profile_id,
                        row.name,
                        row.relay_nodes,
                        row.extra_relay_hops,
                        row.landing_nodes,
                        row.strategy,
                        row.test_url,
                        row.interval,
                        row.timeout,
                        row.max_failed_times,
                        i64::from(row.lazy),
                        row.tolerance,
                        row.expected_status,
                        row.order
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn replace_all_data(
        &self,
        snapshot: &DatabaseSnapshot,
        now_ms: i64,
    ) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            for table in [
                "disabled_rules",
                "proxy_dialers",
                "proxy_chains",
                "protocol_param_overrides",
                "proxy_groups",
                "rules",
                "custom_proxies",
                "clash_providers",
                "icon_sets",
                "scripts",
                "profiles",
                "kv_settings",
            ] {
                tx.execute(&format!("DELETE FROM {table}"), [])?;
            }
            for row in &snapshot.profiles {
                tx.execute(
                    "INSERT INTO profiles (
                       id, type, label, current_group_name, url, age_secret_key,
                       last_update_date, extend_type, script_id, match_target,
                       proxy_fallback_group, auto_update_duration_millis, subscription_info,
                       auto_update, selected_map, unfold_set, \"order\", overrides,
                       proxy_chain_defaults, group_members
                     ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20)",
                    params![
                        row.id,
                        row.kind,
                        row.label,
                        row.current_group_name,
                        row.url,
                        row.age_secret_key,
                        row.last_update_date,
                        row.extend_type,
                        row.script_id,
                        row.match_target,
                        row.proxy_fallback_group,
                        row.auto_update_duration_millis,
                        row.subscription_info,
                        i64::from(row.auto_update),
                        row.selected_map,
                        row.unfold_set,
                        row.order,
                        row.overrides,
                        row.proxy_chain_defaults,
                        row.group_members
                    ],
                )?;
            }
            for row in &snapshot.scripts {
                tx.execute(
                    "INSERT INTO scripts (id, label, last_update_time, url, \"order\")
                     VALUES (?1, ?2, ?3, ?4, ?5)",
                    params![row.id, row.label, row.last_update_time, row.url, row.order],
                )?;
            }
            for row in &snapshot.icon_sets {
                tx.execute(
                    "INSERT INTO icon_sets (id, name, url, icons, last_update_time, \"order\")
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        row.id,
                        row.name,
                        row.url,
                        row.icons,
                        row.last_update_time,
                        row.order
                    ],
                )?;
            }
            for row in &snapshot.clash_providers {
                tx.execute(
                    "INSERT INTO clash_providers (id, kind, label, url, behavior, format, \"order\")
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                    params![
                        row.id,
                        row.kind,
                        row.label,
                        row.url,
                        row.behavior,
                        row.format,
                        row.order
                    ],
                )?;
            }
            for row in &snapshot.custom_proxies {
                tx.execute(
                    "INSERT INTO custom_proxies (id, definition, \"order\", empty_options)
                     VALUES (?1, ?2, ?3, ?4)",
                    params![row.id, row.definition, row.order, row.empty_options],
                )?;
            }
            for row in &snapshot.rules {
                tx.execute(
                    "INSERT INTO rules (
                       id, profile_id, rule_action, content, rule_target,
                       rule_provider, sub_rule, no_resolve, src, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                    params![
                        row.id,
                        row.profile_id,
                        row.rule_action,
                        row.content,
                        row.rule_target,
                        row.rule_provider,
                        row.sub_rule,
                        i64::from(row.no_resolve),
                        i64::from(row.src),
                        row.order
                    ],
                )?;
            }
            for row in &snapshot.disabled_rules {
                tx.execute(
                    "INSERT INTO disabled_rules (profile_id, rule_id) VALUES (?1, ?2)",
                    params![row.profile_id, row.rule_id],
                )?;
            }
            for row in &snapshot.proxy_groups {
                tx.execute(
                    "INSERT INTO proxy_groups (
                       id, profile_id, name, type, proxies, use, definition, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                    params![
                        row.id,
                        row.profile_id,
                        row.name,
                        row.kind,
                        row.proxies,
                        row.use_providers,
                        row.definition,
                        row.order
                    ],
                )?;
            }
            for row in &snapshot.proxy_dialers {
                tx.execute(
                    "INSERT INTO proxy_dialers (profile_id, proxy_id, target)
                     VALUES (?1, ?2, ?3)",
                    params![row.profile_id, row.proxy_id, row.target],
                )?;
            }
            for row in &snapshot.proxy_chains {
                tx.execute(
                    "INSERT INTO proxy_chains (
                       id, profile_id, name, relay_nodes, extra_relay_hops,
                       landing_nodes, strategy, test_url, interval, timeout,
                       max_failed_times, lazy, tolerance, expected_status, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15)",
                    params![
                        row.id,
                        row.profile_id,
                        row.name,
                        row.relay_nodes,
                        row.extra_relay_hops,
                        row.landing_nodes,
                        row.strategy,
                        row.test_url,
                        row.interval,
                        row.timeout,
                        row.max_failed_times,
                        i64::from(row.lazy),
                        row.tolerance,
                        row.expected_status,
                        row.order
                    ],
                )?;
            }
            for row in &snapshot.protocol_param_overrides {
                tx.execute(
                    "INSERT INTO protocol_param_overrides (
                       id, profile_id, protocol, \"values\", fast_open,
                       zero_rtt, disable_mtu_discovery, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                    params![
                        row.id,
                        row.profile_id,
                        row.protocol,
                        row.values,
                        i64::from(row.fast_open),
                        i64::from(row.zero_rtt),
                        i64::from(row.disable_mtu_discovery),
                        row.order
                    ],
                )?;
            }
            for (key, value_json) in &snapshot.kv_settings {
                tx.execute(
                    "INSERT INTO kv_settings (key, value_json, updated_at_ms)
                     VALUES (?1, ?2, ?3)",
                    params![key, value_json, now_ms],
                )?;
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn upsert_profiles_batch(&self, rows: &[ProfileRow]) -> Result<(), BackendError> {
        if rows.is_empty() {
            return Ok(());
        }
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO profiles (
                       id, type, label, current_group_name, url, age_secret_key,
                       last_update_date, extend_type, script_id, match_target,
                       proxy_fallback_group, auto_update_duration_millis, subscription_info,
                       auto_update, selected_map, unfold_set, \"order\", overrides,
                       proxy_chain_defaults, group_members
                     ) VALUES (
                       ?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20
                     ) ON CONFLICT(id) DO UPDATE SET
                       type = excluded.type,
                       label = excluded.label,
                       current_group_name = excluded.current_group_name,
                       url = excluded.url,
                       age_secret_key = excluded.age_secret_key,
                       last_update_date = excluded.last_update_date,
                       extend_type = excluded.extend_type,
                       script_id = excluded.script_id,
                       match_target = excluded.match_target,
                       proxy_fallback_group = excluded.proxy_fallback_group,
                       auto_update_duration_millis = excluded.auto_update_duration_millis,
                       subscription_info = excluded.subscription_info,
                       auto_update = excluded.auto_update,
                       selected_map = excluded.selected_map,
                       unfold_set = excluded.unfold_set,
                       \"order\" = excluded.\"order\",
                       overrides = excluded.overrides,
                       proxy_chain_defaults = excluded.proxy_chain_defaults,
                       group_members = excluded.group_members",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.kind,
                        row.label,
                        row.current_group_name,
                        row.url,
                        row.age_secret_key,
                        row.last_update_date,
                        row.extend_type,
                        row.script_id,
                        row.match_target,
                        row.proxy_fallback_group,
                        row.auto_update_duration_millis,
                        row.subscription_info,
                        i64::from(row.auto_update),
                        row.selected_map,
                        row.unfold_set,
                        row.order,
                        row.overrides,
                        row.proxy_chain_defaults,
                        row.group_members
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn set_all_profiles(&self, rows: &[ProfileRow]) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            let keep: BTreeSet<i64> = rows.iter().map(|r| r.id).collect();
            let existing: Vec<i64> = {
                let mut stmt = tx.prepare("SELECT id FROM profiles")?;
                let iter = stmt.query_map([], |r| r.get::<_, i64>(0))?;
                let mut ids = Vec::new();
                for item in iter {
                    ids.push(item?);
                }
                ids
            };
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO profiles (
                       id, type, label, current_group_name, url, age_secret_key,
                       last_update_date, extend_type, script_id, match_target,
                       proxy_fallback_group, auto_update_duration_millis, subscription_info,
                       auto_update, selected_map, unfold_set, \"order\", overrides,
                       proxy_chain_defaults, group_members
                     ) VALUES (
                       ?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20
                     ) ON CONFLICT(id) DO UPDATE SET
                       type = excluded.type,
                       label = excluded.label,
                       current_group_name = excluded.current_group_name,
                       url = excluded.url,
                       age_secret_key = excluded.age_secret_key,
                       last_update_date = excluded.last_update_date,
                       extend_type = excluded.extend_type,
                       script_id = excluded.script_id,
                       match_target = excluded.match_target,
                       proxy_fallback_group = excluded.proxy_fallback_group,
                       auto_update_duration_millis = excluded.auto_update_duration_millis,
                       subscription_info = excluded.subscription_info,
                       auto_update = excluded.auto_update,
                       selected_map = excluded.selected_map,
                       unfold_set = excluded.unfold_set,
                       \"order\" = excluded.\"order\",
                       overrides = excluded.overrides,
                       proxy_chain_defaults = excluded.proxy_chain_defaults,
                       group_members = excluded.group_members",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.kind,
                        row.label,
                        row.current_group_name,
                        row.url,
                        row.age_secret_key,
                        row.last_update_date,
                        row.extend_type,
                        row.script_id,
                        row.match_target,
                        row.proxy_fallback_group,
                        row.auto_update_duration_millis,
                        row.subscription_info,
                        i64::from(row.auto_update),
                        row.selected_map,
                        row.unfold_set,
                        row.order,
                        row.overrides,
                        row.proxy_chain_defaults,
                        row.group_members
                    ])?;
                }
            }
            for id in existing {
                if !keep.contains(&id) {
                    tx.execute("DELETE FROM profiles WHERE id = ?1", params![id])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn upsert_scripts_batch(&self, rows: &[ScriptRow]) -> Result<(), BackendError> {
        if rows.is_empty() {
            return Ok(());
        }
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO scripts (id, label, last_update_time, url, \"order\")
                     VALUES (?1, ?2, ?3, ?4, ?5)
                     ON CONFLICT(id) DO UPDATE SET
                       label = excluded.label,
                       last_update_time = excluded.last_update_time,
                       url = excluded.url,
                       \"order\" = excluded.\"order\"",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.label,
                        row.last_update_time,
                        row.url,
                        row.order
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn upsert_clash_providers_batch(
        &self,
        rows: &[ClashProviderRow],
    ) -> Result<(), BackendError> {
        if rows.is_empty() {
            return Ok(());
        }
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO clash_providers (id, kind, label, url, behavior, format, \"order\")
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
                     ON CONFLICT(id) DO UPDATE SET
                       kind = excluded.kind,
                       label = excluded.label,
                       url = excluded.url,
                       behavior = excluded.behavior,
                       format = excluded.format,
                       \"order\" = excluded.\"order\"",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.kind,
                        row.label,
                        row.url,
                        row.behavior,
                        row.format,
                        row.order
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn upsert_icon_sets_batch(&self, rows: &[IconSetRow]) -> Result<(), BackendError> {
        if rows.is_empty() {
            return Ok(());
        }
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO icon_sets (id, name, url, icons, last_update_time, \"order\")
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                     ON CONFLICT(id) DO UPDATE SET
                       name = excluded.name,
                       url = excluded.url,
                       icons = excluded.icons,
                       last_update_time = excluded.last_update_time,
                       \"order\" = excluded.\"order\"",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.name,
                        row.url,
                        row.icons,
                        row.last_update_time,
                        row.order
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn upsert_proxy_groups_batch(&self, rows: &[ProxyGroupRow]) -> Result<(), BackendError> {
        if rows.is_empty() {
            return Ok(());
        }
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO proxy_groups (
                       id, profile_id, name, type, proxies, use, definition, \"order\"
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                     ON CONFLICT(id) DO UPDATE SET
                       profile_id = excluded.profile_id,
                       name = excluded.name,
                       type = excluded.type,
                       proxies = excluded.proxies,
                       use = excluded.use,
                       definition = excluded.definition,
                       \"order\" = excluded.\"order\"",
                )?;
                for row in rows {
                    stmt.execute(params![
                        row.id,
                        row.profile_id,
                        row.name,
                        row.kind,
                        row.proxies,
                        row.use_providers,
                        row.definition,
                        row.order
                    ])?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn seen_processes_replace_all_with_suppressed(
        &self,
        items: &[SeenProcessRow],
        max_entries: i64,
        suppressed_key: &str,
        suppressed_json: Option<&str>,
        now_ms: i64,
    ) -> Result<(), BackendError> {
        let cap = if max_entries <= 0 {
            SEEN_PROCESSES_MAX_ENTRIES
        } else {
            max_entries
        };
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            tx.execute("DELETE FROM seen_processes", [])?;
            {
                let mut stmt = tx.prepare(
                    "INSERT INTO seen_processes (process_key, payload_json, last_seen_ms)
                     VALUES (?1, ?2, ?3)
                     ON CONFLICT(process_key) DO UPDATE SET
                       payload_json = excluded.payload_json,
                       last_seen_ms = excluded.last_seen_ms",
                )?;
                for item in items.iter().take(cap as usize) {
                    stmt.execute(params![
                        item.process_key,
                        item.payload_json,
                        item.last_seen_ms
                    ])?;
                }
            }
            match suppressed_json {
                Some(value) => {
                    tx.execute(
                        "INSERT INTO kv_settings (key, value_json, updated_at_ms)
                         VALUES (?1, ?2, ?3)
                         ON CONFLICT(key) DO UPDATE SET
                           value_json = excluded.value_json,
                           updated_at_ms = excluded.updated_at_ms",
                        params![suppressed_key, value, now_ms],
                    )?;
                }
                None => {
                    tx.execute(
                        "DELETE FROM kv_settings WHERE key = ?1",
                        params![suppressed_key],
                    )?;
                }
            }
            tx.commit()?;
            Ok(())
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_profile(id: i64, label: &str) -> ProfileRow {
        ProfileRow {
            id,
            kind: "url".into(),
            label: label.into(),
            current_group_name: None,
            url: "https://example.com/sub".into(),
            age_secret_key: None,
            last_update_date: None,
            extend_type: "standard".into(),
            script_id: None,
            match_target: None,
            proxy_fallback_group: None,
            auto_update_duration_millis: 0,
            subscription_info: None,
            auto_update: false,
            selected_map: "{}".into(),
            unfold_set: "[]".into(),
            order: Some(0),
            overrides: None,
            proxy_chain_defaults: None,
            group_members: None,
        }
    }

    #[test]
    fn roundtrips_entities_and_cascades_profile_delete() {
        let db = AppDatabase::open_in_memory().unwrap();
        db.upsert_profile(&sample_profile(1, "Main")).unwrap();
        db.upsert_rule(&RuleRow {
            id: 10,
            profile_id: Some(1),
            rule_action: "DOMAIN".into(),
            content: Some("example.com".into()),
            rule_target: Some("DIRECT".into()),
            rule_provider: None,
            sub_rule: None,
            no_resolve: false,
            src: false,
            order: Some("a0".into()),
        })
        .unwrap();
        db.upsert_rule(&RuleRow {
            id: 20,
            profile_id: None,
            rule_action: "MATCH".into(),
            content: None,
            rule_target: Some("DIRECT".into()),
            rule_provider: None,
            sub_rule: None,
            no_resolve: false,
            src: false,
            order: Some("a1".into()),
        })
        .unwrap();
        let added = db.list_added_rules(1).unwrap();
        assert_eq!(added.len(), 2);
        assert_eq!(added[0].id, 10);
        assert_eq!(added[1].id, 20);

        db.set_rule_disabled(1, 20, true).unwrap();
        assert_eq!(db.list_added_rules(1).unwrap().len(), 1);
        assert!(db.list_disabled_rule_ids(1).unwrap().contains(&20));

        db.delete_profile(1).unwrap();
        assert!(db.list_rules(Some(1)).unwrap().is_empty());
        assert!(db.list_disabled_rule_ids(1).unwrap().is_empty());
        assert_eq!(db.list_rules(None).unwrap().len(), 1);
    }

    #[test]
    fn caps_seen_processes_by_last_seen_lru() {
        let db = AppDatabase::open_in_memory().unwrap();
        let batch = vec![
            SeenProcessRow {
                process_key: "a".into(),
                payload_json: "{}".into(),
                last_seen_ms: 10,
            },
            SeenProcessRow {
                process_key: "b".into(),
                payload_json: "{}".into(),
                last_seen_ms: 20,
            },
            SeenProcessRow {
                process_key: "c".into(),
                payload_json: "{}".into(),
                last_seen_ms: 30,
            },
        ];
        db.seen_processes_upsert_batch(&batch, 2).unwrap();
        let all = db.seen_processes_list_all().unwrap();
        assert_eq!(all.len(), 2);
        assert_eq!(all[0].process_key, "c");
        assert_eq!(all[1].process_key, "b");
    }

    #[test]
    fn set_all_profiles_and_seen_processes_suppressed_are_atomic() {
        let db = AppDatabase::open_in_memory().unwrap();
        db.upsert_profiles_batch(&[sample_profile(1, "One"), sample_profile(2, "Two")])
            .unwrap();
        db.set_all_profiles(&[sample_profile(2, "Two Updated"), sample_profile(3, "Three")])
            .unwrap();
        let profiles = db.list_profiles().unwrap();
        let ids: Vec<i64> = profiles.iter().map(|p| p.id).collect();
        assert_eq!(ids, vec![2, 3]);
        assert_eq!(profiles[0].label, "Two Updated");

        db.seen_processes_replace_all_with_suppressed(
            &[SeenProcessRow {
                process_key: "app".into(),
                payload_json: "{}".into(),
                last_seen_ms: 42,
            }],
            10,
            "seen_processes_suppressed",
            Some(r#"{"cycleStartMillis":1,"totals":{"app":5}}"#),
            100,
        )
        .unwrap();
        assert_eq!(db.seen_processes_list_all().unwrap().len(), 1);
        assert!(db.kv_get("seen_processes_suppressed").unwrap().is_some());

        db.seen_processes_replace_all_with_suppressed(
            &[],
            10,
            "seen_processes_suppressed",
            None,
            101,
        )
        .unwrap();
        assert!(db.seen_processes_list_all().unwrap().is_empty());
        assert_eq!(db.kv_get("seen_processes_suppressed").unwrap(), None);
    }
}
