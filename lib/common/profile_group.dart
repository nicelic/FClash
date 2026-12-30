import 'package:fl_clash/common/input_limits.dart';
import 'package:fl_clash/common/string.dart';
import 'package:fl_clash/models/proxy_chain.dart';
import 'package:rust_api/rust_api.dart';

const profileGroupLabelPrefix = '分组-';

const _excludedSubProxyTypes = {
  'direct',
  'reject',
  'reject-drop',
  'pass',
  'compatible',
};

const _excludedSubProxyNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
  'GLOBAL',
};

const _memberTagLength = 6;

String groupMemberTag(int memberId) {
  final encoded = memberId.abs().toRadixString(36);
  if (encoded.length <= _memberTagLength) {
    return encoded;
  }
  return encoded.substring(encoded.length - _memberTagLength);
}

String formatGroupProfileLabel(String name, {String fallback = ''}) {
  var trimmed = name.trim();
  while (trimmed.startsWith(profileGroupLabelPrefix)) {
    trimmed = trimmed.substring(profileGroupLabelPrefix.length).trimLeft();
  }
  final base = trimmed.isNotEmpty ? trimmed : fallback.trim();
  final combined = '$profileGroupLabelPrefix$base';
  return combined.take(TextInputLimits.name);
}

bool isExcludedGroupSubProxy(Map<String, dynamic> proxy) {
  final type = proxy['type'];
  if (type is String && _excludedSubProxyTypes.contains(type.toLowerCase())) {
    return true;
  }
  final name = proxy['name'];
  if (name is String) {
    final trimmed = name.trim();
    if (_excludedSubProxyNames.contains(trimmed) ||
        trimmed.startsWith(proxyChainDerivedPrefix)) {
      return true;
    }
  }
  return false;
}

typedef GroupLinkInput = ({String url, String ageSecretKey});

typedef MergeProfileGroupRequest = ({
  Map<String, dynamic> mainConfig,
  List<Map<String, dynamic>?> subConfigs,
  List<String>? subTags,
});

Future<Map<String, dynamic>> mergeProfileGroupConfigsTask(
  MergeProfileGroupRequest request,
) {
  return Future.value(
    mergeProfileGroupConfigs(
      mainConfig: request.mainConfig,
      subConfigs: request.subConfigs,
      subTags: request.subTags,
    ),
  );
}

Map<String, dynamic> mergeProfileGroupConfigs({
  required Map<String, dynamic> mainConfig,
  required List<Map<String, dynamic>?> subConfigs,
  List<String>? subTags,
}) {
  return RustProfileFfi.instance.mergeProfileGroupConfigs(
    mainConfig: mainConfig,
    subConfigs: subConfigs,
    subTags: subTags,
  );
}
