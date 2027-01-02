import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bubble.dart';
import 'common.dart';

void selectGroupProxy(
  WidgetRef ref, {
  required String groupName,
  required GroupType groupType,
  required String proxyName,
}) {
  final isComputedSelected = groupType.isComputedSelected;
  if (isComputedSelected || groupType == GroupType.Selector) {
    final currentProxyName = ref.read(proxyNameProvider(groupName));
    final nextProxyName = switch (isComputedSelected) {
      true => currentProxyName == proxyName ? '' : proxyName,
      false => proxyName,
    };
    ref
        .read(proxiesActionProvider.notifier)
        .changeProxyDebounce(groupName, nextProxyName);
    return;
  }
  dialogs.showNotifier(
    currentAppLocalizations.notSelectedTip,
    level: MessageLevel.warning,
  );
}

class ProxyCard extends ConsumerStatefulWidget {
  final String groupName;
  final Proxy proxy;
  final GroupType groupType;
  final ProxyCardType type;
  final String? testUrl;

  const ProxyCard({
    super.key,
    required this.groupName,
    required this.testUrl,
    required this.proxy,
    required this.groupType,
    required this.type,
  });

  @override
  ConsumerState<ProxyCard> createState() => _ProxyCardState();
}

class _ProxyCardState extends ConsumerState<ProxyCard> {
  final ProxyCardTapGuard _tapGuard = ProxyCardTapGuard();

  @override
  Widget build(BuildContext context) {
    final measure = globalState.measure;
    final statusRowHeight = getProxyStatusRowHeight();
    final proxy = widget.proxy;
    final groupName = widget.groupName;
    final groupType = widget.groupType;
    final type = widget.type;
    final delayText = _DelayText(proxy: proxy, testUrl: widget.testUrl);
    return Builder(
      builder: (cardContext) {
        BuildContext anchorContext() => cardContext;
        final proxyNameText = _ProxyNameText(
          proxyName: proxy.name,
          type: type,
          anchorContext: anchorContext,
          tapGuard: _tapGuard,
        );
        return Stack(
          children: [
            Consumer(
              builder: (_, ref, child) {
                final selectedProxyName = ref.watch(
                  selectedProxyNameProvider(groupName),
                );
                return CommonCard(
                  radius: AppCorner.lg,
                  enterActionsOnRight: true,
                  key: widget.key,
                  onPressed: () {
                    if (_tapGuard.consumeIfSuppressed()) {
                      return;
                    }
                    selectGroupProxy(
                      ref,
                      groupName: groupName,
                      groupType: groupType,
                      proxyName: proxy.name,
                    );
                  },
                  isSelected: selectedProxyName == proxy.name,
                  child: child!,
                );
              },
              child: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    proxyNameText,
                    const SizedBox(height: 8),
                    SizedBox(
                      height: statusRowHeight,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _ProxyFlag(
                            proxyName: proxy.name,
                            height: statusRowHeight,
                            anchorContext: anchorContext,
                            tapGuard: _tapGuard,
                          ),
                          delayText,
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: measure.bodySmallHeight,
                      child: type == ProxyCardType.expand
                          ? _ProxyDesc(proxy: proxy)
                          : Text(
                              proxy.type,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: context
                                    .textTheme
                                    .bodySmall
                                    ?.color
                                    ?.opacity80,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            if (groupType.isComputedSelected)
              Positioned(
                top: 0,
                right: 0,
                child: _ProxyComputedMark(groupName: groupName, proxy: proxy),
              ),
          ],
        );
      },
    );
  }
}

class _DelayText extends ConsumerStatefulWidget {
  const _DelayText({required this.proxy, required this.testUrl});

  final Proxy proxy;
  final String? testUrl;

  @override
  ConsumerState<_DelayText> createState() => _DelayTextState();
}

class _DelayTextState extends ConsumerState<_DelayText> {
  final FocusNode _focusNode = SkipTraversalFocusNode();
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    final isFocused = _focusNode.hasPrimaryFocus;
    if (isFocused == _isFocused) {
      return;
    }
    setState(() {
      _isFocused = isFocused;
    });
  }

  void _handleTestCurrentDelay() {
    ref
        .read(proxiesActionProvider.notifier)
        .proxyDelayTest(widget.proxy, widget.testUrl);
  }

  Widget _withFocusRing(BuildContext context, Widget child) {
    if (!_isFocused) {
      return child;
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: -2,
          right: -3,
          bottom: -2,
          left: -3,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.xs,
                  side: BorderSide(
                    color: context.colorScheme.primary,
                    width: 2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final measure = globalState.measure;
    final delay = ref.watch(
      delayProvider(proxyName: widget.proxy.name, testUrl: widget.testUrl),
    );
    final phase = ref.watch(
      delayTestPhaseProvider(
        proxyName: widget.proxy.name,
        testUrl: widget.testUrl,
      ),
    );
    return Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _handleTestCurrentDelay();
            return null;
          },
        ),
      },
      child: Focus(
        focusNode: _focusNode,
        child: SizedBox(
          height: measure.labelSmallHeight,
          child: FadeBox(
            alignment: Alignment.centerRight,
            child: phase != null || delay == null
                ? SizedBox(
                    height: measure.labelSmallHeight,
                    width: measure.labelSmallHeight,
                    child: _withFocusRing(context, switch (phase) {
                      DelayTestPhase.running => const CircularProgressIndicator(
                        strokeWidth: 1.8,
                      ),
                      DelayTestPhase.queued => GlyphIcon(
                        AppGlyphs.clock,
                        size: measure.labelSmallHeight,
                        color: context.colorScheme.onSurfaceVariant.opacity38,
                      ),
                      null => IconButton(
                        tooltip: context.appLocalizations.delayTest,
                        icon: const GlyphIcon(AppGlyphs.bolt),
                        iconSize: measure.labelSmallHeight,
                        padding: EdgeInsets.zero,
                        onPressed: _handleTestCurrentDelay,
                      ),
                    }),
                  )
                : GestureDetector(
                    onTap: _handleTestCurrentDelay,
                    child: _withFocusRing(
                      context,
                      Text(
                        delay > 0
                            ? '$delay ms'
                            : delayFailureText(delay, context.appLocalizations),
                        maxLines: 1,
                        style: context.textTheme.labelSmall?.copyWith(
                          overflow: TextOverflow.ellipsis,
                          color: context.colorScheme.delayColor(delay),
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

class _ProxyNameText extends ConsumerWidget {
  const _ProxyNameText({
    required this.proxyName,
    required this.type,
    required this.anchorContext,
    required this.tapGuard,
  });

  final String proxyName;
  final ProxyCardType type;
  final BuildContext Function() anchorContext;
  final ProxyCardTapGuard tapGuard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final measure = globalState.measure;
    final isMin = type == ProxyCardType.min;
    final server = ref.watch(
      nodeServerProvider.select((state) => state[proxyName]),
    );
    final items = server == null || server.isEmpty
        ? const <String>[]
        : [server];
    return SizedBox(
      height: measure.bodyMediumHeight * (isMin ? 1 : 2),
      child: ProxyInfoBubbleTrigger(
        anchorContext: anchorContext,
        tapGuard: tapGuard,
        items: items,
        child: EmojiText(
          formatProxyChainDisplayName(proxyName),
          maxLines: isMin ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: context.textTheme.bodyMedium,
        ),
      ),
    );
  }
}

class _ProxyFlag extends ConsumerWidget {
  const _ProxyFlag({
    required this.proxyName,
    required this.height,
    required this.anchorContext,
    required this.tapGuard,
  });

  final String proxyName;
  final double height;
  final BuildContext Function() anchorContext;
  final ProxyCardTapGuard tapGuard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(currentProfileIdProvider);
    if (profileId == null) {
      return const SizedBox.shrink();
    }
    final key = nodeRegionKey(profileId, proxyName);
    final entry = ref.watch(nodeRegionProvider.select((state) => state[key]));
    if (entry == null) {
      return const SizedBox.shrink();
    }
    return ProxyInfoBubbleTrigger(
      anchorContext: anchorContext,
      tapGuard: tapGuard,
      items: entry.ips,
      child: SizedBox(
        height: height,
        child: Center(
          child: Text(
            entry.countryCode.countryFlagEmoji,
            style: TextStyle(
              fontFamily: FontFamily.twEmoji.value,
              fontSize: height * 0.9,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _ProxyDesc extends ConsumerWidget {
  final Proxy proxy;

  const _ProxyDesc({required this.proxy});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desc = ref.watch(proxyDescProvider(proxy));
    return EmojiText(
      desc,
      overflow: TextOverflow.ellipsis,
      style: context.textTheme.bodySmall?.copyWith(
        color: context.textTheme.bodySmall?.color?.opacity80,
      ),
    );
  }
}

class _ProxyComputedMark extends ConsumerWidget {
  final String groupName;
  final Proxy proxy;

  const _ProxyComputedMark({required this.groupName, required this.proxy});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proxyName = ref.watch(proxyNameProvider(groupName));
    if (proxyName != proxy.name) {
      return const SizedBox();
    }
    return Container(
      alignment: Alignment.topRight,
      margin: const EdgeInsets.all(8),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).colorScheme.secondaryContainer,
        ),
        child: const SelectIcon(),
      ),
    );
  }
}
