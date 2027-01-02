import 'dart:math';

import 'package:material_ui/material_ui.dart';

class WaveView extends StatefulWidget {
  final double waveAmplitude;
  final double waveFrequency;
  final Color waveColor;
  final Duration duration;

  const WaveView({
    super.key,
    this.waveAmplitude = 50.0,
    this.waveFrequency = 1.5,
    required this.waveColor,
    this.duration = const Duration(seconds: 2),
  });

  @override
  State<WaveView> createState() => _WaveViewState();
}

class _WaveViewState extends State<WaveView>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  late WavePainter _painter;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _painter = _createPainter();
  }

  WavePainter _createPainter() => WavePainter(
    animation: _controller,
    waveAmplitude: widget.waveAmplitude,
    waveFrequency: widget.waveFrequency,
    waveColor: widget.waveColor,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant WaveView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
      if (_controller.isAnimating) {
        _controller.repeat();
      }
    }
    if (widget.waveAmplitude != oldWidget.waveAmplitude ||
        widget.waveFrequency != oldWidget.waveFrequency ||
        widget.waveColor != oldWidget.waveColor) {
      _painter = _createPainter();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(painter: _painter, size: Size.infinite),
    );
  }
}

class WavePainter extends CustomPainter {
  final Animation<double>? animation;
  final double _animationValue;
  final double waveAmplitude;
  final double waveFrequency;
  final Color waveColor;

  late final Paint _paint;
  late final Path _path;

  static const int _samplePoints = 40;
  static const double _twoPi = 2 * pi;

  double get animationValue => animation?.value ?? _animationValue;

  WavePainter({
    this.animation,
    double animationValue = 0,
    required this.waveAmplitude,
    required this.waveFrequency,
    required this.waveColor,
  }) : _animationValue = animationValue,
       super(repaint: animation) {
    _paint = Paint()
      ..color = waveColor
      ..style = PaintingStyle.fill;
    _path = Path();
  }

  @override
  void paint(Canvas canvas, Size size) {
    _paint.color = waveColor;
    _path.reset();

    final baseHeight = size.height / 3;
    final phase = animationValue * _twoPi;
    final widthFactor = _twoPi * waveFrequency / size.width;
    final step = size.width / _samplePoints;

    _path.moveTo(0, baseHeight);

    for (var i = 0; i <= _samplePoints; i++) {
      final x = i * step;
      final y = waveAmplitude * sin(x * widthFactor + phase);
      _path.lineTo(x, baseHeight + y);
    }

    _path.lineTo(size.width, size.height);
    _path.lineTo(0, size.height);
    _path.close();

    canvas.drawPath(_path, _paint);
  }

  @override
  bool shouldRepaint(covariant WavePainter oldDelegate) {
    return oldDelegate.animation != animation ||
        oldDelegate._animationValue != _animationValue ||
        oldDelegate.waveAmplitude != waveAmplitude ||
        oldDelegate.waveFrequency != waveFrequency ||
        oldDelegate.waveColor != waveColor;
  }
}
