use crate::rule_fields::parse_raw_rule_fields;
use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::{HashMap, HashSet};
use std::net::{Ipv4Addr, Ipv6Addr};
use std::str::FromStr;
use std::sync::OnceLock;

pub const DEFAULT_FORCE_PROXY_SUB_RULE_NAME: &str = "flclash_force_proxy";

const RULE_TARGETS: &[&str] = &[
    "DIRECT",
    "REJECT",
    "REJECT-DROP",
    "PASS",
    "PASS-RULE",
    "COMPATIBLE",
    "GLOBAL",
];

const PRIVATE_DOMAIN_SUFFIXES: &[&str] = &["localhost", "local", "lan", "home.arpa", "localdomain"];

const IPV4_PRIVATE_RANGES: &[(u32, u32)] = &[
    (0x0000_0000, 8),
    (0x0a00_0000, 8),
    (0x6440_0000, 10),
    (0x7f00_0000, 8),
    (0xa9fe_0000, 16),
    (0xac10_0000, 12),
    (0xc0a8_0000, 16),
    (0xe000_0000, 4),
    (0xffff_ffff, 32),
];

const ZH_PRIMARY_EXACT_PHRASES: &[&str] = &[
    "节点选择",
    "選擇節點",
    "选择节点",
    "節點選擇",
    "代理选择",
    "代理選擇",
    "选择代理",
    "選擇代理",
    "主节点",
    "主節點",
    "主代理",
    "手动选择",
    "手動選擇",
    "手动切换",
    "手動切換",
    "手工选择",
    "手工選擇",
    "全局代理",
    "全域代理",
    "全球代理",
    "默认代理",
    "默認代理",
    "預設代理",
    "默认节点",
    "默認節點",
    "預設節點",
    "全局选择",
    "全域選擇",
    "主要代理",
    "主要节点",
    "主要節點",
    "常用节点",
    "常用節點",
    "常用代理",
    "全部节点",
    "全部節點",
    "所有节点",
    "所有節點",
    "总节点",
    "總節點",
    "总代理",
    "總代理",
    "代理总控",
    "代理總控",
    "节点总控",
    "節點總控",
    "网络代理",
    "網路代理",
    "科学上网",
    "科學上網",
    "代理出口",
    "出口选择",
    "出口選擇",
    "选择出口",
    "選擇出口",
    "代理模式",
    "代理列表",
    "节点列表",
    "節點列表",
];

const ZH_SECONDARY_POSITIVE: &[&str] = &["选择", "選擇", "切换", "切換"];

const ZH_PRIMARY_NOUN_TOKENS: &[&str] = &[
    "节点", "節點", "代理", "梯子", "机场", "機場", "专线", "專線", "手动", "手動", "手工", "默认",
    "默認", "预设", "預設", "通用", "常规", "常規", "日常",
];

const ZH_FOREIGN_TOKENS: &[&str] = &["海外", "国外", "國外", "境外", "国际", "國際"];

const ZH_CATCH_ALL_TOKENS: &[&str] = &[
    "漏网之鱼",
    "漏網之魚",
    "兜底",
    "未匹配",
    "其他流量",
    "其他网站",
    "其他網站",
    "其他",
];

const ZH_HARD_NEGATIVE_TOKENS: &[&str] = &[
    "直连",
    "直連",
    "国内",
    "國內",
    "大陆",
    "大陸",
    "中国",
    "中國",
    "本地",
    "局域网",
    "局域網",
    "内网",
    "內網",
    "广告",
    "廣告",
    "拦截",
    "攔截",
    "过滤",
    "過濾",
    "屏蔽",
    "净化",
    "淨化",
    "拒绝",
    "拒絕",
    "黑洞",
    "隐私",
    "隱私",
    "恶意",
    "惡意",
    "追踪",
    "追蹤",
    "劫持",
    "剩余",
    "剩餘",
    "到期",
    "套餐",
    "官网",
    "官網",
    "公告",
    "说明",
    "說明",
    "重置",
    "更新",
    "回国",
    "回國",
    "穿梭",
    "失联",
    "失聯",
    "订阅",
    "訂閱",
    "信息",
    "通知",
    "提示",
];

const ZH_AUTO_TEST_TOKENS: &[&str] = &[
    "自动", "自動", "测速", "測速", "延迟", "延遲", "最快", "优选", "優選", "故障", "容灾", "容災",
    "均衡", "负载", "負載", "随机", "隨機", "轮询", "輪詢", "回退", "竞速", "競速",
];

const ZH_SPECIALTY_TOKENS: &[&str] = &[
    "谷歌",
    "苹果",
    "蘋果",
    "微软",
    "微軟",
    "电报",
    "電報",
    "油管",
    "奈飞",
    "奈飛",
    "网飞",
    "網飛",
    "迪士尼",
    "声田",
    "聲田",
    "哔哩",
    "嗶哩",
    "抖音",
    "微博",
    "微信",
    "支付宝",
    "支付寶",
    "淘宝",
    "淘寶",
    "京东",
    "京東",
    "百度",
    "网易",
    "網易",
    "腾讯",
    "騰訊",
    "迅雷",
    "知乎",
    "小红书",
    "小紅書",
    "媒体",
    "媒體",
    "流媒体",
    "流媒體",
    "视频",
    "視頻",
    "影音",
    "音乐",
    "音樂",
    "游戏",
    "遊戲",
    "动漫",
    "動漫",
    "漫画",
    "漫畫",
    "学术",
    "學術",
    "开发",
    "開發",
    "代码",
    "代碼",
    "人工智能",
    "大模型",
    "社交",
    "聊天",
    "消息",
    "资讯",
    "資訊",
    "新闻",
    "新聞",
    "银行",
    "銀行",
    "金融",
    "支付",
    "购物",
    "購物",
    "云盘",
    "雲盤",
    "网盘",
    "網盤",
    "下载",
    "下載",
    "加密",
    "币圈",
    "幣圈",
    "交易所",
    "办公",
    "辦公",
    "会议",
    "會議",
    "邮箱",
    "郵箱",
    "邮件",
    "郵件",
    "搜索",
    "百科",
    "地图",
    "地圖",
    "直播",
    "广播",
    "廣播",
    "播客",
    "体育",
    "體育",
    "成人",
    "色情",
    "低倍",
    "高倍",
    "倍率",
    "实验",
    "實驗",
    "冷门",
    "冷門",
    "加速",
];

const ZH_REGION_TOKENS: &[&str] = &[
    "香港",
    "港台",
    "台湾",
    "臺灣",
    "日本",
    "东京",
    "東京",
    "大阪",
    "韩国",
    "韓國",
    "首尔",
    "首爾",
    "新加坡",
    "狮城",
    "獅城",
    "美国",
    "美國",
    "美西",
    "美东",
    "美東",
    "洛杉矶",
    "洛杉磯",
    "圣何塞",
    "聖何塞",
    "硅谷",
    "纽约",
    "紐約",
    "西雅图",
    "西雅圖",
    "英国",
    "英國",
    "伦敦",
    "倫敦",
    "德国",
    "德國",
    "法兰克福",
    "法蘭克福",
    "法国",
    "法國",
    "巴黎",
    "俄罗斯",
    "俄羅斯",
    "俄国",
    "俄國",
    "莫斯科",
    "印度",
    "孟买",
    "孟買",
    "印尼",
    "印度尼西亚",
    "泰国",
    "泰國",
    "越南",
    "马来西亚",
    "馬來西亞",
    "马来",
    "馬來",
    "菲律宾",
    "菲律賓",
    "澳洲",
    "澳大利亚",
    "澳大利亞",
    "悉尼",
    "加拿大",
    "土耳其",
    "阿根廷",
    "巴西",
    "荷兰",
    "荷蘭",
    "瑞士",
    "瑞典",
    "意大利",
    "西班牙",
    "波兰",
    "波蘭",
    "乌克兰",
    "烏克蘭",
    "阿联酋",
    "阿聯酋",
    "迪拜",
    "沙特",
    "南非",
    "墨西哥",
    "智利",
    "埃及",
    "以色列",
    "澳门",
    "澳門",
    "欧洲",
    "歐洲",
    "亚洲",
    "亞洲",
    "北美",
    "南美",
    "美洲",
    "亚太",
    "亞太",
];

const EN_PRIMARY_EXACT_STRONG: &[&str] = &[
    "proxy",
    "proxies",
    "proxy select",
    "select proxy",
    "node select",
    "select node",
    "manual select",
    "select manual",
    "main proxy",
    "default proxy",
    "primary proxy",
    "global proxy",
    "all proxy",
    "all proxies",
    "proxy mode",
    "main node",
    "default node",
    "primary node",
    "proxy list",
    "node list",
];

const EN_PRIMARY_EXACT_STANDARD: &[&str] = &[
    "select",
    "selector",
    "manual",
    "main",
    "default",
    "general",
    "outbound",
    "nodes",
    "all nodes",
    "choose",
    "switch",
];

const EN_CATCH_ALL_EXACT: &[&str] = &[
    "final",
    "finals",
    "catchall",
    "catch all",
    "match",
    "others",
    "other",
    "remaining",
    "unmatched",
    "default route",
];

const EN_CATCH_ALL_TOKENS: &[&str] = &[
    "final",
    "finals",
    "catchall",
    "match",
    "others",
    "other",
    "unmatched",
];

const EN_HARD_NEGATIVE_TOKENS: &[&str] = &[
    "direct",
    "domestic",
    "china",
    "cn",
    "mainland",
    "local",
    "lan",
    "private",
    "reject",
    "drop",
    "block",
    "ad",
    "ads",
    "adblock",
    "adguard",
    "advert",
    "advertising",
    "hijack",
    "privacy",
    "tracking",
    "tracker",
    "malware",
    "ban",
    "deny",
    "bypass",
    "blackhole",
    "info",
    "expire",
    "expired",
    "traffic",
    "quota",
    "bandwidth",
    "usage",
    "status",
    "notice",
    "website",
    "portal",
    "return",
];

const EN_AUTO_TEST_TOKENS: &[&str] = &[
    "auto",
    "automatic",
    "urltest",
    "url",
    "speed",
    "speedtest",
    "latency",
    "ping",
    "fastest",
    "optimal",
    "fallback",
    "failover",
    "balance",
    "loadbalance",
    "lb",
    "roundrobin",
    "sticky",
    "test",
];

const EN_SPECIALTY_TOKENS: &[&str] = &[
    "ai",
    "openai",
    "chatgpt",
    "gpt",
    "claude",
    "anthropic",
    "gemini",
    "bard",
    "copilot",
    "perplexity",
    "midjourney",
    "grok",
    "deepseek",
    "google",
    "youtube",
    "ytb",
    "yt",
    "gmail",
    "fcm",
    "telegram",
    "tg",
    "netflix",
    "nf",
    "disney",
    "disneyplus",
    "hbo",
    "hulu",
    "primevideo",
    "spotify",
    "music",
    "tiktok",
    "douyin",
    "bilibili",
    "bili",
    "bahamut",
    "abema",
    "nico",
    "niconico",
    "twitch",
    "emby",
    "plex",
    "media",
    "stream",
    "streaming",
    "video",
    "tv",
    "apple",
    "icloud",
    "appstore",
    "microsoft",
    "ms",
    "onedrive",
    "office",
    "bing",
    "azure",
    "github",
    "gitlab",
    "docker",
    "npm",
    "dev",
    "developer",
    "steam",
    "epic",
    "game",
    "games",
    "gaming",
    "xbox",
    "playstation",
    "psn",
    "nintendo",
    "roblox",
    "discord",
    "twitter",
    "facebook",
    "fb",
    "meta",
    "instagram",
    "ins",
    "ig",
    "whatsapp",
    "signal",
    "reddit",
    "wiki",
    "wikipedia",
    "paypal",
    "stripe",
    "binance",
    "okx",
    "crypto",
    "zoom",
    "slack",
    "teams",
    "notion",
    "dropbox",
    "mega",
    "scholar",
    "academic",
    "email",
    "social",
    "movie",
    "anime",
    "porn",
    "nsfw",
    "download",
    "pt",
    "torrent",
];

const EN_REGION_TOKENS: &[&str] = &[
    "hk",
    "hongkong",
    "hkg",
    "tw",
    "taiwan",
    "tpe",
    "jp",
    "japan",
    "tokyo",
    "osaka",
    "tyo",
    "kr",
    "korea",
    "seoul",
    "icn",
    "sg",
    "singapore",
    "sin",
    "us",
    "usa",
    "unitedstates",
    "america",
    "la",
    "lax",
    "sjc",
    "nyc",
    "sea",
    "uk",
    "gb",
    "britain",
    "england",
    "london",
    "lhr",
    "de",
    "germany",
    "frankfurt",
    "fra",
    "fr",
    "france",
    "paris",
    "ru",
    "russia",
    "moscow",
    "india",
    "indonesia",
    "th",
    "thailand",
    "vn",
    "vietnam",
    "malaysia",
    "ph",
    "philippines",
    "au",
    "australia",
    "sydney",
    "ca",
    "canada",
    "tr",
    "turkey",
    "ar",
    "argentina",
    "br",
    "brazil",
    "nl",
    "netherlands",
    "amsterdam",
    "ch",
    "switzerland",
    "se",
    "sweden",
    "italy",
    "es",
    "spain",
    "pl",
    "poland",
    "ua",
    "ukraine",
    "ae",
    "uae",
    "dubai",
    "mo",
    "macau",
    "macao",
    "eu",
    "europe",
    "asia",
    "apac",
];

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AppAccessAction {
    Direct,
    Proxy,
    Reject,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AppAccessMatchType {
    ProcessName,
    #[default]
    ProcessPath,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProxyFallbackSource {
    Manual,
    Auto,
    AutoReplaced,
    None,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum RuleTargetKind {
    Direct,
    Reject,
    Pass,
    Global,
    Mixed,
    Proxy,
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AppAccessRule {
    pub id: String,
    pub action: AppAccessAction,
    #[serde(default)]
    pub match_type: AppAccessMatchType,
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub process_name: String,
    #[serde(default)]
    pub process_path: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AppAccessControlConfig {
    #[serde(default)]
    pub enable: bool,
    #[serde(default)]
    pub paused: bool,
    #[serde(default = "default_true")]
    pub keep_private_direct: bool,
    #[serde(default)]
    pub rules_by_platform: HashMap<String, Vec<AppAccessRule>>,
}

impl Default for AppAccessControlConfig {
    fn default() -> Self {
        Self {
            enable: false,
            paused: false,
            keep_private_direct: true,
            rules_by_platform: HashMap::new(),
        }
    }
}

impl AppAccessControlConfig {
    pub fn is_effective(&self) -> bool {
        self.enable && !self.paused
    }

    pub fn rules_for(&self, platform_key: &str) -> &[AppAccessRule] {
        self.rules_by_platform
            .get(platform_key)
            .map_or(&[], Vec::as_slice)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyFallbackResolution {
    pub group: Option<String>,
    pub source: ProxyFallbackSource,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub previous_manual_group: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BuiltAppAccessRules {
    pub prepend_rules: Vec<String>,
    pub sub_rules: HashMap<String, Vec<String>>,
    pub resolution: ProxyFallbackResolution,
    pub has_proxy_entries: bool,
    pub candidates: Vec<String>,
    pub auto_fallback_group: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AppAccessCloseTarget {
    pub match_type: AppAccessMatchType,
    pub target_key: String,
    pub is_windows: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectionProcessRef {
    pub id: String,
    #[serde(default)]
    pub process: String,
    #[serde(default)]
    pub process_path: String,
}

pub fn extract_process_basename(path: &str) -> &str {
    let idx = path.rfind(['/', '\\']);
    match idx {
        Some(pos) if pos + 1 < path.len() => &path[pos + 1..],
        _ => path,
    }
}

pub fn normalize_process_key(
    process: &str,
    process_path: &str,
    match_type: AppAccessMatchType,
    is_windows: bool,
) -> String {
    let p = process.trim();
    let path = process_path.trim();
    let raw = if match_type == AppAccessMatchType::ProcessPath && !path.is_empty() {
        path
    } else if !p.is_empty() {
        p
    } else {
        path
    };
    if raw.is_empty() {
        String::new()
    } else if is_windows {
        raw.to_lowercase()
    } else {
        raw.to_string()
    }
}

pub fn process_key_for_rule_matching(
    process: &str,
    process_path: &str,
    match_type: AppAccessMatchType,
    is_windows: bool,
) -> String {
    let p = process.trim();
    let path = process_path.trim();
    let raw = if match_type == AppAccessMatchType::ProcessPath {
        if !path.is_empty() {
            path
        } else {
            p
        }
    } else if !p.is_empty() {
        p
    } else if !path.is_empty() {
        extract_process_basename(path)
    } else {
        ""
    };
    if raw.is_empty() {
        String::new()
    } else if is_windows {
        raw.to_lowercase()
    } else {
        raw.to_string()
    }
}

pub fn effective_app_access_match_type(rule: &AppAccessRule) -> AppAccessMatchType {
    if rule.match_type == AppAccessMatchType::ProcessPath && !rule.process_path.trim().is_empty() {
        AppAccessMatchType::ProcessPath
    } else {
        AppAccessMatchType::ProcessName
    }
}

fn resolve_rule_process_value(rule: &AppAccessRule, match_type: AppAccessMatchType) -> String {
    if match_type == AppAccessMatchType::ProcessPath {
        return rule.process_path.trim().to_string();
    }
    let name = rule.process_name.trim();
    if !name.is_empty() {
        return name.to_string();
    }
    let path = rule.process_path.trim();
    if !path.is_empty() {
        extract_process_basename(path).to_string()
    } else {
        String::new()
    }
}

pub fn resolve_app_access_close_target(
    rule: &AppAccessRule,
    is_windows: bool,
) -> Option<AppAccessCloseTarget> {
    let match_type = effective_app_access_match_type(rule);
    let raw = resolve_rule_process_value(rule, match_type);
    if raw.is_empty() {
        return None;
    }
    Some(AppAccessCloseTarget {
        match_type,
        target_key: if is_windows { raw.to_lowercase() } else { raw },
        is_windows,
    })
}

pub fn select_matching_connection_ids(
    connections: &[ConnectionProcessRef],
    targets: &[AppAccessCloseTarget],
) -> Vec<String> {
    let mut buckets: HashMap<(AppAccessMatchType, bool), HashSet<&str>> = HashMap::new();
    for target in targets {
        if !target.target_key.is_empty() {
            buckets
                .entry((target.match_type, target.is_windows))
                .or_default()
                .insert(target.target_key.as_str());
        }
    }
    if buckets.is_empty() {
        return Vec::new();
    }
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for info in connections {
        if info.id.is_empty() {
            continue;
        }
        for (&(match_type, is_windows), keys) in &buckets {
            let candidate = process_key_for_rule_matching(
                &info.process,
                &info.process_path,
                match_type,
                is_windows,
            );
            if !candidate.is_empty() && keys.contains(candidate.as_str()) {
                if seen.insert(info.id.as_str()) {
                    out.push(info.id.clone());
                }
                break;
            }
        }
    }
    out
}

fn private_rule_set_regex() -> Option<&'static Regex> {
    static RE: OnceLock<Option<Regex>> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r"^(?:(?:geoip|geosite|category|rule|clash)[-_./:])*(?:private|lan|local|local[-_]?lan|intranet|rfc1918|bogon)(?:[-_./:](?:ip|ips|cidr|domain|domains|site|list|set|rule|rules|direct|addr|address))*(?:\.(?:yaml|yml|txt|list|mrs))?$",
        )
        .ok()
    })
    .as_ref()
}

fn is_private_ipv4_cidr(cidr: &str) -> bool {
    let (ip_text, prefix_len) = match cidr.split_once('/') {
        Some((ip, p)) => match p.parse::<u32>() {
            Ok(v) if v <= 32 => (ip, v),
            _ => return false,
        },
        None => (cidr, 32),
    };
    let Ok(addr) = Ipv4Addr::from_str(ip_text) else {
        return false;
    };
    let value = u32::from(addr);
    for &(network, mask_bits) in IPV4_PRIVATE_RANGES {
        if prefix_len < mask_bits {
            continue;
        }
        let mask = if mask_bits == 0 {
            0
        } else {
            u32::MAX << (32 - mask_bits)
        };
        if (value & mask) == (network & mask) {
            return true;
        }
    }
    false
}

fn is_private_ipv6_cidr(cidr: &str) -> bool {
    let (ip_text, prefix_len) = match cidr.split_once('/') {
        Some((ip, p)) => match p.parse::<u32>() {
            Ok(v) if v <= 128 => (ip, v),
            _ => return false,
        },
        None => (cidr, 128),
    };
    let Ok(addr) = Ipv6Addr::from_str(ip_text) else {
        return false;
    };
    let octets = addr.octets();
    if prefix_len == 128 && addr.is_unspecified() {
        return true;
    }
    if prefix_len == 128 && addr.is_loopback() {
        return true;
    }
    if prefix_len >= 7 && (octets[0] & 0xfe) == 0xfc {
        return true;
    }
    if prefix_len >= 10 && octets[0] == 0xfe && (octets[1] & 0xc0) == 0x80 {
        return true;
    }
    prefix_len >= 8 && octets[0] == 0xff
}

pub fn is_private_direct_rule(raw_rule: &str) -> bool {
    let Some(parsed) = parse_raw_rule_fields(raw_rule) else {
        return false;
    };
    if parsed.is_match {
        return false;
    }
    let payload = parsed.payload.trim().to_ascii_lowercase();
    match parsed.upper_action.as_str() {
        "GEOIP" | "GEOSITE" => payload == "private",
        "RULE-SET" => private_rule_set_regex().is_some_and(|re| re.is_match(&payload)),
        "DOMAIN" | "DOMAIN-SUFFIX" => PRIVATE_DOMAIN_SUFFIXES
            .iter()
            .any(|suffix| payload == *suffix || payload.ends_with(&format!(".{suffix}"))),
        "IP-CIDR" => is_private_ipv4_cidr(&payload),
        "IP-CIDR6" => is_private_ipv6_cidr(&payload),
        _ => false,
    }
}

pub fn extract_proxy_group_defs(raw_config: &Value) -> Vec<Map<String, Value>> {
    let Some(arr) = raw_config.get("proxy-groups").and_then(Value::as_array) else {
        return Vec::new();
    };
    arr.iter().filter_map(|v| v.as_object().cloned()).collect()
}

pub fn extract_proxy_names(raw_config: &Value) -> Vec<String> {
    let Some(arr) = raw_config.get("proxies").and_then(Value::as_array) else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|v| v.get("name").and_then(Value::as_str))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .collect()
}

pub fn extract_sub_rules(raw_config: &Value) -> HashMap<String, Vec<String>> {
    let Some(map) = raw_config.get("sub-rules").and_then(Value::as_object) else {
        return HashMap::new();
    };
    let mut result = HashMap::new();
    for (name, val) in map {
        if let Some(arr) = val.as_array() {
            let items: Vec<String> = arr.iter().map(value_as_string).collect();
            result.insert(name.clone(), items);
        }
    }
    result
}

fn value_as_string(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        Value::Null => "null".to_string(),
        other => other.to_string(),
    }
}

fn trimmed_string(obj: &Map<String, Value>, key: &str) -> String {
    obj.get(key)
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("")
        .to_string()
}

struct NormalizedGroupName {
    normalized: String,
    cjk_compact: String,
    tokens: HashSet<String>,
}

fn is_cjk_char(c: char) -> bool {
    let r = c as u32;
    (0x4e00..=0x9fff).contains(&r) || (0x3400..=0x4dbf).contains(&r)
}

fn normalize_group_name(raw: &str) -> NormalizedGroupName {
    let mut spaced = String::new();
    let mut cjk = String::new();
    let mut ascii_word = Vec::<u8>::new();
    let mut tokens = HashSet::new();
    let mut last_was_space = true;
    let mut last_was_cjk = false;

    let append_space = |s: &mut String, lws: &mut bool, lwc: &mut bool| {
        if !*lws {
            s.push(' ');
            *lws = true;
            *lwc = false;
        }
    };

    let flush_ascii = |word: &mut Vec<u8>,
                       toks: &mut HashSet<String>,
                       s: &mut String,
                       lws: &mut bool,
                       lwc: &mut bool| {
        if word.is_empty() {
            return;
        }
        let lower_full: String = word.iter().map(|b| (b.to_ascii_lowercase()) as char).collect();
        toks.insert(lower_full);
        let mut start = 0usize;
        for i in 1..word.len() {
            let prev = word[i - 1];
            let curr = word[i];
            let next = word.get(i + 1).copied().unwrap_or(0);
            let split = ((prev.is_ascii_lowercase() || prev.is_ascii_digit())
                && curr.is_ascii_uppercase())
                || (prev.is_ascii_alphabetic() && curr.is_ascii_digit())
                || (prev.is_ascii_digit() && curr.is_ascii_alphabetic())
                || (prev.is_ascii_uppercase()
                    && curr.is_ascii_uppercase()
                    && next.is_ascii_lowercase());
            if split {
                let part: String = word[start..i]
                    .iter()
                    .map(|b| b.to_ascii_lowercase() as char)
                    .collect();
                toks.insert(part.clone());
                s.push_str(&part);
                s.push(' ');
                start = i;
            }
        }
        let tail: String = word[start..]
            .iter()
            .map(|b| b.to_ascii_lowercase() as char)
            .collect();
        toks.insert(tail.clone());
        s.push_str(&tail);
        word.clear();
        *lws = false;
        *lwc = false;
    };

    for raw_ch in raw.chars() {
        let code = raw_ch as u32;
        let ch = if (0xff01..=0xff5e).contains(&code) {
            char::from_u32(code - 0xfee0).unwrap_or(raw_ch)
        } else if code == 0x3000 {
            ' '
        } else {
            raw_ch
        };
        if ch.is_ascii_alphanumeric() {
            if last_was_cjk {
                append_space(&mut spaced, &mut last_was_space, &mut last_was_cjk);
            }
            ascii_word.push(ch as u8);
        } else if is_cjk_char(ch) {
            if !ascii_word.is_empty() {
                flush_ascii(
                    &mut ascii_word,
                    &mut tokens,
                    &mut spaced,
                    &mut last_was_space,
                    &mut last_was_cjk,
                );
                append_space(&mut spaced, &mut last_was_space, &mut last_was_cjk);
            }
            cjk.push(ch);
            spaced.push(ch);
            last_was_space = false;
            last_was_cjk = true;
        } else {
            flush_ascii(
                &mut ascii_word,
                &mut tokens,
                &mut spaced,
                &mut last_was_space,
                &mut last_was_cjk,
            );
            append_space(&mut spaced, &mut last_was_space, &mut last_was_cjk);
        }
    }
    flush_ascii(
        &mut ascii_word,
        &mut tokens,
        &mut spaced,
        &mut last_was_space,
        &mut last_was_cjk,
    );

    NormalizedGroupName {
        normalized: spaced.trim().to_string(),
        cjk_compact: cjk,
        tokens,
    }
}

struct TargetClassifier<'a> {
    groups: HashMap<String, &'a Map<String, Value>>,
    proxies: HashSet<String>,
    cache: HashMap<String, RuleTargetKind>,
}

impl<'a> TargetClassifier<'a> {
    fn new(proxy_group_defs: &'a [Map<String, Value>], proxy_names: &[String]) -> Self {
        let mut groups = HashMap::new();
        for group in proxy_group_defs {
            let name = trimmed_string(group, "name");
            if !name.is_empty() {
                groups.entry(name).or_insert(group);
            }
        }
        let mut proxies = HashSet::new();
        for name in proxy_names {
            let trimmed = name.trim();
            if !trimmed.is_empty() {
                proxies.insert(trimmed.to_string());
            }
        }
        Self {
            groups,
            proxies,
            cache: HashMap::new(),
        }
    }

    fn has_dynamic_providers(&self, name: &str) -> bool {
        let Some(group) = self.groups.get(name.trim()) else {
            return false;
        };
        group
            .get("use")
            .and_then(Value::as_array)
            .is_some_and(|a| !a.is_empty())
            || group.get("include-all").and_then(Value::as_bool) == Some(true)
            || group.get("include-all-proxies").and_then(Value::as_bool) == Some(true)
            || group.get("include-all-providers").and_then(Value::as_bool) == Some(true)
    }

    fn static_members_of(group: &Map<String, Value>) -> Vec<String> {
        let Some(arr) = group.get("proxies").and_then(Value::as_array) else {
            return Vec::new();
        };
        arr.iter()
            .filter(|v| !v.is_null())
            .map(value_as_string)
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .collect()
    }

    fn classify(&mut self, target: &str) -> RuleTargetKind {
        let mut visiting = HashSet::new();
        self.classify_inner(target, &mut visiting)
    }

    fn classify_inner(&mut self, target: &str, visiting: &mut HashSet<String>) -> RuleTargetKind {
        let trimmed = target.trim();
        if trimmed.is_empty() {
            return RuleTargetKind::Unknown;
        }
        match trimmed.to_ascii_uppercase().as_str() {
            "DIRECT" | "COMPATIBLE" => return RuleTargetKind::Direct,
            "REJECT" | "REJECT-DROP" => return RuleTargetKind::Reject,
            "PASS" | "PASS-RULE" => return RuleTargetKind::Pass,
            "GLOBAL" => return RuleTargetKind::Global,
            _ => {}
        }
        if let Some(&cached) = self.cache.get(trimmed) {
            return cached;
        }
        let Some(&group) = self.groups.get(trimmed) else {
            let kind = if self.proxies.contains(trimmed) {
                RuleTargetKind::Proxy
            } else {
                RuleTargetKind::Unknown
            };
            self.cache.insert(trimmed.to_string(), kind);
            return kind;
        };
        if !visiting.insert(trimmed.to_string()) {
            return RuleTargetKind::Proxy;
        }
        let has_providers = self.has_dynamic_providers(trimmed);
        let static_members = Self::static_members_of(group);
        let result = if has_providers {
            let has_static_direct = static_members.iter().any(|member| {
                matches!(
                    self.classify_inner(member, visiting),
                    RuleTargetKind::Direct | RuleTargetKind::Global | RuleTargetKind::Mixed
                )
            });
            if has_static_direct {
                RuleTargetKind::Mixed
            } else {
                RuleTargetKind::Proxy
            }
        } else if static_members.is_empty() {
            RuleTargetKind::Unknown
        } else {
            let mut all_direct = true;
            let mut all_reject = true;
            let mut has_direct_or_global = false;
            let mut has_reject = false;
            let mut has_proxy = false;
            for member in &static_members {
                let kind = self.classify_inner(member, visiting);
                if kind != RuleTargetKind::Direct {
                    all_direct = false;
                }
                if kind != RuleTargetKind::Reject {
                    all_reject = false;
                }
                if matches!(
                    kind,
                    RuleTargetKind::Direct | RuleTargetKind::Global | RuleTargetKind::Mixed
                ) {
                    has_direct_or_global = true;
                }
                if kind == RuleTargetKind::Reject {
                    has_reject = true;
                }
                if matches!(kind, RuleTargetKind::Proxy | RuleTargetKind::Mixed) {
                    has_proxy = true;
                }
            }
            if all_direct {
                RuleTargetKind::Direct
            } else if all_reject {
                RuleTargetKind::Reject
            } else if has_direct_or_global && has_proxy {
                RuleTargetKind::Mixed
            } else if has_proxy {
                RuleTargetKind::Proxy
            } else if has_direct_or_global {
                RuleTargetKind::Direct
            } else if has_reject {
                RuleTargetKind::Reject
            } else {
                RuleTargetKind::Unknown
            }
        };
        visiting.remove(trimmed);
        self.cache.insert(trimmed.to_string(), result);
        result
    }

    fn defaults_to_direct_like(&mut self, target: &str) -> bool {
        let mut visiting = HashSet::new();
        self.defaults_to_direct_like_inner(target, &mut visiting)
    }

    fn defaults_to_direct_like_inner(
        &mut self,
        target: &str,
        visiting: &mut HashSet<String>,
    ) -> bool {
        let trimmed = target.trim();
        if trimmed.is_empty() {
            return false;
        }
        let kind = self.classify(trimmed);
        if matches!(
            kind,
            RuleTargetKind::Direct
                | RuleTargetKind::Reject
                | RuleTargetKind::Global
                | RuleTargetKind::Pass
                | RuleTargetKind::Unknown
        ) {
            return true;
        }
        let Some(&group) = self.groups.get(trimmed) else {
            return false;
        };
        if !visiting.insert(trimmed.to_string()) {
            return false;
        }
        let members = Self::static_members_of(group);
        let result = members
            .first()
            .is_some_and(|first| self.defaults_to_direct_like_inner(first, visiting));
        visiting.remove(trimmed);
        result
    }

    fn is_usable_proxy_target(&mut self, name: &str) -> bool {
        let trimmed = name.trim();
        if trimmed.is_empty() {
            return false;
        }
        if RULE_TARGETS.contains(&trimmed.to_ascii_uppercase().as_str()) {
            return false;
        }
        if !self.groups.contains_key(trimmed) && !self.proxies.contains(trimmed) {
            return false;
        }
        matches!(
            self.classify(trimmed),
            RuleTargetKind::Proxy | RuleTargetKind::Mixed
        )
    }

    fn count_usable_members(&mut self, name: &str) -> usize {
        let Some(&group) = self.groups.get(name.trim()) else {
            return 0;
        };
        Self::static_members_of(group)
            .iter()
            .filter(|m| self.is_usable_proxy_target(m))
            .count()
    }

    fn count_usable_group_children(&mut self, name: &str) -> usize {
        let Some(&group) = self.groups.get(name.trim()) else {
            return 0;
        };
        Self::static_members_of(group)
            .iter()
            .filter(|m| self.groups.contains_key(m.as_str()) && self.is_usable_proxy_target(m))
            .count()
    }
}

fn rule_count_bonus(count: usize) -> i32 {
    match count {
        0 => 0,
        1..=2 => 4,
        3..=9 => 8,
        10..=29 => 14,
        _ => 20,
    }
}

fn score_group_candidate(
    name: &str,
    def: &Map<String, Value>,
    classifier: &mut TargetClassifier<'_>,
) -> i32 {
    let mut score = 0i32;
    let ty = trimmed_string(def, "type").to_ascii_lowercase();
    match ty.as_str() {
        "select" => score += 45,
        "url-test" | "fallback" | "load-balance" => score += 5,
        "relay" => score -= 20,
        _ => {}
    }

    let kind = classifier.classify(name);
    let defaults_direct = classifier.defaults_to_direct_like(name);
    if defaults_direct {
        score -= 90;
    } else if kind == RuleTargetKind::Proxy {
        score += 25;
    } else if kind == RuleTargetKind::Mixed {
        score += 10;
    }
    if classifier.has_dynamic_providers(name) && !defaults_direct {
        score += 10;
    }
    let group_children = classifier.count_usable_group_children(name);
    if group_children >= 2 {
        score += 12;
    } else if group_children == 1 {
        score += 8;
    }
    let member_count = classifier.count_usable_members(name);
    if member_count >= 5 {
        score += 8;
    } else if member_count >= 2 {
        score += 4;
    }

    let norm = normalize_group_name(name);
    let tokens = &norm.tokens;
    let cjk = norm.cjk_compact.as_str();

    let mut matched_primary = false;
    if ZH_PRIMARY_EXACT_PHRASES.contains(&cjk)
        || EN_PRIMARY_EXACT_STRONG.contains(&norm.normalized.as_str())
    {
        score += 75;
        matched_primary = true;
    } else if EN_PRIMARY_EXACT_STANDARD.contains(&norm.normalized.as_str()) {
        score += 60;
        matched_primary = true;
    } else if ZH_PRIMARY_EXACT_PHRASES.iter().any(|p| cjk.contains(p)) {
        score += 55;
        matched_primary = true;
    }

    if !matched_primary {
        let mut has_en = false;
        if tokens.contains("proxies") || tokens.contains("proxy") {
            score += 35;
            has_en = true;
        }
        if ["select", "selector", "manual", "choose", "switch"]
            .iter()
            .any(|t| tokens.contains(*t))
        {
            score += 25;
            has_en = true;
        }
        if ["main", "primary", "default", "general", "outbound"]
            .iter()
            .any(|t| tokens.contains(*t))
        {
            score += 20;
            has_en = true;
        }
        if tokens.contains("node") || tokens.contains("nodes") {
            score += 15;
            has_en = true;
        }
        if has_en && tokens.contains("all") {
            score += 10;
        }
        if ZH_SECONDARY_POSITIVE.iter().any(|t| cjk.contains(t)) {
            score += 28;
        }
        if ZH_PRIMARY_NOUN_TOKENS.iter().any(|t| cjk.contains(t)) {
            score += 18;
        }
        if ZH_FOREIGN_TOKENS.iter().any(|t| cjk.contains(t)) {
            score += 12;
        }
    }

    let is_catch_all = ZH_CATCH_ALL_TOKENS.iter().any(|t| cjk.contains(t))
        || EN_CATCH_ALL_EXACT.contains(&norm.normalized.as_str())
        || tokens.iter().any(|t| EN_CATCH_ALL_TOKENS.contains(&t.as_str()));
    if is_catch_all && !matched_primary {
        score += 25;
    }
    if ZH_HARD_NEGATIVE_TOKENS.iter().any(|t| cjk.contains(t))
        || tokens
            .iter()
            .any(|t| EN_HARD_NEGATIVE_TOKENS.contains(&t.as_str()))
    {
        score -= 120;
    }
    if ZH_AUTO_TEST_TOKENS.iter().any(|t| cjk.contains(t))
        || tokens
            .iter()
            .any(|t| EN_AUTO_TEST_TOKENS.contains(&t.as_str()))
    {
        score -= 25;
    }
    if ZH_SPECIALTY_TOKENS.iter().any(|t| cjk.contains(t))
        || tokens
            .iter()
            .any(|t| EN_SPECIALTY_TOKENS.contains(&t.as_str()))
    {
        score -= 65;
    }
    if ZH_REGION_TOKENS.iter().any(|t| cjk.contains(t))
        || tokens
            .iter()
            .any(|t| EN_REGION_TOKENS.contains(&t.as_str()))
    {
        score -= 60;
    }
    score
}

fn detect_auto_fallback_group(
    classifier: &mut TargetClassifier<'_>,
    proxy_group_defs: &[Map<String, Value>],
    proxy_names: &[String],
    rules: &[String],
    override_match_target: Option<&str>,
) -> Option<String> {
    if let Some(trimmed) = override_match_target.map(str::trim).filter(|s| !s.is_empty()) {
        if classifier.is_usable_proxy_target(trimmed)
            && !classifier.defaults_to_direct_like(trimmed)
        {
            return Some(trimmed.to_string());
        }
    }
    for raw in rules.iter().rev() {
        let Some(parsed) = parse_raw_rule_fields(raw) else {
            continue;
        };
        if !parsed.is_match {
            continue;
        }
        if classifier.is_usable_proxy_target(&parsed.target)
            && !classifier.defaults_to_direct_like(&parsed.target)
        {
            return Some(parsed.target);
        }
        break;
    }

    let mut rule_counts: HashMap<String, usize> = HashMap::new();
    for raw in rules {
        let Some(parsed) = parse_raw_rule_fields(raw) else {
            continue;
        };
        if parsed.is_match || parsed.is_sub_rule {
            continue;
        }
        if classifier.is_usable_proxy_target(&parsed.target) {
            *rule_counts.entry(parsed.target).or_insert(0) += 1;
        }
    }

    let mut usable: Vec<(usize, String, i32, usize)> = Vec::new();
    let mut seen = HashSet::new();
    for (idx, group) in proxy_group_defs.iter().enumerate() {
        let name = trimmed_string(group, "name");
        if name.is_empty() || !seen.insert(name.clone()) {
            continue;
        }
        if classifier.is_usable_proxy_target(&name) {
            let count = rule_counts.get(&name).copied().unwrap_or(0);
            let score = score_group_candidate(&name, group, classifier) + rule_count_bonus(count);
            usable.push((idx, name, score, count));
        }
    }
    if !usable.is_empty() {
        usable.sort_by(|a, b| {
            b.2.cmp(&a.2)
                .then_with(|| b.3.cmp(&a.3))
                .then_with(|| a.0.cmp(&b.0))
        });
        return usable.into_iter().next().map(|item| item.1);
    }

    for name in proxy_names {
        let trimmed = name.trim();
        if classifier.is_usable_proxy_target(trimmed) {
            return Some(trimmed.to_string());
        }
    }
    None
}

pub fn list_usable_proxy_fallback_candidates(
    proxy_group_defs: &[Map<String, Value>],
    proxy_names: &[String],
) -> Vec<String> {
    let mut classifier = TargetClassifier::new(proxy_group_defs, proxy_names);
    let mut seen = HashSet::new();
    let mut candidates = Vec::new();
    for group in proxy_group_defs {
        let name = trimmed_string(group, "name");
        if !name.is_empty() && seen.insert(name.clone()) && classifier.is_usable_proxy_target(&name)
        {
            candidates.push(name);
        }
    }
    for proxy in proxy_names {
        let name = proxy.trim();
        if !name.is_empty()
            && seen.insert(name.to_string())
            && classifier.is_usable_proxy_target(name)
        {
            candidates.push(name.to_string());
        }
    }
    candidates
}

pub fn resolve_proxy_fallback_group(
    proxy_group_defs: &[Map<String, Value>],
    proxy_names: &[String],
    rules: &[String],
    manual_group: Option<&str>,
    override_match_target: Option<&str>,
) -> ProxyFallbackResolution {
    let mut classifier = TargetClassifier::new(proxy_group_defs, proxy_names);
    if let Some(trimmed) = manual_group.map(str::trim).filter(|s| !s.is_empty()) {
        if classifier.is_usable_proxy_target(trimmed) {
            return ProxyFallbackResolution {
                group: Some(trimmed.to_string()),
                source: ProxyFallbackSource::Manual,
                previous_manual_group: None,
            };
        }
        let auto_group = detect_auto_fallback_group(
            &mut classifier,
            proxy_group_defs,
            proxy_names,
            rules,
            override_match_target,
        );
        let source = if auto_group.is_some() {
            ProxyFallbackSource::AutoReplaced
        } else {
            ProxyFallbackSource::None
        };
        return ProxyFallbackResolution {
            group: auto_group,
            source,
            previous_manual_group: Some(trimmed.to_string()),
        };
    }
    let auto_group = detect_auto_fallback_group(
        &mut classifier,
        proxy_group_defs,
        proxy_names,
        rules,
        override_match_target,
    );
    let source = if auto_group.is_some() {
        ProxyFallbackSource::Auto
    } else {
        ProxyFallbackSource::None
    };
    ProxyFallbackResolution {
        group: auto_group,
        source,
        previous_manual_group: None,
    }
}

fn allocate_sub_rule_name(base: &str, occupied: &mut HashSet<String>) -> String {
    if occupied.insert(base.to_string()) {
        return base.to_string();
    }
    let mut index = 1usize;
    loop {
        let candidate = format!("{base}_{index}");
        if occupied.insert(candidate.clone()) {
            return candidate;
        }
        index += 1;
    }
}

fn has_balanced_parens(value: &str) -> bool {
    let mut depth = 0isize;
    for byte in value.bytes() {
        if byte == b'(' {
            depth += 1;
        } else if byte == b')' {
            depth -= 1;
            if depth < 0 {
                return false;
            }
        }
    }
    depth == 0
}

fn escape_regex_pattern(input: &str) -> String {
    let mut out = String::with_capacity(input.len() + 8);
    for ch in input.chars() {
        if matches!(
            ch,
            '.' | '*' | '+' | '?' | '^' | '$' | '{' | '}' | '(' | ')' | '|' | '[' | ']' | '\\'
        ) {
            out.push('\\');
        }
        out.push(ch);
    }
    out
}

fn build_process_matcher_top_level(rule: &AppAccessRule, target: &str) -> String {
    let match_type = effective_app_access_match_type(rule);
    let is_path = match_type == AppAccessMatchType::ProcessPath;
    let value = resolve_rule_process_value(rule, match_type);
    if value.is_empty() {
        return String::new();
    }
    if !value.contains(',') {
        let action = if is_path {
            "PROCESS-PATH"
        } else {
            "PROCESS-NAME"
        };
        return format!("{action},{value},{target}");
    }
    let action = if is_path {
        "PROCESS-PATH-REGEX"
    } else {
        "PROCESS-NAME-REGEX"
    };
    format!("{action},^{}$,{target}", escape_regex_pattern(&value))
}

fn build_process_sub_rule_rule(rule: &AppAccessRule, sub_rule_name: &str) -> String {
    let match_type = effective_app_access_match_type(rule);
    let is_path = match_type == AppAccessMatchType::ProcessPath;
    let value = resolve_rule_process_value(rule, match_type);
    if value.is_empty() {
        return String::new();
    }
    if !value.contains(',') && has_balanced_parens(&value) {
        let action = if is_path {
            "PROCESS-PATH"
        } else {
            "PROCESS-NAME"
        };
        return format!("SUB-RULE,({action},{value}),{sub_rule_name}");
    }
    let safe_pattern = escape_regex_pattern(&value)
        .replace("\\(", ".")
        .replace("\\)", ".");
    let action = if is_path {
        "PROCESS-PATH-REGEX"
    } else {
        "PROCESS-NAME-REGEX"
    };
    format!("SUB-RULE,({action},^{safe_pattern}$),{sub_rule_name}")
}

struct SubRuleRewriter<'a, 'b> {
    classifier: &'a mut TargetClassifier<'b>,
    existing_sub_rules: &'a HashMap<String, Vec<String>>,
    occupied_names: HashSet<String>,
    cloned_name_map: HashMap<String, String>,
    generated_sub_rules: HashMap<String, Vec<String>>,
    root_sub_rule_name: String,
    fallback_proxy: String,
    keep_private_direct: bool,
}

impl SubRuleRewriter<'_, '_> {
    fn rewrite_rule_list(&mut self, source_rules: &[String], ensure_match: bool) -> Vec<String> {
        let mut out = Vec::with_capacity(source_rules.len() + usize::from(ensure_match));
        let mut has_match = false;
        for raw_rule in source_rules {
            let Some(parsed) = parse_raw_rule_fields(raw_rule) else {
                out.push(raw_rule.clone());
                continue;
            };
            if parsed.is_match {
                has_match = true;
                let kind = self.classifier.classify(&parsed.target);
                let should_rewrite = matches!(
                    kind,
                    RuleTargetKind::Direct | RuleTargetKind::Global | RuleTargetKind::Unknown
                ) || (self.classifier.defaults_to_direct_like(&parsed.target)
                    && parsed.target != self.fallback_proxy);
                out.push(if should_rewrite {
                    parsed.rebuild_with_target(&self.fallback_proxy)
                } else {
                    raw_rule.clone()
                });
                continue;
            }
            if parsed.is_sub_rule {
                let original_name = parsed.target.clone();
                if let Some(original_list) = self.existing_sub_rules.get(&original_name) {
                    let cloned_name = match self.cloned_name_map.get(&original_name) {
                        Some(existing) => existing.clone(),
                        None => {
                            let next = allocate_sub_rule_name(
                                &format!("{}__{original_name}", self.root_sub_rule_name),
                                &mut self.occupied_names,
                            );
                            self.cloned_name_map
                                .insert(original_name.clone(), next.clone());
                            self.generated_sub_rules.insert(next.clone(), Vec::new());
                            let rewritten = self.rewrite_rule_list(original_list, false);
                            self.generated_sub_rules.insert(next.clone(), rewritten);
                            next
                        }
                    };
                    out.push(parsed.rebuild_with_target(&cloned_name));
                } else {
                    out.push(raw_rule.clone());
                }
                continue;
            }
            let kind = self.classifier.classify(&parsed.target);
            if matches!(kind, RuleTargetKind::Direct | RuleTargetKind::Global) {
                if self.keep_private_direct
                    && kind == RuleTargetKind::Direct
                    && is_private_direct_rule(raw_rule)
                {
                    out.push(raw_rule.clone());
                } else {
                    out.push(parsed.rebuild_with_target(&self.fallback_proxy));
                }
            } else {
                out.push(raw_rule.clone());
            }
        }
        if ensure_match && !has_match {
            out.push(format!("MATCH,{}", self.fallback_proxy));
        }
        out
    }
}

pub struct AppAccessBuildRequest<'a> {
    pub config: &'a AppAccessControlConfig,
    pub platform_key: &'a str,
    pub effective_rules: &'a [String],
    pub existing_sub_rules: &'a HashMap<String, Vec<String>>,
    pub proxy_group_defs: &'a [Map<String, Value>],
    pub proxy_names: &'a [String],
    pub manual_group: Option<&'a str>,
    pub override_match_target: Option<&'a str>,
}

pub fn build_app_access_control_rules(req: &AppAccessBuildRequest<'_>) -> BuiltAppAccessRules {
    let config = req.config;
    let platform_key = req.platform_key;
    let effective_rules = req.effective_rules;
    let existing_sub_rules = req.existing_sub_rules;
    let proxy_group_defs = req.proxy_group_defs;
    let proxy_names = req.proxy_names;
    let manual_group = req.manual_group;
    let override_match_target = req.override_match_target;
    let candidates = list_usable_proxy_fallback_candidates(proxy_group_defs, proxy_names);
    let resolution = resolve_proxy_fallback_group(
        proxy_group_defs,
        proxy_names,
        effective_rules,
        manual_group,
        override_match_target,
    );
    let auto_fallback_group = if resolution.source == ProxyFallbackSource::Manual {
        let mut classifier = TargetClassifier::new(proxy_group_defs, proxy_names);
        detect_auto_fallback_group(
            &mut classifier,
            proxy_group_defs,
            proxy_names,
            effective_rules,
            override_match_target,
        )
    } else {
        resolution.group.clone()
    };

    let platform_rules = config.rules_for(platform_key);
    let has_proxy_entries = platform_rules
        .iter()
        .any(|item| item.action == AppAccessAction::Proxy);
    if !config.is_effective() || platform_rules.is_empty() {
        return BuiltAppAccessRules {
            prepend_rules: Vec::new(),
            sub_rules: HashMap::new(),
            resolution,
            has_proxy_entries,
            candidates,
            auto_fallback_group,
        };
    }

    let mut prepend = Vec::new();
    for entry in platform_rules
        .iter()
        .filter(|r| r.action == AppAccessAction::Reject)
    {
        let rule = build_process_matcher_top_level(entry, "REJECT");
        if !rule.is_empty() {
            prepend.push(rule);
        }
    }
    for entry in platform_rules
        .iter()
        .filter(|r| r.action == AppAccessAction::Direct)
    {
        let rule = build_process_matcher_top_level(entry, "DIRECT");
        if !rule.is_empty() {
            prepend.push(rule);
        }
    }

    let mut generated_sub_rules = HashMap::new();
    let proxy_entries: Vec<&AppAccessRule> = platform_rules
        .iter()
        .filter(|r| r.action == AppAccessAction::Proxy)
        .collect();
    if let (false, Some(fallback_proxy)) = (proxy_entries.is_empty(), resolution.group.clone()) {
        let mut occupied: HashSet<String> = existing_sub_rules.keys().cloned().collect();
        let root_name = allocate_sub_rule_name(DEFAULT_FORCE_PROXY_SUB_RULE_NAME, &mut occupied);
        let mut classifier = TargetClassifier::new(proxy_group_defs, proxy_names);
        let mut rewriter = SubRuleRewriter {
            classifier: &mut classifier,
            existing_sub_rules,
            occupied_names: occupied,
            cloned_name_map: HashMap::new(),
            generated_sub_rules: HashMap::new(),
            root_sub_rule_name: root_name.clone(),
            fallback_proxy,
            keep_private_direct: config.keep_private_direct,
        };
        let root_rules = rewriter.rewrite_rule_list(effective_rules, true);
        rewriter
            .generated_sub_rules
            .insert(root_name.clone(), root_rules);
        generated_sub_rules = rewriter.generated_sub_rules;
        for entry in proxy_entries {
            let rule = build_process_sub_rule_rule(entry, &root_name);
            if !rule.is_empty() {
                prepend.push(rule);
            }
        }
    }

    BuiltAppAccessRules {
        prepend_rules: prepend,
        sub_rules: generated_sub_rules,
        resolution,
        has_proxy_entries,
        candidates,
        auto_fallback_group,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn classifies_private_rules_and_picks_primary_group() {
        assert!(is_private_direct_rule("GEOIP,private,DIRECT"));
        assert!(is_private_direct_rule("IP-CIDR,192.168.1.0/24,DIRECT"));
        assert!(!is_private_direct_rule("IP-CIDR,192.168.0.0/15,DIRECT"));
        assert!(is_private_direct_rule("IP-CIDR6,fc00::/7,DIRECT"));
        assert!(is_private_direct_rule("DOMAIN-SUFFIX,home.arpa,DIRECT"));

        let groups = vec![
            json!({"name": "自动选择", "type": "url-test", "proxies": ["HK1"]})
                .as_object()
                .cloned()
                .unwrap(),
            json!({"name": "节点选择", "type": "select", "proxies": ["自动选择", "HK1"]})
                .as_object()
                .cloned()
                .unwrap(),
            json!({"name": "全球直连", "type": "select", "proxies": ["DIRECT"]})
                .as_object()
                .cloned()
                .unwrap(),
        ];
        let res = resolve_proxy_fallback_group(&groups, &["HK1".into()], &[], None, None);
        assert_eq!(res.group.as_deref(), Some("节点选择"));
        assert_eq!(res.source, ProxyFallbackSource::Auto);
    }

    #[test]
    fn builds_sub_rule_keeping_private_direct() {
        let cfg = AppAccessControlConfig {
            enable: true,
            paused: false,
            keep_private_direct: true,
            rules_by_platform: HashMap::from([(
                "windows".to_string(),
                vec![AppAccessRule {
                    id: "1".into(),
                    action: AppAccessAction::Proxy,
                    match_type: AppAccessMatchType::ProcessName,
                    display_name: "app".into(),
                    process_name: "foo(bar.exe".into(),
                    process_path: String::new(),
                }],
            )]),
        };
        let groups = vec![json!({"name": "Proxy", "type": "select", "proxies": ["N1"]})
            .as_object()
            .cloned()
            .unwrap()];
        let rules = vec![
            "GEOIP,private,DIRECT".to_string(),
            "DOMAIN-SUFFIX,cn,DIRECT".to_string(),
            "MATCH,DIRECT".to_string(),
        ];
        let built = build_app_access_control_rules(&AppAccessBuildRequest {
            config: &cfg,
            platform_key: "windows",
            effective_rules: &rules,
            existing_sub_rules: &HashMap::new(),
            proxy_group_defs: &groups,
            proxy_names: &["N1".into()],
            manual_group: None,
            override_match_target: None,
        });
        assert_eq!(
            built.prepend_rules,
            vec!["SUB-RULE,(PROCESS-NAME-REGEX,^foo.bar\\.exe$),flclash_force_proxy"]
        );
        let sub = built.sub_rules.get(DEFAULT_FORCE_PROXY_SUB_RULE_NAME).unwrap();
        assert_eq!(sub[0], "GEOIP,private,DIRECT");
        assert_eq!(sub[1], "DOMAIN-SUFFIX,cn,Proxy");
        assert_eq!(sub[2], "MATCH,Proxy");
    }
}
