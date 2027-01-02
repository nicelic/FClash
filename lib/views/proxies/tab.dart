import 'dart:async';
import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'common.dart';

class ProxiesTabView extends ConsumerStatefulWidget {
  const ProxiesTabView({super.key});

  @override
  ConsumerState<ProxiesTabView> createState() => ProxiesTabViewState();
}

class ProxiesTabViewState extends ConsumerState<ProxiesTabView>
    with TickerProviderStateMixin {
  TabController? _tabController;
  final _hasMoreButtonNotifier = ValueNotifier<bool>(false);
  final Map<String, ScrollController> _scrollControllers = {};
  final Map<String, PageStorageKey<String>> _pageStorageKeys = {};
  int _columns = 1;

  @override
  void initState() {
    super.initState();
    ref.listenManual(proxiesTabControllerStateProvider, (prev, next) {
      if (prev == next) {
        return;
      }
      if (!stringListEquality.equals(prev?.groupNames, next.groupNames)) {
        final groupNames = next.groupNames;
        final currentGroupName = next.currentGroupName;
        final index = groupNames.indexWhere((item) => item == currentGroupName);
        _updateTabController(groupNames.length, index);
        _pruneScrollControllers(
          ref.read(proxiesTabStateProvider).groups,
          ref.read(currentProfileIdProvider),
        );
      }
    }, fireImmediately: true);
    ref.listenManual(currentProfileIdProvider, (prev, next) {
      if (prev != next) {
        _pruneScrollControllers(ref.read(proxiesTabStateProvider).groups, next);
      }
    });
  }

  @override
  void dispose() {
    _destroyTabController();
    _hasMoreButtonNotifier.dispose();
    _pageStorageKeys.clear();
    for (final controller in _scrollControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  ScrollController _scrollControllerOf(String groupName) {
    return _scrollControllers.putIfAbsent(groupName, ScrollController.new);
  }

  PageStorageKey<String> _pageStorageKeyOf(int? profileId, String groupName) {
    final key =
        '${profileId}_${ScrollPositionCacheKey.proxiesTabList.name}_$groupName';
    return _pageStorageKeys.putIfAbsent(key, () => PageStorageKey<String>(key));
  }

  // The page of a dropped group still holds its controller until this frame
  // unmounts it.
  void _pruneScrollControllers(List<Group> groups, int? profileId) {
    final names = {for (final group in groups) group.name};
    final liveKeys = {
      for (final group in groups)
        '${profileId}_${ScrollPositionCacheKey.proxiesTabList.name}_${group.name}',
    };
    _pageStorageKeys.removeWhere((key, _) => !liveKeys.contains(key));
    final dropped = [
      for (final entry in _scrollControllers.entries)
        if (!names.contains(entry.key)) entry,
    ];
    for (final entry in dropped) {
      _scrollControllers.remove(entry.key);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => entry.value.dispose(),
      );
    }
  }

  void scrollToGroupSelected() {
    final group = currentGroup;
    final controller = _scrollControllers[group?.name];
    if (group == null || controller == null) {
      return;
    }
    final cardType = ref.read(proxiesTabStateProvider).proxyCardType;
    final rowOffset = selectedRowOffset(
      proxies: group.all,
      selectedProxyName: ref.read(selectedProxyNameProvider(group.name)),
      columns: _columns,
      rowExtent: getRowExtent(cardType),
    );
    if (rowOffset == null) {
      return;
    }
    animateScrollTo(controller, rowOffset);
  }

  Future<void> delayTestCurrentGroup() async {
    final group = currentGroup;
    if (group == null) {
      return;
    }
    await ref
        .read(proxiesActionProvider.notifier)
        .delayTestPageGroup(group.name);
  }

  Group? get currentGroup {
    return _getGroup(_tabController?.index);
  }

  Group? _getGroup(int? index) {
    final groups = ref.read(proxiesTabStateProvider).groups;
    if (index == null || index < 0 || index >= groups.length) {
      return null;
    }
    return groups[index];
  }

  Widget _buildMoreButton() {
    return Consumer(
      builder: (_, ref, _) {
        final isMobileView = ref.watch(isMobileViewProvider);
        return IconButton(
          tooltip: context.appLocalizations.more,
          onPressed: _showMoreMenu,
          iconSize: 20,
          icon: isMobileView
              ? const GlyphIcon(AppGlyphs.chevronDown)
              : const GlyphIcon(AppGlyphs.chevronForward),
        );
      },
    );
  }

  Widget _buildTabsFadeOverlay(BuildContext context) {
    final surface = context.colorScheme.surface;
    final fadeWidth = kTabLabelPadding.right;
    return PositionedDirectional(
      top: 0,
      bottom: 0,
      end: 0,
      width: kMinInteractiveDimension + fadeWidth,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: [surface.withValues(alpha: 0), surface, surface],
              stops: [
                0,
                fadeWidth / (kMinInteractiveDimension + fadeWidth),
                1,
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showMoreMenu() {
    showSheet(
      context: context,
      builder: (_) {
        return CommonScaffold(
          body: Builder(
            builder: (context) => SingleChildScrollView(
              padding: const EdgeInsets.all(
                16,
              ).copyWith(top: context.contentTopPadding),
              child: Consumer(
                builder: (_, ref, _) {
                  final state = ref.watch(proxiesTabControllerStateProvider);
                  final groupNames = state.groupNames;
                  final currentGroupName = state.currentGroupName;
                  return SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      runSpacing: 8,
                      spacing: 8,
                      children: [
                        for (final groupName in groupNames)
                          SettingTextCard(
                            groupName,
                            onPressed: () {
                              final index = groupNames.indexWhere(
                                (item) => item == groupName,
                              );
                              if (index == -1) return;
                              _tabController?.animateTo(index);
                              ref
                                  .read(proxiesActionProvider.notifier)
                                  .updateCurrentGroupName(groupName);
                              Navigator.of(context).pop();
                            },
                            isSelected: groupName == currentGroupName,
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          title: context.appLocalizations.proxyGroup,
        );
      },
    );
  }

  void _tabControllerListener([int? index]) {
    final group = _getGroup(index ?? _tabController?.index);
    if (group == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      ref
          .read(proxiesActionProvider.notifier)
          .updateCurrentGroupName(group.name);
    });
  }

  void _destroyTabController() {
    _tabController?.removeListener(_tabControllerListener);
    _tabController?.dispose();
    _tabController = null;
  }

  // An empty group list keeps the previous controller: the outgoing tab bar
  // still drives it while the empty state animates in.
  void _updateTabController(int length, int index) {
    if (length == 0) {
      return;
    }
    _destroyTabController();
    final realIndex = index == -1 ? 0 : index;
    final controller = TabController(
      length: length,
      initialIndex: realIndex,
      vsync: this,
    );
    _tabController = controller;
    _tabControllerListener(realIndex);
    controller.addListener(_tabControllerListener);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    ref.watch(themeSettingProvider.select((state) => state.textScale));
    final state = ref.watch(proxiesTabStateProvider);
    final proxiesLayout = ref.watch(
      proxiesStyleSettingProvider.select((state) => state.layout),
    );
    final isSearching = ref.watch(
      queryProvider(
        QueryTag.proxies,
      ).select((query) => SearchQuery(query).isNotEmpty),
    );
    final groups = state.groups;
    final profileId = ref.watch(currentProfileIdProvider);
    return NullStatusSwitcher(
      isEmpty: groups.isEmpty || _tabController == null,
      isSearching: isSearching,
      nullStatus: NullStatus(
        illustration: NullStatusIllustration.proxies,
        label: appLocalizations.nullTip(appLocalizations.proxies),
      ),
      child: AppBarClearance(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NotificationListener<ScrollMetricsNotification>(
              onNotification: (scrollNotification) {
                _hasMoreButtonNotifier.value =
                    scrollNotification.metrics.maxScrollExtent > 0;
                return false;
              },
              child: ValueListenableBuilder(
                valueListenable: _hasMoreButtonNotifier,
                builder: (_, hasMore, moreButton) {
                  final tabBar = TabBar(
                    controller: _tabController,
                    padding: EdgeInsetsDirectional.only(
                      start: 16,
                      end: hasMore ? kMinInteractiveDimension : 16,
                    ),
                    dividerColor: Colors.transparent,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      for (final group in groups)
                        Tab(
                          child: Builder(
                            builder: (context) {
                              return EmojiText(
                                group.name,
                                style: DefaultTextStyle.of(context).style,
                              );
                            },
                          ),
                        ),
                    ],
                  );
                  return Stack(
                    alignment: AlignmentDirectional.centerEnd,
                    children: [
                      tabBar,
                      if (hasMore) _buildTabsFadeOverlay(context),
                      if (hasMore) moreButton!,
                    ],
                  );
                },
                child: _buildMoreButton(),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (_, constraints) {
                  final columns = getProxiesColumns(
                    max(constraints.maxWidth - 32, 0),
                    proxiesLayout,
                  );
                  _columns = columns;
                  return TabBarView(
                    controller: _tabController,
                    children: [
                      for (final group in groups)
                        ProxyGroupView(
                          key: ValueKey(group.name),
                          controller: _scrollControllerOf(group.name),
                          pageStorageKey: _pageStorageKeyOf(
                            profileId,
                            group.name,
                          ),
                          group: group,
                          columns: columns,
                          cardType: state.proxyCardType,
                          profileId: profileId,
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProxyGroupView extends ConsumerWidget {
  final Group group;
  final ScrollController controller;
  final int columns;
  final ProxyCardType cardType;
  final bool shrinkWrap;
  final double topPadding;
  final PageStorageKey<String>? pageStorageKey;
  final int? profileId;

  const ProxyGroupView({
    super.key,
    required this.group,
    required this.controller,
    required this.columns,
    required this.cardType,
    this.shrinkWrap = false,
    this.topPadding = 16,
    this.pageStorageKey,
    this.profileId,
  });

  PageStorageKey<String> _getPageStorageKey(WidgetRef ref) {
    if (pageStorageKey != null) {
      return pageStorageKey!;
    }
    final profile = ref.read(currentProfileProvider);
    final key =
        '${profile?.id}_${ScrollPositionCacheKey.proxiesTabList.name}_${group.name}';
    return PageStorageKey<String>(key);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proxies = group.all;
    final bottomInset = BottomInsetScope.of(context);
    final reserveProxyRow = ref.watch(isMobileViewProvider);
    final resolvedProfileId = profileId ?? ref.watch(currentProfileIdProvider);
    final resolvedTestUrl = ref.watch(realTestUrlProvider(group.testUrl));
    final groupsByName = ref.watch(groupsByNameProvider);
    return CommonScrollBar(
      controller: controller,
      thumbVisibility: true,
      child: GridView.builder(
        key: _getPageStorageKey(ref),
        controller: controller,
        shrinkWrap: shrinkWrap,
        padding: EdgeInsets.only(
          top: topPadding,
          left: 16,
          right: 16,
          bottom:
              16 +
              (reserveProxyRow
                  ? max(bottomInset, getRowExtent(cardType))
                  : bottomInset),
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: proxyGridSpacing,
          crossAxisSpacing: 8,
          mainAxisExtent: getItemHeight(cardType),
        ),
        itemCount: proxies.length,
        itemBuilder: (_, index) {
          final proxy = proxies[index];
          return ProxyCard(
            testUrl: group.testUrl,
            resolvedTestUrl: resolvedTestUrl,
            isGroup: groupsByName.containsKey(proxy.name),
            profileId: resolvedProfileId,
            groupType: group.type,
            type: cardType,
            proxy: proxy,
            groupName: group.name,
          );
        },
      ),
    );
  }
}
