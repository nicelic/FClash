import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// A pulsing bar that holds the place of one line of [style] text.
class SkeletonText extends StatefulWidget {
  const SkeletonText({super.key, required this.width, this.style});

  final double width;
  final TextStyle? style;

  @override
  State<SkeletonText> createState() => _SkeletonTextState();
}

class _SharedSkeletonPulse extends Animation<double> {
  static const _periodMs = 1600;
  static final _instance = _SharedSkeletonPulse._();

  _SharedSkeletonPulse._();

  final _listeners = <VoidCallback>{};
  Ticker? _ticker;
  double _value = 1.0;

  @override
  void addListener(VoidCallback listener) {
    final wasEmpty = _listeners.isEmpty;
    _listeners.add(listener);
    if (wasEmpty) {
      _ticker = Ticker(_onTick)..start();
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
    if (_listeners.isEmpty) {
      _ticker?.stop();
      _ticker?.dispose();
      _ticker = null;
    }
  }

  void _onTick(Duration _) {
    final phase =
        (DateTime.now().millisecondsSinceEpoch % _periodMs) / _periodMs;
    _value = 0.75 + 0.25 * math.cos(2 * math.pi * phase);
    for (final listener in List<VoidCallback>.of(_listeners)) {
      listener();
    }
  }

  @override
  void addStatusListener(AnimationStatusListener listener) {}

  @override
  void removeStatusListener(AnimationStatusListener listener) {}

  @override
  AnimationStatus get status => AnimationStatus.forward;

  @override
  double get value => _value;
}

class _SkeletonTextState extends State<SkeletonText> {
  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final barHeight = MediaQuery.textScalerOf(
      context,
    ).scale(style.fontSize ?? 14);
    final bar = DecoratedBox(
      decoration: ShapeDecoration(
        color: context.colorScheme.surfaceContainerHighest,
        shape: AppShape.full,
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.width,
        child: Stack(
          children: [
            Text(' ', style: style),
            Positioned.fill(
              child: Center(
                child: SizedBox(
                  height: barHeight,
                  width: double.infinity,
                  child:
                      context.disableAnimations ||
                          !TickerMode.valuesOf(context).enabled
                      ? bar
                      : FadeTransition(
                          opacity: _SharedSkeletonPulse._instance,
                          child: bar,
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
