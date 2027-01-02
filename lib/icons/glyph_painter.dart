import 'dart:ui' show lerpDouble;

import 'package:fl_clash/icons/glyph.dart';
import 'package:material_ui/material_ui.dart';

const _grid = Rect.fromLTWH(0, 0, Glyph.size, Glyph.size);
const _fillStart = Glyph.strokeWidth / 2;

// Details thin away before this point and return as cutouts after it, so a
// detail never shows as a stroke and a cutout at once.
const _detailSwap = 0.5;

// Lines have nothing to fill, so they gain weight instead and hold their own
// beside filled bodies.
const _filledLineWidth = 2.2;

final _strokePaint = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;
final _linePaint = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;
final _areaPaint = Paint();
final _layerPaint = Paint();
final _fillPaint = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;
final _detailPaint = Paint()
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

final _hasDetailsCache = Expando<bool>();
final _hasOverlapCache = Expando<bool>();
final _solidCutoutCache = Expando<Path>();
final _hasSolidCutoutCache = Expando<bool>();

bool _hasDetails(Glyph glyph) =>
    _hasDetailsCache[glyph] ??= glyph.shapes.any(
      (shape) => shape.role == GlyphRole.detail,
    );

bool _hasOverlap(Glyph glyph) {
  final cached = _hasOverlapCache[glyph];
  if (cached != null) {
    return cached;
  }
  final shapes = glyph.shapes;
  for (var i = 0; i < shapes.length; i++) {
    final a = shapes[i];
    if (a.role == GlyphRole.detail) {
      continue;
    }
    final boundsA = a.bounds.inflate(Glyph.strokeWidth / 2);
    for (var j = i + 1; j < shapes.length; j++) {
      final b = shapes[j];
      if (b.role == GlyphRole.detail) {
        continue;
      }
      if (boundsA.overlaps(b.bounds.inflate(Glyph.strokeWidth / 2))) {
        return _hasOverlapCache[glyph] = true;
      }
    }
  }
  return _hasOverlapCache[glyph] = false;
}

Path? _filledSolidCutout(Glyph glyph) {
  final checked = _hasSolidCutoutCache[glyph];
  if (checked == true) {
    return _solidCutoutCache[glyph];
  }
  _hasSolidCutoutCache[glyph] = true;
  GlyphShape? body;
  var bodyCount = 0;
  var hasDetail = false;
  for (final shape in glyph.shapes) {
    if (shape.role == GlyphRole.body) {
      body = shape;
      bodyCount++;
    } else if (shape.role == GlyphRole.detail) {
      if (!shape.solid) {
        return null;
      }
      hasDetail = true;
    }
  }
  if (body == null || bodyCount != 1 || !hasDetail) {
    return null;
  }
  var combined = body.path;
  for (final shape in glyph.shapes) {
    if (shape.role == GlyphRole.detail) {
      combined = Path.combine(PathOperation.difference, combined, shape.path);
    }
  }
  return _solidCutoutCache[glyph] = combined;
}

class GlyphPainter extends CustomPainter {
  const GlyphPainter({
    required this.glyph,
    required this.fill,
    required this.color,
  });

  final Glyph glyph;
  final double fill;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final hasDetails = _hasDetails(glyph);
    final cut = fill > _detailSwap;
    final detailScale = hasDetails
        ? (cut
              ? (fill - _detailSwap) / (1 - _detailSwap)
              : 1 - fill / _detailSwap)
        : 0.0;
    final solidCutout = cut && fill >= 1 && hasDetails
        ? _filledSolidCutout(glyph)
        : null;
    final needsLayer =
        (cut && detailScale > 0 && solidCutout == null) ||
        (color.a < 1 &&
            (fill > 0 || (glyph.shapes.length > 1 && _hasOverlap(glyph))));
    final paintColor = needsLayer ? color.withValues(alpha: 1) : color;
    _strokePaint
      ..color = paintColor
      ..strokeWidth = Glyph.strokeWidth;
    _linePaint
      ..color = paintColor
      ..strokeWidth = lerpDouble(
        Glyph.strokeWidth,
        _filledLineWidth,
        fill.clamp(0, 1),
      )!;
    _areaPaint.color = paintColor;
    Paint paintFor(GlyphShape shape) => shape.solid
        ? _areaPaint
        : shape.role == GlyphRole.line
        ? _linePaint
        : _strokePaint;

    canvas.save();
    canvas.scale(size.shortestSide / Glyph.size);
    if (needsLayer) {
      _layerPaint.color = Color.fromRGBO(0, 0, 0, color.a);
      canvas.saveLayer(_grid, _layerPaint);
    }
    if (solidCutout != null) {
      canvas.drawPath(solidCutout, _areaPaint);
    } else {
      for (final shape in glyph.shapes) {
        if (shape.role == GlyphRole.body) {
          _paintFill(canvas, shape, paintColor);
        }
      }
      if (detailScale > 0) {
        for (final shape in glyph.shapes) {
          if (shape.role == GlyphRole.detail) {
            _paintDetail(canvas, shape, paintColor, detailScale, cut: cut);
          }
        }
      }
    }
    for (final shape in glyph.shapes) {
      if (shape.role != GlyphRole.detail) {
        canvas.drawPath(shape.path, paintFor(shape));
      }
    }
    if (needsLayer) {
      canvas.restore();
    }
    canvas.restore();
  }

  void _paintFill(Canvas canvas, GlyphShape shape, Color color) {
    if (fill <= 0) {
      return;
    }
    if (fill >= 1) {
      _areaPaint.color = color;
      canvas.drawPath(shape.path, _areaPaint);
      return;
    }
    final depth = shape.bounds.shortestSide / 2;
    final reach = _fillStart + (depth - _fillStart) * fill;
    _fillPaint
      ..color = color
      ..strokeWidth = reach * 2;
    canvas.save();
    canvas.clipPath(shape.path);
    canvas.drawPath(shape.path, _fillPaint);
    canvas.restore();
  }

  void _paintDetail(
    Canvas canvas,
    GlyphShape detail,
    Color color,
    double scale, {
    required bool cut,
  }) {
    final blendMode = cut ? BlendMode.clear : BlendMode.srcOver;
    if (!detail.solid) {
      _detailPaint
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = Glyph.strokeWidth * scale
        ..blendMode = blendMode;
      canvas.drawPath(detail.path, _detailPaint);
      return;
    }
    final center = detail.bounds.center;
    _detailPaint
      ..color = color
      ..style = PaintingStyle.fill
      ..blendMode = blendMode;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawPath(detail.path, _detailPaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(GlyphPainter oldDelegate) =>
      glyph != oldDelegate.glyph ||
      fill != oldDelegate.fill ||
      color != oldDelegate.color;
}
