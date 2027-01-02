import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import 'tracker_info_item.dart';

bool _watchShowTrackerIcon(WidgetRef ref) {
  return ref.watch(
    patchClashConfigProvider.select(
      (state) =>
          state.findProcessMode == FindProcessMode.always && system.isAndroid,
    ),
  );
}

class TrackerInfoListController extends ValueNotifier<TrackerInfosState> {
  final _searchTexts = <String, String>{};

  TrackerInfoListController() : super(const TrackerInfosState());

  void search(String query) {
    value = value.copyWith(query: query);
  }

  void updateKeywords(List<String> keywords) {
    value = value.copyWith(keywords: keywords);
  }

  List<TrackerInfo> get filteredList {
    final state = value;
    final searchQuery = SearchQuery(state.query);
    if (state.keywords.isEmpty && searchQuery.isEmpty) {
      return state.trackerInfos;
    }
    return state.trackerInfos
        .where(
          (trackerInfo) => state.keywords.every(
            (keyword) =>
                keyword == trackerInfo.metadata.process ||
                trackerInfo.chains.contains(keyword),
          ),
        )
        .where((trackerInfo) {
          if (searchQuery.isEmpty) {
            return true;
          }
          final text = _searchTexts[trackerInfo.id] ??= SearchQuery.textOf(
            trackerInfo.searchFields,
          );
          return searchQuery.matchesText(text);
        })
        .toList();
  }

  void setTrackerInfos(List<TrackerInfo> trackerInfos) {
    if (identical(trackerInfos, value.trackerInfos)) {
      return;
    }
    final nextList = value.autoScrollToEnd
        ? trackerInfos
        : retainTrimmedHead(
            value.trackerInfos,
            trackerInfos,
            platformMaxRequestsLength,
          );
    if (value.query.isEmpty) {
      if (_searchTexts.isNotEmpty) {
        _searchTexts.clear();
      }
    } else if (_searchTexts.length > nextList.length) {
      final liveIds = {for (final item in nextList) item.id};
      _searchTexts.removeWhere((id, _) => !liveIds.contains(id));
    }
    value = value.copyWith(trackerInfos: nextList);
  }

  void setAutoScrollToEnd(bool autoScrollToEnd) {
    value = value.copyWith(autoScrollToEnd: autoScrollToEnd);
  }

  void resumeAutoScrollToEnd(List<TrackerInfo> trackerInfos) {
    value = value.copyWith(autoScrollToEnd: true, trackerInfos: trackerInfos);
  }

  void clearItems() {
    _searchTexts.clear();
    if (value.trackerInfos.isEmpty) {
      return;
    }
    value = value.copyWith(trackerInfos: const []);
  }

  void trimToRecent(int count) {
    _searchTexts.clear();
    if (value.trackerInfos.length <= count) {
      return;
    }
    final start = value.trackerInfos.length - count;
    value = value.copyWith(
      trackerInfos: List<TrackerInfo>.unmodifiable(
        value.trackerInfos.sublist(start),
      ),
    );
  }

  void clearSearchCache() {
    _searchTexts.clear();
  }
}

class TrackerInfoList extends ConsumerWidget {
  final List<TrackerInfo> trackerInfos;
  final String detailTitle;
  final ScrollController? controller;
  final bool reverse;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry? padding;
  final Widget? Function(TrackerInfo trackerInfo)? actionBuilder;

  const TrackerInfoList({
    super.key,
    required this.trackerInfos,
    required this.detailTitle,
    this.controller,
    this.reverse = false,
    this.shrinkWrap = false,
    this.physics,
    this.padding,
    this.actionBuilder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showIcon = _watchShowTrackerIcon(ref);
    return SuperListView.separated(
      reverse: reverse,
      shrinkWrap: shrinkWrap,
      physics: physics,
      controller: controller,
      padding: padding,
      itemCount: trackerInfos.length,
      extentEstimation: zeroDividerExtentEstimation,
      separatorBuilder: (_, _) => const Divider(height: 0),
      itemBuilder: (_, index) => _buildTrackerInfoItem(
        context,
        trackerInfos[index],
        isLive: false,
        showIcon: showIcon,
        detailTitle: detailTitle,
        actionBuilder: actionBuilder,
      ),
    );
  }
}

/// Same rows as [TrackerInfoList], but diffed by connection id so closed
/// connections collapse out and surviving rows slide to their new slot.
class TrackerInfoAnimatedList extends ConsumerStatefulWidget {
  final List<TrackerInfo> trackerInfos;
  final String detailTitle;
  final ScrollController? controller;
  final EdgeInsetsGeometry? padding;
  final bool animateChanges;
  final Widget? Function(TrackerInfo trackerInfo)? actionBuilder;

  const TrackerInfoAnimatedList({
    super.key,
    required this.trackerInfos,
    required this.detailTitle,
    this.controller,
    this.padding,
    this.animateChanges = true,
    this.actionBuilder,
  });

  @override
  ConsumerState<TrackerInfoAnimatedList> createState() =>
      _TrackerInfoAnimatedListState();
}

class _TrackerInfoAnimatedListState
    extends ConsumerState<TrackerInfoAnimatedList>
    with WidgetsBindingObserver, ActivePollingMixin<TrackerInfoAnimatedList> {
  final _minuteTick = ValueNotifier<int>(0);

  @override
  Duration get pollInterval => const Duration(minutes: 1);

  @override
  bool get pollOnStart => false;

  @override
  Future<void> poll(PollGuard isCurrent) async {
    _minuteTick.value++;
  }

  @override
  void dispose() {
    _minuteTick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showIcon = _watchShowTrackerIcon(ref);
    return TimeTickScope(
      tick: _minuteTick,
      child: KeyedAnimatedList<TrackerInfo>(
        controller: widget.controller,
        padding: widget.padding,
        items: widget.trackerInfos,
        animateChanges: widget.animateChanges,
        keyOf: (trackerInfo) => trackerInfo.id,
        separator: const Divider(height: 0),
        itemBuilder: (context, trackerInfo) => _buildTrackerInfoItem(
          context,
          trackerInfo,
          isLive: true,
          showIcon: showIcon,
          detailTitle: widget.detailTitle,
          actionBuilder: widget.actionBuilder,
        ),
      ),
    );
  }
}

Widget _buildTrackerInfoItem(
  BuildContext context,
  TrackerInfo trackerInfo, {
  required bool isLive,
  required bool showIcon,
  required String detailTitle,
  required Widget? Function(TrackerInfo trackerInfo)? actionBuilder,
}) {
  return TrackerInfoItem(
    key: Key(trackerInfo.id),
    trackerInfo: trackerInfo,
    isLive: isLive,
    showIcon: showIcon,
    onClickKeyword: (value) {
      context.commonScaffoldState?.addKeyword(value);
    },
    action: actionBuilder?.call(trackerInfo),
    detailTitle: detailTitle,
  );
}
