import 'package:emoji_regex/emoji_regex.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../state.dart';
import 'builder.dart';

class TooltipText extends StatefulWidget {
  final Text text;

  const TooltipText({super.key, required this.text});

  @override
  State<TooltipText> createState() => _TooltipTextState();
}

class _TooltipTextState extends State<TooltipText> {
  final _isOverflow = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _isOverflow.dispose();
    super.dispose();
  }

  void _handleOverflowChanged(bool overflow) {
    if (_isOverflow.value == overflow) {
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isOverflow.value != overflow) {
        _isOverflow.value = overflow;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final observed = _OverflowObserver(
      onChanged: _handleOverflowChanged,
      child: widget.text,
    );
    return ValueListenableBuilder<bool>(
      valueListenable: _isOverflow,
      builder: (_, overflow, child) {
        if (overflow) {
          return Tooltip(
            triggerMode: TooltipTriggerMode.longPress,
            preferBelow: false,
            message: widget.text.data,
            child: child,
          );
        }
        return child!;
      },
      child: observed,
    );
  }
}

class _OverflowObserver extends SingleChildRenderObjectWidget {
  const _OverflowObserver({required this.onChanged, required super.child});

  final ValueChanged<bool> onChanged;

  @override
  _RenderOverflowObserver createRenderObject(BuildContext context) =>
      _RenderOverflowObserver(onChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderOverflowObserver renderObject,
  ) {
    renderObject.onChanged = onChanged;
  }
}

class _RenderOverflowObserver extends RenderProxyBox {
  _RenderOverflowObserver(this.onChanged);

  ValueChanged<bool> onChanged;
  bool? _lastOverflow;

  RenderParagraph? _findParagraph(RenderObject? node) {
    if (node == null) {
      return null;
    }
    if (node is RenderParagraph) {
      return node;
    }
    RenderParagraph? found;
    node.visitChildren((child) {
      found ??= _findParagraph(child);
    });
    return found;
  }

  @override
  void performLayout() {
    super.performLayout();
    final paragraph = _findParagraph(child);
    final overflow = paragraph?.didExceedMaxLines ?? false;
    if (_lastOverflow != overflow) {
      _lastOverflow = overflow;
      onChanged(overflow);
    }
  }
}

class TooltipLabel extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int maxLines;

  const TooltipLabel(this.text, {super.key, this.style, this.maxLines = 2});

  @override
  Widget build(BuildContext context) {
    return TooltipText(
      text: Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
    );
  }
}

class TooltipTextV2 extends StatefulWidget {
  final Text text;

  const TooltipTextV2({super.key, required this.text});

  @override
  State<TooltipTextV2> createState() => _TooltipTextV2State();
}

class _TooltipTextV2State extends State<TooltipTextV2> {
  bool _isOverflow = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkOverflow();
    });
  }

  void _checkOverflow() {
    if (!mounted) {
      return;
    }
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    final isOverflow = globalState.measure.computeTextIsOverflow(
      widget.text,
      maxWidth: renderBox.size.width,
    );
    setState(() => _isOverflow = isOverflow);
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      triggerMode: TooltipTriggerMode.longPress,
      preferBelow: false,
      message: _isOverflow ? widget.text.data : '',
      child: widget.text,
    );
  }
}

void clearEmojiCaches() {
  EmojiText._hasEmojiCache.clear();
  EmojiText._spanCache.clear();
}

class EmojiText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  const EmojiText(
    this.text, {
    super.key,
    this.maxLines,
    this.overflow,
    this.style,
  });

  static final _emojiPattern = emojiRegex();
  static const _hasEmojiCacheLimit = 512;
  static const _spanCacheLimit = 256;
  static final Map<String, bool> _hasEmojiCache = {};
  static final Map<(String, TextStyle?), List<TextSpan>> _spanCache = {};

  static bool _containsEmoji(String value) {
    final cached = _hasEmojiCache.remove(value);
    if (cached != null) {
      return _hasEmojiCache[value] = cached;
    }
    final hasEmoji = _emojiPattern.hasMatch(value);
    while (_hasEmojiCache.length >= _hasEmojiCacheLimit) {
      _hasEmojiCache.remove(_hasEmojiCache.keys.first);
    }
    return _hasEmojiCache[value] = hasEmoji;
  }

  List<TextSpan> _buildTextSpans(String emojis) {
    if (!_containsEmoji(text)) {
      return [TextSpan(text: text, style: style)];
    }
    final key = (text, style);
    final cached = _spanCache.remove(key);
    if (cached != null) {
      return _spanCache[key] = cached;
    }
    final List<TextSpan> spans = [];
    final matches = _emojiPattern.allMatches(text);

    int lastMatchEnd = 0;
    for (final match in matches) {
      if (match.start > lastMatchEnd) {
        spans.add(
          TextSpan(
            text: text.substring(lastMatchEnd, match.start),
            style: style,
          ),
        );
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: (style ?? const TextStyle()).copyWith(
            fontFamily: FontFamily.twEmoji.value,
          ),
        ),
      );
      lastMatchEnd = match.end;
    }
    if (lastMatchEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastMatchEnd), style: style));
    }
    while (_spanCache.length >= _spanCacheLimit) {
      _spanCache.remove(_spanCache.keys.first);
    }
    return _spanCache[key] = spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(children: _buildTextSpans(text)),
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
    );
  }
}

class LastUpdateTimeText extends StatelessWidget {
  final DateTime? lastUpdateDate;
  final TextStyle? style;
  final bool compact;

  const LastUpdateTimeText({
    super.key,
    required this.lastUpdateDate,
    this.style,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (lastUpdateDate == null) {
      return Text('', style: style);
    }
    return TickBuilder(
      duration: const Duration(minutes: 1),
      builder: (context, _) {
        return Text(
          lastUpdateDate!.getLastUpdateTimeDesc(context, compact: compact),
          style: style,
        );
      },
    );
  }
}
