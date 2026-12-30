import 'dart:math';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

/// Pinned to English so every locale reads K and M, never 万 or тыс.
final _compactFormat = NumberFormat.compact(locale: 'en');

extension NumExt on num {
  String get compact => _compactFormat.format(this);

  String fixed({int decimals = 2}) {
    final formatted = toStringAsFixed(decimals);
    final dot = formatted.indexOf('.');
    if (dot < 0) {
      return formatted;
    }
    var end = formatted.length;
    while (end > dot + 1 && formatted.codeUnitAt(end - 1) == 0x30) {
      end--;
    }
    if (end == dot + 1) {
      end = dot;
    }
    return end == formatted.length ? formatted : formatted.substring(0, end);
  }

  double get ap {
    return this * (1 + (globalState.theme.textScaleFactor - 1) * 0.5);
  }

  double get mAp {
    return this * min((1 + (globalState.theme.textScaleFactor - 1) * 0.5), 1);
  }

  TrafficShow get traffic {
    const units = TrafficUnit.values;
    var size = toDouble();
    var unitIndex = 0;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    return TrafficShow(
      value: size.fixed(decimals: 1),
      unit: units[unitIndex].name,
    );
  }

  TrafficShow get shortTraffic {
    const units = TrafficUnit.values;
    var size = toDouble();
    var unitIndex = 0;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    return TrafficShow(
      value: size.toStringAsFixed(0),
      unit: ' ${units[unitIndex].name}',
    );
  }

  TrafficShow get trafficUsage =>
      _formatBinaryScaled(this, perSecond: false, allowGb: true);

  TrafficShow get networkSpeed =>
      _formatBinaryScaled(this, perSecond: true, allowGb: false);
}

const _bytesPerKb = 1024;
const _bytesPerMb = _bytesPerKb * 1024;
const _bytesPerGb = _bytesPerMb * 1024;
const _kbScale = 100;
const _largeUnitScale = 1000;

TrafficShow _formatBinaryScaled(
  num raw, {
  required bool perSecond,
  required bool allowGb,
}) {
  final suffix = perSecond ? '/s' : '';
  final kbUnit = 'KB$suffix';
  final mbUnit = 'MB$suffix';
  final gbUnit = 'GB$suffix';
  if (!raw.isFinite || raw <= 0) {
    return TrafficShow(value: '0.00', unit: kbUnit);
  }
  final bytes = raw.round();
  if (bytes <= 0) {
    return TrafficShow(value: '<0.01', unit: kbUnit);
  }
  if (bytes < _bytesPerMb) {
    var whole = bytes ~/ _bytesPerKb;
    final rem = bytes % _bytesPerKb;
    var frac = (rem * _kbScale + _bytesPerKb ~/ 2) ~/ _bytesPerKb;
    if (frac == _kbScale) {
      whole++;
      frac = 0;
    }
    if (whole == 0 && frac == 0) {
      return TrafficShow(value: '<0.01', unit: kbUnit);
    }
    if (whole < 1024) {
      return TrafficShow(
        value: '$whole.${frac.toString().padLeft(2, '0')}',
        unit: kbUnit,
      );
    }
  }
  var mbWhole = bytes ~/ _bytesPerMb;
  final mbRem = bytes % _bytesPerMb;
  var mbFrac = (mbRem * _largeUnitScale + _bytesPerMb ~/ 2) ~/ _bytesPerMb;
  if (mbFrac == _largeUnitScale) {
    mbWhole++;
    mbFrac = 0;
  }
  if (!allowGb || mbWhole < 1024) {
    return TrafficShow(
      value: '$mbWhole.${mbFrac.toString().padLeft(3, '0')}',
      unit: mbUnit,
    );
  }
  var gbWhole = bytes ~/ _bytesPerGb;
  final gbRem = bytes % _bytesPerGb;
  var gbFrac = (gbRem * _largeUnitScale + _bytesPerGb ~/ 2) ~/ _bytesPerGb;
  if (gbFrac == _largeUnitScale) {
    gbWhole++;
    gbFrac = 0;
  }
  return TrafficShow(
    value: '$gbWhole.${gbFrac.toString().padLeft(3, '0')}',
    unit: gbUnit,
  );
}

extension DoubleExt on double {
  bool moreOrEqual(double value) {
    return this > value || (value - this).abs() < precisionErrorTolerance;
  }
}

extension OffsetExt on Offset {
  double getCrossAxisOffset(Axis direction) {
    return direction == Axis.vertical ? dx : dy;
  }

  double getMainAxisOffset(Axis direction) {
    return direction == Axis.vertical ? dy : dx;
  }
}
