use fc_types::BackendError;
use rusqlite::Connection;

pub const SCHEMA_VERSION: i32 = 1;

pub const INIT_PRAGMAS_SQL: &str = "\
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA busy_timeout = 5000;
";

pub const FRESH_SCHEMA_V1_SQL: &str = "\
CREATE TABLE IF NOT EXISTS profiles (
    id INTEGER PRIMARY KEY,
    type TEXT NOT NULL,
    label TEXT NOT NULL,
    current_group_name TEXT,
    url TEXT NOT NULL,
    age_secret_key TEXT,
    last_update_date INTEGER,
    extend_type TEXT NOT NULL,
    script_id INTEGER,
    match_target TEXT,
    proxy_fallback_group TEXT,
    auto_update_duration_millis INTEGER NOT NULL,
    subscription_info TEXT,
    auto_update INTEGER NOT NULL,
    selected_map TEXT NOT NULL,
    unfold_set TEXT NOT NULL,
    \"order\" INTEGER,
    overrides TEXT,
    proxy_chain_defaults TEXT,
    group_members TEXT
);

CREATE TABLE IF NOT EXISTS scripts (
    id INTEGER PRIMARY KEY,
    label TEXT NOT NULL,
    last_update_time INTEGER NOT NULL,
    url TEXT,
    \"order\" INTEGER
);

CREATE TABLE IF NOT EXISTS rules (
    id INTEGER PRIMARY KEY,
    profile_id INTEGER REFERENCES profiles(id) ON DELETE CASCADE,
    rule_action TEXT NOT NULL,
    content TEXT,
    rule_target TEXT,
    rule_provider TEXT,
    sub_rule TEXT,
    no_resolve INTEGER NOT NULL DEFAULT 0,
    src INTEGER NOT NULL DEFAULT 0,
    \"order\" TEXT
);
CREATE INDEX IF NOT EXISTS idx_rule_target ON rules(rule_target);
CREATE INDEX IF NOT EXISTS idx_rules_profile_order ON rules(profile_id, \"order\");

CREATE TABLE IF NOT EXISTS disabled_rules (
    profile_id INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    rule_id INTEGER NOT NULL REFERENCES rules(id) ON DELETE CASCADE,
    PRIMARY KEY (profile_id, rule_id)
);

CREATE TABLE IF NOT EXISTS proxy_groups (
    id INTEGER PRIMARY KEY,
    profile_id INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    type TEXT NOT NULL,
    proxies TEXT,
    use TEXT,
    definition TEXT NOT NULL DEFAULT '{}',
    \"order\" TEXT
);
CREATE INDEX IF NOT EXISTS idx_proxy_groups_profile_order
    ON proxy_groups(profile_id, \"order\");

CREATE TABLE IF NOT EXISTS icon_records (
    url TEXT PRIMARY KEY,
    last_accessed INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS last_accessed_url ON icon_records(last_accessed, url);

CREATE TABLE IF NOT EXISTS icon_sets (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    url TEXT NOT NULL,
    icons TEXT NOT NULL,
    last_update_time INTEGER,
    \"order\" INTEGER
);

CREATE TABLE IF NOT EXISTS clash_providers (
    id INTEGER PRIMARY KEY,
    kind TEXT NOT NULL,
    label TEXT NOT NULL,
    url TEXT NOT NULL,
    behavior TEXT,
    format TEXT,
    \"order\" INTEGER
);

CREATE TABLE IF NOT EXISTS custom_proxies (
    id INTEGER PRIMARY KEY,
    definition TEXT NOT NULL,
    \"order\" TEXT,
    empty_options TEXT
);

CREATE TABLE IF NOT EXISTS proxy_dialers (
    profile_id INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    proxy_id INTEGER NOT NULL REFERENCES custom_proxies(id) ON DELETE CASCADE,
    target TEXT NOT NULL,
    PRIMARY KEY (profile_id, proxy_id)
);

CREATE TABLE IF NOT EXISTS proxy_chains (
    id INTEGER PRIMARY KEY,
    profile_id INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    relay_nodes TEXT NOT NULL,
    extra_relay_hops TEXT NOT NULL DEFAULT '[]',
    landing_nodes TEXT NOT NULL,
    strategy TEXT NOT NULL,
    test_url TEXT NOT NULL,
    interval INTEGER NOT NULL,
    timeout INTEGER NOT NULL,
    max_failed_times INTEGER NOT NULL,
    lazy INTEGER NOT NULL,
    tolerance INTEGER NOT NULL,
    expected_status TEXT NOT NULL,
    \"order\" INTEGER,
    UNIQUE (profile_id, name)
);
CREATE INDEX IF NOT EXISTS idx_proxy_chains_profile_order
    ON proxy_chains(profile_id, \"order\");

CREATE TABLE IF NOT EXISTS protocol_param_overrides (
    id INTEGER PRIMARY KEY,
    profile_id INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    protocol TEXT NOT NULL,
    \"values\" TEXT NOT NULL,
    fast_open INTEGER NOT NULL,
    zero_rtt INTEGER NOT NULL,
    disable_mtu_discovery INTEGER NOT NULL,
    \"order\" INTEGER,
    UNIQUE (profile_id, protocol)
);
CREATE INDEX IF NOT EXISTS idx_protocol_param_overrides_profile_order
    ON protocol_param_overrides(profile_id, \"order\");

CREATE TABLE IF NOT EXISTS kv_settings (
    key TEXT PRIMARY KEY,
    value_json TEXT NOT NULL,
    updated_at_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS auto_update_state (
    entry_key TEXT PRIMARY KEY,
    last_checked_at_sec INTEGER NOT NULL,
    next_retry_at_sec INTEGER NOT NULL,
    fail_count INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS seen_processes (
    process_key TEXT PRIMARY KEY,
    payload_json TEXT NOT NULL,
    last_seen_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_seen_processes_last_seen
    ON seen_processes(last_seen_ms DESC);

PRAGMA user_version = 1;
";

pub fn apply_schema(conn: &Connection) -> Result<(), BackendError> {
    conn.execute_batch(INIT_PRAGMAS_SQL)
        .map_err(|err| BackendError::new("db_pragma_error", err.to_string()))?;
    conn.execute_batch(FRESH_SCHEMA_V1_SQL)
        .map_err(|err| BackendError::new("db_schema_error", err.to_string()))?;
    Ok(())
}

/// Reads SQLite `user_version` directly from header bytes 60..64 (big-endian)
/// without triggering schema initialization.
pub fn read_sqlite_user_version(header: &[u8]) -> Option<i32> {
    let bytes = header.get(60..64)?;
    let arr: [u8; 4] = bytes.try_into().ok()?;
    Some(i32::from_be_bytes(arr))
}
