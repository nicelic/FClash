import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RequestsView extends ConsumerStatefulWidget {
  final ScrollController? scrollController;

  const RequestsView({super.key, this.scrollController});

  @override
  ConsumerState<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends ConsumerState<RequestsView>
    with RouteMotionHoldMixin<RequestsView> {
  final _listController = TrackerInfoListController();
  final _reclaimer = DeferredReclaimer();
  final _streamClient = Object();
  late final RequestsStreamActiveStore _streamStore;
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
    _streamStore = ref.read(requestsStreamActiveProvider.notifier);
    _isVisible = ref.read(appVisibleProvider);
    _scrollController =
        widget.scrollController ??
        sheetScrollController(context, initialScrollOffset: double.maxFinite);
    _listController.setTrackerInfos(ref.read(requestsProvider).list);
    _syncStreamActive();
    ref.listenManual(appVisibleProvider, (_, next) {
      if (_isVisible == next) {
        return;
      }
      _isVisible = next;
      _syncStreamActive();
      if (next) {
        if (_isTabActive) {
          _reclaimer.cancel();
        }
        if (_isPageActive && _pendingRefresh) {
          _flushPendingRequests();
        }
      } else {
        _pauseAndMaybeHibernate(hibernate: true);
      }
    });
    ref.listenManual(requestsProvider.select((state) => state.revision), (
      _,
      _,
    ) {
      updateRequestsThrottler();
    });
  }

  void _syncStreamActive() {
    final active = _isPageActive && _isVisible;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      _streamStore.setActive(_streamClient, active);
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _streamStore.setActive(_streamClient, _isPageActive && _isVisible);
      }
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
    _syncStreamActive();
    if (_isPageActive && _isVisible) {
      _reclaimer.cancel();
      if (_pendingRefresh) {
        _flushPendingRequests();
      }
    } else if (!_isPageActive) {
      _pauseAndMaybeHibernate(hibernate: !_isTabActive || !_isVisible);
    }
  }

  void _pauseAndMaybeHibernate({required bool hibernate}) {
    throttler.cancel(FunctionTag.requests);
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

  @override
  void dispose() {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      _streamStore.release(_streamClient);
    } else {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => _streamStore.release(_streamClient),
      );
    }
    _reclaimer.cancel();
    throttler.cancel(FunctionTag.requests);
    _listController.dispose();
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  void _flushPendingRequests() {
    _pendingRefresh = false;
    final list = ref.read(requestsProvider).list;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      updateWhenRouteSettled(() => _listController.setTrackerInfos(list));
      return;
    }
    scheduleMicrotask(() {
      if (mounted && _isPageActive && _isVisible) {
        updateWhenRouteSettled(
          () =>
              _listController.setTrackerInfos(ref.read(requestsProvider).list),
        );
      }
    });
  }

  void updateRequestsThrottler() {
    if (!_isPageActive || !_isVisible) {
      _pendingRefresh = true;
      return;
    }
    throttler.call(FunctionTag.requests, () {
      if (!mounted) {
        return;
      }
      if (!_isPageActive || !_isVisible) {
        _pendingRefresh = true;
        return;
      }
      _flushPendingRequests();
    }, duration: renderThrottleDuration);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      title: PageLabel.requests.label,
      searchState: AppBarSearchState(onSearch: _listController.search),
      onKeywordsUpdate: _listController.updateKeywords,
      body: ValueListenableBuilder<TrackerInfosState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final requests = state.list;
          return NullStatusSwitcher(
            isEmpty: requests.isEmpty,
            isSearching: state.isSearching,
            nullStatus: NullStatus(
              label: appLocalizations.nullTip(appLocalizations.requests),
              illustration: NullStatusIllustration.requests,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: FloatingScrollbar(
                controller: _scrollController,
                hintBuilder: (fraction) {
                  final index = (fraction * (requests.length - 1)).round();
                  return requests[index].start.showFull;
                },
                child: ScrollToEndBox(
                  controller: _scrollController,
                  enable: state.autoScrollToEnd,
                  onCancelToEnd: () {
                    _listController.setAutoScrollToEnd(false);
                  },
                  onResumeToEnd: () {
                    _listController.resumeAutoScrollToEnd(
                      ref.read(requestsProvider).list,
                    );
                  },
                  child: TrackerInfoList(
                    reverse: true,
                    shrinkWrap: true,
                    physics: _physics,
                    controller: _scrollController,
                    padding: EdgeInsets.only(
                      top: context.contentTopPadding,
                      bottom: 16 + BottomInsetScope.of(context),
                    ),
                    trackerInfos: requests,
                    detailTitle: appLocalizations.details(
                      appLocalizations.request,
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
