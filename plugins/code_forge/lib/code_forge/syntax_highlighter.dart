import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:rust_api/editor.dart';

/// Highlights each line on its own, so a line's spans follow from its text
/// alone and are cached by it.
class SyntaxHighlighter {
  /// re_highlight slows with the square of line length; longer lines stay plain.
  static const maxHighlightedLineLength = 4096;

  static bool isPlain(String lineText) =>
      lineText.length > maxHighlightedLineLength;

  static const _maxCachedLines = 8000;
  static const _maxInlineBatchChars = 2000;

  final Mode language;
  final Map<String, TextStyle> editorTheme;
  final TextStyle? baseTextStyle;
  final Map<String, TextSpan?> _spans = {};
  late final Map<String, TextStyle> _resolvedTheme = _resolveTheme(editorTheme);
  late final String? _rustLang = identical(language, langYaml)
      ? 'yaml'
      : identical(language, langJavascript)
      ? 'javascript'
      : null;
  late final _grammar = _Grammar(language, _resolvedTheme, baseTextStyle);
  Future<void>? _pending;
  bool _disposed = false;

  SyntaxHighlighter({
    required this.language,
    required this.editorTheme,
    this.baseTextStyle,
  });

  bool hasLineSpan(String lineText) =>
      (_rustLang == null && isPlain(lineText)) || _spans.containsKey(lineText);

  TextSpan? lineSpan(String lineText) {
    if (_rustLang == null && isPlain(lineText)) return null;
    if (_spans.containsKey(lineText)) {
      final existing = _spans.remove(lineText);
      return _spans[lineText] = existing;
    }
    final rustLang = _rustLang;
    if (rustLang != null) {
      final ffiEditor = RustEditorFfi.maybeInstance;
      if (ffiEditor != null) {
        return _remember(
          lineText,
          _rustHighlight(ffiEditor, rustLang, lineText),
        );
      }
    }
    if (isPlain(lineText)) return null;
    return _remember(lineText, _grammar.highlight(lineText));
  }

  TextSpan? _rustHighlight(
    RustEditorFfi ffiEditor,
    String lang,
    String lineText,
  ) {
    if (lineText.isEmpty) return null;
    final tokens = ffiEditor.highlightLine(lang, lineText);
    if (tokens.isEmpty) {
      return TextSpan(text: lineText, style: baseTextStyle);
    }
    final children = <TextSpan>[];
    var cursor = 0;
    for (final token in tokens) {
      if (token.start > lineText.length || token.end > lineText.length) {
        continue;
      }
      if (token.start > cursor) {
        children.add(TextSpan(text: lineText.substring(cursor, token.start)));
      }
      if (token.end > token.start) {
        children.add(
          TextSpan(
            text: lineText.substring(token.start, token.end),
            style: _tokenStyle(token.kind),
          ),
        );
        cursor = token.end;
      }
    }
    if (cursor < lineText.length) {
      children.add(TextSpan(text: lineText.substring(cursor)));
    }
    return TextSpan(style: baseTextStyle, children: children);
  }

  TextStyle? _tokenStyle(int kind) => switch (kind) {
    1 => _resolvedTheme['comment'],
    2 => _resolvedTheme['string'],
    3 =>
      _resolvedTheme['attr'] ??
          _resolvedTheme['attribute'] ??
          _resolvedTheme['name'] ??
          _resolvedTheme['section'],
    4 => _resolvedTheme['number'],
    5 =>
      _resolvedTheme['literal'] ??
          _resolvedTheme['built_in'] ??
          _resolvedTheme['keyword'],
    6 => _resolvedTheme['keyword'],
    7 =>
      _resolvedTheme['punctuation'] ??
          _resolvedTheme['meta'] ??
          _resolvedTheme['root'],
    8 =>
      _resolvedTheme['operator'] ??
          _resolvedTheme['punctuation'] ??
          _resolvedTheme['root'],
    9 =>
      _resolvedTheme['tag'] ??
          _resolvedTheme['type'] ??
          _resolvedTheme['symbol'] ??
          _resolvedTheme['meta'],
    _ => null,
  };

  TextSpan? _remember(String lineText, TextSpan? span) {
    while (_spans.length >= _maxCachedLines) {
      _spans.remove(_spans.keys.first);
    }
    return _spans[lineText] = span;
  }

  ui.Paragraph buildHighlightedParagraph(
    String lineText,
    ui.ParagraphStyle paragraphStyle,
    double fontSize,
    String? fontFamily, {
    double? width,
    bool allowSynchronousHighlight = true,
  }) {
    final span = allowSynchronousHighlight
        ? lineSpan(lineText)
        : _spans[lineText];
    if (span == null || lineText.isEmpty) {
      return buildPlainParagraph(
        lineText,
        paragraphStyle,
        fontSize,
        fontFamily,
        width: width,
      );
    }

    final builder = ui.ParagraphBuilder(paragraphStyle);
    _addTextSpanToBuilder(builder, span, fontSize, fontFamily);

    final p = builder.build();
    p.layout(ui.ParagraphConstraints(width: width ?? double.infinity));
    return p;
  }

  ui.Paragraph buildPlainParagraph(
    String text,
    ui.ParagraphStyle paragraphStyle,
    double fontSize,
    String? fontFamily, {
    double? width,
  }) {
    final builder = ui.ParagraphBuilder(paragraphStyle)
      ..pushStyle(_getUiTextStyle(fontSize, fontFamily))
      ..addText(text.isEmpty ? ' ' : text);
    return builder.build()
      ..layout(ui.ParagraphConstraints(width: width ?? double.infinity));
  }

  void _addTextSpanToBuilder(
    ui.ParagraphBuilder builder,
    TextSpan span,
    double fontSize,
    String? fontFamily, {
    TextStyle? inheritedStyle,
  }) {
    final effectiveStyle =
        (inheritedStyle ??
                baseTextStyle ??
                editorTheme['root'] ??
                const TextStyle())
            .merge(span.style);
    final style = _textStyleToUiStyle(effectiveStyle, fontSize, fontFamily);
    builder.pushStyle(style);

    if (span.text != null) {
      builder.addText(span.text!);
    }

    if (span.children != null) {
      for (final child in span.children!) {
        if (child is TextSpan) {
          _addTextSpanToBuilder(
            builder,
            child,
            fontSize,
            fontFamily,
            inheritedStyle: effectiveStyle,
          );
        }
      }
    }

    builder.pop();
  }

  ui.TextStyle _textStyleToUiStyle(
    TextStyle? style,
    double fontSize,
    String? fontFamily,
  ) {
    return ui.TextStyle(
      color: style?.color ?? editorTheme['root']?.color ?? Colors.black,
      fontSize: fontSize,
      fontFamily: fontFamily,
      fontWeight: style?.fontWeight,
      fontStyle: style?.fontStyle,
    );
  }

  ui.TextStyle _getUiTextStyle(double fontSize, String? fontFamily) {
    final baseStyle = baseTextStyle ?? editorTheme['root'];

    return ui.TextStyle(
      color: baseStyle?.color ?? editorTheme['root']?.color ?? Colors.black,
      fontSize: fontSize,
      fontFamily: fontFamily,
      fontWeight: baseStyle?.fontWeight,
      fontStyle: baseStyle?.fontStyle,
    );
  }

  /// A call while one runs joins it, leaving its own lines to the next paint.
  Future<void> preHighlightLines(
    List<int> lines,
    String Function(int) getLineText,
  ) => _pending ??= _preHighlight(
    lines,
    getLineText,
  ).whenComplete(() => _pending = null);

  Future<void> _preHighlight(
    List<int> lines,
    String Function(int) getLineText,
  ) async {
    final pending = {
      for (final line in lines)
        if (getLineText(line) case final text when !hasLineSpan(text)) text,
    }.toList();
    if (_rustLang != null && RustEditorFfi.maybeInstance != null) {
      for (final text in pending) {
        lineSpan(text);
      }
      return;
    }
    final chars = pending.fold(0, (sum, text) => sum + text.length);
    if (chars < _maxInlineBatchChars) {
      for (final text in pending) {
        lineSpan(text);
      }
      return;
    }
    var budget = 0;
    for (final text in pending) {
      if (_disposed) {
        return;
      }
      if (budget >= _maxInlineBatchChars) {
        await Future<void>.delayed(Duration.zero);
        if (_disposed) {
          return;
        }
        budget = 0;
      }
      _remember(text, _grammar.highlight(text));
      budget += text.length;
    }
  }

  void dispose() {
    _disposed = true;
    _spans.clear();
  }
}

Map<String, TextStyle> _resolveTheme(Map<String, TextStyle> theme) => {
  ...theme,
  if (!theme.containsKey('tag'))
    'tag': ?(theme['selector-tag'] ?? theme['name']),
};

class _Grammar {
  _Grammar(this.language, this.theme, this.base);

  final Mode language;
  final Map<String, TextStyle> theme;
  final TextStyle? base;
  late final String _id = language.hashCode.toString();
  late final Highlight _highlight = Highlight()
    ..registerLanguage(_id, language);

  TextSpan? highlight(String lineText) {
    if (lineText.isEmpty) return null;
    try {
      final renderer = TextSpanRenderer(base, theme);
      _highlight.highlight(code: lineText, language: _id).render(renderer);
      return renderer.span;
    } catch (_) {
      return TextSpan(text: lineText, style: base);
    }
  }
}
