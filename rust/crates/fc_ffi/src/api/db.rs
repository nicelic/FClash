use fc_db::{
    read_sqlite_user_version, shake_orphan_files, AppDatabase, AutoUpdateRecord, ClashProviderRow,
    CustomProxyRow, IconSetRow, ProfileRow, ProtocolParamOverrideRow, ProxyChainRow, ProxyGroupRow,
    RuleRow, ScriptRow, SeenProcessRow, ShakeOrphanFilesRequest, SCHEMA_VERSION,
};
use flutter_rust_bridge::frb;
use std::path::Path;

#[frb(opaque)]
pub struct AppDbBridge {
    db: AppDatabase,
}

impl AppDbBridge {
    #[frb(sync)]
    pub fn open(path: String) -> Result<Self, String> {
        let db = AppDatabase::open(Path::new(&path)).map_err(|e| e.message)?;
        Ok(Self { db })
    }

    #[frb(sync)]
    pub fn open_in_memory() -> Result<Self, String> {
        let db = AppDatabase::open_in_memory().map_err(|e| e.message)?;
        Ok(Self { db })
    }

    #[frb(sync)]
    pub fn schema_version(&self) -> i32 {
        self.db.schema_version()
    }

    #[frb(sync)]
    pub fn kv_get(&self, key: String) -> Result<Option<String>, String> {
        self.db.kv_get(&key).map_err(|e| e.message)
    }

    #[frb(sync)]
    pub fn kv_set(&self, key: String, value_json: String, now_ms: i64) -> Result<(), String> {
        self.db
            .kv_set(&key, &value_json, now_ms)
            .map_err(|e| e.message)
    }

    #[frb(sync)]
    pub fn kv_remove(&self, key: String) -> Result<(), String> {
        self.db.kv_remove(&key).map_err(|e| e.message)
    }

    #[frb(sync)]
    pub fn kv_get_all_json(&self) -> Result<String, String> {
        let map = self.db.kv_get_all().map_err(|e| e.message)?;
        serde_json::to_string(&map).map_err(|e| e.to_string())
    }

    #[frb(sync)]
    pub fn auto_update_get_json(&self, entry_key: String) -> Result<Option<String>, String> {
        let rec = self.db.auto_update_get(&entry_key).map_err(|e| e.message)?;
        match rec {
            Some(r) => serde_json::to_string(&r)
                .map(Some)
                .map_err(|e| e.to_string()),
            None => Ok(None),
        }
    }

    #[frb(sync)]
    pub fn auto_update_put_json(&self, record_json: String) -> Result<(), String> {
        let rec: AutoUpdateRecord =
            serde_json::from_str(&record_json).map_err(|e| e.to_string())?;
        self.db.auto_update_put(&rec).map_err(|e| e.message)
    }

    #[frb(sync)]
    pub fn auto_update_remove(&self, entry_key: String) -> Result<(), String> {
        self.db
            .auto_update_remove(&entry_key)
            .map_err(|e| e.message)
    }

    #[frb(sync)]
    pub fn icon_record_put(
        &self,
        url: String,
        now_ms: i64,
        max_capacity: i64,
    ) -> Result<(), String> {
        self.db
            .icon_record_put(&url, now_ms, max_capacity)
            .map_err(|e| e.message)
    }

    pub fn list_profiles_json(&self) -> Result<String, String> {
        let rows = self.db.list_profiles().map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_profile_json(&self, row_json: String) -> Result<(), String> {
        let row: ProfileRow = serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db.upsert_profile(&row).map_err(|e| e.message)
    }

    pub fn delete_profile(&self, id: i64) -> Result<(), String> {
        self.db.delete_profile(id).map_err(|e| e.message)
    }

    pub fn list_scripts_json(&self) -> Result<String, String> {
        let rows = self.db.list_scripts().map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_script_json(&self, row_json: String) -> Result<(), String> {
        let row: ScriptRow = serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db.upsert_script(&row).map_err(|e| e.message)
    }

    pub fn delete_script(&self, id: i64) -> Result<(), String> {
        self.db.delete_script(id).map_err(|e| e.message)
    }

    pub fn list_rules_json(&self, profile_id: Option<i64>) -> Result<String, String> {
        let rows = self.db.list_rules(profile_id).map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn list_added_rules_json(&self, profile_id: i64) -> Result<String, String> {
        let rows = self
            .db
            .list_added_rules(profile_id)
            .map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_rule_json(&self, row_json: String) -> Result<(), String> {
        let row: RuleRow = serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db.upsert_rule(&row).map_err(|e| e.message)
    }

    pub fn delete_rule(&self, rule_id: i64) -> Result<(), String> {
        self.db.delete_rule(rule_id).map_err(|e| e.message)
    }

    pub fn set_rule_disabled(
        &self,
        profile_id: i64,
        rule_id: i64,
        disabled: bool,
    ) -> Result<(), String> {
        self.db
            .set_rule_disabled(profile_id, rule_id, disabled)
            .map_err(|e| e.message)
    }

    pub fn list_proxy_groups_json(&self, profile_id: i64) -> Result<String, String> {
        let rows = self
            .db
            .list_proxy_groups(profile_id)
            .map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_proxy_group_json(&self, row_json: String) -> Result<(), String> {
        let row: ProxyGroupRow = serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db.upsert_proxy_group(&row).map_err(|e| e.message)
    }

    pub fn delete_proxy_group(&self, id: i64) -> Result<(), String> {
        self.db.delete_proxy_group(id).map_err(|e| e.message)
    }

    pub fn list_clash_providers_json(&self) -> Result<String, String> {
        let rows = self.db.list_clash_providers().map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_clash_provider_json(&self, row_json: String) -> Result<(), String> {
        let row: ClashProviderRow = serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db.upsert_clash_provider(&row).map_err(|e| e.message)
    }

    pub fn list_custom_proxies_json(&self) -> Result<String, String> {
        let rows = self.db.list_custom_proxies().map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_custom_proxy_json(&self, row_json: String) -> Result<(), String> {
        let row: CustomProxyRow = serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db.upsert_custom_proxy(&row).map_err(|e| e.message)
    }

    pub fn delete_custom_proxy(&self, id: i64) -> Result<(), String> {
        self.db.delete_custom_proxy(id).map_err(|e| e.message)
    }

    pub fn list_proxy_dialers_json(&self, profile_id: i64) -> Result<String, String> {
        let rows = self
            .db
            .list_proxy_dialers(profile_id)
            .map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn set_proxy_dialer(
        &self,
        profile_id: i64,
        proxy_id: i64,
        target: Option<String>,
    ) -> Result<(), String> {
        self.db
            .set_proxy_dialer(profile_id, proxy_id, target.as_deref())
            .map_err(|e| e.message)
    }

    pub fn list_proxy_chains_json(&self, profile_id: i64) -> Result<String, String> {
        let rows = self
            .db
            .list_proxy_chains(profile_id)
            .map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_proxy_chain_json(&self, row_json: String) -> Result<(), String> {
        let row: ProxyChainRow = serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db.upsert_proxy_chain(&row).map_err(|e| e.message)
    }

    pub fn delete_proxy_chain(&self, id: i64) -> Result<(), String> {
        self.db.delete_proxy_chain(id).map_err(|e| e.message)
    }

    pub fn list_protocol_param_overrides_json(&self, profile_id: i64) -> Result<String, String> {
        let rows = self
            .db
            .list_protocol_param_overrides(profile_id)
            .map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_protocol_param_override_json(&self, row_json: String) -> Result<(), String> {
        let row: ProtocolParamOverrideRow =
            serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db
            .upsert_protocol_param_override(&row)
            .map_err(|e| e.message)
    }

    pub fn delete_protocol_param_override(&self, id: i64) -> Result<(), String> {
        self.db
            .delete_protocol_param_override(id)
            .map_err(|e| e.message)
    }

    pub fn list_icon_sets_json(&self) -> Result<String, String> {
        let rows = self.db.list_icon_sets().map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn upsert_icon_set_json(&self, row_json: String) -> Result<(), String> {
        let row: IconSetRow = serde_json::from_str(&row_json).map_err(|e| e.to_string())?;
        self.db.upsert_icon_set(&row).map_err(|e| e.message)
    }

    pub fn seen_processes_upsert_batch_json(
        &self,
        items_json: String,
        max_entries: i64,
    ) -> Result<(), String> {
        let items: Vec<SeenProcessRow> =
            serde_json::from_str(&items_json).map_err(|e| e.to_string())?;
        self.db
            .seen_processes_upsert_batch(&items, max_entries)
            .map_err(|e| e.message)
    }

    pub fn seen_processes_list_all_json(&self) -> Result<String, String> {
        let rows = self.db.seen_processes_list_all().map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn export_snapshot_json(&self) -> Result<String, String> {
        let snap = self.db.export_snapshot().map_err(|e| e.message)?;
        serde_json::to_string(&snap).map_err(|e| e.to_string())
    }
}

#[frb(sync)]
pub fn db_schema_version_sync() -> i32 {
    SCHEMA_VERSION
}

#[frb(sync)]
pub fn read_sqlite_user_version_bytes_sync(header: Vec<u8>) -> Option<i32> {
    read_sqlite_user_version(&header)
}

#[frb]
pub fn shake_orphan_files_json(request_json: String) -> Result<Vec<String>, String> {
    let req: ShakeOrphanFilesRequest =
        serde_json::from_str(&request_json).map_err(|e| e.to_string())?;
    Ok(shake_orphan_files(&req))
}
