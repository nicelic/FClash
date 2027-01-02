import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/theme.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/state.dart';

class ThemeManager extends ConsumerWidget {
  final Widget child;

  const ThemeManager({super.key, required this.child});

  Widget _buildSystemUi(Widget child) {
    if (!system.isAndroid) {
      return child;
    }
    return Consumer(
      builder: (context, ref, _) {
        final brightness = ref.watch(currentBrightnessProvider);
        final iconBrightness = brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: iconBrightness,
            systemNavigationBarIconBrightness: iconBrightness,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarContrastEnforced: false,
          ),
          sized: false,
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, ref) {
    final textScale = ref.read(
      themeSettingProvider.select((state) => state.textScale),
    );
    final double textScaleFactor = max(
      min(
        textScale.enable ? textScale.scale : systemTextScaleOf(context),
        maxTextScale,
      ),
      minTextScale,
    );

    final locale = Localizations.localeOf(context);
    final textTheme = Theme.of(context).textTheme;
    final cacheKey = (textScaleFactor, locale, textTheme);
    if (cacheKey != _lastThemeCacheKey ||
        !identical(_lastMeasure, globalState.measure)) {
      _lastThemeCacheKey = cacheKey;
      _lastMeasure = Measure.of(context, textScaleFactor);
      globalState.measure = _lastMeasure!;
      globalState.theme = CommonTheme.of(context, textScaleFactor);
    }
    return _AppMediaQuery(
      textScaler: TextScaler.linear(textScaleFactor),
      child: LayoutBuilder(
        builder: (_, constraints) {
          ref
              .read(themeActionProvider.notifier)
              .updateViewSize(
                Size(constraints.maxWidth, constraints.maxHeight),
              );
          return _buildSystemUi(child);
        },
      ),
    );
  }

  static (double, Locale, TextTheme)? _lastThemeCacheKey;
  static Measure? _lastMeasure;
}

class _AppMediaQuery extends StatefulWidget {
  const _AppMediaQuery({required this.textScaler, required this.child});

  final TextScaler textScaler;
  final Widget child;

  @override
  State<_AppMediaQuery> createState() => _AppMediaQueryState();
}

class _AppMediaQueryState extends State<_AppMediaQuery> {
  MediaQueryData? _lastInput;
  TextScaler? _lastScaler;
  MediaQueryData? _lastOutput;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    if (!identical(data, _lastInput) || widget.textScaler != _lastScaler) {
      final padding = data.padding;
      final clampTop = padding.top > data.size.height * 0.3;
      final next =
          !clampTop && data.textScaler == widget.textScaler
              ? data
              : data.copyWith(
                  textScaler: widget.textScaler,
                  padding: clampTop ? padding.copyWith(top: 20.0) : padding,
                );
      _lastInput = data;
      _lastScaler = widget.textScaler;
      _lastOutput = next;
    }
    return MediaQuery(data: _lastOutput!, child: widget.child);
  }
}
