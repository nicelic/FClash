part of '../action.dart';

/// Derives speed from cumulative total counters over monotonic elapsed time
/// so unsynchronized 1s tickers never skip or duplicate a Core blip.
class TrafficSpeedSampler {
  static const minSampleGapMicros = 250 * 1000;
  static const maxSampleGapMicros = 10 * 1000 * 1000;

  final int Function() _nowMicros;
  Traffic? _lastTotal;
  int? _lastTimestampMicros;
  bool? _lastOnlyStatisticsProxy;

  TrafficSpeedSampler({required int Function() nowMicros})
    : _nowMicros = nowMicros;

  void reset() {
    _lastTotal = null;
    _lastTimestampMicros = null;
    _lastOnlyStatisticsProxy = null;
  }

  Traffic? sample(Traffic total, {bool? onlyStatisticsProxy}) {
    final now = _nowMicros();
    final prev = _lastTotal;
    final prevAt = _lastTimestampMicros;
    final scopeChanged =
        onlyStatisticsProxy != null &&
        _lastOnlyStatisticsProxy != null &&
        _lastOnlyStatisticsProxy != onlyStatisticsProxy;
    if (prev == null || prevAt == null || scopeChanged) {
      _storeBaseline(total, now, onlyStatisticsProxy);
      return null;
    }
    final elapsedMicros = now - prevAt;
    if (total.up < prev.up ||
        total.down < prev.down ||
        elapsedMicros < 0 ||
        elapsedMicros > maxSampleGapMicros) {
      _storeBaseline(total, now, onlyStatisticsProxy);
      return const Traffic();
    }
    if (elapsedMicros < minSampleGapMicros) {
      return null;
    }
    final seconds = elapsedMicros / Duration.microsecondsPerSecond;
    final upSpeed = ((total.up - prev.up) / seconds).round();
    final downSpeed = ((total.down - prev.down) / seconds).round();
    _storeBaseline(total, now, onlyStatisticsProxy);
    return Traffic(up: upSpeed, down: downSpeed);
  }

  void _storeBaseline(Traffic total, int nowMicros, bool? onlyStatisticsProxy) {
    _lastTotal = total;
    _lastTimestampMicros = nowMicros;
    _lastOnlyStatisticsProxy = onlyStatisticsProxy;
  }
}

@Riverpod(keepAlive: true)
class CommonAction extends _$CommonAction {
  static const _trafficRequestTimeout = Duration(seconds: 3);

  CoreController get _core => ref.read(coreHandlerProvider);
  final Stopwatch _trafficStopwatch = Stopwatch()..start();
  late final TrafficSpeedSampler _speedSampler = TrafficSpeedSampler(
    nowMicros: readTrafficClockMicros,
  );
  bool _isUpdatingTraffic = false;
  int _trafficGeneration = 0;

  @override
  void build() {}

  @protected
  int readTrafficClockMicros() => _trafficStopwatch.elapsedMicroseconds;

  void resetTrafficSampler() {
    _trafficGeneration++;
    _speedSampler.reset();
  }

  void toggleRunning() {
    final running = !ref.read(isStartProvider);
    unawaited(
      globalState.safeRun(
        () => ref
            .read(setupActionProvider.notifier)
            .setRunning(
              running,
              initialize: running && !ref.read(initProvider),
            ),
      ),
    );
  }

  void updateSpeedStatistics() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(showTrayTitle: !state.showTrayTitle));
  }

  void updateMode() {
    ref.read(patchClashConfigProvider.notifier).update((state) {
      final index = Mode.values.indexWhere((item) => item == state.mode);
      if (index == -1) return state;
      final nextIndex = index + 1 > Mode.values.length - 1 ? 0 : index + 1;
      return state.copyWith(mode: Mode.values[nextIndex]);
    });
  }

  Future<void> updateTraffic() async {
    if (_isUpdatingTraffic) {
      return;
    }
    _isUpdatingTraffic = true;
    try {
      final generation = _trafficGeneration;
      final onlyStatisticsProxy = ref.read(
        appSettingProvider.select((state) => state.onlyStatisticsProxy),
      );
      final totalTraffic = await _readTraffic(
        () => _core.getTotalTraffic(
          onlyStatisticsProxy,
          timeout: _trafficRequestTimeout,
        ),
      );
      if (totalTraffic == null ||
          !ref.mounted ||
          generation != _trafficGeneration) {
        return;
      }
      final speed = _speedSampler.sample(
        totalTraffic,
        onlyStatisticsProxy: onlyStatisticsProxy,
      );
      ref.read(totalTrafficProvider.notifier).value = totalTraffic;
      if (speed != null) {
        ref.read(trafficsProvider.notifier).addTraffic(speed);
      }
    } finally {
      _isUpdatingTraffic = false;
    }
  }

  Future<Traffic?> _readTraffic(Future<Traffic?> Function() request) async {
    try {
      return await request();
    } catch (error) {
      commonPrint.log(
        'updateTraffic error: $error',
        logLevel: coreFailureLogLevel(error),
      );
      return null;
    }
  }

  Future<bool> autoCheckUpdate() async {
    if (!ref.read(appSettingProvider).autoCheckUpdate) return false;
    final Map<String, dynamic>? res;
    try {
      res = await request.checkForUpdate();
    } catch (error) {
      commonPrint.log(
        'checkForUpdate failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
    await checkUpdateResultHandle(data: res);
    return res != null;
  }

  TextSpan _releaseSpan(BuildContext context, String tagName, String? body) {
    final textTheme = context.textTheme;
    final version = parseReleaseChangelog(body);
    return TextSpan(
      text: '$tagName \n',
      style: textTheme.headlineSmall,
      children: version == null
          ? [
              TextSpan(text: '\n', style: textTheme.bodyMedium),
              for (final submit in parseReleaseBody(body))
                TextSpan(text: '- $submit \n', style: textTheme.bodyMedium),
            ]
          : _changelogSpans(context, version),
    );
  }

  List<TextSpan> _changelogSpans(
    BuildContext context,
    ChangelogVersion version,
  ) {
    final textTheme = context.textTheme;
    return [
      for (final group in version.visibleGroups) ...[
        TextSpan(
          text:
              '\n${changelogGroupTitle(currentAppLocalizations, group.type)}\n',
          style: textTheme.labelLarge?.copyWith(
            color: group.type == ChangelogType.breaking
                ? context.colorScheme.error
                : context.colorScheme.primary,
          ),
        ),
        for (final entry in group.entries)
          TextSpan(text: '• ${entry.text}\n', style: textTheme.bodyMedium),
      ],
    ];
  }

  Future<void> checkUpdateResultHandle({
    Map<String, dynamic>? data,
    bool isUser = false,
  }) async {
    if (data != null) {
      final context = globalState.navigatorKey.currentContext!;
      final res = await dialogs.showMessage(
        title: currentAppLocalizations.discoverNewVersion,
        message: _releaseSpan(
          context,
          data['tag_name'] as String,
          data['body'] as String?,
        ),
        confirmText: currentAppLocalizations.goDownload,
        cancelText: isUser ? null : currentAppLocalizations.noLongerRemind,
      );
      if (res == true) {
        unawaited(
          launchUrl(
            Uri.parse('https://github.com/$repository/releases/latest'),
          ),
        );
      } else if (!isUser && res == false) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(autoCheckUpdate: false));
      }
    } else if (isUser) {
      unawaited(
        dialogs.showMessage(
          title: currentAppLocalizations.checkUpdate,
          message: TextSpan(text: currentAppLocalizations.checkUpdateError),
        ),
      );
    }
  }
}
