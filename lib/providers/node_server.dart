import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart' show compute, mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

const _maxYamlFileBytes = 16 * 1024 * 1024;

String? formatNodeServerAddress(Map<Object?, Object?> proxy) {
  final rawServer = proxy['server']?.toString().trim() ?? '';
  if (rawServer.isNotEmpty) {
    return _joinServerAndPort(rawServer, proxy['port'], proxy['ports']);
  }
  final peers = proxy['peers'];
  if (peers is List && peers.length == 1 && peers.first is Map) {
    final peer = peers.first as Map<Object?, Object?>;
    final peerServer = peer['server']?.toString().trim() ?? '';
    if (peerServer.isNotEmpty) {
      return _joinServerAndPort(peerServer, peer['port'], peer['ports']);
    }
  }
  return null;
}

String _joinServerAndPort(String server, Object? rawPort, Object? rawPorts) {
  final portText = _extractPortText(rawPort) ?? _extractPortText(rawPorts);
  if (portText == null || portText.isEmpty) {
    return server;
  }
  if (server.contains(':') && !server.startsWith('[')) {
    return '[$server]:$portText';
  }
  return '$server:$portText';
}

String? _extractPortText(Object? value) {
  if (value is int && value > 0) {
    return value.toString();
  }
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) {
      return trimmed;
    }
  }
  return null;
}

Map<String, String> parseNodeServerMapFromYaml(String yamlContent) {
  final parsed = loadPlainYaml(yamlContent);
  if (parsed is! Map) {
    return const {};
  }
  final proxies = parsed['proxies'];
  if (proxies is! List) {
    return const {};
  }
  final result = <String, String>{};
  for (final item in proxies) {
    if (item is! Map) {
      continue;
    }
    final name = item['name']?.toString().trim() ?? '';
    if (name.isEmpty) {
      continue;
    }
    final address = formatNodeServerAddress(item);
    if (address != null && address.isNotEmpty) {
      result[name] = address;
    }
  }
  return result;
}

List<String> _extractProxyProviderPaths(
  String yamlContent,
  String homeDirPath,
) {
  try {
    final parsed = loadPlainYaml(yamlContent);
    if (parsed is! Map) {
      return const [];
    }
    final providers = parsed['proxy-providers'];
    if (providers is! Map) {
      return const [];
    }
    final seen = <String>{};
    final result = <String>[];
    for (final entry in providers.values) {
      if (entry is! Map) {
        continue;
      }
      final rawPath = entry['path']?.toString().trim() ?? '';
      if (rawPath.isEmpty) {
        continue;
      }
      final resolved = p.isAbsolute(rawPath)
          ? rawPath
          : p.join(homeDirPath, rawPath);
      if (seen.add(resolved)) {
        result.add(resolved);
      }
    }
    return result;
  } catch (_) {
    return const [];
  }
}

Map<String, String> _loadNodeServerMapTask(
  ({String configContent, List<String> providerContents}) payload,
) {
  final result = <String, String>{};
  for (final providerYaml in payload.providerContents) {
    try {
      result.addAll(parseNodeServerMapFromYaml(providerYaml));
    } catch (_) {}
  }
  try {
    result.addAll(parseNodeServerMapFromYaml(payload.configContent));
  } catch (_) {}
  return Map<String, String>.unmodifiable(result);
}

Future<String?> _readYamlIfSmall(File file) async {
  try {
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size <= 0 ||
        stat.size > _maxYamlFileBytes) {
      return null;
    }
    return await file.readAsString();
  } catch (_) {
    return null;
  }
}

final nodeServerProvider =
    NotifierProvider<NodeServerStore, Map<String, String>>(NodeServerStore.new);

class NodeServerStore extends Notifier<Map<String, String>> {
  String? _lastConfigKey;
  String? _lastSignature;
  int _generation = 0;

  @override
  Map<String, String> build() {
    ref.listen(currentProfileIdProvider, (_, _) {
      unawaited(_refresh(forceProviderCheck: true));
    });
    ref.listen(providersProvider, (_, _) {
      unawaited(_refresh(forceProviderCheck: true));
    });
    ref.listen(groupsProvider, (_, _) {
      unawaited(_refresh());
    });
    ref.listen(initProvider, (_, initialized) {
      if (initialized) {
        unawaited(_refresh(forceProviderCheck: true));
      }
    });
    ref.onDispose(() {
      _generation++;
    });
    if (ref.read(initProvider)) {
      unawaited(_refresh(forceProviderCheck: true));
    }
    return const {};
  }

  Future<void> _refresh({bool forceProviderCheck = false}) async {
    if (!ref.mounted || !ref.read(initProvider) || !AppPath.isInitialized) {
      return;
    }
    final generation = ++_generation;
    try {
      final homeDirPath = await appPath.homeDirPath;
      final configPath = await appPath.configFilePath;
      final configFile = File(configPath);
      final configStat = await configFile.stat();
      if (!ref.mounted || generation != _generation) {
        return;
      }
      if (configStat.type != FileSystemEntityType.file ||
          configStat.size <= 0 ||
          configStat.size > _maxYamlFileBytes) {
        _lastConfigKey = null;
        _lastSignature = null;
        if (state.isNotEmpty) {
          state = const {};
        }
        return;
      }
      final configMd5 = globalState.lastConfigMd5 ?? '';
      final configMtime = configStat.modified.microsecondsSinceEpoch;
      final configKey =
          '$configPath|$configMd5|$configMtime|${configStat.size}';
      if (!forceProviderCheck && configKey == _lastConfigKey) {
        return;
      }
      final configContent = await configFile.readAsString();
      if (!ref.mounted || generation != _generation) {
        return;
      }
      final providerPaths = _extractProxyProviderPaths(
        configContent,
        homeDirPath,
      );
      final signatureBuffer = StringBuffer(configKey);
      final providerFiles = <File>[];
      for (final path in providerPaths) {
        final file = File(path);
        providerFiles.add(file);
        try {
          final stat = await file.stat();
          final mtime = stat.modified.microsecondsSinceEpoch;
          signatureBuffer.write(
            '|$path:${stat.type.index}:$mtime:${stat.size}',
          );
        } catch (_) {
          signatureBuffer.write('|$path:missing');
        }
      }
      if (!ref.mounted || generation != _generation) {
        return;
      }
      final signature = signatureBuffer.toString();
      _lastConfigKey = configKey;
      if (signature == _lastSignature) {
        return;
      }
      final providerContents = <String>[];
      for (final file in providerFiles) {
        final content = await _readYamlIfSmall(file);
        if (content != null) {
          providerContents.add(content);
        }
      }
      if (!ref.mounted || generation != _generation) {
        return;
      }
      final next = await compute(_loadNodeServerMapTask, (
        configContent: configContent,
        providerContents: providerContents,
      ));
      if (!ref.mounted || generation != _generation) {
        return;
      }
      _lastSignature = signature;
      if (!mapEquals(next, state)) {
        state = next;
      }
    } catch (_) {}
  }
}
