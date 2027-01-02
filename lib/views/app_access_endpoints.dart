import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/process_endpoints.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _pollInterval = Duration(seconds: 1);
const _resizeDebounce = Duration(milliseconds: 100);
const _longPressCopyDuration = Duration(seconds: 2);
const _copyPopupAutoDismiss = Duration(seconds: 3);
const _tripleTapWindow = Duration(milliseconds: 500);

const _dividerWidth = 1.0;
const _columnHorizontalPadding = 8.0;
const _columnHeaderHeight = 28.0;
const _columnBodyVerticalPadding = 4.0;
const _bubbleHorizontalPadding = 10.0;
const _bubbleVerticalPadding = 5.0;
const _itemGap = 6.0;
const _widthSafetyPx = 2.0;

const _copyPopupHeight = 38.0;
const _copyPopupMargin = 8.0;
const _copyPopupHorizontalChrome = 50.0;

@visibleForTesting
List<int?> buildVisiblePageTokens(int currentPage, int totalPages) {
  if (totalPages <= 7) {
    return [for (var i = 1; i <= totalPages; i++) i];
  }
  final clamped = currentPage.clamp(1, totalPages);
  if (clamped <= 3) {
    return [1, 2, 3, 4, null, totalPages];
  }
  if (clamped >= totalPages - 2) {
    return [
      1,
      null,
      totalPages - 3,
      totalPages - 2,
      totalPages - 1,
      totalPages,
    ];
  }
  return [1, null, clamped - 1, clamped, clamped + 1, null, totalPages];
}

class AppAccessEndpointsView extends ConsumerStatefulWidget {
  final String targetKey;
  final String displayName;
  final String subtitle;
  final AppAccessMatchType matchType;
  final bool isAndroid;
  final bool isWindows;

  const AppAccessEndpointsView({
    super.key,
    required this.targetKey,
    required this.displayName,
    this.subtitle = '',
    required this.matchType,
    required this.isAndroid,
    required this.isWindows,
  });

  @override
  ConsumerState<AppAccessEndpointsView> createState() =>
      _AppAccessEndpointsViewState();
}

/// Keeps at most three loaded segments `[prev, cur, next]` for the open app.
/// Advancing drops the stale outer segment and promotes the cached neighbor.
final class _EndpointWindowCache {
  ProcessEndpointsSnapshot? _prev;
  ProcessEndpointsSnapshot? _cur;
  ProcessEndpointsSnapshot? _next;

  bool hasPage(int page) {
    return _prev?.page == page || _cur?.page == page || _next?.page == page;
  }

  void clear() {
    _prev = null;
    _cur = null;
    _next = null;
  }

  ProcessEndpointsSnapshot? slideTo(int targetPage) {
    final cur = _cur;
    if (cur?.page == targetPage) {
      return cur;
    }
    final next = _next;
    if (next?.page == targetPage) {
      _prev = cur;
      _cur = next;
      _next = null;
      return next;
    }
    final prev = _prev;
    if (prev?.page == targetPage) {
      _next = cur;
      _cur = prev;
      _prev = null;
      return prev;
    }
    clear();
    return null;
  }

  void storeCur(ProcessEndpointsSnapshot snapshot) {
    final prevCur = _cur;
    if (prevCur != null && prevCur.rev != snapshot.rev) {
      clear();
    } else if (prevCur != null && prevCur.page != snapshot.page) {
      if (snapshot.page == prevCur.page + 1) {
        _prev = prevCur;
        if (_next?.page != snapshot.page + 1) {
          _next = null;
        }
      } else if (snapshot.page == prevCur.page - 1) {
        _next = prevCur;
        if (_prev?.page != snapshot.page - 1) {
          _prev = null;
        }
      } else {
        clear();
      }
    }
    _cur = snapshot;
  }

  void storeNeighbor(ProcessEndpointsSnapshot snapshot) {
    final cur = _cur;
    if (cur == null || snapshot.rev != cur.rev) {
      return;
    }
    if (snapshot.page == cur.page - 1) {
      _prev = snapshot;
    } else if (snapshot.page == cur.page + 1) {
      _next = snapshot;
    }
  }
}

class _AppAccessEndpointsViewState extends ConsumerState<AppAccessEndpointsView>
    with RouteSettledMixin<AppAccessEndpointsView>, WidgetsBindingObserver {
  final _pageInputController = TextEditingController();
  final _pageInputFocusNode = FocusNode();

  final _reclaimer = DeferredReclaimer();
  final _windowCache = _EndpointWindowCache();
  late final CoreController _core;
  Timer? _pollTimer;
  Timer? _resizeTimer;
  Timer? _copyDismissTimer;
  Timer? _tapResetTimer;
  OverlayEntry? _copyOverlayEntry;

  var _allowsPolling = true;
  var _isRouteVisible = true;
  var _isTabActive = true;
  var _fetchInFlight = false;
  var _prefetchInFlight = false;
  var _forceRefreshQueued = false;
  var _pollGeneration = 0;
  var _hasLoadedOnce = false;
  var _hasNavigatedPages = false;
  var _lastSlideDirection = 1;
  var _suppressNextBlurCommit = false;

  var _searchQuery = '';
  var _sortOrder = EndpointSortOrder.countDesc;
  var _currentPage = 1;

  EndpointLayoutMetrics? _layoutMetrics;
  EndpointLayoutMetrics? _lastRequestedMetrics;
  ProcessEndpointsSnapshot _snapshot = const ProcessEndpointsSnapshot();

  String? _lastTappedValue;
  var _tapCount = 0;

  String get _matchTypeWire => widget.isAndroid ? '' : widget.matchType.name;

  bool get _shouldPoll =>
      routeSettled &&
      _allowsPolling &&
      _isRouteVisible &&
      _isTabActive &&
      ref.read(appVisibleProvider) &&
      _layoutMetrics != null;

  bool get _shouldReclaimSnapshot =>
      !_allowsPolling || !_isTabActive || !ref.read(appVisibleProvider);

  @override
  void initState() {
    super.initState();
    _core = ref.read(coreHandlerProvider);
    WidgetsBinding.instance.addObserver(this);
    _allowsPolling = allowsLivePolling(
      WidgetsBinding.instance.lifecycleState,
      isWindows: system.isDesktop,
    );
    _pageInputFocusNode.addListener(_handlePageInputFocusChange);
    ref.listenManual(appVisibleProvider, (_, isVisible) {
      _syncPolling(immediate: isVisible);
    });
  }

  @override
  void didUpdateWidget(covariant AppAccessEndpointsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetKey != widget.targetKey ||
        oldWidget.matchType != widget.matchType ||
        oldWidget.isWindows != widget.isWindows) {
      _pollGeneration++;
      _windowCache.clear();
      _core.releaseProcessEndpointsSession();
      _hasLoadedOnce = false;
      _hasNavigatedPages = false;
      _lastSlideDirection = 1;
      _currentPage = 1;
      _pageInputController.clear();
      _snapshot = const ProcessEndpointsSnapshot();
      _requestFullFetch();
    }
  }

  @override
  void dispose() {
    _dismissCopyOverlay();
    _reclaimer.cancel();
    _windowCache.clear();
    _core.releaseProcessEndpointsSession();
    _pollTimer?.cancel();
    _pollTimer = null;
    _resizeTimer?.cancel();
    _resizeTimer = null;
    _tapResetTimer?.cancel();
    _tapResetTimer = null;
    _pageInputFocusNode.removeListener(_handlePageInputFocusChange);
    _pageInputFocusNode.dispose();
    _pageInputController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isTabActive = PageActivityScope.isActiveOf(context);
    final isRouteVisible = PageActivityScope.isRouteVisibleOf(context);
    if (!routeSettled) {
      _isTabActive = isTabActive;
      _isRouteVisible = isRouteVisible;
      return;
    }
    if (_isTabActive == isTabActive && _isRouteVisible == isRouteVisible) {
      return;
    }
    final wasRouteVisible = _isRouteVisible;
    _isTabActive = isTabActive;
    _isRouteVisible = isRouteVisible;
    _syncPolling(immediate: isRouteVisible && !wasRouteVisible);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasAllowed = _allowsPolling;
    _allowsPolling = allowsLivePolling(state, isWindows: system.isDesktop);
    _syncPolling(immediate: _allowsPolling && !wasAllowed);
  }

  @override
  void didSettleRoute() {
    _isTabActive = PageActivityScope.isActiveOf(context);
    _isRouteVisible = PageActivityScope.isRouteVisibleOf(context);
    _syncPolling(immediate: _shouldPoll);
  }

  void _syncPolling({bool immediate = false}) {
    if (!_shouldPoll) {
      _pollGeneration++;
      _pollTimer?.cancel();
      _pollTimer = null;
      _forceRefreshQueued = false;
      if (_shouldReclaimSnapshot) {
        if (_hasLoadedOnce || _snapshot.rev != 0 || _snapshot.hasAnyData) {
          _reclaimer.schedule(_reclaimSnapshot);
        }
      } else {
        _reclaimer.cancel();
      }
      return;
    }
    _reclaimer.cancel();
    if (immediate) {
      _pollTimer?.cancel();
      _pollTimer = null;
      unawaited(_runFetch(forceFull: !_hasLoadedOnce));
      return;
    }
    if (!_fetchInFlight && _pollTimer == null) {
      _schedulePoll();
    }
  }

  void _reclaimSnapshot() {
    if (!mounted || _shouldPoll || !_shouldReclaimSnapshot) {
      return;
    }
    _pollGeneration++;
    _hasLoadedOnce = false;
    _hasNavigatedPages = false;
    _windowCache.clear();
    _core.releaseProcessEndpointsSession();
    _snapshot = const ProcessEndpointsSnapshot();
  }

  void _schedulePoll({Duration elapsed = Duration.zero}) {
    _pollTimer?.cancel();
    final remaining = _pollInterval - elapsed;
    final delay = remaining < const Duration(milliseconds: 50)
        ? const Duration(milliseconds: 50)
        : remaining > _pollInterval
        ? _pollInterval
        : remaining;
    _pollTimer = Timer(delay, () {
      _pollTimer = null;
      unawaited(_runFetch(forceFull: false));
    });
  }

  void _requestFullFetch() {
    _dismissCopyOverlay();
    _pollTimer?.cancel();
    _pollTimer = null;
    _resizeTimer?.cancel();
    _resizeTimer = null;
    if (_layoutMetrics == null) {
      return;
    }
    _lastRequestedMetrics = _layoutMetrics;
    if (_fetchInFlight) {
      _forceRefreshQueued = true;
      return;
    }
    unawaited(_runFetch(forceFull: true));
  }

  Future<void> _runFetch({required bool forceFull}) async {
    final metrics = _layoutMetrics;
    if (metrics == null || !mounted || !_shouldPoll) {
      return;
    }
    if (_fetchInFlight) {
      if (forceFull) {
        _forceRefreshQueued = true;
      }
      return;
    }
    _fetchInFlight = true;
    final generation = _pollGeneration;
    final watch = Stopwatch()..start();
    final sinceRev = forceFull ? 0 : _snapshot.rev;
    final requestedPage = _currentPage;
    final requestedQuery = _searchQuery.trim();
    final requestedSort = _sortOrder;
    try {
      final result = await _core.getProcessEndpoints(
            ProcessEndpointsRequest(
              key: widget.targetKey,
              matchType: _matchTypeWire,
              isWindows: widget.isWindows,
              query: requestedQuery,
              sort: requestedSort,
              page: requestedPage,
              sinceRev: sinceRev,
              layout: metrics,
            ),
          );
      if (!mounted || generation != _pollGeneration || result == null) {
        return;
      }
      if (_forceRefreshQueued) {
        return;
      }
      if (result.unchanged) {
        _hasLoadedOnce = true;
        return;
      }
      final prevPage = _currentPage;
      final hadJumpedInput =
          !_pageInputFocusNode.hasFocus &&
          _pageInputController.text.trim().isNotEmpty;
      _windowCache.storeCur(result);
      setState(() {
        _hasLoadedOnce = true;
        _snapshot = result;
        _currentPage = result.page;
        if (hadJumpedInput && result.page != prevPage) {
          _pageInputController.text = '${result.page}';
        }
      });
      if (_hasNavigatedPages) {
        _maybePrefetchNeighbor(
          direction: _lastSlideDirection,
          generation: generation,
        );
      }
    } catch (error) {
      commonPrint.log(
        'getProcessEndpoints error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    } finally {
      watch.stop();
      _fetchInFlight = false;
      final runAgain = _forceRefreshQueued && mounted && _shouldPoll;
      _forceRefreshQueued = false;
      if (runAgain) {
        unawaited(_runFetch(forceFull: true));
      } else if (mounted && _shouldPoll) {
        _schedulePoll(elapsed: watch.elapsed);
      }
    }
  }

  void _updateLayoutMetrics(EndpointLayoutMetrics next) {
    final previous = _layoutMetrics;
    _layoutMetrics = next;
    if (previous == null) {
      _lastRequestedMetrics = next;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _syncPolling(immediate: true);
        }
      });
      return;
    }
    if (_lastRequestedMetrics != null &&
        _lastRequestedMetrics!.matchesBucket(next)) {
      _resizeTimer?.cancel();
      _resizeTimer = null;
      return;
    }
    _dismissCopyOverlay();
    _resizeTimer?.cancel();
    _resizeTimer = Timer(_resizeDebounce, () {
      _resizeTimer = null;
      if (!mounted || _layoutMetrics == null) {
        return;
      }
      _lastRequestedMetrics = _layoutMetrics;
      _windowCache.clear();
      _hasNavigatedPages = false;
      _requestFullFetch();
    });
  }

  void _maybePrefetchNeighbor({
    required int direction,
    required int generation,
  }) {
    final metrics = _layoutMetrics;
    if (metrics == null ||
        _prefetchInFlight ||
        !_shouldPoll ||
        _snapshot.rev == 0) {
      return;
    }
    final candidate = _currentPage + direction;
    if (candidate < 1 ||
        candidate > _snapshot.totalPages ||
        _windowCache.hasPage(candidate)) {
      return;
    }
    _prefetchInFlight = true;
    final expectedRev = _snapshot.rev;
    final requestedQuery = _searchQuery.trim();
    final requestedSort = _sortOrder;
    unawaited(() async {
      try {
        final result = await _core.getProcessEndpoints(
          ProcessEndpointsRequest(
            key: widget.targetKey,
            matchType: _matchTypeWire,
            isWindows: widget.isWindows,
            query: requestedQuery,
            sort: requestedSort,
            page: candidate,
            sinceRev: 0,
            layout: metrics,
          ),
        );
        if (!mounted ||
            generation != _pollGeneration ||
            result == null ||
            result.unchanged ||
            result.rev != expectedRev) {
          return;
        }
        _windowCache.storeNeighbor(result);
      } catch (_) {
      } finally {
        _prefetchInFlight = false;
      }
    }());
  }

  void _navigateToPage(int target) {
    final previousPage = _currentPage;
    if (target == previousPage) {
      return;
    }
    _hasNavigatedPages = true;
    _lastSlideDirection = target > previousPage ? 1 : -1;
    final promoted = _windowCache.slideTo(target);
    if (promoted != null && promoted.rev == _snapshot.rev) {
      setState(() {
        _currentPage = promoted.page;
        _snapshot = promoted;
      });
      _maybePrefetchNeighbor(
        direction: _lastSlideDirection,
        generation: _pollGeneration,
      );
      _schedulePoll();
      return;
    }
    setState(() {
      _currentPage = target;
    });
    _requestFullFetch();
  }

  void _handleSearch(String value) {
    if (_searchQuery == value) {
      return;
    }
    _dismissCopyOverlay();
    _windowCache.clear();
    _hasNavigatedPages = false;
    setState(() {
      _searchQuery = value;
      _currentPage = 1;
      _pageInputController.clear();
    });
    _requestFullFetch();
  }

  void _handleSelectSort(EndpointSortOrder order) {
    if (_sortOrder == order) {
      return;
    }
    _dismissCopyOverlay();
    _windowCache.clear();
    _hasNavigatedPages = false;
    setState(() {
      _sortOrder = order;
      _currentPage = 1;
      _pageInputController.clear();
    });
    _requestFullFetch();
  }

  void _handlePageInputFocusChange() {
    if (_pageInputFocusNode.hasFocus) {
      return;
    }
    if (_suppressNextBlurCommit) {
      _suppressNextBlurCommit = false;
      return;
    }
    _commitPageInput();
  }

  void _commitPageInput() {
    final raw = _pageInputController.text.trim();
    if (raw.isEmpty) {
      return;
    }
    final parsed = int.tryParse(raw);
    if (parsed == null) {
      return;
    }
    final target = parsed.clamp(1, _snapshot.totalPages);
    final targetText = '$target';
    if (_pageInputController.text != targetText) {
      _pageInputController.value = TextEditingValue(
        text: targetText,
        selection: TextSelection.collapsed(offset: targetText.length),
      );
    }
    if (target == _currentPage) {
      return;
    }
    _dismissCopyOverlay();
    _navigateToPage(target);
  }

  void _goToPage(int page) {
    final target = page.clamp(1, _snapshot.totalPages);
    _dismissCopyOverlay();
    _pageInputController.clear();
    if (_pageInputFocusNode.hasFocus) {
      _suppressNextBlurCommit = true;
      _pageInputFocusNode.unfocus();
    }
    if (target == _currentPage) {
      return;
    }
    _navigateToPage(target);
  }

  Future<void> _handleClearProcessData() async {
    final appLocalizations = context.appLocalizations;
    _dismissCopyOverlay();
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.accessControlEndpointsClearData,
      message: TextSpan(
        text: appLocalizations.accessControlEndpointsClearDataConfirm(
          widget.displayName,
        ),
      ),
    );
    if (!mounted || confirmed != true) {
      return;
    }
    bool cleared = false;
    try {
      cleared = await _core.resetProcessEndpoints(
            ResetProcessEndpointsRequest(
              key: widget.targetKey,
              matchType: _matchTypeWire,
              isWindows: widget.isWindows,
            ),
          );
    } catch (error) {
      commonPrint.log(
        'resetProcessEndpoints error: $error',
        logLevel: coreFailureLogLevel(error),
      );
      return;
    }
    if (!mounted || !cleared) {
      return;
    }
    _pollGeneration++;
    _windowCache.clear();
    _hasNavigatedPages = false;
    setState(() {
      _currentPage = 1;
      _pageInputController.clear();
      _snapshot = const ProcessEndpointsSnapshot();
    });
    context.showNotifier(
      appLocalizations.accessControlEndpointsDataCleared(widget.displayName),
    );
    _requestFullFetch();
  }

  void _resetTapTracking() {
    _tapResetTimer?.cancel();
    _tapResetTimer = null;
    _tapCount = 0;
    _lastTappedValue = null;
  }

  void _handleBubbleTap(String value) {
    _dismissCopyOverlay();
    if (_lastTappedValue == value && _tapResetTimer != null) {
      _tapCount++;
    } else {
      _lastTappedValue = value;
      _tapCount = 1;
    }
    _tapResetTimer?.cancel();
    if (_tapCount >= 3) {
      _resetTapTracking();
      unawaited(_copyEndpointValue(value));
      return;
    }
    _tapResetTimer = Timer(_tripleTapWindow, _resetTapTracking);
  }

  void _handleBubbleLongPressStart(Offset globalPosition, String value) {
    _dismissCopyOverlay();
    final overlay = Overlay.of(context, rootOverlay: true);
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final copyLabel = context.appLocalizations.accessControlEndpointsCopy;
    final labelPainter = TextPainter(
      text: TextSpan(text: copyLabel, style: context.textTheme.labelLarge),
      textDirection: Directionality.of(context),
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final popupWidth = math.max(
      88.0,
      labelPainter.width + _copyPopupHorizontalChrome,
    );
    labelPainter.dispose();

    final left = (globalPosition.dx - popupWidth - 4).clamp(
      padding.left + _copyPopupMargin,
      math.max(
        padding.left + _copyPopupMargin,
        size.width - popupWidth - padding.right - _copyPopupMargin,
      ),
    );
    final top = (globalPosition.dy - _copyPopupHeight - 8).clamp(
      padding.top + _copyPopupMargin,
      math.max(
        padding.top + _copyPopupMargin,
        size.height - _copyPopupHeight - padding.bottom - _copyPopupMargin,
      ),
    );

    final entry = OverlayEntry(
      builder: (overlayContext) {
        final colorScheme = overlayContext.colorScheme;
        final appLocalizations = overlayContext.appLocalizations;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _dismissCopyOverlay,
              ),
            ),
            Positioned(
              left: left.toDouble(),
              top: top.toDouble(),
              child: Material(
                color: Colors.transparent,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colorScheme.surfaceContainerHigh,
                    shape: AppShape.md,
                    shadows: [
                      BoxShadow(
                        color: colorScheme.shadow.withValues(alpha: 0.18),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: InkWell(
                    customBorder: AppShape.md,
                    onTap: () {
                      _dismissCopyOverlay();
                      unawaited(_copyEndpointValue(value));
                    },
                    child: SizedBox(
                      height: _copyPopupHeight,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            GlyphIcon(
                              AppGlyphs.copy,
                              size: 16,
                              color: colorScheme.primary,
                            ),
                            Text(
                              appLocalizations.accessControlEndpointsCopy,
                              style: overlayContext.textTheme.labelLarge,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    _copyOverlayEntry = entry;
    overlay.insert(entry);
  }

  void _handleBubbleLongPressReleased() {
    if (_copyOverlayEntry == null) {
      return;
    }
    _copyDismissTimer?.cancel();
    _copyDismissTimer = Timer(_copyPopupAutoDismiss, _dismissCopyOverlay);
  }

  void _dismissCopyOverlay() {
    _copyDismissTimer?.cancel();
    _copyDismissTimer = null;
    final entry = _copyOverlayEntry;
    _copyOverlayEntry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  Future<void> _copyEndpointValue(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) {
      return;
    }
    context.showNotifier(
      context.appLocalizations.accessControlEndpointsCopied(value),
    );
  }

  TextStyle _monoTextStyle(BuildContext context) {
    final base = context.textTheme.bodySmall ?? const TextStyle(fontSize: 12);
    return base.toJetBrainsMono.copyWith(
      fontFeatures: const [
        FontFeature.tabularFigures(),
        FontFeature.disable('liga'),
        FontFeature.disable('calt'),
      ],
    );
  }

  EndpointLayoutMetrics _measureLayoutMetrics(
    BuildContext context, {
    required double colWidth,
    required double bodyHeight,
    required TextStyle monoStyle,
  }) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final fontSize = monoStyle.fontSize ?? 12;

    final samplePainter = TextPainter(
      text: TextSpan(text: '0' * 100, style: monoStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final charWidth = samplePainter.width > 0
        ? samplePainter.width / 100.0
        : fontSize * 0.6;
    samplePainter.dispose();

    final oneLinePainter = TextPainter(
      text: TextSpan(text: '0', style: monoStyle),
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    final firstLineHeight = oneLinePainter.height > 0
        ? oneLinePainter.height
        : fontSize * 1.4;
    oneLinePainter.dispose();

    final twoLinePainter = TextPainter(
      text: TextSpan(text: '0\n0', style: monoStyle),
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    final lineAdvance = math.max(
      firstLineHeight,
      twoLinePainter.height - firstLineHeight,
    );
    twoLinePainter.dispose();

    final usableWidth =
        colWidth - _columnHorizontalPadding * 2 - _bubbleHorizontalPadding * 2;
    final maxCharsPerLine = math.max(
      1,
      ((usableWidth - _widthSafetyPx) / charWidth).floor(),
    );

    return EndpointLayoutMetrics(
      maxCharsPerLine: maxCharsPerLine,
      firstLineHeight: firstLineHeight,
      lineAdvance: lineAdvance,
      bubbleVerticalChrome: _bubbleVerticalPadding * 2,
      itemGap: _itemGap,
      bodyHeight: math.max(
        firstLineHeight + _bubbleVerticalPadding * 2,
        bodyHeight,
      ),
    );
  }

  List<CommonPopupMenuItem> _buildSortMenuItems(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final options = <(EndpointSortOrder, String, Glyph)>[
      (
        EndpointSortOrder.countDesc,
        appLocalizations.accessControlEndpointsSortCountDesc,
        AppGlyphs.sort,
      ),
      (
        EndpointSortOrder.countAsc,
        appLocalizations.accessControlEndpointsSortCountAsc,
        AppGlyphs.sort,
      ),
      (
        EndpointSortOrder.recentDesc,
        appLocalizations.accessControlEndpointsSortRecentDesc,
        AppGlyphs.clock,
      ),
      (
        EndpointSortOrder.recentAsc,
        appLocalizations.accessControlEndpointsSortRecentAsc,
        AppGlyphs.clock,
      ),
      (
        EndpointSortOrder.nameAsc,
        appLocalizations.accessControlEndpointsSortNameAsc,
        AppGlyphs.sortAlpha,
      ),
      (
        EndpointSortOrder.nameDesc,
        appLocalizations.accessControlEndpointsSortNameDesc,
        AppGlyphs.sortAlpha,
      ),
    ];
    return [
      for (final (order, label, glyph) in options)
        CommonPopupMenuItem(
          glyph: glyph,
          label: label,
          checked: _sortOrder == order,
          onPressed: () => _handleSelectSort(order),
        ),
    ];
  }

  String? _limitWarningText(AppLocalizations appLocalizations) {
    final ipFull = _snapshot.ipLimitReached;
    final domainFull = _snapshot.domainLimitReached;
    if (ipFull && domainFull) {
      return appLocalizations.accessControlEndpointsLimitBoth;
    }
    if (ipFull) {
      return appLocalizations.accessControlEndpointsLimitIp;
    }
    if (domainFull) {
      return appLocalizations.accessControlEndpointsLimitDomain;
    }
    return null;
  }

  Widget _buildColumn({
    required BuildContext context,
    required String label,
    required int total,
    required List<ProcessEndpointItem> items,
    required TextStyle monoStyle,
  }) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _columnHorizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _columnHeaderHeight,
            child: Row(
              children: [
                Text(
                  label,
                  style: context.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '$total',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: colorScheme.outline,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: _columnBodyVerticalPadding,
              ),
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        appLocalizations.accessControlEndpointsEmpty,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: colorScheme.outline,
                        ),
                      ),
                    )
                  : ClipRect(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: _itemGap,
                        children: [
                          for (final item in items)
                            _EndpointBubble(
                              key: ValueKey('${label}_${item.value}'),
                              item: item,
                              monoStyle: monoStyle,
                              onTap: () => _handleBubbleTap(item.value),
                              onLongPressStart: (pos) =>
                                  _handleBubbleLongPressStart(pos, item.value),
                              onLongPressReleased:
                                  _handleBubbleLongPressReleased,
                            ),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, double bottomInset) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    final limitWarning = _limitWarningText(appLocalizations);
    final tokens = buildVisiblePageTokens(_currentPage, _snapshot.totalPages);

    final pageInput = SizedBox(
      width: 64,
      height: 36,
      child: TextField(
        controller: _pageInputController,
        focusNode: _pageInputFocusNode,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        textInputAction: TextInputAction.go,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(TextInputLimits.number),
        ],
        style: context.textTheme.bodyMedium?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        decoration: InputDecoration(
          isDense: true,
          hintText: appLocalizations.accessControlEndpointsPageInputHint,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 8,
          ),
          filled: true,
          fillColor: colorScheme.surfaceContainerLow,
          border: AppShape.input.copyWith(borderRadius: AppRadius.sm),
        ),
        onSubmitted: (_) => _commitPageInput(),
      ),
    );

    final pagination = Listener(
      onPointerDown: (_) {
        if (_pageInputFocusNode.hasFocus) {
          _suppressNextBlurCommit = true;
        }
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          IconButton(
            tooltip: appLocalizations.accessControlEndpointsPrevPage,
            visualDensity: VisualDensity.compact,
            onPressed: _currentPage > 1
                ? () => _goToPage(_currentPage - 1)
                : null,
            icon: const GlyphIcon(AppGlyphs.chevronBack, size: 18),
          ),
          for (final token in tokens)
            if (token == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '…',
                  style: context.textTheme.labelMedium?.copyWith(
                    color: colorScheme.outline,
                  ),
                ),
              )
            else
              _PageNumberButton(
                page: token,
                selected: token == _currentPage,
                onTap: () => _goToPage(token),
              ),
          IconButton(
            tooltip: appLocalizations.accessControlEndpointsNextPage,
            visualDensity: VisualDensity.compact,
            onPressed: _currentPage < _snapshot.totalPages
                ? () => _goToPage(_currentPage + 1)
                : null,
            icon: const GlyphIcon(AppGlyphs.chevronForward, size: 18),
          ),
        ],
      ),
    );

    final clearButton = TextButton(
      onPressed: _snapshot.hasAnyData ? _handleClearProcessData : null,
      style: TextButton.styleFrom(
        foregroundColor: colorScheme.error,
        visualDensity: VisualDensity.compact,
      ),
      child: Text(appLocalizations.accessControlEndpointsClearData),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(color: colorScheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 560) {
                  return Row(
                    children: [
                      pageInput,
                      Expanded(child: Center(child: pagination)),
                      clearButton,
                    ],
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: pagination,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [pageInput, clearButton],
                    ),
                  ],
                );
              },
            ),
            if (limitWarning != null)
              Text(
                limitWarning,
                textAlign: TextAlign.center,
                style: context.textTheme.labelSmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final monoStyle = _monoTextStyle(context);
    return CommonScaffold(
      title: widget.displayName,
      searchState: AppBarSearchState(onSearch: _handleSearch),
      menuItems: _buildSortMenuItems(context),
      body: AppBarClearance(
        child: Builder(
          builder: (bodyContext) {
            final bottomInset = BottomInsetScope.of(bodyContext);
            return Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final colWidth = math.max(
                        1.0,
                        (constraints.maxWidth - _dividerWidth) / 2,
                      );
                      final bodyHeight = math.max(
                        1.0,
                        constraints.maxHeight -
                            _columnHeaderHeight -
                            _columnBodyVerticalPadding * 2,
                      );
                      final metrics = _measureLayoutMetrics(
                        context,
                        colWidth: colWidth,
                        bodyHeight: bodyHeight,
                        monoStyle: monoStyle,
                      );
                      _updateLayoutMetrics(metrics);

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildColumn(
                              context: context,
                              label: appLocalizations
                                  .accessControlEndpointsIpColumn,
                              total: _snapshot.ipTotal,
                              items: _snapshot.ips,
                              monoStyle: monoStyle,
                            ),
                          ),
                          VerticalDivider(
                            width: _dividerWidth,
                            thickness: _dividerWidth,
                            color: context.colorScheme.outlineVariant,
                          ),
                          Expanded(
                            child: _buildColumn(
                              context: context,
                              label: appLocalizations
                                  .accessControlEndpointsDomainColumn,
                              total: _snapshot.domainTotal,
                              items: _snapshot.domains,
                              monoStyle: monoStyle,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                _buildBottomBar(bodyContext, bottomInset),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EndpointBubble extends StatelessWidget {
  final ProcessEndpointItem item;
  final TextStyle monoStyle;
  final VoidCallback onTap;
  final ValueChanged<Offset> onLongPressStart;
  final VoidCallback onLongPressReleased;

  const _EndpointBubble({
    super.key,
    required this.item,
    required this.monoStyle,
    required this.onTap,
    required this.onLongPressStart,
    required this.onLongPressReleased,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final lines = item.lines.isEmpty ? [item.value] : item.lines;
    final isMultiLine = lines.length > 1 || item.suffixOnNewLine;
    final shape = isMultiLine ? AppShape.lg : AppShape.full;
    final suffixStyle = monoStyle.copyWith(
      color: colorScheme.primary,
      fontWeight: FontWeight.w600,
    );

    return RawGestureDetector(
      gestures: {
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              TapGestureRecognizer.new,
              (instance) {
                instance.onTap = onTap;
              },
            ),
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () =>
                  LongPressGestureRecognizer(duration: _longPressCopyDuration),
              (instance) {
                instance.onLongPressStart = (details) {
                  onLongPressStart(details.globalPosition);
                };
                instance.onLongPressEnd = (_) => onLongPressReleased();
                instance.onLongPressCancel = onLongPressReleased;
              },
            ),
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: colorScheme.surfaceContainerLow,
            shape: shape,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: _bubbleHorizontalPadding,
              vertical: _bubbleVerticalPadding,
            ),
            child: Semantics(
              label: '${item.value}${item.countSuffix}',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < lines.length; i++)
                    if (i == lines.length - 1 && !item.suffixOnNewLine)
                      Text.rich(
                        TextSpan(
                          style: monoStyle.copyWith(
                            color: colorScheme.onSurface,
                          ),
                          children: [
                            TextSpan(text: lines[i]),
                            TextSpan(
                              text: item.countSuffix,
                              style: suffixStyle,
                            ),
                          ],
                        ),
                        maxLines: 1,
                        softWrap: false,
                      )
                    else
                      Text(
                        lines[i],
                        maxLines: 1,
                        softWrap: false,
                        style: monoStyle.copyWith(color: colorScheme.onSurface),
                      ),
                  if (item.suffixOnNewLine)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        item.countSuffix,
                        maxLines: 1,
                        softWrap: false,
                        style: suffixStyle,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageNumberButton extends StatelessWidget {
  final int page;
  final bool selected;
  final VoidCallback onTap;

  const _PageNumberButton({
    required this.page,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: selected ? colorScheme.primaryContainer : Colors.transparent,
        shape: AppShape.sm,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: AppShape.sm,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Center(
                child: Text(
                  '$page',
                  style: context.textTheme.labelMedium?.copyWith(
                    color: selected
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
