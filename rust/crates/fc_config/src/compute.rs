use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};

pub const UNPROBEABLE_PROXY_TYPES: &[&str] = &[
    "Reject",
    "RejectDrop",
    "Pass",
    "PassRule",
    "Rematch",
    "Compatible",
    "Dns",
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProxiesSortType {
    None,
    Delay,
    Name,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyItem {
    pub name: String,
    #[serde(rename = "type")]
    pub proxy_type: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupItem {
    pub name: String,
    #[serde(rename = "type")]
    pub group_type: String,
    pub all: Vec<ProxyItem>,
    #[serde(default)]
    pub now: Option<String>,
    #[serde(default)]
    pub hidden: Option<bool>,
    #[serde(default)]
    pub test_url: Option<String>,
    #[serde(default)]
    pub icon: String,
}

impl GroupItem {
    pub fn current_selected_name(&self, stored: &str) -> String {
        let candidate = if !stored.is_empty() {
            stored
        } else {
            self.now.as_deref().unwrap_or("")
        };
        if !candidate.is_empty() && self.all.iter().any(|p| p.name == candidate) {
            return candidate.to_string();
        }
        if let Some(now) = self.now.as_deref() {
            if !now.is_empty() {
                return now.to_string();
            }
        }
        self.all.first().map_or_else(String::new, |p| p.name.clone())
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SelectedProxyState {
    pub proxy_name: String,
    pub test_url: Option<String>,
    pub group: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DelayState {
    pub delay: i64,
    pub group: bool,
}

impl DelayState {
    pub fn cmp_rank(&self, other: &Self) -> std::cmp::Ordering {
        let rank = |d: i64| -> (u8, i64) {
            if d > 0 {
                (0, d)
            } else if d == 0 {
                (1, 0)
            } else {
                (2, d)
            }
        };
        rank(self.delay).cmp(&rank(other.delay))
    }
}

pub type DelayMap = HashMap<String, HashMap<String, i64>>;

fn first_valid_url<'a>(primary: Option<&'a str>, fallback: &'a str) -> &'a str {
    primary.filter(|s| !s.is_empty()).unwrap_or(fallback)
}

pub fn build_group_map(groups: &[GroupItem]) -> HashMap<&str, &GroupItem> {
    let mut map = HashMap::with_capacity(groups.len());
    for group in groups {
        map.entry(group.name.as_str()).or_insert(group);
    }
    map
}

pub fn compute_real_selected_proxy_state(
    proxy_name: &str,
    group_by_name: &HashMap<&str, &GroupItem>,
    selected_map: &HashMap<String, String>,
) -> SelectedProxyState {
    if proxy_name.is_empty() {
        return SelectedProxyState {
            proxy_name: String::new(),
            test_url: None,
            group: false,
        };
    }
    let mut current = proxy_name;
    let mut test_url: Option<&str> = None;
    let mut visited: HashSet<&str> = HashSet::new();
    loop {
        let Some(group) = group_by_name.get(current) else {
            return SelectedProxyState {
                proxy_name: current.to_string(),
                test_url: test_url.map(str::to_string),
                group: true,
            };
        };
        if !visited.insert(current) {
            return SelectedProxyState {
                proxy_name: current.to_string(),
                test_url: test_url.map(str::to_string),
                group: true,
            };
        }
        let stored = selected_map.get(current).map_or("", String::as_str);
        let next = group.current_selected_name(stored);
        if next.is_empty() {
            return SelectedProxyState {
                proxy_name: current.to_string(),
                test_url: test_url.map(str::to_string),
                group: true,
            };
        }
        test_url = group.test_url.as_deref();
        if let Some(next_group) = group_by_name.get(next.as_str()) {
            current = next_group.name.as_str();
        } else {
            return SelectedProxyState {
                proxy_name: next,
                test_url: test_url.map(str::to_string),
                group: true,
            };
        }
    }
}

pub fn compute_proxy_delay_state<'a>(
    proxy_name: &str,
    test_url: &str,
    group_by_name: &HashMap<&'a str, &'a GroupItem>,
    selected_map: &HashMap<String, String>,
    delay_map: &DelayMap,
    override_test_url: bool,
    real_states: &mut HashMap<String, SelectedProxyState>,
) -> DelayState {
    let state = real_states
        .entry(proxy_name.to_string())
        .or_insert_with(|| {
            compute_real_selected_proxy_state(proxy_name, group_by_name, selected_map)
        });
    let effective_url = if override_test_url {
        test_url
    } else {
        first_valid_url(state.test_url.as_deref(), test_url)
    };
    let delay = delay_map
        .get(effective_url)
        .and_then(|inner| inner.get(&state.proxy_name))
        .copied()
        .unwrap_or(0);
    DelayState {
        delay,
        group: state.group,
    }
}

pub fn compute_sort(
    groups: &[GroupItem],
    sort_type: ProxiesSortType,
    delay_map: &DelayMap,
    selected_map: &HashMap<String, String>,
    default_test_url: &str,
    override_test_url: bool,
) -> Vec<GroupItem> {
    let lookup = build_group_map(groups);
    let mut real_states = HashMap::new();
    groups
        .iter()
        .map(|group| {
            let mut next = group.clone();
            match sort_type {
                ProxiesSortType::None => {}
                ProxiesSortType::Name => {
                    next.all.sort_by(|a, b| a.name.cmp(&b.name));
                }
                ProxiesSortType::Delay => {
                    let test_url = if override_test_url {
                        default_test_url
                    } else {
                        first_valid_url(group.test_url.as_deref(), default_test_url)
                    };
                    let mut keyed: Vec<(DelayState, ProxyItem)> = next
                        .all
                        .into_iter()
                        .map(|p| {
                            let state = compute_proxy_delay_state(
                                &p.name,
                                test_url,
                                &lookup,
                                selected_map,
                                delay_map,
                                override_test_url,
                                &mut real_states,
                            );
                            (state, p)
                        })
                        .collect();
                    keyed.sort_by(|(a, _), (b, _)| a.cmp_rank(b));
                    next.all = keyed.into_iter().map(|(_, p)| p).collect();
                }
            }
            next
        })
        .collect()
}

pub fn compute_hide_timeout(
    groups: &[GroupItem],
    all_groups: &[GroupItem],
    delay_map: &DelayMap,
    selected_map: &HashMap<String, String>,
    default_test_url: &str,
    override_test_url: bool,
) -> Vec<GroupItem> {
    let lookup = build_group_map(all_groups);
    let mut real_states = HashMap::new();
    let mut proxy_types: HashMap<&str, &str> = HashMap::new();
    for group in all_groups {
        for proxy in &group.all {
            proxy_types.insert(proxy.name.as_str(), proxy.proxy_type.as_str());
        }
    }
    groups
        .iter()
        .map(|group| {
            let group_test_url = if override_test_url {
                default_test_url
            } else {
                first_valid_url(group.test_url.as_deref(), default_test_url)
            };
            let stored = selected_map.get(&group.name).map_or("", String::as_str);
            let selected = lookup
                .get(group.name.as_str())
                .copied()
                .unwrap_or(group)
                .current_selected_name(stored);
            let visible: Vec<ProxyItem> = group
                .all
                .iter()
                .filter(|proxy| {
                    if proxy.name == selected {
                        return true;
                    }
                    let state = real_states
                        .entry(proxy.name.clone())
                        .or_insert_with(|| {
                            compute_real_selected_proxy_state(&proxy.name, &lookup, selected_map)
                        });
                    if proxy_types
                        .get(state.proxy_name.as_str())
                        .is_some_and(|t| UNPROBEABLE_PROXY_TYPES.contains(t))
                    {
                        return true;
                    }
                    let url = if override_test_url {
                        default_test_url
                    } else {
                        first_valid_url(state.test_url.as_deref(), group_test_url)
                    };
                    let delay = delay_map
                        .get(url)
                        .and_then(|inner| inner.get(&state.proxy_name))
                        .copied();
                    delay.is_none_or(|d| d > 0)
                })
                .cloned()
                .collect();
            let mut next = group.clone();
            if !visible.is_empty() {
                next.all = visible;
            }
            next
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sorts_by_delay_and_preserves_selected_when_hiding_timeout() {
        let groups = vec![GroupItem {
            name: "Proxy".to_string(),
            group_type: "select".to_string(),
            all: vec![
                ProxyItem {
                    name: "timeout".to_string(),
                    proxy_type: "ss".to_string(),
                },
                ProxyItem {
                    name: "fast".to_string(),
                    proxy_type: "ss".to_string(),
                },
                ProxyItem {
                    name: "slow".to_string(),
                    proxy_type: "ss".to_string(),
                },
            ],
            now: Some("timeout".to_string()),
            hidden: None,
            test_url: Some("https://example.com".to_string()),
            icon: String::new(),
        }];
        let mut delays = HashMap::new();
        delays.insert("timeout".to_string(), -1);
        delays.insert("fast".to_string(), 40);
        delays.insert("slow".to_string(), 200);
        let mut delay_map = DelayMap::new();
        delay_map.insert("https://example.com".to_string(), delays);

        let sorted = compute_sort(
            &groups,
            ProxiesSortType::Delay,
            &delay_map,
            &HashMap::new(),
            "https://default.test",
            false,
        );
        let names: Vec<&str> = sorted[0].all.iter().map(|p| p.name.as_str()).collect();
        assert_eq!(names, vec!["fast", "slow", "timeout"]);

        let visible = compute_hide_timeout(
            &groups,
            &groups,
            &delay_map,
            &HashMap::new(),
            "https://default.test",
            false,
        );
        let kept: Vec<&str> = visible[0].all.iter().map(|p| p.name.as_str()).collect();
        assert_eq!(kept, vec!["timeout", "fast", "slow"]);
    }
}
