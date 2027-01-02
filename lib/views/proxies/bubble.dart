import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _showDelay = Duration(milliseconds: 2001);
const _hideDelay = Duration(seconds: 2);
const _suppressTapWindow = Duration(milliseconds: 300);
const _screenMargin = 8.0;
const _anchorGap = 4.0;
const _bubbleGap = 4.0;
const _maxBubbleItems = 20;

final _activeProxyBubbleProvider =
    NotifierProvider<_ActiveProxyBubble, Object?>(_ActiveProxyBubble.new);

class _ActiveProxyBubble extends Notifier<Object?> {
  @override
  Object? build() => null;

  void show(Object token) {
    state = token;
  }

  void clear(Object token) {
    if (state == token) {
      state = null;
    }
  }
}

class ProxyCardTapGuard {
  DateTime? _suppressUntil;

  void suppressFor([Duration duration = _suppressTapWindow]) {
    _suppressUntil = DateTime.now().add(duration);
  }

  bool consumeIfSuppressed() {
    final until = _suppressUntil;
    if (until == null) {
      return false;
    }
    _suppressUntil = null;
    return DateTime.now().isBefore(until);
  }
}

typedef _PinnedAnchor = ({Rect cardRect, bool showBelow});

class ProxyInfoBubbleTrigger extends ConsumerStatefulWidget {
  const ProxyInfoBubbleTrigger({
    super.key,
    required this.anchorContext,
    required this.tapGuard,
    required this.items,
    required this.child,
  });

  final BuildContext Function() anchorContext;
  final ProxyCardTapGuard tapGuard;
  final List<String> items;
  final Widget child;

  @override
  ConsumerState<ProxyInfoBubbleTrigger> createState() =>
      _ProxyInfoBubbleTriggerState();
}

class _ProxyInfoBubbleTriggerState
    extends ConsumerState<ProxyInfoBubbleTrigger> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final Object _token = Object();

  ProviderSubscription<Object?>? _activeBubbleSub;
  Timer? _showTimer;
  Timer? _hideTimer;
  int? _activePointerId;
  Offset _downPosition = Offset.zero;
  bool _didTriggerLongPress = false;
  bool _holding = false;
  bool _hoveringTrigger = false;
  bool _hoveringBubble = false;
  bool _showing = false;
  _PinnedAnchor? _pinnedAnchor;
  List<String> _pinnedItems = const [];

  @override
  void dispose() {
    _activeBubbleSub?.close();
    _activeBubbleSub = null;
    _showTimer?.cancel();
    _hideTimer?.cancel();
    super.dispose();
  }

  void _closeBubbleSubscription() {
    _activeBubbleSub?.close();
    _activeBubbleSub = null;
  }

  void _cancelShowTimer() {
    _showTimer?.cancel();
    _showTimer = null;
  }

  void _cancelHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _scheduleHide() {
    _cancelHideTimer();
    _hideTimer = Timer(_hideDelay, _hide);
  }

  void _hide() {
    _cancelHideTimer();
    _closeBubbleSubscription();
    if (!mounted || !_showing) {
      return;
    }
    _showing = false;
    _hoveringBubble = false;
    _pinnedAnchor = null;
    _pinnedItems = const [];
    _overlayController.hide();
    ref.read(_activeProxyBubbleProvider.notifier).clear(_token);
  }

  void _hideImmediate() {
    _cancelHideTimer();
    _closeBubbleSubscription();
    if (!_showing) {
      return;
    }
    _showing = false;
    _hoveringBubble = false;
    _pinnedAnchor = null;
    _pinnedItems = const [];
    if (mounted) {
      _overlayController.hide();
    }
  }

  _PinnedAnchor? _captureAnchor() {
    final targetContext = widget.anchorContext();
    final anchorContext = targetContext.mounted ? targetContext : context;
    final anchorBox = anchorContext.findRenderObject();
    final overlayBox = Overlay.maybeOf(context)?.context.findRenderObject();
    if (anchorBox is! RenderBox ||
        !anchorBox.hasSize ||
        overlayBox is! RenderBox ||
        !overlayBox.hasSize) {
      return null;
    }
    final cardTopLeft = anchorBox.localToGlobal(
      Offset.zero,
      ancestor: overlayBox,
    );
    final cardRect = cardTopLeft & anchorBox.size;
    final scrollableBox = Scrollable.maybeOf(
      context,
    )?.context.findRenderObject();
    final viewportTop = scrollableBox is RenderBox && scrollableBox.hasSize
        ? scrollableBox.localToGlobal(Offset.zero, ancestor: overlayBox).dy
        : 0.0;
    final rowStep = cardRect.height + proxyGridSpacing;
    final showBelow = cardRect.top - viewportTop < rowStep * 1.9;
    return (cardRect: cardRect, showBelow: showBelow);
  }

  void _show({bool fromLongPress = false}) {
    if (!mounted || widget.items.isEmpty) {
      return;
    }
    if (fromLongPress) {
      _didTriggerLongPress = true;
      _holding = true;
    }
    _cancelHideTimer();
    if (_showing) {
      return;
    }
    final anchor = _captureAnchor();
    if (anchor == null) {
      return;
    }
    _pinnedAnchor = anchor;
    _pinnedItems = List<String>.unmodifiable(
      widget.items.take(_maxBubbleItems),
    );
    _showing = true;
    _activeBubbleSub?.close();
    _activeBubbleSub = ref.listenManual(_activeProxyBubbleProvider, (_, next) {
      if (next != _token && _showing) {
        _hideImmediate();
      }
    });
    ref.read(_activeProxyBubbleProvider.notifier).show(_token);
    _overlayController.show();
  }

  void _handleTriggerHoverEnter(PointerEnterEvent event) {
    if (event.kind != PointerDeviceKind.mouse || widget.items.isEmpty) {
      return;
    }
    _hoveringTrigger = true;
    _cancelHideTimer();
    if (!_showing) {
      _cancelShowTimer();
      _showTimer = Timer(_showDelay, _show);
    }
  }

  void _handleTriggerHoverExit(PointerExitEvent event) {
    if (event.kind != PointerDeviceKind.mouse) {
      return;
    }
    _hoveringTrigger = false;
    if (!_holding) {
      _cancelShowTimer();
    }
    if (_showing && !_holding && !_hoveringBubble) {
      _scheduleHide();
    }
  }

  void _handleBubbleHoverEnter(PointerEnterEvent event) {
    if (event.kind != PointerDeviceKind.mouse) {
      return;
    }
    _hoveringBubble = true;
    _cancelHideTimer();
  }

  void _handleBubbleHoverExit(PointerExitEvent event) {
    if (event.kind != PointerDeviceKind.mouse) {
      return;
    }
    _hoveringBubble = false;
    if (_showing && !_holding && !_hoveringTrigger) {
      _scheduleHide();
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (widget.items.isEmpty || _activePointerId != null) {
      return;
    }
    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryButton) == 0) {
      return;
    }
    _activePointerId = event.pointer;
    _downPosition = event.position;
    _didTriggerLongPress = false;
    _holding = false;
    _cancelHideTimer();
    _cancelShowTimer();
    _showTimer = Timer(_showDelay, () => _show(fromLongPress: true));
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId || _didTriggerLongPress) {
      return;
    }
    if ((event.position - _downPosition).distance > kTouchSlop) {
      _activePointerId = null;
      _cancelShowTimer();
    }
  }

  void _handlePointerEnd(int pointerId) {
    if (pointerId != _activePointerId) {
      return;
    }
    _activePointerId = null;
    _cancelShowTimer();
    if (_didTriggerLongPress) {
      widget.tapGuard.suppressFor();
    }
    _didTriggerLongPress = false;
    _holding = false;
    if (_showing && !_hoveringTrigger && !_hoveringBubble) {
      _scheduleHide();
    }
  }

  Future<void> _copyValue(String value) async {
    if (_showing && !_holding && !_hoveringTrigger && !_hoveringBubble) {
      _scheduleHide();
    }
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) {
      return;
    }
    context.showNotifier(context.appLocalizations.copySuccess);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty && !_showing) {
      return widget.child;
    }
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _overlayController,
      overlayChildBuilder: (context, _) {
        final anchor = _pinnedAnchor;
        if (anchor == null || _pinnedItems.isEmpty) {
          return const SizedBox.shrink();
        }
        return ClipRect(
          child: CustomSingleChildLayout(
            delegate: _PinnedBubbleLayoutDelegate(
              cardRect: anchor.cardRect,
              showBelow: anchor.showBelow,
            ),
            child: MouseRegion(
              onEnter: _handleBubbleHoverEnter,
              onExit: _handleBubbleHoverExit,
              child: _ProxyBubbleStack(items: _pinnedItems, onCopy: _copyValue),
            ),
          ),
        );
      },
      child: MouseRegion(
        onEnter: _handleTriggerHoverEnter,
        onExit: _handleTriggerHoverExit,
        child: Listener(
          onPointerDown: _handlePointerDown,
          onPointerMove: _handlePointerMove,
          onPointerUp: (event) => _handlePointerEnd(event.pointer),
          onPointerCancel: (event) => _handlePointerEnd(event.pointer),
          child: widget.child,
        ),
      ),
    );
  }
}

class _PinnedBubbleLayoutDelegate extends SingleChildLayoutDelegate {
  const _PinnedBubbleLayoutDelegate({
    required this.cardRect,
    required this.showBelow,
  });

  final Rect cardRect;
  final bool showBelow;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxWidth = math.max(constraints.maxWidth - _screenMargin * 2, 0.0);
    return BoxConstraints(maxWidth: maxWidth);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxLeft = math.max(
      _screenMargin,
      size.width - _screenMargin - childSize.width,
    );
    final dx = cardRect.left.clamp(_screenMargin, maxLeft);
    final dy = showBelow
        ? cardRect.bottom + _anchorGap
        : cardRect.top - _anchorGap - childSize.height;
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(_PinnedBubbleLayoutDelegate oldDelegate) =>
      oldDelegate.cardRect != cardRect || oldDelegate.showBelow != showBelow;
}

class _ProxyBubbleStack extends StatelessWidget {
  const _ProxyBubbleStack({required this.items, required this.onCopy});

  final List<String> items;
  final Future<void> Function(String value) onCopy;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final textTheme = context.textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: _bubbleGap),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            onDoubleTap: () => unawaited(onCopy(items[i])),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: colorScheme.surfaceContainerLow,
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.sm,
                  side: BorderSide(color: colorScheme.surfaceContainerHighest),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                child: Text(
                  items[i],
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
