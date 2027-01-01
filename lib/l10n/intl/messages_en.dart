// DO NOT EDIT. This is code generated via package:intl/generate_localized.dart
// This is a library that provides messages for a en locale. All the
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
  String get localeName => 'en';

  static String m0(name) => "Added ${name}";

  static String m1(name) => "Clear IP/domain stats for \"${name}\"?";

  static String m2(value) => "Copied: ${value}";

  static String m3(name) => "Cleared IP/domain stats for \"${name}\"";

  static String m4(previous) =>
      "Previous group ${previous} is unavailable and auto-detect failed; proxy rules are paused";

  static String m5(previous, next) =>
      "Previous group ${previous} is unavailable; automatically switched to ${next}";

  static String m6(count) =>
      "Reset all ${count} configured rules on this platform to default? Captured processes and traffic stats will not be cleared.";

  static String m7(count) => "Reset ${count} rules to default";

  static String m8(count) => "Captured ${count} times";

  static String m9(days) => "Every ${days} d";

  static String m10(count, skipped) =>
      "${count} to add, ${skipped} skipped as existing";

  static String m11(detail) => "Couldn\'t clear the data: ${detail}";

  static String m12(homeDir) =>
      "App data directory (${homeDir}) is missing or is a symlink/junction, which concord rejects.";

  static String m13(path, homeDir) =>
      "concord cannot access ${path} because it is outside the app data directory (${homeDir}).";

  static String m14(path) =>
      "concord refused access to ${path}. Check for symlinks, junctions, or hard links in the app data directory, or re-authorize the Helper service.";

  static String m15(path) =>
      "concord refused to follow a symlink or junction at ${path}.";

  static String m16(code) =>
      "Windows refused to run FlClashCore.exe (error ${code}). An app control policy such as Smart App Control or AppLocker blocks unsigned programs; allow FlClash in that policy or turn it off, then try again.";

  static String m17(name) =>
      "The app failed to finish launching twice in a row. To break the loop, the profile ${name} has been deselected and automatic setup was skipped. You can select it again at any time.";

  static String m18(url) => "Do you want to create a profile from ${url}?";

  static String m19(message) => "The core cannot parse this proxy: ${message}";

  static String m20(proxy, target) =>
      "${proxy} dials through ${target}, which leads back to ${proxy}, so the dial loops";

  static String m21(name) =>
      "The name ${name} is already used by another proxy or proxy group";

  static String m22(path) =>
      "Proxy groups reference each other in a loop: ${path}";

  static String m23(name) =>
      "The empty fallback must be a proxy, but ${name} does not exist or is a proxy group";

  static String m24(name, message) =>
      "${name} is not a valid regex: ${message}";

  static String m25(name) => "The dialer proxy ${name} does not exist";

  static String m26(names) => "These proxy providers do not exist: ${names}";

  static String m27(names) =>
      "These proxies or policies do not exist: ${names}";

  static String m28(name) =>
      "${name} is a built-in policy name and cannot be used here";

  static String m29(count) =>
      "${count} items have problems, and applying this profile may fail";

  static String m30(count) =>
      "${Intl.plural(count, one: '1 day ago', other: '${count} days ago')}";

  static String m31(count) => "${Intl.plural(count, other: '${count}d ago')}";

  static String m32(label) =>
      "Are you sure you want to delete the selected ${label}?";

  static String m33(label) => "Are you sure you want to delete this ${label}?";

  static String m34(label) => "${label} details";

  static String m35(name) =>
      "Dialing through ${name} leads back to the proxy that uses it, so the connection was stopped";

  static String m36(label) => "${label} cannot be empty";

  static String m37(label) => "${label} already exists";

  static String m38(count) => "${count} items failed";

  static String m39(label, message) => "${label}: ${message}";

  static String m40(name) => "${name} is already up to date";

  static String m41(name) => "${name} updated";

  static String m42(action) =>
      "Already used by “${action}”. Saving moves it here.";

  static String m43(modifiers) => "Include at least one of ${modifiers}";

  static String m44(count) =>
      "${Intl.plural(count, one: '1 hour ago', other: '${count} hours ago')}";

  static String m45(count) => "${Intl.plural(count, other: '${count}h ago')}";

  static String m46(count) =>
      "${Intl.plural(count, one: '1 hour', other: '${count} hours')}";

  static String m47(target) => "${target} is an invalid policy";

  static String m48(proxyName) => "${proxyName} is an invalid proxy";

  static String m49(providerName) =>
      "${providerName} is an invalid proxy provider";

  static String m50(ruleSet) => "${ruleSet} is an invalid rule set";

  static String m51(subRule) => "${subRule} is an invalid SUB_RULE";

  static String m52(score) =>
      "Based on direct traffic observations for this IP, the fraud score is ${score}.";

  static String m53(score, isp) =>
      "No direct traffic data for this IP; using the overall risk score ${score} of network ${isp}.";

  static String m54(count) =>
      "${Intl.plural(count, one: '1 item', other: '${count} items')}";

  static String m55(line, message) => "Line ${line}: ${message}";

  static String m56(appName) =>
      "1. Open System Settings > Privacy & Security\n2. Choose Location Services\n3. Find and check ${appName} in the list\n\nWhen you are done, return to the app to continue. Thank you for your cooperation.";

  static String m57(label, max) => "${label} must be at most ${max} characters";

  static String m58(size) => "Released ${size}";

  static String m59(count) =>
      "${Intl.plural(count, one: '1 minute ago', other: '${count} minutes ago')}";

  static String m60(count) => "${Intl.plural(count, other: '${count}m ago')}";

  static String m61(count) =>
      "${Intl.plural(count, one: '1 month ago', other: '${count} months ago')}";

  static String m62(count) => "${Intl.plural(count, other: '${count}mo ago')}";

  static String m63(code) =>
      "The server denied access (HTTP ${code}). The link may have expired, or the credentials are wrong";

  static String m64(code) => "The server rejected the request (HTTP ${code})";

  static String m65(code) =>
      "Nothing was found at this address (HTTP ${code}). Check that the URL is correct";

  static String m66(detail) => "Network request failed: ${detail}";

  static String m67(code) =>
      "The server ran into a problem (HTTP ${code}). Try again later";

  static String m68(label) => "No ${label} yet";

  static String m69(label, min, max) =>
      "${label} must be between ${min} and ${max}";

  static String m70(label) => "${label} must be a number";

  static String m71(profile) =>
      "Cleared outbound override on ${profile} and reloaded";

  static String m72(max) => "Enter an integer between 0 and ${max}";

  static String m73(profile, modified, matched) =>
      "Applied to ${profile} (${modified} / ${matched} modified)";

  static String m74(label) => "${label} must be between 1024 and 49151";

  static String m75(count, matched) => "${count} set · ${matched} matched";

  static String m76(protocol) =>
      "Delete the parameter override rule for ${protocol}? Removing it triggers a hot reload and restores the original profile values.";

  static String m77(max) => "Exceeds allowed maximum (${max})";

  static String m78(value) => "Integer; blank or 0 omits (core ref ${value})";

  static String m79(value) => "ms; blank or 0 omits (core ref ${value})";

  static String m80(value) => "MiB; blank or 0 omits (core ref ${value})";

  static String m81(bytes) => "→ ${bytes} B";

  static String m82(mbps) => "→ ${mbps} Mbps";

  static String m83(rounded, mbps) =>
      "Rounded to ${rounded} MB/s → ${mbps} Mbps";

  static String m84(count) => "${count} protocol rules";

  static String m85(modified, matched) =>
      "Updated ${modified} / ${matched} nodes and reloaded";

  static String m86(profile, modified, matched) =>
      "${profile}: updated ${modified} / ${matched} nodes and reloaded";

  static String m87(matched) =>
      "Rule saved (${matched} matched, file unchanged)";

  static String m88(profile, matched) =>
      "${profile}: rule saved (${matched} matched, file unchanged) and reloaded";

  static String m89(profile, modified, matched) =>
      "${profile}: updated ${modified} / ${matched} nodes and refreshed referencing profiles";

  static String m90(profile) =>
      "Hot reload failed; rolled back ${profile} file and rule";

  static String m91(count) => "+${count} external pending";

  static String m92(label, profiles) =>
      "${label} is still used by ${profiles}, which will not work properly once it is deleted. Are you sure you want to delete it?";

  static String m93(count, label) =>
      "${Intl.plural(count, one: '1 proxy', other: '${label} proxies')}";

  static String m94(name, count) => "${name} and others (${count} proxies)";

  static String m95(removed) =>
      "These proxies will be deleted: ${removed}. A line whose name changed counts as a new proxy, and custom profiles naming the deleted ones will flag them as missing. Apply anyway?";

  static String m96(removed, added) =>
      "These proxies will be deleted: ${removed}. These will be added: ${added}. A line whose name changed counts as a new proxy, and custom profiles naming the deleted ones will flag them as missing. Apply anyway?";

  static String m97(count) =>
      "Also apply to ${count} existing chain(s) in this profile";

  static String m98(names) =>
      "Removed chained proxies with no available nodes: ${names}.";

  static String m99(max) =>
      "Multi-hop chains cannot exceed ${max} combinations. Reduce node counts on some hops.";

  static String m100(name, detail) =>
      "${name} (derived name collides with ${detail})";

  static String m101(name) => "${name} (duplicate chain name)";

  static String m102(name, detail) =>
      "${name} (duplicate node after trimming: ${detail})";

  static String m103(name) => "${name} (reserved name or internal prefix)";

  static String m104(name) => "${name} (conflicts with existing group)";

  static String m105(name) => "${name} (conflicts with existing node)";

  static String m106(count) => "${count} chains";

  static String m107(name) =>
      "Delete chained proxy \"${name}\" and clear its selections?";

  static String m108(count) =>
      "About ${count} derived nodes will be generated; large counts slow down each probe round.";

  static String m109(hops) => "${hops} hops";

  static String m110(current, max) => "${current}/${max} hops";

  static String m111(max) => "A chain supports at most ${max} hops.";

  static String m112(details) =>
      "Chained proxy name conflicts detected: ${details}.";

  static String m113(details) =>
      "Removed missing nodes from chained proxies: ${details}.";

  static String m114(field) => "${field} must be a non-negative integer";

  static String m115(index) => "Relay hop ${index}";

  static String m116(count, names) =>
      "${count} added rules still reference removed chains (${names}).";

  static String m117(error) =>
      "Script evaluation failed; skipped chained proxy cleanup: ${error}";

  static String m118(count) => "${count} selected";

  static String m119(count) =>
      "This subscription returned only ${count} nodes with no overlap with existing chains, so automatic cleanup was skipped.";

  static String m120(label) =>
      "${label} is still named by rules, proxy groups, dialer proxies, DNS or NTP in this profile, which stop working once it is deleted. Are you sure you want to delete it?";

  static String m121(count, label) =>
      "${Intl.plural(count, one: '1 rule', other: '${label} rules')}";

  static String m122(appName) => "${appName} (Safe mode)";

  static String m123(count) =>
      "${Intl.plural(count, one: '1 second', other: '${count} seconds')}";

  static String m124(count) => "${count} in effect";

  static String m125(count) => "${count} selected";

  static String m126(time) => "Checked at ${time}";

  static String m127(count) =>
      "${Intl.plural(count, one: '1 setting', other: '${count} settings')}";

  static String m128(link) => "No proxy could be read from ${link}";

  static String m129(label) => "${label} must be a single item";

  static String m130(current, target) =>
      "Switch from ${current} to ${target}? Active VPN/proxy connections will be disconnected and the app will restart to release the old kernel.";

  static String m131(current, target) =>
      "Switch from ${current} to ${target}? Active proxy connections will be disconnected, the old kernel process will stop completely, and the new kernel will start.";

  static String m132(error) => "Failed to switch kernel: ${error}";

  static String m133(target) => "Switched to ${target}";

  static String m134(label) => "${label} must be a URL";

  static String m135(count) =>
      "${Intl.plural(count, one: '1 year ago', other: '${count} years ago')}";

  static String m136(count) => "${Intl.plural(count, other: '${count}y ago')}";

  final messages = _notInlinedMessages(_notInlinedMessages);
  static Map<String, Function> _notInlinedMessages(_) => <String, Function>{
    "about": MessageLookupByLibrary.simpleMessage("About"),
    "accessControl": MessageLookupByLibrary.simpleMessage("Access control"),
    "accessControlAddExecutable": MessageLookupByLibrary.simpleMessage(
      "Add executable",
    ),
    "accessControlAddProcessName": MessageLookupByLibrary.simpleMessage(
      "Add process name",
    ),
    "accessControlAddedProcess": m0,
    "accessControlAllowDesc": MessageLookupByLibrary.simpleMessage(
      "Only selected apps go through the VPN",
    ),
    "accessControlAndroidVpnHint": MessageLookupByLibrary.simpleMessage(
      "Android app package matching requires VPN mode",
    ),
    "accessControlClearEndpointStats": MessageLookupByLibrary.simpleMessage(
      "Clear IP/domain stats",
    ),
    "accessControlClearEndpointStatsConfirm": MessageLookupByLibrary.simpleMessage(
      "Clear recorded IP/domain stats for all processes and apps? Traffic stats and access control rules will not be affected.",
    ),
    "accessControlClearHistory": MessageLookupByLibrary.simpleMessage(
      "Clear unconfigured history",
    ),
    "accessControlClearTrafficStats": MessageLookupByLibrary.simpleMessage(
      "Clear traffic stats",
    ),
    "accessControlClearTrafficStatsConfirm": MessageLookupByLibrary.simpleMessage(
      "Clear recorded traffic stats for all processes and apps? Access control rules will not be affected.",
    ),
    "accessControlDesc": MessageLookupByLibrary.simpleMessage(
      "Control which apps use the proxy",
    ),
    "accessControlDisabledAndPausedDesc": MessageLookupByLibrary.simpleMessage(
      "App access control is off (paused; resume manually after turning on)",
    ),
    "accessControlDisabledDesc": MessageLookupByLibrary.simpleMessage(
      "App access control is disabled",
    ),
    "accessControlDisplayFilter": MessageLookupByLibrary.simpleMessage(
      "Display filter",
    ),
    "accessControlEmptyAndroid": MessageLookupByLibrary.simpleMessage(
      "No matching apps found",
    ),
    "accessControlEmptyAndroidFindProcess": MessageLookupByLibrary.simpleMessage(
      "No captured apps yet. Enable VPN and Find process, and route traffic through this app.",
    ),
    "accessControlEmptyDesktop": MessageLookupByLibrary.simpleMessage(
      "No processes captured yet. Enable Find process and route traffic through FlClash, or add an executable manually.",
    ),
    "accessControlEndpointStatsCleared": MessageLookupByLibrary.simpleMessage(
      "IP/domain stats cleared",
    ),
    "accessControlEndpointsClearData": MessageLookupByLibrary.simpleMessage(
      "Clear data",
    ),
    "accessControlEndpointsClearDataConfirm": m1,
    "accessControlEndpointsCopied": m2,
    "accessControlEndpointsCopy": MessageLookupByLibrary.simpleMessage("Copy"),
    "accessControlEndpointsDataCleared": m3,
    "accessControlEndpointsDomainColumn": MessageLookupByLibrary.simpleMessage(
      "Domain",
    ),
    "accessControlEndpointsEmpty": MessageLookupByLibrary.simpleMessage(
      "No records",
    ),
    "accessControlEndpointsIpColumn": MessageLookupByLibrary.simpleMessage(
      "IP",
    ),
    "accessControlEndpointsLimitBoth": MessageLookupByLibrary.simpleMessage(
      "IP and domain limits reached (65535 each). Least-connected and oldest entries are evicted automatically.",
    ),
    "accessControlEndpointsLimitDomain": MessageLookupByLibrary.simpleMessage(
      "Domain limit reached (65535). Least-connected and oldest entries are evicted automatically.",
    ),
    "accessControlEndpointsLimitIp": MessageLookupByLibrary.simpleMessage(
      "IP limit reached (65535). Least-connected and oldest entries are evicted automatically.",
    ),
    "accessControlEndpointsNextPage": MessageLookupByLibrary.simpleMessage(
      "Next page",
    ),
    "accessControlEndpointsPageInputHint": MessageLookupByLibrary.simpleMessage(
      "Page",
    ),
    "accessControlEndpointsPrevPage": MessageLookupByLibrary.simpleMessage(
      "Previous page",
    ),
    "accessControlEndpointsSort": MessageLookupByLibrary.simpleMessage(
      "Sort order",
    ),
    "accessControlEndpointsSortCountAsc": MessageLookupByLibrary.simpleMessage(
      "Connections (low to high)",
    ),
    "accessControlEndpointsSortCountDesc": MessageLookupByLibrary.simpleMessage(
      "Connections (high to low)",
    ),
    "accessControlEndpointsSortNameAsc": MessageLookupByLibrary.simpleMessage(
      "Name (A-Z)",
    ),
    "accessControlEndpointsSortNameDesc": MessageLookupByLibrary.simpleMessage(
      "Name (Z-A)",
    ),
    "accessControlEndpointsSortRecentAsc": MessageLookupByLibrary.simpleMessage(
      "Oldest first",
    ),
    "accessControlEndpointsSortRecentDesc":
        MessageLookupByLibrary.simpleMessage("Most recent first"),
    "accessControlFallbackAuto": MessageLookupByLibrary.simpleMessage(
      "Auto detect",
    ),
    "accessControlFallbackAutoTag": MessageLookupByLibrary.simpleMessage(
      "Detected automatically from current profile",
    ),
    "accessControlFallbackGroup": MessageLookupByLibrary.simpleMessage(
      "Proxy group",
    ),
    "accessControlFallbackManual": MessageLookupByLibrary.simpleMessage(
      "Manually locked for this profile",
    ),
    "accessControlFallbackMissing": MessageLookupByLibrary.simpleMessage(
      "No usable proxy group found; proxy rules are paused until you select one",
    ),
    "accessControlFallbackMissingWithPrevious": m4,
    "accessControlFallbackReplaced": m5,
    "accessControlFilterNonInternetApps": MessageLookupByLibrary.simpleMessage(
      "Hide apps without internet permission",
    ),
    "accessControlFilterSystemApps": MessageLookupByLibrary.simpleMessage(
      "Hide system apps",
    ),
    "accessControlFilterTotalTraffic": MessageLookupByLibrary.simpleMessage(
      "Total traffic (default)",
    ),
    "accessControlKeepPrivateDirect": MessageLookupByLibrary.simpleMessage(
      "Keep LAN & loopback direct in Proxy mode",
    ),
    "accessControlLegacyVpnBypass": MessageLookupByLibrary.simpleMessage(
      "Advanced: VPN bypass",
    ),
    "accessControlManualEntry": MessageLookupByLibrary.simpleMessage(
      "Added manually",
    ),
    "accessControlMatchName": MessageLookupByLibrary.simpleMessage("Name"),
    "accessControlMatchPath": MessageLookupByLibrary.simpleMessage("Path"),
    "accessControlNotAllowDesc": MessageLookupByLibrary.simpleMessage(
      "Selected apps are excluded from the VPN",
    ),
    "accessControlPause": MessageLookupByLibrary.simpleMessage("Pause"),
    "accessControlPausedDesc": MessageLookupByLibrary.simpleMessage(
      "App access control is paused",
    ),
    "accessControlReject": MessageLookupByLibrary.simpleMessage("Reject"),
    "accessControlRequiresFindProcess": MessageLookupByLibrary.simpleMessage(
      "Find process is disabled; rules and process discovery will not run",
    ),
    "accessControlRequiresRuleMode": MessageLookupByLibrary.simpleMessage(
      "Access control rules only apply in Rule mode",
    ),
    "accessControlResetRules": MessageLookupByLibrary.simpleMessage(
      "Reset rules",
    ),
    "accessControlResetRulesConfirm": m6,
    "accessControlResume": MessageLookupByLibrary.simpleMessage("Resume"),
    "accessControlRuleSavedInactive": MessageLookupByLibrary.simpleMessage(
      "Rule saved, but access control is currently inactive",
    ),
    "accessControlRulesReset": m7,
    "accessControlSeenCount": m8,
    "accessControlSelect": MessageLookupByLibrary.simpleMessage("Select"),
    "accessControlSettings": MessageLookupByLibrary.simpleMessage(
      "Access control settings",
    ),
    "accessControlSource": MessageLookupByLibrary.simpleMessage("List source"),
    "accessControlSourceAppList": MessageLookupByLibrary.simpleMessage(
      "Authorized app list",
    ),
    "accessControlSourceFindProcess": MessageLookupByLibrary.simpleMessage(
      "Find process",
    ),
    "accessControlTrafficResetCustom": MessageLookupByLibrary.simpleMessage(
      "Custom days",
    ),
    "accessControlTrafficResetCycle": MessageLookupByLibrary.simpleMessage(
      "Traffic reset cycle",
    ),
    "accessControlTrafficResetDays": m9,
    "accessControlTrafficResetDaysLabel": MessageLookupByLibrary.simpleMessage(
      "Days",
    ),
    "accessControlTrafficResetInvalidDays":
        MessageLookupByLibrary.simpleMessage(
          "Enter an integer between 1 and 3650",
        ),
    "accessControlTrafficResetNever": MessageLookupByLibrary.simpleMessage(
      "Never",
    ),
    "accessControlTrafficStatsCleared": MessageLookupByLibrary.simpleMessage(
      "Traffic stats cleared",
    ),
    "account": MessageLookupByLibrary.simpleMessage("Account"),
    "action": MessageLookupByLibrary.simpleMessage("Action"),
    "actionDelayTest": MessageLookupByLibrary.simpleMessage("Test all delays"),
    "actionDirectMode": MessageLookupByLibrary.simpleMessage("Direct mode"),
    "actionGlobalMode": MessageLookupByLibrary.simpleMessage("Global mode"),
    "actionMode": MessageLookupByLibrary.simpleMessage("Switch mode"),
    "actionProxy": MessageLookupByLibrary.simpleMessage("System proxy"),
    "actionRuleMode": MessageLookupByLibrary.simpleMessage("Rule mode"),
    "actionStart": MessageLookupByLibrary.simpleMessage("Start/Stop"),
    "actionTun": MessageLookupByLibrary.simpleMessage("TUN"),
    "actionUpdateProfiles": MessageLookupByLibrary.simpleMessage(
      "Update profiles",
    ),
    "actionView": MessageLookupByLibrary.simpleMessage("Show/Hide"),
    "add": MessageLookupByLibrary.simpleMessage("Add"),
    "addCustomProxy": MessageLookupByLibrary.simpleMessage("Add proxy"),
    "addFilters": MessageLookupByLibrary.simpleMessage("Add filters"),
    "addNodes": MessageLookupByLibrary.simpleMessage("Add nodes"),
    "addOverrideEntry": MessageLookupByLibrary.simpleMessage(
      "Add override entry",
    ),
    "addProfile": MessageLookupByLibrary.simpleMessage("Add profile"),
    "addProxyGroup": MessageLookupByLibrary.simpleMessage("Add proxy group"),
    "addProxyProviders": MessageLookupByLibrary.simpleMessage(
      "Add proxy providers",
    ),
    "addRule": MessageLookupByLibrary.simpleMessage("Add rule"),
    "addSettingEntry": MessageLookupByLibrary.simpleMessage("Add setting"),
    "addSsid": MessageLookupByLibrary.simpleMessage("Add SSID"),
    "addSubLink": MessageLookupByLibrary.simpleMessage("Add secondary link"),
    "addSubProfile": MessageLookupByLibrary.simpleMessage(
      "Add secondary profile",
    ),
    "addWidget": MessageLookupByLibrary.simpleMessage("Add widget"),
    "addedRules": MessageLookupByLibrary.simpleMessage("Added rules"),
    "additionalParameters": MessageLookupByLibrary.simpleMessage(
      "Additional parameters",
    ),
    "additionalPrefix": MessageLookupByLibrary.simpleMessage("Name prefix"),
    "additionalSuffix": MessageLookupByLibrary.simpleMessage("Name suffix"),
    "address": MessageLookupByLibrary.simpleMessage("Address"),
    "addressHelp": MessageLookupByLibrary.simpleMessage(
      "WebDAV server address",
    ),
    "addressTip": MessageLookupByLibrary.simpleMessage(
      "Please enter a valid WebDAV address",
    ),
    "advancedConfig": MessageLookupByLibrary.simpleMessage(
      "Advanced configuration",
    ),
    "advancedConfigDesc": MessageLookupByLibrary.simpleMessage(
      "Network, DNS, added rules, and scripts",
    ),
    "ageEncryptedProfile": MessageLookupByLibrary.simpleMessage(
      "Encrypted profile",
    ),
    "ageSecretKey": MessageLookupByLibrary.simpleMessage("Age secret key"),
    "ageSecretKeyRequiredTip": MessageLookupByLibrary.simpleMessage(
      "This profile is encrypted with age and needs an age secret key to decrypt",
    ),
    "agree": MessageLookupByLibrary.simpleMessage("Agree"),
    "allowBypass": MessageLookupByLibrary.simpleMessage(
      "Allow apps to bypass VPN",
    ),
    "allowLan": MessageLookupByLibrary.simpleMessage("Allow LAN"),
    "allowedIps": MessageLookupByLibrary.simpleMessage("Allowed IPs"),
    "app": MessageLookupByLibrary.simpleMessage("App"),
    "appAccessControl": MessageLookupByLibrary.simpleMessage(
      "App access control",
    ),
    "appIconDesign": MessageLookupByLibrary.simpleMessage("App icon design"),
    "appProxiesEmpty": MessageLookupByLibrary.simpleMessage("No local proxies"),
    "appendSystemDns": MessageLookupByLibrary.simpleMessage(
      "Append system DNS",
    ),
    "authentication": MessageLookupByLibrary.simpleMessage("Authentication"),
    "authenticationDesc": MessageLookupByLibrary.simpleMessage(
      "Authentication asks for a username and password on the local proxy port.",
    ),
    "authenticationSystemProxyDesc": MessageLookupByLibrary.simpleMessage(
      "The system proxy is not applied while authentication is on.",
    ),
    "authorize": MessageLookupByLibrary.simpleMessage("Authorize"),
    "authorized": MessageLookupByLibrary.simpleMessage("Authorized"),
    "auto": MessageLookupByLibrary.simpleMessage("Auto"),
    "autoCheckUpdate": MessageLookupByLibrary.simpleMessage(
      "Auto check for updates",
    ),
    "autoCloseConnections": MessageLookupByLibrary.simpleMessage(
      "Auto close connections",
    ),
    "autoCloseConnectionsDesc": MessageLookupByLibrary.simpleMessage(
      "Auto close connections drops open connections when you switch proxies.",
    ),
    "autoLaunch": MessageLookupByLibrary.simpleMessage("Auto launch"),
    "autoPollInterval": MessageLookupByLibrary.simpleMessage(
      "Auto-poll interval",
    ),
    "autoPollIntervalInvalid": MessageLookupByLibrary.simpleMessage(
      "Enter a positive integer between 30 and 2592000",
    ),
    "autoRoute": MessageLookupByLibrary.simpleMessage("Automatic routing"),
    "autoRun": MessageLookupByLibrary.simpleMessage("Auto run"),
    "autoRunDesc": MessageLookupByLibrary.simpleMessage(
      "Auto run starts the proxy when the app opens.",
    ),
    "autoSetSystemDns": MessageLookupByLibrary.simpleMessage(
      "Auto-set system DNS",
    ),
    "autoUpdate": MessageLookupByLibrary.simpleMessage("Auto update"),
    "autoUpdateInterval": MessageLookupByLibrary.simpleMessage(
      "Auto-update interval (minutes)",
    ),
    "back": MessageLookupByLibrary.simpleMessage("Back"),
    "backup": MessageLookupByLibrary.simpleMessage("Backup"),
    "backupAndRestore": MessageLookupByLibrary.simpleMessage(
      "Backup and restore",
    ),
    "backupAndRestoreDesc": MessageLookupByLibrary.simpleMessage(
      "Sync data via WebDAV or files",
    ),
    "backupFromNewerVersion": MessageLookupByLibrary.simpleMessage(
      "This backup comes from a newer version of the app. Update the app before restoring it",
    ),
    "backupSuccess": MessageLookupByLibrary.simpleMessage("Backup successful"),
    "basicInfo": MessageLookupByLibrary.simpleMessage("Basic info"),
    "basicStrategy": MessageLookupByLibrary.simpleMessage("Basic strategies"),
    "batchAdd": MessageLookupByLibrary.simpleMessage("Batch add"),
    "batchImport": MessageLookupByLibrary.simpleMessage("Batch import"),
    "batchLinkInputTip": MessageLookupByLibrary.simpleMessage(
      "One link per line",
    ),
    "batchListInputTip": MessageLookupByLibrary.simpleMessage(
      "One item per line, or separated by commas",
    ),
    "batchMapInputTip": MessageLookupByLibrary.simpleMessage(
      "One entry per line: key, a space, then value",
    ),
    "batchPreviewTip": m10,
    "batchUrlInputTip": MessageLookupByLibrary.simpleMessage(
      "One URL per line",
    ),
    "batteryOptimizationDesc": MessageLookupByLibrary.simpleMessage(
      "Ignore battery optimization keeps the app running in the background.",
    ),
    "bind": MessageLookupByLibrary.simpleMessage("Bind"),
    "blacklistMode": MessageLookupByLibrary.simpleMessage("Blacklist mode"),
    "blockConnection": MessageLookupByLibrary.simpleMessage("Block connection"),
    "bypassDomain": MessageLookupByLibrary.simpleMessage("Bypass domains"),
    "bypassDomainDesc": MessageLookupByLibrary.simpleMessage(
      "Bypass domains apply only while the system proxy is on.",
    ),
    "bypassPrivateRoute": MessageLookupByLibrary.simpleMessage(
      "Bypass private addresses",
    ),
    "bypassPrivateRouteDesc": MessageLookupByLibrary.simpleMessage(
      "With Bypass private addresses on, LAN, loopback and multicast addresses skip TUN.",
    ),
    "cache": MessageLookupByLibrary.simpleMessage("Cache"),
    "cacheAlgorithm": MessageLookupByLibrary.simpleMessage("Cache algorithm"),
    "cacheCorrupt": MessageLookupByLibrary.simpleMessage(
      "The cache is corrupted. Clear it?",
    ),
    "cacheMaxSize": MessageLookupByLibrary.simpleMessage("Cache size"),
    "cameraPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "Allow camera access in system settings to scan QR codes, or choose a QR code image from the album.",
    ),
    "cameraPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "Camera permission required",
    ),
    "cameraUnavailable": MessageLookupByLibrary.simpleMessage(
      "Camera unavailable",
    ),
    "cancel": MessageLookupByLibrary.simpleMessage("Cancel"),
    "cancelSelectAll": MessageLookupByLibrary.simpleMessage("Deselect all"),
    "cannotSave": MessageLookupByLibrary.simpleMessage("Can\'t save"),
    "changeProxyFailedTip": MessageLookupByLibrary.simpleMessage(
      "Failed to switch proxy; the previous selection has been restored",
    ),
    "changelogBreaking": MessageLookupByLibrary.simpleMessage(
      "Breaking changes",
    ),
    "changelogFeatures": MessageLookupByLibrary.simpleMessage("New features"),
    "changelogFixes": MessageLookupByLibrary.simpleMessage("Bug fixes"),
    "changelogPerformance": MessageLookupByLibrary.simpleMessage("Performance"),
    "changelogReverts": MessageLookupByLibrary.simpleMessage("Reverts"),
    "checkCertificate": MessageLookupByLibrary.simpleMessage(
      "Verify TLS certificates",
    ),
    "checkCertificateDesc": MessageLookupByLibrary.simpleMessage(
      "With TLS verification off, subscriptions and backups are open to man-in-the-middle attacks.",
    ),
    "checkUpdate": MessageLookupByLibrary.simpleMessage("Check for updates"),
    "checkUpdateError": MessageLookupByLibrary.simpleMessage(
      "The app is already up to date",
    ),
    "cipher": MessageLookupByLibrary.simpleMessage("Cipher"),
    "clearData": MessageLookupByLibrary.simpleMessage("Clear data"),
    "clearDataAndExitTip": MessageLookupByLibrary.simpleMessage(
      "This deletes all profiles, settings, and local data, then closes the app. Open it again to start fresh.",
    ),
    "clearDataFailed": m11,
    "clearSearch": MessageLookupByLibrary.simpleMessage("Clear search"),
    "clientFingerprint": MessageLookupByLibrary.simpleMessage(
      "Client fingerprint",
    ),
    "clipboardExport": MessageLookupByLibrary.simpleMessage(
      "Export to clipboard",
    ),
    "clipboardImport": MessageLookupByLibrary.simpleMessage(
      "Import from clipboard",
    ),
    "clipboardWriteFailed": MessageLookupByLibrary.simpleMessage(
      "Couldn\'t copy to the clipboard. The selection may be too large",
    ),
    "close": MessageLookupByLibrary.simpleMessage("Close"),
    "closeConnections": MessageLookupByLibrary.simpleMessage(
      "Close connections",
    ),
    "color": MessageLookupByLibrary.simpleMessage("Color"),
    "colorSchemes": MessageLookupByLibrary.simpleMessage("Color schemes"),
    "columns": MessageLookupByLibrary.simpleMessage("Columns"),
    "compatible": MessageLookupByLibrary.simpleMessage("Compatibility mode"),
    "concordCongestionControllerDesc": MessageLookupByLibrary.simpleMessage(
      "concord uses its built-in Rust TCP/IP stack (supports cubic, reno, and bbr; bbr3 falls back to cubic).",
    ),
    "concordPathHomeUnavailableTip": m12,
    "concordPathOutsideHomeTip": m13,
    "concordPathPermissionDeniedTip": m14,
    "concordPathSymlinkTip": m15,
    "concordTunNotice": MessageLookupByLibrary.simpleMessage(
      "concord uses its built-in native Rust stack, so stack selection is hidden. DNS hijack and routing options remain active.",
    ),
    "confirm": MessageLookupByLibrary.simpleMessage("Confirm"),
    "confirmClearAllData": MessageLookupByLibrary.simpleMessage(
      "Are you sure you want to clear all data?",
    ),
    "confirmDeleteProxyGroup": MessageLookupByLibrary.simpleMessage(
      "Are you sure you want to delete this proxy group?",
    ),
    "confirmExitWindow": MessageLookupByLibrary.simpleMessage(
      "Are you sure you want to exit the current window?",
    ),
    "confirmForceCrashCore": MessageLookupByLibrary.simpleMessage(
      "Are you sure you want to force crash the core?",
    ),
    "congestionControl": MessageLookupByLibrary.simpleMessage(
      "Congestion control",
    ),
    "congestionController": MessageLookupByLibrary.simpleMessage(
      "TCP congestion control",
    ),
    "congestionControllerDesc": MessageLookupByLibrary.simpleMessage(
      "TCP congestion control applies only when using the mips stack.",
    ),
    "connected": MessageLookupByLibrary.simpleMessage("Connected"),
    "connecting": MessageLookupByLibrary.simpleMessage("Connecting…"),
    "connection": MessageLookupByLibrary.simpleMessage("Connection"),
    "connections": MessageLookupByLibrary.simpleMessage("Connections"),
    "connectivity": MessageLookupByLibrary.simpleMessage("Connectivity: "),
    "content": MessageLookupByLibrary.simpleMessage("Content"),
    "contentNotEmpty": MessageLookupByLibrary.simpleMessage(
      "Content cannot be empty",
    ),
    "contentScheme": MessageLookupByLibrary.simpleMessage("Content"),
    "controlGlobalAddedRules": MessageLookupByLibrary.simpleMessage(
      "Control global added rules",
    ),
    "copy": MessageLookupByLibrary.simpleMessage("Copy"),
    "copyEnvVar": MessageLookupByLibrary.simpleMessage(
      "Copy environment variables",
    ),
    "copyLink": MessageLookupByLibrary.simpleMessage("Copy link"),
    "copySuccess": MessageLookupByLibrary.simpleMessage("Copied successfully"),
    "core": MessageLookupByLibrary.simpleMessage("Core"),
    "coreBlockedByPolicyTip": m16,
    "coreBlockedBySmartAppControlTip": MessageLookupByLibrary.simpleMessage(
      "Windows Smart App Control blocked FlClashCore.exe because it is not signed. Open Windows Security → App & browser control → Smart App Control settings, choose Off, then start FlClash again. Smart App Control cannot be turned back on without reinstalling Windows.",
    ),
    "coreStatus": MessageLookupByLibrary.simpleMessage("Core status"),
    "country": MessageLookupByLibrary.simpleMessage("Region"),
    "countryOrRegion": MessageLookupByLibrary.simpleMessage("Country / region"),
    "crashDetected": MessageLookupByLibrary.simpleMessage("Crash detected"),
    "crashDetectedTip": m17,
    "crashTest": MessageLookupByLibrary.simpleMessage("Crash test"),
    "create": MessageLookupByLibrary.simpleMessage("Create"),
    "createProfileFromUrlTip": m18,
    "creationTime": MessageLookupByLibrary.simpleMessage("Creation time"),
    "custom": MessageLookupByLibrary.simpleMessage("Custom"),
    "customIssueCoreRejected": m19,
    "customIssueDialerLoop": m20,
    "customIssueDuplicateName": m21,
    "customIssueEmptyName": MessageLookupByLibrary.simpleMessage(
      "The name is empty",
    ),
    "customIssueGroupLoop": m22,
    "customIssueInvalidEmptyFallback": m23,
    "customIssueInvalidFilter": m24,
    "customIssueMissingDialer": m25,
    "customIssueMissingProviders": m26,
    "customIssueMissingProxies": m27,
    "customIssueNoProxySource": MessageLookupByLibrary.simpleMessage(
      "No proxies or proxy providers are selected, so the core rejects this group",
    ),
    "customIssueReservedName": m28,
    "customIssuesSummary": m29,
    "customProfile": MessageLookupByLibrary.simpleMessage("Custom"),
    "customProfileDesc": MessageLookupByLibrary.simpleMessage(
      "Assemble proxy groups and rules from app proxies and other profiles",
    ),
    "customProfileResources": MessageLookupByLibrary.simpleMessage(
      "Custom profile resources",
    ),
    "customProfileResourcesDesc": MessageLookupByLibrary.simpleMessage(
      "Proxies, rule providers, filters, and icon sets",
    ),
    "customUrl": MessageLookupByLibrary.simpleMessage("Custom URL"),
    "cut": MessageLookupByLibrary.simpleMessage("Cut"),
    "dark": MessageLookupByLibrary.simpleMessage("Dark"),
    "dashboard": MessageLookupByLibrary.simpleMessage("Dashboard"),
    "databaseWriteFailedTip": MessageLookupByLibrary.simpleMessage(
      "Failed to save the change; it has been rolled back",
    ),
    "daysAgo": m30,
    "daysAgoShort": m31,
    "defaultSelected": MessageLookupByLibrary.simpleMessage(
      "Default selection",
    ),
    "defaultText": MessageLookupByLibrary.simpleMessage("Default"),
    "definitionNotMap": MessageLookupByLibrary.simpleMessage(
      "The configuration must be a YAML mapping with a name and a type",
    ),
    "delay": MessageLookupByLibrary.simpleMessage("Delay"),
    "delayFailed": MessageLookupByLibrary.simpleMessage("Failed"),
    "delayTest": MessageLookupByLibrary.simpleMessage("Delay test"),
    "delayTestButtonCompactDesc": MessageLookupByLibrary.simpleMessage(
      "When enabled, show only the delay-test icon; when disabled, show the icon and label.",
    ),
    "delete": MessageLookupByLibrary.simpleMessage("Delete"),
    "deleteMultipTip": m32,
    "deleteTip": m33,
    "desc": MessageLookupByLibrary.simpleMessage(
      "A multi-platform proxy client based on ClashMeta, simple and easy to use, open-source and ad-free.",
    ),
    "destination": MessageLookupByLibrary.simpleMessage("Destination"),
    "destinationGeoIP": MessageLookupByLibrary.simpleMessage(
      "Destination GeoIP",
    ),
    "destinationIPASN": MessageLookupByLibrary.simpleMessage(
      "Destination IP ASN",
    ),
    "details": m34,
    "detectionTip": MessageLookupByLibrary.simpleMessage(
      "Relies on a third-party API; for reference only",
    ),
    "developerMode": MessageLookupByLibrary.simpleMessage("Developer mode"),
    "developerModeEnableTip": MessageLookupByLibrary.simpleMessage(
      "Developer mode is enabled.",
    ),
    "dialerProxy": MessageLookupByLibrary.simpleMessage("Dialer proxy"),
    "dialerProxyDesc": MessageLookupByLibrary.simpleMessage(
      "Dialer proxy is the outbound used to reach the NTP server.",
    ),
    "dialerProxyLoopStopped": m35,
    "direct": MessageLookupByLibrary.simpleMessage("Direct"),
    "directIpVersion": MessageLookupByLibrary.simpleMessage("Direct traffic"),
    "directIpVersionDesc": MessageLookupByLibrary.simpleMessage(
      "Injects a custom IP version direct outbound for rules and proxy groups without modifying raw profiles; manual and automatic profile updates re-apply it automatically. Excludes global direct mode, proxy server lookups, and upstream DNS queries; v4 only / v6 only blocks direct connections on the other stack.",
    ),
    "directIpVersionIpv4Only": MessageLookupByLibrary.simpleMessage("v4 only"),
    "directIpVersionIpv4Prefer": MessageLookupByLibrary.simpleMessage(
      "v4 prefer",
    ),
    "directIpVersionIpv6OffOnlyV6Hint": MessageLookupByLibrary.simpleMessage(
      "Note: Top-level IPv6 is off, so v6 only will fail direct domain lookups.",
    ),
    "directIpVersionIpv6OffPreferV6Hint": MessageLookupByLibrary.simpleMessage(
      "Note: Top-level IPv6 is off, so v6 prefer falls back directly to IPv4.",
    ),
    "directIpVersionIpv6Only": MessageLookupByLibrary.simpleMessage("v6 only"),
    "directIpVersionIpv6Prefer": MessageLookupByLibrary.simpleMessage(
      "v6 prefer",
    ),
    "directIpVersionShort": MessageLookupByLibrary.simpleMessage("Direct"),
    "disableIcmpForwarding": MessageLookupByLibrary.simpleMessage(
      "Disable ICMP forwarding",
    ),
    "disableIcmpForwardingDesc": MessageLookupByLibrary.simpleMessage(
      "With ICMP forwarding disabled, TUN answers ping itself, so ping no longer shows the real latency.",
    ),
    "disableKeepAlive": MessageLookupByLibrary.simpleMessage(
      "Disable TCP keep-alive",
    ),
    "disableUDP": MessageLookupByLibrary.simpleMessage("Disable UDP"),
    "disabled": MessageLookupByLibrary.simpleMessage("Disabled"),
    "discardChanges": MessageLookupByLibrary.simpleMessage(
      "Discard the changes?",
    ),
    "disclaimer": MessageLookupByLibrary.simpleMessage("Disclaimer"),
    "disclaimerAcceptContent": MessageLookupByLibrary.simpleMessage(
      "By installing, copying, or using the Software, you are deemed to have read and agreed to this entire statement. If you disagree with any of its terms, stop using and uninstall the Software immediately.",
    ),
    "disclaimerAcceptTitle": MessageLookupByLibrary.simpleMessage("Acceptance"),
    "disclaimerChangesContent": MessageLookupByLibrary.simpleMessage(
      "The developers may revise this statement with any release, and the revision takes effect when that release is published. Continuing to use the Software after updating means you accept the revised statement.",
    ),
    "disclaimerChangesTitle": MessageLookupByLibrary.simpleMessage(
      "Changes to this statement",
    ),
    "disclaimerDesc": MessageLookupByLibrary.simpleMessage(
      "Before using FlClash (\"the Software\"), please read this statement carefully and make sure you understand all of it. Tapping \"Agree\" means you have read, understood, and accept every term below. If you do not agree, tap \"Exit\" and stop using the Software.",
    ),
    "disclaimerLiabilityContent": MessageLookupByLibrary.simpleMessage(
      "To the maximum extent permitted by applicable law, neither the developers nor any contributor shall be liable for any direct, indirect, incidental, special, punitive, or consequential damages arising from the use of or inability to use the Software, including but not limited to data loss, device damage, network failures, business interruption, lost profits, or any resulting legal dispute, even if advised of the possibility of such damages.",
    ),
    "disclaimerLiabilityTitle": MessageLookupByLibrary.simpleMessage(
      "Limitation of liability",
    ),
    "disclaimerLicenseContent": MessageLookupByLibrary.simpleMessage(
      "The Software is open source under the GPL-3.0 license. You may use, modify, and distribute it freely as long as you comply with that license, which requires derivative works to be released under GPL-3.0 as well and the original copyright notices to be kept.\n\nThird-party components in the Software, including the Clash.Meta core, follow their own licenses. The original authors are not responsible for any issue arising from modified or redistributed versions.",
    ),
    "disclaimerLicenseTitle": MessageLookupByLibrary.simpleMessage(
      "Open-source license",
    ),
    "disclaimerNoServiceStatement": MessageLookupByLibrary.simpleMessage(
      "The Software itself does not provide any proxy server, node, subscription, or network access service, and has no partnership, agency, or guarantee relationship with any provider of such services.",
    ),
    "disclaimerPrivacyContent": MessageLookupByLibrary.simpleMessage(
      "The Software does not collect or upload your subscription URLs, node details, configuration content, visited websites, connection records, traffic content, or logs. This data stays on your device and the developers have no access to it.\n\nThe Software only reaches the network when you use a feature that needs it, such as fetching the subscription URL you provided when updating a profile, or contacting GitHub when checking for updates.\n\nNo version (Android, Windows, macOS, Linux) includes any analytics or crash reporting service.",
    ),
    "disclaimerPrivacyTitle": MessageLookupByLibrary.simpleMessage(
      "Data collection and privacy",
    ),
    "disclaimerReadToEnd": MessageLookupByLibrary.simpleMessage(
      "Read to the end",
    ),
    "disclaimerResponsibilityContent": MessageLookupByLibrary.simpleMessage(
      "You are responsible for making sure that using the Software is lawful where you live, and you alone bear the legal responsibility for everything you do with it and its consequences.\n\nThe subscriptions, nodes, and configurations you import are your own choice. Whether their source is lawful, their content is safe, and their service is reliable is a matter between you and their providers.",
    ),
    "disclaimerResponsibilityTitle": MessageLookupByLibrary.simpleMessage(
      "Your responsibility",
    ),
    "disclaimerRestateHint": MessageLookupByLibrary.simpleMessage(
      "Enter the statement above",
    ),
    "disclaimerRestateMismatch": MessageLookupByLibrary.simpleMessage(
      "Does not match the statement",
    ),
    "disclaimerRestateTip": MessageLookupByLibrary.simpleMessage(
      "To confirm you understand, enter the following statement in full in the field below:",
    ),
    "disclaimerRestateTitle": MessageLookupByLibrary.simpleMessage(
      "Restate the statement",
    ),
    "disclaimerSoftwareContent": MessageLookupByLibrary.simpleMessage(
      "The Software is an open-source network proxy client built on the Clash.Meta (mihomo) core. It only provides local tooling such as configuration management, rule-based routing, and traffic forwarding.",
    ),
    "disclaimerSoftwareTitle": MessageLookupByLibrary.simpleMessage(
      "Nature of the software",
    ),
    "disclaimerThirdPartyContent": MessageLookupByLibrary.simpleMessage(
      "Subscription links, configuration files, rule sets, scripts, external resources, and external links are all provided by third parties. The developers cannot and do not review or guarantee their legality, accuracy, security, or availability.\n\nAny data leak, financial loss, account ban, or other loss caused by third-party content is to be settled between you and the third party; the developers bear no responsibility for it.",
    ),
    "disclaimerThirdPartyTitle": MessageLookupByLibrary.simpleMessage(
      "Third-party content",
    ),
    "disclaimerUsageContent": MessageLookupByLibrary.simpleMessage(
      "The Software is intended only for non-commercial uses such as learning, exchange, and technical research. Using it for any commercial purpose is strictly prohibited, including but not limited to paid distribution, bundled sales, use as part of a commercial service, or doing business in the name of the Software. Any commercial activity is unrelated to the Software and its developers.\n\nUsing the Software for anything that violates the laws and regulations of your country or region is strictly prohibited, including but not limited to bypassing lawfully imposed network access restrictions, spreading illegal content, launching network attacks, or infringing the lawful rights of others.",
    ),
    "disclaimerUsageTitle": MessageLookupByLibrary.simpleMessage(
      "Restrictions on use",
    ),
    "disclaimerWarrantyContent": MessageLookupByLibrary.simpleMessage(
      "The Software is provided \"as is\" and \"as available\", without warranty of any kind, express or implied, including but not limited to warranties of merchantability, fitness for a particular purpose, non-infringement, uninterrupted availability, freedom from errors, or freedom from security vulnerabilities.\n\nThe developers do not guarantee that the Software will meet your needs or that it will run without interruption or error.",
    ),
    "disclaimerWarrantyTitle": MessageLookupByLibrary.simpleMessage(
      "No warranty",
    ),
    "disconnected": MessageLookupByLibrary.simpleMessage("Disconnected"),
    "discoverNewVersion": MessageLookupByLibrary.simpleMessage(
      "New version found",
    ),
    "dnsHijacking": MessageLookupByLibrary.simpleMessage("DNS hijacking"),
    "dnsHijackingDesc": MessageLookupByLibrary.simpleMessage(
      "Turning this off only stops hijacking port 53 traffic sent to external IPs; the TUN virtual DNS address is still handled by the core.",
    ),
    "dnsIpv6Desc": MessageLookupByLibrary.simpleMessage(
      "Controls only whether inbound DNS returns AAAA / Fake-IP v6; does not stop internal dual-stack IPv6 resolution for domain traffic on DIRECT outbound.",
    ),
    "dnsMode": MessageLookupByLibrary.simpleMessage("DNS mode"),
    "dnsOverrideDesc": MessageLookupByLibrary.simpleMessage(
      "Entries added here replace the DNS of every URL and file profile; anything not added keeps the profile\'s own setting. Custom profiles set their DNS in their content.",
    ),
    "docked": MessageLookupByLibrary.simpleMessage("Docked"),
    "domain": MessageLookupByLibrary.simpleMessage("Domain"),
    "download": MessageLookupByLibrary.simpleMessage("Download"),
    "downloadBandwidth": MessageLookupByLibrary.simpleMessage(
      "Download bandwidth",
    ),
    "edit": MessageLookupByLibrary.simpleMessage("Edit"),
    "editDashboardHint": MessageLookupByLibrary.simpleMessage(
      "Tap a card to resize it, drag to reorder",
    ),
    "editGlobalRules": MessageLookupByLibrary.simpleMessage(
      "Edit global rules",
    ),
    "editProxy": MessageLookupByLibrary.simpleMessage("Edit proxy"),
    "editProxyGroup": MessageLookupByLibrary.simpleMessage("Edit proxy group"),
    "editRule": MessageLookupByLibrary.simpleMessage("Edit rule"),
    "editSsid": MessageLookupByLibrary.simpleMessage("Edit SSID"),
    "editorUnavailable": MessageLookupByLibrary.simpleMessage(
      "Editor unavailable",
    ),
    "emptyFallback": MessageLookupByLibrary.simpleMessage("Empty fallback"),
    "emptyTip": m36,
    "en": MessageLookupByLibrary.simpleMessage("English"),
    "enabled": MessageLookupByLibrary.simpleMessage("Enabled"),
    "entries": MessageLookupByLibrary.simpleMessage(" entries"),
    "error": MessageLookupByLibrary.simpleMessage("Error"),
    "errorDetails": MessageLookupByLibrary.simpleMessage("Error details"),
    "exclude": MessageLookupByLibrary.simpleMessage("Hide from recent tasks"),
    "excludeFilter": MessageLookupByLibrary.simpleMessage("Exclude filter"),
    "excludeInterface": MessageLookupByLibrary.simpleMessage(
      "Excluded interfaces",
    ),
    "excludeInterfaceDesc": MessageLookupByLibrary.simpleMessage(
      "Excluded interfaces work only on Linux: traffic arriving on them, such as docker0, skips TUN.",
    ),
    "excludeSsids": MessageLookupByLibrary.simpleMessage("Exclude SSIDs"),
    "excludeSsidsDesc": MessageLookupByLibrary.simpleMessage(
      "When connected to Wi-Fi with an excluded SSID, the app\'s running state switches automatically.",
    ),
    "existsTip": m37,
    "exit": MessageLookupByLibrary.simpleMessage("Exit"),
    "exitFullScreen": MessageLookupByLibrary.simpleMessage("Exit full screen"),
    "exitNodes": MessageLookupByLibrary.simpleMessage("Exit nodes"),
    "expand": MessageLookupByLibrary.simpleMessage("Standard"),
    "expectedStatus": MessageLookupByLibrary.simpleMessage("Expected status"),
    "expireTime": MessageLookupByLibrary.simpleMessage("Expiration time"),
    "exportFile": MessageLookupByLibrary.simpleMessage("Export file"),
    "exportLogs": MessageLookupByLibrary.simpleMessage("Export logs"),
    "exportSuccess": MessageLookupByLibrary.simpleMessage("Export successful"),
    "expressiveScheme": MessageLookupByLibrary.simpleMessage("Expressive"),
    "extend": MessageLookupByLibrary.simpleMessage("Extend"),
    "extendMode": MessageLookupByLibrary.simpleMessage("Extend mode"),
    "extendScript": MessageLookupByLibrary.simpleMessage("Extend script"),
    "externalController": MessageLookupByLibrary.simpleMessage(
      "External controller",
    ),
    "externalControllerDesc": MessageLookupByLibrary.simpleMessage(
      "The external controller lets you control the core on port 9090.",
    ),
    "externalControllerSecret": MessageLookupByLibrary.simpleMessage(
      "External controller secret",
    ),
    "externalLink": MessageLookupByLibrary.simpleMessage("External link"),
    "extraLarge": MessageLookupByLibrary.simpleMessage("Extra large"),
    "fade": MessageLookupByLibrary.simpleMessage("Fade"),
    "failedCount": m38,
    "failedItem": m39,
    "fakeipFilter": MessageLookupByLibrary.simpleMessage("Fake-IP filter"),
    "fakeipFilterMode": MessageLookupByLibrary.simpleMessage(
      "Fake-IP filter mode",
    ),
    "fakeipFilterModeDesc": MessageLookupByLibrary.simpleMessage(
      "In Fake-IP filter mode, blacklist excludes matches, whitelist fakes only matches, and rule matches as rules.",
    ),
    "fakeipRange": MessageLookupByLibrary.simpleMessage("Fake-IP range"),
    "fakeipRange6": MessageLookupByLibrary.simpleMessage(
      "Fake-IP range (IPv6)",
    ),
    "fakeipTtl": MessageLookupByLibrary.simpleMessage("Fake-IP TTL"),
    "fallbackFilter": MessageLookupByLibrary.simpleMessage("Fallback filter"),
    "fidelityScheme": MessageLookupByLibrary.simpleMessage("Fidelity"),
    "file": MessageLookupByLibrary.simpleMessage("File"),
    "fileDesc": MessageLookupByLibrary.simpleMessage(
      "Upload a profile file directly",
    ),
    "fileIsUpdate": MessageLookupByLibrary.simpleMessage(
      "The file has been modified. Save the changes?",
    ),
    "filter": MessageLookupByLibrary.simpleMessage("Filter"),
    "filters": MessageLookupByLibrary.simpleMessage("Filters"),
    "finalConfig": MessageLookupByLibrary.simpleMessage("Final config"),
    "findProcessMode": MessageLookupByLibrary.simpleMessage("Find process"),
    "floating": MessageLookupByLibrary.simpleMessage("Floating"),
    "followProfile": MessageLookupByLibrary.simpleMessage("Follow profile"),
    "followSystem": MessageLookupByLibrary.simpleMessage("Follow system"),
    "fontFamily": MessageLookupByLibrary.simpleMessage("Font family"),
    "fontSize": MessageLookupByLibrary.simpleMessage("Size"),
    "forceDnsMapping": MessageLookupByLibrary.simpleMessage(
      "Force DNS mapping",
    ),
    "forceDnsMappingDesc": MessageLookupByLibrary.simpleMessage(
      "Force DNS mapping also sniffs connections whose domain came from a DNS mapping.",
    ),
    "forceDomain": MessageLookupByLibrary.simpleMessage("Force domains"),
    "forceDomainDesc": MessageLookupByLibrary.simpleMessage(
      "Force domains are sniffed too; other connections that already have a domain are left alone.",
    ),
    "forceRestartCoreTip": MessageLookupByLibrary.simpleMessage(
      "Are you sure you want to force restart the core?",
    ),
    "fruitSaladScheme": MessageLookupByLibrary.simpleMessage("Fruit salad"),
    "general": MessageLookupByLibrary.simpleMessage("General"),
    "geoResources": MessageLookupByLibrary.simpleMessage("Geo"),
    "geoSkipped": m40,
    "geoUpdated": m41,
    "geodataLoader": MessageLookupByLibrary.simpleMessage(
      "Geo low-memory mode",
    ),
    "global": MessageLookupByLibrary.simpleMessage("Global"),
    "go": MessageLookupByLibrary.simpleMessage("Go"),
    "goDownload": MessageLookupByLibrary.simpleMessage("Download"),
    "goToConfigureAddedRules": MessageLookupByLibrary.simpleMessage(
      "Go to added rules configuration",
    ),
    "goToConfigureScript": MessageLookupByLibrary.simpleMessage(
      "Go to script configuration",
    ),
    "hasCacheChange": MessageLookupByLibrary.simpleMessage(
      "Cache the changes?",
    ),
    "hashByInUser": MessageLookupByLibrary.simpleMessage(
      "Hash by inbound user",
    ),
    "healthCheck": MessageLookupByLibrary.simpleMessage("Health check"),
    "helperCorruptTip": MessageLookupByLibrary.simpleMessage(
      "Helper service unavailable; TUN mode cannot be enabled. Reinstall FlClash to restore it.",
    ),
    "hideFromList": MessageLookupByLibrary.simpleMessage("Hide from list"),
    "hideIp": MessageLookupByLibrary.simpleMessage("Hide IP"),
    "hidePassword": MessageLookupByLibrary.simpleMessage("Hide password"),
    "hideTimeoutProxies": MessageLookupByLibrary.simpleMessage(
      "Hide timed-out proxies",
    ),
    "hideTimeoutProxiesDesc": MessageLookupByLibrary.simpleMessage(
      "Leave out proxies whose last delay test timed out",
    ),
    "hopInterval": MessageLookupByLibrary.simpleMessage("Hop interval"),
    "host": MessageLookupByLibrary.simpleMessage("Host"),
    "hostname": MessageLookupByLibrary.simpleMessage("Hostname"),
    "hotkeyConflictWith": m42,
    "hotkeyDesc": MessageLookupByLibrary.simpleMessage(
      "Global hotkeys work even while the window is hidden. Tap an action to record its key combination.",
    ),
    "hotkeyManagement": MessageLookupByLibrary.simpleMessage(
      "Hotkey management",
    ),
    "hotkeyNeedsModifier": m43,
    "hotkeyNotSet": MessageLookupByLibrary.simpleMessage("Not set"),
    "hotkeyUnavailable": MessageLookupByLibrary.simpleMessage(
      "Not registered, it may be taken by another app",
    ),
    "hours": MessageLookupByLibrary.simpleMessage("hours"),
    "hoursAgo": m44,
    "hoursAgoShort": m45,
    "hoursCount": m46,
    "icmpForwarding": MessageLookupByLibrary.simpleMessage("ICMP forwarding"),
    "icon": MessageLookupByLibrary.simpleMessage("Icon"),
    "iconRecords": MessageLookupByLibrary.simpleMessage("Icon records"),
    "iconSets": MessageLookupByLibrary.simpleMessage("Icon sets"),
    "iconSetsEmptyTip": MessageLookupByLibrary.simpleMessage(
      "No icon sets yet. Add them in Custom profile resources → Icon sets",
    ),
    "iconStyle": MessageLookupByLibrary.simpleMessage("Icon style"),
    "iconStyleFilled": MessageLookupByLibrary.simpleMessage("Filled"),
    "iconStyleHidden": MessageLookupByLibrary.simpleMessage("Hidden"),
    "iconStylePlain": MessageLookupByLibrary.simpleMessage("Plain"),
    "iconUrl": MessageLookupByLibrary.simpleMessage("Icon URL"),
    "ignoreBatteryOptimization": MessageLookupByLibrary.simpleMessage(
      "Ignore battery optimization",
    ),
    "import": MessageLookupByLibrary.simpleMessage("Import"),
    "importConfigInvalid": MessageLookupByLibrary.simpleMessage(
      "This file is not a config that can be imported",
    ),
    "importConfigReplaceTip": MessageLookupByLibrary.simpleMessage(
      "Importing replaces the proxy groups, rules and settings this profile has now",
    ),
    "importFile": MessageLookupByLibrary.simpleMessage("Import from file"),
    "importFromLink": MessageLookupByLibrary.simpleMessage("Import from link"),
    "importUrl": MessageLookupByLibrary.simpleMessage("Import from URL"),
    "inbound": MessageLookupByLibrary.simpleMessage("Inbound"),
    "infiniteTime": MessageLookupByLibrary.simpleMessage("Never expires"),
    "init": MessageLookupByLibrary.simpleMessage("Init"),
    "initFailed": MessageLookupByLibrary.simpleMessage("Startup failed"),
    "initFailedTip": MessageLookupByLibrary.simpleMessage(
      "FlClash ran into an error while starting and can\'t continue. Copy the details to report the problem. If it keeps happening, clearing the data usually lets the app start again.",
    ),
    "inputProxyGroupName": MessageLookupByLibrary.simpleMessage(
      "Enter the proxy group name",
    ),
    "inputRuleContent": MessageLookupByLibrary.simpleMessage(
      "Enter the rule content",
    ),
    "installedAppsPermissionDeniedMessage": MessageLookupByLibrary.simpleMessage(
      "The app list permission was denied, so installed apps cannot be listed. Please grant it manually in system settings.",
    ),
    "installedAppsPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "This system hides the installed app list until the permission is granted. Authorize it to configure the per-app proxy.",
    ),
    "installedAppsPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "App list permission required",
    ),
    "installedFonts": MessageLookupByLibrary.simpleMessage("Installed fonts"),
    "intelligentSelected": MessageLookupByLibrary.simpleMessage(
      "Smart selection",
    ),
    "interfaceName": MessageLookupByLibrary.simpleMessage("Interface name"),
    "interfaceNameDesc": MessageLookupByLibrary.simpleMessage(
      "Interface name is the network interface outbound connections use.",
    ),
    "interfaceNameMode": MessageLookupByLibrary.simpleMessage(
      "Outbound interface",
    ),
    "interfaceNameModeClear": MessageLookupByLibrary.simpleMessage("Clear"),
    "interfaceNameModeCustom": MessageLookupByLibrary.simpleMessage("Custom"),
    "interfaceNameModeFollow": MessageLookupByLibrary.simpleMessage(
      "Follow config",
    ),
    "internet": MessageLookupByLibrary.simpleMessage("Internet"),
    "interval": MessageLookupByLibrary.simpleMessage("Interval"),
    "intranetIP": MessageLookupByLibrary.simpleMessage("Intranet IP"),
    "invalidBackupFile": MessageLookupByLibrary.simpleMessage(
      "Invalid backup file",
    ),
    "invalidCidrContent": MessageLookupByLibrary.simpleMessage(
      "Enter an IP range in CIDR form such as 192.168.0.0/16",
    ),
    "invalidDscpContent": MessageLookupByLibrary.simpleMessage(
      "A DSCP mark cannot exceed 63",
    ),
    "invalidHostContent": MessageLookupByLibrary.simpleMessage(
      "Enter a domain or an IP address",
    ),
    "invalidIconSet": MessageLookupByLibrary.simpleMessage(
      "Not a valid icon set",
    ),
    "invalidLinkTip": MessageLookupByLibrary.simpleMessage(
      "Not a subscription link or a proxy share link",
    ),
    "invalidListenContent": MessageLookupByLibrary.simpleMessage(
      "Enter an address and port such as 0.0.0.0:1053",
    ),
    "invalidNetworkContent": MessageLookupByLibrary.simpleMessage(
      "Only tcp or udp is supported",
    ),
    "invalidPolicy": m47,
    "invalidPortRangeContent": MessageLookupByLibrary.simpleMessage(
      "Enter a port or a range such as 443 or 8000-9000",
    ),
    "invalidProfileQrcode": MessageLookupByLibrary.simpleMessage(
      "This QR code doesn\'t contain a profile link",
    ),
    "invalidProxy": m48,
    "invalidProxyProvider": m49,
    "invalidRangeContent": MessageLookupByLibrary.simpleMessage(
      "Enter numbers or ranges such as 80 or 8000-9000, separated by /",
    ),
    "invalidRuleSet": m50,
    "invalidSubRule": m51,
    "ipAddress": MessageLookupByLibrary.simpleMessage("IP address"),
    "ipAsn": MessageLookupByLibrary.simpleMessage("ASN"),
    "ipFlagAbuser": MessageLookupByLibrary.simpleMessage("Abuse history"),
    "ipFlagProxy": MessageLookupByLibrary.simpleMessage("Proxy"),
    "ipFlagTor": MessageLookupByLibrary.simpleMessage("Tor"),
    "ipFlagVpn": MessageLookupByLibrary.simpleMessage("VPN"),
    "ipFlags": MessageLookupByLibrary.simpleMessage("Flags"),
    "ipOrganization": MessageLookupByLibrary.simpleMessage("Organization"),
    "ipPrivacyProtection": MessageLookupByLibrary.simpleMessage(
      "Protect IP display",
    ),
    "ipQualityFailed": MessageLookupByLibrary.simpleMessage(
      "Couldn\'t determine the IP type",
    ),
    "ipQualityGood": MessageLookupByLibrary.simpleMessage("Good"),
    "ipQualityLevel": MessageLookupByLibrary.simpleMessage("Level"),
    "ipQualityNormal": MessageLookupByLibrary.simpleMessage("Normal"),
    "ipQualityRetry": MessageLookupByLibrary.simpleMessage("Check again"),
    "ipQualityRisky": MessageLookupByLibrary.simpleMessage("Risky"),
    "ipQualitySource": MessageLookupByLibrary.simpleMessage("Answered by"),
    "ipQualitySources": MessageLookupByLibrary.simpleMessage("Sources"),
    "ipRisk": MessageLookupByLibrary.simpleMessage("IP risk"),
    "ipRiskAlert": MessageLookupByLibrary.simpleMessage("IP risk alert"),
    "ipRiskAnonymousVpn": MessageLookupByLibrary.simpleMessage("Anonymous VPN"),
    "ipRiskBlacklist": MessageLookupByLibrary.simpleMessage("Blacklist flags"),
    "ipRiskDataSource": MessageLookupByLibrary.simpleMessage("Data source"),
    "ipRiskDatacenter": MessageLookupByLibrary.simpleMessage("Datacenter"),
    "ipRiskDisabled": MessageLookupByLibrary.simpleMessage(
      "IP risk alerts are disabled",
    ),
    "ipRiskHigh": MessageLookupByLibrary.simpleMessage("High"),
    "ipRiskHint": MessageLookupByLibrary.simpleMessage(
      "Enter a public IP to check risk",
    ),
    "ipRiskHomeBroadband": MessageLookupByLibrary.simpleMessage(
      "Clean native IP",
    ),
    "ipRiskHostingOrProxy": MessageLookupByLibrary.simpleMessage(
      "Hosting or proxy",
    ),
    "ipRiskHostname": MessageLookupByLibrary.simpleMessage("Hostname"),
    "ipRiskInvalid": MessageLookupByLibrary.simpleMessage(
      "Please enter a valid public IP address",
    ),
    "ipRiskLow": MessageLookupByLibrary.simpleMessage("Low"),
    "ipRiskMedium": MessageLookupByLibrary.simpleMessage("Medium"),
    "ipRiskNoteAmount": MessageLookupByLibrary.simpleMessage(
      "Traffic risk level",
    ),
    "ipRiskNoteAmountHigh": MessageLookupByLibrary.simpleMessage("High"),
    "ipRiskNoteAmountIsp": MessageLookupByLibrary.simpleMessage(
      "Network risk level",
    ),
    "ipRiskNoteAmountLow": MessageLookupByLibrary.simpleMessage("Low"),
    "ipRiskNoteAmountMedium": MessageLookupByLibrary.simpleMessage("Medium"),
    "ipRiskNoteCommercialServer": MessageLookupByLibrary.simpleMessage(
      "Commercial server",
    ),
    "ipRiskNoteConnection": MessageLookupByLibrary.simpleMessage(
      "Connection type",
    ),
    "ipRiskNoteDirect": m52,
    "ipRiskNoteFootnote": MessageLookupByLibrary.simpleMessage(
      "Data provided by Scamalytics for reference only.",
    ),
    "ipRiskNoteGeneric": MessageLookupByLibrary.simpleMessage(
      "Assessed from network ownership, hosting attributes, proxy flags, and blacklist matches.",
    ),
    "ipRiskNoteIndirect": m53,
    "ipRiskNoteOwner": MessageLookupByLibrary.simpleMessage("IP owner"),
    "ipRiskNoteProxying": MessageLookupByLibrary.simpleMessage(
      "Connections of this type may forward or proxy traffic for others.",
    ),
    "ipRiskNoteShare": MessageLookupByLibrary.simpleMessage(
      "Proxy / flagged share",
    ),
    "ipRiskNoteShareAlmostAll": MessageLookupByLibrary.simpleMessage(
      "Almost all",
    ),
    "ipRiskNoteShareLittle": MessageLookupByLibrary.simpleMessage("Little"),
    "ipRiskNoteShareSome": MessageLookupByLibrary.simpleMessage("Some"),
    "ipRiskNoteTitle": MessageLookupByLibrary.simpleMessage("Score basis"),
    "ipRiskNoteWarningHigh": MessageLookupByLibrary.simpleMessage(
      "This IP carries a high risk of fraud or abuse.",
    ),
    "ipRiskNoteWarningVeryHigh": MessageLookupByLibrary.simpleMessage(
      "This IP carries a very high risk of fraud or abuse.",
    ),
    "ipRiskProxyTypes": MessageLookupByLibrary.simpleMessage("Proxy types"),
    "ipRiskPublicProxy": MessageLookupByLibrary.simpleMessage("Public proxy"),
    "ipRiskResidentialProxy": MessageLookupByLibrary.simpleMessage(
      "Residential proxy",
    ),
    "ipRiskScore": MessageLookupByLibrary.simpleMessage("Fraud score"),
    "ipRiskSearchRobot": MessageLookupByLibrary.simpleMessage(
      "Search engine robot",
    ),
    "ipRiskServer": MessageLookupByLibrary.simpleMessage("Server"),
    "ipRiskTorExit": MessageLookupByLibrary.simpleMessage("Tor exit node"),
    "ipRiskUnavailable": MessageLookupByLibrary.simpleMessage(
      "IP risk information is unavailable",
    ),
    "ipRiskVeryHigh": MessageLookupByLibrary.simpleMessage("Very high"),
    "ipRiskWebProxy": MessageLookupByLibrary.simpleMessage("Web proxy"),
    "ipSourceIpMismatch": MessageLookupByLibrary.simpleMessage(
      "Different outbound IP",
    ),
    "ipSourceNoType": MessageLookupByLibrary.simpleMessage("No type"),
    "ipSourceRateLimited": MessageLookupByLibrary.simpleMessage("Rate limited"),
    "ipType": MessageLookupByLibrary.simpleMessage("Type"),
    "ipTypeBusiness": MessageLookupByLibrary.simpleMessage("Business"),
    "ipTypeHosting": MessageLookupByLibrary.simpleMessage("Data center"),
    "ipTypeMobile": MessageLookupByLibrary.simpleMessage("Mobile network"),
    "ipTypeResidential": MessageLookupByLibrary.simpleMessage("Residential"),
    "ipVersion": MessageLookupByLibrary.simpleMessage("IP version"),
    "ipv6Desc": MessageLookupByLibrary.simpleMessage(
      "Controls IPv6 resolution and handling in the core; turning this off also forces DNS-V6 off, though literal IPv6 traffic bypassing DNS may go direct.",
    ),
    "ipv6InboundDesc": MessageLookupByLibrary.simpleMessage(
      "With IPv6 on, the VPN allows IPv6 inbound.",
    ),
    "ipv6Timeout": MessageLookupByLibrary.simpleMessage("IPv6 timeout (ms)"),
    "isp": MessageLookupByLibrary.simpleMessage("ISP"),
    "itemsCount": m54,
    "ja": MessageLookupByLibrary.simpleMessage("Japanese"),
    "justNow": MessageLookupByLibrary.simpleMessage("Just now"),
    "keepAliveIdle": MessageLookupByLibrary.simpleMessage(
      "TCP keep-alive idle",
    ),
    "keepAliveIntervalDesc": MessageLookupByLibrary.simpleMessage(
      "TCP keep-alive interval",
    ),
    "key": MessageLookupByLibrary.simpleMessage("Key"),
    "label": MessageLookupByLibrary.simpleMessage("Label"),
    "language": MessageLookupByLibrary.simpleMessage("Language"),
    "large": MessageLookupByLibrary.simpleMessage("Large"),
    "lastUpdated": MessageLookupByLibrary.simpleMessage("Last updated"),
    "launchInterrupted": MessageLookupByLibrary.simpleMessage(
      "Launch did not finish",
    ),
    "launchInterruptedTip": MessageLookupByLibrary.simpleMessage(
      "The app exited unexpectedly while it was starting up last time. Automatic setup was skipped for this launch; you can start it manually to retry.",
    ),
    "layout": MessageLookupByLibrary.simpleMessage("Layout"),
    "light": MessageLookupByLibrary.simpleMessage("Light"),
    "lineIssueTip": m55,
    "lineWrap": MessageLookupByLibrary.simpleMessage("Word wrap"),
    "link": MessageLookupByLibrary.simpleMessage("Link"),
    "linkDesc": MessageLookupByLibrary.simpleMessage(
      "Obtain a profile from a subscription link or a proxy share link",
    ),
    "list": MessageLookupByLibrary.simpleMessage("List"),
    "listen": MessageLookupByLibrary.simpleMessage("Listen"),
    "listenRoutingMark": MessageLookupByLibrary.simpleMessage(
      "Listen routing mark",
    ),
    "listenRoutingMarkDesc": MessageLookupByLibrary.simpleMessage(
      "Listen routing mark works only on Linux.",
    ),
    "liveConnections": MessageLookupByLibrary.simpleMessage("Live connections"),
    "loading": MessageLookupByLibrary.simpleMessage("Loading…"),
    "local": MessageLookupByLibrary.simpleMessage("Local"),
    "localImage": MessageLookupByLibrary.simpleMessage("Local image"),
    "localNetworkDeniedTip": MessageLookupByLibrary.simpleMessage(
      "Local network permission denied: using the gvisor stack, LAN is unreachable.",
    ),
    "localProfileNoUpdate": MessageLookupByLibrary.simpleMessage(
      "Local profile (no update)",
    ),
    "localProxies": MessageLookupByLibrary.simpleMessage("Local proxies"),
    "locationPermission": MessageLookupByLibrary.simpleMessage(
      "Location permission",
    ),
    "locationPermissionDeniedMessage": MessageLookupByLibrary.simpleMessage(
      "Location permission was denied, so the current Wi-Fi name cannot be read. Please enable location permission manually in system settings.",
    ),
    "locationPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "The system requires location permission to read the Wi-Fi name. On Android choose \"Allow all the time\", otherwise the Wi-Fi name cannot be read while the app is in the background.",
    ),
    "locationPermissionGuide": m56,
    "locationPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "Location permission required",
    ),
    "log": MessageLookupByLibrary.simpleMessage("Log"),
    "logLevel": MessageLookupByLibrary.simpleMessage("Log level"),
    "logcat": MessageLookupByLibrary.simpleMessage("Logcat"),
    "logcatDesc": MessageLookupByLibrary.simpleMessage(
      "Turning off Logcat hides the logs entry.",
    ),
    "logs": MessageLookupByLibrary.simpleMessage("Logs"),
    "logsAndDiagnostics": MessageLookupByLibrary.simpleMessage(
      "Logs and diagnostics",
    ),
    "logsTest": MessageLookupByLibrary.simpleMessage("Logs test"),
    "loopback": MessageLookupByLibrary.simpleMessage("UWP loopback exemption"),
    "loose": MessageLookupByLibrary.simpleMessage("Loose"),
    "mainLink": MessageLookupByLibrary.simpleMessage("Main link"),
    "mainProfile": MessageLookupByLibrary.simpleMessage("Main profile"),
    "manualRefreshIp": MessageLookupByLibrary.simpleMessage("Refresh IP"),
    "matchSourceIp": MessageLookupByLibrary.simpleMessage("Match source IP"),
    "matchTarget": MessageLookupByLibrary.simpleMessage("MATCH-TARGET"),
    "maxFailedTimes": MessageLookupByLibrary.simpleMessage("Max failures"),
    "maxLengthTip": m57,
    "maximize": MessageLookupByLibrary.simpleMessage("Maximize"),
    "memoryAppResident": MessageLookupByLibrary.simpleMessage(
      "Resident memory",
    ),
    "memoryAppShared": MessageLookupByLibrary.simpleMessage("App & shared"),
    "memoryCoreHeapIdle": MessageLookupByLibrary.simpleMessage("Heap idle"),
    "memoryCoreHeapInuse": MessageLookupByLibrary.simpleMessage("Heap in use"),
    "memoryCoreNotRunning": MessageLookupByLibrary.simpleMessage(
      "Core is not running",
    ),
    "memoryCoreRuntime": MessageLookupByLibrary.simpleMessage(
      "Runtime overhead",
    ),
    "memoryCoreStack": MessageLookupByLibrary.simpleMessage("Goroutine stacks"),
    "memoryEstimateDesc": MessageLookupByLibrary.simpleMessage(
      "Estimated from process resident memory; it may differ from what the system reports.",
    ),
    "memoryEstimateSharedDesc": MessageLookupByLibrary.simpleMessage(
      "The Core runs inside the app process. Its share is estimated from runtime stats, and the rest counts as app and shared memory.",
    ),
    "memoryInfo": MessageLookupByLibrary.simpleMessage("Memory info"),
    "memoryReleased": MessageLookupByLibrary.simpleMessage("Memory released"),
    "memoryReleasedSize": m58,
    "messageTest": MessageLookupByLibrary.simpleMessage("Message test"),
    "messageTestTip": MessageLookupByLibrary.simpleMessage(
      "This is a message.",
    ),
    "min": MessageLookupByLibrary.simpleMessage("Minimal"),
    "minimize": MessageLookupByLibrary.simpleMessage("Minimize"),
    "minimizeOnExit": MessageLookupByLibrary.simpleMessage("Minimize on exit"),
    "minutesAgo": m59,
    "minutesAgoShort": m60,
    "mixedPort": MessageLookupByLibrary.simpleMessage("Mixed port"),
    "mode": MessageLookupByLibrary.simpleMessage("Mode"),
    "monochromeScheme": MessageLookupByLibrary.simpleMessage("Monochrome"),
    "monthsAgo": m61,
    "monthsAgoShort": m62,
    "more": MessageLookupByLibrary.simpleMessage("More"),
    "moreIpInfo": MessageLookupByLibrary.simpleMessage("More IP information"),
    "mtu": MessageLookupByLibrary.simpleMessage("MTU"),
    "name": MessageLookupByLibrary.simpleMessage("Name"),
    "navigationBarStyle": MessageLookupByLibrary.simpleMessage("Bottom bar"),
    "network": MessageLookupByLibrary.simpleMessage("Network"),
    "networkAccessDeniedError": m63,
    "networkBadResponseError": m64,
    "networkCancelledError": MessageLookupByLibrary.simpleMessage(
      "The request was cancelled",
    ),
    "networkConnectionError": MessageLookupByLibrary.simpleMessage(
      "Couldn\'t connect to the server. Check your network connection or proxy settings",
    ),
    "networkDetection": MessageLookupByLibrary.simpleMessage(
      "Network detection",
    ),
    "networkErrorRetryLater": MessageLookupByLibrary.simpleMessage(
      "Network error, please try again later",
    ),
    "networkHostLookupError": MessageLookupByLibrary.simpleMessage(
      "Couldn\'t resolve the server address. Check that the URL is correct and DNS is working",
    ),
    "networkInterface": MessageLookupByLibrary.simpleMessage(
      "Network interface",
    ),
    "networkInterfaceUnavailable": MessageLookupByLibrary.simpleMessage(
      "unavailable",
    ),
    "networkName": MessageLookupByLibrary.simpleMessage("Network name"),
    "networkNotFoundError": m65,
    "networkRateLimitedError": MessageLookupByLibrary.simpleMessage(
      "Too many requests (HTTP 429). Wait a moment and try again",
    ),
    "networkRequestFailed": m66,
    "networkSecret": MessageLookupByLibrary.simpleMessage("Network secret"),
    "networkServerError": m67,
    "networkSpeed": MessageLookupByLibrary.simpleMessage("Network speed"),
    "networkTimeoutError": MessageLookupByLibrary.simpleMessage(
      "The request timed out. Check your network or proxy, then try again",
    ),
    "networkTlsError": MessageLookupByLibrary.simpleMessage(
      "Secure connection failed. The server\'s certificate may be invalid, or the connection is being intercepted",
    ),
    "networkType": MessageLookupByLibrary.simpleMessage("Network type"),
    "neutralScheme": MessageLookupByLibrary.simpleMessage("Neutral"),
    "nextMatch": MessageLookupByLibrary.simpleMessage("Next match"),
    "no": MessageLookupByLibrary.simpleMessage("No"),
    "noData": MessageLookupByLibrary.simpleMessage("No data"),
    "noInfo": MessageLookupByLibrary.simpleMessage("No info"),
    "noLongerRemind": MessageLookupByLibrary.simpleMessage(
      "Don\'t remind me again",
    ),
    "noNetwork": MessageLookupByLibrary.simpleMessage("No network"),
    "noNetworkApp": MessageLookupByLibrary.simpleMessage("No-network apps"),
    "noRecords": MessageLookupByLibrary.simpleMessage("No records"),
    "noResolve": MessageLookupByLibrary.simpleMessage("Don\'t resolve IP"),
    "noResolveHostname": MessageLookupByLibrary.simpleMessage(
      "Don\'t resolve hostname",
    ),
    "noSearchResults": MessageLookupByLibrary.simpleMessage(
      "No matching results",
    ),
    "nodes": MessageLookupByLibrary.simpleMessage("Nodes"),
    "nonTextProviderFile": MessageLookupByLibrary.simpleMessage(
      "This external resource is not a text file",
    ),
    "none": MessageLookupByLibrary.simpleMessage("None"),
    "notSelectedTip": MessageLookupByLibrary.simpleMessage(
      "The current proxy group cannot be selected",
    ),
    "ntpInterval": MessageLookupByLibrary.simpleMessage(
      "Sync interval (minutes)",
    ),
    "ntpStatusDesc": MessageLookupByLibrary.simpleMessage(
      "NTP takes the time from an NTP server instead of the system clock.",
    ),
    "nullProfileDesc": MessageLookupByLibrary.simpleMessage(
      "Add a profile to get started",
    ),
    "nullTip": m68,
    "numberRangeTip": m69,
    "numberTip": m70,
    "obfs": MessageLookupByLibrary.simpleMessage("Obfuscation"),
    "obfsHost": MessageLookupByLibrary.simpleMessage("Obfuscation host"),
    "obfsMode": MessageLookupByLibrary.simpleMessage("Obfuscation mode"),
    "obfsParam": MessageLookupByLibrary.simpleMessage("Obfuscation parameter"),
    "obfsPassword": MessageLookupByLibrary.simpleMessage(
      "Obfuscation password",
    ),
    "onDemand": MessageLookupByLibrary.simpleMessage("On demand"),
    "onDemandDesc": MessageLookupByLibrary.simpleMessage(
      "On demand pauses the proxy on excluded Wi-Fi.",
    ),
    "onlyStatisticsProxy": MessageLookupByLibrary.simpleMessage(
      "Only count proxy traffic",
    ),
    "operatorOrAsn": MessageLookupByLibrary.simpleMessage("Owner / ASN"),
    "optional": MessageLookupByLibrary.simpleMessage("Optional"),
    "options": MessageLookupByLibrary.simpleMessage("Options"),
    "organizationDomain": MessageLookupByLibrary.simpleMessage("Domain"),
    "other": MessageLookupByLibrary.simpleMessage("Other"),
    "otherContributors": MessageLookupByLibrary.simpleMessage(
      "Other contributors",
    ),
    "outbound": MessageLookupByLibrary.simpleMessage("Outbound"),
    "outboundIp": MessageLookupByLibrary.simpleMessage("Outbound IP"),
    "outboundMode": MessageLookupByLibrary.simpleMessage("Outbound mode"),
    "outboundMultiplex": MessageLookupByLibrary.simpleMessage("Multiplex"),
    "outboundOverrideCleared": m71,
    "outboundOverrideInvalidInt": m72,
    "outboundOverrideNoProfile": MessageLookupByLibrary.simpleMessage(
      "No active profile to apply",
    ),
    "outboundOverrideRolledBack": MessageLookupByLibrary.simpleMessage(
      "Failed to apply outbound override; rolled back to previous settings",
    ),
    "outboundOverrideSaved": m73,
    "outboundUdpOverTcp": MessageLookupByLibrary.simpleMessage("UDP over TCP"),
    "outboundUdpSupport": MessageLookupByLibrary.simpleMessage(
      "UDP support (udp: true)",
    ),
    "outboundUnset": MessageLookupByLibrary.simpleMessage("Unset"),
    "overrideConfig": MessageLookupByLibrary.simpleMessage("Override profile"),
    "overrideDestination": MessageLookupByLibrary.simpleMessage(
      "Override destination",
    ),
    "overrideDestinationDesc": MessageLookupByLibrary.simpleMessage(
      "Override destination connects to the sniffed domain instead of the original address.",
    ),
    "overrideEntries": MessageLookupByLibrary.simpleMessage("Override entries"),
    "palette": MessageLookupByLibrary.simpleMessage("Palette"),
    "parsePureIp": MessageLookupByLibrary.simpleMessage("Parse pure IP"),
    "parsePureIpDesc": MessageLookupByLibrary.simpleMessage(
      "Parse pure IP sniffs connections that carry only an IP address.",
    ),
    "password": MessageLookupByLibrary.simpleMessage("Password"),
    "paste": MessageLookupByLibrary.simpleMessage("Paste"),
    "peers": MessageLookupByLibrary.simpleMessage("Peers"),
    "pickFromAlbum": MessageLookupByLibrary.simpleMessage("Choose from album"),
    "pinWindow": MessageLookupByLibrary.simpleMessage("Pin window"),
    "pleaseBindWebDAV": MessageLookupByLibrary.simpleMessage(
      "Please bind WebDAV",
    ),
    "pleaseEnterScriptName": MessageLookupByLibrary.simpleMessage(
      "Please enter a script name",
    ),
    "pleaseUploadValidQrcode": MessageLookupByLibrary.simpleMessage(
      "Please upload a valid QR code",
    ),
    "plugin": MessageLookupByLibrary.simpleMessage("Plugin"),
    "pluginHost": MessageLookupByLibrary.simpleMessage("Plugin host"),
    "pluginMode": MessageLookupByLibrary.simpleMessage("Plugin mode"),
    "port": MessageLookupByLibrary.simpleMessage("Port"),
    "portConflictTip": MessageLookupByLibrary.simpleMessage(
      "Please enter a different port",
    ),
    "portHopping": MessageLookupByLibrary.simpleMessage("Port hopping"),
    "portTip": m74,
    "ports": MessageLookupByLibrary.simpleMessage("Ports"),
    "preSharedKey": MessageLookupByLibrary.simpleMessage("Pre-shared key"),
    "prerequisites": MessageLookupByLibrary.simpleMessage("Prerequisites"),
    "pressKeyboard": MessageLookupByLibrary.simpleMessage(
      "Press a key combination",
    ),
    "preview": MessageLookupByLibrary.simpleMessage("Preview"),
    "previousMatch": MessageLookupByLibrary.simpleMessage("Previous match"),
    "privateIp": MessageLookupByLibrary.simpleMessage("Private IP"),
    "privateKey": MessageLookupByLibrary.simpleMessage("Private key"),
    "privateKeyPassphrase": MessageLookupByLibrary.simpleMessage(
      "Private key passphrase",
    ),
    "process": MessageLookupByLibrary.simpleMessage("Process"),
    "profile": MessageLookupByLibrary.simpleMessage("Profile"),
    "profileAutoUpdateIntervalInvalidValidationDesc":
        MessageLookupByLibrary.simpleMessage("Please enter a valid interval"),
    "profileAutoUpdateIntervalNullValidationDesc":
        MessageLookupByLibrary.simpleMessage(
          "Please enter the auto-update interval",
        ),
    "profileGroup": MessageLookupByLibrary.simpleMessage("Group"),
    "profileGroupAgeKeyTooltip": MessageLookupByLibrary.simpleMessage(
      "Set age secret key for this link",
    ),
    "profileGroupDesc": MessageLookupByLibrary.simpleMessage(
      "Merge multiple profiles with independent updates",
    ),
    "profileGroupFailed": MessageLookupByLibrary.simpleMessage("Failed"),
    "profileGroupMembersEmpty": MessageLookupByLibrary.simpleMessage(
      "Select a main profile",
    ),
    "profileGroupName": MessageLookupByLibrary.simpleMessage("Group name"),
    "profileGroupNoOtherProfiles": MessageLookupByLibrary.simpleMessage(
      "No available profiles yet. Add a profile first.",
    ),
    "profileHasUpdate": MessageLookupByLibrary.simpleMessage(
      "The profile has been modified. Turn off auto update?",
    ),
    "profileNameNullValidationDesc": MessageLookupByLibrary.simpleMessage(
      "Please enter the profile name",
    ),
    "profileSettingsDesc": MessageLookupByLibrary.simpleMessage(
      "Applies to this profile only; anything not added uses its default.",
    ),
    "profileUrlInvalidValidationDesc": MessageLookupByLibrary.simpleMessage(
      "Please enter a valid profile URL",
    ),
    "profileUrlNullValidationDesc": MessageLookupByLibrary.simpleMessage(
      "Please enter the profile URL",
    ),
    "profiles": MessageLookupByLibrary.simpleMessage("Profiles"),
    "profilesSort": MessageLookupByLibrary.simpleMessage("Sort profiles"),
    "project": MessageLookupByLibrary.simpleMessage("Project"),
    "protocol": MessageLookupByLibrary.simpleMessage("Protocol"),
    "protocolParam": MessageLookupByLibrary.simpleMessage("Protocol parameter"),
    "protocolParams": MessageLookupByLibrary.simpleMessage(
      "Parameter Overrides",
    ),
    "protocolParamsAdd": MessageLookupByLibrary.simpleMessage("Add protocol"),
    "protocolParamsAddTitle": MessageLookupByLibrary.simpleMessage(
      "Select protocols to override",
    ),
    "protocolParamsAddedBadge": MessageLookupByLibrary.simpleMessage("Added"),
    "protocolParamsAgeUnsupported": MessageLookupByLibrary.simpleMessage(
      "Encrypted profiles cannot be patched automatically",
    ),
    "protocolParamsAllAdded": MessageLookupByLibrary.simpleMessage(
      "All three protocols are already added",
    ),
    "protocolParamsCardSummary": m75,
    "protocolParamsCustomUnsupported": MessageLookupByLibrary.simpleMessage(
      "Custom profiles are not supported",
    ),
    "protocolParamsDeleteConfirm": m76,
    "protocolParamsEmpty": MessageLookupByLibrary.simpleMessage(
      "No protocol parameter rules in this profile",
    ),
    "protocolParamsErrorInitialExceedsMax":
        MessageLookupByLibrary.simpleMessage(
          "Initial window cannot exceed max window",
        ),
    "protocolParamsErrorIntegerOnly": MessageLookupByLibrary.simpleMessage(
      "Enter an integer only",
    ),
    "protocolParamsErrorInvalidNumber": MessageLookupByLibrary.simpleMessage(
      "Enter digits only, without units or symbols",
    ),
    "protocolParamsErrorNegative": MessageLookupByLibrary.simpleMessage(
      "Negative values are not allowed",
    ),
    "protocolParamsErrorOutOfRange": m77,
    "protocolParamsErrorTooSmall": MessageLookupByLibrary.simpleMessage(
      "Value rounds to 0 (enter 0 to omit, or at least 0.05)",
    ),
    "protocolParamsFileMissing": MessageLookupByLibrary.simpleMessage(
      "Profile file does not exist",
    ),
    "protocolParamsHintIntDefault": m78,
    "protocolParamsHintMillisDefault": m79,
    "protocolParamsHintRate": MessageLookupByLibrary.simpleMessage(
      "MB/s; blank or 0 omits",
    ),
    "protocolParamsHintWindow": MessageLookupByLibrary.simpleMessage(
      "MiB; blank or 0 omits",
    ),
    "protocolParamsHintWindowDefault": m80,
    "protocolParamsHysteriaSingleWindowTip": MessageLookupByLibrary.simpleMessage(
      "Note: unpatched mihomo 1.19.35 ignores recv-window-conn alone when recv-window is omitted or 0. Set recv-window too if needed.",
    ),
    "protocolParamsHysteriaWindowTip": MessageLookupByLibrary.simpleMessage(
      "In mihomo, recv-window-conn maps to stream window and recv-window to connection window. Existing up-speed / down-speed fields (including merge anchors) are updated in sync.",
    ),
    "protocolParamsLeaveBlankHint": MessageLookupByLibrary.simpleMessage(
      "Blank or 0 omits every numeric field without touching existing values. Protocol switches are always written when a rule exists. Deleting a rule neither reverts the file nor reloads.",
    ),
    "protocolParamsNoProfile": MessageLookupByLibrary.simpleMessage(
      "Select a profile first",
    ),
    "protocolParamsPreviewBytes": m81,
    "protocolParamsPreviewRate": m82,
    "protocolParamsPreviewRateRounded": m83,
    "protocolParamsRawConfigLoadFailed": MessageLookupByLibrary.simpleMessage(
      "Failed to read node count; retry",
    ),
    "protocolParamsRuleCount": m84,
    "protocolParamsSavedModified": m85,
    "protocolParamsSavedModifiedProfile": m86,
    "protocolParamsSavedNoChange": m87,
    "protocolParamsSavedNoChangeProfile": m88,
    "protocolParamsSavedProfileUnavailable":
        MessageLookupByLibrary.simpleMessage(
          "Profile changed or unavailable; changes were not saved",
        ),
    "protocolParamsSavedProviderRefreshed": m89,
    "protocolParamsSavedReloadFailed": MessageLookupByLibrary.simpleMessage(
      "Saved to profile file, but hot reload failed; please restart the core",
    ),
    "protocolParamsSavedRolledBack": m90,
    "protocolParamsUncachedProviders": m91,
    "protocolParamsUnsavedBadge": MessageLookupByLibrary.simpleMessage(
      "Unsaved",
    ),
    "protocolParamsYamlInvalid": MessageLookupByLibrary.simpleMessage(
      "Failed to parse profile YAML; no changes were made",
    ),
    "protocolParamsZeroRttTip": MessageLookupByLibrary.simpleMessage(
      "Always written once a ShadowQUIC rule is added; turn off if a server rejects 0-RTT handshakes.",
    ),
    "protocolVersion": MessageLookupByLibrary.simpleMessage("Protocol version"),
    "providerInUse": m92,
    "providerUrlTip": MessageLookupByLibrary.simpleMessage(
      "Only remote providers are supported",
    ),
    "providers": MessageLookupByLibrary.simpleMessage("External resources"),
    "provinceOrCity": MessageLookupByLibrary.simpleMessage("Province / city"),
    "proxies": MessageLookupByLibrary.simpleMessage("Proxies"),
    "proxiesCount": m93,
    "proxiesEmpty": MessageLookupByLibrary.simpleMessage("Proxies are empty"),
    "proxiesProfileLabel": m94,
    "proxiesRemovedTip": m95,
    "proxiesReplacedTip": m96,
    "proxyChainAdd": MessageLookupByLibrary.simpleMessage("Add chain"),
    "proxyChainAddRelayHop": MessageLookupByLibrary.simpleMessage(
      "Add relay hop",
    ),
    "proxyChainAdvancedSettings": MessageLookupByLibrary.simpleMessage(
      "Advanced test settings",
    ),
    "proxyChainApplyDefaultsToExisting": m97,
    "proxyChainAutoCheckHint": MessageLookupByLibrary.simpleMessage(
      "When any hop selects 2 or more nodes, mihomo automatically enables URL health checks using these settings.",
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
      "Custom profiles configure dialer proxies directly in the profile editor.",
    ),
    "proxyChainCustomizedTag": MessageLookupByLibrary.simpleMessage("Custom"),
    "proxyChainDefaultsSubtitle": MessageLookupByLibrary.simpleMessage(
      "Saved per profile; switching profiles restores each profile\'s settings or defaults.",
    ),
    "proxyChainDefaultsTitle": MessageLookupByLibrary.simpleMessage(
      "Default test settings",
    ),
    "proxyChainDeleteConfirm": m107,
    "proxyChainDerivedCountTip": m108,
    "proxyChainDualLimitTip": MessageLookupByLibrary.simpleMessage(
      "When both sides have more than 1 node, each side is capped at 10. Remove extra nodes on the other side first.",
    ),
    "proxyChainEmpty": MessageLookupByLibrary.simpleMessage(
      "No chained proxies for this profile",
    ),
    "proxyChainEmptyExpectedStatusHint": MessageLookupByLibrary.simpleMessage(
      "Leave empty to accept any HTTP status code",
    ),
    "proxyChainEntryGroupHint": MessageLookupByLibrary.simpleMessage(
      "The first relay hop can select nodes or proxy groups; later hops and landing support nodes only.",
    ),
    "proxyChainExternalChangedWarning": MessageLookupByLibrary.simpleMessage(
      "This chain was updated in the background while editing. Reload the latest version before saving to avoid overwriting pruned nodes.",
    ),
    "proxyChainGroupEntryOnlyError": MessageLookupByLibrary.simpleMessage(
      "Only the first relay hop can use a proxy group; later hops and landing must use concrete nodes.",
    ),
    "proxyChainGroupTag": MessageLookupByLibrary.simpleMessage("Group"),
    "proxyChainHighCountTip": MessageLookupByLibrary.simpleMessage(
      "Large node count may take longer per probe round; consider a larger interval.",
    ),
    "proxyChainHopCountSummary": m109,
    "proxyChainHopProgress": m110,
    "proxyChainHttpUrlWarning": MessageLookupByLibrary.simpleMessage(
      "HTTPS is recommended; some providers hijack repeated HTTP probe requests.",
    ),
    "proxyChainIntervalSeconds": MessageLookupByLibrary.simpleMessage(
      "Interval (s)",
    ),
    "proxyChainIntervalWarning": MessageLookupByLibrary.simpleMessage(
      "An interval under 15s increases battery usage and sends frequent probes to your landing server.",
    ),
    "proxyChainLandingNodes": MessageLookupByLibrary.simpleMessage(
      "Landing nodes",
    ),
    "proxyChainLazy": MessageLookupByLibrary.simpleMessage("Lazy check"),
    "proxyChainLazyDesc": MessageLookupByLibrary.simpleMessage(
      "Skip periodic checks while idle until new traffic arrives",
    ),
    "proxyChainMaxHopsTip": m111,
    "proxyChainMissingNodeTag": MessageLookupByLibrary.simpleMessage("Missing"),
    "proxyChainName": MessageLookupByLibrary.simpleMessage("Chain name"),
    "proxyChainNameConflictTip": m112,
    "proxyChainNameDuplicate": MessageLookupByLibrary.simpleMessage(
      "Name conflicts with an existing chain, node, or group",
    ),
    "proxyChainNameRequired": MessageLookupByLibrary.simpleMessage(
      "Enter a chain name",
    ),
    "proxyChainNoProfile": MessageLookupByLibrary.simpleMessage(
      "Add or select a profile first",
    ),
    "proxyChainNodesOverlapError": MessageLookupByLibrary.simpleMessage(
      "The same node cannot be used in multiple stages of a chain.",
    ),
    "proxyChainNodesPrunedTip": m113,
    "proxyChainNodesRequired": MessageLookupByLibrary.simpleMessage(
      "Select at least one node for every hop",
    ),
    "proxyChainNonNegativeIntError": m114,
    "proxyChainOverwriteConfirm": MessageLookupByLibrary.simpleMessage(
      "This chain changed in the background while editing. Overwrite it with your current edits?",
    ),
    "proxyChainPickTestUrl": MessageLookupByLibrary.simpleMessage(
      "Select test URL",
    ),
    "proxyChainRelayHopLabel": m115,
    "proxyChainRelayNodes": MessageLookupByLibrary.simpleMessage("Relay nodes"),
    "proxyChainReloadLatest": MessageLookupByLibrary.simpleMessage(
      "Reload latest",
    ),
    "proxyChainRemoveHop": MessageLookupByLibrary.simpleMessage("Remove hop"),
    "proxyChainResetToProfileDefaults": MessageLookupByLibrary.simpleMessage(
      "Reset to profile defaults",
    ),
    "proxyChainRestoreDefaults": MessageLookupByLibrary.simpleMessage(
      "Restore defaults",
    ),
    "proxyChainRulesAffectedTip": m116,
    "proxyChainScriptEvalFailedTip": m117,
    "proxyChainSelectNodes": MessageLookupByLibrary.simpleMessage(
      "Select nodes",
    ),
    "proxyChainSelectedCount": m118,
    "proxyChainSingleNodeHint": MessageLookupByLibrary.simpleMessage(
      "When every hop selects only 1 node, automatic URL health checks are skipped.",
    ),
    "proxyChainSinglePathTag": MessageLookupByLibrary.simpleMessage(
      "Single path",
    ),
    "proxyChainSkippedEmptyTip": MessageLookupByLibrary.simpleMessage(
      "Subscription returned no proxies; existing chained proxies were kept.",
    ),
    "proxyChainSkippedShrinkTip": m119,
    "proxyChainStrategy": MessageLookupByLibrary.simpleMessage(
      "Selection strategy",
    ),
    "proxyChainStrategyFallback": MessageLookupByLibrary.simpleMessage(
      "Fallback (in order)",
    ),
    "proxyChainStrategyFallbackDesc": MessageLookupByLibrary.simpleMessage(
      "Keep the first node until it fails, then switch in order (UDP-only failures do not trigger re-check).",
    ),
    "proxyChainStrategyUrlTest": MessageLookupByLibrary.simpleMessage(
      "URL test (lowest delay)",
    ),
    "proxyChainStrategyUrlTestDesc": MessageLookupByLibrary.simpleMessage(
      "Switch to the lowest-delay node beyond tolerance (periodic checks may lag up to 10s).",
    ),
    "proxyChainTestSettings": MessageLookupByLibrary.simpleMessage(
      "Test settings",
    ),
    "proxyChainTimeoutBelowDialWarning": MessageLookupByLibrary.simpleMessage(
      "Timeout is under 5500ms; silent hangs (5s dial timeout) may reset failure count before failover triggers.",
    ),
    "proxyChainTimeoutMillis": MessageLookupByLibrary.simpleMessage(
      "Timeout (ms)",
    ),
    "proxyChainTimeoutWarning": MessageLookupByLibrary.simpleMessage(
      "Timeout exceeds the check interval; slow failures may delay switching.",
    ),
    "proxyChainToleranceMillis": MessageLookupByLibrary.simpleMessage(
      "Tolerance (ms)",
    ),
    "proxyChainUsingDefaultsTag": MessageLookupByLibrary.simpleMessage(
      "Default",
    ),
    "proxyChains": MessageLookupByLibrary.simpleMessage("Chained proxies"),
    "proxyGroup": MessageLookupByLibrary.simpleMessage("Proxy group"),
    "proxyGroupEmpty": MessageLookupByLibrary.simpleMessage(
      "Proxy group is empty",
    ),
    "proxyGroupInUse": m120,
    "proxyGroupNameDuplicate": MessageLookupByLibrary.simpleMessage(
      "Duplicate proxy group name",
    ),
    "proxyProviders": MessageLookupByLibrary.simpleMessage("Proxy providers"),
    "proxyProvidersEmpty": MessageLookupByLibrary.simpleMessage(
      "Proxy providers are empty",
    ),
    "proxyProvidersNotEmpty": MessageLookupByLibrary.simpleMessage(
      "Proxy providers cannot be empty",
    ),
    "proxyType": MessageLookupByLibrary.simpleMessage("Proxy type"),
    "pruneCache": MessageLookupByLibrary.simpleMessage("Prune cache"),
    "publicKey": MessageLookupByLibrary.simpleMessage("Public key"),
    "pureBlack": MessageLookupByLibrary.simpleMessage("Pure black"),
    "pureBlackMode": MessageLookupByLibrary.simpleMessage("Pure black mode"),
    "qrcode": MessageLookupByLibrary.simpleMessage("QR code"),
    "qrcodeDesc": MessageLookupByLibrary.simpleMessage(
      "Scan a QR code to obtain a profile",
    ),
    "quickActions": MessageLookupByLibrary.simpleMessage("Quick actions"),
    "quickEdit": MessageLookupByLibrary.simpleMessage("Quick edit"),
    "rainbowScheme": MessageLookupByLibrary.simpleMessage("Rainbow"),
    "recentRequests": MessageLookupByLibrary.simpleMessage("Recent requests"),
    "recommendedIcons": MessageLookupByLibrary.simpleMessage("Suggested"),
    "redirPort": MessageLookupByLibrary.simpleMessage("Redir port"),
    "redo": MessageLookupByLibrary.simpleMessage("Redo"),
    "regex": MessageLookupByLibrary.simpleMessage("Regex"),
    "releaseMemory": MessageLookupByLibrary.simpleMessage("Release memory"),
    "releaseMemoryFailed": MessageLookupByLibrary.simpleMessage(
      "Failed to release memory",
    ),
    "remote": MessageLookupByLibrary.simpleMessage("Remote"),
    "remoteDestination": MessageLookupByLibrary.simpleMessage(
      "Remote destination",
    ),
    "remoteDnsResolve": MessageLookupByLibrary.simpleMessage(
      "Remote DNS resolution",
    ),
    "remove": MessageLookupByLibrary.simpleMessage("Remove"),
    "removeFromGroup": MessageLookupByLibrary.simpleMessage(
      "Remove from group",
    ),
    "rename": MessageLookupByLibrary.simpleMessage("Rename"),
    "replace": MessageLookupByLibrary.simpleMessage("Replace"),
    "replaceAll": MessageLookupByLibrary.simpleMessage("Replace all"),
    "request": MessageLookupByLibrary.simpleMessage("Request"),
    "requests": MessageLookupByLibrary.simpleMessage("Requests"),
    "requestsAndUpdates": MessageLookupByLibrary.simpleMessage(
      "Requests and updates",
    ),
    "required": MessageLookupByLibrary.simpleMessage("Required"),
    "reset": MessageLookupByLibrary.simpleMessage("Reset"),
    "resetPageChangesTip": MessageLookupByLibrary.simpleMessage(
      "This page has changes. Are you sure you want to reset?",
    ),
    "resetTip": MessageLookupByLibrary.simpleMessage(
      "Are you sure you want to reset?",
    ),
    "resourceUpdateInterval": MessageLookupByLibrary.simpleMessage(
      "Auto-update interval",
    ),
    "resourceUpdateIntervalTip": MessageLookupByLibrary.simpleMessage(
      "The auto-update interval must be greater than 0",
    ),
    "resources": MessageLookupByLibrary.simpleMessage("Resources"),
    "respectRules": MessageLookupByLibrary.simpleMessage("Respect rules"),
    "respectRulesDesc": MessageLookupByLibrary.simpleMessage(
      "Respect rules routes DNS connections by the rules and needs a Proxy Server Nameserver.",
    ),
    "restart": MessageLookupByLibrary.simpleMessage("Restart"),
    "restartCoreTip": MessageLookupByLibrary.simpleMessage(
      "Are you sure you want to restart the core?",
    ),
    "restore": MessageLookupByLibrary.simpleMessage("Restore"),
    "restoreAllData": MessageLookupByLibrary.simpleMessage("Restore all data"),
    "restoreOnlyConfig": MessageLookupByLibrary.simpleMessage(
      "Restore profiles only",
    ),
    "restoreStrategy": MessageLookupByLibrary.simpleMessage("Restore strategy"),
    "restoreStrategyCompatible": MessageLookupByLibrary.simpleMessage(
      "Compatible",
    ),
    "restoreStrategyOverride": MessageLookupByLibrary.simpleMessage("Override"),
    "restoreSuccess": MessageLookupByLibrary.simpleMessage(
      "Restore successful",
    ),
    "retry": MessageLookupByLibrary.simpleMessage("Retry"),
    "routeAddress": MessageLookupByLibrary.simpleMessage("Route addresses"),
    "routeExcludeAddress": MessageLookupByLibrary.simpleMessage(
      "Route exclude addresses",
    ),
    "routingMark": MessageLookupByLibrary.simpleMessage("Routing mark"),
    "ru": MessageLookupByLibrary.simpleMessage("Russian"),
    "rule": MessageLookupByLibrary.simpleMessage("Rule"),
    "ruleActionAndDesc": MessageLookupByLibrary.simpleMessage(
      "Logical rule AND",
    ),
    "ruleActionDomainDesc": MessageLookupByLibrary.simpleMessage(
      "Match the full domain",
    ),
    "ruleActionDomainKeywordDesc": MessageLookupByLibrary.simpleMessage(
      "Match a domain keyword",
    ),
    "ruleActionDomainRegexDesc": MessageLookupByLibrary.simpleMessage(
      "Match a domain regex",
    ),
    "ruleActionDomainSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "Match a domain suffix",
    ),
    "ruleActionDomainWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "Wildcard match; only * and ? are supported",
    ),
    "ruleActionDscpDesc": MessageLookupByLibrary.simpleMessage(
      "Match the DSCP mark (tproxy UDP inbound only)",
    ),
    "ruleActionDstPortDesc": MessageLookupByLibrary.simpleMessage(
      "Match the destination port range",
    ),
    "ruleActionGeoipDesc": MessageLookupByLibrary.simpleMessage(
      "Match the IP\'s country code",
    ),
    "ruleActionGeositeDesc": MessageLookupByLibrary.simpleMessage(
      "Match domains in Geosite",
    ),
    "ruleActionInNameDesc": MessageLookupByLibrary.simpleMessage(
      "Match the inbound name",
    ),
    "ruleActionInPortDesc": MessageLookupByLibrary.simpleMessage(
      "Match the inbound port",
    ),
    "ruleActionInTypeDesc": MessageLookupByLibrary.simpleMessage(
      "Match the inbound type",
    ),
    "ruleActionInUserDesc": MessageLookupByLibrary.simpleMessage(
      "Match the inbound username; separate multiple usernames with /",
    ),
    "ruleActionIpAsnDesc": MessageLookupByLibrary.simpleMessage(
      "Match the IP\'s ASN",
    ),
    "ruleActionIpCidr6Desc": MessageLookupByLibrary.simpleMessage(
      "Match an IP address range; IP-CIDR6 is just an alias",
    ),
    "ruleActionIpCidrDesc": MessageLookupByLibrary.simpleMessage(
      "Match an IP address range",
    ),
    "ruleActionIpSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "Match an IP suffix range",
    ),
    "ruleActionMatchDesc": MessageLookupByLibrary.simpleMessage(
      "Match all requests, no conditions needed",
    ),
    "ruleActionNetworkDesc": MessageLookupByLibrary.simpleMessage(
      "Match TCP or UDP",
    ),
    "ruleActionNotDesc": MessageLookupByLibrary.simpleMessage(
      "Logical rule NOT",
    ),
    "ruleActionOrDesc": MessageLookupByLibrary.simpleMessage("Logical rule OR"),
    "ruleActionProcessNameDesc": MessageLookupByLibrary.simpleMessage(
      "Match by process name; matches the package name on Android",
    ),
    "ruleActionProcessNameRegexDesc": MessageLookupByLibrary.simpleMessage(
      "Match by process name regex; matches the package name on Android",
    ),
    "ruleActionProcessNameWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "Match by process name wildcard; only * and ? are supported",
    ),
    "ruleActionProcessPathDesc": MessageLookupByLibrary.simpleMessage(
      "Match by the full process path",
    ),
    "ruleActionProcessPathRegexDesc": MessageLookupByLibrary.simpleMessage(
      "Match by process path regex",
    ),
    "ruleActionProcessPathWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "Match by process path wildcard; only * and ? are supported",
    ),
    "ruleActionRematchNameDesc": MessageLookupByLibrary.simpleMessage(
      "Match the rematch name; separate multiple names with /",
    ),
    "ruleActionRuleSetDesc": MessageLookupByLibrary.simpleMessage(
      "Reference a rule set; requires rule-providers",
    ),
    "ruleActionSrcGeoipDesc": MessageLookupByLibrary.simpleMessage(
      "Match the source IP\'s country code",
    ),
    "ruleActionSrcIpAsnDesc": MessageLookupByLibrary.simpleMessage(
      "Match the source IP\'s ASN",
    ),
    "ruleActionSrcIpCidrDesc": MessageLookupByLibrary.simpleMessage(
      "Match a source IP address range",
    ),
    "ruleActionSrcIpSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "Match a source IP suffix range",
    ),
    "ruleActionSrcPortDesc": MessageLookupByLibrary.simpleMessage(
      "Match the source port range",
    ),
    "ruleActionSubRuleDesc": MessageLookupByLibrary.simpleMessage(
      "Match into a sub-rule; mind the parentheses",
    ),
    "ruleActionUidDesc": MessageLookupByLibrary.simpleMessage(
      "Match the Linux user ID",
    ),
    "ruleEmpty": MessageLookupByLibrary.simpleMessage("Rule is empty"),
    "ruleListInvalid": MessageLookupByLibrary.simpleMessage(
      "The rules must be a YAML list with one rule per item, such as - DOMAIN,example.com,DIRECT",
    ),
    "ruleName": MessageLookupByLibrary.simpleMessage("Rule name"),
    "rulePresetBittorrentDirect": MessageLookupByLibrary.simpleMessage(
      "BitTorrent direct",
    ),
    "rulePresetBlockDot": MessageLookupByLibrary.simpleMessage(
      "Block DNS over TLS",
    ),
    "rulePresetBlockLoopback": MessageLookupByLibrary.simpleMessage(
      "Block proxy loopback",
    ),
    "rulePresetBlockQuic": MessageLookupByLibrary.simpleMessage("Block QUIC"),
    "rulePresetBlockStun": MessageLookupByLibrary.simpleMessage("Block STUN"),
    "rulePresetLanDirect": MessageLookupByLibrary.simpleMessage("LAN direct"),
    "rulePresetSystemServicesDirect": MessageLookupByLibrary.simpleMessage(
      "Apple and Microsoft direct",
    ),
    "ruleProviders": MessageLookupByLibrary.simpleMessage("Rule providers"),
    "ruleSet": MessageLookupByLibrary.simpleMessage("Rule set"),
    "ruleSetEmptyTip": MessageLookupByLibrary.simpleMessage(
      "The rule set has no usable entries",
    ),
    "ruleSetInvalidTip": MessageLookupByLibrary.simpleMessage(
      "This mrs file cannot be read",
    ),
    "ruleSetMixedTip": MessageLookupByLibrary.simpleMessage(
      "The rule set mixes domains and IP ranges, so its type cannot be told",
    ),
    "ruleTarget": MessageLookupByLibrary.simpleMessage("Rule target"),
    "ruleTextInvalid": MessageLookupByLibrary.simpleMessage(
      "The rule must start with a supported type, such as DOMAIN,example.com,DIRECT",
    ),
    "rules": MessageLookupByLibrary.simpleMessage("Rules"),
    "rulesCount": m121,
    "runTime": MessageLookupByLibrary.simpleMessage("Run time"),
    "safeMode": MessageLookupByLibrary.simpleMessage("Safe mode"),
    "safeModeAppTitle": m122,
    "save": MessageLookupByLibrary.simpleMessage("Save"),
    "saveChanges": MessageLookupByLibrary.simpleMessage("Save the changes?"),
    "script": MessageLookupByLibrary.simpleMessage("Script"),
    "scriptModeDesc": MessageLookupByLibrary.simpleMessage(
      "Script mode: rewrites the whole profile with an extension script",
    ),
    "scrollToSelected": MessageLookupByLibrary.simpleMessage(
      "Scroll to selected",
    ),
    "search": MessageLookupByLibrary.simpleMessage("Search"),
    "seconds": MessageLookupByLibrary.simpleMessage("seconds"),
    "secondsCount": m123,
    "secretKey": MessageLookupByLibrary.simpleMessage("Key"),
    "sectionsInEffect": m124,
    "selectAll": MessageLookupByLibrary.simpleMessage("Select all"),
    "selectProfile": MessageLookupByLibrary.simpleMessage("Select profile"),
    "selectProxies": MessageLookupByLibrary.simpleMessage("Select proxies"),
    "selectProxyProviders": MessageLookupByLibrary.simpleMessage(
      "Select proxy providers",
    ),
    "selectRuleSet": MessageLookupByLibrary.simpleMessage(
      "Please select a rule set",
    ),
    "selectSplitStrategy": MessageLookupByLibrary.simpleMessage(
      "Please select a split strategy",
    ),
    "selectSubRule": MessageLookupByLibrary.simpleMessage(
      "Please select a sub-rule",
    ),
    "selected": MessageLookupByLibrary.simpleMessage("Selected"),
    "selectedCountTitle": m125,
    "server": MessageLookupByLibrary.simpleMessage("Server"),
    "serviceAvailable": MessageLookupByLibrary.simpleMessage("Available"),
    "serviceBlocked": MessageLookupByLibrary.simpleMessage("Blocked"),
    "serviceCheck": MessageLookupByLibrary.simpleMessage("Check"),
    "serviceCheckAll": MessageLookupByLibrary.simpleMessage("Check all"),
    "serviceCheckedAt": m126,
    "serviceComingSoon": MessageLookupByLibrary.simpleMessage("Coming soon"),
    "serviceDisallowedIsp": MessageLookupByLibrary.simpleMessage(
      "Disallowed ISP",
    ),
    "serviceFailed": MessageLookupByLibrary.simpleMessage("Check failed"),
    "serviceManage": MessageLookupByLibrary.simpleMessage("Manage services"),
    "serviceOriginalsOnly": MessageLookupByLibrary.simpleMessage(
      "Originals only",
    ),
    "servicePending": MessageLookupByLibrary.simpleMessage("Not checked"),
    "serviceRestricted": MessageLookupByLibrary.simpleMessage(
      "Access restricted",
    ),
    "serviceStatus": MessageLookupByLibrary.simpleMessage("Service status"),
    "serviceUnavailable": MessageLookupByLibrary.simpleMessage("Unavailable"),
    "serviceUnsupportedRegion": MessageLookupByLibrary.simpleMessage(
      "Region not supported",
    ),
    "settingEntries": MessageLookupByLibrary.simpleMessage("settings"),
    "settings": MessageLookupByLibrary.simpleMessage("Settings"),
    "settingsCount": m127,
    "shareLinkUnreadable": m128,
    "shareLinksInvalid": MessageLookupByLibrary.simpleMessage(
      "No proxy could be read from the links",
    ),
    "show": MessageLookupByLibrary.simpleMessage("Show"),
    "showConnectionsInNavBar": MessageLookupByLibrary.simpleMessage(
      "Add live connections to navigation bar",
    ),
    "showLess": MessageLookupByLibrary.simpleMessage("Collapse"),
    "showMore": MessageLookupByLibrary.simpleMessage("Expand"),
    "showNotificationStopAction": MessageLookupByLibrary.simpleMessage(
      "Stop button in notification",
    ),
    "showPassword": MessageLookupByLibrary.simpleMessage("Show password"),
    "shrink": MessageLookupByLibrary.simpleMessage("Compact"),
    "sidebarBlur": MessageLookupByLibrary.simpleMessage("Sidebar blur"),
    "sidebarBlurDesc": MessageLookupByLibrary.simpleMessage(
      "Show the blurred desktop behind the window through the sidebar",
    ),
    "silentLaunch": MessageLookupByLibrary.simpleMessage("Silent launch"),
    "silentLaunchDesc": MessageLookupByLibrary.simpleMessage(
      "Silent launch starts without showing the window.",
    ),
    "singleAdd": MessageLookupByLibrary.simpleMessage("Single add"),
    "singleImport": MessageLookupByLibrary.simpleMessage("Single import"),
    "singleShareLinkOnly": MessageLookupByLibrary.simpleMessage(
      "Enter one link here; edit several from the quick edit of the list",
    ),
    "singleValueTip": m129,
    "size": MessageLookupByLibrary.simpleMessage("Size"),
    "skipCertVerify": MessageLookupByLibrary.simpleMessage(
      "Skip certificate verification",
    ),
    "skipDomain": MessageLookupByLibrary.simpleMessage("Skip domains"),
    "skipDomainDesc": MessageLookupByLibrary.simpleMessage(
      "A sniffed domain on the Skip domains list is not used.",
    ),
    "skipDstAddress": MessageLookupByLibrary.simpleMessage(
      "Skip destination addresses",
    ),
    "skipSrcAddress": MessageLookupByLibrary.simpleMessage(
      "Skip source addresses",
    ),
    "slide": MessageLookupByLibrary.simpleMessage("Slide"),
    "smuxMaxConnections": MessageLookupByLibrary.simpleMessage(
      "Max connections",
    ),
    "smuxMaxStreams": MessageLookupByLibrary.simpleMessage("Max streams"),
    "smuxMinStreams": MessageLookupByLibrary.simpleMessage("Min streams"),
    "smuxOnlyTcp": MessageLookupByLibrary.simpleMessage("Only TCP"),
    "smuxProtocol": MessageLookupByLibrary.simpleMessage("Protocol"),
    "smuxStatistic": MessageLookupByLibrary.simpleMessage("Statistic"),
    "sniffProtocols": MessageLookupByLibrary.simpleMessage("Protocols"),
    "sniffer": MessageLookupByLibrary.simpleMessage("Sniffer"),
    "snifferStatusDesc": MessageLookupByLibrary.simpleMessage(
      "The sniffer reads the domain from TLS, HTTP and QUIC traffic so rules can match it.",
    ),
    "socksPort": MessageLookupByLibrary.simpleMessage("SOCKS port"),
    "sort": MessageLookupByLibrary.simpleMessage("Sort"),
    "sortBySpeed": MessageLookupByLibrary.simpleMessage("By speed"),
    "sortByTime": MessageLookupByLibrary.simpleMessage("By time"),
    "sortByTraffic": MessageLookupByLibrary.simpleMessage("By traffic"),
    "source": MessageLookupByLibrary.simpleMessage("Source"),
    "sourceIp": MessageLookupByLibrary.simpleMessage("Source IP"),
    "specialProxy": MessageLookupByLibrary.simpleMessage("Special proxy"),
    "specialRules": MessageLookupByLibrary.simpleMessage("Special rules"),
    "speedStatistics": MessageLookupByLibrary.simpleMessage("Speed statistics"),
    "splitStrategy": MessageLookupByLibrary.simpleMessage("Split strategy"),
    "splitStrategyNotEmpty": MessageLookupByLibrary.simpleMessage(
      "Split strategy cannot be empty",
    ),
    "ssidsEmpty": MessageLookupByLibrary.simpleMessage("SSIDs are empty"),
    "stackMode": MessageLookupByLibrary.simpleMessage("Stack mode"),
    "stackTrace": MessageLookupByLibrary.simpleMessage("Stack trace"),
    "standard": MessageLookupByLibrary.simpleMessage("Standard"),
    "standardModeDesc": MessageLookupByLibrary.simpleMessage(
      "Standard mode: adds rules on top of the profile",
    ),
    "start": MessageLookupByLibrary.simpleMessage("Start"),
    "startFromScratch": MessageLookupByLibrary.simpleMessage(
      "Start from scratch",
    ),
    "startVpn": MessageLookupByLibrary.simpleMessage("Starting VPN…"),
    "startupAndBackground": MessageLookupByLibrary.simpleMessage(
      "Startup and background",
    ),
    "staticShareLinkNoUpdate": MessageLookupByLibrary.simpleMessage(
      "Share link (no update)",
    ),
    "status": MessageLookupByLibrary.simpleMessage("Status"),
    "statusDesc": MessageLookupByLibrary.simpleMessage(
      "With DNS off, the system DNS is used.",
    ),
    "stop": MessageLookupByLibrary.simpleMessage("Stop"),
    "stopVpn": MessageLookupByLibrary.simpleMessage("Stopping VPN…"),
    "strategy": MessageLookupByLibrary.simpleMessage("Strategy"),
    "strictRoute": MessageLookupByLibrary.simpleMessage("Strict route"),
    "strictRouteDesc": MessageLookupByLibrary.simpleMessage(
      "Strict route keeps traffic such as DNS from bypassing TUN, and other devices can no longer reach this one.",
    ),
    "style": MessageLookupByLibrary.simpleMessage("Style"),
    "subLinkHint": MessageLookupByLibrary.simpleMessage(
      "Optional; adding any creates a group",
    ),
    "subLinks": MessageLookupByLibrary.simpleMessage("Secondary links"),
    "subProfiles": MessageLookupByLibrary.simpleMessage("Secondary profiles"),
    "subRule": MessageLookupByLibrary.simpleMessage("Sub-rule"),
    "subRuleEmpty": MessageLookupByLibrary.simpleMessage("Sub-rule is empty"),
    "subRuleNotEmpty": MessageLookupByLibrary.simpleMessage(
      "Sub-rule cannot be empty",
    ),
    "submit": MessageLookupByLibrary.simpleMessage("Submit"),
    "subscriptionInfo": MessageLookupByLibrary.simpleMessage(
      "Subscription info",
    ),
    "sudoPasswordTitle": MessageLookupByLibrary.simpleMessage(
      "Enter your password for sudo",
    ),
    "suspended": MessageLookupByLibrary.simpleMessage("Suspended…"),
    "switchKernelConfirmAndroid": m130,
    "switchKernelConfirmDesktop": m131,
    "switchKernelFailed": m132,
    "switchKernelSuccess": m133,
    "switchKernelTitle": MessageLookupByLibrary.simpleMessage("Switch kernel"),
    "switchProfile": MessageLookupByLibrary.simpleMessage("Switch profile"),
    "sync": MessageLookupByLibrary.simpleMessage("Sync"),
    "system": MessageLookupByLibrary.simpleMessage("System"),
    "systemApp": MessageLookupByLibrary.simpleMessage("System apps"),
    "systemProxy": MessageLookupByLibrary.simpleMessage("System proxy"),
    "tab": MessageLookupByLibrary.simpleMessage("Tab"),
    "tabAnimation": MessageLookupByLibrary.simpleMessage("Tab animation"),
    "tapToAuthorize": MessageLookupByLibrary.simpleMessage("Tap to authorize"),
    "tcpConcurrent": MessageLookupByLibrary.simpleMessage("TCP concurrent"),
    "testInterval": MessageLookupByLibrary.simpleMessage("Test interval"),
    "testUrl": MessageLookupByLibrary.simpleMessage("Test URL"),
    "testWhenUsed": MessageLookupByLibrary.simpleMessage("Test when used"),
    "textScale": MessageLookupByLibrary.simpleMessage("Text scaling"),
    "textScalePreview": MessageLookupByLibrary.simpleMessage(
      "Text in the app will look like this",
    ),
    "theme": MessageLookupByLibrary.simpleMessage("Theme"),
    "themeColor": MessageLookupByLibrary.simpleMessage("Theme color"),
    "themeDesc": MessageLookupByLibrary.simpleMessage(
      "Set dark mode and adjust colors",
    ),
    "themeMode": MessageLookupByLibrary.simpleMessage("Theme mode"),
    "tight": MessageLookupByLibrary.simpleMessage("Tight"),
    "time": MessageLookupByLibrary.simpleMessage("Time"),
    "timeout": MessageLookupByLibrary.simpleMessage("Timeout"),
    "tip": MessageLookupByLibrary.simpleMessage("Tip"),
    "toggle": MessageLookupByLibrary.simpleMessage("Toggle"),
    "tolerance": MessageLookupByLibrary.simpleMessage("Tolerance"),
    "tonalSpotScheme": MessageLookupByLibrary.simpleMessage("Tonal spot"),
    "tools": MessageLookupByLibrary.simpleMessage("Tools"),
    "torch": MessageLookupByLibrary.simpleMessage("Flashlight"),
    "total": MessageLookupByLibrary.simpleMessage("Total"),
    "totalTraffic": MessageLookupByLibrary.simpleMessage("Total traffic"),
    "tproxyPort": MessageLookupByLibrary.simpleMessage("TProxy port"),
    "trafficUsage": MessageLookupByLibrary.simpleMessage("Traffic usage"),
    "transport": MessageLookupByLibrary.simpleMessage("Transport"),
    "tun": MessageLookupByLibrary.simpleMessage("TUN"),
    "tunAuthorizationFailed": MessageLookupByLibrary.simpleMessage(
      "TUN could not be authorized, so it was turned off.",
    ),
    "tunDesc": MessageLookupByLibrary.simpleMessage(
      "TUN works only in administrator mode.",
    ),
    "tunVirtualAddress": MessageLookupByLibrary.simpleMessage(
      "Virtual adapter address",
    ),
    "turnOff": MessageLookupByLibrary.simpleMessage("Turn off"),
    "turnOn": MessageLookupByLibrary.simpleMessage("Turn on"),
    "udpRelayMode": MessageLookupByLibrary.simpleMessage("UDP relay mode"),
    "undo": MessageLookupByLibrary.simpleMessage("Undo"),
    "unifiedDelay": MessageLookupByLibrary.simpleMessage("Unified delay"),
    "unknown": MessageLookupByLibrary.simpleMessage("Unknown"),
    "unknownNetworkError": MessageLookupByLibrary.simpleMessage(
      "Unknown network error",
    ),
    "unmaximize": MessageLookupByLibrary.simpleMessage("Restore down"),
    "unnamed": MessageLookupByLibrary.simpleMessage("Unnamed"),
    "unpinWindow": MessageLookupByLibrary.simpleMessage("Unpin window"),
    "update": MessageLookupByLibrary.simpleMessage("Update"),
    "upload": MessageLookupByLibrary.simpleMessage("Upload"),
    "uploadBandwidth": MessageLookupByLibrary.simpleMessage("Upload bandwidth"),
    "url": MessageLookupByLibrary.simpleMessage("URL"),
    "urlTip": m134,
    "useHosts": MessageLookupByLibrary.simpleMessage("Use hosts"),
    "useSystemHosts": MessageLookupByLibrary.simpleMessage("Use system hosts"),
    "usedTraffic": MessageLookupByLibrary.simpleMessage("Used traffic"),
    "userAgent": MessageLookupByLibrary.simpleMessage("User-Agent"),
    "username": MessageLookupByLibrary.simpleMessage("Username"),
    "value": MessageLookupByLibrary.simpleMessage("Value"),
    "vibrantScheme": MessageLookupByLibrary.simpleMessage("Vibrant"),
    "view": MessageLookupByLibrary.simpleMessage("View"),
    "virtualIpv4": MessageLookupByLibrary.simpleMessage("Virtual IPv4"),
    "vpnConfigChangeDetected": MessageLookupByLibrary.simpleMessage(
      "VPN-related configuration change detected",
    ),
    "vpnEnableDesc": MessageLookupByLibrary.simpleMessage(
      "VPN routes all system traffic through VpnService automatically.",
    ),
    "vpnTip": MessageLookupByLibrary.simpleMessage(
      "Changes take effect after restarting the VPN",
    ),
    "webDAVConfiguration": MessageLookupByLibrary.simpleMessage(
      "WebDAV configuration",
    ),
    "whitelistMode": MessageLookupByLibrary.simpleMessage("Whitelist mode"),
    "writeToSystem": MessageLookupByLibrary.simpleMessage("Write to system"),
    "writeToSystemDesc": MessageLookupByLibrary.simpleMessage(
      "Write to system also sets the system clock; Android ignores it.",
    ),
    "yearsAgo": m135,
    "yearsAgoShort": m136,
    "yes": MessageLookupByLibrary.simpleMessage("Yes"),
    "zhCN": MessageLookupByLibrary.simpleMessage("Simplified Chinese"),
  };
}
