use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;

const RULES_PROVIDER_DIR: &str = "rules";

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShakeOrphanFilesRequest {
    #[serde(default)]
    pub profile_ids: HashSet<i64>,
    #[serde(default)]
    pub script_ids: HashSet<i64>,
    #[serde(default)]
    pub provider_file_names: HashSet<String>,
    #[serde(default)]
    pub live_group_member_ids: Option<HashMap<i64, HashSet<i64>>>,
    pub profiles_dir_path: String,
    pub raw_profiles_dir_path: Option<String>,
    pub group_members_dir_path: Option<String>,
    pub providers_dir_path: String,
    pub provider_cache_dir_path: String,
    pub scripts_dir_path: String,
}

fn file_stem_str(path: &Path) -> Option<String> {
    path.file_stem()
        .and_then(|s| s.to_str())
        .map(str::to_string)
}

fn scan_dir<F>(dir: &Path, is_live: F, include_dirs: bool, out: &mut Vec<String>)
where
    F: Fn(&str) -> bool,
{
    if !dir.is_dir() {
        return;
    }
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let Ok(file_type) = entry.file_type() else {
            continue;
        };
        if file_type.is_symlink() {
            continue;
        }
        let selected = file_type.is_file() || (include_dirs && file_type.is_dir());
        if !selected {
            continue;
        }
        let path = entry.path();
        let Some(stem) = file_stem_str(&path) else {
            out.push(path.to_string_lossy().into_owned());
            continue;
        };
        if !is_live(&stem) {
            out.push(path.to_string_lossy().into_owned());
        }
    }
}

pub fn shake_orphan_files(req: &ShakeOrphanFilesRequest) -> Vec<String> {
    let mut targets = Vec::new();
    let is_live_profile = |stem: &str| {
        stem.parse::<i64>()
            .is_ok_and(|id| req.profile_ids.contains(&id))
    };
    let is_live_script = |stem: &str| {
        stem.parse::<i64>()
            .is_ok_and(|id| req.script_ids.contains(&id))
    };

    scan_dir(
        Path::new(&req.profiles_dir_path),
        is_live_profile,
        false,
        &mut targets,
    );
    if let Some(raw_dir) = req.raw_profiles_dir_path.as_deref() {
        scan_dir(Path::new(raw_dir), is_live_profile, false, &mut targets);
    }
    if let Some(gm_dir) = req.group_members_dir_path.as_deref() {
        let gm_path = Path::new(gm_dir);
        scan_dir(gm_path, is_live_profile, true, &mut targets);
        if let Some(live_members) = &req.live_group_member_ids {
            for (&profile_id, member_ids) in live_members {
                if !req.profile_ids.contains(&profile_id) {
                    continue;
                }
                let child_dir = gm_path.join(profile_id.to_string());
                scan_dir(
                    &child_dir,
                    |stem| stem.parse::<i64>().is_ok_and(|id| member_ids.contains(&id)),
                    false,
                    &mut targets,
                );
            }
        }
    }
    scan_dir(
        Path::new(&req.providers_dir_path),
        is_live_profile,
        true,
        &mut targets,
    );
    scan_dir(
        &Path::new(&req.provider_cache_dir_path).join(RULES_PROVIDER_DIR),
        |stem| req.provider_file_names.contains(stem),
        false,
        &mut targets,
    );
    scan_dir(
        Path::new(&req.scripts_dir_path),
        is_live_script,
        false,
        &mut targets,
    );
    targets
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_orphan_profiles_scripts_and_group_members() {
        let base = std::env::temp_dir().join(format!(
            "fc_db_orphan_test_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_nanos())
                .unwrap_or(0)
        ));
        let profiles_dir = base.join("profiles");
        let scripts_dir = base.join("scripts");
        let gm_dir = base.join("group_members");
        let providers_dir = base.join("providers");
        let cache_dir = base.join("cache");
        fs::create_dir_all(&profiles_dir).unwrap();
        fs::create_dir_all(&scripts_dir).unwrap();
        fs::create_dir_all(gm_dir.join("1")).unwrap();
        fs::create_dir_all(&providers_dir).unwrap();
        fs::create_dir_all(cache_dir.join("rules")).unwrap();

        fs::write(profiles_dir.join("1.yaml"), "").unwrap();
        fs::write(profiles_dir.join("2.yaml"), "").unwrap();
        fs::write(scripts_dir.join("9.js"), "").unwrap();
        fs::write(gm_dir.join("1").join("10.yaml"), "").unwrap();
        fs::write(gm_dir.join("1").join("11.yaml"), "").unwrap();

        let req = ShakeOrphanFilesRequest {
            profile_ids: HashSet::from([1]),
            script_ids: HashSet::new(),
            provider_file_names: HashSet::new(),
            live_group_member_ids: Some(HashMap::from([(1, HashSet::from([10]))])),
            profiles_dir_path: profiles_dir.to_string_lossy().into_owned(),
            raw_profiles_dir_path: None,
            group_members_dir_path: Some(gm_dir.to_string_lossy().into_owned()),
            providers_dir_path: providers_dir.to_string_lossy().into_owned(),
            provider_cache_dir_path: cache_dir.to_string_lossy().into_owned(),
            scripts_dir_path: scripts_dir.to_string_lossy().into_owned(),
        };
        let found = shake_orphan_files(&req);
        let _ = fs::remove_dir_all(&base);
        assert_eq!(found.len(), 3);
    }
}
