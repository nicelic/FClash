part of 'list.dart';

/// Draws a row's bottom separator from where its title starts, and drops it
/// whenever this row or the one below is highlighted, as iOS grouped lists
/// do. The row below is found through the render tree, so a list only has to
/// stack its rows for them to see each other.
class _ListRowSeparator extends SingleChildRenderObjectWidget {
  final bool separated;
  final bool emphasized;
  final WidgetStatesController states;
  final double endIndent;

  const _ListRowSeparator({
    required this.separated,
    required this.emphasized,
    required this.states,
    required this.endIndent,
    required super.child,
  });

  Color _color(BuildContext context) =>
      DividerTheme.of(context).color ?? context.colorScheme.outlineVariant;

  @override
  _RenderListRowSeparator createRenderObject(BuildContext context) =>
      _RenderListRowSeparator(
        separated: separated,
        emphasized: emphasized,
        states: states,
        endIndent: endIndent,
        color: _color(context),
        textDirection: Directionality.of(context),
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        scrollPosition: Scrollable.maybeOf(context)?.position,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderListRowSeparator renderObject,
  ) {
    renderObject
      ..separated = separated
      ..emphasized = emphasized
      ..states = states
      ..endIndent = endIndent
      ..color = _color(context)
      ..textDirection = Directionality.of(context)
      ..devicePixelRatio = MediaQuery.devicePixelRatioOf(context)
      ..scrollPosition = Scrollable.maybeOf(context)?.position;
    // A reorder hands a row a new neighbour below without changing any of
    // its own properties.
    if (separated) {
      renderObject.markNeedsPaint();
    }
  }
}

/// A row of a flat section, whose [ListItem] picks up [statesOf] so the
/// separator sees it pressed or focused.
class _SeparatedListRow extends StatefulWidget {
  final bool separated;
  final Widget child;

  const _SeparatedListRow({required this.separated, required this.child});

  static WidgetStatesController? statesOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_SeparatedListRowStates>()
      ?.states;

  @override
  State<_SeparatedListRow> createState() => _SeparatedListRowState();
}

class _SeparatedListRowState extends State<_SeparatedListRow> {
  final _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SeparatedListRowStates(
      states: _states,
      child: _ListRowSeparator(
        separated: widget.separated,
        emphasized: false,
        states: _states,
        endIndent: 0,
        child: widget.child,
      ),
    );
  }
}

class _SeparatedListRowStates extends InheritedWidget {
  final WidgetStatesController states;

  const _SeparatedListRowStates({required this.states, required super.child});

  @override
  bool updateShouldNotify(_SeparatedListRowStates oldWidget) =>
      states != oldWidget.states;
}

class _ListRowSeparatorStart extends SingleChildRenderObjectWidget {
  const _ListRowSeparatorStart({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderListRowSeparatorStart();
}

class _RenderListRowSeparatorStart extends RenderProxyBox {
  _RenderListRowSeparator? _row;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    var node = parent;
    while (node != null && node is! _RenderListRowSeparator) {
      node = node.parent;
    }
    _row = node as _RenderListRowSeparator?;
    _row?._start = this;
  }

  @override
  void detach() {
    if (_row?._start == this) {
      _row!._start = null;
    }
    _row = null;
    super.detach();
  }
}

class _RenderListRowSeparator extends RenderProxyBox {
  _RenderListRowSeparator({
    required bool separated,
    required bool emphasized,
    required WidgetStatesController states,
    required double endIndent,
    required Color color,
    required TextDirection textDirection,
    required double devicePixelRatio,
    required ScrollPosition? scrollPosition,
  }) : _separated = separated,
       _emphasized = emphasized,
       _states = states,
       _endIndent = endIndent,
       _color = color,
       _textDirection = textDirection,
       _devicePixelRatio = devicePixelRatio,
       _scrollPosition = scrollPosition {
    _highlighted = _resolveHighlighted();
  }

  static const _maxSearchDepth = 32;
  static final Paint _separatorPaint = Paint();

  _RenderListRowSeparatorStart? _start;
  late bool _highlighted;
  double? _paintedOverhang;
  bool _realignRequested = false;
  ScrollPosition? _scrollPosition;

  set scrollPosition(ScrollPosition? value) {
    if (identical(_scrollPosition, value)) {
      return;
    }
    if (attached) {
      _scrollPosition?.removeListener(_handleScrollChange);
      _scrollPosition?.isScrollingNotifier.removeListener(_handleScrollChange);
      value?.addListener(_handleScrollChange);
      value?.isScrollingNotifier.addListener(_handleScrollChange);
    }
    _scrollPosition = value;
  }

  void _handleScrollChange() {
    final pos = _scrollPosition;
    if (pos == null) {
      return;
    }
    if (!pos.isScrollingNotifier.value && _separated && !_highlighted) {
      _PixelRealignment.schedule(this);
    }
  }

  bool _separated;

  set separated(bool value) {
    if (_separated == value) {
      return;
    }
    _separated = value;
    markNeedsPaint();
  }

  bool _emphasized;

  set emphasized(bool value) {
    if (_emphasized == value) {
      return;
    }
    _emphasized = value;
    _updateHighlighted();
  }

  WidgetStatesController _states;

  set states(WidgetStatesController value) {
    if (_states == value) {
      return;
    }
    if (attached) {
      _states.removeListener(_updateHighlighted);
      value.addListener(_updateHighlighted);
    }
    _states = value;
    _updateHighlighted();
  }

  double _endIndent;

  set endIndent(double value) {
    if (_endIndent == value) {
      return;
    }
    _endIndent = value;
    markNeedsPaint();
  }

  Color _color;

  set color(Color value) {
    if (_color == value) {
      return;
    }
    _color = value;
    markNeedsPaint();
  }

  TextDirection _textDirection;

  set textDirection(TextDirection value) {
    if (_textDirection == value) {
      return;
    }
    _textDirection = value;
    markNeedsPaint();
  }

  double _devicePixelRatio;

  set devicePixelRatio(double value) {
    if (_devicePixelRatio == value) {
      return;
    }
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  double get _thickness {
    final pixels = (_devicePixelRatio * 0.75).round();
    return (pixels < 1 ? 1 : pixels) / _devicePixelRatio;
  }

  bool _resolveHighlighted() {
    if (_emphasized) {
      return true;
    }
    final states = _states.value;
    // InkWell only paints the focus overlay in traditional highlight mode.
    return states.contains(WidgetState.pressed) ||
        (states.contains(WidgetState.focused) &&
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional);
  }

  void _updateHighlighted() {
    final highlighted = _resolveHighlighted();
    if (_highlighted == highlighted) {
      return;
    }
    _highlighted = highlighted;
    markNeedsPaint();
    _neighbour(below: false)?.markNeedsPaint();
  }

  _RenderListRowSeparator? _neighbour({required bool below}) {
    RenderObject node = this;
    for (
      var depth = 0;
      node.parentData is! ContainerParentDataMixin<RenderObject>;
      depth++
    ) {
      final parent = node.parent;
      if (parent == null || depth == _maxSearchDepth) {
        return null;
      }
      node = parent;
    }
    final siblings = node.parentData! as ContainerParentDataMixin<RenderObject>;
    RenderObject? candidate = below
        ? siblings.nextSibling
        : siblings.previousSibling;
    for (var depth = 0; candidate != null; depth++) {
      if (candidate is _RenderListRowSeparator) {
        return candidate;
      }
      if (depth == _maxSearchDepth) {
        return null;
      }
      RenderObject? onlyChild;
      var childCount = 0;
      candidate.visitChildren((child) {
        onlyChild = child;
        childCount++;
      });
      candidate = childCount == 1 ? onlyChild : null;
    }
    return null;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _states.addListener(_updateHighlighted);
    _scrollPosition?.addListener(_handleScrollChange);
    _scrollPosition?.isScrollingNotifier.addListener(_handleScrollChange);
    _highlighted = _resolveHighlighted();
  }

  @override
  void detach() {
    _PixelRealignment.cancel(this);
    _scrollPosition?.removeListener(_handleScrollChange);
    _scrollPosition?.isScrollingNotifier.removeListener(_handleScrollChange);
    _states.removeListener(_updateHighlighted);
    super.detach();
  }

  /// Null while an ancestor has stopped painting the row, such as a sliver
  /// that moved it into its keep-alive bucket: its paint transform is then
  /// all zeros, which [localToGlobal] turns into NaN.
  double? _pixelOverhang() {
    final deviceBottom =
        localToGlobal(Offset(0, size.height)).dy * _devicePixelRatio;
    if (!deviceBottom.isFinite) {
      return null;
    }
    return deviceBottom - (deviceBottom + 1e-3).floorToDouble();
  }

  /// Returns whether the row needs another frame, either to see it stop
  /// moving or to repaint: this runs after the frame has painted, when a
  /// [markNeedsPaint] no longer schedules one.
  void _realign() {
    if (!attached || !_separated || _highlighted) {
      return;
    }
    final painted = _paintedOverhang;
    if (painted == null) {
      return;
    }
    final overhang = _pixelOverhang();
    if (overhang == null || (overhang - painted).abs() < 0.01) {
      return;
    }
    if (_realignRequested) {
      return;
    }
    _realignRequested = true;
    markNeedsPaint();
  }

  @override
  void performLayout() {
    super.performLayout();
    if (_highlighted) {
      _neighbour(below: false)?.markNeedsPaint();
    } else if (_separated) {
      _PixelRealignment.schedule(this);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    _paintedOverhang = null;
    _realignRequested = false;
    if (!_separated || _highlighted) {
      return;
    }
    if (_neighbour(below: true)?._highlighted ?? false) {
      return;
    }
    final start = _start;
    final title = start != null && start.hasSize
        ? MatrixUtils.transformRect(
            start.getTransformTo(this),
            Offset.zero & start.size,
          )
        : null;
    final (left, right) = switch (_textDirection) {
      TextDirection.ltr => (title?.left ?? 0.0, size.width - _endIndent),
      TextDirection.rtl => (_endIndent, title?.right ?? size.width),
    };
    // Layout is not snapped to device pixels, and a line straddling pixel rows
    // renders with faint, blurred edges.
    final overhang = _pixelOverhang() ?? 0;
    _paintedOverhang = overhang;
    final bottom = size.height - overhang / _devicePixelRatio;
    _separatorPaint.color = _color;
    context.canvas.drawRect(
      Rect.fromLTRB(left, bottom - _thickness, right, bottom).shift(offset),
      _separatorPaint,
    );
  }
}

/// Schedules a single post-frame realignment pass after layout or scroll end
/// so idle frames and unrelated animations never walk mounted rows.
abstract final class _PixelRealignment {
  static final _dirty = <_RenderListRowSeparator>{};
  static var _scheduled = false;

  static void schedule(_RenderListRowSeparator row) {
    _dirty.add(row);
    if (_scheduled) {
      return;
    }
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback(_flush);
  }

  static void cancel(_RenderListRowSeparator row) => _dirty.remove(row);

  static void _flush(Duration _) {
    _scheduled = false;
    if (_dirty.isEmpty) {
      return;
    }
    final pending = _dirty.toList(growable: false);
    _dirty.clear();
    for (final row in pending) {
      row._realign();
    }
  }
}
