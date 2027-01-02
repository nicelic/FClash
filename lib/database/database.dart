import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:rust_api/rust_api.dart';

part 'converter.dart';

class IconRecord {
  const IconRecord({required this.url, required this.lastAccessed});

  final String url;
  final int lastAccessed;

  @override
  bool operator ==(Object other) =>
      other is IconRecord &&
      other.url == url &&
      other.lastAccessed == lastAccessed;

  @override
  int get hashCode => Object.hash(url, lastAccessed);
}

class DbSelectable<T> {
  const DbSelectable(this._fetch, this._changes);

  final Future<List<T>> Function() _fetch;
  final Stream<void> _changes;

  Future<List<T>> get() => _fetch();

  Future<T?> getSingleOrNull() async {
    final rows = await _fetch();
    return rows.isEmpty ? null : rows.first;
  }

  Future<T> getSingle() async {
    final rows = await _fetch();
    if (rows.isEmpty) {
      throw StateError('Expected a single row but query returned none');
    }
    return rows.first;
  }

  Stream<List<T>> watch() {
    return Stream<List<T>>.multi((controller) {
      StreamSubscription<void>? sub;
      var seen = 0;
      var latest = 0;
      var pumping = false;
      var cancelled = false;

      Future<void> pump() async {
        if (pumping || cancelled || controller.isClosed) {
          return;
        }
        pumping = true;
        try {
          while (!cancelled && seen < latest && !controller.isClosed) {
            seen = latest;
            final rows = await _fetch();
            if (!cancelled && !controller.isClosed) {
              controller.add(rows);
            }
          }
        } catch (error, stackTrace) {
          if (!cancelled && !controller.isClosed) {
            controller.addError(error, stackTrace);
          }
        } finally {
          pumping = false;
        }
      }

      latest++;
      unawaited(pump());
      sub = _changes.listen((_) {
        latest++;
        unawaited(pump());
      });
      controller.onCancel = () async {
        cancelled = true;
        await sub?.cancel();
        sub = null;
      };
    });
  }

  Stream<T?> watchSingleOrNull() =>
      watch().map((rows) => rows.isEmpty ? null : rows.first);

  Stream<T> watchSingle() => watch().map((rows) {
    if (rows.isEmpty) {
      throw StateError('Expected a single row but query returned none');
    }
    return rows.first;
  });

  DbSelectable<R> map<R>(R Function(T item) mapper) {
    return DbSelectable<R>(
      () async => (await _fetch()).map(mapper).toList(),
      _changes,
    );
  }
}

class DbBatch {
  final List<Future<void> Function()> _ops = [];

  void add(Future<void> Function() op) => _ops.add(op);
}

class DbTable<T> {
  const DbTable({
    required Future<void> Function(T item) onPut,
    required Future<void> Function(int id) onRemove,
    required Future<int> Function() onCount,
    required Stream<void> changes,
  }) : _onPut = onPut,
       _onRemove = onRemove,
       _onCount = onCount,
       _changes = changes;

  final Future<void> Function(T item) _onPut;
  final Future<void> Function(int id) _onRemove;
  final Future<int> Function() _onCount;
  final Stream<void> _changes;

  Future<void> put(T item) => _onPut(item);

  Future<void> removeById(int id) => _onRemove(id);

  DbSelectable<int> get count =>
      DbSelectable<int>(() async => [await _onCount()], _changes);
}

class Database {
  Database([AppDbBridge? bridge])
    : _openError = null,
      _bridgeFuture = bridge != null ? Future.value(bridge) : _openDefault();

  Database.memory()
    : _openError = null,
      _bridgeFuture = Future.value(AppDbBridge.openInMemory());

  @visibleForTesting
  Database.failing(Object error) : _openError = error, _bridgeFuture = null;

  final Object? _openError;
  final Future<AppDbBridge>? _bridgeFuture;
  final _serialQueue = SerialQueue(reentrant: true);
  bool _closing = false;
  bool _closed = false;
  Future<void>? _closeFuture;

  Future<T> runSerial<T>(Future<T> Function() action) {
    if ((_closed || _closing) && !_serialQueue.isInside) {
      return Future<T>.error(StateError('Database is closed'));
    }
    return _serialQueue.run(action);
  }

  @visibleForTesting
  final Set<String> brokenTables = {};

  Future<AppDbBridge> _writeBridge(String table) async {
    if (brokenTables.contains(table)) {
      throw Exception('Table $table is unavailable');
    }
    return _bridge;
  }

  final _profilesChanged = StreamController<void>.broadcast();
  final _scriptsChanged = StreamController<void>.broadcast();
  final _rulesChanged = StreamController<void>.broadcast();
  final _proxyGroupsChanged = StreamController<void>.broadcast();
  final _clashProvidersChanged = StreamController<void>.broadcast();
  final _customProxiesChanged = StreamController<void>.broadcast();
  final _proxyDialersChanged = StreamController<void>.broadcast();
  final _proxyChainsChanged = StreamController<void>.broadcast();
  final _protocolOverridesChanged = StreamController<void>.broadcast();
  final _iconSetsChanged = StreamController<void>.broadcast();

  static Future<AppDbBridge> _openDefault() async {
    final path = await appPath.databasePath;
    return AppDbBridge.open(path: path);
  }

  int get schemaVersion => dbSchemaVersionSync();

  Future<AppDbBridge> get _bridge async {
    if (_closed || (_closing && !_serialQueue.isInside)) {
      throw StateError('Database is closed');
    }
    if (_openError case final error?) {
      throw error;
    }
    return _bridgeFuture!;
  }

  void _emit(StreamController<void> controller) {
    if (!_closed && !controller.isClosed) {
      controller.add(null);
    }
  }

  void _emitAll() {
    _emit(_profilesChanged);
    _emit(_scriptsChanged);
    _emit(_rulesChanged);
    _emit(_proxyGroupsChanged);
    _emit(_clashProvidersChanged);
    _emit(_customProxiesChanged);
    _emit(_proxyDialersChanged);
    _emit(_proxyChainsChanged);
    _emit(_protocolOverridesChanged);
    _emit(_iconSetsChanged);
  }

  late final profilesDao = ProfilesDao(this);
  late final scriptsDao = ScriptsDao(this);
  late final rulesDao = RulesDao(this);
  late final proxyGroupsDao = ProxyGroupsDao(this);
  late final iconRecordsDao = IconRecordsDao(this);
  late final iconSetsDao = IconSetsDao(this);
  late final clashProvidersDao = ClashProvidersDao(this);
  late final customProxiesDao = CustomProxiesDao(this);
  late final proxyDialersDao = ProxyDialersDao(this);
  late final proxyChainsDao = ProxyChainsDao(this);
  late final protocolParamOverridesDao = ProtocolParamOverridesDao(this);

  late final profiles = DbTable<Profile>(
    onPut: profilesDao.put,
    onRemove: deleteProfile,
    onCount: () async => (await profilesDao.ids().get()).length,
    changes: _profilesChanged.stream,
  );
  late final scripts = DbTable<Script>(
    onPut: scriptsDao.put,
    onRemove: scriptsDao.del,
    onCount: () async => (await scriptsDao.ids().get()).length,
    changes: _scriptsChanged.stream,
  );
  late final clashProviders = DbTable<ClashProvider>(
    onPut: clashProvidersDao.put,
    onRemove: clashProvidersDao.del,
    onCount: () async => (await clashProvidersDao.query().get()).length,
    changes: _clashProvidersChanged.stream,
  );
  late final iconSets = DbTable<IconSet>(
    onPut: iconSetsDao.put,
    onRemove: iconSetsDao.del,
    onCount: () async => (await iconSetsDao.query().get()).length,
    changes: _iconSetsChanged.stream,
  );
  late final proxyGroups = DbTable<ProxyGroup>(
    onPut: proxyGroupsDao.put,
    onRemove: proxyGroupsDao.del,
    onCount: () async => 0,
    changes: _proxyGroupsChanged.stream,
  );
  late final customProxies = DbTable<CustomProxy>(
    onPut: customProxiesDao.put,
    onRemove: (id) => customProxiesDao.delAll([id]),
    onCount: () async => (await customProxiesDao.query().get()).length,
    changes: _customProxiesChanged.stream,
  );

  Future<T> transaction<T>(Future<T> Function() action) => runSerial(action);

  Future<void> batch(FutureOr<void> Function(DbBatch b) action) {
    return runSerial(() async {
      final collector = DbBatch();
      await action(collector);
      for (final op in collector._ops) {
        await op();
      }
    });
  }

  Future<void> close() {
    if (_serialQueue.isInside) {
      return Future<void>.error(
        StateError('Cannot close Database inside runSerial'),
      );
    }
    return _closeFuture ??= _closeInner();
  }

  Future<void> _closeInner() async {
    if (_closed) {
      return;
    }
    _closing = true;
    await _serialQueue.waitForIdle();
    if (_closed) {
      return;
    }
    _closed = true;
    await _profilesChanged.close();
    await _scriptsChanged.close();
    await _rulesChanged.close();
    await _proxyGroupsChanged.close();
    await _clashProvidersChanged.close();
    await _customProxiesChanged.close();
    await _proxyDialersChanged.close();
    await _proxyChainsChanged.close();
    await _protocolOverridesChanged.close();
    await _iconSetsChanged.close();
    try {
      final bridgeFuture = _bridgeFuture;
      if (bridgeFuture != null) {
        final bridge = await bridgeFuture;
        await bridge.close();
      }
    } catch (_) {}
  }

  Future<void> deleteProfile(int profileId) => runSerial(() async {
    final bridge = await _writeBridge('profiles');
    await bridge.deleteProfile(id: profileId);
    _emit(_profilesChanged);
    _emit(_rulesChanged);
    _emit(_proxyGroupsChanged);
    _emit(_proxyDialersChanged);
    _emit(_proxyChainsChanged);
    _emit(_protocolOverridesChanged);
  });

  Future<String?> kvGet(String key) async {
    final bridge = await _bridge;
    return bridge.kvGet(key: key);
  }

  Future<void> kvSet(String key, String valueJson) => runSerial(() async {
    final bridge = await _bridge;
    await bridge.kvSet(
      key: key,
      valueJson: valueJson,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
  });

  Future<void> kvRemove(String key) => runSerial(() async {
    final bridge = await _bridge;
    await bridge.kvRemove(key: key);
  });

  Future<void> kvClearPrefix(String prefix) => runSerial(() async {
    final bridge = await _bridge;
    await bridge.kvClearPrefix(prefix: prefix);
  });

  Future<Map<String, String>> kvGetAll() async {
    final bridge = await _bridge;
    final raw = json.decode(bridge.kvGetAllJson()) as Map<String, dynamic>;
    return {for (final e in raw.entries) e.key: e.value.toString()};
  }

  Future<List<Map<String, dynamic>>> seenProcessesListAll() async {
    final bridge = await _bridge;
    final raw = json.decode(await bridge.seenProcessesListAllJson()) as List;
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<void> seenProcessesUpsertBatch(
    List<Map<String, dynamic>> items, {
    int maxEntries = 65535,
  }) => runSerial(() async {
    if (items.isEmpty) {
      return;
    }
    final bridge = await _bridge;
    await bridge.seenProcessesUpsertBatchJson(
      itemsJson: json.encode(items),
      maxEntries: maxEntries,
    );
  });

  Future<void> seenProcessesReplaceAll(
    List<Map<String, dynamic>> items, {
    int maxEntries = 65535,
    String? suppressedKey,
    String? suppressedJson,
  }) => runSerial(() async {
    final bridge = await _bridge;
    if (suppressedKey != null) {
      await bridge.seenProcessesReplaceAllWithSuppressedJson(
        itemsJson: json.encode(items),
        maxEntries: maxEntries,
        suppressedKey: suppressedKey,
        suppressedJson: suppressedJson,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
      return;
    }
    await bridge.seenProcessesReplaceAllJson(
      itemsJson: json.encode(items),
      maxEntries: maxEntries,
    );
  });

  Future<void> clearAllTables() => runSerial(() async {
    final bridge = await _bridge;
    await bridge.clearAllTables();
    _emitAll();
  });

  Future<void> writeBackupZip({
    required String archivePath,
    required String configJson,
    required String homeDir,
    required List<String> entries,
  }) => runSerial(() async {
    final bridge = await _bridge;
    await bridge.writeBackupZipFile(
      archivePath: archivePath,
      configJson: configJson,
      homeDir: homeDir,
      entries: entries,
    );
  });

  Future<void> restore(
    List<Profile> profiles,
    List<Script> scripts,
    List<Rule> rules,
    List<DisabledRule> disabledRules,
    List<ProxyGroup> proxyGroups, {
    List<ClashProvider> clashProviders = const [],
    List<CustomProxy> customProxies = const [],
    List<ProxyDialer> proxyDialers = const [],
    List<ProxyChain> proxyChains = const [],
    List<ProtocolParamOverride> protocolParamOverrides = const [],
    bool isOverride = false,
  }) {
    return runSerial(
      () => _restoreInner(
        profiles,
        scripts,
        rules,
        disabledRules,
        proxyGroups,
        clashProviders: clashProviders,
        customProxies: customProxies,
        proxyDialers: proxyDialers,
        proxyChains: proxyChains,
        protocolParamOverrides: protocolParamOverrides,
        isOverride: isOverride,
      ),
    );
  }

  Future<void> _restoreInner(
    List<Profile> profiles,
    List<Script> scripts,
    List<Rule> rules,
    List<DisabledRule> disabledRules,
    List<ProxyGroup> proxyGroups, {
    List<ClashProvider> clashProviders = const [],
    List<CustomProxy> customProxies = const [],
    List<ProxyDialer> proxyDialers = const [],
    List<ProxyChain> proxyChains = const [],
    List<ProtocolParamOverride> protocolParamOverrides = const [],
    bool isOverride = false,
  }) async {
    if (profiles.isEmpty &&
        scripts.isEmpty &&
        rules.isEmpty &&
        disabledRules.isEmpty &&
        proxyGroups.isEmpty &&
        clashProviders.isEmpty &&
        customProxies.isEmpty &&
        proxyDialers.isEmpty &&
        proxyChains.isEmpty &&
        protocolParamOverrides.isEmpty) {
      return;
    }
    final bridge = await _bridge;
    final current =
        json.decode(await bridge.exportSnapshotJson()) as Map<String, dynamic>;
    final existingKv = current['kvSettings'] is Map
        ? Map<String, String>.from(current['kvSettings'] as Map)
        : <String, String>{};
    final existingIconSets = current['iconSets'] is List
        ? List<Map<String, dynamic>>.from(
            (current['iconSets'] as List).whereType<Map>().map(
              Map<String, dynamic>.from,
            ),
          )
        : <Map<String, dynamic>>[];

    final ruleKeys = indexing.generateNKeys(rules.length);
    final groupKeys = indexing.generateNKeys(proxyGroups.length);
    final incomingProfiles = [
      for (final (i, item) in profiles.indexed)
        _profileToMap(item, isOverride ? i : item.order),
    ];
    final incomingScripts = [for (final item in scripts) _scriptToMap(item)];
    final incomingRules = [
      for (final (i, item) in rules.indexed)
        _ruleToMap(item.copyWith(order: ruleKeys[i])),
    ];
    final incomingDisabled = [
      for (final item in disabledRules) _disabledRuleToMap(item),
    ];
    final incomingGroups = [
      for (final (i, item) in proxyGroups.indexed)
        _proxyGroupToMap(item, order: groupKeys[i]),
    ];
    final incomingProviders = [
      for (final item in clashProviders) _clashProviderToMap(item),
    ];
    final incomingCustomProxies = [
      for (final item in customProxies) _customProxyToMap(item),
    ];
    final incomingDialers = [
      for (final item in proxyDialers) _proxyDialerToMap(item),
    ];
    final incomingChains = [
      for (final item in proxyChains) _proxyChainToMap(item),
    ];
    final incomingOverrides = [
      for (final item in protocolParamOverrides) _protocolOverrideToMap(item),
    ];

    List<Map<String, dynamic>> mergeById(
      Object? existingRaw,
      List<Map<String, dynamic>> incoming,
    ) {
      if (isOverride) {
        return incoming;
      }
      final byId = <int, Map<String, dynamic>>{};
      if (existingRaw is List) {
        for (final entry in existingRaw) {
          if (entry is Map && entry['id'] is int) {
            byId[entry['id'] as int] = Map<String, dynamic>.from(entry);
          }
        }
      }
      for (final item in incoming) {
        byId[item['id'] as int] = item;
      }
      return byId.values.toList();
    }

    final mergedProfiles = mergeById(current['profiles'], incomingProfiles);
    final mergedScripts = mergeById(current['scripts'], incomingScripts);
    final mergedProviders = isOverride
        ? incomingProviders
        : mergeById(current['clashProviders'], incomingProviders);
    final mergedCustomProxies = mergeById(
      current['customProxies'],
      incomingCustomProxies,
    );
    final profileIds = {for (final p in mergedProfiles) p['id'] as int};
    final customProxyIds = {
      for (final p in mergedCustomProxies) p['id'] as int,
    };
    final mergedRules = mergeById(current['rules'], incomingRules)
        .where(
          (r) => r['profileId'] == null || profileIds.contains(r['profileId']),
        )
        .toList();
    final ruleIds = {for (final r in mergedRules) r['id'] as int};
    final mergedGroups = mergeById(
      current['proxyGroups'],
      incomingGroups,
    ).where((g) => profileIds.contains(g['profileId'])).toList();
    final mergedChains = mergeById(
      current['proxyChains'],
      incomingChains,
    ).where((c) => profileIds.contains(c['profileId'])).toList();
    final mergedOverrides = mergeById(
      current['protocolParamOverrides'],
      incomingOverrides,
    ).where((o) => profileIds.contains(o['profileId'])).toList();

    final disabledByKey = <(int, int), Map<String, dynamic>>{};
    if (!isOverride && current['disabledRules'] is List) {
      for (final raw in current['disabledRules'] as List) {
        if (raw is Map) {
          final m = Map<String, dynamic>.from(raw);
          disabledByKey[(m['profileId'] as int, m['ruleId'] as int)] = m;
        }
      }
    }
    for (final m in incomingDisabled) {
      disabledByKey[(m['profileId'] as int, m['ruleId'] as int)] = m;
    }
    final mergedDisabled = disabledByKey.values
        .where(
          (d) =>
              profileIds.contains(d['profileId']) &&
              ruleIds.contains(d['ruleId']),
        )
        .toList();

    final dialersByKey = <(int, int), Map<String, dynamic>>{};
    if (!isOverride && current['proxyDialers'] is List) {
      for (final raw in current['proxyDialers'] as List) {
        if (raw is Map) {
          final m = Map<String, dynamic>.from(raw);
          dialersByKey[(m['profileId'] as int, m['proxyId'] as int)] = m;
        }
      }
    }
    for (final m in incomingDialers) {
      dialersByKey[(m['profileId'] as int, m['proxyId'] as int)] = m;
    }
    final mergedDialers = dialersByKey.values
        .where(
          (d) =>
              profileIds.contains(d['profileId']) &&
              customProxyIds.contains(d['proxyId']),
        )
        .toList();

    final payload = {
      'profiles': mergedProfiles,
      'scripts': mergedScripts,
      'rules': mergedRules,
      'disabledRules': mergedDisabled,
      'proxyGroups': mergedGroups,
      'iconSets': existingIconSets,
      'clashProviders': mergedProviders,
      'customProxies': mergedCustomProxies,
      'proxyDialers': mergedDialers,
      'proxyChains': mergedChains,
      'protocolParamOverrides': mergedOverrides,
      'kvSettings': existingKv,
    };
    if (brokenTables.contains('profiles')) {
      throw Exception('Table profiles is unavailable');
    }
    await bridge.replaceAllDataJson(
      snapshotJson: json.encode(payload),
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    _emitAll();
  }
}

class ProfilesDao {
  ProfilesDao(this._db);

  final Database _db;

  DbSelectable<Profile> query() {
    return DbSelectable<Profile>(() async {
      final bridge = await _db._bridge;
      return _decodeProfilesJson(await bridge.listProfilesJson());
    }, _db._profilesChanged.stream);
  }

  Future<Profile?> get(int id) async {
    final all = await query().get();
    return all.firstWhereOrNull((p) => p.id == id);
  }

  DbSelectable<int> ids() {
    return DbSelectable<int>(() async {
      final bridge = await _db._bridge;
      return (await bridge.listProfileIds()).map((id) => id.toInt()).toList();
    }, _db._profilesChanged.stream);
  }

  DbSelectable<int> customIds() {
    return DbSelectable<int>(() async {
      final bridge = await _db._bridge;
      return (await bridge.listCustomProfileIds())
          .map((id) => id.toInt())
          .toList();
    }, _db._profilesChanged.stream);
  }

  DbSelectable<String> fileNames() => ids().map((id) => '$id.yaml');

  Future<void> put(Profile profile) => _db.runSerial(() async {
    final bridge = await _db._writeBridge('profiles');
    await bridge.upsertProfileJson(
      rowJson: json.encode(_profileToMap(profile, profile.order)),
    );
    _db._emit(_db._profilesChanged);
  });

  Future<void> putAll(Iterable<Profile> profiles) => _db.runSerial(() async {
    final list = profiles.toList();
    if (list.isEmpty) {
      return;
    }
    final bridge = await _db._writeBridge('profiles');
    await bridge.upsertProfilesBatchJson(
      rowsJson: json.encode([
        for (final profile in list) _profileToMap(profile, profile.order),
      ]),
    );
    _db._emit(_db._profilesChanged);
  });

  Future<void> setAll(Iterable<Profile> profiles) => _db.runSerial(() async {
    final list = profiles.toList();
    final bridge = await _db._writeBridge('profiles');
    await bridge.setAllProfilesJson(
      rowsJson: json.encode([
        for (final (i, profile) in list.indexed) _profileToMap(profile, i),
      ]),
    );
    _db._emitAll();
  });
}

class ScriptsDao {
  ScriptsDao(this._db);

  final Database _db;

  DbSelectable<Script> query() {
    return DbSelectable<Script>(() async {
      final bridge = await _db._bridge;
      final list = json.decode(await bridge.listScriptsJson()) as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _scriptFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._scriptsChanged.stream);
  }

  DbSelectable<Script> get(int scriptId) {
    return DbSelectable<Script>(() async {
      final all = await query().get();
      final match = all.firstWhereOrNull((s) => s.id == scriptId);
      return match == null ? const [] : [match];
    }, _db._scriptsChanged.stream);
  }

  DbSelectable<int> ids() {
    return DbSelectable<int>(() async {
      final bridge = await _db._bridge;
      return (await bridge.listScriptIds()).map((id) => id.toInt()).toList();
    }, _db._scriptsChanged.stream);
  }

  DbSelectable<String> fileNames() => ids().map((id) => '$id.js');

  Future<void> put(Script script) => _db.runSerial(() async {
    final bridge = await _db._writeBridge('scripts');
    await bridge.upsertScriptJson(rowJson: json.encode(_scriptToMap(script)));
    _db._emit(_db._scriptsChanged);
  });

  Future<void> putAll(Iterable<Script> scripts) => _db.runSerial(() async {
    final list = scripts.toList();
    if (list.isEmpty) {
      return;
    }
    final bridge = await _db._writeBridge('scripts');
    await bridge.upsertScriptsBatchJson(
      rowsJson: json.encode([for (final script in list) _scriptToMap(script)]),
    );
    _db._emit(_db._scriptsChanged);
  });

  Future<void> del(int id) => _db.runSerial(() async {
    final bridge = await _db._writeBridge('scripts');
    await bridge.deleteScript(id: id);
    _db._emit(_db._scriptsChanged);
  });
}

class RulesDao {
  RulesDao(this._db);

  final Database _db;

  DbSelectable<Rule> queryGlobalRules() => _ownedBy(null);

  DbSelectable<Rule> queryProfileRules(int profileId) => _ownedBy(profileId);

  DbSelectable<int> profileRulesCount(int profileId) {
    return DbSelectable<int>(() async {
      final rules = await queryProfileRules(profileId).get();
      return [rules.length];
    }, _db._rulesChanged.stream);
  }

  DbSelectable<int> queryDisabledRuleIds(int profileId) {
    return DbSelectable<int>(() async {
      final bridge = await _db._bridge;
      return (await bridge.listDisabledRuleIds(
        profileId: profileId,
      )).map((id) => id.toInt()).toList();
    }, _db._rulesChanged.stream);
  }

  DbSelectable<Rule> queryAddedRules(int profileId) {
    return DbSelectable<Rule>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listAddedRulesJson(profileId: profileId))
              as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _ruleFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._rulesChanged.stream);
  }

  DbSelectable<Rule> _ownedBy(int? profileId) {
    return DbSelectable<Rule>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listRulesJson(profileId: profileId))
              as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _ruleFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._rulesChanged.stream);
  }

  Future<void> putRule(Rule rule, {int? profileId}) => _db.runSerial(() async {
    final bridge = await _db._writeBridge('rules');
    await bridge.upsertRuleJson(
      rowJson: json.encode(_ruleToMap(rule, profileId: profileId)),
    );
    _db._emit(_db._rulesChanged);
  });

  Future<void> order({required int ruleId, required String order}) =>
      _db.runSerial(() async {
        final bridge = await _db._writeBridge('rules');
        await bridge.updateRuleOrdersJson(
          entriesJson: json.encode([
            [ruleId, order],
          ]),
        );
        _db._emit(_db._rulesChanged);
      });

  Future<void> delRules(Iterable<int> ruleIds) {
    final list = ruleIds.toList();
    if (list.isEmpty) {
      return Future.value();
    }
    return _db.runSerial(() async {
      final bridge = await _db._writeBridge('rules');
      await bridge.delRules(ids: Int64List.fromList(list));
      _db._emit(_db._rulesChanged);
    });
  }

  void setProfileRulesWithBatch(
    int profileId,
    DbBatch b,
    Iterable<Rule> rules,
  ) {
    final list = rules.toList();
    b.add(() async {
      final bridge = await _db._bridge;
      final keys = indexing.generateNKeys(list.length);
      final rows = [
        for (final (i, item) in list.indexed)
          _ruleToMap(item.copyWith(order: keys[i]), profileId: profileId),
      ];
      await bridge.setRulesForProfileJson(
        profileId: profileId,
        rowsJson: json.encode(rows),
      );
      _db._emit(_db._rulesChanged);
    });
  }

  Future<void> putDisabled(int profileId, int ruleId) =>
      _db.runSerial(() async {
        final bridge = await _db._writeBridge('disabled_rules');
        await bridge.setRuleDisabled(
          profileId: profileId,
          ruleId: ruleId,
          disabled: true,
        );
        _db._emit(_db._rulesChanged);
      });

  Future<void> delDisabled(int profileId, int ruleId) =>
      _db.runSerial(() async {
        final bridge = await _db._writeBridge('disabled_rules');
        await bridge.setRuleDisabled(
          profileId: profileId,
          ruleId: ruleId,
          disabled: false,
        );
        _db._emit(_db._rulesChanged);
      });

  Future<void> renameRuleTarget(
    int profileId, {
    required String oldName,
    required String newName,
  }) => _db.runSerial(() async {
    final rules = await queryProfileRules(profileId).get();
    final updated = [
      for (final rule in rules)
        if (rule.ruleTarget == oldName) rule.copyWith(ruleTarget: newName),
    ];
    if (updated.isEmpty) {
      return;
    }
    final bridge = await _db._writeBridge('rules');
    await bridge.upsertRulesBatchJson(
      rowsJson: json.encode([
        for (final rule in updated) _ruleToMap(rule, profileId: profileId),
      ]),
    );
    _db._emit(_db._rulesChanged);
  });

  Future<Map<int, Set<String>>> targetsNaming(Set<String> names) async {
    if (names.isEmpty) {
      return const {};
    }
    final bridge = await _db._bridge;
    final profileIds = await bridge.listProfileIds();
    final result = <int, Set<String>>{};
    for (final rawPid in profileIds) {
      final pid = rawPid.toInt();
      final rules = await queryProfileRules(pid).get();
      for (final rule in rules) {
        final target = rule.ruleTarget;
        if (target != null && names.contains(target)) {
          result.putIfAbsent(pid, () => {}).add(target);
        }
      }
    }
    return result;
  }

  Future<int> renameRuleProvider(
    Iterable<int> profileIds, {
    required String oldName,
    required String newName,
  }) {
    if (profileIds.isEmpty) {
      return Future.value(0);
    }
    return _db.runSerial(() async {
      final changed = <Map<String, dynamic>>[];
      for (final pid in profileIds) {
        final rules = await queryProfileRules(pid).get();
        for (final rule in rules) {
          if (rule.ruleAction == RuleAction.RULE_SET &&
              rule.ruleProvider == oldName) {
            changed.add(
              _ruleToMap(rule.copyWith(ruleProvider: newName), profileId: pid),
            );
          } else if (rule.ruleAction.nestsRules &&
              rule.ruleSets.contains(oldName)) {
            final next = rule.renamedRuleSets({oldName: newName});
            changed.add(_ruleToMap(next, profileId: pid));
          }
        }
      }
      if (changed.isEmpty) {
        return 0;
      }
      final bridge = await _db._writeBridge('rules');
      await bridge.upsertRulesBatchJson(rowsJson: json.encode(changed));
      _db._emit(_db._rulesChanged);
      return changed.length;
    });
  }

  Future<Set<int>> profileIdsUsingRuleProvider(String provider) async {
    final bridge = await _db._bridge;
    final customIds = await bridge.listCustomProfileIds();
    final result = <int>{};
    for (final rawPid in customIds) {
      final pid = rawPid.toInt();
      final rules = await queryProfileRules(pid).get();
      if (rules.any((rule) => rule.ruleSets.contains(provider))) {
        result.add(pid);
      }
    }
    return result;
  }
}

class ProxyGroupsDao {
  ProxyGroupsDao(this._db);

  final Database _db;

  DbSelectable<ProxyGroup> query(int profileId) {
    return DbSelectable<ProxyGroup>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listProxyGroupsJson(profileId: profileId))
              as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _proxyGroupFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._proxyGroupsChanged.stream);
  }

  DbSelectable<int> count(int profileId) {
    return DbSelectable<int>(() async {
      return [(await query(profileId).get()).length];
    }, _db._proxyGroupsChanged.stream);
  }

  Future<void> put(ProxyGroup group, {int? profileId}) =>
      _db.runSerial(() async {
        final bridge = await _db._writeBridge('proxy_groups');
        await bridge.upsertProxyGroupJson(
          rowJson: json.encode(_proxyGroupToMap(group, profileId: profileId)),
        );
        _db._emit(_db._proxyGroupsChanged);
      });

  Future<void> del(int id) => _db.runSerial(() async {
    final bridge = await _db._writeBridge('proxy_groups');
    await bridge.deleteProxyGroup(id: id);
    _db._emit(_db._proxyGroupsChanged);
  });

  Future<void> delAll(Iterable<int> ids) {
    final list = ids.toList();
    if (list.isEmpty) {
      return Future.value();
    }
    return _db.runSerial(() async {
      final bridge = await _db._writeBridge('proxy_groups');
      await bridge.delProxyGroups(ids: Int64List.fromList(list));
      _db._emit(_db._proxyGroupsChanged);
    });
  }

  Future<void> order(
    int profileId, {
    required ProxyGroup proxyGroup,
    required String order,
  }) async {
    await put(proxyGroup.copyWith(order: order), profileId: profileId);
  }

  Future<void> rewrite(
    Iterable<ProxyGroup> groups,
    ProxyGroup Function(ProxyGroup group) rewrite,
  ) => _db.runSerial(() async {
    final changed = <Map<String, dynamic>>[];
    for (final group in groups) {
      final next = rewrite(group);
      if (next != group) {
        changed.add(_proxyGroupToMap(next));
      }
    }
    if (changed.isEmpty) {
      return;
    }
    final bridge = await _db._writeBridge('proxy_groups');
    await bridge.upsertProxyGroupsBatchJson(rowsJson: json.encode(changed));
    _db._emit(_db._proxyGroupsChanged);
  });

  DbSelectable<String> names({int? except}) {
    return DbSelectable<String>(() async {
      final bridge = await _db._bridge;
      return bridge.proxyGroupNames(exceptProfileId: except);
    }, _db._proxyGroupsChanged.stream);
  }

  Future<Set<int>> profileIdsUsing(String provider) async {
    final bridge = await _db._bridge;
    return (await bridge.proxyGroupsProfileIdsUsing(
      provider: provider,
    )).map((id) => id.toInt()).toSet();
  }

  Future<void> renameUse(
    Iterable<int> profileIds, {
    required String oldName,
    required String newName,
  }) {
    if (profileIds.isEmpty) {
      return Future.value();
    }
    return _db.runSerial(() async {
      final changed = <Map<String, dynamic>>[];
      for (final pid in profileIds) {
        final groups = await query(pid).get();
        for (final group in groups) {
          final use = group.use;
          if (use == null || !use.contains(oldName)) {
            continue;
          }
          final nextUse = [
            for (final item in use) item == oldName ? newName : item,
          ];
          final usePos = group.usePosition;
          final nextPos = usePos?.containsKey(oldName) == true
              ? {
                  for (final e in usePos!.entries)
                    e.key == oldName ? newName : e.key: e.value,
                }
              : usePos;
          final updated = group.copyWith(use: nextUse, usePosition: nextPos);
          changed.add(_proxyGroupToMap(updated, profileId: pid));
        }
      }
      if (changed.isEmpty) {
        return;
      }
      final bridge = await _db._writeBridge('proxy_groups');
      await bridge.upsertProxyGroupsBatchJson(rowsJson: json.encode(changed));
      _db._emit(_db._proxyGroupsChanged);
    });
  }

  void setProfileGroupsWithBatch(
    int profileId,
    DbBatch b,
    Iterable<ProxyGroup> proxyGroups,
  ) {
    final list = proxyGroups.toList();
    b.add(() async {
      final bridge = await _db._bridge;
      await bridge.setProxyGroupsForProfileJson(
        profileId: profileId,
        rowsJson: json.encode([
          for (final item in list) _proxyGroupToMap(item, profileId: profileId),
        ]),
      );
      _db._emit(_db._proxyGroupsChanged);
    });
  }
}

class ClashProvidersDao {
  ClashProvidersDao(this._db);

  final Database _db;

  DbSelectable<ClashProvider> query() {
    return DbSelectable<ClashProvider>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listClashProvidersJson()) as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map)
            _clashProviderFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._clashProvidersChanged.stream);
  }

  DbSelectable<String> fileNames() {
    return query().map((item) => item.fileName);
  }

  Future<void> put(ClashProvider provider) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.upsertClashProviderJson(
      rowJson: json.encode(_clashProviderToMap(provider)),
    );
    _db._emit(_db._clashProvidersChanged);
  });

  Future<void> putAll(Iterable<ClashProvider> items) => _db.runSerial(() async {
    final list = items.toList();
    if (list.isEmpty) {
      return;
    }
    final bridge = await _db._writeBridge('clash_providers');
    await bridge.upsertClashProvidersBatchJson(
      rowsJson: json.encode([
        for (final item in list) _clashProviderToMap(item),
      ]),
    );
    _db._emit(_db._clashProvidersChanged);
  });

  Future<void> del(int id) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.deleteClashProvider(id: id);
    _db._emit(_db._clashProvidersChanged);
  });
}

class CustomProxiesDao {
  CustomProxiesDao(this._db);

  final Database _db;

  DbSelectable<CustomProxy> query() {
    return DbSelectable<CustomProxy>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listCustomProxiesJson()) as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _customProxyFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._customProxiesChanged.stream);
  }

  Future<void> put(CustomProxy proxy) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.upsertCustomProxyJson(
      rowJson: json.encode(_customProxyToMap(proxy)),
    );
    _db._emit(_db._customProxiesChanged);
  });

  Future<void> order({
    required CustomProxy proxy,
    required String order,
  }) async {
    await put(proxy.copyWith(order: order));
  }

  void putAllWithBatch(DbBatch b, Iterable<CustomProxy> items) {
    final list = items.toList();
    b.add(() async {
      final bridge = await _db._bridge;
      await bridge.upsertCustomProxiesBatchJson(
        rowsJson: json.encode([
          for (final item in list) _customProxyToMap(item),
        ]),
      );
      _db._emit(_db._customProxiesChanged);
    });
  }

  Future<void> delAll(Iterable<int> ids) {
    final list = ids.toList();
    if (list.isEmpty) {
      return Future.value();
    }
    return _db.runSerial(() async {
      final bridge = await _db._bridge;
      await bridge.delCustomProxies(ids: Int64List.fromList(list));
      _db._emit(_db._customProxiesChanged);
      _db._emit(_db._proxyDialersChanged);
    });
  }
}

class ProxyDialersDao {
  ProxyDialersDao(this._db);

  final Database _db;

  DbSelectable<ProxyDialer> query(int profileId) {
    return DbSelectable<ProxyDialer>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listProxyDialersJson(profileId: profileId))
              as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _proxyDialerFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._proxyDialersChanged.stream);
  }

  Future<void> set(int profileId, int proxyId, String? target) =>
      _db.runSerial(() async {
        final bridge = await _db._bridge;
        await bridge.setProxyDialer(
          profileId: profileId,
          proxyId: proxyId,
          target: target,
        );
        _db._emit(_db._proxyDialersChanged);
      });

  void setProfileDialersWithBatch(
    int profileId,
    DbBatch b,
    Map<int, String> dialers,
  ) {
    b.add(() async {
      final bridge = await _db._bridge;
      await bridge.setProxyDialersForProfileJson(
        profileId: profileId,
        rowsJson: json.encode([
          for (final entry in dialers.entries)
            {
              'profileId': profileId,
              'proxyId': entry.key,
              'target': entry.value,
            },
        ]),
      );
      _db._emit(_db._proxyDialersChanged);
    });
  }

  Future<void> renameTarget(
    int profileId, {
    required String oldName,
    required String newName,
  }) => _db.runSerial(() async {
    final items = await query(profileId).get();
    final updated = [
      for (final item in items)
        if (item.target == oldName) item.copyWith(target: newName) else item,
    ];
    final bridge = await _db._bridge;
    await bridge.setProxyDialersForProfileJson(
      profileId: profileId,
      rowsJson: json.encode([
        for (final item in updated) _proxyDialerToMap(item),
      ]),
    );
    _db._emit(_db._proxyDialersChanged);
  });

  Future<Map<int, Set<String>>> targetsNaming(Set<String> names) async {
    if (names.isEmpty) {
      return const {};
    }
    final bridge = await _db._bridge;
    final raw =
        json.decode(
              await bridge.proxyDialersTargetsNamingJson(names: names.toList()),
            )
            as Map<String, dynamic>;
    return {
      for (final e in raw.entries)
        int.parse(e.key): {for (final v in (e.value as List)) v.toString()},
    };
  }
}

class ProxyChainsDao {
  ProxyChainsDao(this._db);

  final Database _db;

  DbSelectable<ProxyChain> query(int profileId) {
    return DbSelectable<ProxyChain>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listProxyChainsJson(profileId: profileId))
              as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _proxyChainFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._proxyChainsChanged.stream);
  }

  DbSelectable<ProxyChain> queryAll() {
    return DbSelectable<ProxyChain>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listAllProxyChainsJson()) as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _proxyChainFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._proxyChainsChanged.stream);
  }

  Future<void> put(ProxyChain chain) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.upsertProxyChainJson(
      rowJson: json.encode(_proxyChainToMap(chain)),
    );
    _db._emit(_db._proxyChainsChanged);
  });

  Future<void> del(int id) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.deleteProxyChain(id: id);
    _db._emit(_db._proxyChainsChanged);
  });

  void setProfileChainsWithBatch(
    int profileId,
    DbBatch b,
    List<ProxyChain> items,
  ) {
    b.add(() async {
      final bridge = await _db._bridge;
      await bridge.setProxyChainsForProfileJson(
        profileId: profileId,
        rowsJson: json.encode([
          for (final (i, item) in items.indexed)
            _proxyChainToMap(item.copyWith(profileId: profileId, order: i)),
        ]),
      );
      _db._emit(_db._proxyChainsChanged);
    });
  }
}

class ProtocolParamOverridesDao {
  ProtocolParamOverridesDao(this._db);

  final Database _db;

  DbSelectable<ProtocolParamOverride> query(int profileId) {
    return DbSelectable<ProtocolParamOverride>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(
                await bridge.listProtocolParamOverridesJson(
                  profileId: profileId,
                ),
              )
              as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map)
            _protocolOverrideFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._protocolOverridesChanged.stream);
  }

  DbSelectable<ProtocolParamOverride> queryAll() {
    return DbSelectable<ProtocolParamOverride>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listAllProtocolParamOverridesJson())
              as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map)
            _protocolOverrideFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._protocolOverridesChanged.stream);
  }

  Future<void> put(ProtocolParamOverride item) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.upsertProtocolParamOverrideJson(
      rowJson: json.encode(_protocolOverrideToMap(item)),
    );
    _db._emit(_db._protocolOverridesChanged);
  });

  Future<void> del(int id) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.deleteProtocolParamOverride(id: id);
    _db._emit(_db._protocolOverridesChanged);
  });
}

class IconRecordsDao {
  IconRecordsDao(this._db);

  final Database _db;
  final int maxCapacity = 1000;

  Future<IconRecord?> get(String url) async {
    final bridge = await _db._bridge;
    final ts = await bridge.iconRecordGet(
      url: url,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    return ts == null ? null : IconRecord(url: url, lastAccessed: ts);
  }

  Future<void> put(String url) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.iconRecordPut(
      url: url,
      nowMs: DateTime.now().millisecondsSinceEpoch,
      maxCapacity: maxCapacity,
    );
  });

  Future<void> del(String url) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.iconRecordDelete(url: url);
  });

  Future<List<IconRecord>> query(String query) async {
    final bridge = await _db._bridge;
    final list =
        json.decode(bridge.iconRecordQueryJson(query: query)) as List<dynamic>;
    return [
      for (final item in list)
        if (item is Map)
          IconRecord(
            url: item['url'] as String,
            lastAccessed: (item['lastAccessed'] as num).toInt(),
          ),
    ];
  }
}

class IconSetsDao {
  IconSetsDao(this._db);

  final Database _db;

  DbSelectable<IconSet> query() {
    return DbSelectable<IconSet>(() async {
      final bridge = await _db._bridge;
      final list =
          json.decode(await bridge.listIconSetsJson()) as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) _iconSetFromMap(Map<String, dynamic>.from(item)),
      ];
    }, _db._iconSetsChanged.stream);
  }

  Future<void> put(IconSet iconSet) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.upsertIconSetJson(
      rowJson: json.encode(_iconSetToMap(iconSet)),
    );
    _db._emit(_db._iconSetsChanged);
  });

  Future<void> putAll(Iterable<IconSet> items) => _db.runSerial(() async {
    final list = items.toList();
    if (list.isEmpty) {
      return;
    }
    final bridge = await _db._bridge;
    await bridge.upsertIconSetsBatchJson(
      rowsJson: json.encode([for (final item in list) _iconSetToMap(item)]),
    );
    _db._emit(_db._iconSetsChanged);
  });

  Future<void> del(int id) => _db.runSerial(() async {
    final bridge = await _db._bridge;
    await bridge.deleteIconSet(id: id);
    _db._emit(_db._iconSetsChanged);
  });
}

const _stringMapConverter = StringMapConverter();
const _stringListConverter = StringListConverter();
const _stringListListConverter = StringListListConverter();
const _stringSetConverter = StringSetConverter();
const _jsonMapConverter = JsonMapConverter();
const _iconSetIconsConverter = IconSetIconsConverter();

const _proxyGroupColumnKeys = {
  'profileId',
  'id',
  'name',
  'type',
  'proxies',
  'use',
  'order',
};

List<Profile> _decodeProfilesJson(String raw) {
  final list = json.decode(raw) as List<dynamic>;
  final result = <Profile>[];
  for (final item in list) {
    if (item is! Map) continue;
    try {
      result.add(_profileFromMap(Map<String, dynamic>.from(item)));
    } catch (error) {
      commonPrint.log(
        'Skipped unreadable profiles row: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }
  return result;
}

Map<String, dynamic> _profileToMap(Profile p, int? order) => {
  'id': p.id,
  'type': p.type.name,
  'label': p.label,
  'currentGroupName': p.currentGroupName,
  'url': p.url,
  'ageSecretKey': p.ageSecretKey.isEmpty ? null : p.ageSecretKey,
  'lastUpdateDate': p.lastUpdateDate?.millisecondsSinceEpoch,
  'extendType': p.extendType.name,
  'scriptId': p.scriptId,
  'matchTarget': p.matchTarget,
  'proxyFallbackGroup': p.proxyFallbackGroup,
  'autoUpdateDurationMillis': p.autoUpdateDuration.inMilliseconds,
  'subscriptionInfo': p.subscriptionInfo == null
      ? null
      : json.encode(p.subscriptionInfo!.toJson()),
  'autoUpdate': p.autoUpdate,
  'selectedMap': _stringMapConverter.toSql(p.selectedMap),
  'unfoldSet': _stringSetConverter.toSql(p.unfoldSet),
  'order': order,
  'overrides': p.overrides == const ProfileOverrides()
      ? null
      : json.encode(p.overrides.toJson()),
  'proxyChainDefaults': p.proxyChainDefaults == null
      ? null
      : json.encode(p.proxyChainDefaults!.toJson()),
  'groupMembers': p.groupMembers.isEmpty
      ? null
      : json.encode([for (final m in p.groupMembers) m.toJson()]),
};

Profile _profileFromMap(Map<String, dynamic> m) {
  final subRaw = m['subscriptionInfo'] as String?;
  final ovRaw = m['overrides'] as String?;
  final cdRaw = m['proxyChainDefaults'] as String?;
  final gmRaw = m['groupMembers'] as String?;
  final lastUpdateMs = (m['lastUpdateDate'] as num?)?.toInt();
  return Profile(
    id: (m['id'] as num).toInt(),
    type: ProfileType.values.byName(m['type'] as String),
    label: m['label'] as String,
    currentGroupName: m['currentGroupName'] as String?,
    url: m['url'] as String,
    ageSecretKey: (m['ageSecretKey'] as String?) ?? '',
    lastUpdateDate: lastUpdateMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(lastUpdateMs),
    extendType: ExtendType.values.byName(m['extendType'] as String),
    scriptId: (m['scriptId'] as num?)?.toInt(),
    matchTarget: m['matchTarget'] as String?,
    proxyFallbackGroup: m['proxyFallbackGroup'] as String?,
    autoUpdateDuration: Duration(
      milliseconds: (m['autoUpdateDurationMillis'] as num).toInt(),
    ),
    subscriptionInfo: subRaw == null
        ? null
        : decodeOrRestoreDefault(
            'subscription info',
            () => SubscriptionInfo.fromJson(json.decode(subRaw)),
            () => null,
          ),
    autoUpdate: m['autoUpdate'] as bool,
    selectedMap: _stringMapConverter.fromSql(m['selectedMap'] as String),
    unfoldSet: _stringSetConverter.fromSql(m['unfoldSet'] as String),
    order: (m['order'] as num?)?.toInt(),
    overrides: ovRaw == null
        ? const ProfileOverrides()
        : decodeOrRestoreDefault(
            'profile overrides',
            () => ProfileOverrides.safeFromJson(json.decode(ovRaw)),
            () => const ProfileOverrides(),
          ),
    proxyChainDefaults: cdRaw == null
        ? null
        : decodeOrRestoreDefault(
            'proxy chain defaults',
            () => ProxyChainDefaults.safeFromNullableJson(
              Map<String, Object?>.from(json.decode(cdRaw) as Map),
            ),
            () => null,
          ),
    groupMembers: gmRaw == null
        ? const []
        : decodeOrRestoreDefault('profile group members', () {
            final decoded = json.decode(gmRaw);
            if (decoded is! List) return const <ProfileGroupMember>[];
            return [
              for (final item in decoded)
                if (item is Map)
                  ProfileGroupMember.fromJson(Map<String, Object?>.from(item)),
            ];
          }, () => const <ProfileGroupMember>[]),
  );
}

Map<String, dynamic> _scriptToMap(Script s) => {
  'id': s.id,
  'label': s.label,
  'lastUpdateTime': s.lastUpdateTime.millisecondsSinceEpoch,
  'url': s.url,
  'order': s.order,
};

Script _scriptFromMap(Map<String, dynamic> m) => Script(
  id: (m['id'] as num).toInt(),
  label: m['label'] as String,
  lastUpdateTime: DateTime.fromMillisecondsSinceEpoch(
    (m['lastUpdateTime'] as num).toInt(),
  ),
  url: m['url'] as String?,
  order: (m['order'] as num?)?.toInt(),
);

Map<String, dynamic> _ruleToMap(Rule r, {int? profileId}) => {
  'id': r.id,
  'profileId': profileId ?? r.profileId,
  'ruleAction': r.ruleAction.name,
  'content': r.content,
  'ruleTarget': r.ruleTarget,
  'ruleProvider': r.ruleProvider,
  'subRule': r.subRule,
  'noResolve': r.noResolve,
  'src': r.src,
  'order': r.order,
};

Rule _ruleFromMap(Map<String, dynamic> m) => Rule(
  id: (m['id'] as num).toInt(),
  profileId: (m['profileId'] as num?)?.toInt(),
  ruleAction: RuleAction.values.byName(m['ruleAction'] as String),
  content: m['content'] as String?,
  ruleTarget: m['ruleTarget'] as String?,
  ruleProvider: m['ruleProvider'] as String?,
  subRule: m['subRule'] as String?,
  noResolve: (m['noResolve'] as bool?) ?? false,
  src: (m['src'] as bool?) ?? false,
  order: m['order'] as String?,
);

Map<String, dynamic> _disabledRuleToMap(DisabledRule d) => {
  'profileId': d.profileId,
  'ruleId': d.ruleId,
};

Map<String, dynamic> _proxyGroupToMap(
  ProxyGroup g, {
  int? profileId,
  String? order,
}) => {
  'id': g.id,
  'profileId': g.profileId ?? profileId,
  'name': g.name,
  'type': g.type.value,
  'proxies': g.proxies == null ? null : _stringListConverter.toSql(g.proxies!),
  'use': g.use == null ? null : _stringListConverter.toSql(g.use!),
  'definition': json.encode({
    for (final entry in g.toJson().entries)
      if (entry.value != null && !_proxyGroupColumnKeys.contains(entry.key))
        entry.key: entry.value,
  }),
  'order': order ?? g.order,
};

ProxyGroup _proxyGroupFromMap(Map<String, dynamic> m) {
  final options = decodeOrRestoreDefault(
    'proxy group options',
    () => Map<String, Object?>.from(
      json.decode((m['definition'] as String?) ?? '{}') as Map,
    ),
    () => const <String, Object?>{},
  );
  final proxiesRaw = m['proxies'] as String?;
  final useRaw = m['use'] as String?;
  return decodeSalvaging(
    'proxy group options',
    options,
    (opts) => ProxyGroup.fromJson({
      ...opts,
      'profileId': (m['profileId'] as num).toInt(),
      'id': (m['id'] as num).toInt(),
      'name': m['name'] as String,
      'type': m['type'] as String,
      'proxies': proxiesRaw == null
          ? null
          : _stringListConverter.fromSql(proxiesRaw),
      'use': useRaw == null ? null : _stringListConverter.fromSql(useRaw),
      'order': m['order'] as String?,
    }),
  );
}

Map<String, dynamic> _clashProviderToMap(ClashProvider p) => {
  'id': p.id,
  'kind': ProviderKind.rule.name,
  'label': p.label,
  'url': p.url,
  'behavior': p.behavior.name,
  'format': p.format.name,
  'order': p.order,
};

ClashProvider _clashProviderFromMap(Map<String, dynamic> m) {
  final behaviorRaw = m['behavior'] as String?;
  final formatRaw = m['format'] as String?;
  return ClashProvider(
    id: (m['id'] as num).toInt(),
    label: m['label'] as String,
    url: m['url'] as String,
    behavior: behaviorRaw == null
        ? RuleProviderBehavior.classical
        : RuleProviderBehavior.values.byName(behaviorRaw),
    format: formatRaw == null
        ? RuleProviderFormat.yaml
        : RuleProviderFormat.values.byName(formatRaw),
    order: (m['order'] as num?)?.toInt(),
  );
}

Map<String, dynamic> _customProxyToMap(CustomProxy p) => {
  'id': p.id,
  'definition': _jsonMapConverter.toSql(p.definition),
  'order': p.order,
  'emptyOptions': _stringSetConverter.toSql({
    for (final field in p.emptyOptions) field.name,
  }),
};

CustomProxy _customProxyFromMap(Map<String, dynamic> m) {
  final fields = ProxyField.values.asNameMap();
  final emptyRaw = m['emptyOptions'] as String?;
  final emptyNames = emptyRaw == null
      ? const <String>{}
      : _stringSetConverter.fromSql(emptyRaw);
  return CustomProxy(
    id: (m['id'] as num).toInt(),
    definition: _jsonMapConverter.fromSql(m['definition'] as String),
    order: m['order'] as String?,
    emptyOptions: {for (final name in emptyNames) ?fields[name]},
  );
}

Map<String, dynamic> _proxyDialerToMap(ProxyDialer d) => {
  'profileId': d.profileId,
  'proxyId': d.proxyId,
  'target': d.target,
};

ProxyDialer _proxyDialerFromMap(Map<String, dynamic> m) => ProxyDialer(
  profileId: (m['profileId'] as num).toInt(),
  proxyId: (m['proxyId'] as num).toInt(),
  target: m['target'] as String,
);

Map<String, dynamic> _proxyChainToMap(ProxyChain c) => {
  'id': c.id,
  'profileId': c.profileId,
  'name': c.name,
  'relayNodes': _stringListConverter.toSql(c.relayNodes),
  'extraRelayHops': _stringListListConverter.toSql(c.extraRelayHops),
  'landingNodes': _stringListConverter.toSql(c.landingNodes),
  'strategy': c.strategy.name,
  'testUrl': c.testUrl,
  'interval': c.interval,
  'timeout': c.timeout,
  'maxFailedTimes': c.maxFailedTimes,
  'lazy': c.lazy,
  'tolerance': c.tolerance,
  'expectedStatus': c.expectedStatus,
  'order': c.order,
};

ProxyChain _proxyChainFromMap(Map<String, dynamic> m) => ProxyChain(
  id: (m['id'] as num).toInt(),
  profileId: (m['profileId'] as num).toInt(),
  name: m['name'] as String,
  relayNodes: _stringListConverter.fromSql(m['relayNodes'] as String),
  extraRelayHops: _stringListListConverter.fromSql(
    (m['extraRelayHops'] as String?) ?? '[]',
  ),
  landingNodes: _stringListConverter.fromSql(m['landingNodes'] as String),
  strategy: ProxyChainStrategy.values.byName(m['strategy'] as String),
  testUrl: m['testUrl'] as String,
  interval: (m['interval'] as num).toInt(),
  timeout: (m['timeout'] as num).toInt(),
  maxFailedTimes: (m['maxFailedTimes'] as num).toInt(),
  lazy: m['lazy'] as bool,
  tolerance: (m['tolerance'] as num).toInt(),
  expectedStatus: m['expectedStatus'] as String,
  order: (m['order'] as num?)?.toInt(),
);

Map<String, dynamic> _protocolOverrideToMap(ProtocolParamOverride o) => {
  'id': o.id,
  'profileId': o.profileId,
  'protocol': o.protocol.name,
  'values': _stringMapConverter.toSql(o.values),
  'fastOpen': o.fastOpen,
  'zeroRtt': o.zeroRtt,
  'disableMtuDiscovery': o.disableMtuDiscovery,
  'order': o.order,
};

ProtocolParamOverride _protocolOverrideFromMap(Map<String, dynamic> m) =>
    ProtocolParamOverride(
      id: (m['id'] as num).toInt(),
      profileId: (m['profileId'] as num).toInt(),
      protocol: ProtocolParamType.values.byName(m['protocol'] as String),
      values: _stringMapConverter.fromSql(m['values'] as String),
      fastOpen: m['fastOpen'] as bool,
      zeroRtt: m['zeroRtt'] as bool,
      disableMtuDiscovery: m['disableMtuDiscovery'] as bool,
      order: (m['order'] as num?)?.toInt(),
    );

Map<String, dynamic> _iconSetToMap(IconSet s) => {
  'id': s.id,
  'name': s.name,
  'url': s.url,
  'icons': _iconSetIconsConverter.toSql(s.icons),
  'lastUpdateTime': s.lastUpdateTime?.millisecondsSinceEpoch,
  'order': s.order,
};

IconSet _iconSetFromMap(Map<String, dynamic> m) {
  final ts = (m['lastUpdateTime'] as num?)?.toInt();
  return IconSet(
    id: (m['id'] as num).toInt(),
    name: m['name'] as String,
    url: m['url'] as String,
    icons: _iconSetIconsConverter.fromSql(m['icons'] as String),
    lastUpdateTime: ts == null ? null : DateTime.fromMillisecondsSinceEpoch(ts),
    order: (m['order'] as num?)?.toInt(),
  );
}

DatabaseSnapshotDecoder decodeBackupSnapshot(Map<String, dynamic> raw) {
  return DatabaseSnapshotDecoder(
    profiles: _decodeList(raw['profiles'], _profileFromMap),
    scripts: _decodeList(raw['scripts'], _scriptFromMap),
    rules: _decodeList(raw['rules'], _ruleFromMap),
    disabledRules: _decodeList(
      raw['disabledRules'],
      (m) => DisabledRule(
        profileId: (m['profileId'] as num).toInt(),
        ruleId: (m['ruleId'] as num).toInt(),
      ),
    ),
    proxyGroups: _decodeList(raw['proxyGroups'], _proxyGroupFromMap),
    clashProviders: _decodeList(raw['clashProviders'], _clashProviderFromMap),
    customProxies: _decodeList(raw['customProxies'], _customProxyFromMap),
    proxyDialers: _decodeList(raw['proxyDialers'], _proxyDialerFromMap),
    proxyChains: _decodeList(raw['proxyChains'], _proxyChainFromMap),
    protocolParamOverrides: _decodeList(
      raw['protocolParamOverrides'],
      _protocolOverrideFromMap,
    ),
  );
}

List<T> _decodeList<T>(Object? raw, T Function(Map<String, dynamic>) decode) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) decode(Map<String, dynamic>.from(item)),
  ];
}

class DatabaseSnapshotDecoder {
  const DatabaseSnapshotDecoder({
    required this.profiles,
    required this.scripts,
    required this.rules,
    required this.disabledRules,
    required this.proxyGroups,
    required this.clashProviders,
    required this.customProxies,
    required this.proxyDialers,
    required this.proxyChains,
    required this.protocolParamOverrides,
  });

  final List<Profile> profiles;
  final List<Script> scripts;
  final List<Rule> rules;
  final List<DisabledRule> disabledRules;
  final List<ProxyGroup> proxyGroups;
  final List<ClashProvider> clashProviders;
  final List<CustomProxy> customProxies;
  final List<ProxyDialer> proxyDialers;
  final List<ProxyChain> proxyChains;
  final List<ProtocolParamOverride> protocolParamOverrides;
}

Database _database = Database();

Database get database => _database;

@visibleForTesting
set database(Database value) => _database = value;
