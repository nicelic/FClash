import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/concord/concord_android_lib.dart';
import 'package:fl_clash/core/concord/concord_desktop_service.dart';
import 'package:fl_clash/core/concord/concord_path_diagnostics.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:rust_api/rust_api.dart';

class CoreController {
  static CoreController? _instance;
  late CoreHandlerInterface _interface;

  CoreController._internal() {
    _interface = _createBackend(KernelSelection.active);
  }

  static CoreHandlerInterface _createBackend(KernelKind kernel) {
    if (kernel == KernelKind.concord) {
      return system.isAndroid ? ConcordAndroidLib() : ConcordDesktopService();
    }
    return system.isAndroid ? coreLib! : coreService!;
  }

  KernelKind get activeKernel => KernelSelection.active;

  void selectBackend(KernelKind kernel) {
    KernelSelection.setActive(kernel);
    _interface = _createBackend(kernel);
  }

  @visibleForTesting
  CoreController.test(this._interface) {
    _instance = this;
  }

  @visibleForTesting
  CoreController.scoped(this._interface);

  @visibleForTesting
  static void resetInstance() {
    _instance = null;
  }

  factory CoreController() {
    _instance ??= CoreController._internal();
    return _instance!;
  }

  Future<CoreLifecycleResult> start() => _interface.start();

  Future<CoreLifecycleResult> restart() => _interface.restart();

  Future<CoreLifecycleResult> stop() => _interface.stop();

  Future<CoreLifecycleResult> close() => _interface.close();

  static Future<void> ensureHomeDir() async {
    final homePath = await appPath.homeDirPath;
    final homeDir = Directory(homePath);
    final isExists = await homeDir.exists();
    if (!isExists) {
      await DiskWriteCenter.instance.ensureDir(homePath);
    }
    final stagingPath = await appPath.coreStagingRootPath;
    if (!await Directory(stagingPath).exists()) {
      await DiskWriteCenter.instance.ensureDir(stagingPath);
    }
    await system.grantHomeDirAccess(homePath);
    await appPath.cleanupStaleCoreStaging();
  }

  static Future<void> initGeo() async {
    final homePath = await appPath.homeDirPath;
    const geoFileNameList = [MMDB, GEOIP, GEOSITE, ASN];
    try {
      final pending = <({File file, Uint8List bytes})>[];
      for (final geoFileName in geoFileNameList) {
        final geoFile = File(join(homePath, geoFileName));
        if (await geoFile.exists()) {
          continue;
        }
        final data = await rootBundle.load('assets/data/$geoFileName');
        pending.add((
          file: geoFile,
          bytes: data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          ),
        ));
      }
      for (final item in pending) {
        await item.file.safeWriteAsBytes(item.bytes);
      }
    } catch (e) {
      commonPrint.log(
        'Failed to initialize geo data: $e',
        logLevel: LogLevel.error,
      );
      rethrow;
    }
  }

  Future<bool> init(int version) async {
    await ensureHomeDir();
    await initGeo();
    final homeDirPath = await appPath.homeDirPath;
    RustStatsFfi.maybeInstance?.open(join(homeDirPath, 'stats.redb'));
    return _interface.init(InitParams(homeDir: homeDirPath, version: version));
  }

  FutureOr<bool> get isInit => _interface.isInit;

  Future<String> validateConfig(String path) async {
    final res = await _interface.validateConfig(path);
    return res;
  }

  /// An age-encrypted config is rewritten in place into its plaintext, and a
  /// share-link list into a config of its proxies.
  Future<String> validateProfile(
    String path, [
    String ageSecretKey = '',
  ]) async {
    final file = File(path);
    if (await file.isAgeEncrypted) {
      if (ageSecretKey.isEmpty) {
        throw const AgeSecretKeyRequiredException();
      }
      await file.safeWriteAsString(
        await _interface.decryptConfig(path, ageSecretKey),
      );
    }
    final message = await validateConfig(path);
    if (message.isEmpty || isCoreFileAccessError(message)) {
      return message;
    }
    final List<Map<String, dynamic>> proxies;
    try {
      proxies = await _interface.convertProxies(path);
    } on Exception {
      return message;
    }
    if (proxies.isEmpty) {
      return message;
    }
    await file.safeWriteAsString(await encodeYamlTask({'proxies': proxies}));
    return validateConfig(path);
  }

  Future<List<String>> validateProxies(List<Map<String, dynamic>> proxies) {
    if (proxies.isEmpty) {
      return Future.value(const []);
    }
    return _interface.validateProxies(proxies);
  }

  Future<List<String>> validateFilters(List<String> filters) {
    if (filters.isEmpty) {
      return Future.value(const []);
    }
    return _interface.validateFilters(filters);
  }

  Future<List<String>> encodeShareLinks(List<Map<String, dynamic>> proxies) {
    if (proxies.isEmpty) {
      return Future.value(const []);
    }
    return _interface.encodeShareLinks(proxies);
  }

  Future<List<List<Map<String, dynamic>>>> decodeShareLinks(
    List<String> lines,
  ) {
    if (lines.isEmpty) {
      return Future.value(const []);
    }
    return _interface.decodeShareLinks(lines);
  }

  Future<String> validateConfigWithData(String data) async {
    final path = await appPath.coreTempFilePath;
    final file = File(path);
    try {
      await file.safeWriteAsString(data);
      return await _interface.validateConfig(path);
    } finally {
      await file.safeDelete();
    }
  }

  bool needsFullReapplyForUpdate(UpdateParams updateParams) {
    return _interface.needsFullReapplyForUpdate(updateParams);
  }

  Future<String> updateConfig(UpdateParams updateParams) async {
    return _interface.updateConfig(updateParams);
  }

  Future<String> setupConfig({
    required SetupParams params,
    Future<void> Function()? preloadInvoke,
  }) async {
    if (preloadInvoke == null) {
      return _interface.setupConfig(params);
    }
    final (result, _) = await (
      _interface.setupConfig(params),
      preloadInvoke(),
    ).wait;
    return result;
  }

  Future<bool> setHostActive(bool active) => _interface.setHostActive(active);

  Future<bool> setRequestsStreamEnabled(bool enabled) =>
      _interface.setRequestsStreamEnabled(enabled);

  Future<int> getRequestCount() => _interface.getRequestCount();

  Future<void> flushDnsCache() async {
    await _interface.flushDnsCache();
  }

  Future<List<Group>> getProxiesGroups({
    required ProxiesSortType sortType,
    required DelayMap delayMap,
    required Map<String, String> selectedMap,
    required String defaultTestUrl,
    bool overrideTestUrl = false,
  }) async {
    final iface = _interface;
    if (iface case final ProxiesGroupsFetcher fetcher) {
      final fast = await fetcher.tryGetProxiesGroups(
        sortType: sortType,
        delayMap: delayMap,
        selectedMap: selectedMap,
        defaultTestUrl: defaultTestUrl,
        overrideTestUrl: overrideTestUrl,
      );
      if (fast != null) {
        return fast;
      }
    }
    final proxiesData = await _interface.getProxies();
    return toGroupsTask(
      ComputeGroupsState(
        proxiesData: proxiesData,
        sortType: sortType,
        delayMap: delayMap,
        selectedMap: selectedMap,
        defaultTestUrl: defaultTestUrl,
        overrideTestUrl: overrideTestUrl,
      ),
    );
  }

  Future<ChangeProxyResult> changeProxy(ChangeProxyParams changeProxyParams) {
    return _interface.changeProxy(changeProxyParams);
  }

  Future<RouteSnapshot?> watchRoute(bool watch) {
    return _interface.watchRoute(watch);
  }

  Future<List<TrackerInfo>> getConnections() async {
    return _interface.getConnections();
  }

  Future<ConnectionsDelta?> getConnectionsDelta(
    ConnectionsDeltaRequest request,
  ) async {
    return _interface.getConnectionsDelta(request);
  }

  Future<ProcessTrafficSnapshot?> getProcessTraffic(
    ProcessTrafficRequest request,
  ) async {
    return _interface.getProcessTraffic(request);
  }

  Future<ProcessTrafficSnapshot?> resetProcessTraffic() async {
    return _interface.resetProcessTraffic();
  }

  Future<ProcessTrafficSnapshot?> setProcessTrafficConfig(int resetDays) async {
    return _interface.setProcessTrafficConfig(resetDays);
  }

  Future<ProcessEndpointsSnapshot?> getProcessEndpoints(
    ProcessEndpointsRequest request,
  ) async {
    return _interface.getProcessEndpoints(request);
  }

  Future<bool> resetProcessEndpoints(
    ResetProcessEndpointsRequest request,
  ) async {
    return _interface.resetProcessEndpoints(request);
  }

  void releaseProcessEndpointsSession() {
    _interface.releaseProcessEndpointsSession();
  }

  Future<int> getConnectionCount() async {
    return _interface.getConnectionCount();
  }

  Future<void> closeConnection(String id) async {
    await _interface.closeConnection(id);
  }

  Future<void> closeConnections() async {
    await _interface.closeConnections();
  }

  Future<void> resetConnections() async {
    await _interface.resetConnections();
  }

  Future<List<ExternalProvider>> getExternalProviders() async {
    return _interface.getExternalProviders();
  }

  Future<ExternalProvider?> getExternalProvider(
    String externalProviderName,
  ) async {
    return _interface.getExternalProvider(externalProviderName);
  }

  Future<String> updateGeoData(String type) {
    return _interface.updateGeoData(type);
  }

  Future<String> sideLoadExternalProvider({
    required String providerName,
    required String data,
  }) {
    return _interface.sideLoadExternalProvider(
      providerName: providerName,
      data: data,
    );
  }

  Future<String> dumpRuleSet(String path) {
    return _interface.dumpRuleSet(path);
  }

  Future<RuleSetInfo> compileRuleSet(String name, {String url = ''}) {
    return _interface.compileRuleSet(name, url: url);
  }

  Future<String> updateExternalProvider({required String providerName}) async {
    return _interface.updateExternalProvider(providerName);
  }

  Future<bool> startListener() async {
    return _interface.startListener();
  }

  Future<bool> stopListener() async {
    return _interface.stopListener();
  }

  Future<Delay?> getDelay(String url, String proxyName) async {
    return _interface.asyncTestDelay(url, proxyName);
  }

  Future<ProbeResult?> probe(ProbeParams params) => _interface.probe(params);

  Future<OutboundIpResult?> outboundIp(OutboundIpParams params) =>
      _interface.outboundIp(params);

  Future<List<ServiceCheckItem>> serviceCheck(ServiceCheckParams params) =>
      _interface.serviceCheck(params);

  Future<Map<String, dynamic>> getConfig(int id) async {
    return _readConfig(await appPath.getProfilePath(id.toString()));
  }

  Future<Map<String, dynamic>> getConfigAtPath(String path) async {
    return _readConfig(path);
  }

  Future<Map<String, dynamic>> getAppliedConfig() async {
    return _readConfig(await appPath.configFilePath);
  }

  Future<Map<String, dynamic>> _readConfig(String path) async {
    final data = Map<String, dynamic>.from(await _interface.getConfig(path));
    data['rules'] = data['rule'];
    data.remove('rule');
    return data;
  }

  Future<Traffic> getTraffic() async {
    return _interface.getTraffic();
  }

  Future<Traffic?> getTotalTraffic({Duration? timeout}) async {
    return _interface.getTotalTraffic(timeout: timeout);
  }

  Future<CoreMemoryStats?> getMemoryStats() async {
    return _interface.getMemoryStats();
  }

  void resetTraffic() {
    _interface.resetTraffic();
  }

  void startLog() {
    _interface.startLog();
  }

  void stopLog() {
    _interface.stopLog();
  }

  Future<void> requestGc() async {
    await _interface.forceGc();
  }

  Future<void> crash() async {
    await _interface.crash();
  }

  Future<String> clearEffect(int profileId) async {
    return _interface.clearEffect(profileId);
  }
}

final coreController = CoreController();
