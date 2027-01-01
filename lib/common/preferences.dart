import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/boot_record.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/system_dns.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

class Preferences {
  static Preferences? _instance;

  @visibleForTesting
  bool Function()? isAndroidOverride;

  @visibleForTesting
  Future<KernelKind?> Function()? androidKernelReader;

  Preferences._internal();

  factory Preferences() {
    _instance ??= Preferences._internal();
    return _instance!;
  }

  Future<bool> get isInit async {
    try {
      await database.kvGet('version');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<int> getVersion() async {
    try {
      final raw = await database.kvGet('version');
      if (raw == null) return 0;
      final decoded = json.decode(raw);
      return decoded is num ? decoded.toInt() : 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> setVersion(int version) async {
    await database.kvSet('version', json.encode(version));
  }

  Future<void> saveShareState(SharedState shareState) async {
    final encoded = json.encode(shareState);
    await database.kvSet('sharedState', encoded);
    if (Platform.isAndroid) {
      await service?.syncState(shareState);
    }
  }

  Future<Map<String, Object?>?> getConfigMap() async {
    try {
      final raw = await database.kvGet(configKey);
      if (raw == null) return null;
      final decoded = json.decode(raw);
      return decoded is Map<String, Object?>
          ? decoded
          : decoded is Map
          ? Map<String, Object?>.from(decoded)
          : null;
    } catch (e) {
      commonPrint.log(
        'getConfigMap error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<Map<String, Object?>?> getClashConfigMap() async {
    try {
      final raw = await database.kvGet(clashConfigKey);
      if (raw == null) return null;
      final decoded = json.decode(raw);
      return decoded is Map<String, Object?>
          ? decoded
          : decoded is Map
          ? Map<String, Object?>.from(decoded)
          : null;
    } catch (e) {
      commonPrint.log(
        'getClashConfigMap error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> clearClashConfig() async {
    try {
      await database.kvRemove(clashConfigKey);
    } catch (e) {
      commonPrint.log(
        'clearClashConfig error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<Config?> getConfig() async {
    final configMap = await getConfigMap();
    if (configMap == null) {
      return null;
    }
    return Config.fromJson(configMap);
  }

  Future<bool> saveConfig(Config config) async {
    try {
      await database.kvSet(configKey, json.encode(config));
      return true;
    } catch (e) {
      commonPrint.log(
        'saveConfig error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
  }

  Future<SystemDnsRecord?> getSystemDnsRecord() async {
    try {
      final raw = await database.kvGet(systemDnsRecordKey);
      if (raw == null) {
        return null;
      }
      return SystemDnsRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getSystemDnsRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> saveSystemDnsRecord(SystemDnsRecord record) async {
    await database.kvSet(systemDnsRecordKey, json.encode(record));
  }

  Future<void> clearSystemDnsRecord() async {
    await database.kvRemove(systemDnsRecordKey);
  }

  Future<BootRecord?> getBootRecord() async {
    try {
      final raw = await database.kvGet(bootRecordKey);
      if (raw == null) {
        return null;
      }
      return BootRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getBootRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> saveBootRecord(BootRecord record) async {
    await database.kvSet(bootRecordKey, json.encode(record));
  }

  Future<Map<String, Object?>> getAutoUpdateStateMap() async {
    try {
      final raw = await database.kvGet(autoUpdateStateKey);
      if (raw == null || raw.isEmpty) {
        return const {};
      }
      final decoded = json.decode(raw);
      if (decoded is! Map) {
        return const {};
      }
      return Map<String, Object?>.from(decoded);
    } catch (e) {
      commonPrint.log(
        'getAutoUpdateStateMap error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return const {};
    }
  }

  Future<void> saveAutoUpdateStateMap(Map<String, Object?> state) async {
    await database.kvSet(autoUpdateStateKey, json.encode(state));
  }

  Future<KernelKind> getActiveKernel() async {
    final isAndroid = isAndroidOverride?.call() ?? Platform.isAndroid;
    if (isAndroid) {
      try {
        final reader =
            androidKernelReader ??
            (() => service?.getActiveKernel() ?? Future.value(null));
        final kernel = await reader();
        if (kernel == null) {
          commonPrint.log(
            'getActiveKernel returned null on Android; falling back to mihomo',
            logLevel: LogLevel.warning,
          );
          return KernelKind.mihomo;
        }
        return kernel;
      } catch (e) {
        commonPrint.log(
          'getActiveKernel Android error ${e.toString()}',
          logLevel: LogLevel.error,
        );
        return KernelKind.mihomo;
      }
    }
    try {
      final raw = await database.kvGet(activeKernelPrefsKey);
      if (raw == null) {
        return KernelKind.mihomo;
      }
      final decoded = json.decode(raw);
      return KernelKind.parse(decoded is String ? decoded : raw);
    } catch (e) {
      commonPrint.log(
        'getActiveKernel error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return KernelKind.mihomo;
    }
  }

  Future<bool> setActiveKernel(KernelKind kind) async {
    final isAndroid = isAndroidOverride?.call() ?? Platform.isAndroid;
    if (isAndroid) {
      commonPrint.log(
        'setActiveKernel is not supported on Android; use restartAppWithKernel',
        logLevel: LogLevel.warning,
      );
      return false;
    }
    try {
      await database.kvSet(activeKernelPrefsKey, json.encode(kind.id));
      return true;
    } catch (e) {
      commonPrint.log(
        'setActiveKernel error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
  }

  AppAccessDisplayFilter? _decodeAppAccessDisplayFilter(String raw) {
    if (raw.isEmpty) {
      return null;
    }
    try {
      final decoded = json.decode(raw);
      return AppAccessDisplayFilter.tryParse(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<({AppAccessDisplayFilter filter, bool needsRepair})>
  readAppAccessDisplayFilter() async {
    try {
      final raw = await database.kvGet(appAccessDisplayFilterKey);
      if (raw == null) {
        return (filter: AppAccessDisplayFilter.all, needsRepair: false);
      }
      final parsed = _decodeAppAccessDisplayFilter(raw);
      if (parsed != null) {
        return (filter: parsed, needsRepair: false);
      }
      return (filter: AppAccessDisplayFilter.all, needsRepair: true);
    } catch (e) {
      commonPrint.log(
        'readAppAccessDisplayFilter error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return (filter: AppAccessDisplayFilter.all, needsRepair: false);
    }
  }

  Future<bool> setAppAccessDisplayFilter(AppAccessDisplayFilter filter) async {
    try {
      await database.kvSet(appAccessDisplayFilterKey, json.encode(filter.id));
      return true;
    } catch (e) {
      commonPrint.log(
        'setAppAccessDisplayFilter error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
  }

  Future<void> clearPreferences() async {
    try {
      await database.kvClearPrefix('');
    } catch (e) {
      commonPrint.log(
        'clearPreferences error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
    }
  }
}

final preferences = Preferences();
