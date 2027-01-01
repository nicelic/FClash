// DO NOT EDIT. This is code generated via package:intl/generate_localized.dart
// This is a library that provides messages for a zh_CN locale. All the
// messages from the main program should be duplicated here with the same
// function name.

// Ignore issues from commonly used lints in this file.
// ignore_for_file:unnecessary_brace_in_string_interps, unnecessary_new
// ignore_for_file:prefer_single_quotes,comment_references, directives_ordering
// ignore_for_file:annotate_overrides,prefer_generic_function_type_aliases
// ignore_for_file:unused_import, file_names, avoid_escaping_inner_quotes
// ignore_for_file:unnecessary_string_interpolations, unnecessary_string_escapes

import 'package:intl/intl.dart';
import 'package:intl/message_lookup_by_library.dart';

final messages = new MessageLookup();

typedef String MessageIfAbsent(String messageStr, List<dynamic> args);

class MessageLookup extends MessageLookupByLibrary {
  String get localeName => 'zh_CN';

  static String m0(name) => "已添加 ${name}";

  static String m1(name) => "确定清除“${name}”的 IP/域名统计吗？";

  static String m2(value) => "已复制：${value}";

  static String m3(name) => "已清除“${name}”的 IP/域名统计";

  static String m4(previous) => "原分组 ${previous} 已失效且无法自动识别，“代理”访问控制暂未生效，请手动选择";

  static String m5(previous, next) => "原分组 ${previous} 已失效，已自动替换为 ${next}";

  static String m6(count) => "确定将当前平台已设置的 ${count} 条规则恢复为默认吗？不会清除进程列表和流量统计。";

  static String m7(count) => "已将 ${count} 条规则重置为默认";

  static String m8(count) => "已捕获 ${count} 次";

  static String m9(days) => "每 ${days} 天";

  static String m10(count, skipped) => "将添加 ${count} 项，跳过 ${skipped} 项已存在";

  static String m11(detail) => "清除数据失败：${detail}";

  static String m12(homeDir) =>
      "应用数据目录（${homeDir}）不存在或为符号链接/目录联接，concord 无法安全初始化。";

  static String m13(path, homeDir) =>
      "concord 无法访问位于应用数据目录（${homeDir}）之外的文件：${path}。";

  static String m14(path) =>
      "concord 拒绝访问 ${path}。请检查数据目录内是否存在符号链接、目录联接或硬链接，或尝试重新授权 Helper 服务。";

  static String m15(path) => "concord 拒绝穿过符号链接或目录联接：${path}。";

  static String m16(code) =>
      "Windows 拒绝运行 FlClashCore.exe（错误 ${code}）。智能应用控制、AppLocker 等应用控制策略会拦截未签名程序，请在该策略中放行 FlClash 或关闭策略后重试。";

  static String m17(name) =>
      "应用连续两次未能完成启动。为打断崩溃循环，已取消选中配置 ${name}，并跳过本次自动配置，你可以随时重新选中它。";

  static String m18(url) => "是否要通过 ${url} 创建配置？";

  static String m19(message) => "内核无法解析该代理：${message}";

  static String m20(proxy, target) =>
      "${proxy} 经 ${target} 拨号，而 ${target} 又会回到 ${proxy}，形成环路";

  static String m21(name) => "名称 ${name} 已被其他代理或策略组使用";

  static String m22(path) => "策略组之间存在循环引用：${path}";

  static String m23(name) => "空组兜底只能是代理，${name} 不存在或是策略组";

  static String m24(name, message) => "${name}不是有效的正则：${message}";

  static String m25(name) => "拨号代理 ${name} 不存在";

  static String m26(names) => "以下代理集不存在：${names}";

  static String m27(names) => "以下代理或策略不存在：${names}";

  static String m28(name) => "${name} 是内置策略名，不能在此使用";

  static String m29(count) => "${count} 项存在问题，应用配置可能失败";

  static String m30(count) => "${count} 天前";

  static String m31(count) => "${count} 天前";

  static String m32(label) => "确定删除选中的${label}吗？";

  static String m33(label) => "确定删除当前${label}吗？";

  static String m34(label) => "${label}详情";

  static String m35(name) => "经 ${name} 拨号会绕回使用它的代理，连接已中止";

  static String m36(label) => "${label}不能为空";

  static String m37(label) => "${label}当前已存在";

  static String m38(count) => "${count} 项失败";

  static String m39(label, message) => "${label}：${message}";

  static String m40(name) => "${name} 已是最新版本";

  static String m41(name) => "${name} 已更新";

  static String m42(action) => "已被“${action}”使用，保存后将移到这里";

  static String m43(modifiers) => "至少包含 ${modifiers} 中的一个";

  static String m44(count) => "${count} 小时前";

  static String m45(count) => "${count} 小时前";

  static String m46(count) => "${count} 小时";

  static String m47(target) => "${target} 是一个无效的策略";

  static String m48(proxyName) => "${proxyName} 是一个无效的代理";

  static String m49(providerName) => "${providerName} 是一个无效的代理集";

  static String m50(ruleSet) => "${ruleSet} 不是有效的规则集";

  static String m51(subRule) => "${subRule} 是一个无效的SUB_RULE";

  static String m52(score) => "基于当前 IP 的直接流量观测，欺诈评分为 ${score}。";

  static String m53(score, isp) =>
      "当前 IP 暂无直接流量样本，参考所属网络 ${isp} 的整体风险评分为 ${score}。";

  static String m54(count) => "${count} 项";

  static String m55(line, message) => "第 ${line} 行：${message}";

  static String m56(appName) =>
      "1. 打开 系统设置 > 隐私与安全性\n2. 选择 定位服务\n3. 在右侧列表中找到并勾选 ${appName}\n\n完成设置后，返回应用即可正常使用。感谢您的配合。";

  static String m57(label, max) => "${label}最多${max}个字符";

  static String m58(size) => "已释放 ${size}";

  static String m59(count) => "${count} 分钟前";

  static String m60(count) => "${count} 分钟前";

  static String m61(count) => "${count} 个月前";

  static String m62(count) => "${count} 个月前";

  static String m63(code) => "服务器拒绝访问（HTTP ${code}），链接可能已过期或凭据有误";

  static String m64(code) => "服务器拒绝了请求（HTTP ${code}）";

  static String m65(code) => "该地址下没有内容（HTTP ${code}），请确认链接是否正确";

  static String m66(detail) => "网络请求失败：${detail}";

  static String m67(code) => "服务器出现问题（HTTP ${code}），请稍后再试";

  static String m68(label) => "暂无${label}";

  static String m69(label, min, max) => "${label}必须在 ${min} 到 ${max} 之间";

  static String m70(label) => "${label}必须为数字";

  static String m71(profile) => "已清除 ${profile} 的对应出站覆写并热重载";

  static String m72(max) => "请输入 0–${max} 的整数";

  static String m73(profile, modified, matched) =>
      "已应用到 ${profile}（修改 ${modified} / 匹配 ${matched}）";

  static String m74(label) => "${label} 必须在 1024 到 49151 之间";

  static String m75(count, matched) => "已设 ${count} 项 · 匹配 ${matched} 个节点";

  static String m76(protocol) => "确定删除 ${protocol} 的参数修改规则？删除后将自动热重载并还原为原始配置值。";

  static String m77(max) => "超出允许范围（最大 ${max}）";

  static String m78(value) => "纯整数，留空或填 0 不生成（内核参考 ${value}）";

  static String m79(value) => "单位 ms，留空或填 0 不生成（内核参考 ${value}）";

  static String m80(value) => "单位 MiB，留空或填 0 不生成（内核参考 ${value}）";

  static String m81(bytes) => "→ ${bytes} B";

  static String m82(mbps) => "→ ${mbps} Mbps";

  static String m83(rounded, mbps) => "按 ${rounded} MB/s → ${mbps} Mbps（四舍五入）";

  static String m84(count) => "${count} 个协议规则";

  static String m85(modified, matched) =>
      "已更新 ${modified} / ${matched} 个节点并热重载配置";

  static String m86(profile, modified, matched) =>
      "${profile}：已更新 ${modified} / ${matched} 个节点并热重载配置";

  static String m87(matched) => "规则已保存（匹配 ${matched} 个节点，文件无需改动）";

  static String m88(profile, matched) =>
      "${profile}：规则已保存（匹配 ${matched} 个节点，文件无需改动）并热重载";

  static String m89(profile, modified, matched) =>
      "已更新 ${profile}（${modified} / ${matched} 个节点），并已通知引用配置刷新";

  static String m90(profile) => "热重载失败，已回滚 ${profile} 的配置文件与规则";

  static String m91(count) => "+${count} 个外部源待拉取";

  static String m92(label, profiles) =>
      "${label} 仍被 ${profiles} 使用，删除后这些配置会异常。确定删除吗？";

  static String m93(count, label) =>
      "${Intl.plural(count, other: '${label} 个代理')}";

  static String m94(name, count) => "${name} 等 ${count} 个代理";

  static String m95(removed) =>
      "以下代理将被删除：${removed}。改了名字的行按新代理处理，自定义配置中对被删除代理的引用会标为缺失。确定应用吗？";

  static String m96(removed, added) =>
      "以下代理将被删除：${removed}。以下代理将新增：${added}。改了名字的行按新代理处理，自定义配置中对被删除代理的引用会标为缺失。确定应用吗？";

  static String m97(count) => "同时应用到当前配置的 ${count} 条链式代理";

  static String m98(names) => "以下链式代理已无可用节点并自动移除：${names}。";

  static String m99(max) => "多跳组合总数不能超过 ${max} 个，请减少部分跳的节点数。";

  static String m100(name, detail) => "${name}（派生节点名与 ${detail} 冲突）";

  static String m101(name) => "${name}（链式代理重名）";

  static String m102(name, detail) => "${name}（去除首尾空白后存在重名节点：${detail}）";

  static String m103(name) => "${name}（保留名称或内部前缀）";

  static String m104(name) => "${name}（与现有分组同名）";

  static String m105(name) => "${name}（与现有节点同名）";

  static String m106(count) => "${count} 个链式配置";

  static String m107(name) => "确定删除链式代理“${name}”并清理相关选中记录？";

  static String m108(count) => "预计生成约 ${count} 个派生节点，数量较多会拖慢单轮探测。";

  static String m109(hops) => "${hops} 跳";

  static String m110(current, max) => "${current}/${max} 跳";

  static String m111(max) => "单条链式代理最多支持 ${max} 跳。";

  static String m112(details) => "检测到链式代理名称冲突：${details}。";

  static String m113(details) => "已移除以下失效节点：${details}。";

  static String m114(field) => "${field}必须为非负整数";

  static String m115(index) => "中转节点 ${index}";

  static String m116(count, names) => "有 ${count} 条附加规则仍引用已删除的链式代理（${names}）。";

  static String m117(error) => "脚本执行失败，已跳过链式代理自动清理：${error}";

  static String m118(count) => "已选 ${count} 个";

  static String m119(count) => "本次订阅仅返回 ${count} 个节点且与现有链式代理无交集，已跳过自动清理。";

  static String m120(label) =>
      "${label} 仍被当前配置的规则、策略组、拨号代理、DNS 或 NTP 引用，删除后这些引用会失效。确定删除吗？";

  static String m121(count, label) =>
      "${Intl.plural(count, other: '${label} 条规则')}";

  static String m122(appName) => "${appName}（安全模式）";

  static String m123(count) => "${count} 秒";

  static String m124(count) => "${count} 项生效";

  static String m125(count) => "已选择 ${count} 项";

  static String m126(time) => "检测于 ${time}";

  static String m127(count) => "${count} 项设置";

  static String m128(link) => "无法从 ${link} 中读取代理";

  static String m129(label) => "${label}只能是一项";

  static String m130(current, target) =>
      "确定要从 ${current} 切换到 ${target} 吗？切换时将先断开当前 VPN/代理连接，并重启应用以彻底释放旧内核资源。";

  static String m131(current, target) =>
      "确定要从 ${current} 切换到 ${target} 吗？切换时将先断开当前代理连接、停止并退出旧内核进程，再启动新内核。";

  static String m132(error) => "切换内核失败：${error}";

  static String m133(target) => "已切换至 ${target}";

  static String m134(label) => "${label}必须为URL";

  static String m135(count) => "${count} 年前";

  static String m136(count) => "${count} 年前";

  final messages = _notInlinedMessages(_notInlinedMessages);
  static Map<String, Function> _notInlinedMessages(_) => <String, Function>{
    "about": MessageLookupByLibrary.simpleMessage("关于"),
    "accessControl": MessageLookupByLibrary.simpleMessage("访问控制"),
    "accessControlAddExecutable": MessageLookupByLibrary.simpleMessage(
      "添加可执行文件",
    ),
    "accessControlAddProcessName": MessageLookupByLibrary.simpleMessage(
      "手动输入进程名",
    ),
    "accessControlAddedProcess": m0,
    "accessControlAllowDesc": MessageLookupByLibrary.simpleMessage(
      "只允许选中应用进入VPN",
    ),
    "accessControlAndroidVpnHint": MessageLookupByLibrary.simpleMessage(
      "Android 按应用包名匹配仅在 VPN 模式下生效",
    ),
    "accessControlClearEndpointStats": MessageLookupByLibrary.simpleMessage(
      "清除IP/域名统计",
    ),
    "accessControlClearEndpointStatsConfirm":
        MessageLookupByLibrary.simpleMessage(
          "确定清除所有进程和应用的 IP/域名统计吗？不会影响流量统计和已配置的访问控制规则。",
        ),
    "accessControlClearHistory": MessageLookupByLibrary.simpleMessage(
      "清理未配置历史",
    ),
    "accessControlClearTrafficStats": MessageLookupByLibrary.simpleMessage(
      "清除流量统计",
    ),
    "accessControlClearTrafficStatsConfirm":
        MessageLookupByLibrary.simpleMessage(
          "确定清除所有进程和应用的流量统计吗？不会影响已配置的访问控制规则。",
        ),
    "accessControlDesc": MessageLookupByLibrary.simpleMessage("配置应用访问代理"),
    "accessControlDisabledAndPausedDesc": MessageLookupByLibrary.simpleMessage(
      "应用访问控制已关闭（已暂停，开启后需手动恢复）",
    ),
    "accessControlDisabledDesc": MessageLookupByLibrary.simpleMessage(
      "应用访问控制已关闭",
    ),
    "accessControlDisplayFilter": MessageLookupByLibrary.simpleMessage("显示过滤"),
    "accessControlEmptyAndroid": MessageLookupByLibrary.simpleMessage(
      "未找到匹配的应用",
    ),
    "accessControlEmptyAndroidFindProcess":
        MessageLookupByLibrary.simpleMessage(
          "暂无已捕获应用。请开启 VPN 和查找进程，并让流量经过本软件。",
        ),
    "accessControlEmptyDesktop": MessageLookupByLibrary.simpleMessage(
      "暂无已捕获进程。请开启查找进程并让流量经过本软件，或手动添加可执行文件。",
    ),
    "accessControlEndpointStatsCleared": MessageLookupByLibrary.simpleMessage(
      "已清除IP/域名统计",
    ),
    "accessControlEndpointsClearData": MessageLookupByLibrary.simpleMessage(
      "清除数据",
    ),
    "accessControlEndpointsClearDataConfirm": m1,
    "accessControlEndpointsCopied": m2,
    "accessControlEndpointsCopy": MessageLookupByLibrary.simpleMessage("复制"),
    "accessControlEndpointsDataCleared": m3,
    "accessControlEndpointsDomainColumn": MessageLookupByLibrary.simpleMessage(
      "域名",
    ),
    "accessControlEndpointsEmpty": MessageLookupByLibrary.simpleMessage("暂无记录"),
    "accessControlEndpointsIpColumn": MessageLookupByLibrary.simpleMessage(
      "IP",
    ),
    "accessControlEndpointsLimitBoth": MessageLookupByLibrary.simpleMessage(
      "IP 和域名数量均已达上限（各 65535），将自动淘汰连接次数最少且最久未访问的条目",
    ),
    "accessControlEndpointsLimitDomain": MessageLookupByLibrary.simpleMessage(
      "域名数量已达上限（65535），将自动淘汰连接次数最少且最久未访问的条目",
    ),
    "accessControlEndpointsLimitIp": MessageLookupByLibrary.simpleMessage(
      "IP 数量已达上限（65535），将自动淘汰连接次数最少且最久未访问的条目",
    ),
    "accessControlEndpointsNextPage": MessageLookupByLibrary.simpleMessage(
      "下一页",
    ),
    "accessControlEndpointsPageInputHint": MessageLookupByLibrary.simpleMessage(
      "页码",
    ),
    "accessControlEndpointsPrevPage": MessageLookupByLibrary.simpleMessage(
      "上一页",
    ),
    "accessControlEndpointsSort": MessageLookupByLibrary.simpleMessage("排序方式"),
    "accessControlEndpointsSortCountAsc": MessageLookupByLibrary.simpleMessage(
      "连接次数升序",
    ),
    "accessControlEndpointsSortCountDesc": MessageLookupByLibrary.simpleMessage(
      "连接次数降序",
    ),
    "accessControlEndpointsSortNameAsc": MessageLookupByLibrary.simpleMessage(
      "名称升序 (A-Z)",
    ),
    "accessControlEndpointsSortNameDesc": MessageLookupByLibrary.simpleMessage(
      "名称降序 (Z-A)",
    ),
    "accessControlEndpointsSortRecentAsc": MessageLookupByLibrary.simpleMessage(
      "最早访问优先",
    ),
    "accessControlEndpointsSortRecentDesc":
        MessageLookupByLibrary.simpleMessage("最近访问优先"),
    "accessControlFallbackAuto": MessageLookupByLibrary.simpleMessage("自动识别"),
    "accessControlFallbackAutoTag": MessageLookupByLibrary.simpleMessage(
      "已从当前配置自动识别",
    ),
    "accessControlFallbackGroup": MessageLookupByLibrary.simpleMessage(
      "代理兜底分组",
    ),
    "accessControlFallbackManual": MessageLookupByLibrary.simpleMessage(
      "当前配置已手动指定",
    ),
    "accessControlFallbackMissing": MessageLookupByLibrary.simpleMessage(
      "未找到可用代理分组，“代理”访问控制暂未生效，请手动选择",
    ),
    "accessControlFallbackMissingWithPrevious": m4,
    "accessControlFallbackReplaced": m5,
    "accessControlFilterNonInternetApps": MessageLookupByLibrary.simpleMessage(
      "过滤无联网权限应用",
    ),
    "accessControlFilterSystemApps": MessageLookupByLibrary.simpleMessage(
      "过滤系统应用",
    ),
    "accessControlFilterTotalTraffic": MessageLookupByLibrary.simpleMessage(
      "总流量(默认)",
    ),
    "accessControlKeepPrivateDirect": MessageLookupByLibrary.simpleMessage(
      "代理模式下保留局域网直连",
    ),
    "accessControlLegacyVpnBypass": MessageLookupByLibrary.simpleMessage(
      "高级：VPN 绕过",
    ),
    "accessControlManualEntry": MessageLookupByLibrary.simpleMessage("手动添加"),
    "accessControlMatchName": MessageLookupByLibrary.simpleMessage("进程名"),
    "accessControlMatchPath": MessageLookupByLibrary.simpleMessage("路径"),
    "accessControlNotAllowDesc": MessageLookupByLibrary.simpleMessage(
      "选中应用将会被排除在VPN之外",
    ),
    "accessControlPause": MessageLookupByLibrary.simpleMessage("暂停"),
    "accessControlPausedDesc": MessageLookupByLibrary.simpleMessage(
      "应用访问控制已暂停",
    ),
    "accessControlReject": MessageLookupByLibrary.simpleMessage("拒绝"),
    "accessControlRequiresFindProcess": MessageLookupByLibrary.simpleMessage(
      "查找进程已关闭，访问控制与进程统计不会生效",
    ),
    "accessControlRequiresRuleMode": MessageLookupByLibrary.simpleMessage(
      "访问控制规则仅在规则模式下生效",
    ),
    "accessControlResetRules": MessageLookupByLibrary.simpleMessage("重置规则"),
    "accessControlResetRulesConfirm": m6,
    "accessControlResume": MessageLookupByLibrary.simpleMessage("恢复"),
    "accessControlRuleSavedInactive": MessageLookupByLibrary.simpleMessage(
      "规则已保存，当前访问控制未生效",
    ),
    "accessControlRulesReset": m7,
    "accessControlSeenCount": m8,
    "accessControlSelect": MessageLookupByLibrary.simpleMessage("选择"),
    "accessControlSettings": MessageLookupByLibrary.simpleMessage("访问控制设置"),
    "accessControlSource": MessageLookupByLibrary.simpleMessage("列表来源"),
    "accessControlSourceAppList": MessageLookupByLibrary.simpleMessage(
      "授权应用列表",
    ),
    "accessControlSourceFindProcess": MessageLookupByLibrary.simpleMessage(
      "查找进程",
    ),
    "accessControlTrafficResetCustom": MessageLookupByLibrary.simpleMessage(
      "自定义天数",
    ),
    "accessControlTrafficResetCycle": MessageLookupByLibrary.simpleMessage(
      "流量重置周期",
    ),
    "accessControlTrafficResetDays": m9,
    "accessControlTrafficResetDaysLabel": MessageLookupByLibrary.simpleMessage(
      "天数",
    ),
    "accessControlTrafficResetInvalidDays":
        MessageLookupByLibrary.simpleMessage("请输入 1 到 3650 之间的整数天数"),
    "accessControlTrafficResetNever": MessageLookupByLibrary.simpleMessage(
      "不自动重置",
    ),
    "accessControlTrafficStatsCleared": MessageLookupByLibrary.simpleMessage(
      "已清除流量统计",
    ),
    "account": MessageLookupByLibrary.simpleMessage("账号"),
    "action": MessageLookupByLibrary.simpleMessage("操作"),
    "actionDelayTest": MessageLookupByLibrary.simpleMessage("测试全部延迟"),
    "actionDirectMode": MessageLookupByLibrary.simpleMessage("直连模式"),
    "actionGlobalMode": MessageLookupByLibrary.simpleMessage("全局模式"),
    "actionMode": MessageLookupByLibrary.simpleMessage("切换模式"),
    "actionProxy": MessageLookupByLibrary.simpleMessage("系统代理"),
    "actionRuleMode": MessageLookupByLibrary.simpleMessage("规则模式"),
    "actionStart": MessageLookupByLibrary.simpleMessage("启动/停止"),
    "actionTun": MessageLookupByLibrary.simpleMessage("虚拟网卡"),
    "actionUpdateProfiles": MessageLookupByLibrary.simpleMessage("更新全部配置"),
    "actionView": MessageLookupByLibrary.simpleMessage("显示/隐藏"),
    "add": MessageLookupByLibrary.simpleMessage("添加"),
    "addCustomProxy": MessageLookupByLibrary.simpleMessage("添加代理"),
    "addFilters": MessageLookupByLibrary.simpleMessage("添加筛选"),
    "addNodes": MessageLookupByLibrary.simpleMessage("添加节点"),
    "addOverrideEntry": MessageLookupByLibrary.simpleMessage("添加覆写项"),
    "addProfile": MessageLookupByLibrary.simpleMessage("添加配置"),
    "addProxyGroup": MessageLookupByLibrary.simpleMessage("添加策略组"),
    "addProxyProviders": MessageLookupByLibrary.simpleMessage("添加代理集"),
    "addRule": MessageLookupByLibrary.simpleMessage("添加规则"),
    "addSettingEntry": MessageLookupByLibrary.simpleMessage("添加设置项"),
    "addSsid": MessageLookupByLibrary.simpleMessage("添加SSID"),
    "addSubLink": MessageLookupByLibrary.simpleMessage("添加副链接"),
    "addSubProfile": MessageLookupByLibrary.simpleMessage("添加副配置"),
    "addWidget": MessageLookupByLibrary.simpleMessage("添加组件"),
    "addedRules": MessageLookupByLibrary.simpleMessage("附加规则"),
    "additionalParameters": MessageLookupByLibrary.simpleMessage("附加参数"),
    "additionalPrefix": MessageLookupByLibrary.simpleMessage("名称前缀"),
    "additionalSuffix": MessageLookupByLibrary.simpleMessage("名称后缀"),
    "address": MessageLookupByLibrary.simpleMessage("地址"),
    "addressHelp": MessageLookupByLibrary.simpleMessage("WebDAV服务器地址"),
    "addressTip": MessageLookupByLibrary.simpleMessage("请输入有效的WebDAV地址"),
    "advancedConfig": MessageLookupByLibrary.simpleMessage("进阶配置"),
    "advancedConfigDesc": MessageLookupByLibrary.simpleMessage(
      "网络、DNS、附加规则与脚本",
    ),
    "ageEncryptedProfile": MessageLookupByLibrary.simpleMessage("配置已加密"),
    "ageSecretKey": MessageLookupByLibrary.simpleMessage("age 私钥"),
    "ageSecretKeyRequiredTip": MessageLookupByLibrary.simpleMessage(
      "该配置已用 age 加密，需要 age 私钥才能解密",
    ),
    "agree": MessageLookupByLibrary.simpleMessage("同意"),
    "allowBypass": MessageLookupByLibrary.simpleMessage("允许应用绕过VPN"),
    "allowLan": MessageLookupByLibrary.simpleMessage("局域网代理"),
    "allowedIps": MessageLookupByLibrary.simpleMessage("允许的 IP"),
    "app": MessageLookupByLibrary.simpleMessage("应用"),
    "appAccessControl": MessageLookupByLibrary.simpleMessage("应用访问控制"),
    "appIconDesign": MessageLookupByLibrary.simpleMessage("应用图标设计"),
    "appProxiesEmpty": MessageLookupByLibrary.simpleMessage("暂无本地代理"),
    "appendSystemDns": MessageLookupByLibrary.simpleMessage("追加系统DNS"),
    "authentication": MessageLookupByLibrary.simpleMessage("认证"),
    "authenticationDesc": MessageLookupByLibrary.simpleMessage(
      "认证开启后，使用本地代理端口需要账号密码。",
    ),
    "authenticationSystemProxyDesc": MessageLookupByLibrary.simpleMessage(
      "认证启用时，系统代理不生效。",
    ),
    "authorize": MessageLookupByLibrary.simpleMessage("授权"),
    "authorized": MessageLookupByLibrary.simpleMessage("已授权"),
    "auto": MessageLookupByLibrary.simpleMessage("自动"),
    "autoCheckUpdate": MessageLookupByLibrary.simpleMessage("自动检查更新"),
    "autoCloseConnections": MessageLookupByLibrary.simpleMessage("自动关闭连接"),
    "autoCloseConnectionsDesc": MessageLookupByLibrary.simpleMessage(
      "自动关闭连接会在切换代理后断开已有连接。",
    ),
    "autoLaunch": MessageLookupByLibrary.simpleMessage("自启动"),
    "autoPollInterval": MessageLookupByLibrary.simpleMessage("自动轮询时间"),
    "autoPollIntervalInvalid": MessageLookupByLibrary.simpleMessage(
      "请输入 30–2592000 之间的正整数",
    ),
    "autoRoute": MessageLookupByLibrary.simpleMessage("自动路由"),
    "autoRun": MessageLookupByLibrary.simpleMessage("自动运行"),
    "autoRunDesc": MessageLookupByLibrary.simpleMessage("自动运行会在打开应用时启动代理。"),
    "autoSetSystemDns": MessageLookupByLibrary.simpleMessage("自动设置系统DNS"),
    "autoUpdate": MessageLookupByLibrary.simpleMessage("自动更新"),
    "autoUpdateInterval": MessageLookupByLibrary.simpleMessage("自动更新间隔（分钟）"),
    "back": MessageLookupByLibrary.simpleMessage("返回"),
    "backup": MessageLookupByLibrary.simpleMessage("备份"),
    "backupAndRestore": MessageLookupByLibrary.simpleMessage("备份与恢复"),
    "backupAndRestoreDesc": MessageLookupByLibrary.simpleMessage(
      "通过WebDAV或者文件同步数据",
    ),
    "backupFromNewerVersion": MessageLookupByLibrary.simpleMessage(
      "该备份来自更高版本的应用，请先更新应用再恢复",
    ),
    "backupSuccess": MessageLookupByLibrary.simpleMessage("备份成功"),
    "basicInfo": MessageLookupByLibrary.simpleMessage("基础信息"),
    "basicStrategy": MessageLookupByLibrary.simpleMessage("基础策略"),
    "batchAdd": MessageLookupByLibrary.simpleMessage("批量添加"),
    "batchImport": MessageLookupByLibrary.simpleMessage("批量导入"),
    "batchLinkInputTip": MessageLookupByLibrary.simpleMessage("每行一个链接"),
    "batchListInputTip": MessageLookupByLibrary.simpleMessage("每行一项，也可用逗号分隔"),
    "batchMapInputTip": MessageLookupByLibrary.simpleMessage("每行一条，键和值之间用空格分隔"),
    "batchPreviewTip": m10,
    "batchUrlInputTip": MessageLookupByLibrary.simpleMessage("每行一个URL"),
    "batteryOptimizationDesc": MessageLookupByLibrary.simpleMessage(
      "忽略电池优化可保证应用在后台运行。",
    ),
    "bind": MessageLookupByLibrary.simpleMessage("绑定"),
    "blacklistMode": MessageLookupByLibrary.simpleMessage("黑名单模式"),
    "blockConnection": MessageLookupByLibrary.simpleMessage("阻止连接"),
    "bypassDomain": MessageLookupByLibrary.simpleMessage("排除域名"),
    "bypassDomainDesc": MessageLookupByLibrary.simpleMessage(
      "排除域名仅在系统代理启用时生效。",
    ),
    "bypassPrivateRoute": MessageLookupByLibrary.simpleMessage("绕过私有路由地址"),
    "bypassPrivateRouteDesc": MessageLookupByLibrary.simpleMessage(
      "开启绕过私有路由地址后，局域网、回环和组播地址不经过虚拟网卡。",
    ),
    "cache": MessageLookupByLibrary.simpleMessage("缓存"),
    "cacheAlgorithm": MessageLookupByLibrary.simpleMessage("缓存算法"),
    "cacheCorrupt": MessageLookupByLibrary.simpleMessage("缓存已损坏，是否清空？"),
    "cacheMaxSize": MessageLookupByLibrary.simpleMessage("缓存大小"),
    "cameraPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "请在系统设置中允许访问相机以扫描二维码，或从相册选择二维码图片。",
    ),
    "cameraPermissionRequired": MessageLookupByLibrary.simpleMessage("需要相机权限"),
    "cameraUnavailable": MessageLookupByLibrary.simpleMessage("相机不可用"),
    "cancel": MessageLookupByLibrary.simpleMessage("取消"),
    "cancelSelectAll": MessageLookupByLibrary.simpleMessage("取消全选"),
    "cannotSave": MessageLookupByLibrary.simpleMessage("无法保存"),
    "changeProxyFailedTip": MessageLookupByLibrary.simpleMessage(
      "切换代理失败，已恢复上一次的选择",
    ),
    "changelogBreaking": MessageLookupByLibrary.simpleMessage("重大变更"),
    "changelogFeatures": MessageLookupByLibrary.simpleMessage("新功能"),
    "changelogFixes": MessageLookupByLibrary.simpleMessage("问题修复"),
    "changelogPerformance": MessageLookupByLibrary.simpleMessage("性能优化"),
    "changelogReverts": MessageLookupByLibrary.simpleMessage("已回滚"),
    "checkCertificate": MessageLookupByLibrary.simpleMessage("校验 TLS 证书"),
    "checkCertificateDesc": MessageLookupByLibrary.simpleMessage(
      "关闭证书校验后，订阅和备份可能遭中间人攻击。",
    ),
    "checkUpdate": MessageLookupByLibrary.simpleMessage("检查更新"),
    "checkUpdateError": MessageLookupByLibrary.simpleMessage("当前应用已经是最新版了"),
    "cipher": MessageLookupByLibrary.simpleMessage("加密方式"),
    "clearData": MessageLookupByLibrary.simpleMessage("清除数据"),
    "clearDataAndExitTip": MessageLookupByLibrary.simpleMessage(
      "将删除所有配置、设置和本地数据，随后关闭应用。重新打开即可从头开始。",
    ),
    "clearDataFailed": m11,
    "clearSearch": MessageLookupByLibrary.simpleMessage("清除搜索"),
    "clientFingerprint": MessageLookupByLibrary.simpleMessage("客户端指纹"),
    "clipboardExport": MessageLookupByLibrary.simpleMessage("导出剪贴板"),
    "clipboardImport": MessageLookupByLibrary.simpleMessage("剪贴板导入"),
    "clipboardWriteFailed": MessageLookupByLibrary.simpleMessage(
      "无法复制到剪贴板，所选内容可能过大",
    ),
    "close": MessageLookupByLibrary.simpleMessage("关闭"),
    "closeConnections": MessageLookupByLibrary.simpleMessage("关闭连接"),
    "color": MessageLookupByLibrary.simpleMessage("颜色"),
    "colorSchemes": MessageLookupByLibrary.simpleMessage("配色方案"),
    "columns": MessageLookupByLibrary.simpleMessage("列数"),
    "compatible": MessageLookupByLibrary.simpleMessage("兼容模式"),
    "concordCongestionControllerDesc": MessageLookupByLibrary.simpleMessage(
      "concord 使用内置 Rust TCP/IP 协议栈（支持 cubic、reno、bbr；bbr3 会自动回退为 cubic）。",
    ),
    "concordPathHomeUnavailableTip": m12,
    "concordPathOutsideHomeTip": m13,
    "concordPathPermissionDeniedTip": m14,
    "concordPathSymlinkTip": m15,
    "concordTunNotice": MessageLookupByLibrary.simpleMessage(
      "concord 使用内置原生 Rust 协议栈，无需选择栈模式；其余 DNS 劫持与路由选项均保持生效。",
    ),
    "confirm": MessageLookupByLibrary.simpleMessage("确定"),
    "confirmClearAllData": MessageLookupByLibrary.simpleMessage("确定要清除所有数据？"),
    "confirmDeleteProxyGroup": MessageLookupByLibrary.simpleMessage(
      "确定要删除当前策略组吗？",
    ),
    "confirmExitWindow": MessageLookupByLibrary.simpleMessage("确定要退出当前窗口吗？"),
    "confirmForceCrashCore": MessageLookupByLibrary.simpleMessage("确定要强制崩溃核心？"),
    "congestionControl": MessageLookupByLibrary.simpleMessage("拥塞控制"),
    "congestionController": MessageLookupByLibrary.simpleMessage("TCP 拥塞控制"),
    "congestionControllerDesc": MessageLookupByLibrary.simpleMessage(
      "TCP 拥塞控制仅在使用 mips 协议栈时生效。",
    ),
    "connected": MessageLookupByLibrary.simpleMessage("已连接"),
    "connecting": MessageLookupByLibrary.simpleMessage("连接中…"),
    "connection": MessageLookupByLibrary.simpleMessage("连接"),
    "connections": MessageLookupByLibrary.simpleMessage("连接"),
    "connectivity": MessageLookupByLibrary.simpleMessage("连通性："),
    "content": MessageLookupByLibrary.simpleMessage("内容"),
    "contentNotEmpty": MessageLookupByLibrary.simpleMessage("内容不能为空"),
    "contentScheme": MessageLookupByLibrary.simpleMessage("内容主题"),
    "controlGlobalAddedRules": MessageLookupByLibrary.simpleMessage("控制全局附加规则"),
    "copy": MessageLookupByLibrary.simpleMessage("复制"),
    "copyEnvVar": MessageLookupByLibrary.simpleMessage("复制环境变量"),
    "copyLink": MessageLookupByLibrary.simpleMessage("复制链接"),
    "copySuccess": MessageLookupByLibrary.simpleMessage("复制成功"),
    "core": MessageLookupByLibrary.simpleMessage("内核"),
    "coreBlockedByPolicyTip": m16,
    "coreBlockedBySmartAppControlTip": MessageLookupByLibrary.simpleMessage(
      "Windows 智能应用控制拦截了未签名的 FlClashCore.exe。请打开 Windows 安全中心 → 应用和浏览器控制 → 智能应用控制设置，选择「关闭」后重新启动 FlClash。智能应用控制关闭后无法再开启，除非重装 Windows。",
    ),
    "coreStatus": MessageLookupByLibrary.simpleMessage("核心状态"),
    "country": MessageLookupByLibrary.simpleMessage("区域"),
    "countryOrRegion": MessageLookupByLibrary.simpleMessage("国家 / 地区"),
    "crashDetected": MessageLookupByLibrary.simpleMessage("检测到崩溃"),
    "crashDetectedTip": m17,
    "crashTest": MessageLookupByLibrary.simpleMessage("崩溃测试"),
    "create": MessageLookupByLibrary.simpleMessage("创建"),
    "createProfileFromUrlTip": m18,
    "creationTime": MessageLookupByLibrary.simpleMessage("创建时间"),
    "custom": MessageLookupByLibrary.simpleMessage("自定义"),
    "customIssueCoreRejected": m19,
    "customIssueDialerLoop": m20,
    "customIssueDuplicateName": m21,
    "customIssueEmptyName": MessageLookupByLibrary.simpleMessage("名称为空"),
    "customIssueGroupLoop": m22,
    "customIssueInvalidEmptyFallback": m23,
    "customIssueInvalidFilter": m24,
    "customIssueMissingDialer": m25,
    "customIssueMissingProviders": m26,
    "customIssueMissingProxies": m27,
    "customIssueNoProxySource": MessageLookupByLibrary.simpleMessage(
      "未选择任何代理或代理集，内核会拒绝该策略组",
    ),
    "customIssueReservedName": m28,
    "customIssuesSummary": m29,
    "customProfile": MessageLookupByLibrary.simpleMessage("自定义"),
    "customProfileDesc": MessageLookupByLibrary.simpleMessage(
      "基于应用代理和其他配置组建策略组与规则",
    ),
    "customProfileResources": MessageLookupByLibrary.simpleMessage("自定义配置资源"),
    "customProfileResourcesDesc": MessageLookupByLibrary.simpleMessage(
      "代理、规则集、筛选与图标集",
    ),
    "customUrl": MessageLookupByLibrary.simpleMessage("自定义URL"),
    "cut": MessageLookupByLibrary.simpleMessage("剪切"),
    "dark": MessageLookupByLibrary.simpleMessage("深色"),
    "dashboard": MessageLookupByLibrary.simpleMessage("仪表盘"),
    "databaseWriteFailedTip": MessageLookupByLibrary.simpleMessage(
      "保存更改失败，已回滚",
    ),
    "daysAgo": m30,
    "daysAgoShort": m31,
    "defaultSelected": MessageLookupByLibrary.simpleMessage("默认选中"),
    "defaultText": MessageLookupByLibrary.simpleMessage("默认"),
    "definitionNotMap": MessageLookupByLibrary.simpleMessage(
      "配置必须是包含 name 和 type 的 YAML 映射",
    ),
    "delay": MessageLookupByLibrary.simpleMessage("延迟"),
    "delayFailed": MessageLookupByLibrary.simpleMessage("失败"),
    "delayTest": MessageLookupByLibrary.simpleMessage("延迟测试"),
    "delayTestButtonCompactDesc": MessageLookupByLibrary.simpleMessage(
      "开启时仅显示延迟测试图标，关闭时显示图标和文字。",
    ),
    "delete": MessageLookupByLibrary.simpleMessage("删除"),
    "deleteMultipTip": m32,
    "deleteTip": m33,
    "desc": MessageLookupByLibrary.simpleMessage(
      "基于ClashMeta的多平台代理客户端，简单易用，开源无广告。",
    ),
    "destination": MessageLookupByLibrary.simpleMessage("目标地址"),
    "destinationGeoIP": MessageLookupByLibrary.simpleMessage("目标地理定位"),
    "destinationIPASN": MessageLookupByLibrary.simpleMessage("目标IP ASN"),
    "details": m34,
    "detectionTip": MessageLookupByLibrary.simpleMessage("依赖第三方api，仅供参考"),
    "developerMode": MessageLookupByLibrary.simpleMessage("开发者模式"),
    "developerModeEnableTip": MessageLookupByLibrary.simpleMessage("开发者模式已启用。"),
    "dialerProxy": MessageLookupByLibrary.simpleMessage("拨号代理"),
    "dialerProxyDesc": MessageLookupByLibrary.simpleMessage(
      "拨号代理为连接 NTP 服务器使用的出站。",
    ),
    "dialerProxyLoopStopped": m35,
    "direct": MessageLookupByLibrary.simpleMessage("直连"),
    "directIpVersion": MessageLookupByLibrary.simpleMessage("直连流量"),
    "directIpVersionDesc": MessageLookupByLibrary.simpleMessage(
      "为规则与策略组中的直连流量注入自定义 IP 版本出站（不修改原始订阅，订阅手动/自动更新会自动生效）。不含全局直连模式、节点域名连接与 DNS 上游查询；仅v4/仅v6 会阻断另一协议栈的直连连接。",
    ),
    "directIpVersionIpv4Only": MessageLookupByLibrary.simpleMessage("仅v4"),
    "directIpVersionIpv4Prefer": MessageLookupByLibrary.simpleMessage("v4优先"),
    "directIpVersionIpv6OffOnlyV6Hint": MessageLookupByLibrary.simpleMessage(
      "注意：顶层 IPv6 已关闭，当前“仅v6”会导致直连域名解析失败。",
    ),
    "directIpVersionIpv6OffPreferV6Hint": MessageLookupByLibrary.simpleMessage(
      "提示：顶层 IPv6 已关闭，当前“v6优先”会直接退回 IPv4。",
    ),
    "directIpVersionIpv6Only": MessageLookupByLibrary.simpleMessage("仅v6"),
    "directIpVersionIpv6Prefer": MessageLookupByLibrary.simpleMessage("v6优先"),
    "directIpVersionShort": MessageLookupByLibrary.simpleMessage("直连"),
    "disableIcmpForwarding": MessageLookupByLibrary.simpleMessage("禁用ICMP转发"),
    "disableIcmpForwardingDesc": MessageLookupByLibrary.simpleMessage(
      "禁用 ICMP 转发后由虚拟网卡直接应答 ping，ping 将不再显示真实延迟。",
    ),
    "disableKeepAlive": MessageLookupByLibrary.simpleMessage("禁用 TCP 保持活动"),
    "disableUDP": MessageLookupByLibrary.simpleMessage("禁用UDP"),
    "disabled": MessageLookupByLibrary.simpleMessage("已关闭"),
    "discardChanges": MessageLookupByLibrary.simpleMessage("是否放弃更改？"),
    "disclaimer": MessageLookupByLibrary.simpleMessage("免责声明"),
    "disclaimerAcceptContent": MessageLookupByLibrary.simpleMessage(
      "一旦你安装、复制或使用本软件，即视为你已阅读并同意本声明的全部内容。如你不同意本声明的任何条款，请立即停止使用并卸载本软件。",
    ),
    "disclaimerAcceptTitle": MessageLookupByLibrary.simpleMessage("接受声明"),
    "disclaimerChangesContent": MessageLookupByLibrary.simpleMessage(
      "开发者有权随版本更新修改本声明，修改后的内容随新版本发布即生效。你在更新后继续使用本软件，即视为接受修改后的声明。",
    ),
    "disclaimerChangesTitle": MessageLookupByLibrary.simpleMessage("声明变更"),
    "disclaimerDesc": MessageLookupByLibrary.simpleMessage(
      "在使用 FlClash（以下简称“本软件”）前，请仔细阅读并充分理解本声明的全部内容。点击“同意”即表示你已阅读、理解并接受以下全部条款；如不同意，请点击“退出”并停止使用本软件。",
    ),
    "disclaimerLiabilityContent": MessageLookupByLibrary.simpleMessage(
      "在适用法律允许的最大范围内，开发者及所有贡献者均不对因使用或无法使用本软件而产生的任何直接、间接、偶然、特殊、惩罚性或后果性损害承担责任，包括但不限于数据丢失、设备损坏、网络异常、业务中断、利润损失或因此引起的任何法律纠纷，即使已被告知发生此类损害的可能性。",
    ),
    "disclaimerLiabilityTitle": MessageLookupByLibrary.simpleMessage("责任限制"),
    "disclaimerLicenseContent": MessageLookupByLibrary.simpleMessage(
      "本软件以 GPL-3.0 协议开源。你可以在遵守该协议的前提下自由使用、修改和分发本软件，但须同样以 GPL-3.0 协议开源并保留原作者的版权声明。\n\n本软件包含的第三方组件（包括 Clash.Meta 内核）分别遵循其各自的开源协议。基于本软件修改或分发的版本所产生的任何问题，与原作者无关。",
    ),
    "disclaimerLicenseTitle": MessageLookupByLibrary.simpleMessage("开源协议"),
    "disclaimerNoServiceStatement": MessageLookupByLibrary.simpleMessage(
      "本软件自身不提供任何代理服务器、节点、订阅、机场或网络接入服务，也不与任何此类服务的提供者存在合作、代理或担保关系。",
    ),
    "disclaimerPrivacyContent": MessageLookupByLibrary.simpleMessage(
      "本软件不会收集或上传你的订阅地址、节点信息、配置内容、访问的网站、连接记录、流量内容和日志，这些数据仅保存在你的设备本地，开发者无法获取。\n\n本软件只会在你使用相应功能时访问外部网络，例如更新订阅时访问你提供的订阅地址、检查更新时访问 GitHub。\n\n所有平台版本（Android、Windows、macOS、Linux）均未集成任何数据统计或崩溃上报服务。",
    ),
    "disclaimerPrivacyTitle": MessageLookupByLibrary.simpleMessage("数据收集与隐私"),
    "disclaimerReadToEnd": MessageLookupByLibrary.simpleMessage("请阅读至底部"),
    "disclaimerResponsibilityContent": MessageLookupByLibrary.simpleMessage(
      "你应自行确认使用本软件在你所在国家或地区是合法的，并对使用本软件的全部行为及其后果独立承担法律责任。\n\n你导入的订阅、节点与配置由你自行选择和判断，其来源是否合法、内容是否安全、服务是否稳定，均由你与相关提供者自行负责。",
    ),
    "disclaimerResponsibilityTitle": MessageLookupByLibrary.simpleMessage(
      "用户责任",
    ),
    "disclaimerRestateHint": MessageLookupByLibrary.simpleMessage("在此输入上述声明"),
    "disclaimerRestateMismatch": MessageLookupByLibrary.simpleMessage(
      "与声明内容不一致",
    ),
    "disclaimerRestateTip": MessageLookupByLibrary.simpleMessage(
      "为确认你已知悉，请在下方输入框中完整复述以下声明：",
    ),
    "disclaimerRestateTitle": MessageLookupByLibrary.simpleMessage("复述声明"),
    "disclaimerSoftwareContent": MessageLookupByLibrary.simpleMessage(
      "本软件是基于 Clash.Meta（mihomo）内核的开源网络代理客户端，仅提供配置管理、规则分流与流量转发等本地工具功能。",
    ),
    "disclaimerSoftwareTitle": MessageLookupByLibrary.simpleMessage("软件性质"),
    "disclaimerThirdPartyContent": MessageLookupByLibrary.simpleMessage(
      "订阅链接、配置文件、规则集、脚本、外部资源及外部链接均由第三方提供，开发者无法也不会对其合法性、准确性、安全性和可用性进行审查或担保。\n\n因使用第三方内容导致的数据泄露、财产损失、账号封禁或其他任何损失，由你与第三方自行解决，开发者不承担任何责任。",
    ),
    "disclaimerThirdPartyTitle": MessageLookupByLibrary.simpleMessage("第三方内容"),
    "disclaimerUsageContent": MessageLookupByLibrary.simpleMessage(
      "本软件仅供学习交流、技术研究等非商业用途。严禁将本软件用于任何商业目的，包括但不限于付费分发、捆绑销售、作为商业服务的组成部分或以本软件名义开展经营活动；任何商业行为均与本软件及其开发者无关。\n\n严禁将本软件用于违反你所在国家或地区法律法规的活动，包括但不限于绕过依法设置的网络访问限制、传播违法信息、实施网络攻击或侵犯他人合法权益。",
    ),
    "disclaimerUsageTitle": MessageLookupByLibrary.simpleMessage("使用限制"),
    "disclaimerWarrantyContent": MessageLookupByLibrary.simpleMessage(
      "本软件按“现状”和“可用”的原则提供，不附带任何明示或默示的担保，包括但不限于适销性、特定用途适用性、不侵权以及持续可用、无错误、无安全漏洞的担保。\n\n开发者不保证本软件能满足你的需求，也不保证本软件的运行不会中断或不会出现错误。",
    ),
    "disclaimerWarrantyTitle": MessageLookupByLibrary.simpleMessage("无担保声明"),
    "disconnected": MessageLookupByLibrary.simpleMessage("已断开"),
    "discoverNewVersion": MessageLookupByLibrary.simpleMessage("发现新版本"),
    "dnsHijacking": MessageLookupByLibrary.simpleMessage("DNS 劫持"),
    "dnsHijackingDesc": MessageLookupByLibrary.simpleMessage(
      "关闭后仅不再接管发往外部 IP 的 53 端口查询，虚拟网卡自身 DNS 仍由核心接管。",
    ),
    "dnsIpv6Desc": MessageLookupByLibrary.simpleMessage(
      "只控制入站 DNS 是否返回 AAAA / Fake-IP v6；不会阻止内核 DIRECT 出站对域名的内部双栈 IPv6 解析。",
    ),
    "dnsMode": MessageLookupByLibrary.simpleMessage("DNS模式"),
    "dnsOverrideDesc": MessageLookupByLibrary.simpleMessage(
      "添加的项会覆写所有 URL 和文件配置的 DNS，未添加的项沿用配置自身的设置。自定义配置的 DNS 在其内容中设置。",
    ),
    "docked": MessageLookupByLibrary.simpleMessage("固定"),
    "domain": MessageLookupByLibrary.simpleMessage("域名"),
    "download": MessageLookupByLibrary.simpleMessage("下载"),
    "downloadBandwidth": MessageLookupByLibrary.simpleMessage("下行带宽"),
    "edit": MessageLookupByLibrary.simpleMessage("编辑"),
    "editDashboardHint": MessageLookupByLibrary.simpleMessage(
      "点击卡片可切换大小形态，拖动调整位置",
    ),
    "editGlobalRules": MessageLookupByLibrary.simpleMessage("编辑全局规则"),
    "editProxy": MessageLookupByLibrary.simpleMessage("编辑代理"),
    "editProxyGroup": MessageLookupByLibrary.simpleMessage("编辑策略组"),
    "editRule": MessageLookupByLibrary.simpleMessage("编辑规则"),
    "editSsid": MessageLookupByLibrary.simpleMessage("编辑SSID"),
    "editorUnavailable": MessageLookupByLibrary.simpleMessage("编辑器不可用"),
    "emptyFallback": MessageLookupByLibrary.simpleMessage("空组兜底"),
    "emptyTip": m36,
    "en": MessageLookupByLibrary.simpleMessage("英语"),
    "enabled": MessageLookupByLibrary.simpleMessage("已开启"),
    "entries": MessageLookupByLibrary.simpleMessage("个条目"),
    "error": MessageLookupByLibrary.simpleMessage("错误"),
    "errorDetails": MessageLookupByLibrary.simpleMessage("错误详情"),
    "exclude": MessageLookupByLibrary.simpleMessage("从最近任务中隐藏"),
    "excludeFilter": MessageLookupByLibrary.simpleMessage("排除筛选"),
    "excludeInterface": MessageLookupByLibrary.simpleMessage("排除网卡"),
    "excludeInterfaceDesc": MessageLookupByLibrary.simpleMessage(
      "排除网卡仅在 Linux 生效，从这些网卡（如 docker0）进入的流量不经过虚拟网卡。",
    ),
    "excludeSsids": MessageLookupByLibrary.simpleMessage("排除SSIDs"),
    "excludeSsidsDesc": MessageLookupByLibrary.simpleMessage(
      "连接到被排除 SSID 的 Wi-Fi 时，将会自动切换应用运行状态。",
    ),
    "existsTip": m37,
    "exit": MessageLookupByLibrary.simpleMessage("退出"),
    "exitFullScreen": MessageLookupByLibrary.simpleMessage("退出全屏"),
    "exitNodes": MessageLookupByLibrary.simpleMessage("出口节点"),
    "expand": MessageLookupByLibrary.simpleMessage("标准"),
    "expectedStatus": MessageLookupByLibrary.simpleMessage("预期状态"),
    "expireTime": MessageLookupByLibrary.simpleMessage("到期时间"),
    "exportFile": MessageLookupByLibrary.simpleMessage("导出文件"),
    "exportLogs": MessageLookupByLibrary.simpleMessage("导出日志"),
    "exportSuccess": MessageLookupByLibrary.simpleMessage("导出成功"),
    "expressiveScheme": MessageLookupByLibrary.simpleMessage("表现力"),
    "extend": MessageLookupByLibrary.simpleMessage("扩展"),
    "extendMode": MessageLookupByLibrary.simpleMessage("扩展模式"),
    "extendScript": MessageLookupByLibrary.simpleMessage("扩展脚本"),
    "externalController": MessageLookupByLibrary.simpleMessage("外部控制器"),
    "externalControllerDesc": MessageLookupByLibrary.simpleMessage(
      "外部控制器开启后，可通过 9090 端口控制内核。",
    ),
    "externalControllerSecret": MessageLookupByLibrary.simpleMessage("外部控制器密钥"),
    "externalLink": MessageLookupByLibrary.simpleMessage("外部链接"),
    "extraLarge": MessageLookupByLibrary.simpleMessage("超大"),
    "fade": MessageLookupByLibrary.simpleMessage("淡入"),
    "failedCount": m38,
    "failedItem": m39,
    "fakeipFilter": MessageLookupByLibrary.simpleMessage("Fake-IP过滤"),
    "fakeipFilterMode": MessageLookupByLibrary.simpleMessage("Fake-IP过滤模式"),
    "fakeipFilterModeDesc": MessageLookupByLibrary.simpleMessage(
      "Fake-IP 过滤模式中，blacklist 排除匹配项，whitelist 仅用于匹配项，rule 按规则匹配。",
    ),
    "fakeipRange": MessageLookupByLibrary.simpleMessage("Fake-IP范围"),
    "fakeipRange6": MessageLookupByLibrary.simpleMessage("Fake-IP范围（IPv6）"),
    "fakeipTtl": MessageLookupByLibrary.simpleMessage("Fake-IP TTL"),
    "fallbackFilter": MessageLookupByLibrary.simpleMessage("Fallback过滤"),
    "fidelityScheme": MessageLookupByLibrary.simpleMessage("高保真"),
    "file": MessageLookupByLibrary.simpleMessage("文件"),
    "fileDesc": MessageLookupByLibrary.simpleMessage("直接上传配置文件"),
    "fileIsUpdate": MessageLookupByLibrary.simpleMessage("文件有修改，是否保存修改"),
    "filter": MessageLookupByLibrary.simpleMessage("筛选"),
    "filters": MessageLookupByLibrary.simpleMessage("筛选"),
    "finalConfig": MessageLookupByLibrary.simpleMessage("最终配置"),
    "findProcessMode": MessageLookupByLibrary.simpleMessage("查找进程"),
    "floating": MessageLookupByLibrary.simpleMessage("悬浮"),
    "followProfile": MessageLookupByLibrary.simpleMessage("跟随配置"),
    "followSystem": MessageLookupByLibrary.simpleMessage("跟随系统"),
    "fontFamily": MessageLookupByLibrary.simpleMessage("字体"),
    "fontSize": MessageLookupByLibrary.simpleMessage("大小"),
    "forceDnsMapping": MessageLookupByLibrary.simpleMessage("强制DNS映射"),
    "forceDnsMappingDesc": MessageLookupByLibrary.simpleMessage(
      "强制 DNS 映射对通过 DNS 映射得到域名的连接也进行嗅探。",
    ),
    "forceDomain": MessageLookupByLibrary.simpleMessage("强制嗅探域名"),
    "forceDomainDesc": MessageLookupByLibrary.simpleMessage(
      "强制嗅探域名中的域名同样会被嗅探，其余已有域名的连接不嗅探。",
    ),
    "forceRestartCoreTip": MessageLookupByLibrary.simpleMessage("您确定要强制重启核心吗？"),
    "fruitSaladScheme": MessageLookupByLibrary.simpleMessage("果缤纷"),
    "general": MessageLookupByLibrary.simpleMessage("常规"),
    "geoResources": MessageLookupByLibrary.simpleMessage("Geo"),
    "geoSkipped": m40,
    "geoUpdated": m41,
    "geodataLoader": MessageLookupByLibrary.simpleMessage("Geo低内存模式"),
    "global": MessageLookupByLibrary.simpleMessage("全局"),
    "go": MessageLookupByLibrary.simpleMessage("前往"),
    "goDownload": MessageLookupByLibrary.simpleMessage("前往下载"),
    "goToConfigureAddedRules": MessageLookupByLibrary.simpleMessage("前往配置附加规则"),
    "goToConfigureScript": MessageLookupByLibrary.simpleMessage("前往配置脚本"),
    "hasCacheChange": MessageLookupByLibrary.simpleMessage("是否缓存修改"),
    "hashByInUser": MessageLookupByLibrary.simpleMessage("按入站用户哈希"),
    "healthCheck": MessageLookupByLibrary.simpleMessage("健康检查"),
    "helperCorruptTip": MessageLookupByLibrary.simpleMessage(
      "Helper 服务不可用，无法启用 TUN 模式，请重新安装 FlClash。",
    ),
    "hideFromList": MessageLookupByLibrary.simpleMessage("从列表中隐藏"),
    "hideIp": MessageLookupByLibrary.simpleMessage("隐藏 IP"),
    "hidePassword": MessageLookupByLibrary.simpleMessage("隐藏密码"),
    "hideTimeoutProxies": MessageLookupByLibrary.simpleMessage("隐藏超时代理"),
    "hideTimeoutProxiesDesc": MessageLookupByLibrary.simpleMessage(
      "不显示上次延迟测试超时的代理",
    ),
    "hopInterval": MessageLookupByLibrary.simpleMessage("跳跃间隔"),
    "host": MessageLookupByLibrary.simpleMessage("主机"),
    "hostname": MessageLookupByLibrary.simpleMessage("主机名"),
    "hotkeyConflictWith": m42,
    "hotkeyDesc": MessageLookupByLibrary.simpleMessage(
      "全局快捷键在窗口隐藏时依然生效，点击操作即可录制组合键。",
    ),
    "hotkeyManagement": MessageLookupByLibrary.simpleMessage("快捷键管理"),
    "hotkeyNeedsModifier": m43,
    "hotkeyNotSet": MessageLookupByLibrary.simpleMessage("未设置"),
    "hotkeyUnavailable": MessageLookupByLibrary.simpleMessage(
      "未能注册，可能已被其他应用占用",
    ),
    "hours": MessageLookupByLibrary.simpleMessage("小时"),
    "hoursAgo": m44,
    "hoursAgoShort": m45,
    "hoursCount": m46,
    "icmpForwarding": MessageLookupByLibrary.simpleMessage("ICMP 转发"),
    "icon": MessageLookupByLibrary.simpleMessage("图标"),
    "iconRecords": MessageLookupByLibrary.simpleMessage("图标记录"),
    "iconSets": MessageLookupByLibrary.simpleMessage("图标集"),
    "iconSetsEmptyTip": MessageLookupByLibrary.simpleMessage(
      "暂无图标集，可在「自定义配置资源 → 图标集」中添加",
    ),
    "iconStyle": MessageLookupByLibrary.simpleMessage("图标样式"),
    "iconStyleFilled": MessageLookupByLibrary.simpleMessage("色块"),
    "iconStyleHidden": MessageLookupByLibrary.simpleMessage("隐藏"),
    "iconStylePlain": MessageLookupByLibrary.simpleMessage("纯图标"),
    "iconUrl": MessageLookupByLibrary.simpleMessage("图标链接"),
    "ignoreBatteryOptimization": MessageLookupByLibrary.simpleMessage("忽略电池优化"),
    "import": MessageLookupByLibrary.simpleMessage("导入"),
    "importConfigInvalid": MessageLookupByLibrary.simpleMessage("此文件不是可导入的配置"),
    "importConfigReplaceTip": MessageLookupByLibrary.simpleMessage(
      "导入会替换此配置现有的策略组、规则和设置",
    ),
    "importFile": MessageLookupByLibrary.simpleMessage("通过文件导入"),
    "importFromLink": MessageLookupByLibrary.simpleMessage("从链接导入"),
    "importUrl": MessageLookupByLibrary.simpleMessage("通过URL导入"),
    "inbound": MessageLookupByLibrary.simpleMessage("入站"),
    "infiniteTime": MessageLookupByLibrary.simpleMessage("长期有效"),
    "init": MessageLookupByLibrary.simpleMessage("初始化"),
    "initFailed": MessageLookupByLibrary.simpleMessage("启动失败"),
    "initFailedTip": MessageLookupByLibrary.simpleMessage(
      "FlClash 启动时出错，无法继续运行。可以复制错误详情用于反馈；如果问题反复出现，清除数据后通常可以重新启动。",
    ),
    "inputProxyGroupName": MessageLookupByLibrary.simpleMessage("输入策略组名称"),
    "inputRuleContent": MessageLookupByLibrary.simpleMessage("输入规则内容"),
    "installedAppsPermissionDeniedMessage":
        MessageLookupByLibrary.simpleMessage(
          "读取应用列表权限已被拒绝，无法获取已安装的应用。请前往系统设置手动开启。",
        ),
    "installedAppsPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "当前系统在授权前不会提供已安装的应用列表，授权后即可配置分应用代理。",
    ),
    "installedAppsPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "需要读取应用列表权限",
    ),
    "installedFonts": MessageLookupByLibrary.simpleMessage("已安装字体"),
    "intelligentSelected": MessageLookupByLibrary.simpleMessage("智能选择"),
    "interfaceName": MessageLookupByLibrary.simpleMessage("网卡名称"),
    "interfaceNameDesc": MessageLookupByLibrary.simpleMessage(
      "网卡名称为出站连接使用的网卡。",
    ),
    "interfaceNameMode": MessageLookupByLibrary.simpleMessage("出站网卡"),
    "interfaceNameModeClear": MessageLookupByLibrary.simpleMessage("清空"),
    "interfaceNameModeCustom": MessageLookupByLibrary.simpleMessage("自定义"),
    "interfaceNameModeFollow": MessageLookupByLibrary.simpleMessage("跟随配置"),
    "internet": MessageLookupByLibrary.simpleMessage("互联网"),
    "interval": MessageLookupByLibrary.simpleMessage("间隔"),
    "intranetIP": MessageLookupByLibrary.simpleMessage("内网 IP"),
    "invalidBackupFile": MessageLookupByLibrary.simpleMessage("无效备份文件"),
    "invalidCidrContent": MessageLookupByLibrary.simpleMessage(
      "请输入 CIDR 格式的 IP 段，如 192.168.0.0/16",
    ),
    "invalidDscpContent": MessageLookupByLibrary.simpleMessage(
      "DSCP 标记不能超过 63",
    ),
    "invalidHostContent": MessageLookupByLibrary.simpleMessage("请输入域名或 IP 地址"),
    "invalidIconSet": MessageLookupByLibrary.simpleMessage("不是有效的图标集"),
    "invalidLinkTip": MessageLookupByLibrary.simpleMessage("不是有效的订阅链接或代理分享链接"),
    "invalidListenContent": MessageLookupByLibrary.simpleMessage(
      "请输入地址和端口，如 0.0.0.0:1053",
    ),
    "invalidNetworkContent": MessageLookupByLibrary.simpleMessage(
      "仅支持 tcp 或 udp",
    ),
    "invalidPolicy": m47,
    "invalidPortRangeContent": MessageLookupByLibrary.simpleMessage(
      "请输入端口或范围，如 443 或 8000-9000",
    ),
    "invalidProfileQrcode": MessageLookupByLibrary.simpleMessage(
      "该二维码不包含配置文件链接",
    ),
    "invalidProxy": m48,
    "invalidProxyProvider": m49,
    "invalidRangeContent": MessageLookupByLibrary.simpleMessage(
      "请输入数字或范围，如 80 或 8000-9000，多个用 / 分隔",
    ),
    "invalidRuleSet": m50,
    "invalidSubRule": m51,
    "ipAddress": MessageLookupByLibrary.simpleMessage("IP 地址"),
    "ipAsn": MessageLookupByLibrary.simpleMessage("ASN"),
    "ipFlagAbuser": MessageLookupByLibrary.simpleMessage("滥用记录"),
    "ipFlagProxy": MessageLookupByLibrary.simpleMessage("代理"),
    "ipFlagTor": MessageLookupByLibrary.simpleMessage("Tor"),
    "ipFlagVpn": MessageLookupByLibrary.simpleMessage("VPN"),
    "ipFlags": MessageLookupByLibrary.simpleMessage("命中标记"),
    "ipOrganization": MessageLookupByLibrary.simpleMessage("组织"),
    "ipPrivacyProtection": MessageLookupByLibrary.simpleMessage("保护 IP 显示"),
    "ipQualityFailed": MessageLookupByLibrary.simpleMessage("类型查询失败"),
    "ipQualityGood": MessageLookupByLibrary.simpleMessage("优"),
    "ipQualityLevel": MessageLookupByLibrary.simpleMessage("等级"),
    "ipQualityNormal": MessageLookupByLibrary.simpleMessage("普通"),
    "ipQualityRetry": MessageLookupByLibrary.simpleMessage("重新查询"),
    "ipQualityRisky": MessageLookupByLibrary.simpleMessage("风险"),
    "ipQualitySource": MessageLookupByLibrary.simpleMessage("采用来源"),
    "ipQualitySources": MessageLookupByLibrary.simpleMessage("各来源"),
    "ipRisk": MessageLookupByLibrary.simpleMessage("IP 风险"),
    "ipRiskAlert": MessageLookupByLibrary.simpleMessage("IP 风险提示"),
    "ipRiskAnonymousVpn": MessageLookupByLibrary.simpleMessage("匿名 VPN"),
    "ipRiskBlacklist": MessageLookupByLibrary.simpleMessage("黑名单标记"),
    "ipRiskDataSource": MessageLookupByLibrary.simpleMessage("数据来源"),
    "ipRiskDatacenter": MessageLookupByLibrary.simpleMessage("机房 IP"),
    "ipRiskDisabled": MessageLookupByLibrary.simpleMessage("已关闭 IP 风险提示"),
    "ipRiskHigh": MessageLookupByLibrary.simpleMessage("高风险"),
    "ipRiskHint": MessageLookupByLibrary.simpleMessage("输入公网 IP 查询风险"),
    "ipRiskHomeBroadband": MessageLookupByLibrary.simpleMessage("优质原生 IP"),
    "ipRiskHostingOrProxy": MessageLookupByLibrary.simpleMessage("机房或代理"),
    "ipRiskHostname": MessageLookupByLibrary.simpleMessage("主机名"),
    "ipRiskInvalid": MessageLookupByLibrary.simpleMessage("请输入有效的公网 IP 地址"),
    "ipRiskLow": MessageLookupByLibrary.simpleMessage("低风险"),
    "ipRiskMedium": MessageLookupByLibrary.simpleMessage("中风险"),
    "ipRiskNoteAmount": MessageLookupByLibrary.simpleMessage("流量风险水平"),
    "ipRiskNoteAmountHigh": MessageLookupByLibrary.simpleMessage("较高"),
    "ipRiskNoteAmountIsp": MessageLookupByLibrary.simpleMessage("网络整体风险水平"),
    "ipRiskNoteAmountLow": MessageLookupByLibrary.simpleMessage("较低"),
    "ipRiskNoteAmountMedium": MessageLookupByLibrary.simpleMessage("中等"),
    "ipRiskNoteCommercialServer": MessageLookupByLibrary.simpleMessage("商业服务器"),
    "ipRiskNoteConnection": MessageLookupByLibrary.simpleMessage("连接类型"),
    "ipRiskNoteDirect": m52,
    "ipRiskNoteFootnote": MessageLookupByLibrary.simpleMessage(
      "数据来自 Scamalytics，仅供参考。",
    ),
    "ipRiskNoteGeneric": MessageLookupByLibrary.simpleMessage(
      "综合 IP 所属网络、机房属性、代理标记与黑名单命中情况评估。",
    ),
    "ipRiskNoteIndirect": m53,
    "ipRiskNoteOwner": MessageLookupByLibrary.simpleMessage("IP 归属方"),
    "ipRiskNoteProxying": MessageLookupByLibrary.simpleMessage(
      "该类型连接可能会转发或代理他人流量。",
    ),
    "ipRiskNoteShare": MessageLookupByLibrary.simpleMessage("代理/异常流量占比"),
    "ipRiskNoteShareAlmostAll": MessageLookupByLibrary.simpleMessage("几乎全部"),
    "ipRiskNoteShareLittle": MessageLookupByLibrary.simpleMessage("很少"),
    "ipRiskNoteShareSome": MessageLookupByLibrary.simpleMessage("部分"),
    "ipRiskNoteTitle": MessageLookupByLibrary.simpleMessage("评分依据"),
    "ipRiskNoteWarningHigh": MessageLookupByLibrary.simpleMessage(
      "该 IP 存在较高欺诈或滥用风险。",
    ),
    "ipRiskNoteWarningVeryHigh": MessageLookupByLibrary.simpleMessage(
      "该 IP 存在极高欺诈或滥用风险。",
    ),
    "ipRiskProxyTypes": MessageLookupByLibrary.simpleMessage("代理类型"),
    "ipRiskPublicProxy": MessageLookupByLibrary.simpleMessage("公共代理"),
    "ipRiskResidentialProxy": MessageLookupByLibrary.simpleMessage("住宅代理"),
    "ipRiskScore": MessageLookupByLibrary.simpleMessage("欺诈评分"),
    "ipRiskSearchRobot": MessageLookupByLibrary.simpleMessage("搜索引擎爬虫"),
    "ipRiskServer": MessageLookupByLibrary.simpleMessage("服务器"),
    "ipRiskTorExit": MessageLookupByLibrary.simpleMessage("Tor 出口节点"),
    "ipRiskUnavailable": MessageLookupByLibrary.simpleMessage("暂时无法获取 IP 风险信息"),
    "ipRiskVeryHigh": MessageLookupByLibrary.simpleMessage("极高风险"),
    "ipRiskWebProxy": MessageLookupByLibrary.simpleMessage("Web 代理"),
    "ipSourceIpMismatch": MessageLookupByLibrary.simpleMessage("出站 IP 不一致"),
    "ipSourceNoType": MessageLookupByLibrary.simpleMessage("无法判定类型"),
    "ipSourceRateLimited": MessageLookupByLibrary.simpleMessage("限流"),
    "ipType": MessageLookupByLibrary.simpleMessage("类型"),
    "ipTypeBusiness": MessageLookupByLibrary.simpleMessage("商业"),
    "ipTypeHosting": MessageLookupByLibrary.simpleMessage("机房"),
    "ipTypeMobile": MessageLookupByLibrary.simpleMessage("移动网络"),
    "ipTypeResidential": MessageLookupByLibrary.simpleMessage("住宅"),
    "ipVersion": MessageLookupByLibrary.simpleMessage("IP 版本"),
    "ipv6Desc": MessageLookupByLibrary.simpleMessage(
      "控制内核自身 IPv6 解析与接管；关闭后 DNS-V6 也会被强制无效，但绕过 DNS 的字面量 IPv6 流量可能直连。",
    ),
    "ipv6InboundDesc": MessageLookupByLibrary.simpleMessage(
      "开启 IPv6 后，VPN 允许 IPv6 入站。",
    ),
    "ipv6Timeout": MessageLookupByLibrary.simpleMessage("IPv6超时（毫秒）"),
    "isp": MessageLookupByLibrary.simpleMessage("运营商"),
    "itemsCount": m54,
    "ja": MessageLookupByLibrary.simpleMessage("日语"),
    "justNow": MessageLookupByLibrary.simpleMessage("刚刚"),
    "keepAliveIdle": MessageLookupByLibrary.simpleMessage("TCP 保持活动空闲时间"),
    "keepAliveIntervalDesc": MessageLookupByLibrary.simpleMessage("TCP保持活动间隔"),
    "key": MessageLookupByLibrary.simpleMessage("键"),
    "label": MessageLookupByLibrary.simpleMessage("标签"),
    "language": MessageLookupByLibrary.simpleMessage("语言"),
    "large": MessageLookupByLibrary.simpleMessage("大"),
    "lastUpdated": MessageLookupByLibrary.simpleMessage("上次更新"),
    "launchInterrupted": MessageLookupByLibrary.simpleMessage("启动未完成"),
    "launchInterruptedTip": MessageLookupByLibrary.simpleMessage(
      "应用上次在启动过程中意外退出。已跳过本次自动配置，你可以手动启动重试。",
    ),
    "layout": MessageLookupByLibrary.simpleMessage("布局"),
    "light": MessageLookupByLibrary.simpleMessage("浅色"),
    "lineIssueTip": m55,
    "lineWrap": MessageLookupByLibrary.simpleMessage("自动换行"),
    "link": MessageLookupByLibrary.simpleMessage("链接"),
    "linkDesc": MessageLookupByLibrary.simpleMessage("通过订阅链接或代理分享链接获取配置文件"),
    "list": MessageLookupByLibrary.simpleMessage("列表"),
    "listen": MessageLookupByLibrary.simpleMessage("监听"),
    "listenRoutingMark": MessageLookupByLibrary.simpleMessage("监听路由标记"),
    "listenRoutingMarkDesc": MessageLookupByLibrary.simpleMessage(
      "监听路由标记仅在 Linux 生效。",
    ),
    "liveConnections": MessageLookupByLibrary.simpleMessage("实时连接"),
    "loading": MessageLookupByLibrary.simpleMessage("加载中…"),
    "local": MessageLookupByLibrary.simpleMessage("本地"),
    "localImage": MessageLookupByLibrary.simpleMessage("本地图片"),
    "localNetworkDeniedTip": MessageLookupByLibrary.simpleMessage(
      "本地网络权限被拒绝：已改用 gvisor 栈，局域网无法访问。",
    ),
    "localProfileNoUpdate": MessageLookupByLibrary.simpleMessage("本地配置（不更新）"),
    "localProxies": MessageLookupByLibrary.simpleMessage("本地代理"),
    "locationPermission": MessageLookupByLibrary.simpleMessage("位置权限"),
    "locationPermissionDeniedMessage": MessageLookupByLibrary.simpleMessage(
      "位置权限已被拒绝，无法获取当前 Wi-Fi 名称。请前往系统设置手动开启位置权限。",
    ),
    "locationPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "根据系统要求，获取Wi-Fi名称需要您授予位置权限。Android 上请选择“始终允许”，否则应用在后台时无法获取 Wi-Fi 名称。",
    ),
    "locationPermissionGuide": m56,
    "locationPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "需要位置权限",
    ),
    "log": MessageLookupByLibrary.simpleMessage("日志"),
    "logLevel": MessageLookupByLibrary.simpleMessage("日志等级"),
    "logcat": MessageLookupByLibrary.simpleMessage("日志捕获"),
    "logcatDesc": MessageLookupByLibrary.simpleMessage("关闭日志捕获会隐藏日志入口。"),
    "logs": MessageLookupByLibrary.simpleMessage("日志"),
    "logsAndDiagnostics": MessageLookupByLibrary.simpleMessage("日志与诊断"),
    "logsTest": MessageLookupByLibrary.simpleMessage("日志测试"),
    "loopback": MessageLookupByLibrary.simpleMessage("UWP 回环解锁"),
    "loose": MessageLookupByLibrary.simpleMessage("宽松"),
    "mainLink": MessageLookupByLibrary.simpleMessage("主链接"),
    "mainProfile": MessageLookupByLibrary.simpleMessage("主配置"),
    "manualRefreshIp": MessageLookupByLibrary.simpleMessage("重新获取 IP"),
    "matchSourceIp": MessageLookupByLibrary.simpleMessage("匹配来源IP"),
    "matchTarget": MessageLookupByLibrary.simpleMessage("MATCH-TARGET"),
    "maxFailedTimes": MessageLookupByLibrary.simpleMessage("最大失败次数"),
    "maxLengthTip": m57,
    "maximize": MessageLookupByLibrary.simpleMessage("最大化"),
    "memoryAppResident": MessageLookupByLibrary.simpleMessage("常驻内存"),
    "memoryAppShared": MessageLookupByLibrary.simpleMessage("应用及共享"),
    "memoryCoreHeapIdle": MessageLookupByLibrary.simpleMessage("堆内存空闲"),
    "memoryCoreHeapInuse": MessageLookupByLibrary.simpleMessage("堆内存使用中"),
    "memoryCoreNotRunning": MessageLookupByLibrary.simpleMessage("内核未运行"),
    "memoryCoreRuntime": MessageLookupByLibrary.simpleMessage("运行时开销"),
    "memoryCoreStack": MessageLookupByLibrary.simpleMessage("协程栈"),
    "memoryEstimateDesc": MessageLookupByLibrary.simpleMessage(
      "基于进程常驻内存估算，可能与系统显示的数值不同。",
    ),
    "memoryEstimateSharedDesc": MessageLookupByLibrary.simpleMessage(
      "内核与应用运行在同一进程，内核部分按运行时统计估算，其余计入应用及共享内存。",
    ),
    "memoryInfo": MessageLookupByLibrary.simpleMessage("内存信息"),
    "memoryReleased": MessageLookupByLibrary.simpleMessage("内存已释放"),
    "memoryReleasedSize": m58,
    "messageTest": MessageLookupByLibrary.simpleMessage("消息测试"),
    "messageTestTip": MessageLookupByLibrary.simpleMessage("这是一条消息。"),
    "min": MessageLookupByLibrary.simpleMessage("最小"),
    "minimize": MessageLookupByLibrary.simpleMessage("最小化"),
    "minimizeOnExit": MessageLookupByLibrary.simpleMessage("退出时最小化"),
    "minutesAgo": m59,
    "minutesAgoShort": m60,
    "mixedPort": MessageLookupByLibrary.simpleMessage("混合端口"),
    "mode": MessageLookupByLibrary.simpleMessage("模式"),
    "monochromeScheme": MessageLookupByLibrary.simpleMessage("单色"),
    "monthsAgo": m61,
    "monthsAgoShort": m62,
    "more": MessageLookupByLibrary.simpleMessage("更多"),
    "moreIpInfo": MessageLookupByLibrary.simpleMessage("更多 IP 信息"),
    "mtu": MessageLookupByLibrary.simpleMessage("MTU"),
    "name": MessageLookupByLibrary.simpleMessage("名称"),
    "navigationBarStyle": MessageLookupByLibrary.simpleMessage("底栏"),
    "network": MessageLookupByLibrary.simpleMessage("网络"),
    "networkAccessDeniedError": m63,
    "networkBadResponseError": m64,
    "networkCancelledError": MessageLookupByLibrary.simpleMessage("请求已取消"),
    "networkConnectionError": MessageLookupByLibrary.simpleMessage(
      "无法连接到服务器，请检查网络连接或代理设置",
    ),
    "networkDetection": MessageLookupByLibrary.simpleMessage("网络检测"),
    "networkErrorRetryLater": MessageLookupByLibrary.simpleMessage(
      "网络异常，请稍后重试",
    ),
    "networkHostLookupError": MessageLookupByLibrary.simpleMessage(
      "无法解析服务器地址，请确认链接正确且 DNS 可用",
    ),
    "networkInterface": MessageLookupByLibrary.simpleMessage("网卡选择"),
    "networkInterfaceUnavailable": MessageLookupByLibrary.simpleMessage("不可用"),
    "networkName": MessageLookupByLibrary.simpleMessage("网络名称"),
    "networkNotFoundError": m65,
    "networkRateLimitedError": MessageLookupByLibrary.simpleMessage(
      "请求过于频繁（HTTP 429），请稍后再试",
    ),
    "networkRequestFailed": m66,
    "networkSecret": MessageLookupByLibrary.simpleMessage("网络密码"),
    "networkServerError": m67,
    "networkSpeed": MessageLookupByLibrary.simpleMessage("网络速度"),
    "networkTimeoutError": MessageLookupByLibrary.simpleMessage(
      "请求超时，请检查网络或代理后重试",
    ),
    "networkTlsError": MessageLookupByLibrary.simpleMessage(
      "安全连接失败，服务器证书可能无效，或连接被拦截",
    ),
    "networkType": MessageLookupByLibrary.simpleMessage("网络类型"),
    "neutralScheme": MessageLookupByLibrary.simpleMessage("中性"),
    "nextMatch": MessageLookupByLibrary.simpleMessage("下一个匹配"),
    "no": MessageLookupByLibrary.simpleMessage("否"),
    "noData": MessageLookupByLibrary.simpleMessage("暂无数据"),
    "noInfo": MessageLookupByLibrary.simpleMessage("暂无信息"),
    "noLongerRemind": MessageLookupByLibrary.simpleMessage("不再提示"),
    "noNetwork": MessageLookupByLibrary.simpleMessage("无网络"),
    "noNetworkApp": MessageLookupByLibrary.simpleMessage("无网络应用"),
    "noRecords": MessageLookupByLibrary.simpleMessage("暂无记录"),
    "noResolve": MessageLookupByLibrary.simpleMessage("不解析IP"),
    "noResolveHostname": MessageLookupByLibrary.simpleMessage("不解析主机名"),
    "noSearchResults": MessageLookupByLibrary.simpleMessage("没有匹配的结果"),
    "nodes": MessageLookupByLibrary.simpleMessage("节点"),
    "nonTextProviderFile": MessageLookupByLibrary.simpleMessage("该外部资源不是文本文件"),
    "none": MessageLookupByLibrary.simpleMessage("无"),
    "notSelectedTip": MessageLookupByLibrary.simpleMessage("当前代理组无法选中"),
    "ntpInterval": MessageLookupByLibrary.simpleMessage("同步间隔（分钟）"),
    "ntpStatusDesc": MessageLookupByLibrary.simpleMessage(
      "开启 NTP 后从 NTP 服务器获取时间，而非系统时钟。",
    ),
    "nullProfileDesc": MessageLookupByLibrary.simpleMessage("添加一个配置文件后即可开始使用"),
    "nullTip": m68,
    "numberRangeTip": m69,
    "numberTip": m70,
    "obfs": MessageLookupByLibrary.simpleMessage("混淆"),
    "obfsHost": MessageLookupByLibrary.simpleMessage("混淆主机"),
    "obfsMode": MessageLookupByLibrary.simpleMessage("混淆模式"),
    "obfsParam": MessageLookupByLibrary.simpleMessage("混淆参数"),
    "obfsPassword": MessageLookupByLibrary.simpleMessage("混淆密码"),
    "onDemand": MessageLookupByLibrary.simpleMessage("按需运行"),
    "onDemandDesc": MessageLookupByLibrary.simpleMessage(
      "按需运行会在连上排除的 Wi-Fi 时暂停代理。",
    ),
    "onlyStatisticsProxy": MessageLookupByLibrary.simpleMessage("仅统计代理流量"),
    "operatorOrAsn": MessageLookupByLibrary.simpleMessage("归属 / ASN"),
    "optional": MessageLookupByLibrary.simpleMessage("可选"),
    "options": MessageLookupByLibrary.simpleMessage("选项"),
    "organizationDomain": MessageLookupByLibrary.simpleMessage("组织域名"),
    "other": MessageLookupByLibrary.simpleMessage("其他"),
    "otherContributors": MessageLookupByLibrary.simpleMessage("其他贡献者"),
    "outbound": MessageLookupByLibrary.simpleMessage("出站"),
    "outboundIp": MessageLookupByLibrary.simpleMessage("出站 IP"),
    "outboundMode": MessageLookupByLibrary.simpleMessage("出站模式"),
    "outboundMultiplex": MessageLookupByLibrary.simpleMessage("多路复用"),
    "outboundOverrideCleared": m71,
    "outboundOverrideInvalidInt": m72,
    "outboundOverrideNoProfile": MessageLookupByLibrary.simpleMessage(
      "当前没有可应用的配置",
    ),
    "outboundOverrideRolledBack": MessageLookupByLibrary.simpleMessage(
      "应用出站覆写失败，已回滚为原配置",
    ),
    "outboundOverrideSaved": m73,
    "outboundUdpOverTcp": MessageLookupByLibrary.simpleMessage("udp over tcp"),
    "outboundUdpSupport": MessageLookupByLibrary.simpleMessage(
      "udp支持( udp: true )",
    ),
    "outboundUnset": MessageLookupByLibrary.simpleMessage("不设置"),
    "overrideConfig": MessageLookupByLibrary.simpleMessage("覆盖配置"),
    "overrideDestination": MessageLookupByLibrary.simpleMessage("覆盖目标地址"),
    "overrideDestinationDesc": MessageLookupByLibrary.simpleMessage(
      "覆盖目标地址使用嗅探到的域名替换原目标地址发起连接。",
    ),
    "overrideEntries": MessageLookupByLibrary.simpleMessage("覆写项"),
    "palette": MessageLookupByLibrary.simpleMessage("调色板"),
    "parsePureIp": MessageLookupByLibrary.simpleMessage("解析纯IP"),
    "parsePureIpDesc": MessageLookupByLibrary.simpleMessage(
      "解析纯 IP 会嗅探只有 IP 地址的连接。",
    ),
    "password": MessageLookupByLibrary.simpleMessage("密码"),
    "paste": MessageLookupByLibrary.simpleMessage("粘贴"),
    "peers": MessageLookupByLibrary.simpleMessage("初始节点"),
    "pickFromAlbum": MessageLookupByLibrary.simpleMessage("从相册选择"),
    "pinWindow": MessageLookupByLibrary.simpleMessage("窗口置顶"),
    "pleaseBindWebDAV": MessageLookupByLibrary.simpleMessage("请绑定WebDAV"),
    "pleaseEnterScriptName": MessageLookupByLibrary.simpleMessage("请输入脚本名称"),
    "pleaseUploadValidQrcode": MessageLookupByLibrary.simpleMessage(
      "请上传有效的二维码",
    ),
    "plugin": MessageLookupByLibrary.simpleMessage("插件"),
    "pluginHost": MessageLookupByLibrary.simpleMessage("插件主机"),
    "pluginMode": MessageLookupByLibrary.simpleMessage("插件模式"),
    "port": MessageLookupByLibrary.simpleMessage("端口"),
    "portConflictTip": MessageLookupByLibrary.simpleMessage("请输入不同的端口"),
    "portHopping": MessageLookupByLibrary.simpleMessage("端口跳跃"),
    "portTip": m74,
    "ports": MessageLookupByLibrary.simpleMessage("端口"),
    "preSharedKey": MessageLookupByLibrary.simpleMessage("预共享密钥"),
    "prerequisites": MessageLookupByLibrary.simpleMessage("前置条件"),
    "pressKeyboard": MessageLookupByLibrary.simpleMessage("请按下组合键"),
    "preview": MessageLookupByLibrary.simpleMessage("预览"),
    "previousMatch": MessageLookupByLibrary.simpleMessage("上一个匹配"),
    "privateIp": MessageLookupByLibrary.simpleMessage("内网地址"),
    "privateKey": MessageLookupByLibrary.simpleMessage("私钥"),
    "privateKeyPassphrase": MessageLookupByLibrary.simpleMessage("私钥密码"),
    "process": MessageLookupByLibrary.simpleMessage("进程"),
    "profile": MessageLookupByLibrary.simpleMessage("配置"),
    "profileAutoUpdateIntervalInvalidValidationDesc":
        MessageLookupByLibrary.simpleMessage("请输入有效间隔时间格式"),
    "profileAutoUpdateIntervalNullValidationDesc":
        MessageLookupByLibrary.simpleMessage("请输入自动更新间隔时间"),
    "profileGroup": MessageLookupByLibrary.simpleMessage("分组"),
    "profileGroupAgeKeyTooltip": MessageLookupByLibrary.simpleMessage(
      "设置此链接的 age 私钥",
    ),
    "profileGroupDesc": MessageLookupByLibrary.simpleMessage("合并多个配置，独立更新"),
    "profileGroupFailed": MessageLookupByLibrary.simpleMessage("失败"),
    "profileGroupMembersEmpty": MessageLookupByLibrary.simpleMessage(
      "请至少选择主配置",
    ),
    "profileGroupName": MessageLookupByLibrary.simpleMessage("分组名称"),
    "profileGroupNoOtherProfiles": MessageLookupByLibrary.simpleMessage(
      "暂无可选配置，请先添加配置",
    ),
    "profileHasUpdate": MessageLookupByLibrary.simpleMessage(
      "配置文件已经修改，是否关闭自动更新？",
    ),
    "profileNameNullValidationDesc": MessageLookupByLibrary.simpleMessage(
      "请输入配置名称",
    ),
    "profileSettingsDesc": MessageLookupByLibrary.simpleMessage(
      "仅作用于当前配置，未添加的项使用默认值。",
    ),
    "profileUrlInvalidValidationDesc": MessageLookupByLibrary.simpleMessage(
      "请输入有效配置URL",
    ),
    "profileUrlNullValidationDesc": MessageLookupByLibrary.simpleMessage(
      "请输入配置URL",
    ),
    "profiles": MessageLookupByLibrary.simpleMessage("配置"),
    "profilesSort": MessageLookupByLibrary.simpleMessage("配置排序"),
    "project": MessageLookupByLibrary.simpleMessage("项目"),
    "protocol": MessageLookupByLibrary.simpleMessage("协议"),
    "protocolParam": MessageLookupByLibrary.simpleMessage("协议参数"),
    "protocolParams": MessageLookupByLibrary.simpleMessage("参数修改"),
    "protocolParamsAdd": MessageLookupByLibrary.simpleMessage("添加协议"),
    "protocolParamsAddTitle": MessageLookupByLibrary.simpleMessage("选择要修改的协议"),
    "protocolParamsAddedBadge": MessageLookupByLibrary.simpleMessage("已添加"),
    "protocolParamsAgeUnsupported": MessageLookupByLibrary.simpleMessage(
      "加密订阅暂不支持自动修改参数",
    ),
    "protocolParamsAllAdded": MessageLookupByLibrary.simpleMessage("三个协议均已添加"),
    "protocolParamsCardSummary": m75,
    "protocolParamsCustomUnsupported": MessageLookupByLibrary.simpleMessage(
      "自定义配置暂不支持参数修改",
    ),
    "protocolParamsDeleteConfirm": m76,
    "protocolParamsEmpty": MessageLookupByLibrary.simpleMessage("当前配置暂无协议参数规则"),
    "protocolParamsErrorInitialExceedsMax":
        MessageLookupByLibrary.simpleMessage("初始窗口不能大于最大窗口"),
    "protocolParamsErrorIntegerOnly": MessageLookupByLibrary.simpleMessage(
      "此项仅支持纯整数",
    ),
    "protocolParamsErrorInvalidNumber": MessageLookupByLibrary.simpleMessage(
      "请仅填写纯数字，勿包含单位或符号",
    ),
    "protocolParamsErrorNegative": MessageLookupByLibrary.simpleMessage(
      "不支持负数",
    ),
    "protocolParamsErrorOutOfRange": m77,
    "protocolParamsErrorTooSmall": MessageLookupByLibrary.simpleMessage(
      "数值过小，四舍五入后会变成 0（填 0 表示不生成，或至少填 0.05）",
    ),
    "protocolParamsFileMissing": MessageLookupByLibrary.simpleMessage(
      "配置文件不存在",
    ),
    "protocolParamsHintIntDefault": m78,
    "protocolParamsHintMillisDefault": m79,
    "protocolParamsHintRate": MessageLookupByLibrary.simpleMessage(
      "单位 MB/s，留空或填 0 不生成",
    ),
    "protocolParamsHintWindow": MessageLookupByLibrary.simpleMessage(
      "单位 MiB，留空或填 0 不生成",
    ),
    "protocolParamsHintWindowDefault": m80,
    "protocolParamsHysteriaSingleWindowTip": MessageLookupByLibrary.simpleMessage(
      "提示：未修改的 mihomo 1.19.35 在 recv-window 缺失或为 0 时不会应用单独设置的 recv-window-conn；如需生效请同时填写 recv-window。",
    ),
    "protocolParamsHysteriaWindowTip": MessageLookupByLibrary.simpleMessage(
      "mihomo 中 recv-window-conn 对应单流窗口、recv-window 对应连接窗口；若节点含 up-speed / down-speed（含 merge 锚点）会同步覆盖。",
    ),
    "protocolParamsLeaveBlankHint": MessageLookupByLibrary.simpleMessage(
      "所有数值框留空或填 0 均不生成、不改订阅已有值；协议开关在添加规则后始终强制写入；删除规则不还原文件且不热重载。",
    ),
    "protocolParamsNoProfile": MessageLookupByLibrary.simpleMessage("请先选择一个配置"),
    "protocolParamsPreviewBytes": m81,
    "protocolParamsPreviewRate": m82,
    "protocolParamsPreviewRateRounded": m83,
    "protocolParamsRawConfigLoadFailed": MessageLookupByLibrary.simpleMessage(
      "读取节点数量失败，点击重试",
    ),
    "protocolParamsRuleCount": m84,
    "protocolParamsSavedModified": m85,
    "protocolParamsSavedModifiedProfile": m86,
    "protocolParamsSavedNoChange": m87,
    "protocolParamsSavedNoChangeProfile": m88,
    "protocolParamsSavedProfileUnavailable":
        MessageLookupByLibrary.simpleMessage("配置已变更或不可用，未保存修改"),
    "protocolParamsSavedProviderRefreshed": m89,
    "protocolParamsSavedReloadFailed": MessageLookupByLibrary.simpleMessage(
      "参数已写入配置文件，但热重载失败，请手动重启核心",
    ),
    "protocolParamsSavedRolledBack": m90,
    "protocolParamsUncachedProviders": m91,
    "protocolParamsUnsavedBadge": MessageLookupByLibrary.simpleMessage("未保存"),
    "protocolParamsYamlInvalid": MessageLookupByLibrary.simpleMessage(
      "配置文件 YAML 解析失败，未作修改",
    ),
    "protocolParamsZeroRttTip": MessageLookupByLibrary.simpleMessage(
      "添加 ShadowQUIC 规则后强制写入；部分服务端若因 0-RTT 出现连接异常可关闭。",
    ),
    "protocolVersion": MessageLookupByLibrary.simpleMessage("协议版本"),
    "providerInUse": m92,
    "providerUrlTip": MessageLookupByLibrary.simpleMessage("仅支持远程资源"),
    "providers": MessageLookupByLibrary.simpleMessage("外部资源"),
    "provinceOrCity": MessageLookupByLibrary.simpleMessage("省份 / 城市"),
    "proxies": MessageLookupByLibrary.simpleMessage("代理"),
    "proxiesCount": m93,
    "proxiesEmpty": MessageLookupByLibrary.simpleMessage("代理为空"),
    "proxiesProfileLabel": m94,
    "proxiesRemovedTip": m95,
    "proxiesReplacedTip": m96,
    "proxyChainAdd": MessageLookupByLibrary.simpleMessage("添加链式代理"),
    "proxyChainAddRelayHop": MessageLookupByLibrary.simpleMessage("添加中转跳"),
    "proxyChainAdvancedSettings": MessageLookupByLibrary.simpleMessage(
      "高级测速设置",
    ),
    "proxyChainApplyDefaultsToExisting": m97,
    "proxyChainAutoCheckHint": MessageLookupByLibrary.simpleMessage(
      "任意一跳选择 2 个及以上节点时，mihomo 会使用下方测试参数自动进行 URL 故障检测与切换。",
    ),
    "proxyChainAutoRemovedTip": m98,
    "proxyChainCombinationLimitTip": m99,
    "proxyChainConflictDerivedCollision": m100,
    "proxyChainConflictDuplicateChain": m101,
    "proxyChainConflictDuplicateProxy": m102,
    "proxyChainConflictReserved": m103,
    "proxyChainConflictWithGroup": m104,
    "proxyChainConflictWithNode": m105,
    "proxyChainCount": m106,
    "proxyChainCustomUnsupported": MessageLookupByLibrary.simpleMessage(
      "自建配置请直接在配置编辑页中设置前置代理。",
    ),
    "proxyChainCustomizedTag": MessageLookupByLibrary.simpleMessage("已自定义"),
    "proxyChainDefaultsSubtitle": MessageLookupByLibrary.simpleMessage(
      "按配置独立保存；切换配置后自动恢复为对应配置的设置或默认值。",
    ),
    "proxyChainDefaultsTitle": MessageLookupByLibrary.simpleMessage("默认测速设置"),
    "proxyChainDeleteConfirm": m107,
    "proxyChainDerivedCountTip": m108,
    "proxyChainDualLimitTip": MessageLookupByLibrary.simpleMessage(
      "两侧都多选时每侧最多 10 个，如需添加更多请先将另一侧减至 10 个以内或 1 个。",
    ),
    "proxyChainEmpty": MessageLookupByLibrary.simpleMessage("当前配置暂无链式代理"),
    "proxyChainEmptyExpectedStatusHint": MessageLookupByLibrary.simpleMessage(
      "留空接受任意 HTTP 状态码",
    ),
    "proxyChainEntryGroupHint": MessageLookupByLibrary.simpleMessage(
      "第一跳中转可同时选择具体节点或策略组；后续中转和落地仅支持具体节点。",
    ),
    "proxyChainExternalChangedWarning": MessageLookupByLibrary.simpleMessage(
      "编辑期间此链式代理已在后台更新。建议先重新加载最新内容，避免保存时覆盖已清理的失效节点。",
    ),
    "proxyChainGroupEntryOnlyError": MessageLookupByLibrary.simpleMessage(
      "仅第一跳中转支持选择策略组，后续中转和落地必须选择具体节点。",
    ),
    "proxyChainGroupTag": MessageLookupByLibrary.simpleMessage("策略组"),
    "proxyChainHighCountTip": MessageLookupByLibrary.simpleMessage(
      "当前组合节点较多，单轮探测耗时较长，建议适当调大检测间隔。",
    ),
    "proxyChainHopCountSummary": m109,
    "proxyChainHopProgress": m110,
    "proxyChainHttpUrlWarning": MessageLookupByLibrary.simpleMessage(
      "建议使用 HTTPS 测速链接，避免部分机场劫持 HTTP 探活请求。",
    ),
    "proxyChainIntervalSeconds": MessageLookupByLibrary.simpleMessage(
      "检测间隔（秒）",
    ),
    "proxyChainIntervalWarning": MessageLookupByLibrary.simpleMessage(
      "低于 15 秒的检测间隔会增加耗电并高频请求落地服务器。",
    ),
    "proxyChainLandingNodes": MessageLookupByLibrary.simpleMessage("落地节点"),
    "proxyChainLazy": MessageLookupByLibrary.simpleMessage("懒检测"),
    "proxyChainLazyDesc": MessageLookupByLibrary.simpleMessage(
      "无流量时暂停后台探测，有新连接时再恢复",
    ),
    "proxyChainMaxHopsTip": m111,
    "proxyChainMissingNodeTag": MessageLookupByLibrary.simpleMessage("已失效"),
    "proxyChainName": MessageLookupByLibrary.simpleMessage("链式名称"),
    "proxyChainNameConflictTip": m112,
    "proxyChainNameDuplicate": MessageLookupByLibrary.simpleMessage(
      "名称与现有链式代理、节点或分组冲突",
    ),
    "proxyChainNameRequired": MessageLookupByLibrary.simpleMessage("请输入链式名称"),
    "proxyChainNoProfile": MessageLookupByLibrary.simpleMessage("请先添加或选择一个配置"),
    "proxyChainNodesOverlapError": MessageLookupByLibrary.simpleMessage(
      "同一节点不能同时出现在链式代理的多个阶段中。",
    ),
    "proxyChainNodesPrunedTip": m113,
    "proxyChainNodesRequired": MessageLookupByLibrary.simpleMessage(
      "每一跳请至少选择 1 个节点",
    ),
    "proxyChainNonNegativeIntError": m114,
    "proxyChainOverwriteConfirm": MessageLookupByLibrary.simpleMessage(
      "此链式代理在编辑期间已在后台更新，确定用当前修改覆盖最新内容吗？",
    ),
    "proxyChainPickTestUrl": MessageLookupByLibrary.simpleMessage("选择测速链接"),
    "proxyChainRelayHopLabel": m115,
    "proxyChainRelayNodes": MessageLookupByLibrary.simpleMessage("中转节点"),
    "proxyChainReloadLatest": MessageLookupByLibrary.simpleMessage("重新加载"),
    "proxyChainRemoveHop": MessageLookupByLibrary.simpleMessage("移除此跳"),
    "proxyChainResetToProfileDefaults": MessageLookupByLibrary.simpleMessage(
      "恢复此配置默认",
    ),
    "proxyChainRestoreDefaults": MessageLookupByLibrary.simpleMessage("恢复默认"),
    "proxyChainRulesAffectedTip": m116,
    "proxyChainScriptEvalFailedTip": m117,
    "proxyChainSelectNodes": MessageLookupByLibrary.simpleMessage("选择节点"),
    "proxyChainSelectedCount": m118,
    "proxyChainSingleNodeHint": MessageLookupByLibrary.simpleMessage(
      "每一跳均只选 1 个节点时，不会启用自动 URL 检测。",
    ),
    "proxyChainSinglePathTag": MessageLookupByLibrary.simpleMessage("单路径"),
    "proxyChainSkippedEmptyTip": MessageLookupByLibrary.simpleMessage(
      "本次订阅未返回任何节点，已跳过链式代理自动清理。",
    ),
    "proxyChainSkippedShrinkTip": m119,
    "proxyChainStrategy": MessageLookupByLibrary.simpleMessage("选点策略"),
    "proxyChainStrategyFallback": MessageLookupByLibrary.simpleMessage(
      "主备容灾（按顺序）",
    ),
    "proxyChainStrategyFallbackDesc": MessageLookupByLibrary.simpleMessage(
      "优先保持排在最前的节点，失败后按顺序切换（纯 UDP 失败不主动重测）。",
    ),
    "proxyChainStrategyUrlTest": MessageLookupByLibrary.simpleMessage(
      "自动测速（最低延迟）",
    ),
    "proxyChainStrategyUrlTestDesc": MessageLookupByLibrary.simpleMessage(
      "延迟差超过容差时切到最低延迟节点（定时检测判死最多滞后 10 秒）。",
    ),
    "proxyChainTestSettings": MessageLookupByLibrary.simpleMessage("测试设置"),
    "proxyChainTimeoutBelowDialWarning": MessageLookupByLibrary.simpleMessage(
      "超时低于 5500 毫秒时，静默丢包超时（拨号 5 秒）可能提前清零失败计数，导致无法及时触发切换。",
    ),
    "proxyChainTimeoutMillis": MessageLookupByLibrary.simpleMessage("单次超时（毫秒）"),
    "proxyChainTimeoutWarning": MessageLookupByLibrary.simpleMessage(
      "单次超时大于检测间隔，丢包超时可能拖慢切换。",
    ),
    "proxyChainToleranceMillis": MessageLookupByLibrary.simpleMessage(
      "切换容差（毫秒）",
    ),
    "proxyChainUsingDefaultsTag": MessageLookupByLibrary.simpleMessage("默认"),
    "proxyChains": MessageLookupByLibrary.simpleMessage("链式代理"),
    "proxyGroup": MessageLookupByLibrary.simpleMessage("策略组"),
    "proxyGroupEmpty": MessageLookupByLibrary.simpleMessage("策略组为空"),
    "proxyGroupInUse": m120,
    "proxyGroupNameDuplicate": MessageLookupByLibrary.simpleMessage("策略组名称重复"),
    "proxyProviders": MessageLookupByLibrary.simpleMessage("代理集"),
    "proxyProvidersEmpty": MessageLookupByLibrary.simpleMessage("代理集为空"),
    "proxyProvidersNotEmpty": MessageLookupByLibrary.simpleMessage("代理集不能为空"),
    "proxyType": MessageLookupByLibrary.simpleMessage("代理类型"),
    "pruneCache": MessageLookupByLibrary.simpleMessage("修剪缓存"),
    "publicKey": MessageLookupByLibrary.simpleMessage("公钥"),
    "pureBlack": MessageLookupByLibrary.simpleMessage("纯黑"),
    "pureBlackMode": MessageLookupByLibrary.simpleMessage("纯黑模式"),
    "qrcode": MessageLookupByLibrary.simpleMessage("二维码"),
    "qrcodeDesc": MessageLookupByLibrary.simpleMessage("扫描二维码获取配置文件"),
    "quickActions": MessageLookupByLibrary.simpleMessage("快捷操作"),
    "quickEdit": MessageLookupByLibrary.simpleMessage("快速编辑"),
    "rainbowScheme": MessageLookupByLibrary.simpleMessage("彩虹"),
    "recentRequests": MessageLookupByLibrary.simpleMessage("最近请求"),
    "recommendedIcons": MessageLookupByLibrary.simpleMessage("推荐"),
    "redirPort": MessageLookupByLibrary.simpleMessage("Redir端口"),
    "redo": MessageLookupByLibrary.simpleMessage("重做"),
    "regex": MessageLookupByLibrary.simpleMessage("正则"),
    "releaseMemory": MessageLookupByLibrary.simpleMessage("释放内存"),
    "releaseMemoryFailed": MessageLookupByLibrary.simpleMessage("释放内存失败"),
    "remote": MessageLookupByLibrary.simpleMessage("远程"),
    "remoteDestination": MessageLookupByLibrary.simpleMessage("远程目标"),
    "remoteDnsResolve": MessageLookupByLibrary.simpleMessage("远程 DNS 解析"),
    "remove": MessageLookupByLibrary.simpleMessage("移除"),
    "removeFromGroup": MessageLookupByLibrary.simpleMessage("从分组移除"),
    "rename": MessageLookupByLibrary.simpleMessage("重命名"),
    "replace": MessageLookupByLibrary.simpleMessage("替换"),
    "replaceAll": MessageLookupByLibrary.simpleMessage("全部替换"),
    "request": MessageLookupByLibrary.simpleMessage("请求"),
    "requests": MessageLookupByLibrary.simpleMessage("请求"),
    "requestsAndUpdates": MessageLookupByLibrary.simpleMessage("请求与更新"),
    "required": MessageLookupByLibrary.simpleMessage("必填"),
    "reset": MessageLookupByLibrary.simpleMessage("重置"),
    "resetPageChangesTip": MessageLookupByLibrary.simpleMessage(
      "当前页面存在更改，确定重置吗？",
    ),
    "resetTip": MessageLookupByLibrary.simpleMessage("确定要重置吗？"),
    "resourceUpdateInterval": MessageLookupByLibrary.simpleMessage("自动更新间隔"),
    "resourceUpdateIntervalTip": MessageLookupByLibrary.simpleMessage(
      "自动更新间隔必须大于0",
    ),
    "resources": MessageLookupByLibrary.simpleMessage("资源"),
    "respectRules": MessageLookupByLibrary.simpleMessage("遵守规则"),
    "respectRulesDesc": MessageLookupByLibrary.simpleMessage(
      "遵守规则使 DNS 连接遵守规则，需配置 Proxy Server Nameserver。",
    ),
    "restart": MessageLookupByLibrary.simpleMessage("重启"),
    "restartCoreTip": MessageLookupByLibrary.simpleMessage("您确定要重启核心吗？"),
    "restore": MessageLookupByLibrary.simpleMessage("恢复"),
    "restoreAllData": MessageLookupByLibrary.simpleMessage("恢复所有数据"),
    "restoreOnlyConfig": MessageLookupByLibrary.simpleMessage("仅恢复配置文件"),
    "restoreStrategy": MessageLookupByLibrary.simpleMessage("恢复策略"),
    "restoreStrategyCompatible": MessageLookupByLibrary.simpleMessage("兼容"),
    "restoreStrategyOverride": MessageLookupByLibrary.simpleMessage("覆盖"),
    "restoreSuccess": MessageLookupByLibrary.simpleMessage("恢复成功"),
    "retry": MessageLookupByLibrary.simpleMessage("重试"),
    "routeAddress": MessageLookupByLibrary.simpleMessage("路由地址"),
    "routeExcludeAddress": MessageLookupByLibrary.simpleMessage("排除路由地址"),
    "routingMark": MessageLookupByLibrary.simpleMessage("路由标记"),
    "ru": MessageLookupByLibrary.simpleMessage("俄语"),
    "rule": MessageLookupByLibrary.simpleMessage("规则"),
    "ruleActionAndDesc": MessageLookupByLibrary.simpleMessage("逻辑规则 AND"),
    "ruleActionDomainDesc": MessageLookupByLibrary.simpleMessage("匹配完整域名"),
    "ruleActionDomainKeywordDesc": MessageLookupByLibrary.simpleMessage(
      "匹配域名关键字",
    ),
    "ruleActionDomainRegexDesc": MessageLookupByLibrary.simpleMessage(
      "使用域名正则表达式匹配",
    ),
    "ruleActionDomainSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "匹配域名后缀",
    ),
    "ruleActionDomainWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "通配符匹配，仅支持*和?通配符",
    ),
    "ruleActionDscpDesc": MessageLookupByLibrary.simpleMessage(
      "匹配DSCP标记（仅限 tproxy udp 入站）",
    ),
    "ruleActionDstPortDesc": MessageLookupByLibrary.simpleMessage("匹配请求目标端口范围"),
    "ruleActionGeoipDesc": MessageLookupByLibrary.simpleMessage("匹配 IP 所属国家代码"),
    "ruleActionGeositeDesc": MessageLookupByLibrary.simpleMessage(
      "匹配 Geosite 内的域名",
    ),
    "ruleActionInNameDesc": MessageLookupByLibrary.simpleMessage("匹配入站名称"),
    "ruleActionInPortDesc": MessageLookupByLibrary.simpleMessage("匹配入站端口"),
    "ruleActionInTypeDesc": MessageLookupByLibrary.simpleMessage("匹配入站类型"),
    "ruleActionInUserDesc": MessageLookupByLibrary.simpleMessage(
      "匹配入站用户名，支持使用 / 分隔多个用户名",
    ),
    "ruleActionIpAsnDesc": MessageLookupByLibrary.simpleMessage("匹配 IP 所属 ASN"),
    "ruleActionIpCidr6Desc": MessageLookupByLibrary.simpleMessage(
      "匹配 IP 地址范围，IP-CIDR6 只是一个别名",
    ),
    "ruleActionIpCidrDesc": MessageLookupByLibrary.simpleMessage("匹配 IP 地址范围"),
    "ruleActionIpSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "匹配 IP 后缀范围",
    ),
    "ruleActionMatchDesc": MessageLookupByLibrary.simpleMessage("匹配所有请求，无需条件"),
    "ruleActionNetworkDesc": MessageLookupByLibrary.simpleMessage("匹配TCP或者UDP"),
    "ruleActionNotDesc": MessageLookupByLibrary.simpleMessage("逻辑规则 NOT"),
    "ruleActionOrDesc": MessageLookupByLibrary.simpleMessage("逻辑规则 OR"),
    "ruleActionProcessNameDesc": MessageLookupByLibrary.simpleMessage(
      "使用进程匹配，在Android平台可以匹配包名",
    ),
    "ruleActionProcessNameRegexDesc": MessageLookupByLibrary.simpleMessage(
      "使用进程名称正则表达式匹配，在Android平台可以匹配包名",
    ),
    "ruleActionProcessNameWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "使用进程名称通配符匹配，仅支持*和?通配符",
    ),
    "ruleActionProcessPathDesc": MessageLookupByLibrary.simpleMessage(
      "使用完整进程路径匹配",
    ),
    "ruleActionProcessPathRegexDesc": MessageLookupByLibrary.simpleMessage(
      "使用进程路径正则表达式匹配",
    ),
    "ruleActionProcessPathWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "使用进程路径通配符匹配，仅支持*和?通配符",
    ),
    "ruleActionRematchNameDesc": MessageLookupByLibrary.simpleMessage(
      "匹配重匹配名称，多个名称用/分隔",
    ),
    "ruleActionRuleSetDesc": MessageLookupByLibrary.simpleMessage(
      "引用规则集合，需配置rule-providers",
    ),
    "ruleActionSrcGeoipDesc": MessageLookupByLibrary.simpleMessage(
      "匹配来源 IP 所属国家代码",
    ),
    "ruleActionSrcIpAsnDesc": MessageLookupByLibrary.simpleMessage(
      "匹配来源 IP 所属 ASN",
    ),
    "ruleActionSrcIpCidrDesc": MessageLookupByLibrary.simpleMessage(
      "匹配来源 IP 地址范围",
    ),
    "ruleActionSrcIpSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "匹配来源 IP 后缀范围",
    ),
    "ruleActionSrcPortDesc": MessageLookupByLibrary.simpleMessage("匹配请求来源端口范围"),
    "ruleActionSubRuleDesc": MessageLookupByLibrary.simpleMessage(
      "匹配至子规则，需要注意括号的使用",
    ),
    "ruleActionUidDesc": MessageLookupByLibrary.simpleMessage(
      "匹配 Linux USER ID",
    ),
    "ruleEmpty": MessageLookupByLibrary.simpleMessage("规则为空"),
    "ruleListInvalid": MessageLookupByLibrary.simpleMessage(
      "规则必须是 YAML 列表，每项一条规则，例如 - DOMAIN,example.com,DIRECT",
    ),
    "ruleName": MessageLookupByLibrary.simpleMessage("规则名称"),
    "rulePresetBittorrentDirect": MessageLookupByLibrary.simpleMessage(
      "BT 下载直连",
    ),
    "rulePresetBlockDot": MessageLookupByLibrary.simpleMessage(
      "屏蔽 DNS over TLS",
    ),
    "rulePresetBlockLoopback": MessageLookupByLibrary.simpleMessage("防止代理回环"),
    "rulePresetBlockQuic": MessageLookupByLibrary.simpleMessage("屏蔽 QUIC"),
    "rulePresetBlockStun": MessageLookupByLibrary.simpleMessage("屏蔽 STUN"),
    "rulePresetLanDirect": MessageLookupByLibrary.simpleMessage("局域网直连"),
    "rulePresetSystemServicesDirect": MessageLookupByLibrary.simpleMessage(
      "Apple 与 Microsoft 直连",
    ),
    "ruleProviders": MessageLookupByLibrary.simpleMessage("规则集"),
    "ruleSet": MessageLookupByLibrary.simpleMessage("规则集"),
    "ruleSetEmptyTip": MessageLookupByLibrary.simpleMessage("规则集中没有可用的条目"),
    "ruleSetInvalidTip": MessageLookupByLibrary.simpleMessage("无法读取该 mrs 文件"),
    "ruleSetMixedTip": MessageLookupByLibrary.simpleMessage(
      "规则集同时包含域名和 IP 段，无法判断类型",
    ),
    "ruleTarget": MessageLookupByLibrary.simpleMessage("规则目标"),
    "ruleTextInvalid": MessageLookupByLibrary.simpleMessage(
      "规则必须以受支持的类型开头，例如 DOMAIN,example.com,DIRECT",
    ),
    "rules": MessageLookupByLibrary.simpleMessage("规则"),
    "rulesCount": m121,
    "runTime": MessageLookupByLibrary.simpleMessage("启动时间"),
    "safeMode": MessageLookupByLibrary.simpleMessage("安全模式"),
    "safeModeAppTitle": m122,
    "save": MessageLookupByLibrary.simpleMessage("保存"),
    "saveChanges": MessageLookupByLibrary.simpleMessage("是否保存更改？"),
    "script": MessageLookupByLibrary.simpleMessage("脚本"),
    "scriptModeDesc": MessageLookupByLibrary.simpleMessage("脚本模式，使用扩展脚本改写整个配置"),
    "scrollToSelected": MessageLookupByLibrary.simpleMessage("滚动到已选"),
    "search": MessageLookupByLibrary.simpleMessage("搜索"),
    "seconds": MessageLookupByLibrary.simpleMessage("秒"),
    "secondsCount": m123,
    "secretKey": MessageLookupByLibrary.simpleMessage("密钥"),
    "sectionsInEffect": m124,
    "selectAll": MessageLookupByLibrary.simpleMessage("全选"),
    "selectProfile": MessageLookupByLibrary.simpleMessage("选择配置"),
    "selectProxies": MessageLookupByLibrary.simpleMessage("选择代理"),
    "selectProxyProviders": MessageLookupByLibrary.simpleMessage("选择代理集"),
    "selectRuleSet": MessageLookupByLibrary.simpleMessage("请选择规则集"),
    "selectSplitStrategy": MessageLookupByLibrary.simpleMessage("请选择分流策略"),
    "selectSubRule": MessageLookupByLibrary.simpleMessage("请选择子规则"),
    "selected": MessageLookupByLibrary.simpleMessage("已选择"),
    "selectedCountTitle": m125,
    "server": MessageLookupByLibrary.simpleMessage("服务器"),
    "serviceAvailable": MessageLookupByLibrary.simpleMessage("可用"),
    "serviceBlocked": MessageLookupByLibrary.simpleMessage("已被封禁"),
    "serviceCheck": MessageLookupByLibrary.simpleMessage("检测"),
    "serviceCheckAll": MessageLookupByLibrary.simpleMessage("全部检测"),
    "serviceCheckedAt": m126,
    "serviceComingSoon": MessageLookupByLibrary.simpleMessage("即将上线"),
    "serviceDisallowedIsp": MessageLookupByLibrary.simpleMessage("不允许的 ISP"),
    "serviceFailed": MessageLookupByLibrary.simpleMessage("检测失败"),
    "serviceManage": MessageLookupByLibrary.simpleMessage("管理服务"),
    "serviceOriginalsOnly": MessageLookupByLibrary.simpleMessage("仅限自制内容"),
    "servicePending": MessageLookupByLibrary.simpleMessage("待检测"),
    "serviceRestricted": MessageLookupByLibrary.simpleMessage("访问受限"),
    "serviceStatus": MessageLookupByLibrary.simpleMessage("服务状态"),
    "serviceUnavailable": MessageLookupByLibrary.simpleMessage("不可用"),
    "serviceUnsupportedRegion": MessageLookupByLibrary.simpleMessage("地区不支持"),
    "settingEntries": MessageLookupByLibrary.simpleMessage("设置项"),
    "settings": MessageLookupByLibrary.simpleMessage("设置"),
    "settingsCount": m127,
    "shareLinkUnreadable": m128,
    "shareLinksInvalid": MessageLookupByLibrary.simpleMessage("无法从链接中读取代理"),
    "show": MessageLookupByLibrary.simpleMessage("显示"),
    "showConnectionsInNavBar": MessageLookupByLibrary.simpleMessage(
      "菜单栏添加实时连接",
    ),
    "showLess": MessageLookupByLibrary.simpleMessage("收起"),
    "showMore": MessageLookupByLibrary.simpleMessage("展开"),
    "showNotificationStopAction": MessageLookupByLibrary.simpleMessage(
      "通知栏显示停止按钮",
    ),
    "showPassword": MessageLookupByLibrary.simpleMessage("显示密码"),
    "shrink": MessageLookupByLibrary.simpleMessage("紧凑"),
    "sidebarBlur": MessageLookupByLibrary.simpleMessage("侧边栏背景模糊"),
    "sidebarBlurDesc": MessageLookupByLibrary.simpleMessage("侧边栏透出窗口后方模糊的桌面"),
    "silentLaunch": MessageLookupByLibrary.simpleMessage("静默启动"),
    "silentLaunchDesc": MessageLookupByLibrary.simpleMessage("静默启动时不显示窗口。"),
    "singleAdd": MessageLookupByLibrary.simpleMessage("单条添加"),
    "singleImport": MessageLookupByLibrary.simpleMessage("单条导入"),
    "singleShareLinkOnly": MessageLookupByLibrary.simpleMessage(
      "这里只能填写一条链接，多条请在列表的快速编辑中填写",
    ),
    "singleValueTip": m129,
    "size": MessageLookupByLibrary.simpleMessage("尺寸"),
    "skipCertVerify": MessageLookupByLibrary.simpleMessage("跳过证书验证"),
    "skipDomain": MessageLookupByLibrary.simpleMessage("跳过域名"),
    "skipDomainDesc": MessageLookupByLibrary.simpleMessage("嗅探到跳过域名中的域名时不予采用。"),
    "skipDstAddress": MessageLookupByLibrary.simpleMessage("跳过目标地址"),
    "skipSrcAddress": MessageLookupByLibrary.simpleMessage("跳过来源地址"),
    "slide": MessageLookupByLibrary.simpleMessage("滑动"),
    "smuxMaxConnections": MessageLookupByLibrary.simpleMessage("最大连接数"),
    "smuxMaxStreams": MessageLookupByLibrary.simpleMessage("最大流数"),
    "smuxMinStreams": MessageLookupByLibrary.simpleMessage("最小流数"),
    "smuxOnlyTcp": MessageLookupByLibrary.simpleMessage("Only TCP"),
    "smuxProtocol": MessageLookupByLibrary.simpleMessage("协议"),
    "smuxStatistic": MessageLookupByLibrary.simpleMessage("Statistic"),
    "sniffProtocols": MessageLookupByLibrary.simpleMessage("协议"),
    "sniffer": MessageLookupByLibrary.simpleMessage("域名嗅探"),
    "snifferStatusDesc": MessageLookupByLibrary.simpleMessage(
      "域名嗅探从 TLS、HTTP、QUIC 流量中识别域名，供规则匹配。",
    ),
    "socksPort": MessageLookupByLibrary.simpleMessage("Socks端口"),
    "sort": MessageLookupByLibrary.simpleMessage("排序"),
    "sortBySpeed": MessageLookupByLibrary.simpleMessage("按速率"),
    "sortByTime": MessageLookupByLibrary.simpleMessage("按时间"),
    "sortByTraffic": MessageLookupByLibrary.simpleMessage("按流量"),
    "source": MessageLookupByLibrary.simpleMessage("来源"),
    "sourceIp": MessageLookupByLibrary.simpleMessage("源IP"),
    "specialProxy": MessageLookupByLibrary.simpleMessage("特殊代理"),
    "specialRules": MessageLookupByLibrary.simpleMessage("特殊规则"),
    "speedStatistics": MessageLookupByLibrary.simpleMessage("网速统计"),
    "splitStrategy": MessageLookupByLibrary.simpleMessage("分流策略"),
    "splitStrategyNotEmpty": MessageLookupByLibrary.simpleMessage("分流策略不能为空"),
    "ssidsEmpty": MessageLookupByLibrary.simpleMessage("SSIDs为空"),
    "stackMode": MessageLookupByLibrary.simpleMessage("栈模式"),
    "stackTrace": MessageLookupByLibrary.simpleMessage("堆栈信息"),
    "standard": MessageLookupByLibrary.simpleMessage("标准"),
    "standardModeDesc": MessageLookupByLibrary.simpleMessage(
      "标准模式，在配置的基础上附加规则",
    ),
    "start": MessageLookupByLibrary.simpleMessage("启动"),
    "startFromScratch": MessageLookupByLibrary.simpleMessage("从零开始"),
    "startVpn": MessageLookupByLibrary.simpleMessage("正在启动VPN…"),
    "startupAndBackground": MessageLookupByLibrary.simpleMessage("启动与后台"),
    "staticShareLinkNoUpdate": MessageLookupByLibrary.simpleMessage(
      "分享链接（不更新）",
    ),
    "status": MessageLookupByLibrary.simpleMessage("状态"),
    "statusDesc": MessageLookupByLibrary.simpleMessage("关闭 DNS 后将使用系统 DNS。"),
    "stop": MessageLookupByLibrary.simpleMessage("暂停"),
    "stopVpn": MessageLookupByLibrary.simpleMessage("正在停止VPN…"),
    "strategy": MessageLookupByLibrary.simpleMessage("策略"),
    "strictRoute": MessageLookupByLibrary.simpleMessage("严格路由"),
    "strictRouteDesc": MessageLookupByLibrary.simpleMessage(
      "严格路由防止 DNS 等流量绕过虚拟网卡，开启后其他设备将无法访问本机。",
    ),
    "style": MessageLookupByLibrary.simpleMessage("风格"),
    "subLinkHint": MessageLookupByLibrary.simpleMessage("可选，填写后自动创建分组"),
    "subLinks": MessageLookupByLibrary.simpleMessage("副链接"),
    "subProfiles": MessageLookupByLibrary.simpleMessage("副配置"),
    "subRule": MessageLookupByLibrary.simpleMessage("子规则"),
    "subRuleEmpty": MessageLookupByLibrary.simpleMessage("子规则为空"),
    "subRuleNotEmpty": MessageLookupByLibrary.simpleMessage("子规则不能为空"),
    "submit": MessageLookupByLibrary.simpleMessage("提交"),
    "subscriptionInfo": MessageLookupByLibrary.simpleMessage("订阅信息"),
    "sudoPasswordTitle": MessageLookupByLibrary.simpleMessage("输入 sudo 密码"),
    "suspended": MessageLookupByLibrary.simpleMessage("挂起中…"),
    "switchKernelConfirmAndroid": m130,
    "switchKernelConfirmDesktop": m131,
    "switchKernelFailed": m132,
    "switchKernelSuccess": m133,
    "switchKernelTitle": MessageLookupByLibrary.simpleMessage("切换内核"),
    "switchProfile": MessageLookupByLibrary.simpleMessage("切换配置"),
    "sync": MessageLookupByLibrary.simpleMessage("同步"),
    "system": MessageLookupByLibrary.simpleMessage("系统"),
    "systemApp": MessageLookupByLibrary.simpleMessage("系统应用"),
    "systemProxy": MessageLookupByLibrary.simpleMessage("系统代理"),
    "tab": MessageLookupByLibrary.simpleMessage("标签页"),
    "tabAnimation": MessageLookupByLibrary.simpleMessage("选项卡动画"),
    "tapToAuthorize": MessageLookupByLibrary.simpleMessage("点击授权"),
    "tcpConcurrent": MessageLookupByLibrary.simpleMessage("TCP并发"),
    "testInterval": MessageLookupByLibrary.simpleMessage("测试间隔"),
    "testUrl": MessageLookupByLibrary.simpleMessage("测速链接"),
    "testWhenUsed": MessageLookupByLibrary.simpleMessage("使用时测试"),
    "textScale": MessageLookupByLibrary.simpleMessage("文本缩放"),
    "textScalePreview": MessageLookupByLibrary.simpleMessage("应用内的文字将以这个大小显示"),
    "theme": MessageLookupByLibrary.simpleMessage("主题"),
    "themeColor": MessageLookupByLibrary.simpleMessage("主题色彩"),
    "themeDesc": MessageLookupByLibrary.simpleMessage("设置深色模式，调整色彩"),
    "themeMode": MessageLookupByLibrary.simpleMessage("主题模式"),
    "tight": MessageLookupByLibrary.simpleMessage("紧凑"),
    "time": MessageLookupByLibrary.simpleMessage("时间"),
    "timeout": MessageLookupByLibrary.simpleMessage("超时"),
    "tip": MessageLookupByLibrary.simpleMessage("提示"),
    "toggle": MessageLookupByLibrary.simpleMessage("切换"),
    "tolerance": MessageLookupByLibrary.simpleMessage("容差"),
    "tonalSpotScheme": MessageLookupByLibrary.simpleMessage("调性点缀"),
    "tools": MessageLookupByLibrary.simpleMessage("工具"),
    "torch": MessageLookupByLibrary.simpleMessage("手电筒"),
    "total": MessageLookupByLibrary.simpleMessage("总计"),
    "totalTraffic": MessageLookupByLibrary.simpleMessage("总流量"),
    "tproxyPort": MessageLookupByLibrary.simpleMessage("Tproxy端口"),
    "trafficUsage": MessageLookupByLibrary.simpleMessage("流量统计"),
    "transport": MessageLookupByLibrary.simpleMessage("传输协议"),
    "tun": MessageLookupByLibrary.simpleMessage("虚拟网卡"),
    "tunAuthorizationFailed": MessageLookupByLibrary.simpleMessage(
      "虚拟网卡授权失败，已关闭。",
    ),
    "tunDesc": MessageLookupByLibrary.simpleMessage("虚拟网卡仅在管理员模式生效。"),
    "tunVirtualAddress": MessageLookupByLibrary.simpleMessage("虚拟网卡地址"),
    "turnOff": MessageLookupByLibrary.simpleMessage("关闭"),
    "turnOn": MessageLookupByLibrary.simpleMessage("开启"),
    "udpRelayMode": MessageLookupByLibrary.simpleMessage("UDP 中继模式"),
    "undo": MessageLookupByLibrary.simpleMessage("撤销"),
    "unifiedDelay": MessageLookupByLibrary.simpleMessage("统一延迟"),
    "unknown": MessageLookupByLibrary.simpleMessage("未知"),
    "unknownNetworkError": MessageLookupByLibrary.simpleMessage("未知网络错误"),
    "unmaximize": MessageLookupByLibrary.simpleMessage("向下还原"),
    "unnamed": MessageLookupByLibrary.simpleMessage("未命名"),
    "unpinWindow": MessageLookupByLibrary.simpleMessage("取消置顶"),
    "update": MessageLookupByLibrary.simpleMessage("更新"),
    "upload": MessageLookupByLibrary.simpleMessage("上传"),
    "uploadBandwidth": MessageLookupByLibrary.simpleMessage("上行带宽"),
    "url": MessageLookupByLibrary.simpleMessage("URL"),
    "urlTip": m134,
    "useHosts": MessageLookupByLibrary.simpleMessage("使用Hosts"),
    "useSystemHosts": MessageLookupByLibrary.simpleMessage("使用系统Hosts"),
    "usedTraffic": MessageLookupByLibrary.simpleMessage("已用流量"),
    "userAgent": MessageLookupByLibrary.simpleMessage("用户代理"),
    "username": MessageLookupByLibrary.simpleMessage("用户名"),
    "value": MessageLookupByLibrary.simpleMessage("值"),
    "vibrantScheme": MessageLookupByLibrary.simpleMessage("活力"),
    "view": MessageLookupByLibrary.simpleMessage("查看"),
    "virtualIpv4": MessageLookupByLibrary.simpleMessage("虚拟 IPv4"),
    "vpnConfigChangeDetected": MessageLookupByLibrary.simpleMessage(
      "检测到VPN相关配置改动",
    ),
    "vpnEnableDesc": MessageLookupByLibrary.simpleMessage(
      "VPN 通过 VpnService 自动路由系统所有流量。",
    ),
    "vpnTip": MessageLookupByLibrary.simpleMessage("重启VPN后改变生效"),
    "webDAVConfiguration": MessageLookupByLibrary.simpleMessage("WebDAV配置"),
    "whitelistMode": MessageLookupByLibrary.simpleMessage("白名单模式"),
    "writeToSystem": MessageLookupByLibrary.simpleMessage("写入系统"),
    "writeToSystemDesc": MessageLookupByLibrary.simpleMessage(
      "写入系统会同时设置系统时钟，Android 上不生效。",
    ),
    "yearsAgo": m135,
    "yearsAgoShort": m136,
    "yes": MessageLookupByLibrary.simpleMessage("是"),
    "zhCN": MessageLookupByLibrary.simpleMessage("中文简体"),
  };
}
