use fc_db::{
    read_backup_zip, read_sqlite_user_version, shake_orphan_files, write_backup_zip, write_center,
    AppDatabase, AutoUpdateRecord, ClashProviderRow, CustomProxyRow, DatabaseSnapshot, IconSetRow,
    ProfileRow, ProtocolParamOverrideRow, ProxyChainRow, ProxyDialerRow, ProxyGroupRow, RuleRow,
    ScriptRow, SeenProcessRow, ShakeOrphanFilesRequest, SCHEMA_VERSION,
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

    pub fn close(&self) -> Result<(), String> {
        self.db.close().map_err(|e| e.message)
    }

    #[frb(sync)]
    pub fn kv_get(&self, key: String) -> Result<Option<String>, String> {
        self.db.kv_get(&key).map_err(|e| e.message)
    }

    pub fn kv_set(&self, key: String, value_json: String, now_ms: i64) -> Result<(), String> {
        self.db
            .kv_set(&key, &value_json, now_ms)
            .map_err(|e| e.message)
    }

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

    pub fn auto_update_put_json(&self, record_json: String) -> Result<(), String> {
        let rec: AutoUpdateRecord =
            serde_json::from_str(&record_json).map_err(|e| e.to_string())?;
        self.db.auto_update_put(&rec).map_err(|e| e.message)
    }

    pub fn auto_update_remove(&self, entry_key: String) -> Result<(), String> {
        self.db
            .auto_update_remove(&entry_key)
            .map_err(|e| e.message)
    }

    pub fn icon_record_get(&self, url: String, now_ms: i64) -> Result<Option<i64>, String> {
        self.db.icon_record_get(&url, now_ms).map_err(|e| e.message)
    }

    pub fn icon_record_delete(&self, url: String) -> Result<(), String> {
        self.db.icon_record_delete(&url).map_err(|e| e.message)
    }

    #[frb(sync)]
    pub fn icon_record_query_json(&self, query: String) -> Result<String, String> {
        let rows = self.db.icon_record_query(&query).map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn list_all_proxy_chains_json(&self) -> Result<String, String> {
        let rows = self.db.list_all_proxy_chains().map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn list_all_protocol_param_overrides_json(&self) -> Result<String, String> {
        let rows = self
            .db
            .list_all_protocol_param_overrides()
            .map_err(|e| e.message)?;
        serde_json::to_string(&rows).map_err(|e| e.to_string())
    }

    pub fn proxy_group_names(&self, except_profile_id: Option<i64>) -> Result<Vec<String>, String> {
        self.db
            .proxy_group_names(except_profile_id)
            .map_err(|e| e.message)
    }

    pub fn proxy_groups_profile_ids_using(&self, provider: String) -> Result<Vec<i64>, String> {
        self.db
            .proxy_groups_profile_ids_using(&provider)
            .map_err(|e| e.message)
    }

    pub fn proxy_dialers_targets_naming_json(&self, names: Vec<String>) -> Result<String, String> {
        let map = self
            .db
            .proxy_dialers_targets_naming(&names)
            .map_err(|e| e.message)?;
        serde_json::to_string(&map).map_err(|e| e.to_string())
    }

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

    pub fn seen_processes_replace_all_json(
        &self,
        items_json: String,
        max_entries: i64,
    ) -> Result<(), String> {
        let items: Vec<SeenProcessRow> =
            serde_json::from_str(&items_json).map_err(|e| e.to_string())?;
        self.db
            .seen_processes_replace_all(&items, max_entries)
            .map_err(|e| e.message)
    }

    pub fn export_snapshot_json(&self) -> Result<String, String> {
        let snap = self.db.export_snapshot().map_err(|e| e.message)?;
        serde_json::to_string(&snap).map_err(|e| e.to_string())
    }

    pub fn kv_clear_prefix(&self, prefix: String) -> Result<(), String> {
        self.db.kv_clear_prefix(&prefix).map_err(|e| e.message)
    }

    pub fn clear_all_tables(&self) -> Result<(), String> {
        self.db.clear_all_tables().map_err(|e| e.message)
    }

    pub fn replace_all_data_json(&self, snapshot_json: String, now_ms: i64) -> Result<(), String> {
        let snap: DatabaseSnapshot =
            serde_json::from_str(&snapshot_json).map_err(|e| e.to_string())?;
        self.db
            .replace_all_data(&snap, now_ms)
            .map_err(|e| e.message)
    }

    pub fn write_backup_zip_file(
        &self,
        archive_path: String,
        config_json: String,
        home_dir: String,
        entries: Vec<String>,
    ) -> Result<(), String> {
        write_backup_zip(
            &self.db,
            Path::new(&archive_path),
            &config_json,
            Path::new(&home_dir),
            &entries,
        )
        .map_err(|e| e.to_string())
    }

    pub fn delete_clash_provider(&self, id: i64) -> Result<(), String> {
        self.db.delete_clash_provider(id).map_err(|e| e.message)
    }

    pub fn delete_icon_set(&self, id: i64) -> Result<(), String> {
        self.db.delete_icon_set(id).map_err(|e| e.message)
    }

    pub fn list_profile_ids(&self) -> Result<Vec<i64>, String> {
        self.db.list_profile_ids().map_err(|e| e.message)
    }

    pub fn list_custom_profile_ids(&self) -> Result<Vec<i64>, String> {
        self.db.list_custom_profile_ids().map_err(|e| e.message)
    }

    pub fn list_script_ids(&self) -> Result<Vec<i64>, String> {
        self.db.list_script_ids().map_err(|e| e.message)
    }

    pub fn list_disabled_rule_ids(&self, profile_id: i64) -> Result<Vec<i64>, String> {
        let ids = self
            .db
            .list_disabled_rule_ids(profile_id)
            .map_err(|e| e.message)?;
        Ok(ids.into_iter().collect())
    }

    pub fn reorder_profiles(&self, ids: Vec<i64>) -> Result<(), String> {
        self.db.reorder_profiles(&ids).map_err(|e| e.message)
    }

    pub fn reorder_scripts(&self, ids: Vec<i64>) -> Result<(), String> {
        self.db.reorder_scripts(&ids).map_err(|e| e.message)
    }

    pub fn reorder_clash_providers(&self, ids: Vec<i64>) -> Result<(), String> {
        self.db.reorder_clash_providers(&ids).map_err(|e| e.message)
    }

    pub fn reorder_icon_sets(&self, ids: Vec<i64>) -> Result<(), String> {
        self.db.reorder_icon_sets(&ids).map_err(|e| e.message)
    }

    pub fn upsert_rules_batch_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<RuleRow> = serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db.upsert_rules_batch(&rows).map_err(|e| e.message)
    }

    pub fn set_rules_for_profile_json(
        &self,
        profile_id: Option<i64>,
        rows_json: String,
    ) -> Result<(), String> {
        let rows: Vec<RuleRow> = serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db
            .set_rules_for_profile(profile_id, &rows)
            .map_err(|e| e.message)
    }

    pub fn del_rules(&self, ids: Vec<i64>) -> Result<(), String> {
        self.db.del_rules(&ids).map_err(|e| e.message)
    }

    pub fn update_rule_orders_json(&self, entries_json: String) -> Result<(), String> {
        let entries: Vec<(i64, Option<String>)> =
            serde_json::from_str(&entries_json).map_err(|e| e.to_string())?;
        self.db.update_rule_orders(&entries).map_err(|e| e.message)
    }

    pub fn rename_rule_target(&self, old_name: String, new_name: String) -> Result<(), String> {
        self.db
            .rename_rule_target(&old_name, &new_name)
            .map_err(|e| e.message)
    }

    pub fn rename_rule_provider(&self, old_name: String, new_name: String) -> Result<(), String> {
        self.db
            .rename_rule_provider(&old_name, &new_name)
            .map_err(|e| e.message)
    }

    pub fn set_proxy_groups_for_profile_json(
        &self,
        profile_id: i64,
        rows_json: String,
    ) -> Result<(), String> {
        let rows: Vec<ProxyGroupRow> =
            serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db
            .set_proxy_groups_for_profile(profile_id, &rows)
            .map_err(|e| e.message)
    }

    pub fn del_proxy_groups(&self, ids: Vec<i64>) -> Result<(), String> {
        self.db.del_proxy_groups(&ids).map_err(|e| e.message)
    }

    pub fn update_proxy_group_orders_json(&self, entries_json: String) -> Result<(), String> {
        let entries: Vec<(i64, Option<String>)> =
            serde_json::from_str(&entries_json).map_err(|e| e.to_string())?;
        self.db
            .update_proxy_group_orders(&entries)
            .map_err(|e| e.message)
    }

    pub fn rename_proxy_group_use(&self, old_name: String, new_name: String) -> Result<(), String> {
        self.db
            .rename_proxy_group_use(&old_name, &new_name)
            .map_err(|e| e.message)
    }

    pub fn upsert_custom_proxies_batch_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<CustomProxyRow> =
            serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db
            .upsert_custom_proxies_batch(&rows)
            .map_err(|e| e.message)
    }

    pub fn set_all_custom_proxies_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<CustomProxyRow> =
            serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db.set_all_custom_proxies(&rows).map_err(|e| e.message)
    }

    pub fn del_custom_proxies(&self, ids: Vec<i64>) -> Result<(), String> {
        self.db.del_custom_proxies(&ids).map_err(|e| e.message)
    }

    pub fn update_custom_proxy_orders_json(&self, entries_json: String) -> Result<(), String> {
        let entries: Vec<(i64, Option<String>)> =
            serde_json::from_str(&entries_json).map_err(|e| e.to_string())?;
        self.db
            .update_custom_proxy_orders(&entries)
            .map_err(|e| e.message)
    }

    pub fn set_proxy_dialers_for_profile_json(
        &self,
        profile_id: i64,
        rows_json: String,
    ) -> Result<(), String> {
        let rows: Vec<ProxyDialerRow> =
            serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db
            .set_proxy_dialers_for_profile(profile_id, &rows)
            .map_err(|e| e.message)
    }

    pub fn rename_proxy_dialer_target(
        &self,
        old_name: String,
        new_name: String,
    ) -> Result<(), String> {
        self.db
            .rename_proxy_dialer_target(&old_name, &new_name)
            .map_err(|e| e.message)
    }

    pub fn set_proxy_chains_for_profile_json(
        &self,
        profile_id: i64,
        rows_json: String,
    ) -> Result<(), String> {
        let rows: Vec<ProxyChainRow> =
            serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db
            .set_proxy_chains_for_profile(profile_id, &rows)
            .map_err(|e| e.message)
    }

    pub fn upsert_profiles_batch_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<ProfileRow> = serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db.upsert_profiles_batch(&rows).map_err(|e| e.message)
    }

    pub fn set_all_profiles_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<ProfileRow> = serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db.set_all_profiles(&rows).map_err(|e| e.message)
    }

    pub fn upsert_scripts_batch_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<ScriptRow> = serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db.upsert_scripts_batch(&rows).map_err(|e| e.message)
    }

    pub fn upsert_clash_providers_batch_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<ClashProviderRow> =
            serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db
            .upsert_clash_providers_batch(&rows)
            .map_err(|e| e.message)
    }

    pub fn upsert_icon_sets_batch_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<IconSetRow> = serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db.upsert_icon_sets_batch(&rows).map_err(|e| e.message)
    }

    pub fn upsert_proxy_groups_batch_json(&self, rows_json: String) -> Result<(), String> {
        let rows: Vec<ProxyGroupRow> =
            serde_json::from_str(&rows_json).map_err(|e| e.to_string())?;
        self.db
            .upsert_proxy_groups_batch(&rows)
            .map_err(|e| e.message)
    }

    pub fn seen_processes_replace_all_with_suppressed_json(
        &self,
        items_json: String,
        max_entries: i64,
        suppressed_key: String,
        suppressed_json: Option<String>,
        now_ms: i64,
    ) -> Result<(), String> {
        let items: Vec<SeenProcessRow> =
            serde_json::from_str(&items_json).map_err(|e| e.to_string())?;
        self.db
            .seen_processes_replace_all_with_suppressed(
                &items,
                max_entries,
                &suppressed_key,
                suppressed_json.as_deref(),
                now_ms,
            )
            .map_err(|e| e.message)
    }
}

#[frb]
pub fn read_backup_zip_json(archive_path: String, staging_dir: String) -> Result<String, String> {
    let payload = read_backup_zip(Path::new(&archive_path), Path::new(&staging_dir))
        .map_err(|e| e.to_string())?;
    serde_json::to_string(&payload).map_err(|e| e.to_string())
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

#[frb]
pub fn disk_write_bytes_atomic(path: String, bytes: Vec<u8>) -> Result<(), String> {
    write_center::write_bytes_atomic(Path::new(&path), &bytes).map_err(|e| e.message)
}

#[frb]
pub fn disk_write_text_atomic(path: String, content: String) -> Result<(), String> {
    write_center::write_text_atomic(Path::new(&path), &content).map_err(|e| e.message)
}

#[frb]
pub fn disk_write_text_if_absent(path: String, content: String) -> Result<bool, String> {
    write_center::write_text_if_absent(Path::new(&path), &content).map_err(|e| e.message)
}

#[frb]
pub fn disk_write_text_atomic_with_temp(
    path: String,
    temp_path: String,
    content: String,
) -> Result<(), String> {
    write_center::write_text_atomic_with_temp(Path::new(&path), Path::new(&temp_path), &content)
        .map_err(|e| e.message)
}

#[frb]
pub fn disk_copy_file(
    src: String,
    dst: String,
    create_empty_if_missing: bool,
) -> Result<(), String> {
    write_center::copy_file_atomic(Path::new(&src), Path::new(&dst), create_empty_if_missing)
        .map_err(|e| e.message)
}

#[frb]
pub fn disk_delete_path(path: String, recursive: bool) -> Result<(), String> {
    write_center::delete_path(Path::new(&path), recursive).map_err(|e| e.message)
}

#[frb]
pub fn disk_ensure_dir(path: String) -> Result<(), String> {
    write_center::ensure_dir(Path::new(&path)).map_err(|e| e.message)
}

#[frb]
pub fn disk_rename_file(src: String, dst: String) -> Result<(), String> {
    write_center::rename_file(Path::new(&src), Path::new(&dst)).map_err(|e| e.message)
}

#[frb]
pub fn disk_flush_writes() -> Result<(), String> {
    write_center::flush();
    Ok(())
}
