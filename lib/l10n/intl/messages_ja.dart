// DO NOT EDIT. This is code generated via package:intl/generate_localized.dart
// This is a library that provides messages for a ja locale. All the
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
  String get localeName => 'ja';

  static String m0(name) => "${name} を追加しました";

  static String m1(name) => "「${name}」の IP/ドメイン統計をクリアしますか？";

  static String m2(value) => "コピーしました: ${value}";

  static String m3(name) => "「${name}」の IP/ドメイン統計をクリアしました";

  static String m4(previous) =>
      "以前のグループ ${previous} が見つからず自動検出も失敗したため、プロキシ制御は一時停止中です";

  static String m5(previous, next) =>
      "以前のグループ ${previous} が見つからないため、${next} に自動切替しました";

  static String m6(count) =>
      "現在のプラットフォームで設定済みの ${count} 件のルールを既定に戻しますか？プロセス一覧と通信量統計は保持されます。";

  static String m7(count) => "${count} 件のルールを既定に戻しました";

  static String m8(count) => "${count} 回検出";

  static String m9(days) => "${days} 日ごと";

  static String m10(count, skipped) => "${count}件を追加、${skipped}件は既存のためスキップ";

  static String m11(detail) => "データを消去できませんでした：${detail}";

  static String m12(homeDir) =>
      "アプリデータディレクトリ（${homeDir}）が存在しないか、シンボリックリンク／ジャンクションのため concord を安全に初期化できません。";

  static String m13(path, homeDir) =>
      "concord はアプリデータディレクトリ（${homeDir}）外のファイルにアクセスできません：${path}。";

  static String m14(path) =>
      "concord は ${path} へのアクセスを拒否しました。データディレクトリ内にシンボリックリンク、ジャンクション、ハードリンクがないか確認するか、Helper サービスを再承認してください。";

  static String m15(path) => "concord はシンボリックリンクまたはジャンクションの通過を拒否しました：${path}。";

  static String m16(code) =>
      "Windows が FlClashCore.exe の実行を拒否しました（エラー ${code}）。スマート アプリ コントロールや AppLocker などのアプリ制御ポリシーは未署名のプログラムをブロックします。ポリシーで FlClash を許可するか、ポリシーを無効にしてから再試行してください。";

  static String m17(name) =>
      "アプリの起動が2回連続で完了しませんでした。クラッシュループを断ち切るため、プロファイル ${name} の選択を解除し、今回の自動セットアップをスキップしました。いつでも選択し直せます。";

  static String m18(url) => "${url} からプロファイルを作成しますか？";

  static String m19(message) => "コアがこのプロキシを解析できません：${message}";

  static String m20(proxy, target) =>
      "${proxy} は ${target} 経由で接続しますが、${target} から再び ${proxy} に戻るため、ループになります";

  static String m21(name) => "名前 ${name} は他のプロキシまたはプロキシグループで使用されています";

  static String m22(path) => "プロキシグループが循環参照しています：${path}";

  static String m23(name) =>
      "空グループのフォールバックはプロキシである必要がありますが、${name} は存在しないかプロキシグループです";

  static String m24(name, message) => "${name}は有効な正規表現ではありません：${message}";

  static String m25(name) => "ダイヤラープロキシ ${name} が存在しません";

  static String m26(names) => "次のプロキシプロバイダーは存在しません：${names}";

  static String m27(names) => "次のプロキシまたはポリシーは存在しません：${names}";

  static String m28(name) => "${name} は組み込みポリシー名のため使用できません";

  static String m29(count) => "${count} 件に問題があり、プロファイルの適用に失敗する可能性があります";

  static String m30(count) => "${count} 日前";

  static String m31(count) => "${count} 日前";

  static String m32(label) => "選択した${label}を削除してもよろしいですか？";

  static String m33(label) => "この${label}を削除してもよろしいですか？";

  static String m34(label) => "${label}の詳細";

  static String m35(name) => "${name} 経由の接続が使用元のプロキシに戻るため、接続を中止しました";

  static String m36(label) => "${label}は空にできません";

  static String m37(label) => "${label}はすでに存在します";

  static String m38(count) => "${count} 件が失敗しました";

  static String m39(label, message) => "${label}：${message}";

  static String m40(name) => "${name} はすでに最新です";

  static String m41(name) => "${name} を更新しました";

  static String m42(action) => "「${action}」で使用中です。保存するとこちらに移動します。";

  static String m43(modifiers) => "${modifiers} のいずれかを含めてください";

  static String m44(count) => "${count} 時間前";

  static String m45(count) => "${count} 時間前";

  static String m46(count) => "${count} 時間";

  static String m47(target) => "${target} は無効なポリシーです";

  static String m48(proxyName) => "${proxyName} は無効なプロキシです";

  static String m49(providerName) => "${providerName} は無効なプロキシプロバイダーです";

  static String m50(ruleSet) => "${ruleSet} は無効なルールセットです";

  static String m51(subRule) => "${subRule} は無効な SUB_RULE です";

  static String m52(score) => "この IP の直接トラフィック観測に基づき、不正スコアは ${score} です。";

  static String m53(score, isp) =>
      "この IP の直接データがないため、所属ネットワーク ${isp} の全体リスクスコア ${score} を参照しています。";

  static String m54(count) => "${count} 件";

  static String m55(line, message) => "${line}行目：${message}";

  static String m56(appName) =>
      "1. システム設定 > プライバシーとセキュリティ を開く\n2. 位置情報サービス を選択\n3. リストで ${appName} を見つけてチェックを入れる\n\n設定が完了したらアプリに戻ると、通常どおり使用できます。ご協力ありがとうございます。";

  static String m57(label, max) => "${label}は最大${max}文字です";

  static String m58(size) => "${size} を解放しました";

  static String m59(count) => "${count} 分前";

  static String m60(count) => "${count} 分前";

  static String m61(count) => "${count} か月前";

  static String m62(count) => "${count} か月前";

  static String m63(code) =>
      "サーバーがアクセスを拒否しました（HTTP ${code}）。リンクの期限切れか、認証情報が誤っている可能性があります";

  static String m64(code) => "サーバーがリクエストを拒否しました（HTTP ${code}）";

  static String m65(code) =>
      "このアドレスには何も見つかりませんでした（HTTP ${code}）。URL が正しいか確認してください";

  static String m66(detail) => "ネットワークリクエストに失敗しました：${detail}";

  static String m67(code) => "サーバーで問題が発生しました（HTTP ${code}）。しばらくしてから再試行してください";

  static String m68(label) => "${label}はまだありません";

  static String m69(label, min, max) => "${label}は${min}から${max}の範囲で指定してください";

  static String m70(label) => "${label}は数値である必要があります";

  static String m71(profile) => "${profile} のアウトバウンド上書きを解除して再読み込みしました";

  static String m72(max) => "0〜${max} の整数を入力してください";

  static String m73(profile, modified, matched) =>
      "${profile} に適用しました（変更 ${modified} / 一致 ${matched}）";

  static String m74(label) => "${label} は 1024〜49151 の範囲で指定してください";

  static String m75(count, matched) => "${count} 項目設定 · ${matched} ノード一致";

  static String m76(protocol) =>
      "${protocol} のパラメーター変更ルールを削除しますか？削除すると自動ホットリロードが行われ、元のプロファイル値に戻ります。";

  static String m77(max) => "許容範囲を超えています（最大 ${max}）";

  static String m78(value) => "整数のみ（空欄・0 は未生成、参考 ${value}）";

  static String m79(value) => "単位 ms（空欄・0 は未生成、参考 ${value}）";

  static String m80(value) => "単位 MiB（空欄・0 は未生成、参考 ${value}）";

  static String m81(bytes) => "→ ${bytes} B";

  static String m82(mbps) => "→ ${mbps} Mbps";

  static String m83(rounded, mbps) => "${rounded} MB/s に丸め → ${mbps} Mbps";

  static String m84(count) => "${count} 件のプロトコルルール";

  static String m85(modified, matched) =>
      "${modified} / ${matched} ノードを更新して再読み込みしました";

  static String m86(profile, modified, matched) =>
      "${profile}: ${modified} / ${matched} ノードを更新して再読み込みしました";

  static String m87(matched) => "ルールを保存しました（${matched} ノード一致、変更なし）";

  static String m88(profile, matched) =>
      "${profile}: ルールを保存して再読み込みしました（${matched} ノード一致、変更なし）";

  static String m89(profile, modified, matched) =>
      "${profile}: ${modified} / ${matched} ノードを更新し、参照中のプロファイルへ反映しました";

  static String m90(profile) => "ホットリロードに失敗したため、${profile} のファイルとルールを元に戻しました";

  static String m91(count) => "+${count} 個の外部ソース未取得";

  static String m92(label, profiles) =>
      "${label} は ${profiles} でまだ使用されており、削除するとそれらが正常に動作しなくなります。削除してもよろしいですか？";

  static String m93(count, label) =>
      "${Intl.plural(count, other: 'プロキシ ${label} 件')}";

  static String m94(name, count) => "${name} など${count}件のプロキシ";

  static String m95(removed) =>
      "次のプロキシが削除されます：${removed}。名前を変えた行は新しいプロキシとして扱われ、削除されたプロキシを参照するカスタムプロファイルでは見つからないと表示されます。適用しますか？";

  static String m96(removed, added) =>
      "次のプロキシが削除されます：${removed}。次のプロキシが追加されます：${added}。名前を変えた行は新しいプロキシとして扱われ、削除されたプロキシを参照するカスタムプロファイルでは見つからないと表示されます。適用しますか？";

  static String m97(count) => "このプロファイルの既存 ${count} 件にも適用";

  static String m98(names) => "利用可能なノードがないため自動削除しました: ${names}。";

  static String m99(max) =>
      "マルチホップの組み合わせ総数は ${max} を超えられません。各ホップのノード数を減らしてください。";

  static String m100(name, detail) => "${name}（派生ノード名が ${detail} と競合）";

  static String m101(name) => "${name}（チェーン名が重複）";

  static String m102(name, detail) => "${name}（前後の空白除去後に重複ノードあり: ${detail}）";

  static String m103(name) => "${name}（予約名または内部プレフィックス）";

  static String m104(name) => "${name}（既存グループと重複）";

  static String m105(name) => "${name}（既存ノードと重複）";

  static String m106(count) => "${count} 件のチェーン";

  static String m107(name) => "チェーンプロキシ「${name}」を削除して選択履歴も消去しますか？";

  static String m108(count) => "約 ${count} 個の派生ノードが生成され、1 回の検証が遅くなる可能性があります。";

  static String m109(hops) => "${hops} ホップ";

  static String m110(current, max) => "${current}/${max} ホップ";

  static String m111(max) => "1 つのチェーンは最大 ${max} ホップまで対応しています。";

  static String m112(details) => "チェーンプロキシ名の競合を検出しました: ${details}。";

  static String m113(details) => "存在しないノードを削除しました: ${details}。";

  static String m114(field) => "${field} は 0 以上の整数で入力してください";

  static String m115(index) => "中継ノード ${index}";

  static String m116(count, names) =>
      "${count} 件の追加ルールが削除されたチェーン（${names}）を参照しています。";

  static String m117(error) => "スクリプト実行に失敗したため、チェーンの自動削除をスキップしました: ${error}";

  static String m118(count) => "${count} 件選択中";

  static String m119(count) =>
      "今回のサブスクリプションは ${count} 個のノードのみを返し、既存のチェーンと一致しないため自動削除をスキップしました。";

  static String m120(label) =>
      "${label} はこのプロファイルのルール、プロキシグループ、ダイヤラープロキシ、DNS または NTP からまだ参照されており、削除するとそれらの参照は無効になります。削除してもよろしいですか？";

  static String m121(count, label) =>
      "${Intl.plural(count, other: 'ルール ${label} 件')}";

  static String m122(appName) => "${appName}（セーフモード）";

  static String m123(count) => "${count} 秒";

  static String m124(count) => "${count} 件が有効";

  static String m125(count) => "${count} 件選択中";

  static String m126(time) => "${time} に検査";

  static String m127(count) => "設定 ${count} 件";

  static String m128(link) => "${link} からプロキシを読み取れませんでした";

  static String m129(label) => "${label}は1項目のみ指定できます";

  static String m130(current, target) =>
      "${current} から ${target} に切り替えますか？現在の VPN/プロキシ接続を切断し、旧カーネルを完全に解放するためにアプリを再起動します。";

  static String m131(current, target) =>
      "${current} から ${target} に切り替えますか？現在のプロキシ接続を切断し、旧カーネルプロセスを停止・終了してから新カーネルを起動します。";

  static String m132(error) => "カーネルの切り替えに失敗しました：${error}";

  static String m133(target) => "${target} に切り替えました";

  static String m134(label) => "${label}はURLである必要があります";

  static String m135(count) => "${count} 年前";

  static String m136(count) => "${count} 年前";

  final messages = _notInlinedMessages(_notInlinedMessages);
  static Map<String, Function> _notInlinedMessages(_) => <String, Function>{
    "about": MessageLookupByLibrary.simpleMessage("アプリについて"),
    "accessControl": MessageLookupByLibrary.simpleMessage("アクセス制御"),
    "accessControlAddExecutable": MessageLookupByLibrary.simpleMessage(
      "実行ファイルを追加",
    ),
    "accessControlAddProcessName": MessageLookupByLibrary.simpleMessage(
      "プロセス名を手動追加",
    ),
    "accessControlAddedProcess": m0,
    "accessControlAllowDesc": MessageLookupByLibrary.simpleMessage(
      "選択したアプリのみVPNを経由します",
    ),
    "accessControlAndroidVpnHint": MessageLookupByLibrary.simpleMessage(
      "Android のアプリ識別には VPN モードが必要です",
    ),
    "accessControlClearEndpointStats": MessageLookupByLibrary.simpleMessage(
      "IP/ドメイン統計をクリア",
    ),
    "accessControlClearEndpointStatsConfirm":
        MessageLookupByLibrary.simpleMessage(
          "すべてのプロセスとアプリの IP/ドメイン統計をクリアしますか？通信量統計とアクセス制御ルールには影響しません。",
        ),
    "accessControlClearHistory": MessageLookupByLibrary.simpleMessage(
      "未設定の履歴をクリア",
    ),
    "accessControlClearTrafficStats": MessageLookupByLibrary.simpleMessage(
      "通信量統計をクリア",
    ),
    "accessControlClearTrafficStatsConfirm":
        MessageLookupByLibrary.simpleMessage(
          "すべてのプロセスとアプリの通信量統計をクリアしますか？アクセス制御ルールには影響しません。",
        ),
    "accessControlDesc": MessageLookupByLibrary.simpleMessage(
      "プロキシを利用するアプリを設定します",
    ),
    "accessControlDisabledAndPausedDesc": MessageLookupByLibrary.simpleMessage(
      "アプリアクセス制御はオフです（一時停止中のため、オン後に手動で再開してください）",
    ),
    "accessControlDisabledDesc": MessageLookupByLibrary.simpleMessage(
      "アプリアクセス制御は無効です",
    ),
    "accessControlDisplayFilter": MessageLookupByLibrary.simpleMessage(
      "表示フィルター",
    ),
    "accessControlEmptyAndroid": MessageLookupByLibrary.simpleMessage(
      "一致するアプリがありません",
    ),
    "accessControlEmptyAndroidFindProcess":
        MessageLookupByLibrary.simpleMessage(
          "まだ検出されたアプリがありません。VPN とプロセス検出を有効にし、このアプリ経由で通信してください。",
        ),
    "accessControlEmptyDesktop": MessageLookupByLibrary.simpleMessage(
      "まだプロセスが検出されていません。プロセス検索を有効にして通信を経由させるか、手動で追加してください。",
    ),
    "accessControlEndpointStatsCleared": MessageLookupByLibrary.simpleMessage(
      "IP/ドメイン統計をクリアしました",
    ),
    "accessControlEndpointsClearData": MessageLookupByLibrary.simpleMessage(
      "データをクリア",
    ),
    "accessControlEndpointsClearDataConfirm": m1,
    "accessControlEndpointsCopied": m2,
    "accessControlEndpointsCopy": MessageLookupByLibrary.simpleMessage("コピー"),
    "accessControlEndpointsDataCleared": m3,
    "accessControlEndpointsDomainColumn": MessageLookupByLibrary.simpleMessage(
      "ドメイン",
    ),
    "accessControlEndpointsEmpty": MessageLookupByLibrary.simpleMessage("記録なし"),
    "accessControlEndpointsIpColumn": MessageLookupByLibrary.simpleMessage(
      "IP",
    ),
    "accessControlEndpointsLimitBoth": MessageLookupByLibrary.simpleMessage(
      "IP とドメイン数が上限（各 65535）に達しました。接続回数が少なく最も古い項目から自動削除されます。",
    ),
    "accessControlEndpointsLimitDomain": MessageLookupByLibrary.simpleMessage(
      "ドメイン数が上限（65535）に達しました。接続回数が少なく最も古い項目から自動削除されます。",
    ),
    "accessControlEndpointsLimitIp": MessageLookupByLibrary.simpleMessage(
      "IP 数が上限（65535）に達しました。接続回数が少なく最も古い項目から自動削除されます。",
    ),
    "accessControlEndpointsNextPage": MessageLookupByLibrary.simpleMessage(
      "次のページ",
    ),
    "accessControlEndpointsPageInputHint": MessageLookupByLibrary.simpleMessage(
      "ページ",
    ),
    "accessControlEndpointsPrevPage": MessageLookupByLibrary.simpleMessage(
      "前のページ",
    ),
    "accessControlEndpointsSort": MessageLookupByLibrary.simpleMessage("並び替え"),
    "accessControlEndpointsSortCountAsc": MessageLookupByLibrary.simpleMessage(
      "接続回数（少ない順）",
    ),
    "accessControlEndpointsSortCountDesc": MessageLookupByLibrary.simpleMessage(
      "接続回数（多い順）",
    ),
    "accessControlEndpointsSortNameAsc": MessageLookupByLibrary.simpleMessage(
      "名前（A-Z）",
    ),
    "accessControlEndpointsSortNameDesc": MessageLookupByLibrary.simpleMessage(
      "名前（Z-A）",
    ),
    "accessControlEndpointsSortRecentAsc": MessageLookupByLibrary.simpleMessage(
      "古い順",
    ),
    "accessControlEndpointsSortRecentDesc":
        MessageLookupByLibrary.simpleMessage("新しい順"),
    "accessControlFallbackAuto": MessageLookupByLibrary.simpleMessage("自動検出"),
    "accessControlFallbackAutoTag": MessageLookupByLibrary.simpleMessage(
      "現在のプロファイルから自動検出",
    ),
    "accessControlFallbackGroup": MessageLookupByLibrary.simpleMessage(
      "プロキシグループ",
    ),
    "accessControlFallbackManual": MessageLookupByLibrary.simpleMessage(
      "このプロファイルで手動指定済み",
    ),
    "accessControlFallbackMissing": MessageLookupByLibrary.simpleMessage(
      "利用可能なプロキシグループが見つからないため、プロキシ制御は一時停止中です。手動で選択してください",
    ),
    "accessControlFallbackMissingWithPrevious": m4,
    "accessControlFallbackReplaced": m5,
    "accessControlFilterNonInternetApps": MessageLookupByLibrary.simpleMessage(
      "通信権限のないアプリを除外",
    ),
    "accessControlFilterSystemApps": MessageLookupByLibrary.simpleMessage(
      "システムアプリを除外",
    ),
    "accessControlFilterTotalTraffic": MessageLookupByLibrary.simpleMessage(
      "総トラフィック(デフォルト)",
    ),
    "accessControlKeepPrivateDirect": MessageLookupByLibrary.simpleMessage(
      "プロキシ時にLANを直結維持",
    ),
    "accessControlLegacyVpnBypass": MessageLookupByLibrary.simpleMessage(
      "詳細：VPN バイパス",
    ),
    "accessControlManualEntry": MessageLookupByLibrary.simpleMessage("手動追加"),
    "accessControlMatchName": MessageLookupByLibrary.simpleMessage("名前"),
    "accessControlMatchPath": MessageLookupByLibrary.simpleMessage("パス"),
    "accessControlNotAllowDesc": MessageLookupByLibrary.simpleMessage(
      "選択したアプリはVPNから除外されます",
    ),
    "accessControlPause": MessageLookupByLibrary.simpleMessage("一時停止"),
    "accessControlPausedDesc": MessageLookupByLibrary.simpleMessage(
      "アプリアクセス制御は一時停止中です",
    ),
    "accessControlReject": MessageLookupByLibrary.simpleMessage("拒否"),
    "accessControlRequiresFindProcess": MessageLookupByLibrary.simpleMessage(
      "プロセス検索が無効のため、制御と検出が動作しません",
    ),
    "accessControlRequiresRuleMode": MessageLookupByLibrary.simpleMessage(
      "アクセス制御ルールはルールモードでのみ有効です",
    ),
    "accessControlResetRules": MessageLookupByLibrary.simpleMessage("ルールをリセット"),
    "accessControlResetRulesConfirm": m6,
    "accessControlResume": MessageLookupByLibrary.simpleMessage("再開"),
    "accessControlRuleSavedInactive": MessageLookupByLibrary.simpleMessage(
      "ルールを保存しましたが、アクセス制御は現在無効です",
    ),
    "accessControlRulesReset": m7,
    "accessControlSeenCount": m8,
    "accessControlSelect": MessageLookupByLibrary.simpleMessage("選択"),
    "accessControlSettings": MessageLookupByLibrary.simpleMessage("アクセス制御の設定"),
    "accessControlSource": MessageLookupByLibrary.simpleMessage("リスト取得元"),
    "accessControlSourceAppList": MessageLookupByLibrary.simpleMessage(
      "許可済みアプリ一覧",
    ),
    "accessControlSourceFindProcess": MessageLookupByLibrary.simpleMessage(
      "プロセス検出",
    ),
    "accessControlTrafficResetCustom": MessageLookupByLibrary.simpleMessage(
      "カスタム日数",
    ),
    "accessControlTrafficResetCycle": MessageLookupByLibrary.simpleMessage(
      "通信量リセット周期",
    ),
    "accessControlTrafficResetDays": m9,
    "accessControlTrafficResetDaysLabel": MessageLookupByLibrary.simpleMessage(
      "日数",
    ),
    "accessControlTrafficResetInvalidDays":
        MessageLookupByLibrary.simpleMessage("1〜3650 の整数を入力してください"),
    "accessControlTrafficResetNever": MessageLookupByLibrary.simpleMessage(
      "自動リセットしない",
    ),
    "accessControlTrafficStatsCleared": MessageLookupByLibrary.simpleMessage(
      "通信量統計をクリアしました",
    ),
    "account": MessageLookupByLibrary.simpleMessage("アカウント"),
    "action": MessageLookupByLibrary.simpleMessage("アクション"),
    "actionDelayTest": MessageLookupByLibrary.simpleMessage("すべての遅延をテスト"),
    "actionDirectMode": MessageLookupByLibrary.simpleMessage("ダイレクトモード"),
    "actionGlobalMode": MessageLookupByLibrary.simpleMessage("グローバルモード"),
    "actionMode": MessageLookupByLibrary.simpleMessage("モード切替"),
    "actionProxy": MessageLookupByLibrary.simpleMessage("システムプロキシ"),
    "actionRuleMode": MessageLookupByLibrary.simpleMessage("ルールモード"),
    "actionStart": MessageLookupByLibrary.simpleMessage("開始/停止"),
    "actionTun": MessageLookupByLibrary.simpleMessage("TUN"),
    "actionUpdateProfiles": MessageLookupByLibrary.simpleMessage("プロファイルを更新"),
    "actionView": MessageLookupByLibrary.simpleMessage("表示/非表示"),
    "add": MessageLookupByLibrary.simpleMessage("追加"),
    "addCustomProxy": MessageLookupByLibrary.simpleMessage("プロキシを追加"),
    "addFilters": MessageLookupByLibrary.simpleMessage("フィルターを追加"),
    "addNodes": MessageLookupByLibrary.simpleMessage("ノードを追加"),
    "addOverrideEntry": MessageLookupByLibrary.simpleMessage("上書き項目を追加"),
    "addProfile": MessageLookupByLibrary.simpleMessage("プロファイルを追加"),
    "addProxyGroup": MessageLookupByLibrary.simpleMessage("プロキシグループを追加"),
    "addProxyProviders": MessageLookupByLibrary.simpleMessage("プロキシプロバイダーを追加"),
    "addRule": MessageLookupByLibrary.simpleMessage("ルールを追加"),
    "addSettingEntry": MessageLookupByLibrary.simpleMessage("設定項目を追加"),
    "addSsid": MessageLookupByLibrary.simpleMessage("SSIDを追加"),
    "addSubLink": MessageLookupByLibrary.simpleMessage("サブリンクを追加"),
    "addSubProfile": MessageLookupByLibrary.simpleMessage("サブプロファイルを追加"),
    "addWidget": MessageLookupByLibrary.simpleMessage("ウィジェットを追加"),
    "addedRules": MessageLookupByLibrary.simpleMessage("追加ルール"),
    "additionalParameters": MessageLookupByLibrary.simpleMessage("追加パラメータ"),
    "additionalPrefix": MessageLookupByLibrary.simpleMessage("名前のプレフィックス"),
    "additionalSuffix": MessageLookupByLibrary.simpleMessage("名前のサフィックス"),
    "address": MessageLookupByLibrary.simpleMessage("アドレス"),
    "addressHelp": MessageLookupByLibrary.simpleMessage("WebDAVサーバーのアドレス"),
    "addressTip": MessageLookupByLibrary.simpleMessage(
      "有効なWebDAVアドレスを入力してください",
    ),
    "advancedConfig": MessageLookupByLibrary.simpleMessage("詳細設定"),
    "advancedConfigDesc": MessageLookupByLibrary.simpleMessage(
      "ネットワーク、DNS、追加ルール、スクリプト",
    ),
    "ageEncryptedProfile": MessageLookupByLibrary.simpleMessage("暗号化されたプロファイル"),
    "ageSecretKey": MessageLookupByLibrary.simpleMessage("age 秘密鍵"),
    "ageSecretKeyRequiredTip": MessageLookupByLibrary.simpleMessage(
      "このプロファイルは age で暗号化されており、復号には age 秘密鍵が必要です",
    ),
    "agree": MessageLookupByLibrary.simpleMessage("同意する"),
    "allowBypass": MessageLookupByLibrary.simpleMessage("アプリによるVPNバイパスを許可"),
    "allowLan": MessageLookupByLibrary.simpleMessage("LANプロキシ"),
    "allowedIps": MessageLookupByLibrary.simpleMessage("許可する IP"),
    "app": MessageLookupByLibrary.simpleMessage("アプリ"),
    "appAccessControl": MessageLookupByLibrary.simpleMessage("アプリアクセス制御"),
    "appIconDesign": MessageLookupByLibrary.simpleMessage("アプリアイコンのデザイン"),
    "appProxiesEmpty": MessageLookupByLibrary.simpleMessage("ローカルプロキシがありません"),
    "appendSystemDns": MessageLookupByLibrary.simpleMessage("システムDNSを追加"),
    "authentication": MessageLookupByLibrary.simpleMessage("認証"),
    "authenticationDesc": MessageLookupByLibrary.simpleMessage(
      "認証を有効にすると、ローカルプロキシポートの利用にユーザー名とパスワードが必要になります。",
    ),
    "authenticationSystemProxyDesc": MessageLookupByLibrary.simpleMessage(
      "認証が有効な間、システムプロキシは適用されません。",
    ),
    "authorize": MessageLookupByLibrary.simpleMessage("許可"),
    "authorized": MessageLookupByLibrary.simpleMessage("許可済み"),
    "auto": MessageLookupByLibrary.simpleMessage("自動"),
    "autoCheckUpdate": MessageLookupByLibrary.simpleMessage("更新の自動チェック"),
    "autoCloseConnections": MessageLookupByLibrary.simpleMessage("接続を自動的に閉じる"),
    "autoCloseConnectionsDesc": MessageLookupByLibrary.simpleMessage(
      "プロキシを切り替えると、既存の接続を自動的に閉じます。",
    ),
    "autoLaunch": MessageLookupByLibrary.simpleMessage("自動起動"),
    "autoPollInterval": MessageLookupByLibrary.simpleMessage("自動ポーリング間隔"),
    "autoPollIntervalInvalid": MessageLookupByLibrary.simpleMessage(
      "30〜2592000 の正の整数を入力してください",
    ),
    "autoRoute": MessageLookupByLibrary.simpleMessage("自動ルーティング"),
    "autoRun": MessageLookupByLibrary.simpleMessage("自動実行"),
    "autoRunDesc": MessageLookupByLibrary.simpleMessage(
      "自動実行はアプリを開いたときにプロキシを開始します。",
    ),
    "autoSetSystemDns": MessageLookupByLibrary.simpleMessage("システムDNSを自動設定"),
    "autoUpdate": MessageLookupByLibrary.simpleMessage("自動更新"),
    "autoUpdateInterval": MessageLookupByLibrary.simpleMessage("自動更新間隔（分）"),
    "back": MessageLookupByLibrary.simpleMessage("戻る"),
    "backup": MessageLookupByLibrary.simpleMessage("バックアップ"),
    "backupAndRestore": MessageLookupByLibrary.simpleMessage("バックアップと復元"),
    "backupAndRestoreDesc": MessageLookupByLibrary.simpleMessage(
      "WebDAVまたはファイルでデータを同期します",
    ),
    "backupFromNewerVersion": MessageLookupByLibrary.simpleMessage(
      "このバックアップは新しいバージョンのアプリで作成されています。アプリを更新してから復元してください",
    ),
    "backupSuccess": MessageLookupByLibrary.simpleMessage("バックアップが完了しました"),
    "basicInfo": MessageLookupByLibrary.simpleMessage("基本情報"),
    "basicStrategy": MessageLookupByLibrary.simpleMessage("基本ポリシー"),
    "batchAdd": MessageLookupByLibrary.simpleMessage("一括追加"),
    "batchImport": MessageLookupByLibrary.simpleMessage("一括インポート"),
    "batchLinkInputTip": MessageLookupByLibrary.simpleMessage(
      "1行に1つのリンクを入力してください",
    ),
    "batchListInputTip": MessageLookupByLibrary.simpleMessage(
      "1行に1項目、またはカンマ区切りで入力してください",
    ),
    "batchMapInputTip": MessageLookupByLibrary.simpleMessage(
      "1行に1件、キーと値はスペースで区切ってください",
    ),
    "batchPreviewTip": m10,
    "batchUrlInputTip": MessageLookupByLibrary.simpleMessage(
      "1行に1つのURLを入力してください",
    ),
    "batteryOptimizationDesc": MessageLookupByLibrary.simpleMessage(
      "電池の最適化を無視すると、アプリがバックグラウンドで動作し続けます。",
    ),
    "bind": MessageLookupByLibrary.simpleMessage("連携"),
    "blacklistMode": MessageLookupByLibrary.simpleMessage("ブラックリストモード"),
    "blockConnection": MessageLookupByLibrary.simpleMessage("接続をブロック"),
    "bypassDomain": MessageLookupByLibrary.simpleMessage("除外ドメイン"),
    "bypassDomainDesc": MessageLookupByLibrary.simpleMessage(
      "除外ドメインはシステムプロキシが有効な場合のみ適用されます。",
    ),
    "bypassPrivateRoute": MessageLookupByLibrary.simpleMessage(
      "プライベートアドレスをバイパス",
    ),
    "bypassPrivateRouteDesc": MessageLookupByLibrary.simpleMessage(
      "プライベートアドレスをバイパスすると、LAN・ループバック・マルチキャストのアドレスは TUN を通りません。",
    ),
    "cache": MessageLookupByLibrary.simpleMessage("キャッシュ"),
    "cacheAlgorithm": MessageLookupByLibrary.simpleMessage("キャッシュアルゴリズム"),
    "cacheCorrupt": MessageLookupByLibrary.simpleMessage(
      "キャッシュが破損しています。クリアしますか？",
    ),
    "cacheMaxSize": MessageLookupByLibrary.simpleMessage("キャッシュサイズ"),
    "cameraPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "QRコードをスキャンするには、システム設定でカメラへのアクセスを許可するか、アルバムからQRコード画像を選択してください。",
    ),
    "cameraPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "カメラの権限が必要です",
    ),
    "cameraUnavailable": MessageLookupByLibrary.simpleMessage("カメラを使用できません"),
    "cancel": MessageLookupByLibrary.simpleMessage("キャンセル"),
    "cancelSelectAll": MessageLookupByLibrary.simpleMessage("すべて選択解除"),
    "cannotSave": MessageLookupByLibrary.simpleMessage("保存できません"),
    "changeProxyFailedTip": MessageLookupByLibrary.simpleMessage(
      "プロキシの切り替えに失敗したため、前回の選択に戻しました",
    ),
    "changelogBreaking": MessageLookupByLibrary.simpleMessage("破壊的変更"),
    "changelogFeatures": MessageLookupByLibrary.simpleMessage("新機能"),
    "changelogFixes": MessageLookupByLibrary.simpleMessage("不具合修正"),
    "changelogPerformance": MessageLookupByLibrary.simpleMessage("パフォーマンス"),
    "changelogReverts": MessageLookupByLibrary.simpleMessage("取り消し"),
    "checkCertificate": MessageLookupByLibrary.simpleMessage("TLS証明書を検証"),
    "checkCertificateDesc": MessageLookupByLibrary.simpleMessage(
      "TLS 証明書の検証を無効にすると、サブスクリプションとバックアップが中間者攻撃にさらされます。",
    ),
    "checkUpdate": MessageLookupByLibrary.simpleMessage("更新を確認"),
    "checkUpdateError": MessageLookupByLibrary.simpleMessage("すでに最新バージョンです"),
    "cipher": MessageLookupByLibrary.simpleMessage("暗号方式"),
    "clearData": MessageLookupByLibrary.simpleMessage("データを消去"),
    "clearDataAndExitTip": MessageLookupByLibrary.simpleMessage(
      "すべてのプロファイル、設定、ローカルデータを削除してアプリを終了します。もう一度開くと最初から始められます。",
    ),
    "clearDataFailed": m11,
    "clearSearch": MessageLookupByLibrary.simpleMessage("検索をクリア"),
    "clientFingerprint": MessageLookupByLibrary.simpleMessage(
      "クライアントフィンガープリント",
    ),
    "clipboardExport": MessageLookupByLibrary.simpleMessage("クリップボードへエクスポート"),
    "clipboardImport": MessageLookupByLibrary.simpleMessage("クリップボードからインポート"),
    "clipboardWriteFailed": MessageLookupByLibrary.simpleMessage(
      "クリップボードにコピーできませんでした。選択範囲が大きすぎる可能性があります",
    ),
    "close": MessageLookupByLibrary.simpleMessage("閉じる"),
    "closeConnections": MessageLookupByLibrary.simpleMessage("接続を閉じる"),
    "color": MessageLookupByLibrary.simpleMessage("カラー"),
    "colorSchemes": MessageLookupByLibrary.simpleMessage("カラースキーム"),
    "columns": MessageLookupByLibrary.simpleMessage("列数"),
    "compatible": MessageLookupByLibrary.simpleMessage("互換モード"),
    "concordCongestionControllerDesc": MessageLookupByLibrary.simpleMessage(
      "concord は内蔵の Rust TCP/IP スタックを使用します（cubic、reno、bbr に対応。bbr3 は cubic にフォールバックします）。",
    ),
    "concordPathHomeUnavailableTip": m12,
    "concordPathOutsideHomeTip": m13,
    "concordPathPermissionDeniedTip": m14,
    "concordPathSymlinkTip": m15,
    "concordTunNotice": MessageLookupByLibrary.simpleMessage(
      "concord は内蔵のネイティブ Rust スタックを使用するため、スタック選択は非表示になります。DNS ハイジャックやルーティング設定は有効です。",
    ),
    "confirm": MessageLookupByLibrary.simpleMessage("OK"),
    "confirmClearAllData": MessageLookupByLibrary.simpleMessage(
      "すべてのデータを消去してもよろしいですか？",
    ),
    "confirmDeleteProxyGroup": MessageLookupByLibrary.simpleMessage(
      "このプロキシグループを削除してもよろしいですか？",
    ),
    "confirmExitWindow": MessageLookupByLibrary.simpleMessage(
      "現在のウィンドウを閉じてもよろしいですか？",
    ),
    "confirmForceCrashCore": MessageLookupByLibrary.simpleMessage(
      "コアを強制クラッシュさせてもよろしいですか？",
    ),
    "congestionControl": MessageLookupByLibrary.simpleMessage("輻輳制御"),
    "congestionController": MessageLookupByLibrary.simpleMessage("TCP 輻輳制御"),
    "congestionControllerDesc": MessageLookupByLibrary.simpleMessage(
      "TCP 輻輳制御は mips スタック使用時のみ有効です。",
    ),
    "connected": MessageLookupByLibrary.simpleMessage("接続済み"),
    "connecting": MessageLookupByLibrary.simpleMessage("接続中…"),
    "connection": MessageLookupByLibrary.simpleMessage("接続"),
    "connections": MessageLookupByLibrary.simpleMessage("接続"),
    "connectivity": MessageLookupByLibrary.simpleMessage("接続状態："),
    "content": MessageLookupByLibrary.simpleMessage("内容"),
    "contentNotEmpty": MessageLookupByLibrary.simpleMessage("内容は空にできません"),
    "contentScheme": MessageLookupByLibrary.simpleMessage("コンテンツ"),
    "controlGlobalAddedRules": MessageLookupByLibrary.simpleMessage(
      "グローバル追加ルールを管理",
    ),
    "copy": MessageLookupByLibrary.simpleMessage("コピー"),
    "copyEnvVar": MessageLookupByLibrary.simpleMessage("環境変数をコピー"),
    "copyLink": MessageLookupByLibrary.simpleMessage("リンクをコピー"),
    "copySuccess": MessageLookupByLibrary.simpleMessage("コピーしました"),
    "core": MessageLookupByLibrary.simpleMessage("コア"),
    "coreBlockedByPolicyTip": m16,
    "coreBlockedBySmartAppControlTip": MessageLookupByLibrary.simpleMessage(
      "Windows のスマート アプリ コントロールが、署名されていない FlClashCore.exe をブロックしました。Windows セキュリティ → アプリとブラウザーの制御 → スマート アプリ コントロールの設定で「オフ」を選び、FlClash を再起動してください。一度オフにすると、Windows を再インストールしない限り再度オンにはできません。",
    ),
    "coreStatus": MessageLookupByLibrary.simpleMessage("コアの状態"),
    "country": MessageLookupByLibrary.simpleMessage("地域"),
    "countryOrRegion": MessageLookupByLibrary.simpleMessage("国 / 地域"),
    "crashDetected": MessageLookupByLibrary.simpleMessage("クラッシュを検出しました"),
    "crashDetectedTip": m17,
    "crashTest": MessageLookupByLibrary.simpleMessage("クラッシュテスト"),
    "create": MessageLookupByLibrary.simpleMessage("作成"),
    "createProfileFromUrlTip": m18,
    "creationTime": MessageLookupByLibrary.simpleMessage("作成日時"),
    "custom": MessageLookupByLibrary.simpleMessage("カスタム"),
    "customIssueCoreRejected": m19,
    "customIssueDialerLoop": m20,
    "customIssueDuplicateName": m21,
    "customIssueEmptyName": MessageLookupByLibrary.simpleMessage("名前が空です"),
    "customIssueGroupLoop": m22,
    "customIssueInvalidEmptyFallback": m23,
    "customIssueInvalidFilter": m24,
    "customIssueMissingDialer": m25,
    "customIssueMissingProviders": m26,
    "customIssueMissingProxies": m27,
    "customIssueNoProxySource": MessageLookupByLibrary.simpleMessage(
      "プロキシもプロキシプロバイダーも選択されていないため、コアはこのグループを拒否します",
    ),
    "customIssueReservedName": m28,
    "customIssuesSummary": m29,
    "customProfile": MessageLookupByLibrary.simpleMessage("カスタム"),
    "customProfileDesc": MessageLookupByLibrary.simpleMessage(
      "アプリのプロキシと他のプロファイルからプロキシグループとルールを組み立てます",
    ),
    "customProfileResources": MessageLookupByLibrary.simpleMessage(
      "カスタムプロファイルのリソース",
    ),
    "customProfileResourcesDesc": MessageLookupByLibrary.simpleMessage(
      "プロキシ、ルールプロバイダー、フィルター、アイコンセット",
    ),
    "customUrl": MessageLookupByLibrary.simpleMessage("カスタムURL"),
    "cut": MessageLookupByLibrary.simpleMessage("切り取り"),
    "dark": MessageLookupByLibrary.simpleMessage("ダーク"),
    "dashboard": MessageLookupByLibrary.simpleMessage("ダッシュボード"),
    "databaseWriteFailedTip": MessageLookupByLibrary.simpleMessage(
      "変更の保存に失敗したため、元に戻しました",
    ),
    "daysAgo": m30,
    "daysAgoShort": m31,
    "defaultSelected": MessageLookupByLibrary.simpleMessage("デフォルトの選択"),
    "defaultText": MessageLookupByLibrary.simpleMessage("デフォルト"),
    "definitionNotMap": MessageLookupByLibrary.simpleMessage(
      "設定は name と type を含む YAML マッピングである必要があります",
    ),
    "delay": MessageLookupByLibrary.simpleMessage("遅延"),
    "delayFailed": MessageLookupByLibrary.simpleMessage("失敗"),
    "delayTest": MessageLookupByLibrary.simpleMessage("遅延テスト"),
    "delayTestButtonCompactDesc": MessageLookupByLibrary.simpleMessage(
      "オンにすると遅延テストのアイコンのみを表示し、オフにするとアイコンと文字を表示します。",
    ),
    "delete": MessageLookupByLibrary.simpleMessage("削除"),
    "deleteMultipTip": m32,
    "deleteTip": m33,
    "desc": MessageLookupByLibrary.simpleMessage(
      "ClashMetaベースのマルチプラットフォーム対応プロキシクライアント。シンプルで使いやすく、オープンソースで広告もありません。",
    ),
    "destination": MessageLookupByLibrary.simpleMessage("宛先"),
    "destinationGeoIP": MessageLookupByLibrary.simpleMessage("宛先GeoIP"),
    "destinationIPASN": MessageLookupByLibrary.simpleMessage("宛先IP ASN"),
    "details": m34,
    "detectionTip": MessageLookupByLibrary.simpleMessage(
      "サードパーティAPIに依存しているため、参考値です",
    ),
    "developerMode": MessageLookupByLibrary.simpleMessage("開発者モード"),
    "developerModeEnableTip": MessageLookupByLibrary.simpleMessage(
      "開発者モードが有効になりました。",
    ),
    "dialerProxy": MessageLookupByLibrary.simpleMessage("ダイヤラープロキシ"),
    "dialerProxyDesc": MessageLookupByLibrary.simpleMessage(
      "ダイヤラープロキシは NTP サーバーへの接続に使用するアウトバウンドです。",
    ),
    "dialerProxyLoopStopped": m35,
    "direct": MessageLookupByLibrary.simpleMessage("ダイレクト"),
    "directIpVersion": MessageLookupByLibrary.simpleMessage("直接接続トラフィック"),
    "directIpVersionDesc": MessageLookupByLibrary.simpleMessage(
      "元のプロファイルを変更せず、ルールとプロキシグループ内の直接接続に IP バージョン指定のアウトバウンドを適用します（手動・自動更新時も自動で再適用）。グローバル直接接続モード、プロキシサーバーの名前解決、DNS 上流クエリは対象外です。v4のみ/v6のみ はもう一方のスタックの直接接続を遮断します。",
    ),
    "directIpVersionIpv4Only": MessageLookupByLibrary.simpleMessage("v4のみ"),
    "directIpVersionIpv4Prefer": MessageLookupByLibrary.simpleMessage("v4優先"),
    "directIpVersionIpv6OffOnlyV6Hint": MessageLookupByLibrary.simpleMessage(
      "注意：トップレベルの IPv6 がオフのため、v6のみ では直接接続の名前解決に失敗します。",
    ),
    "directIpVersionIpv6OffPreferV6Hint": MessageLookupByLibrary.simpleMessage(
      "ヒント：トップレベルの IPv6 がオフのため、v6優先 はそのまま IPv4 にフォールバックします。",
    ),
    "directIpVersionIpv6Only": MessageLookupByLibrary.simpleMessage("v6のみ"),
    "directIpVersionIpv6Prefer": MessageLookupByLibrary.simpleMessage("v6優先"),
    "directIpVersionShort": MessageLookupByLibrary.simpleMessage("直接"),
    "disableIcmpForwarding": MessageLookupByLibrary.simpleMessage(
      "ICMP 転送を無効化",
    ),
    "disableIcmpForwardingDesc": MessageLookupByLibrary.simpleMessage(
      "ICMP 転送を無効にすると TUN が ping に直接応答するため、ping に実際の遅延が表示されなくなります。",
    ),
    "disableKeepAlive": MessageLookupByLibrary.simpleMessage("TCP キープアライブを無効化"),
    "disableUDP": MessageLookupByLibrary.simpleMessage("UDPを無効化"),
    "disabled": MessageLookupByLibrary.simpleMessage("無効"),
    "discardChanges": MessageLookupByLibrary.simpleMessage("変更を破棄しますか？"),
    "disclaimer": MessageLookupByLibrary.simpleMessage("免責事項"),
    "disclaimerAcceptContent": MessageLookupByLibrary.simpleMessage(
      "本ソフトウェアをインストール、複製または使用した時点で、本声明のすべての内容を読み、同意したものとみなされます。いずれかの条項に同意いただけない場合は、直ちに使用を中止し、本ソフトウェアをアンインストールしてください。",
    ),
    "disclaimerAcceptTitle": MessageLookupByLibrary.simpleMessage("声明への同意"),
    "disclaimerChangesContent": MessageLookupByLibrary.simpleMessage(
      "開発者はバージョンの更新に伴い本声明を変更することがあり、変更内容は新しいバージョンの公開とともに効力を生じます。更新後も本ソフトウェアを引き続き使用した場合、変更後の声明に同意したものとみなされます。",
    ),
    "disclaimerChangesTitle": MessageLookupByLibrary.simpleMessage("本声明の変更"),
    "disclaimerDesc": MessageLookupByLibrary.simpleMessage(
      "FlClash（以下「本ソフトウェア」）をご利用になる前に、本声明の内容をよくお読みになり、十分にご理解ください。「同意する」をタップすると、以下のすべての条項を読み、理解し、承諾したものとみなされます。同意いただけない場合は「終了」をタップし、本ソフトウェアの使用を中止してください。",
    ),
    "disclaimerLiabilityContent": MessageLookupByLibrary.simpleMessage(
      "適用法で認められる最大限の範囲において、開発者およびすべての貢献者は、本ソフトウェアの使用または使用不能に起因する直接的、間接的、偶発的、特別、懲罰的または結果的な損害（データの消失、機器の損傷、ネットワーク障害、業務の中断、逸失利益、およびそれに起因する法的紛争を含むがこれらに限らない）について、その可能性を知らされていた場合であっても、一切責任を負いません。",
    ),
    "disclaimerLiabilityTitle": MessageLookupByLibrary.simpleMessage("責任の制限"),
    "disclaimerLicenseContent": MessageLookupByLibrary.simpleMessage(
      "本ソフトウェアは GPL-3.0 ライセンスのもとでオープンソースとして公開されています。同ライセンスを遵守する限り、自由に使用、改変、再配布できますが、派生物も GPL-3.0 で公開し、原著作者の著作権表示を保持する必要があります。\n\n本ソフトウェアに含まれるサードパーティのコンポーネント（Clash.Meta コアを含む）は、それぞれのライセンスに従います。改変版や再配布版に起因する問題について、原著作者は責任を負いません。",
    ),
    "disclaimerLicenseTitle": MessageLookupByLibrary.simpleMessage(
      "オープンソースライセンス",
    ),
    "disclaimerNoServiceStatement": MessageLookupByLibrary.simpleMessage(
      "本ソフトウェア自体は、プロキシサーバー、ノード、サブスクリプション、ネットワーク接続サービスを一切提供しておらず、それらのサービス提供者と提携、代理、保証の関係はありません。",
    ),
    "disclaimerPrivacyContent": MessageLookupByLibrary.simpleMessage(
      "本ソフトウェアは、サブスクリプション URL、ノード情報、設定内容、閲覧したウェブサイト、接続記録、通信内容、ログを収集またはアップロードしません。これらのデータは端末内にのみ保存され、開発者がアクセスすることはできません。\n\n本ソフトウェアが外部ネットワークにアクセスするのは、プロファイル更新時に指定されたサブスクリプション URL へアクセスする場合や、アップデート確認時に GitHub へアクセスする場合など、該当する機能を使用したときのみです。\n\nすべてのプラットフォーム版（Android、Windows、macOS、Linux）には、統計やクラッシュレポートのサービスは一切組み込まれていません。",
    ),
    "disclaimerPrivacyTitle": MessageLookupByLibrary.simpleMessage(
      "データ収集とプライバシー",
    ),
    "disclaimerReadToEnd": MessageLookupByLibrary.simpleMessage("最後までお読みください"),
    "disclaimerResponsibilityContent": MessageLookupByLibrary.simpleMessage(
      "お住まいの国または地域で本ソフトウェアの使用が合法であることはご自身で確認する必要があり、本ソフトウェアを使用したすべての行為とその結果について、ご自身が単独で法的責任を負います。\n\nインポートするサブスクリプション、ノード、設定はご自身の判断で選択したものです。その出所の適法性、内容の安全性、サービスの安定性については、利用者と各提供者の間で解決してください。",
    ),
    "disclaimerResponsibilityTitle": MessageLookupByLibrary.simpleMessage(
      "利用者の責任",
    ),
    "disclaimerRestateHint": MessageLookupByLibrary.simpleMessage("上記の声明を入力"),
    "disclaimerRestateMismatch": MessageLookupByLibrary.simpleMessage(
      "声明の内容と一致しません",
    ),
    "disclaimerRestateTip": MessageLookupByLibrary.simpleMessage(
      "内容を理解したことを確認するため、以下の声明を下の入力欄に正確に入力してください：",
    ),
    "disclaimerRestateTitle": MessageLookupByLibrary.simpleMessage("声明の復唱"),
    "disclaimerSoftwareContent": MessageLookupByLibrary.simpleMessage(
      "本ソフトウェアは Clash.Meta（mihomo）コアをベースとしたオープンソースのネットワークプロキシクライアントであり、設定管理、ルールによる振り分け、トラフィック転送などのローカルツール機能のみを提供します。",
    ),
    "disclaimerSoftwareTitle": MessageLookupByLibrary.simpleMessage(
      "ソフトウェアの性質",
    ),
    "disclaimerThirdPartyContent": MessageLookupByLibrary.simpleMessage(
      "サブスクリプションリンク、設定ファイル、ルールセット、スクリプト、外部リソース、外部リンクはすべて第三者が提供するものであり、開発者はその適法性、正確性、安全性、可用性を審査または保証することはできず、また行いません。\n\nサードパーティのコンテンツの使用に起因する情報漏えい、財産上の損失、アカウント停止その他の損失は、利用者と第三者の間で解決するものとし、開発者は一切責任を負いません。",
    ),
    "disclaimerThirdPartyTitle": MessageLookupByLibrary.simpleMessage(
      "サードパーティのコンテンツ",
    ),
    "disclaimerUsageContent": MessageLookupByLibrary.simpleMessage(
      "本ソフトウェアは学習、交流、技術研究などの非商用目的でのみ使用できます。有償配布、抱き合わせ販売、商用サービスの一部としての利用、本ソフトウェアの名義での事業活動など、あらゆる商用目的での使用を固く禁じます。いかなる商業行為も本ソフトウェアおよび開発者とは一切関係ありません。\n\nお住まいの国または地域の法令に違反する目的での使用を固く禁じます。これには、法に基づくネットワークアクセス制限の回避、違法情報の拡散、サイバー攻撃、他者の権利の侵害などが含まれますが、これらに限りません。",
    ),
    "disclaimerUsageTitle": MessageLookupByLibrary.simpleMessage("使用の制限"),
    "disclaimerWarrantyContent": MessageLookupByLibrary.simpleMessage(
      "本ソフトウェアは「現状のまま」かつ「提供可能な範囲で」提供され、商品性、特定目的への適合性、非侵害、継続的な可用性、エラーやセキュリティ上の脆弱性がないことの保証を含め、明示または黙示を問わずいかなる保証も伴いません。\n\n開発者は、本ソフトウェアが利用者の要件を満たすこと、また中断やエラーなく動作することを保証しません。",
    ),
    "disclaimerWarrantyTitle": MessageLookupByLibrary.simpleMessage("無保証"),
    "disconnected": MessageLookupByLibrary.simpleMessage("切断済み"),
    "discoverNewVersion": MessageLookupByLibrary.simpleMessage(
      "新しいバージョンが見つかりました",
    ),
    "dnsHijacking": MessageLookupByLibrary.simpleMessage("DNSハイジャック"),
    "dnsHijackingDesc": MessageLookupByLibrary.simpleMessage(
      "オフにしても外部 IP の 53 番ポートへのクエリのみ横取りを停止し、TUN 自身の仮想 DNS は引き続きコアが処理します。",
    ),
    "dnsIpv6Desc": MessageLookupByLibrary.simpleMessage(
      "受信 DNS が AAAA / Fake-IP v6 を返すかどうかのみを制御します。コアの DIRECT 送信によるドメインの内部デュアルスタック IPv6 名前解決は防げません。",
    ),
    "dnsMode": MessageLookupByLibrary.simpleMessage("DNSモード"),
    "dnsOverrideDesc": MessageLookupByLibrary.simpleMessage(
      "ここで追加した項目は、すべての URL・ファイルプロファイルの DNS を上書きします。追加していない項目はプロファイル自身の設定のままです。カスタムプロファイルの DNS はその内容で設定します。",
    ),
    "docked": MessageLookupByLibrary.simpleMessage("固定"),
    "domain": MessageLookupByLibrary.simpleMessage("ドメイン"),
    "download": MessageLookupByLibrary.simpleMessage("ダウンロード"),
    "downloadBandwidth": MessageLookupByLibrary.simpleMessage("ダウンロード帯域幅"),
    "edit": MessageLookupByLibrary.simpleMessage("編集"),
    "editDashboardHint": MessageLookupByLibrary.simpleMessage(
      "カードをタップしてサイズ変更、ドラッグして並べ替え",
    ),
    "editGlobalRules": MessageLookupByLibrary.simpleMessage("グローバルルールを編集"),
    "editProxy": MessageLookupByLibrary.simpleMessage("プロキシを編集"),
    "editProxyGroup": MessageLookupByLibrary.simpleMessage("プロキシグループを編集"),
    "editRule": MessageLookupByLibrary.simpleMessage("ルールを編集"),
    "editSsid": MessageLookupByLibrary.simpleMessage("SSIDを編集"),
    "editorUnavailable": MessageLookupByLibrary.simpleMessage("エディターを利用できません"),
    "emptyFallback": MessageLookupByLibrary.simpleMessage("空グループのフォールバック"),
    "emptyTip": m36,
    "en": MessageLookupByLibrary.simpleMessage("英語"),
    "enabled": MessageLookupByLibrary.simpleMessage("有効"),
    "entries": MessageLookupByLibrary.simpleMessage(" 件"),
    "error": MessageLookupByLibrary.simpleMessage("エラー"),
    "errorDetails": MessageLookupByLibrary.simpleMessage("エラーの詳細"),
    "exclude": MessageLookupByLibrary.simpleMessage("最近のタスクから隠す"),
    "excludeFilter": MessageLookupByLibrary.simpleMessage("除外フィルター"),
    "excludeInterface": MessageLookupByLibrary.simpleMessage("除外インターフェース"),
    "excludeInterfaceDesc": MessageLookupByLibrary.simpleMessage(
      "除外インターフェースは Linux でのみ有効です。docker0 などから入る通信は TUN を通りません。",
    ),
    "excludeSsids": MessageLookupByLibrary.simpleMessage("除外SSID"),
    "excludeSsidsDesc": MessageLookupByLibrary.simpleMessage(
      "除外した SSID の Wi-Fi に接続すると、アプリの実行状態が自動的に切り替わります。",
    ),
    "existsTip": m37,
    "exit": MessageLookupByLibrary.simpleMessage("終了"),
    "exitFullScreen": MessageLookupByLibrary.simpleMessage("全画面表示を終了"),
    "exitNodes": MessageLookupByLibrary.simpleMessage("出口ノード"),
    "expand": MessageLookupByLibrary.simpleMessage("標準"),
    "expectedStatus": MessageLookupByLibrary.simpleMessage("期待するステータス"),
    "expireTime": MessageLookupByLibrary.simpleMessage("有効期限"),
    "exportFile": MessageLookupByLibrary.simpleMessage("ファイルをエクスポート"),
    "exportLogs": MessageLookupByLibrary.simpleMessage("ログをエクスポート"),
    "exportSuccess": MessageLookupByLibrary.simpleMessage("エクスポートが完了しました"),
    "expressiveScheme": MessageLookupByLibrary.simpleMessage("エクスプレッシブ"),
    "extend": MessageLookupByLibrary.simpleMessage("拡張"),
    "extendMode": MessageLookupByLibrary.simpleMessage("拡張モード"),
    "extendScript": MessageLookupByLibrary.simpleMessage("拡張スクリプト"),
    "externalController": MessageLookupByLibrary.simpleMessage("外部コントローラー"),
    "externalControllerDesc": MessageLookupByLibrary.simpleMessage(
      "外部コントローラーを有効にすると、ポート 9090 でコアを制御できます。",
    ),
    "externalControllerSecret": MessageLookupByLibrary.simpleMessage(
      "外部コントローラーのシークレット",
    ),
    "externalLink": MessageLookupByLibrary.simpleMessage("外部リンク"),
    "extraLarge": MessageLookupByLibrary.simpleMessage("特大"),
    "fade": MessageLookupByLibrary.simpleMessage("フェード"),
    "failedCount": m38,
    "failedItem": m39,
    "fakeipFilter": MessageLookupByLibrary.simpleMessage("Fake-IPフィルター"),
    "fakeipFilterMode": MessageLookupByLibrary.simpleMessage("Fake-IPフィルターモード"),
    "fakeipFilterModeDesc": MessageLookupByLibrary.simpleMessage(
      "Fake-IP フィルターモードでは、blacklist は一致を除外、whitelist は一致のみ、rule はルールで判定します。",
    ),
    "fakeipRange": MessageLookupByLibrary.simpleMessage("Fake-IP範囲"),
    "fakeipRange6": MessageLookupByLibrary.simpleMessage("Fake-IP範囲（IPv6）"),
    "fakeipTtl": MessageLookupByLibrary.simpleMessage("Fake-IP TTL"),
    "fallbackFilter": MessageLookupByLibrary.simpleMessage("フォールバックフィルター"),
    "fidelityScheme": MessageLookupByLibrary.simpleMessage("フィデリティ"),
    "file": MessageLookupByLibrary.simpleMessage("ファイル"),
    "fileDesc": MessageLookupByLibrary.simpleMessage("プロファイルファイルを直接アップロードします"),
    "fileIsUpdate": MessageLookupByLibrary.simpleMessage(
      "ファイルが変更されています。変更を保存しますか？",
    ),
    "filter": MessageLookupByLibrary.simpleMessage("フィルター"),
    "filters": MessageLookupByLibrary.simpleMessage("フィルター"),
    "finalConfig": MessageLookupByLibrary.simpleMessage("最終設定"),
    "findProcessMode": MessageLookupByLibrary.simpleMessage("プロセス検出"),
    "floating": MessageLookupByLibrary.simpleMessage("フローティング"),
    "followProfile": MessageLookupByLibrary.simpleMessage("プロファイルに従う"),
    "followSystem": MessageLookupByLibrary.simpleMessage("システムに従う"),
    "fontFamily": MessageLookupByLibrary.simpleMessage("フォント"),
    "fontSize": MessageLookupByLibrary.simpleMessage("サイズ"),
    "forceDnsMapping": MessageLookupByLibrary.simpleMessage("DNSマッピングを強制"),
    "forceDnsMappingDesc": MessageLookupByLibrary.simpleMessage(
      "DNS マッピングを強制すると、DNS マッピングでドメインを得た接続もスニッフィングします。",
    ),
    "forceDomain": MessageLookupByLibrary.simpleMessage("強制するドメイン"),
    "forceDomainDesc": MessageLookupByLibrary.simpleMessage(
      "強制するドメインもスニッフィングします。ドメインを持つその他の接続は対象外です。",
    ),
    "forceRestartCoreTip": MessageLookupByLibrary.simpleMessage(
      "コアを強制再起動してもよろしいですか？",
    ),
    "fruitSaladScheme": MessageLookupByLibrary.simpleMessage("フルーツサラダ"),
    "general": MessageLookupByLibrary.simpleMessage("一般"),
    "geoResources": MessageLookupByLibrary.simpleMessage("Geo"),
    "geoSkipped": m40,
    "geoUpdated": m41,
    "geodataLoader": MessageLookupByLibrary.simpleMessage("Geo低メモリモード"),
    "global": MessageLookupByLibrary.simpleMessage("グローバル"),
    "go": MessageLookupByLibrary.simpleMessage("開く"),
    "goDownload": MessageLookupByLibrary.simpleMessage("ダウンロードへ"),
    "goToConfigureAddedRules": MessageLookupByLibrary.simpleMessage(
      "追加ルール設定へ移動",
    ),
    "goToConfigureScript": MessageLookupByLibrary.simpleMessage("スクリプト設定へ移動"),
    "hasCacheChange": MessageLookupByLibrary.simpleMessage("変更をキャッシュしますか？"),
    "hashByInUser": MessageLookupByLibrary.simpleMessage("インバウンドユーザーでハッシュ"),
    "healthCheck": MessageLookupByLibrary.simpleMessage("ヘルスチェック"),
    "helperCorruptTip": MessageLookupByLibrary.simpleMessage(
      "Helper サービスが利用できないため、TUN モードを有効にできません。FlClash を再インストールしてください。",
    ),
    "hideFromList": MessageLookupByLibrary.simpleMessage("リストから隠す"),
    "hideIp": MessageLookupByLibrary.simpleMessage("IP を隠す"),
    "hidePassword": MessageLookupByLibrary.simpleMessage("パスワードを隠す"),
    "hideTimeoutProxies": MessageLookupByLibrary.simpleMessage(
      "タイムアウトしたプロキシを隠す",
    ),
    "hideTimeoutProxiesDesc": MessageLookupByLibrary.simpleMessage(
      "前回の遅延テストがタイムアウトしたプロキシを表示しない",
    ),
    "hopInterval": MessageLookupByLibrary.simpleMessage("ホップ間隔"),
    "host": MessageLookupByLibrary.simpleMessage("ホスト"),
    "hostname": MessageLookupByLibrary.simpleMessage("ホスト名"),
    "hotkeyConflictWith": m42,
    "hotkeyDesc": MessageLookupByLibrary.simpleMessage(
      "グローバルホットキーはウィンドウが非表示でも有効です。アクションをタップしてキーの組み合わせを記録します。",
    ),
    "hotkeyManagement": MessageLookupByLibrary.simpleMessage("ホットキー管理"),
    "hotkeyNeedsModifier": m43,
    "hotkeyNotSet": MessageLookupByLibrary.simpleMessage("未設定"),
    "hotkeyUnavailable": MessageLookupByLibrary.simpleMessage(
      "登録できませんでした。他のアプリが使用している可能性があります",
    ),
    "hours": MessageLookupByLibrary.simpleMessage("時間"),
    "hoursAgo": m44,
    "hoursAgoShort": m45,
    "hoursCount": m46,
    "icmpForwarding": MessageLookupByLibrary.simpleMessage("ICMP 転送"),
    "icon": MessageLookupByLibrary.simpleMessage("アイコン"),
    "iconRecords": MessageLookupByLibrary.simpleMessage("アイコン履歴"),
    "iconSets": MessageLookupByLibrary.simpleMessage("アイコンセット"),
    "iconSetsEmptyTip": MessageLookupByLibrary.simpleMessage(
      "アイコンセットはまだありません。「カスタムプロファイルのリソース → アイコンセット」で追加できます",
    ),
    "iconStyle": MessageLookupByLibrary.simpleMessage("アイコンスタイル"),
    "iconStyleFilled": MessageLookupByLibrary.simpleMessage("背景あり"),
    "iconStyleHidden": MessageLookupByLibrary.simpleMessage("非表示"),
    "iconStylePlain": MessageLookupByLibrary.simpleMessage("背景なし"),
    "iconUrl": MessageLookupByLibrary.simpleMessage("アイコンURL"),
    "ignoreBatteryOptimization": MessageLookupByLibrary.simpleMessage(
      "電池の最適化を無視",
    ),
    "import": MessageLookupByLibrary.simpleMessage("インポート"),
    "importConfigInvalid": MessageLookupByLibrary.simpleMessage(
      "このファイルはインポートできる設定ではありません",
    ),
    "importConfigReplaceTip": MessageLookupByLibrary.simpleMessage(
      "インポートすると、このプロファイルの現在のプロキシグループ、ルール、設定が置き換えられます",
    ),
    "importFile": MessageLookupByLibrary.simpleMessage("ファイルからインポート"),
    "importFromLink": MessageLookupByLibrary.simpleMessage("リンクからインポート"),
    "importUrl": MessageLookupByLibrary.simpleMessage("URLからインポート"),
    "inbound": MessageLookupByLibrary.simpleMessage("インバウンド"),
    "infiniteTime": MessageLookupByLibrary.simpleMessage("無期限"),
    "init": MessageLookupByLibrary.simpleMessage("初期化"),
    "initFailed": MessageLookupByLibrary.simpleMessage("起動に失敗しました"),
    "initFailedTip": MessageLookupByLibrary.simpleMessage(
      "FlClash の起動中にエラーが発生したため、続行できません。詳細をコピーして問題を報告できます。繰り返し発生する場合は、データを消去すると起動できるようになることがあります。",
    ),
    "inputProxyGroupName": MessageLookupByLibrary.simpleMessage(
      "プロキシグループ名を入力してください",
    ),
    "inputRuleContent": MessageLookupByLibrary.simpleMessage("ルールの内容を入力してください"),
    "installedAppsPermissionDeniedMessage":
        MessageLookupByLibrary.simpleMessage(
          "アプリ一覧の権限が拒否されたため、インストール済みアプリを取得できません。システム設定から手動で許可してください。",
        ),
    "installedAppsPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "このシステムでは、許可するまでインストール済みアプリの一覧が提供されません。許可すると、アプリごとのプロキシを設定できます。",
    ),
    "installedAppsPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "アプリ一覧の権限が必要です",
    ),
    "installedFonts": MessageLookupByLibrary.simpleMessage("インストール済みのフォント"),
    "intelligentSelected": MessageLookupByLibrary.simpleMessage("スマート選択"),
    "interfaceName": MessageLookupByLibrary.simpleMessage("インターフェース名"),
    "interfaceNameDesc": MessageLookupByLibrary.simpleMessage(
      "インターフェース名は、アウトバウンド接続に使用するネットワークインターフェースです。",
    ),
    "interfaceNameMode": MessageLookupByLibrary.simpleMessage(
      "アウトバウンドインターフェース",
    ),
    "interfaceNameModeClear": MessageLookupByLibrary.simpleMessage("クリア"),
    "interfaceNameModeCustom": MessageLookupByLibrary.simpleMessage("カスタム"),
    "interfaceNameModeFollow": MessageLookupByLibrary.simpleMessage("設定に従う"),
    "internet": MessageLookupByLibrary.simpleMessage("インターネット"),
    "interval": MessageLookupByLibrary.simpleMessage("間隔"),
    "intranetIP": MessageLookupByLibrary.simpleMessage("イントラネットIP"),
    "invalidBackupFile": MessageLookupByLibrary.simpleMessage("無効なバックアップファイル"),
    "invalidCidrContent": MessageLookupByLibrary.simpleMessage(
      "192.168.0.0/16 のような CIDR 形式の IP 範囲を入力してください",
    ),
    "invalidDscpContent": MessageLookupByLibrary.simpleMessage(
      "DSCP マークは 63 を超えられません",
    ),
    "invalidHostContent": MessageLookupByLibrary.simpleMessage(
      "ドメインまたは IP アドレスを入力してください",
    ),
    "invalidIconSet": MessageLookupByLibrary.simpleMessage("有効なアイコンセットではありません"),
    "invalidLinkTip": MessageLookupByLibrary.simpleMessage(
      "サブスクリプションリンクまたはプロキシの共有リンクではありません",
    ),
    "invalidListenContent": MessageLookupByLibrary.simpleMessage(
      "0.0.0.0:1053 のようなアドレスとポートを入力してください",
    ),
    "invalidNetworkContent": MessageLookupByLibrary.simpleMessage(
      "tcp または udp のみ対応しています",
    ),
    "invalidPolicy": m47,
    "invalidPortRangeContent": MessageLookupByLibrary.simpleMessage(
      "443 や 8000-9000 のようなポートまたは範囲を入力してください",
    ),
    "invalidProfileQrcode": MessageLookupByLibrary.simpleMessage(
      "このQRコードにはプロファイルのリンクが含まれていません",
    ),
    "invalidProxy": m48,
    "invalidProxyProvider": m49,
    "invalidRangeContent": MessageLookupByLibrary.simpleMessage(
      "80 や 8000-9000 のような数値または範囲を / 区切りで入力してください",
    ),
    "invalidRuleSet": m50,
    "invalidSubRule": m51,
    "ipAddress": MessageLookupByLibrary.simpleMessage("IP アドレス"),
    "ipAsn": MessageLookupByLibrary.simpleMessage("ASN"),
    "ipFlagAbuser": MessageLookupByLibrary.simpleMessage("不正利用の履歴"),
    "ipFlagProxy": MessageLookupByLibrary.simpleMessage("プロキシ"),
    "ipFlagTor": MessageLookupByLibrary.simpleMessage("Tor"),
    "ipFlagVpn": MessageLookupByLibrary.simpleMessage("VPN"),
    "ipFlags": MessageLookupByLibrary.simpleMessage("検出"),
    "ipOrganization": MessageLookupByLibrary.simpleMessage("組織"),
    "ipPrivacyProtection": MessageLookupByLibrary.simpleMessage("IP 表示を保護"),
    "ipQualityFailed": MessageLookupByLibrary.simpleMessage(
      "IP タイプを判定できませんでした",
    ),
    "ipQualityGood": MessageLookupByLibrary.simpleMessage("良好"),
    "ipQualityLevel": MessageLookupByLibrary.simpleMessage("レベル"),
    "ipQualityNormal": MessageLookupByLibrary.simpleMessage("普通"),
    "ipQualityRetry": MessageLookupByLibrary.simpleMessage("再確認"),
    "ipQualityRisky": MessageLookupByLibrary.simpleMessage("リスクあり"),
    "ipQualitySource": MessageLookupByLibrary.simpleMessage("採用したソース"),
    "ipQualitySources": MessageLookupByLibrary.simpleMessage("各ソース"),
    "ipRisk": MessageLookupByLibrary.simpleMessage("IP リスク"),
    "ipRiskAlert": MessageLookupByLibrary.simpleMessage("IP リスク通知"),
    "ipRiskAnonymousVpn": MessageLookupByLibrary.simpleMessage("匿名 VPN"),
    "ipRiskBlacklist": MessageLookupByLibrary.simpleMessage("ブラックリストフラグ"),
    "ipRiskDataSource": MessageLookupByLibrary.simpleMessage("データソース"),
    "ipRiskDatacenter": MessageLookupByLibrary.simpleMessage("データセンター"),
    "ipRiskDisabled": MessageLookupByLibrary.simpleMessage("IP リスク通知は無効です"),
    "ipRiskHigh": MessageLookupByLibrary.simpleMessage("高"),
    "ipRiskHint": MessageLookupByLibrary.simpleMessage("パブリック IP を入力してリスクを確認"),
    "ipRiskHomeBroadband": MessageLookupByLibrary.simpleMessage("優良ネイティブ IP"),
    "ipRiskHostingOrProxy": MessageLookupByLibrary.simpleMessage(
      "ホスティング / プロキシ",
    ),
    "ipRiskHostname": MessageLookupByLibrary.simpleMessage("ホスト名"),
    "ipRiskInvalid": MessageLookupByLibrary.simpleMessage(
      "有効なパブリック IP アドレスを入力してください",
    ),
    "ipRiskLow": MessageLookupByLibrary.simpleMessage("低"),
    "ipRiskMedium": MessageLookupByLibrary.simpleMessage("中"),
    "ipRiskNoteAmount": MessageLookupByLibrary.simpleMessage("トラフィックリスク水準"),
    "ipRiskNoteAmountHigh": MessageLookupByLibrary.simpleMessage("高"),
    "ipRiskNoteAmountIsp": MessageLookupByLibrary.simpleMessage(
      "ネットワーク全体リスク水準",
    ),
    "ipRiskNoteAmountLow": MessageLookupByLibrary.simpleMessage("低"),
    "ipRiskNoteAmountMedium": MessageLookupByLibrary.simpleMessage("中"),
    "ipRiskNoteCommercialServer": MessageLookupByLibrary.simpleMessage(
      "商用サーバー",
    ),
    "ipRiskNoteConnection": MessageLookupByLibrary.simpleMessage("接続タイプ"),
    "ipRiskNoteDirect": m52,
    "ipRiskNoteFootnote": MessageLookupByLibrary.simpleMessage(
      "データは Scamalytics による参考情報です。",
    ),
    "ipRiskNoteGeneric": MessageLookupByLibrary.simpleMessage(
      "所属ネットワーク、データセンター属性、プロキシ判定、ブラックリスト一致から評価しています。",
    ),
    "ipRiskNoteIndirect": m53,
    "ipRiskNoteOwner": MessageLookupByLibrary.simpleMessage("IP 所有者"),
    "ipRiskNoteProxying": MessageLookupByLibrary.simpleMessage(
      "この種別の接続は第三者の通信を転送または中継する可能性があります。",
    ),
    "ipRiskNoteShare": MessageLookupByLibrary.simpleMessage("プロキシ / 異常比率"),
    "ipRiskNoteShareAlmostAll": MessageLookupByLibrary.simpleMessage("ほぼすべて"),
    "ipRiskNoteShareLittle": MessageLookupByLibrary.simpleMessage("ごく一部"),
    "ipRiskNoteShareSome": MessageLookupByLibrary.simpleMessage("一部"),
    "ipRiskNoteTitle": MessageLookupByLibrary.simpleMessage("スコア根拠"),
    "ipRiskNoteWarningHigh": MessageLookupByLibrary.simpleMessage(
      "この IP には高い不正・悪用リスクがあります。",
    ),
    "ipRiskNoteWarningVeryHigh": MessageLookupByLibrary.simpleMessage(
      "この IP には非常に高い不正・悪用リスクがあります。",
    ),
    "ipRiskProxyTypes": MessageLookupByLibrary.simpleMessage("プロキシ種別"),
    "ipRiskPublicProxy": MessageLookupByLibrary.simpleMessage("公開プロキシ"),
    "ipRiskResidentialProxy": MessageLookupByLibrary.simpleMessage(
      "レジデンシャルプロキシ",
    ),
    "ipRiskScore": MessageLookupByLibrary.simpleMessage("不正スコア"),
    "ipRiskSearchRobot": MessageLookupByLibrary.simpleMessage("検索エンジンロボット"),
    "ipRiskServer": MessageLookupByLibrary.simpleMessage("サーバー"),
    "ipRiskTorExit": MessageLookupByLibrary.simpleMessage("Tor 出口ノード"),
    "ipRiskUnavailable": MessageLookupByLibrary.simpleMessage(
      "IP リスク情報を取得できません",
    ),
    "ipRiskVeryHigh": MessageLookupByLibrary.simpleMessage("非常に高い"),
    "ipRiskWebProxy": MessageLookupByLibrary.simpleMessage("Web プロキシ"),
    "ipSourceIpMismatch": MessageLookupByLibrary.simpleMessage(
      "アウトバウンド IP が不一致",
    ),
    "ipSourceNoType": MessageLookupByLibrary.simpleMessage("判定不可"),
    "ipSourceRateLimited": MessageLookupByLibrary.simpleMessage("レート制限"),
    "ipType": MessageLookupByLibrary.simpleMessage("タイプ"),
    "ipTypeBusiness": MessageLookupByLibrary.simpleMessage("ビジネス"),
    "ipTypeHosting": MessageLookupByLibrary.simpleMessage("データセンター"),
    "ipTypeMobile": MessageLookupByLibrary.simpleMessage("モバイル回線"),
    "ipTypeResidential": MessageLookupByLibrary.simpleMessage("住宅"),
    "ipVersion": MessageLookupByLibrary.simpleMessage("IP バージョン"),
    "ipv6Desc": MessageLookupByLibrary.simpleMessage(
      "コア自身の IPv6 名前解決と制御を管理します。オフにすると DNS-V6 も強制的に無効になりますが、DNS をバイパスする IPv6 リテラル通信は直接接続される場合があります。",
    ),
    "ipv6InboundDesc": MessageLookupByLibrary.simpleMessage(
      "IPv6 を有効にすると、VPN で IPv6 インバウンドを許可します。",
    ),
    "ipv6Timeout": MessageLookupByLibrary.simpleMessage("IPv6タイムアウト（ms）"),
    "isp": MessageLookupByLibrary.simpleMessage("ISP"),
    "itemsCount": m54,
    "ja": MessageLookupByLibrary.simpleMessage("日本語"),
    "justNow": MessageLookupByLibrary.simpleMessage("たった今"),
    "keepAliveIdle": MessageLookupByLibrary.simpleMessage("TCP キープアライブ待機時間"),
    "keepAliveIntervalDesc": MessageLookupByLibrary.simpleMessage(
      "TCPキープアライブ間隔",
    ),
    "key": MessageLookupByLibrary.simpleMessage("キー"),
    "label": MessageLookupByLibrary.simpleMessage("ラベル"),
    "language": MessageLookupByLibrary.simpleMessage("言語"),
    "large": MessageLookupByLibrary.simpleMessage("大"),
    "lastUpdated": MessageLookupByLibrary.simpleMessage("最終更新"),
    "launchInterrupted": MessageLookupByLibrary.simpleMessage("起動が完了しませんでした"),
    "launchInterruptedTip": MessageLookupByLibrary.simpleMessage(
      "前回、アプリは起動中に予期せず終了しました。今回の自動セットアップはスキップしました。手動で起動して再試行できます。",
    ),
    "layout": MessageLookupByLibrary.simpleMessage("レイアウト"),
    "light": MessageLookupByLibrary.simpleMessage("ライト"),
    "lineIssueTip": m55,
    "lineWrap": MessageLookupByLibrary.simpleMessage("折り返し"),
    "link": MessageLookupByLibrary.simpleMessage("リンク"),
    "linkDesc": MessageLookupByLibrary.simpleMessage(
      "サブスクリプションリンクまたはプロキシの共有リンクからプロファイルを取得します",
    ),
    "list": MessageLookupByLibrary.simpleMessage("リスト"),
    "listen": MessageLookupByLibrary.simpleMessage("リッスン"),
    "listenRoutingMark": MessageLookupByLibrary.simpleMessage("リッスンのルーティングマーク"),
    "listenRoutingMarkDesc": MessageLookupByLibrary.simpleMessage(
      "リッスンのルーティングマークは Linux でのみ有効です。",
    ),
    "liveConnections": MessageLookupByLibrary.simpleMessage("リアルタイム接続"),
    "loading": MessageLookupByLibrary.simpleMessage("読み込み中…"),
    "local": MessageLookupByLibrary.simpleMessage("ローカル"),
    "localImage": MessageLookupByLibrary.simpleMessage("ローカル画像"),
    "localNetworkDeniedTip": MessageLookupByLibrary.simpleMessage(
      "ローカルネットワークの権限が拒否されたため gvisor スタックを使用します。LAN にはアクセスできません。",
    ),
    "localProfileNoUpdate": MessageLookupByLibrary.simpleMessage(
      "ローカル設定（更新なし）",
    ),
    "localProxies": MessageLookupByLibrary.simpleMessage("ローカルプロキシ"),
    "locationPermission": MessageLookupByLibrary.simpleMessage("位置情報の権限"),
    "locationPermissionDeniedMessage": MessageLookupByLibrary.simpleMessage(
      "位置情報の権限が拒否されたため、現在の Wi-Fi 名を取得できません。システム設定で位置情報の権限を手動で有効にしてください。",
    ),
    "locationPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "システムの要件により、Wi-Fi 名の取得には位置情報の権限が必要です。Android では「常に許可」を選択してください。そうしないと、アプリがバックグラウンドにあるときに Wi-Fi 名を取得できません。",
    ),
    "locationPermissionGuide": m56,
    "locationPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "位置情報の権限が必要です",
    ),
    "log": MessageLookupByLibrary.simpleMessage("ログ"),
    "logLevel": MessageLookupByLibrary.simpleMessage("ログレベル"),
    "logcat": MessageLookupByLibrary.simpleMessage("ログキャプチャ"),
    "logcatDesc": MessageLookupByLibrary.simpleMessage(
      "ログキャプチャを無効にすると、ログの入り口が非表示になります。",
    ),
    "logs": MessageLookupByLibrary.simpleMessage("ログ"),
    "logsAndDiagnostics": MessageLookupByLibrary.simpleMessage("ログと診断"),
    "logsTest": MessageLookupByLibrary.simpleMessage("ログテスト"),
    "loopback": MessageLookupByLibrary.simpleMessage("UWP ループバック解除"),
    "loose": MessageLookupByLibrary.simpleMessage("ゆったり"),
    "mainLink": MessageLookupByLibrary.simpleMessage("メインリンク"),
    "mainProfile": MessageLookupByLibrary.simpleMessage("メインプロファイル"),
    "manualRefreshIp": MessageLookupByLibrary.simpleMessage("IP を再取得"),
    "matchSourceIp": MessageLookupByLibrary.simpleMessage("送信元IPにマッチ"),
    "matchTarget": MessageLookupByLibrary.simpleMessage("MATCH-TARGET"),
    "maxFailedTimes": MessageLookupByLibrary.simpleMessage("最大失敗回数"),
    "maxLengthTip": m57,
    "maximize": MessageLookupByLibrary.simpleMessage("最大化"),
    "memoryAppResident": MessageLookupByLibrary.simpleMessage("常駐メモリ"),
    "memoryAppShared": MessageLookupByLibrary.simpleMessage("アプリと共有"),
    "memoryCoreHeapIdle": MessageLookupByLibrary.simpleMessage("未使用のヒープ"),
    "memoryCoreHeapInuse": MessageLookupByLibrary.simpleMessage("使用中のヒープ"),
    "memoryCoreNotRunning": MessageLookupByLibrary.simpleMessage(
      "コアは実行されていません",
    ),
    "memoryCoreRuntime": MessageLookupByLibrary.simpleMessage("ランタイムのオーバーヘッド"),
    "memoryCoreStack": MessageLookupByLibrary.simpleMessage("ゴルーチンスタック"),
    "memoryEstimateDesc": MessageLookupByLibrary.simpleMessage(
      "プロセスの常駐メモリからの推定値で、システムの表示とは異なる場合があります。",
    ),
    "memoryEstimateSharedDesc": MessageLookupByLibrary.simpleMessage(
      "コアはアプリと同じプロセスで動作します。コア分はランタイム統計から推定し、残りはアプリと共有メモリとして計上します。",
    ),
    "memoryInfo": MessageLookupByLibrary.simpleMessage("メモリ情報"),
    "memoryReleased": MessageLookupByLibrary.simpleMessage("メモリを解放しました"),
    "memoryReleasedSize": m58,
    "messageTest": MessageLookupByLibrary.simpleMessage("メッセージテスト"),
    "messageTestTip": MessageLookupByLibrary.simpleMessage("これはメッセージです。"),
    "min": MessageLookupByLibrary.simpleMessage("最小"),
    "minimize": MessageLookupByLibrary.simpleMessage("最小化"),
    "minimizeOnExit": MessageLookupByLibrary.simpleMessage("終了時に最小化"),
    "minutesAgo": m59,
    "minutesAgoShort": m60,
    "mixedPort": MessageLookupByLibrary.simpleMessage("Mixedポート"),
    "mode": MessageLookupByLibrary.simpleMessage("モード"),
    "monochromeScheme": MessageLookupByLibrary.simpleMessage("モノクローム"),
    "monthsAgo": m61,
    "monthsAgoShort": m62,
    "more": MessageLookupByLibrary.simpleMessage("その他"),
    "moreIpInfo": MessageLookupByLibrary.simpleMessage("IP の詳細情報"),
    "mtu": MessageLookupByLibrary.simpleMessage("MTU"),
    "name": MessageLookupByLibrary.simpleMessage("名前"),
    "navigationBarStyle": MessageLookupByLibrary.simpleMessage("ボトムバー"),
    "network": MessageLookupByLibrary.simpleMessage("ネットワーク"),
    "networkAccessDeniedError": m63,
    "networkBadResponseError": m64,
    "networkCancelledError": MessageLookupByLibrary.simpleMessage(
      "リクエストはキャンセルされました",
    ),
    "networkConnectionError": MessageLookupByLibrary.simpleMessage(
      "サーバーに接続できませんでした。ネットワーク接続またはプロキシ設定を確認してください",
    ),
    "networkDetection": MessageLookupByLibrary.simpleMessage("ネットワーク検出"),
    "networkErrorRetryLater": MessageLookupByLibrary.simpleMessage(
      "ネットワークエラーが発生しました。後でお試しください",
    ),
    "networkHostLookupError": MessageLookupByLibrary.simpleMessage(
      "サーバーのアドレスを解決できませんでした。URL が正しいこと、DNS が使えることを確認してください",
    ),
    "networkInterface": MessageLookupByLibrary.simpleMessage("ネットワークインターフェース"),
    "networkInterfaceUnavailable": MessageLookupByLibrary.simpleMessage("利用不可"),
    "networkName": MessageLookupByLibrary.simpleMessage("ネットワーク名"),
    "networkNotFoundError": m65,
    "networkRateLimitedError": MessageLookupByLibrary.simpleMessage(
      "リクエストが多すぎます（HTTP 429）。しばらく待ってから再試行してください",
    ),
    "networkRequestFailed": m66,
    "networkSecret": MessageLookupByLibrary.simpleMessage("ネットワークシークレット"),
    "networkServerError": m67,
    "networkSpeed": MessageLookupByLibrary.simpleMessage("ネットワーク速度"),
    "networkTimeoutError": MessageLookupByLibrary.simpleMessage(
      "リクエストがタイムアウトしました。ネットワークまたはプロキシを確認してから再試行してください",
    ),
    "networkTlsError": MessageLookupByLibrary.simpleMessage(
      "安全な接続に失敗しました。サーバー証明書が無効か、接続が傍受されている可能性があります",
    ),
    "networkType": MessageLookupByLibrary.simpleMessage("ネットワーク種別"),
    "neutralScheme": MessageLookupByLibrary.simpleMessage("ニュートラル"),
    "nextMatch": MessageLookupByLibrary.simpleMessage("次の一致"),
    "no": MessageLookupByLibrary.simpleMessage("いいえ"),
    "noData": MessageLookupByLibrary.simpleMessage("データがありません"),
    "noInfo": MessageLookupByLibrary.simpleMessage("情報がありません"),
    "noLongerRemind": MessageLookupByLibrary.simpleMessage("今後表示しない"),
    "noNetwork": MessageLookupByLibrary.simpleMessage("ネットワークがありません"),
    "noNetworkApp": MessageLookupByLibrary.simpleMessage("ネットワーク不使用アプリ"),
    "noRecords": MessageLookupByLibrary.simpleMessage("記録がありません"),
    "noResolve": MessageLookupByLibrary.simpleMessage("IPを解決しない"),
    "noResolveHostname": MessageLookupByLibrary.simpleMessage("ホスト名を解決しない"),
    "noSearchResults": MessageLookupByLibrary.simpleMessage("一致する結果はありません"),
    "nodes": MessageLookupByLibrary.simpleMessage("ノード"),
    "nonTextProviderFile": MessageLookupByLibrary.simpleMessage(
      "この外部リソースはテキストファイルではありません",
    ),
    "none": MessageLookupByLibrary.simpleMessage("なし"),
    "notSelectedTip": MessageLookupByLibrary.simpleMessage(
      "現在のプロキシグループは選択できません",
    ),
    "ntpInterval": MessageLookupByLibrary.simpleMessage("同期間隔（分）"),
    "ntpStatusDesc": MessageLookupByLibrary.simpleMessage(
      "NTP を有効にすると、システムクロックではなく NTP サーバーから時刻を取得します。",
    ),
    "nullProfileDesc": MessageLookupByLibrary.simpleMessage(
      "プロファイルを追加して始めましょう",
    ),
    "nullTip": m68,
    "numberRangeTip": m69,
    "numberTip": m70,
    "obfs": MessageLookupByLibrary.simpleMessage("難読化"),
    "obfsHost": MessageLookupByLibrary.simpleMessage("難読化ホスト"),
    "obfsMode": MessageLookupByLibrary.simpleMessage("難読化モード"),
    "obfsParam": MessageLookupByLibrary.simpleMessage("難読化パラメータ"),
    "obfsPassword": MessageLookupByLibrary.simpleMessage("難読化パスワード"),
    "onDemand": MessageLookupByLibrary.simpleMessage("オンデマンド"),
    "onDemandDesc": MessageLookupByLibrary.simpleMessage(
      "オンデマンドは、除外した Wi-Fi に接続している間プロキシを一時停止します。",
    ),
    "onlyStatisticsProxy": MessageLookupByLibrary.simpleMessage(
      "プロキシトラフィックのみ集計",
    ),
    "operatorOrAsn": MessageLookupByLibrary.simpleMessage("所属 / ASN"),
    "optional": MessageLookupByLibrary.simpleMessage("任意"),
    "options": MessageLookupByLibrary.simpleMessage("オプション"),
    "organizationDomain": MessageLookupByLibrary.simpleMessage("組織ドメイン"),
    "other": MessageLookupByLibrary.simpleMessage("その他"),
    "otherContributors": MessageLookupByLibrary.simpleMessage("その他の貢献者"),
    "outbound": MessageLookupByLibrary.simpleMessage("アウトバウンド"),
    "outboundIp": MessageLookupByLibrary.simpleMessage("アウトバウンド IP"),
    "outboundMode": MessageLookupByLibrary.simpleMessage("アウトバウンドモード"),
    "outboundMultiplex": MessageLookupByLibrary.simpleMessage("多重化"),
    "outboundOverrideCleared": m71,
    "outboundOverrideInvalidInt": m72,
    "outboundOverrideNoProfile": MessageLookupByLibrary.simpleMessage(
      "適用できるプロファイルがありません",
    ),
    "outboundOverrideRolledBack": MessageLookupByLibrary.simpleMessage(
      "アウトバウンド上書きの適用に失敗したため元に戻しました",
    ),
    "outboundOverrideSaved": m73,
    "outboundUdpOverTcp": MessageLookupByLibrary.simpleMessage("UDP over TCP"),
    "outboundUdpSupport": MessageLookupByLibrary.simpleMessage(
      "UDP サポート (udp: true)",
    ),
    "outboundUnset": MessageLookupByLibrary.simpleMessage("未設定"),
    "overrideConfig": MessageLookupByLibrary.simpleMessage("設定を上書き"),
    "overrideDestination": MessageLookupByLibrary.simpleMessage("宛先を上書き"),
    "overrideDestinationDesc": MessageLookupByLibrary.simpleMessage(
      "宛先を上書きすると、元のアドレスではなく検出したドメインに接続します。",
    ),
    "overrideEntries": MessageLookupByLibrary.simpleMessage("上書き項目"),
    "palette": MessageLookupByLibrary.simpleMessage("パレット"),
    "parsePureIp": MessageLookupByLibrary.simpleMessage("純粋なIPを解析"),
    "parsePureIpDesc": MessageLookupByLibrary.simpleMessage(
      "純粋な IP を解析すると、IP アドレスしかない接続をスニッフィングします。",
    ),
    "password": MessageLookupByLibrary.simpleMessage("パスワード"),
    "paste": MessageLookupByLibrary.simpleMessage("貼り付け"),
    "peers": MessageLookupByLibrary.simpleMessage("ピア"),
    "pickFromAlbum": MessageLookupByLibrary.simpleMessage("アルバムから選択"),
    "pinWindow": MessageLookupByLibrary.simpleMessage("最前面に固定"),
    "pleaseBindWebDAV": MessageLookupByLibrary.simpleMessage("WebDAVを連携してください"),
    "pleaseEnterScriptName": MessageLookupByLibrary.simpleMessage(
      "スクリプト名を入力してください",
    ),
    "pleaseUploadValidQrcode": MessageLookupByLibrary.simpleMessage(
      "有効なQRコードをアップロードしてください",
    ),
    "plugin": MessageLookupByLibrary.simpleMessage("プラグイン"),
    "pluginHost": MessageLookupByLibrary.simpleMessage("プラグインホスト"),
    "pluginMode": MessageLookupByLibrary.simpleMessage("プラグインモード"),
    "port": MessageLookupByLibrary.simpleMessage("ポート"),
    "portConflictTip": MessageLookupByLibrary.simpleMessage("別のポートを入力してください"),
    "portHopping": MessageLookupByLibrary.simpleMessage("ポートホッピング"),
    "portTip": m74,
    "ports": MessageLookupByLibrary.simpleMessage("ポート"),
    "preSharedKey": MessageLookupByLibrary.simpleMessage("事前共有鍵"),
    "prerequisites": MessageLookupByLibrary.simpleMessage("前提条件"),
    "pressKeyboard": MessageLookupByLibrary.simpleMessage("キーの組み合わせを押してください"),
    "preview": MessageLookupByLibrary.simpleMessage("プレビュー"),
    "previousMatch": MessageLookupByLibrary.simpleMessage("前の一致"),
    "privateIp": MessageLookupByLibrary.simpleMessage("プライベート IP"),
    "privateKey": MessageLookupByLibrary.simpleMessage("秘密鍵"),
    "privateKeyPassphrase": MessageLookupByLibrary.simpleMessage("秘密鍵のパスフレーズ"),
    "process": MessageLookupByLibrary.simpleMessage("プロセス"),
    "profile": MessageLookupByLibrary.simpleMessage("プロファイル"),
    "profileAutoUpdateIntervalInvalidValidationDesc":
        MessageLookupByLibrary.simpleMessage("有効な間隔を入力してください"),
    "profileAutoUpdateIntervalNullValidationDesc":
        MessageLookupByLibrary.simpleMessage("自動更新間隔を入力してください"),
    "profileGroup": MessageLookupByLibrary.simpleMessage("グループ"),
    "profileGroupAgeKeyTooltip": MessageLookupByLibrary.simpleMessage(
      "このリンクの age 秘密鍵を設定",
    ),
    "profileGroupDesc": MessageLookupByLibrary.simpleMessage(
      "複数のプロファイルを結合して個別に更新",
    ),
    "profileGroupFailed": MessageLookupByLibrary.simpleMessage("失敗"),
    "profileGroupMembersEmpty": MessageLookupByLibrary.simpleMessage(
      "メインプロファイルを選択してください",
    ),
    "profileGroupName": MessageLookupByLibrary.simpleMessage("グループ名"),
    "profileGroupNoOtherProfiles": MessageLookupByLibrary.simpleMessage(
      "利用可能なプロファイルがありません。先に追加してください。",
    ),
    "profileHasUpdate": MessageLookupByLibrary.simpleMessage(
      "プロファイルが変更されています。自動更新を無効にしますか？",
    ),
    "profileNameNullValidationDesc": MessageLookupByLibrary.simpleMessage(
      "プロファイル名を入力してください",
    ),
    "profileSettingsDesc": MessageLookupByLibrary.simpleMessage(
      "このプロファイルにのみ適用されます。追加していない項目はデフォルト値を使用します。",
    ),
    "profileUrlInvalidValidationDesc": MessageLookupByLibrary.simpleMessage(
      "有効なプロファイルURLを入力してください",
    ),
    "profileUrlNullValidationDesc": MessageLookupByLibrary.simpleMessage(
      "プロファイルのURLを入力してください",
    ),
    "profiles": MessageLookupByLibrary.simpleMessage("プロファイル"),
    "profilesSort": MessageLookupByLibrary.simpleMessage("プロファイルの並べ替え"),
    "project": MessageLookupByLibrary.simpleMessage("プロジェクト"),
    "protocol": MessageLookupByLibrary.simpleMessage("プロトコル"),
    "protocolParam": MessageLookupByLibrary.simpleMessage("プロトコルパラメータ"),
    "protocolParams": MessageLookupByLibrary.simpleMessage("パラメーター変更"),
    "protocolParamsAdd": MessageLookupByLibrary.simpleMessage("プロトコルを追加"),
    "protocolParamsAddTitle": MessageLookupByLibrary.simpleMessage(
      "変更するプロトコルを選択",
    ),
    "protocolParamsAddedBadge": MessageLookupByLibrary.simpleMessage("追加済み"),
    "protocolParamsAgeUnsupported": MessageLookupByLibrary.simpleMessage(
      "暗号化されたプロファイルは自動変更できません",
    ),
    "protocolParamsAllAdded": MessageLookupByLibrary.simpleMessage(
      "3 つのプロトコルはすべて追加済みです",
    ),
    "protocolParamsCardSummary": m75,
    "protocolParamsCustomUnsupported": MessageLookupByLibrary.simpleMessage(
      "カスタムプロファイルには非対応です",
    ),
    "protocolParamsDeleteConfirm": m76,
    "protocolParamsEmpty": MessageLookupByLibrary.simpleMessage(
      "このプロファイルにプロトコル設定はありません",
    ),
    "protocolParamsErrorInitialExceedsMax":
        MessageLookupByLibrary.simpleMessage("初期ウィンドウは最大ウィンドウ以下にしてください"),
    "protocolParamsErrorIntegerOnly": MessageLookupByLibrary.simpleMessage(
      "整数のみ入力できます",
    ),
    "protocolParamsErrorInvalidNumber": MessageLookupByLibrary.simpleMessage(
      "単位や記号を含めず数字のみ入力してください",
    ),
    "protocolParamsErrorNegative": MessageLookupByLibrary.simpleMessage(
      "負の値は使用できません",
    ),
    "protocolParamsErrorOutOfRange": m77,
    "protocolParamsErrorTooSmall": MessageLookupByLibrary.simpleMessage(
      "四捨五入で 0 になります（0 で未生成、または 0.05 以上を入力）",
    ),
    "protocolParamsFileMissing": MessageLookupByLibrary.simpleMessage(
      "プロファイルファイルが存在しません",
    ),
    "protocolParamsHintIntDefault": m78,
    "protocolParamsHintMillisDefault": m79,
    "protocolParamsHintRate": MessageLookupByLibrary.simpleMessage(
      "単位 MB/s（空欄・0 は未生成）",
    ),
    "protocolParamsHintWindow": MessageLookupByLibrary.simpleMessage(
      "単位 MiB（空欄・0 は未生成）",
    ),
    "protocolParamsHintWindowDefault": m80,
    "protocolParamsHysteriaSingleWindowTip": MessageLookupByLibrary.simpleMessage(
      "注意: 無改変の mihomo 1.19.35 では recv-window が未設定または 0 の場合、recv-window-conn 単体は適用されません。",
    ),
    "protocolParamsHysteriaWindowTip": MessageLookupByLibrary.simpleMessage(
      "mihomo では recv-window-conn はストリーム、recv-window は接続ウィンドウです。既存の up-speed / down-speed（merge アンカー含む）も同期更新されます。",
    ),
    "protocolParamsLeaveBlankHint": MessageLookupByLibrary.simpleMessage(
      "数値欄は空欄または 0 で未生成となり既存の値を変更しません。プロトコルスイッチはルール追加後に常に強制書き込みします。削除してもファイル復元・リロードは行いません。",
    ),
    "protocolParamsNoProfile": MessageLookupByLibrary.simpleMessage(
      "先にプロファイルを選択してください",
    ),
    "protocolParamsPreviewBytes": m81,
    "protocolParamsPreviewRate": m82,
    "protocolParamsPreviewRateRounded": m83,
    "protocolParamsRawConfigLoadFailed": MessageLookupByLibrary.simpleMessage(
      "ノード数の読み込みに失敗しました（再試行）",
    ),
    "protocolParamsRuleCount": m84,
    "protocolParamsSavedModified": m85,
    "protocolParamsSavedModifiedProfile": m86,
    "protocolParamsSavedNoChange": m87,
    "protocolParamsSavedNoChangeProfile": m88,
    "protocolParamsSavedProfileUnavailable":
        MessageLookupByLibrary.simpleMessage("プロファイルが変更または削除されたため保存しませんでした"),
    "protocolParamsSavedProviderRefreshed": m89,
    "protocolParamsSavedReloadFailed": MessageLookupByLibrary.simpleMessage(
      "ファイルへ保存しましたが再読み込みに失敗しました。コアを再起動してください",
    ),
    "protocolParamsSavedRolledBack": m90,
    "protocolParamsUncachedProviders": m91,
    "protocolParamsUnsavedBadge": MessageLookupByLibrary.simpleMessage("未保存"),
    "protocolParamsYamlInvalid": MessageLookupByLibrary.simpleMessage(
      "YAML の解析に失敗したため変更しませんでした",
    ),
    "protocolParamsZeroRttTip": MessageLookupByLibrary.simpleMessage(
      "ShadowQUIC ルール追加後は常に書き込みます。一部サーバーで 0-RTT に問題がある場合はオフにしてください。",
    ),
    "protocolVersion": MessageLookupByLibrary.simpleMessage("プロトコルバージョン"),
    "providerInUse": m92,
    "providerUrlTip": MessageLookupByLibrary.simpleMessage("リモートリソースのみ対応しています"),
    "providers": MessageLookupByLibrary.simpleMessage("外部リソース"),
    "provinceOrCity": MessageLookupByLibrary.simpleMessage("都道府県 / 市区町村"),
    "proxies": MessageLookupByLibrary.simpleMessage("プロキシ"),
    "proxiesCount": m93,
    "proxiesEmpty": MessageLookupByLibrary.simpleMessage("プロキシが空です"),
    "proxiesProfileLabel": m94,
    "proxiesRemovedTip": m95,
    "proxiesReplacedTip": m96,
    "proxyChainAdd": MessageLookupByLibrary.simpleMessage("チェーンを追加"),
    "proxyChainAddRelayHop": MessageLookupByLibrary.simpleMessage("中継ホップを追加"),
    "proxyChainAdvancedSettings": MessageLookupByLibrary.simpleMessage(
      "詳細テスト設定",
    ),
    "proxyChainApplyDefaultsToExisting": m97,
    "proxyChainAutoCheckHint": MessageLookupByLibrary.simpleMessage(
      "いずれかのホップで 2 つ以上のノードを選ぶと、mihomo は下の設定で URL ヘルスチェックを自動で有効にします。",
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
      "カスタムプロファイルでは編集画面から直接 dialer-proxy を設定してください。",
    ),
    "proxyChainCustomizedTag": MessageLookupByLibrary.simpleMessage("カスタム"),
    "proxyChainDefaultsSubtitle": MessageLookupByLibrary.simpleMessage(
      "プロファイルごとに保存されます。切り替えると各設定またはデフォルトに戻ります。",
    ),
    "proxyChainDefaultsTitle": MessageLookupByLibrary.simpleMessage(
      "デフォルトのテスト設定",
    ),
    "proxyChainDeleteConfirm": m107,
    "proxyChainDerivedCountTip": m108,
    "proxyChainDualLimitTip": MessageLookupByLibrary.simpleMessage(
      "両側で複数選択する場合は各最大 10 件です。追加するには反対側のノードを減らしてください。",
    ),
    "proxyChainEmpty": MessageLookupByLibrary.simpleMessage(
      "このプロファイルにチェーンプロキシはありません",
    ),
    "proxyChainEmptyExpectedStatusHint": MessageLookupByLibrary.simpleMessage(
      "空欄の場合はすべての HTTP ステータスを受け入れます",
    ),
    "proxyChainEntryGroupHint": MessageLookupByLibrary.simpleMessage(
      "最初の中継ホップではノードとグループの両方を選択できます。以降の中継と出口はノードのみ選択可能です。",
    ),
    "proxyChainExternalChangedWarning": MessageLookupByLibrary.simpleMessage(
      "編集中にこのチェーンがバックグラウンドで更新されました。削除済みノードの上書きを防ぐため、最新の内容を再読み込みしてください。",
    ),
    "proxyChainGroupEntryOnlyError": MessageLookupByLibrary.simpleMessage(
      "プロキシグループは最初の中継ホップでのみ選択できます。以降の中継と出口は個別ノードを指定してください。",
    ),
    "proxyChainGroupTag": MessageLookupByLibrary.simpleMessage("グループ"),
    "proxyChainHighCountTip": MessageLookupByLibrary.simpleMessage(
      "ノード数が多いため 1 回の検証に時間がかかります。間隔を長めに設定することをお勧めします。",
    ),
    "proxyChainHopCountSummary": m109,
    "proxyChainHopProgress": m110,
    "proxyChainHttpUrlWarning": MessageLookupByLibrary.simpleMessage(
      "HTTPS を推奨します。一部のプロバイダーは HTTP プローブをハイジャックします。",
    ),
    "proxyChainIntervalSeconds": MessageLookupByLibrary.simpleMessage(
      "チェック間隔（秒）",
    ),
    "proxyChainIntervalWarning": MessageLookupByLibrary.simpleMessage(
      "15 秒未満の間隔はバッテリー消費が増え、出口サーバーへ高頻度にリクエストします。",
    ),
    "proxyChainLandingNodes": MessageLookupByLibrary.simpleMessage("出口ノード"),
    "proxyChainLazy": MessageLookupByLibrary.simpleMessage("レイジーチェック"),
    "proxyChainLazyDesc": MessageLookupByLibrary.simpleMessage(
      "通信がない間はバックグラウンド検証を停止します",
    ),
    "proxyChainMaxHopsTip": m111,
    "proxyChainMissingNodeTag": MessageLookupByLibrary.simpleMessage("無効"),
    "proxyChainName": MessageLookupByLibrary.simpleMessage("チェーン名"),
    "proxyChainNameConflictTip": m112,
    "proxyChainNameDuplicate": MessageLookupByLibrary.simpleMessage(
      "既存のチェーン、ノード、またはグループと名前が重複しています",
    ),
    "proxyChainNameRequired": MessageLookupByLibrary.simpleMessage(
      "チェーン名を入力してください",
    ),
    "proxyChainNoProfile": MessageLookupByLibrary.simpleMessage(
      "先にプロファイルを追加または選択してください",
    ),
    "proxyChainNodesOverlapError": MessageLookupByLibrary.simpleMessage(
      "同じノードをチェーンの複数の段階に同時に指定することはできません。",
    ),
    "proxyChainNodesPrunedTip": m113,
    "proxyChainNodesRequired": MessageLookupByLibrary.simpleMessage(
      "各ホップで 1 つ以上のノードを選択してください",
    ),
    "proxyChainNonNegativeIntError": m114,
    "proxyChainOverwriteConfirm": MessageLookupByLibrary.simpleMessage(
      "編集中にバックグラウンドで更新されました。現在の編集内容で上書きしますか？",
    ),
    "proxyChainPickTestUrl": MessageLookupByLibrary.simpleMessage(
      "テスト URL を選択",
    ),
    "proxyChainRelayHopLabel": m115,
    "proxyChainRelayNodes": MessageLookupByLibrary.simpleMessage("中継ノード"),
    "proxyChainReloadLatest": MessageLookupByLibrary.simpleMessage("再読み込み"),
    "proxyChainRemoveHop": MessageLookupByLibrary.simpleMessage("このホップを削除"),
    "proxyChainResetToProfileDefaults": MessageLookupByLibrary.simpleMessage(
      "プロファイル既定値に戻す",
    ),
    "proxyChainRestoreDefaults": MessageLookupByLibrary.simpleMessage("初期値に戻す"),
    "proxyChainRulesAffectedTip": m116,
    "proxyChainScriptEvalFailedTip": m117,
    "proxyChainSelectNodes": MessageLookupByLibrary.simpleMessage("ノードを選択"),
    "proxyChainSelectedCount": m118,
    "proxyChainSingleNodeHint": MessageLookupByLibrary.simpleMessage(
      "すべてのホップが 1 ノードの場合、自動 URL チェックは行いません。",
    ),
    "proxyChainSinglePathTag": MessageLookupByLibrary.simpleMessage("単一経路"),
    "proxyChainSkippedEmptyTip": MessageLookupByLibrary.simpleMessage(
      "サブスクリプションにノードがなかったため、自動削除をスキップしました。",
    ),
    "proxyChainSkippedShrinkTip": m119,
    "proxyChainStrategy": MessageLookupByLibrary.simpleMessage("選択ポリシー"),
    "proxyChainStrategyFallback": MessageLookupByLibrary.simpleMessage(
      "フォールバック（順番通り）",
    ),
    "proxyChainStrategyFallbackDesc": MessageLookupByLibrary.simpleMessage(
      "先頭ノードを維持し、失敗時に順番通り切り替えます（UDP のみの失敗は再チェック対象外）。",
    ),
    "proxyChainStrategyUrlTest": MessageLookupByLibrary.simpleMessage(
      "URL テスト（最小遅延）",
    ),
    "proxyChainStrategyUrlTestDesc": MessageLookupByLibrary.simpleMessage(
      "許容差を超えて速いノードへ自動切り替えします（定期検証後の反映は最大 10 秒遅延する場合があります）。",
    ),
    "proxyChainTestSettings": MessageLookupByLibrary.simpleMessage("テスト設定"),
    "proxyChainTimeoutBelowDialWarning": MessageLookupByLibrary.simpleMessage(
      "タイムアウトが 5500ms 未満の場合、無応答（ダイヤル 5 秒）で失敗回数がリセットされ切り替えが遅れることがあります。",
    ),
    "proxyChainTimeoutMillis": MessageLookupByLibrary.simpleMessage(
      "タイムアウト（ms）",
    ),
    "proxyChainTimeoutWarning": MessageLookupByLibrary.simpleMessage(
      "タイムアウトがチェック間隔を上回っています。切り替えが遅れる可能性があります。",
    ),
    "proxyChainToleranceMillis": MessageLookupByLibrary.simpleMessage(
      "許容差（ms）",
    ),
    "proxyChainUsingDefaultsTag": MessageLookupByLibrary.simpleMessage("既定"),
    "proxyChains": MessageLookupByLibrary.simpleMessage("チェーンプロキシ"),
    "proxyGroup": MessageLookupByLibrary.simpleMessage("プロキシグループ"),
    "proxyGroupEmpty": MessageLookupByLibrary.simpleMessage("プロキシグループが空です"),
    "proxyGroupInUse": m120,
    "proxyGroupNameDuplicate": MessageLookupByLibrary.simpleMessage(
      "プロキシグループ名が重複しています",
    ),
    "proxyProviders": MessageLookupByLibrary.simpleMessage("プロキシプロバイダー"),
    "proxyProvidersEmpty": MessageLookupByLibrary.simpleMessage(
      "プロキシプロバイダーが空です",
    ),
    "proxyProvidersNotEmpty": MessageLookupByLibrary.simpleMessage(
      "プロキシプロバイダーは空にできません",
    ),
    "proxyType": MessageLookupByLibrary.simpleMessage("プロキシタイプ"),
    "pruneCache": MessageLookupByLibrary.simpleMessage("キャッシュを整理"),
    "publicKey": MessageLookupByLibrary.simpleMessage("公開鍵"),
    "pureBlack": MessageLookupByLibrary.simpleMessage("ピュアブラック"),
    "pureBlackMode": MessageLookupByLibrary.simpleMessage("ピュアブラックモード"),
    "qrcode": MessageLookupByLibrary.simpleMessage("QRコード"),
    "qrcodeDesc": MessageLookupByLibrary.simpleMessage(
      "QRコードをスキャンしてプロファイルを取得します",
    ),
    "quickActions": MessageLookupByLibrary.simpleMessage("クイック操作"),
    "quickEdit": MessageLookupByLibrary.simpleMessage("クイック編集"),
    "rainbowScheme": MessageLookupByLibrary.simpleMessage("レインボー"),
    "recentRequests": MessageLookupByLibrary.simpleMessage("最近のリクエスト"),
    "recommendedIcons": MessageLookupByLibrary.simpleMessage("おすすめ"),
    "redirPort": MessageLookupByLibrary.simpleMessage("Redirポート"),
    "redo": MessageLookupByLibrary.simpleMessage("やり直す"),
    "regex": MessageLookupByLibrary.simpleMessage("正規表現"),
    "releaseMemory": MessageLookupByLibrary.simpleMessage("メモリを解放"),
    "releaseMemoryFailed": MessageLookupByLibrary.simpleMessage(
      "メモリの解放に失敗しました",
    ),
    "remote": MessageLookupByLibrary.simpleMessage("リモート"),
    "remoteDestination": MessageLookupByLibrary.simpleMessage("リモート宛先"),
    "remoteDnsResolve": MessageLookupByLibrary.simpleMessage("リモート DNS 解決"),
    "remove": MessageLookupByLibrary.simpleMessage("削除"),
    "removeFromGroup": MessageLookupByLibrary.simpleMessage("グループから削除"),
    "rename": MessageLookupByLibrary.simpleMessage("名前を変更"),
    "replace": MessageLookupByLibrary.simpleMessage("置換"),
    "replaceAll": MessageLookupByLibrary.simpleMessage("すべて置換"),
    "request": MessageLookupByLibrary.simpleMessage("リクエスト"),
    "requests": MessageLookupByLibrary.simpleMessage("リクエスト"),
    "requestsAndUpdates": MessageLookupByLibrary.simpleMessage("リクエストと更新"),
    "required": MessageLookupByLibrary.simpleMessage("必須"),
    "reset": MessageLookupByLibrary.simpleMessage("リセット"),
    "resetPageChangesTip": MessageLookupByLibrary.simpleMessage(
      "このページには変更があります。リセットしてもよろしいですか？",
    ),
    "resetTip": MessageLookupByLibrary.simpleMessage("リセットしてもよろしいですか？"),
    "resourceUpdateInterval": MessageLookupByLibrary.simpleMessage("自動更新間隔"),
    "resourceUpdateIntervalTip": MessageLookupByLibrary.simpleMessage(
      "自動更新間隔は0より大きくしてください",
    ),
    "resources": MessageLookupByLibrary.simpleMessage("リソース"),
    "respectRules": MessageLookupByLibrary.simpleMessage("ルールに従う"),
    "respectRulesDesc": MessageLookupByLibrary.simpleMessage(
      "ルールに従うを有効にすると DNS 接続がルールに従います。Proxy Server Nameserver の設定が必要です。",
    ),
    "restart": MessageLookupByLibrary.simpleMessage("再起動"),
    "restartCoreTip": MessageLookupByLibrary.simpleMessage("コアを再起動してもよろしいですか？"),
    "restore": MessageLookupByLibrary.simpleMessage("復元"),
    "restoreAllData": MessageLookupByLibrary.simpleMessage("すべてのデータを復元"),
    "restoreOnlyConfig": MessageLookupByLibrary.simpleMessage("プロファイルのみ復元"),
    "restoreStrategy": MessageLookupByLibrary.simpleMessage("復元方式"),
    "restoreStrategyCompatible": MessageLookupByLibrary.simpleMessage("互換"),
    "restoreStrategyOverride": MessageLookupByLibrary.simpleMessage("上書き"),
    "restoreSuccess": MessageLookupByLibrary.simpleMessage("復元が完了しました"),
    "retry": MessageLookupByLibrary.simpleMessage("再試行"),
    "routeAddress": MessageLookupByLibrary.simpleMessage("ルートアドレス"),
    "routeExcludeAddress": MessageLookupByLibrary.simpleMessage("ルート除外アドレス"),
    "routingMark": MessageLookupByLibrary.simpleMessage("ルーティングマーク"),
    "ru": MessageLookupByLibrary.simpleMessage("ロシア語"),
    "rule": MessageLookupByLibrary.simpleMessage("ルール"),
    "ruleActionAndDesc": MessageLookupByLibrary.simpleMessage("論理ルール AND"),
    "ruleActionDomainDesc": MessageLookupByLibrary.simpleMessage("完全なドメインにマッチ"),
    "ruleActionDomainKeywordDesc": MessageLookupByLibrary.simpleMessage(
      "ドメインキーワードにマッチ",
    ),
    "ruleActionDomainRegexDesc": MessageLookupByLibrary.simpleMessage(
      "ドメインの正規表現でマッチ",
    ),
    "ruleActionDomainSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "ドメインサフィックスにマッチ",
    ),
    "ruleActionDomainWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "ワイルドカードでマッチ（* と ? のみ対応）",
    ),
    "ruleActionDscpDesc": MessageLookupByLibrary.simpleMessage(
      "DSCPマークにマッチ（tproxy udpインバウンドのみ）",
    ),
    "ruleActionDstPortDesc": MessageLookupByLibrary.simpleMessage(
      "宛先ポート範囲にマッチ",
    ),
    "ruleActionGeoipDesc": MessageLookupByLibrary.simpleMessage("IPの国コードにマッチ"),
    "ruleActionGeositeDesc": MessageLookupByLibrary.simpleMessage(
      "Geosite 内のドメインにマッチ",
    ),
    "ruleActionInNameDesc": MessageLookupByLibrary.simpleMessage("インバウンド名にマッチ"),
    "ruleActionInPortDesc": MessageLookupByLibrary.simpleMessage(
      "インバウンドポートにマッチ",
    ),
    "ruleActionInTypeDesc": MessageLookupByLibrary.simpleMessage(
      "インバウンドタイプにマッチ",
    ),
    "ruleActionInUserDesc": MessageLookupByLibrary.simpleMessage(
      "インバウンドユーザー名にマッチ（/ で複数指定可）",
    ),
    "ruleActionIpAsnDesc": MessageLookupByLibrary.simpleMessage(
      "IPが属するASNにマッチ",
    ),
    "ruleActionIpCidr6Desc": MessageLookupByLibrary.simpleMessage(
      "IPアドレス範囲にマッチ（IP-CIDR6 は別名です）",
    ),
    "ruleActionIpCidrDesc": MessageLookupByLibrary.simpleMessage(
      "IPアドレス範囲にマッチ",
    ),
    "ruleActionIpSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "IPサフィックス範囲にマッチ",
    ),
    "ruleActionMatchDesc": MessageLookupByLibrary.simpleMessage(
      "すべてのリクエストにマッチ（条件不要）",
    ),
    "ruleActionNetworkDesc": MessageLookupByLibrary.simpleMessage(
      "TCPまたはUDPにマッチ",
    ),
    "ruleActionNotDesc": MessageLookupByLibrary.simpleMessage("論理ルール NOT"),
    "ruleActionOrDesc": MessageLookupByLibrary.simpleMessage("論理ルール OR"),
    "ruleActionProcessNameDesc": MessageLookupByLibrary.simpleMessage(
      "プロセス名でマッチ（Androidではパッケージ名にマッチ）",
    ),
    "ruleActionProcessNameRegexDesc": MessageLookupByLibrary.simpleMessage(
      "プロセス名の正規表現でマッチ（Androidではパッケージ名にマッチ）",
    ),
    "ruleActionProcessNameWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "プロセス名のワイルドカードでマッチ（* と ? のみ対応）",
    ),
    "ruleActionProcessPathDesc": MessageLookupByLibrary.simpleMessage(
      "プロセスのフルパスでマッチ",
    ),
    "ruleActionProcessPathRegexDesc": MessageLookupByLibrary.simpleMessage(
      "プロセスパスの正規表現でマッチ",
    ),
    "ruleActionProcessPathWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "プロセスパスのワイルドカードでマッチ（* と ? のみ対応）",
    ),
    "ruleActionRematchNameDesc": MessageLookupByLibrary.simpleMessage(
      "再マッチ名にマッチ（複数は / で区切る）",
    ),
    "ruleActionRuleSetDesc": MessageLookupByLibrary.simpleMessage(
      "ルールセットを参照します。rule-providersの設定が必要です",
    ),
    "ruleActionSrcGeoipDesc": MessageLookupByLibrary.simpleMessage(
      "送信元IPの国コードにマッチ",
    ),
    "ruleActionSrcIpAsnDesc": MessageLookupByLibrary.simpleMessage(
      "送信元IPが属するASNにマッチ",
    ),
    "ruleActionSrcIpCidrDesc": MessageLookupByLibrary.simpleMessage(
      "送信元IPアドレス範囲にマッチ",
    ),
    "ruleActionSrcIpSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "送信元IPサフィックス範囲にマッチ",
    ),
    "ruleActionSrcPortDesc": MessageLookupByLibrary.simpleMessage(
      "送信元ポート範囲にマッチ",
    ),
    "ruleActionSubRuleDesc": MessageLookupByLibrary.simpleMessage(
      "サブルールへマッチします。括弧の使い方に注意してください",
    ),
    "ruleActionUidDesc": MessageLookupByLibrary.simpleMessage(
      "LinuxのユーザーIDにマッチ",
    ),
    "ruleEmpty": MessageLookupByLibrary.simpleMessage("ルールが空です"),
    "ruleListInvalid": MessageLookupByLibrary.simpleMessage(
      "ルールは 1 項目に 1 つのルールを書いた YAML リストにしてください。例：- DOMAIN,example.com,DIRECT",
    ),
    "ruleName": MessageLookupByLibrary.simpleMessage("ルール名"),
    "rulePresetBittorrentDirect": MessageLookupByLibrary.simpleMessage(
      "BitTorrent を直接接続",
    ),
    "rulePresetBlockDot": MessageLookupByLibrary.simpleMessage(
      "DNS over TLS をブロック",
    ),
    "rulePresetBlockLoopback": MessageLookupByLibrary.simpleMessage(
      "プロキシのループバックを防止",
    ),
    "rulePresetBlockQuic": MessageLookupByLibrary.simpleMessage("QUIC をブロック"),
    "rulePresetBlockStun": MessageLookupByLibrary.simpleMessage("STUN をブロック"),
    "rulePresetLanDirect": MessageLookupByLibrary.simpleMessage("LAN 直接接続"),
    "rulePresetSystemServicesDirect": MessageLookupByLibrary.simpleMessage(
      "Apple と Microsoft に直接接続",
    ),
    "ruleProviders": MessageLookupByLibrary.simpleMessage("ルールプロバイダー"),
    "ruleSet": MessageLookupByLibrary.simpleMessage("ルールセット"),
    "ruleSetEmptyTip": MessageLookupByLibrary.simpleMessage(
      "ルールセットに使用できるエントリがありません",
    ),
    "ruleSetInvalidTip": MessageLookupByLibrary.simpleMessage(
      "この mrs ファイルを読み込めません",
    ),
    "ruleSetMixedTip": MessageLookupByLibrary.simpleMessage(
      "ルールセットにドメインと IP 範囲が混在しているため、種類を判別できません",
    ),
    "ruleTarget": MessageLookupByLibrary.simpleMessage("ルールターゲット"),
    "ruleTextInvalid": MessageLookupByLibrary.simpleMessage(
      "ルールは対応する種類で始めてください。例：DOMAIN,example.com,DIRECT",
    ),
    "rules": MessageLookupByLibrary.simpleMessage("ルール"),
    "rulesCount": m121,
    "runTime": MessageLookupByLibrary.simpleMessage("起動時間"),
    "safeMode": MessageLookupByLibrary.simpleMessage("セーフモード"),
    "safeModeAppTitle": m122,
    "save": MessageLookupByLibrary.simpleMessage("保存"),
    "saveChanges": MessageLookupByLibrary.simpleMessage("変更を保存しますか？"),
    "script": MessageLookupByLibrary.simpleMessage("スクリプト"),
    "scriptModeDesc": MessageLookupByLibrary.simpleMessage(
      "スクリプトモード：拡張スクリプトでプロファイル全体を書き換えます",
    ),
    "scrollToSelected": MessageLookupByLibrary.simpleMessage("選択項目へスクロール"),
    "search": MessageLookupByLibrary.simpleMessage("検索"),
    "seconds": MessageLookupByLibrary.simpleMessage("秒"),
    "secondsCount": m123,
    "secretKey": MessageLookupByLibrary.simpleMessage("キー"),
    "sectionsInEffect": m124,
    "selectAll": MessageLookupByLibrary.simpleMessage("すべて選択"),
    "selectProfile": MessageLookupByLibrary.simpleMessage("プロファイルを選択"),
    "selectProxies": MessageLookupByLibrary.simpleMessage("プロキシを選択"),
    "selectProxyProviders": MessageLookupByLibrary.simpleMessage(
      "プロキシプロバイダーを選択",
    ),
    "selectRuleSet": MessageLookupByLibrary.simpleMessage("ルールセットを選択してください"),
    "selectSplitStrategy": MessageLookupByLibrary.simpleMessage(
      "振り分け戦略を選択してください",
    ),
    "selectSubRule": MessageLookupByLibrary.simpleMessage("サブルールを選択してください"),
    "selected": MessageLookupByLibrary.simpleMessage("選択済み"),
    "selectedCountTitle": m125,
    "server": MessageLookupByLibrary.simpleMessage("サーバー"),
    "serviceAvailable": MessageLookupByLibrary.simpleMessage("利用可能"),
    "serviceBlocked": MessageLookupByLibrary.simpleMessage("ブロック済み"),
    "serviceCheck": MessageLookupByLibrary.simpleMessage("検査"),
    "serviceCheckAll": MessageLookupByLibrary.simpleMessage("すべて検査"),
    "serviceCheckedAt": m126,
    "serviceComingSoon": MessageLookupByLibrary.simpleMessage("近日提供予定"),
    "serviceDisallowedIsp": MessageLookupByLibrary.simpleMessage(
      "許可されていない ISP",
    ),
    "serviceFailed": MessageLookupByLibrary.simpleMessage("検出に失敗しました"),
    "serviceManage": MessageLookupByLibrary.simpleMessage("サービスを管理"),
    "serviceOriginalsOnly": MessageLookupByLibrary.simpleMessage("オリジナル作品のみ"),
    "servicePending": MessageLookupByLibrary.simpleMessage("未検査"),
    "serviceRestricted": MessageLookupByLibrary.simpleMessage("アクセス制限"),
    "serviceStatus": MessageLookupByLibrary.simpleMessage("サービスの状態"),
    "serviceUnavailable": MessageLookupByLibrary.simpleMessage("利用不可"),
    "serviceUnsupportedRegion": MessageLookupByLibrary.simpleMessage("対象外の地域"),
    "settingEntries": MessageLookupByLibrary.simpleMessage("設定項目"),
    "settings": MessageLookupByLibrary.simpleMessage("設定"),
    "settingsCount": m127,
    "shareLinkUnreadable": m128,
    "shareLinksInvalid": MessageLookupByLibrary.simpleMessage(
      "リンクからプロキシを読み取れませんでした",
    ),
    "show": MessageLookupByLibrary.simpleMessage("表示"),
    "showConnectionsInNavBar": MessageLookupByLibrary.simpleMessage(
      "メニューバーにリアルタイム接続を追加",
    ),
    "showLess": MessageLookupByLibrary.simpleMessage("折りたたむ"),
    "showMore": MessageLookupByLibrary.simpleMessage("展開"),
    "showNotificationStopAction": MessageLookupByLibrary.simpleMessage(
      "通知に停止ボタンを表示",
    ),
    "showPassword": MessageLookupByLibrary.simpleMessage("パスワードを表示"),
    "shrink": MessageLookupByLibrary.simpleMessage("コンパクト"),
    "sidebarBlur": MessageLookupByLibrary.simpleMessage("サイドバーのぼかし"),
    "sidebarBlurDesc": MessageLookupByLibrary.simpleMessage(
      "ウィンドウ背後のデスクトップをぼかしてサイドバーに透過します",
    ),
    "silentLaunch": MessageLookupByLibrary.simpleMessage("サイレント起動"),
    "silentLaunchDesc": MessageLookupByLibrary.simpleMessage(
      "サイレント起動ではウィンドウを表示しません。",
    ),
    "singleAdd": MessageLookupByLibrary.simpleMessage("個別追加"),
    "singleImport": MessageLookupByLibrary.simpleMessage("個別インポート"),
    "singleShareLinkOnly": MessageLookupByLibrary.simpleMessage(
      "ここにはリンクを 1 つだけ入力してください。複数の場合は一覧のクイック編集を使ってください",
    ),
    "singleValueTip": m129,
    "size": MessageLookupByLibrary.simpleMessage("サイズ"),
    "skipCertVerify": MessageLookupByLibrary.simpleMessage("証明書の検証をスキップ"),
    "skipDomain": MessageLookupByLibrary.simpleMessage("スキップするドメイン"),
    "skipDomainDesc": MessageLookupByLibrary.simpleMessage(
      "スキップするドメインにあるドメインを検出しても使用しません。",
    ),
    "skipDstAddress": MessageLookupByLibrary.simpleMessage("スキップする宛先アドレス"),
    "skipSrcAddress": MessageLookupByLibrary.simpleMessage("スキップする送信元アドレス"),
    "slide": MessageLookupByLibrary.simpleMessage("スライド"),
    "smuxMaxConnections": MessageLookupByLibrary.simpleMessage("最大接続数"),
    "smuxMaxStreams": MessageLookupByLibrary.simpleMessage("最大ストリーム数"),
    "smuxMinStreams": MessageLookupByLibrary.simpleMessage("最小ストリーム数"),
    "smuxOnlyTcp": MessageLookupByLibrary.simpleMessage("Only TCP"),
    "smuxProtocol": MessageLookupByLibrary.simpleMessage("プロトコル"),
    "smuxStatistic": MessageLookupByLibrary.simpleMessage("Statistic"),
    "sniffProtocols": MessageLookupByLibrary.simpleMessage("プロトコル"),
    "sniffer": MessageLookupByLibrary.simpleMessage("スニッファー"),
    "snifferStatusDesc": MessageLookupByLibrary.simpleMessage(
      "スニッファーは TLS・HTTP・QUIC の通信からドメインを読み取り、ルールで照合できるようにします。",
    ),
    "socksPort": MessageLookupByLibrary.simpleMessage("SOCKSポート"),
    "sort": MessageLookupByLibrary.simpleMessage("並べ替え"),
    "sortBySpeed": MessageLookupByLibrary.simpleMessage("速度順"),
    "sortByTime": MessageLookupByLibrary.simpleMessage("時間順"),
    "sortByTraffic": MessageLookupByLibrary.simpleMessage("トラフィック順"),
    "source": MessageLookupByLibrary.simpleMessage("ソース"),
    "sourceIp": MessageLookupByLibrary.simpleMessage("送信元IP"),
    "specialProxy": MessageLookupByLibrary.simpleMessage("特殊プロキシ"),
    "specialRules": MessageLookupByLibrary.simpleMessage("特殊ルール"),
    "speedStatistics": MessageLookupByLibrary.simpleMessage("速度統計"),
    "splitStrategy": MessageLookupByLibrary.simpleMessage("振り分け戦略"),
    "splitStrategyNotEmpty": MessageLookupByLibrary.simpleMessage(
      "振り分け戦略は空にできません",
    ),
    "ssidsEmpty": MessageLookupByLibrary.simpleMessage("SSIDが空です"),
    "stackMode": MessageLookupByLibrary.simpleMessage("スタックモード"),
    "stackTrace": MessageLookupByLibrary.simpleMessage("スタックトレース"),
    "standard": MessageLookupByLibrary.simpleMessage("標準"),
    "standardModeDesc": MessageLookupByLibrary.simpleMessage(
      "標準モード：プロファイルにルールを追加します",
    ),
    "start": MessageLookupByLibrary.simpleMessage("開始"),
    "startFromScratch": MessageLookupByLibrary.simpleMessage("最初から作成"),
    "startVpn": MessageLookupByLibrary.simpleMessage("VPNを起動しています…"),
    "startupAndBackground": MessageLookupByLibrary.simpleMessage("起動とバックグラウンド"),
    "staticShareLinkNoUpdate": MessageLookupByLibrary.simpleMessage(
      "共有リンク（更新なし）",
    ),
    "status": MessageLookupByLibrary.simpleMessage("状態"),
    "statusDesc": MessageLookupByLibrary.simpleMessage(
      "DNS を無効にすると、システム DNS を使用します。",
    ),
    "stop": MessageLookupByLibrary.simpleMessage("停止"),
    "stopVpn": MessageLookupByLibrary.simpleMessage("VPNを停止しています…"),
    "strategy": MessageLookupByLibrary.simpleMessage("戦略"),
    "strictRoute": MessageLookupByLibrary.simpleMessage("厳格なルーティング"),
    "strictRouteDesc": MessageLookupByLibrary.simpleMessage(
      "厳格なルーティングは DNS などの通信が TUN を迂回するのを防ぎます。有効にすると他のデバイスからこの端末にアクセスできなくなります。",
    ),
    "style": MessageLookupByLibrary.simpleMessage("スタイル"),
    "subLinkHint": MessageLookupByLibrary.simpleMessage("任意。追加すると自動的にグループを作成"),
    "subLinks": MessageLookupByLibrary.simpleMessage("サブリンク"),
    "subProfiles": MessageLookupByLibrary.simpleMessage("サブプロファイル"),
    "subRule": MessageLookupByLibrary.simpleMessage("サブルール"),
    "subRuleEmpty": MessageLookupByLibrary.simpleMessage("サブルールが空です"),
    "subRuleNotEmpty": MessageLookupByLibrary.simpleMessage("サブルールは空にできません"),
    "submit": MessageLookupByLibrary.simpleMessage("送信"),
    "subscriptionInfo": MessageLookupByLibrary.simpleMessage("サブスクリプション情報"),
    "sudoPasswordTitle": MessageLookupByLibrary.simpleMessage("sudo のパスワードを入力"),
    "suspended": MessageLookupByLibrary.simpleMessage("一時停止中…"),
    "switchKernelConfirmAndroid": m130,
    "switchKernelConfirmDesktop": m131,
    "switchKernelFailed": m132,
    "switchKernelSuccess": m133,
    "switchKernelTitle": MessageLookupByLibrary.simpleMessage("カーネルの切り替え"),
    "switchProfile": MessageLookupByLibrary.simpleMessage("プロファイルを切り替え"),
    "sync": MessageLookupByLibrary.simpleMessage("同期"),
    "system": MessageLookupByLibrary.simpleMessage("システム"),
    "systemApp": MessageLookupByLibrary.simpleMessage("システムアプリ"),
    "systemProxy": MessageLookupByLibrary.simpleMessage("システムプロキシ"),
    "tab": MessageLookupByLibrary.simpleMessage("タブ"),
    "tabAnimation": MessageLookupByLibrary.simpleMessage("タブアニメーション"),
    "tapToAuthorize": MessageLookupByLibrary.simpleMessage("タップして許可"),
    "tcpConcurrent": MessageLookupByLibrary.simpleMessage("TCP同時接続"),
    "testInterval": MessageLookupByLibrary.simpleMessage("テスト間隔"),
    "testUrl": MessageLookupByLibrary.simpleMessage("テストURL"),
    "testWhenUsed": MessageLookupByLibrary.simpleMessage("使用時にテスト"),
    "textScale": MessageLookupByLibrary.simpleMessage("テキストの拡大縮小"),
    "textScalePreview": MessageLookupByLibrary.simpleMessage(
      "アプリ内の文字はこの大きさで表示されます",
    ),
    "theme": MessageLookupByLibrary.simpleMessage("テーマ"),
    "themeColor": MessageLookupByLibrary.simpleMessage("テーマカラー"),
    "themeDesc": MessageLookupByLibrary.simpleMessage("ダークモードの設定と色の調整"),
    "themeMode": MessageLookupByLibrary.simpleMessage("テーマモード"),
    "tight": MessageLookupByLibrary.simpleMessage("コンパクト"),
    "time": MessageLookupByLibrary.simpleMessage("時刻"),
    "timeout": MessageLookupByLibrary.simpleMessage("タイムアウト"),
    "tip": MessageLookupByLibrary.simpleMessage("ヒント"),
    "toggle": MessageLookupByLibrary.simpleMessage("切り替え"),
    "tolerance": MessageLookupByLibrary.simpleMessage("許容値"),
    "tonalSpotScheme": MessageLookupByLibrary.simpleMessage("トーナルスポット"),
    "tools": MessageLookupByLibrary.simpleMessage("ツール"),
    "torch": MessageLookupByLibrary.simpleMessage("ライト"),
    "total": MessageLookupByLibrary.simpleMessage("合計"),
    "totalTraffic": MessageLookupByLibrary.simpleMessage("合計トラフィック"),
    "tproxyPort": MessageLookupByLibrary.simpleMessage("TProxyポート"),
    "trafficUsage": MessageLookupByLibrary.simpleMessage("トラフィック統計"),
    "transport": MessageLookupByLibrary.simpleMessage("トランスポート"),
    "tun": MessageLookupByLibrary.simpleMessage("TUN"),
    "tunAuthorizationFailed": MessageLookupByLibrary.simpleMessage(
      "TUN の権限を取得できなかったため、オフにしました。",
    ),
    "tunDesc": MessageLookupByLibrary.simpleMessage("TUN は管理者モードでのみ有効です。"),
    "tunVirtualAddress": MessageLookupByLibrary.simpleMessage("仮想アダプターアドレス"),
    "turnOff": MessageLookupByLibrary.simpleMessage("オフにする"),
    "turnOn": MessageLookupByLibrary.simpleMessage("オンにする"),
    "udpRelayMode": MessageLookupByLibrary.simpleMessage("UDP リレーモード"),
    "undo": MessageLookupByLibrary.simpleMessage("元に戻す"),
    "unifiedDelay": MessageLookupByLibrary.simpleMessage("統一遅延"),
    "unknown": MessageLookupByLibrary.simpleMessage("不明"),
    "unknownNetworkError": MessageLookupByLibrary.simpleMessage("不明なネットワークエラー"),
    "unmaximize": MessageLookupByLibrary.simpleMessage("元に戻す"),
    "unnamed": MessageLookupByLibrary.simpleMessage("名称未設定"),
    "unpinWindow": MessageLookupByLibrary.simpleMessage("固定を解除"),
    "update": MessageLookupByLibrary.simpleMessage("更新"),
    "upload": MessageLookupByLibrary.simpleMessage("アップロード"),
    "uploadBandwidth": MessageLookupByLibrary.simpleMessage("アップロード帯域幅"),
    "url": MessageLookupByLibrary.simpleMessage("URL"),
    "urlTip": m134,
    "useHosts": MessageLookupByLibrary.simpleMessage("Hostsを使用"),
    "useSystemHosts": MessageLookupByLibrary.simpleMessage("システムのHostsを使用"),
    "usedTraffic": MessageLookupByLibrary.simpleMessage("使用済みトラフィック"),
    "userAgent": MessageLookupByLibrary.simpleMessage("User-Agent"),
    "username": MessageLookupByLibrary.simpleMessage("ユーザー名"),
    "value": MessageLookupByLibrary.simpleMessage("値"),
    "vibrantScheme": MessageLookupByLibrary.simpleMessage("ビブラント"),
    "view": MessageLookupByLibrary.simpleMessage("表示"),
    "virtualIpv4": MessageLookupByLibrary.simpleMessage("仮想 IPv4"),
    "vpnConfigChangeDetected": MessageLookupByLibrary.simpleMessage(
      "VPN関連の設定変更を検出しました",
    ),
    "vpnEnableDesc": MessageLookupByLibrary.simpleMessage(
      "VPN は VpnService でシステムの全トラフィックを自動的にルーティングします。",
    ),
    "vpnTip": MessageLookupByLibrary.simpleMessage("変更はVPNの再起動後に有効になります"),
    "webDAVConfiguration": MessageLookupByLibrary.simpleMessage("WebDAV設定"),
    "whitelistMode": MessageLookupByLibrary.simpleMessage("ホワイトリストモード"),
    "writeToSystem": MessageLookupByLibrary.simpleMessage("システムに書き込む"),
    "writeToSystemDesc": MessageLookupByLibrary.simpleMessage(
      "システムに書き込むを有効にするとシステムクロックも設定します。Android では無視されます。",
    ),
    "yearsAgo": m135,
    "yearsAgoShort": m136,
    "yes": MessageLookupByLibrary.simpleMessage("はい"),
    "zhCN": MessageLookupByLibrary.simpleMessage("簡体字中国語"),
  };
}
