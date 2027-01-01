import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import 'clash_config.dart';
import 'proxy_chain.dart';

part 'generated/profile.freezed.dart';
part 'generated/profile.g.dart';

typedef ValidateConfig =
    Future<String> Function(String path, String ageSecretKey);

@freezed
abstract class SubscriptionInfo with _$SubscriptionInfo {
  const factory SubscriptionInfo({
    @Default(0) int upload,
    @Default(0) int download,
    @Default(0) int total,
    @Default(0) int expire,
  }) = _SubscriptionInfo;

  factory SubscriptionInfo.fromJson(Map<String, Object?> json) =>
      _$SubscriptionInfoFromJson(json);

  factory SubscriptionInfo.formHString(String? info) {
    if (info == null) return const SubscriptionInfo();
    final Map<String, int> map = {};
    for (final field in info.split(';')) {
      final separator = field.indexOf('=');
      if (separator == -1) continue;
      final value = _parseCount(field.substring(separator + 1).trim());
      if (value != null) {
        map[field.substring(0, separator).trim().toLowerCase()] = value;
      }
    }
    return SubscriptionInfo(
      upload: map['upload'] ?? 0,
      download: map['download'] ?? 0,
      total: map['total'] ?? 0,
      expire: map['expire'] ?? 0,
    );
  }

  static int? _parseCount(String value) {
    final count = int.tryParse(value);
    if (count != null) return count;
    final decimal = double.tryParse(value);
    return decimal != null && decimal.isFinite ? decimal.truncate() : null;
  }
}

extension SubscriptionInfoExt on SubscriptionInfo {
  double? get usage =>
      total > 0 ? ((upload + download) / total).clamp(0.0, 1.0) : null;

  DateTime? get expireDate =>
      expire > 0 ? DateTime.fromMillisecondsSinceEpoch(expire * 1000) : null;
}

@freezed
abstract class ProfileGroupMember with _$ProfileGroupMember {
  const factory ProfileGroupMember({
    required int id,
    required GroupMemberKind kind,
    @Default('') String label,
    @Default('') String url,
    @Default('') String ageSecretKey,
    String? lastError,
  }) = _ProfileGroupMember;

  factory ProfileGroupMember.fromJson(Map<String, Object?> json) =>
      _$ProfileGroupMemberFromJson(json);
}

@freezed
abstract class Profile with _$Profile {
  const factory Profile({
    required int id,
    @Default(ProfileType.file) ProfileType type,
    @Default('') String label,
    String? currentGroupName,
    @Default('') String url,
    @Default('') String ageSecretKey,
    DateTime? lastUpdateDate,
    required Duration autoUpdateDuration,
    SubscriptionInfo? subscriptionInfo,
    @Default(true) bool autoUpdate,
    @Default({}) Map<String, String> selectedMap,
    @Default({}) Set<String> unfoldSet,
    @Default(ExtendType.standard) ExtendType extendType,
    int? scriptId,
    String? matchTarget,
    String? proxyFallbackGroup,
    int? order,
    @Default(ProfileOverrides())
    @JsonKey(fromJson: ProfileOverrides.safeFromJson)
    ProfileOverrides overrides,
    @JsonKey(fromJson: ProxyChainDefaults.safeFromNullableJson)
    ProxyChainDefaults? proxyChainDefaults,
    @Default([]) List<ProfileGroupMember> groupMembers,
  }) = _Profile;

  factory Profile.fromJson(Map<String, Object?> json) =>
      _$ProfileFromJson(json);

  factory Profile.normal({String? label, String url = ''}) {
    final id = snowflake.id;
    return Profile(
      type: url.isEmpty ? ProfileType.file : ProfileType.url,
      label: label ?? '',
      url: url,
      id: id,
      autoUpdateDuration: defaultUpdateDuration,
    );
  }

  factory Profile.custom({String? label}) {
    return Profile(
      id: snowflake.id,
      type: ProfileType.custom,
      label: label ?? '',
      lastUpdateDate: DateTime.now(),
      autoUpdate: false,
      autoUpdateDuration: defaultUpdateDuration,
    );
  }

  factory Profile.group({
    required String label,
    required List<ProfileGroupMember> members,
    String url = '',
    String ageSecretKey = '',
    bool autoUpdate = true,
  }) {
    final id = snowflake.id;
    return Profile(
      id: id,
      type: ProfileType.group,
      label: formatGroupProfileLabel(label),
      url: url,
      ageSecretKey: ageSecretKey,
      autoUpdate: autoUpdate,
      autoUpdateDuration: defaultUpdateDuration,
      groupMembers: members,
    );
  }
}

/// A profile leaving out one of the global rules its extension would add.
@freezed
abstract class DisabledRule with _$DisabledRule {
  const factory DisabledRule({required int profileId, required int ruleId}) =
      _DisabledRule;
}

extension ProfilesExt on List<Profile> {
  Profile? getProfile(int? profileId) {
    final index = indexWhere((profile) => profile.id == profileId);
    return index == -1 ? null : this[index];
  }

  Profile optimizeLabel(Profile profile) {
    return profile.copyWith(
      label: uniqueLabelFor(
        profile.label,
        fallback: profile.defaultLabel,
        taken: (label) =>
            any((item) => item.label == label && item.id != profile.id),
      ),
    );
  }
}

extension ProfileExtension on Profile {
  bool get isGroup => type == ProfileType.group;

  bool get realAutoUpdate =>
      (type == ProfileType.url || type == ProfileType.group) && autoUpdate;

  bool get hasRemoteGroupMembers =>
      groupMembers.any((member) => member.kind == GroupMemberKind.url);

  List<({int index, ProfileGroupMember member})> get groupFailedMembers => [
    for (var i = 0; i < groupMembers.length; i++)
      if (groupMembers[i].kind == GroupMemberKind.url &&
          groupMembers[i].lastError != null)
        (index: i, member: groupMembers[i]),
  ];

  String get realLabel => label.takeFirstValid([defaultLabel]);

  String get defaultLabel => url.webUri?.host ?? id.toString();

  String get fileName => '$id.yaml';

  String get updatingKey => 'profile_$id';

  Future<Profile?> checkAndUpdateAndCopy({
    required ValidateConfig validate,
    Future<String> Function(String yaml)? transformYaml,
    Future<void> Function(String tempPath)? validatePatchedPath,
  }) async {
    if (type != ProfileType.url) {
      return null;
    }
    final mFile = await _getFile(false);
    if (await mFile.exists()) {
      return null;
    }
    return update(
      validate: validate,
      transformYaml: transformYaml,
      validatePatchedPath: validatePatchedPath,
    );
  }

  Future<File> _getFile([bool autoCreate = true]) async {
    final path = await appPath.getProfilePath(id.toString());
    final file = File(path);
    final isExists = await file.exists();
    if (!isExists && autoCreate) {
      await DiskWriteCenter.instance.writeTextAtomic(file.path, '');
    }
    return file;
  }

  Future<File> get file async {
    return _getFile();
  }

  Future<Profile> update({
    required ValidateConfig validate,
    Future<String> Function(String yaml)? transformYaml,
    Future<void> Function(String tempPath)? validatePatchedPath,
  }) async {
    final response = await request.getFileResponseForUrl(url);
    final disposition = response.headers.value('content-disposition');
    final userinfo = response.headers.value('subscription-userinfo');
    final bytes = decompressUnlabeled(response.data ?? Uint8List(0));
    return copyWith(
      label: label.takeFirstValid([
        getFileNameForDisposition(disposition),
        defaultLabel,
      ]),
      subscriptionInfo: SubscriptionInfo.formHString(userinfo),
    ).saveFile(
      bytes,
      validate: validate,
      transformYaml: transformYaml,
      validatePatchedPath: validatePatchedPath,
    );
  }

  Future<Profile> saveFile(
    Uint8List bytes, {
    required ValidateConfig validate,
    Future<String> Function(String yaml)? transformYaml,
    Future<void> Function(String tempPath)? validatePatchedPath,
    bool saveRawBaseline = false,
  }) async {
    final path = await appPath.tempFilePath;
    final tempFile = File(path);
    try {
      await tempFile.safeWriteAsBytes(bytes);
      // Decrypt age and convert Base64/share-links before patching YAML.
      final message = await validate(path, ageSecretKey);
      if (message.isNotEmpty) {
        throw MessageException(message);
      }
      final plaintext = await tempFile.readAsString();
      final finalYaml = transformYaml == null
          ? plaintext
          : await transformYaml(plaintext);
      if (finalYaml != plaintext) {
        await tempFile.writeAsStringAtomically(finalYaml);
        final patchedMessage = await validate(path, ageSecretKey);
        if (patchedMessage.isNotEmpty) {
          throw MessageException(patchedMessage);
        }
      }
      if (validatePatchedPath != null) {
        await validatePatchedPath(path);
      }
      if (saveRawBaseline) {
        final rawFile = File(await appPath.getRawProfilePath(id.toString()));
        await rawFile.writeAsStringAtomically(plaintext);
      }
      final mFile = await file;
      await mFile.writeAsStringAtomically(finalYaml);
      return copyWith(lastUpdateDate: DateTime.now());
    } finally {
      await tempFile.safeDelete();
    }
  }
}
