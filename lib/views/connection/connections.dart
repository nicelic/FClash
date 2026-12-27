import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ConnectionsView extends ConsumerStatefulWidget {
  final ScrollController? scrollController;
  final Future<List<TrackerInfo>> Function()? connectionsReader;

  const ConnectionsView({
    super.key,
    this.scrollController,
    @visibleForTesting this.connectionsReader,
  });

  @override
  ConsumerState<ConnectionsView> createState() => _ConnectionsViewState();
}

class _ConnectionsViewState extends ConsumerState<ConnectionsView>
    with RouteMotionHoldMixin<ConnectionsView> {
  CoreController get _core => ref.read(coreHandlerProvider);
  late final ConnectionStore _store;

  final _listController = TrackerInfoListController();
  // Each view needs a distinct identity for the shared store client registry.
  final _client = Object(); // ignore: prefer_const_constructors
  late final ScrollController _scrollController;
  var _registered = false;

  @override
  void initState() {
    super.initState();
    _store = ref.read(connectionStoreProvider.notifier);
    _scrollController =
        widget.scrollController ?? sheetScrollController(context);
    ref.listenManual(
      connectionStoreProvider.select((state) => state.trackerInfos),
      (_, trackerInfos) {
        updateWhenRouteSettled(
          () => _listController.setTrackerInfos(trackerInfos),
        );
      },
      fireImmediately: true,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isTabActive = PageActivityScope.isActiveOf(context);
    final isActive = PageActivityScope.isRouteVisibleOf(context);
    if (!_registered) {
      _registered = true;
      _store.attach(
        _client,
        active: isActive,
        hibernate: !isTabActive,
        reader: widget.connectionsReader,
      );
    } else {
      _store.setClientActive(_client, isActive, hibernate: !isTabActive);
      if (!isActive) {
        _listController.clearSearchCache();
      }
    }
  }

  List<IconButtonData> _buildActions() {
    return [
      IconButtonData(
        glyph: AppGlyphs.clearAll,
        tooltip: context.appLocalizations.closeConnections,
        onPressed: () async {
          unawaited(_core.closeConnections());
          await _store.refresh();
        },
      ),
    ];
  }

  Future<void> _handleBlockConnection(String id) async {
    await _core.closeConnection(id);
    await _store.refresh();
  }

  @override
  void dispose() {
    if (_registered) {
      _store.detach(_client);
    }
    _listController.dispose();
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final sortOrder = ref.watch(
      connectionStoreProvider.select((state) => state.sortOrder),
    );
    final isFocused = ref.watch(
      connectionStoreProvider.select((state) => state.isFocused),
    );
    return CommonScaffold(
      title: PageLabel.connections.label,
      onKeywordsUpdate: _listController.updateKeywords,
      searchState: AppBarSearchState(onSearch: _listController.search),
      iconActions: const [],
      actions: [
        _ConnectionSortButton(
          sortOrder: sortOrder,
          onSelected: _store.setSortOrder,
        ),
        AppBarActionButton(data: _buildActions().single),
      ],
      body: ValueListenableBuilder<TrackerInfosState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final connections = _listController.filteredList;
          return NullStatusSwitcher(
            isEmpty: connections.isEmpty,
            isSearching: state.isSearching,
            holdsArrival: true,
            nullStatus: NullStatus(
              label: appLocalizations.nullTip(appLocalizations.connections),
              illustration: NullStatusIllustration.connections,
            ),
            child: TrackerInfoAnimatedList(
              controller: _scrollController,
              padding: EdgeInsets.only(
                top: context.contentTopPadding,
                bottom: 16 + BottomInsetScope.of(context),
              ),
              trackerInfos: connections,
              animateChanges: isFocused,
              detailTitle: appLocalizations.details(
                appLocalizations.connection,
              ),
              actionBuilder: (trackerInfo) {
                final metadata = trackerInfo.metadata;
                final hasProcess =
                    metadata.process.trim().isNotEmpty ||
                    metadata.processPath.trim().isNotEmpty;
                if (!hasProcess) {
                  return _BlockConnectionButton(
                    onPressed: () {
                      _handleBlockConnection(trackerInfo.id);
                    },
                  );
                }
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    _ProcessAccessMenuButton(trackerInfo: trackerInfo),
                    _BlockConnectionButton(
                      onPressed: () {
                        _handleBlockConnection(trackerInfo.id);
                      },
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _ConnectionSortButton extends StatelessWidget {
  final ConnectionSortOrder sortOrder;
  final ValueChanged<ConnectionSortOrder> onSelected;

  const _ConnectionSortButton({
    required this.sortOrder,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return CommonPopupBox(
      targetBuilder: (open) => IconButton(
        tooltip: context.appLocalizations.sort,
        onPressed: () => open(offset: Offset(0, context.isMobileView ? 0 : 20)),
        icon: const GlyphIcon(AppGlyphs.sort),
      ),
      popupBuilder: (_) => CommonPopupMenu(
        items: [
          for (final order in const [
            ConnectionSortOrder.timeDesc,
            ConnectionSortOrder.speedDesc,
            ConnectionSortOrder.trafficDesc,
          ])
            CommonPopupMenuItem(
              glyph: _isSelected(order)
                  ? AppGlyphs.radioOn
                  : AppGlyphs.radioOff,
              label: _label(context, order),
              onPressed: () => onSelected(_select(order)),
            ),
        ],
      ),
    );
  }

  bool _isSelected(ConnectionSortOrder descendingOrder) {
    return _groupOf(sortOrder) == _groupOf(descendingOrder);
  }

  ConnectionSortOrder _select(ConnectionSortOrder descendingOrder) {
    if (_groupOf(sortOrder) != _groupOf(descendingOrder)) {
      return descendingOrder;
    }
    return sortOrder == descendingOrder
        ? _ascendingOf(descendingOrder)
        : descendingOrder;
  }

  String _label(BuildContext context, ConnectionSortOrder descendingOrder) {
    final label = switch (descendingOrder) {
      ConnectionSortOrder.timeDesc ||
      ConnectionSortOrder.timeAsc => context.appLocalizations.sortByTime,
      ConnectionSortOrder.speedDesc ||
      ConnectionSortOrder.speedAsc => context.appLocalizations.sortBySpeed,
      ConnectionSortOrder.trafficDesc ||
      ConnectionSortOrder.trafficAsc => context.appLocalizations.sortByTraffic,
    };
    final direction =
        _isSelected(descendingOrder) && sortOrder != descendingOrder
        ? '↑'
        : '↓';
    return '$label $direction';
  }

  int _groupOf(ConnectionSortOrder order) {
    return order.index ~/ 2;
  }

  ConnectionSortOrder _ascendingOf(ConnectionSortOrder order) {
    return switch (order) {
      ConnectionSortOrder.timeDesc => ConnectionSortOrder.timeAsc,
      ConnectionSortOrder.timeAsc => ConnectionSortOrder.timeAsc,
      ConnectionSortOrder.speedDesc => ConnectionSortOrder.speedAsc,
      ConnectionSortOrder.speedAsc => ConnectionSortOrder.speedAsc,
      ConnectionSortOrder.trafficDesc => ConnectionSortOrder.trafficAsc,
      ConnectionSortOrder.trafficAsc => ConnectionSortOrder.trafficAsc,
    };
  }
}

class _ProcessAccessMenuButton extends ConsumerWidget {
  final TrackerInfo trackerInfo;

  const _ProcessAccessMenuButton({required this.trackerInfo});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final platformKey = currentAccessControlPlatformKey();
    final metadata = trackerInfo.metadata;
    final processName = metadata.process.trim();
    final processPath = metadata.processPath.trim();
    final defaultMatchType = platformKey != 'android' && processPath.isNotEmpty
        ? AppAccessMatchType.processPath
        : AppAccessMatchType.processName;
    final isWindows = platformKey == 'windows';
    final defaultId = normalizeProcessKey(
      process: processName,
      processPath: processPath,
      matchType: defaultMatchType,
      isWindows: isWindows,
    );
    final currentRule = ref.watch(
      appAccessControlSettingProvider.select(
        (state) => state.findMatchingRule(
          platformKey,
          processName: processName,
          processPath: processPath,
          isWindows: isWindows,
        ),
      ),
    );
    final currentAction = currentRule?.action;
    final displayName = processName.isNotEmpty
        ? processName
        : extractProcessBasename(processPath);

    Future<void> applyAction(AppAccessAction? action) async {
      final result = await applyAppAccessRuleChange(
        ref,
        platformKey: platformKey,
        id: currentRule?.id ?? defaultId,
        action: action,
        matchType: currentRule?.matchType ?? defaultMatchType,
        displayName: displayName,
        processName: processName.isNotEmpty ? processName : displayName,
        processPath: processPath,
      );
      if (!context.mounted) {
        return;
      }
      if (result.changed && !result.isEffective) {
        context.showNotifier(
          appLocalizations.accessControlRuleSavedInactive,
          level: MessageLevel.warning,
        );
        return;
      }
      if (action != AppAccessAction.proxy) {
        return;
      }
      final profileId = ref.read(currentProfileIdProvider);
      final snapshot = ref.read(appAccessFallbackStatusProvider);
      if (snapshot != null &&
          snapshot.profileId == profileId &&
          snapshot.resolution.needsSelection) {
        context.showNotifier(
          appLocalizations.accessControlFallbackMissing,
          level: MessageLevel.warning,
        );
      }
    }

    return CommonPopupBox(
      targetBuilder: (open) => Tooltip(
        message: appLocalizations.accessControl,
        child: Semantics(
          button: true,
          child: InkResponse(
            onTap: () => open(offset: Offset(0, context.isMobileView ? 0 : 20)),
            radius: 14,
            child: SizedBox.square(
              dimension: 28,
              child: Center(
                child: GlyphIcon(
                  AppGlyphs.appsList,
                  size: 16,
                  color: currentAction == null
                      ? context.colorScheme.onSurfaceVariant
                      : context.colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
      popupBuilder: (_) => CommonPopupMenu(
        items: [
          CommonPopupMenuItem(
            label: appLocalizations.defaultText,
            checked: currentAction == null,
            onPressed: () => unawaited(applyAction(null)),
          ),
          CommonPopupMenuItem(
            label: appLocalizations.direct,
            checked: currentAction == AppAccessAction.direct,
            onPressed: () => unawaited(applyAction(AppAccessAction.direct)),
          ),
          CommonPopupMenuItem(
            label: appLocalizations.proxies,
            checked: currentAction == AppAccessAction.proxy,
            onPressed: () => unawaited(applyAction(AppAccessAction.proxy)),
          ),
          CommonPopupMenuItem(
            label: appLocalizations.accessControlReject,
            checked: currentAction == AppAccessAction.reject,
            onPressed: () => unawaited(applyAction(AppAccessAction.reject)),
          ),
        ],
      ),
    );
  }
}

// One per live row: an IconButton would add a theme animation to each.
class _BlockConnectionButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _BlockConnectionButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: context.appLocalizations.blockConnection,
      child: Semantics(
        button: true,
        child: InkResponse(
          onTap: onPressed,
          radius: 14,
          child: SizedBox.square(
            dimension: 28,
            child: Center(
              child: GlyphIcon(
                AppGlyphs.block,
                size: 16,
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
