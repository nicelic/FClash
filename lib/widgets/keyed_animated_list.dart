import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

const _defaultDuration = Duration(milliseconds: 300);

// Rows sized towards zero all fit the viewport, so each one is laid out.
const _maxAnimatedChanges = 50;

/// A lazily built vertical list that diffs [items] by key: removed items
/// collapse out, inserted items grow in, and items whose key survives slide
/// from their previous slot to the new one.
class KeyedAnimatedList<T> extends StatefulWidget {
  final List<T> items;
  final Object Function(T item) keyOf;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Widget? separator;
  final ScrollController? controller;
  final EdgeInsetsGeometry? padding;
  final Duration duration;
  final bool animateChanges;

  const KeyedAnimatedList({
    super.key,
    required this.items,
    required this.keyOf,
    required this.itemBuilder,
    this.separator,
    this.controller,
    this.padding,
    this.duration = _defaultDuration,
    this.animateChanges = true,
  });

  @override
  State<KeyedAnimatedList<T>> createState() => _KeyedAnimatedListState<T>();
}

enum _Phase { settled, entering, leaving }

class _Entry<T> {
  final Object key;
  T item;
  _Phase phase = _Phase.settled;

  _Entry(this.key, this.item);
}

class _KeyedAnimatedListState<T> extends State<KeyedAnimatedList<T>>
    with SingleTickerProviderStateMixin {
  List<_Entry<T>> _entries = [];
  Map<Object, int> _indexByKey = const {};
  int _generation = 0;

  // One controller drives every row entering or leaving in an update, so a
  // refresh that touches rows far off screen still runs a single ticker.
  late final AnimationController _transition =
      AnimationController(vsync: this, duration: widget.duration)
        ..addStatusListener((status) {
          if (status.isCompleted) {
            setState(_settle);
          }
        });
  late final CurvedAnimation _entering = CurvedAnimation(
    parent: _transition,
    curve: Curves.easeOutCubic,
  );
  late final CurvedAnimation _leaving = CurvedAnimation(
    parent: ReverseAnimation(_transition),
    curve: Curves.easeInCubic,
  );

  @override
  void initState() {
    super.initState();
    _entries = [
      for (final item in widget.items) _Entry(widget.keyOf(item), item),
    ];
    _rebuildIndex();
  }

  @override
  void didUpdateWidget(covariant KeyedAnimatedList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _transition.duration = widget.duration;
    if (!widget.animateChanges && _transition.isAnimating) {
      _transition.stop();
      _settle();
    }
    if (!identical(oldWidget.items, widget.items)) {
      _applyItems(widget.items);
    }
  }

  @override
  void dispose() {
    _entering.dispose();
    _leaving.dispose();
    _transition.dispose();
    super.dispose();
  }

  void _rebuildIndex() {
    _indexByKey = {
      for (final (index, entry) in _entries.indexed) entry.key: index,
    };
  }

  void _settle() {
    _entries.removeWhere((entry) => entry.phase == _Phase.leaving);
    for (final entry in _entries) {
      entry.phase = _Phase.settled;
    }
    _rebuildIndex();
  }

  void _replaceItems(List<T> items, {required bool bumpGeneration}) {
    _transition.stop();
    setState(() {
      _entries = [for (final item in items) _Entry(widget.keyOf(item), item)];
      _rebuildIndex();
      if (bumpGeneration) {
        _generation++;
      }
    });
  }

  bool _sameOrder(List<T> items) {
    if (items.length != _entries.length) {
      return false;
    }
    for (var i = 0; i < items.length; i++) {
      final entry = _entries[i];
      if (entry.phase != _Phase.settled ||
          entry.key != widget.keyOf(items[i])) {
        return false;
      }
    }
    return true;
  }

  void _applyItems(List<T> items) {
    if (_sameOrder(items)) {
      var updated = false;
      for (var i = 0; i < items.length; i++) {
        if (!identical(_entries[i].item, items[i])) {
          _entries[i].item = items[i];
          updated = true;
        }
      }
      if (updated) {
        setState(() {});
      }
      return;
    }
    if (!widget.animateChanges) {
      _replaceItems(items, bumpGeneration: false);
      return;
    }
    if (_transition.isAnimating) {
      _transition.stop();
      _settle();
    }
    final oldByKey = {for (final entry in _entries) entry.key: entry};
    final newKeys = {for (final item in items) widget.keyOf(item)};
    final inserted = newKeys.where((key) => !oldByKey.containsKey(key));
    final removed = _entries.where((entry) => !newKeys.contains(entry.key));
    if (inserted.length + removed.length > _maxAnimatedChanges) {
      _replaceItems(items, bumpGeneration: true);
      return;
    }

    final removedBefore = <Object, List<_Entry<T>>>{};
    var pending = <_Entry<T>>[];
    for (final entry in _entries) {
      if (newKeys.contains(entry.key)) {
        if (pending.isNotEmpty) {
          removedBefore[entry.key] = pending;
          pending = [];
        }
      } else {
        entry.phase = _Phase.leaving;
        pending.add(entry);
      }
    }

    final next = <_Entry<T>>[];
    for (final item in items) {
      final key = widget.keyOf(item);
      next.addAll(removedBefore[key] ?? const []);
      final existing = oldByKey[key];
      if (existing == null) {
        next.add(_Entry(key, item)..phase = _Phase.entering);
        continue;
      }
      existing.item = item;
      next.add(existing);
    }
    next.addAll(pending);

    setState(() {
      _entries = next;
      _rebuildIndex();
      _generation++;
    });
    if (next.any((entry) => entry.phase != _Phase.settled)) {
      _transition.forward(from: 0);
    }
  }

  Widget _buildRow(BuildContext context, int index) {
    final entry = _entries[index];
    final separator = widget.separator;
    Widget row = widget.itemBuilder(context, entry.item);
    if (separator != null && index < _entries.length - 1) {
      row = Column(mainAxisSize: MainAxisSize.min, children: [row, separator]);
    }
    final animation = switch (entry.phase) {
      _Phase.settled => null,
      _Phase.entering => _entering,
      _Phase.leaving => _leaving,
    };
    if (animation != null) {
      row = SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: animation, child: row),
      );
    }
    return _SlideOnMove(
      key: ValueKey(entry.key),
      generation: _generation,
      duration: widget.duration,
      enabled: widget.animateChanges,
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: widget.controller,
      padding: widget.padding,
      itemCount: _entries.length,
      addRepaintBoundaries: false,
      findChildIndexCallback: (key) =>
          key is ValueKey<Object> ? _indexByKey[key.value] : null,
      itemBuilder: _buildRow,
    );
  }
}

class _SlideOnMove extends StatefulWidget {
  final int generation;
  final Duration duration;
  final bool enabled;
  final Widget child;

  const _SlideOnMove({
    super.key,
    required this.generation,
    required this.duration,
    required this.enabled,
    required this.child,
  });

  @override
  State<_SlideOnMove> createState() => _SlideOnMoveState();
}

class _SlideOnMoveState extends State<_SlideOnMove>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  final _retiredControllers = <AnimationController>[];
  bool _animating = false;

  void _disposeRetired() {
    if (_retiredControllers.isEmpty) {
      return;
    }
    for (final controller in _retiredControllers) {
      controller.dispose();
    }
    _retiredControllers.clear();
  }

  void _retireController(AnimationController controller) {
    if (!identical(_controller, controller)) {
      return;
    }
    _controller = null;
    _retiredControllers.add(controller);
    if (mounted) {
      setState(() => _animating = false);
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _disposeRetired();
    });
  }

  AnimationController _acquireController() {
    final existing = _controller;
    if (existing != null) {
      existing.duration = widget.duration;
      return existing;
    }
    late final AnimationController controller;
    controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) {
          _retireController(controller);
        }
      });
    return _controller = controller;
  }

  void _releaseController() {
    final controller = _controller;
    _controller = null;
    controller?.dispose();
    _disposeRetired();
    _animating = false;
  }

  AnimationController _startSlide() {
    final controller = _acquireController();
    if (mounted && !_animating) {
      setState(() => _animating = true);
    }
    return controller;
  }

  @override
  void didUpdateWidget(covariant _SlideOnMove oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      _releaseController();
      return;
    }
    _controller?.duration = widget.duration;
  }

  @override
  void dispose() {
    _releaseController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SlideOnMoveRenderWidget(
      generation: widget.generation,
      controller: _controller,
      startSlide: _startSlide,
      enabled: widget.enabled,
      child: _SlideChildBoundary(cached: _animating, child: widget.child),
    );
  }
}

class _SlideChildBoundary extends SingleChildRenderObjectWidget {
  final bool cached;

  const _SlideChildBoundary({required this.cached, super.child});

  @override
  _RenderSlideChildBoundary createRenderObject(BuildContext context) {
    return _RenderSlideChildBoundary(cached: cached);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSlideChildBoundary renderObject,
  ) {
    renderObject.cached = cached;
  }
}

class _RenderSlideChildBoundary extends RenderProxyBox {
  bool _cached;

  _RenderSlideChildBoundary({required bool cached}) : _cached = cached;

  @override
  bool get isRepaintBoundary => _cached;

  set cached(bool value) {
    if (value == _cached) {
      return;
    }
    _cached = value;
    markNeedsCompositingBitsUpdate();
  }
}

class _SlideOnMoveRenderWidget extends SingleChildRenderObjectWidget {
  final int generation;
  final AnimationController? controller;
  final AnimationController Function() startSlide;
  final bool enabled;

  const _SlideOnMoveRenderWidget({
    required this.generation,
    required this.controller,
    required this.startSlide,
    required this.enabled,
    super.child,
  });

  @override
  _RenderSlideOnMove createRenderObject(BuildContext context) {
    return _RenderSlideOnMove(
      generation: generation,
      controller: controller,
      startSlide: startSlide,
      enabled: enabled,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSlideOnMove renderObject,
  ) {
    renderObject
      ..controller = controller
      ..startSlide = startSlide
      ..enabled = enabled
      ..generation = generation;
  }
}

/// Tracks the child's scroll-content offset on every paint; when the list
/// generation changes the last painted offset becomes the slide origin, since
/// the sliver clears a moved child's layoutOffset before it can be read.
class _RenderSlideOnMove extends RenderProxyBox {
  int _generation;
  AnimationController? _controller;
  AnimationController Function() _startSlide;
  bool _enabled;
  double? _lastOffset;
  double? _previousOffset;
  double _delta = 0;
  bool _startPending = false;

  _RenderSlideOnMove({
    required int generation,
    required AnimationController? controller,
    required AnimationController Function() startSlide,
    required bool enabled,
  }) : _generation = generation,
       _controller = controller,
       _startSlide = startSlide,
       _enabled = enabled;

  set startSlide(AnimationController Function() value) {
    _startSlide = value;
  }

  set controller(AnimationController? value) {
    if (identical(value, _controller)) {
      return;
    }
    _controller?.removeListener(markNeedsPaint);
    _controller = value;
    if (attached) {
      _controller?.addListener(markNeedsPaint);
    }
  }

  set enabled(bool value) {
    if (value == _enabled) {
      return;
    }
    _enabled = value;
    if (!value) {
      _previousOffset = null;
      _lastOffset = null;
      _delta = 0;
      _startPending = false;
    }
  }

  set generation(int value) {
    if (value == _generation) {
      return;
    }
    _generation = value;
    if (!_enabled) {
      return;
    }
    _previousOffset = _lastOffset;
    markNeedsPaint();
  }

  double? _contentOffset() {
    if (!attached || !hasSize) {
      return null;
    }
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport == null) {
      return null;
    }
    return viewport.getOffsetToReveal(this, 0).offset;
  }

  @override
  void detach() {
    _controller?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller?.addListener(markNeedsPaint);
  }

  void _settlePendingMove(double? current) {
    final previous = _previousOffset;
    _previousOffset = null;
    if (previous == null || current == null) {
      return;
    }
    final delta = previous - current + _translation;
    if (delta.abs() < 1) {
      return;
    }
    _delta = delta;
    _startPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _startPending = false;
      if (attached && _enabled) {
        final ctrl = _startSlide();
        controller = ctrl;
        ctrl.forward(from: 0);
      }
    });
  }

  double get _translation {
    if (!_enabled) {
      return 0;
    }
    if (_startPending) {
      return _delta;
    }
    final controller = _controller;
    if (controller == null || !controller.isAnimating) {
      return 0;
    }
    return _delta * (1 - Curves.easeOutCubic.transform(controller.value));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_enabled) {
      super.paint(context, offset);
      return;
    }
    final current = _contentOffset();
    _settlePendingMove(current);
    _lastOffset = current;
    final translation = _translation;
    if (translation.abs() < 0.5) {
      super.paint(context, offset);
      return;
    }
    context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(0, translation, 0),
      super.paint,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(0, _translation, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final translation = _translation;
    if (translation.abs() < 0.5) {
      return super.hitTestChildren(result, position: position);
    }
    return result.addWithPaintTransform(
      transform: Matrix4.translationValues(0, translation, 0),
      position: position,
      hitTest: (result, position) =>
          super.hitTestChildren(result, position: position),
    );
  }
}
