import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class LogListController extends ValueNotifier<LogsState> {
  LogListController() : super(const LogsState());

  void search(String query) {
    value = value.copyWith(query: query);
  }

  void updateKeywords(List<String> keywords) {
    value = value.copyWith(keywords: keywords);
  }

  void setLogs(List<Log> logs) {
    if (identical(logs, value.logs)) {
      return;
    }
    value = value.copyWith(
      logs: value.autoScrollToEnd
          ? logs
          : retainTrimmedHead(value.logs, logs, platformMaxLogsLength),
    );
  }

  void setAutoScrollToEnd(bool autoScrollToEnd) {
    value = value.copyWith(autoScrollToEnd: autoScrollToEnd);
  }

  void resumeAutoScrollToEnd(List<Log> logs) {
    value = value.copyWith(autoScrollToEnd: true, logs: logs);
  }

  void clearItems() {
    if (value.logs.isEmpty) {
      return;
    }
    value = value.copyWith(logs: const []);
  }

  void trimToRecent(int count) {
    if (value.logs.length <= count) {
      return;
    }
    final start = value.logs.length - count;
    value = value.copyWith(
      logs: List<Log>.unmodifiable(value.logs.sublist(start)),
    );
  }
}

void clearLogPayloadCache() {
  LogItem._parsedPayloads.clear();
}

class LogsView extends ConsumerStatefulWidget {
  const LogsView({super.key});

  @override
  ConsumerState<LogsView> createState() => _LogsViewState();
}

class _LogsViewState extends ConsumerState<LogsView>
    with RouteMotionHoldMixin<LogsView> {
  final _listController = LogListController();
  final _reclaimer = DeferredReclaimer();
  late final ScrollController _scrollController;
  late final _physics = FollowEndScrollPhysics(
    isFollowing: () => _listController.value.autoScrollToEnd,
  );
  var _isPageActive = true;
  var _isTabActive = true;
  var _isVisible = true;
  var _pendingRefresh = false;

  @override
  void initState() {
    super.initState();
    _isVisible = ref.read(appVisibleProvider);
    _scrollController = sheetScrollController(
      context,
      initialScrollOffset: double.maxFinite,
    );
    _listController.setLogs(ref.read(logsProvider).list);
    ref.listenManual(appVisibleProvider, (_, next) {
      if (_isVisible == next) {
        return;
      }
      _isVisible = next;
      if (next) {
        if (_isTabActive) {
          _reclaimer.cancel();
        }
        if (_isPageActive && _pendingRefresh) {
          _flushPendingLogs();
        }
      } else {
        _pauseAndMaybeHibernate(hibernate: true);
      }
    });
    ref.listenManual(logsProvider.select((state) => state.revision), (_, _) {
      updateLogsThrottler();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isTabActive = PageActivityScope.isActiveOf(context);
    final isPageActive = PageActivityScope.isRouteVisibleOf(context);
    if (_isPageActive == isPageActive && _isTabActive == isTabActive) {
      return;
    }
    _isTabActive = isTabActive;
    _isPageActive = isPageActive;
    if (_isPageActive && _isVisible) {
      _reclaimer.cancel();
      if (_pendingRefresh) {
        _flushPendingLogs();
      }
    } else if (!_isPageActive) {
      _pauseAndMaybeHibernate(hibernate: !_isTabActive || !_isVisible);
    }
  }

  void _pauseAndMaybeHibernate({required bool hibernate}) {
    throttler.cancel(FunctionTag.logs);
    _pendingRefresh = true;
    if (!hibernate) {
      _reclaimer.cancel();
      return;
    }
    if (_isTabActive && _isVisible) {
      return;
    }
    _reclaimer.schedule(() {
      if (!mounted || (_isTabActive && _isVisible)) {
        return;
      }
      if (_listController.value.autoScrollToEnd) {
        _listController.clearItems();
      } else {
        _listController.trimToRecent(backgroundTrimmedHistoryLength);
      }
    });
  }

  List<IconButtonData> _buildActions() {
    return [
      IconButtonData(
        glyph: AppGlyphs.export,
        tooltip: context.appLocalizations.exportLogs,
        onPressed: _handleExport,
      ),
    ];
  }

  @override
  void dispose() {
    _reclaimer.cancel();
    throttler.cancel(FunctionTag.logs);
    _listController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _handleExport() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.safeRun<bool>(() async {
      return ref.read(logsProvider.notifier).exportLogs();
    }, title: appLocalizations.exportLogs);
    if (res != true) return;
    unawaited(
      dialogs.showMessage(
        title: appLocalizations.tip,
        message: TextSpan(text: appLocalizations.exportSuccess),
      ),
    );
  }

  void _flushPendingLogs() {
    _pendingRefresh = false;
    final list = ref.read(logsProvider).list;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      updateWhenRouteSettled(() => _listController.setLogs(list));
      return;
    }
    scheduleMicrotask(() {
      if (mounted && _isPageActive && _isVisible) {
        updateWhenRouteSettled(
          () => _listController.setLogs(ref.read(logsProvider).list),
        );
      }
    });
  }

  void updateLogsThrottler() {
    if (!_isPageActive || !_isVisible) {
      _pendingRefresh = true;
      return;
    }
    throttler.call(FunctionTag.logs, () {
      if (!mounted) {
        return;
      }
      if (!_isPageActive || !_isVisible) {
        _pendingRefresh = true;
        return;
      }
      _flushPendingLogs();
    }, duration: renderThrottleDuration);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      iconActions: _buildActions(),
      onKeywordsUpdate: _listController.updateKeywords,
      searchState: AppBarSearchState(onSearch: _listController.search),
      title: appLocalizations.logs,
      body: ValueListenableBuilder<LogsState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final logs = state.list;
          return NullStatusSwitcher(
            isEmpty: logs.isEmpty,
            isSearching: state.isSearching,
            nullStatus: NullStatus(
              illustration: NullStatusIllustration.logs,
              label: appLocalizations.nullTip(appLocalizations.logs),
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: FloatingScrollbar(
                controller: _scrollController,
                hintBuilder: (fraction) {
                  final index = (fraction * (logs.length - 1)).round();
                  return logs[index].dateTime;
                },
                child: ScrollToEndBox(
                  onCancelToEnd: () {
                    _listController.setAutoScrollToEnd(false);
                  },
                  onResumeToEnd: () {
                    _listController.resumeAutoScrollToEnd(
                      ref.read(logsProvider).list,
                    );
                  },
                  controller: _scrollController,
                  enable: state.autoScrollToEnd,
                  child: SelectionArea(
                    child: SuperListView.separated(
                      physics: _physics,
                      reverse: true,
                      shrinkWrap: true,
                      controller: _scrollController,
                      padding: EdgeInsets.only(
                        top: context.appBarInset,
                        bottom: 16 + BottomInsetScope.of(context),
                      ),
                      itemCount: logs.length,
                      extentEstimation: zeroDividerExtentEstimation,
                      separatorBuilder: (_, _) => const Divider(height: 0),
                      itemBuilder: (_, index) {
                        final log = logs[index];
                        return LogItem(
                          log: log,
                          onClick: (value) {
                            context.commonScaffoldState?.addKeyword(value);
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class LogItem extends StatelessWidget {
  static const _payloadCacheLimit = 256;
  static final Map<String, LogPayload> _parsedPayloads = {};

  static LogPayload _parsePayload(String raw) {
    final cached = _parsedPayloads.remove(raw);
    if (cached != null) {
      return _parsedPayloads[raw] = cached;
    }
    final parsed = LogPayload.parse(raw);
    while (_parsedPayloads.length >= _payloadCacheLimit) {
      _parsedPayloads.remove(_parsedPayloads.keys.first);
    }
    return _parsedPayloads[raw] = parsed;
  }

  final Log log;
  final Function(String)? onClick;

  const LogItem({super.key, required this.log, this.onClick});

  @override
  Widget build(BuildContext context) {
    final tone = switch (log.logLevel) {
      LogLevel.warning => RecordTone.warning,
      LogLevel.error => RecordTone.error,
      LogLevel.info => RecordTone.neutral,
      LogLevel.debug || LogLevel.silent => RecordTone.muted,
    };
    final payload = _parsePayload(log.payload);
    return RecordListItem(
      tone: tone,
      onTap: () {},
      header: RecordHeader(
        children: [
          RecordTimestamp(log.dateTime),
          RecordLabel(
            label: log.logLevel.name,
            tone: tone,
            onPressed: () => onClick?.call(log.logLevel.name),
          ),
        ],
      ),
      body: _LogBody(payload: payload, errorColor: tone.accentColor(context)),
    );
  }
}

class _LogBody extends StatelessWidget {
  final LogPayload payload;
  final Color? errorColor;

  const _LogBody({required this.payload, this.errorColor});

  String get _sourceText {
    final buffer = StringBuffer();
    void append(String part) {
      if (part.isEmpty) {
        return;
      }
      if (buffer.isNotEmpty) {
        buffer.write('  ·  ');
      }
      buffer.write(part);
    }

    append(payload.tag);
    if (payload.route case final route?) {
      append(route.source);
      append(route.sourceDetail);
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final styles = RecordTextStyles.of(context);
    final route = payload.route;
    if (route == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(payload.message, style: styles.primary),
          if (payload.tag.isNotEmpty) Text(payload.tag, style: styles.muted),
        ],
      );
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: route.destination,
            style: styles.primary?.copyWith(fontWeight: FontWeight.w500),
          ),
          if (route.error.isNotEmpty)
            TextSpan(
              text: '\n${route.error}',
              style: styles.secondary?.copyWith(color: errorColor),
            ),
          const TextSpan(text: '\n'),
          if (route.rule.isNotEmpty) ...[
            TextSpan(text: route.rule, style: styles.secondary),
            TextSpan(text: ' \u2192 ', style: styles.muted?.toJetBrainsMono),
          ],
          TextSpan(
            text: route.proxy,
            style: styles.secondary?.copyWith(
              color: context.colorScheme.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
          TextSpan(text: '\n$_sourceText', style: styles.muted),
        ],
      ),
    );
  }
}
