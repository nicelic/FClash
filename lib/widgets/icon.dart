import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:fl_clash/common/cache.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_svg/svg.dart';

import 'route_motion_hold.dart';
import 'text.dart';

final int _maxCachedIconBytes = system.isAndroid ? 2 << 20 : 4 << 20;

const _defaultPrecacheLogicalSize = 32.0;

int _resolveIconDecodeExtent({required double logicalSize, double? dpr}) {
  final resolvedDpr =
      dpr ??
      PlatformDispatcher.instance.views.firstOrNull?.devicePixelRatio ??
      3.0;
  final extent = (logicalSize * resolvedDpr).round();
  if (extent <= 48) {
    return 48;
  }
  if (extent <= 72) {
    return 72;
  }
  if (extent <= 96) {
    return 96;
  }
  if (extent <= 128) {
    return 128;
  }
  if (extent <= 144) {
    return 144;
  }
  return 192;
}

int _hashSampleRange(String src, int start, int end, int h1, int h2) {
  var a = h1;
  var b = h2;
  for (var i = start; i < end; i++) {
    final c = src.codeUnitAt(i);
    a ^= c;
    a = (a * 0x01000193) & 0xffffffff;
    b = ((b << 5) + b + c) & 0xffffffff;
  }
  return (a << 32) | b;
}

String _iconCacheKey(String src) {
  final len = src.length;
  var h1 = 0x811c9dc5;
  var h2 = 5381;
  if (len <= 96) {
    final mixed = _hashSampleRange(src, 0, len, h1, h2);
    h1 = (mixed >> 32) & 0xffffffff;
    h2 = mixed & 0xffffffff;
  } else {
    final quarterStart = len >> 2;
    final midStart = (len >> 1) - 16;
    var mixed = _hashSampleRange(src, 0, 32, h1, h2);
    h1 = (mixed >> 32) & 0xffffffff;
    h2 = mixed & 0xffffffff;
    mixed = _hashSampleRange(src, quarterStart, quarterStart + 16, h1, h2);
    h1 = (mixed >> 32) & 0xffffffff;
    h2 = mixed & 0xffffffff;
    mixed = _hashSampleRange(src, midStart, midStart + 32, h1, h2);
    h1 = (mixed >> 32) & 0xffffffff;
    h2 = mixed & 0xffffffff;
    mixed = _hashSampleRange(src, len - 32, len, h1, h2);
    h1 = (mixed >> 32) & 0xffffffff;
    h2 = mixed & 0xffffffff;
  }
  return '$len:${h1.toRadixString(16)}:${h2.toRadixString(16)}';
}

bool _isBase64DataUri(String src) {
  if (!src.startsWith('data:')) {
    return false;
  }
  final comma = src.indexOf('base64,');
  return comma >= 0 && comma <= 64;
}

ImageProvider _iconImage(
  Uint8List bytes, {
  double logicalSize = _defaultPrecacheLogicalSize,
  double? dpr,
}) {
  final extent = _resolveIconDecodeExtent(logicalSize: logicalSize, dpr: dpr);
  return ResizeImage(
    MemoryImage(bytes),
    width: extent,
    height: extent,
    policy: ResizeImagePolicy.fit,
    allowUpscaling: false,
  );
}

class _IconBytesCache {
  _IconBytesCache(this.maxBytes);

  final int maxBytes;
  final _entries = <String, Uint8List?>{};
  var _bytes = 0;

  bool contains(String key) => _entries.containsKey(key);

  Uint8List? operator [](String key) {
    if (!_entries.containsKey(key)) {
      return null;
    }
    return _entries[key] = _entries.remove(key);
  }

  void operator []=(String key, Uint8List? value) {
    remove(key);
    final size = value?.lengthInBytes ?? 0;
    if (size > maxBytes) {
      return;
    }
    _entries[key] = value;
    _bytes += size;
    while (_bytes > maxBytes) {
      remove(_entries.keys.first);
    }
  }

  int get currentBytes => _bytes;

  void remove(String key) {
    _bytes -= _entries.remove(key)?.lengthInBytes ?? 0;
  }

  void clear() {
    _entries.clear();
    _bytes = 0;
  }
}

final _decodedIcons = _IconBytesCache(_maxCachedIconBytes);
final _remoteIcons = _IconBytesCache(_maxCachedIconBytes);

int cachedIconMemoryBytes() {
  return _decodedIcons.currentBytes + _remoteIcons.currentBytes;
}

void clearIconMemoryCaches() {
  _decodedIcons.clear();
  _remoteIcons.clear();
}

Uint8List? _decodeIcon(String src) {
  if (!_isBase64DataUri(src)) {
    return null;
  }
  final key = _iconCacheKey(src);
  if (_decodedIcons.contains(key)) {
    return _decodedIcons[key];
  }
  return _decodedIcons[key] = src.getBase64;
}

class CommonTargetIcon extends StatelessWidget {
  final String src;

  /// Shown while [src] is empty, loading or unreadable.
  final Widget? fallback;

  const CommonTargetIcon({super.key, required this.src, this.fallback});

  Widget _defaultIcon() {
    return fallback ?? const _ImagePlaceholder();
  }

  Widget _buildIcon() {
    if (src.isEmpty) {
      return _defaultIcon();
    }

    final base64 = _decodeIcon(src);
    if (base64 != null) {
      return _BytesImage(
        bytes: base64,
        isSvg: src.isSvg,
        fallback: _defaultIcon(),
      );
    }

    return ImageCacheWidget(src: src, defaultWidget: _defaultIcon());
  }

  @override
  Widget build(BuildContext context) {
    return _buildIcon();
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    final size = IconTheme.of(context).size ?? 24;
    final colorScheme = context.colorScheme;
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: GlyphIcon(
          AppGlyphs.photos,
          size: size * 0.7,
          color: Color.alphaBlend(
            colorScheme.onSurfaceVariant.opacity50,
            colorScheme.surface,
          ),
        ),
      ),
    );
  }
}

/// Stands for a proxy group without an icon: the first letter or digit of
/// its name, past any leading emoji the name already shows.
class GroupMonogram extends StatelessWidget {
  final String name;

  const GroupMonogram(this.name, {super.key});

  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

  String get _mark {
    final letter = _letter.firstMatch(name)?.group(0);
    if (letter != null) {
      return letter.toUpperCase();
    }
    return name.characters.firstOrNull ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final size = iconTheme.size ?? 24;
    final mark = _mark;
    if (mark.isEmpty) {
      return const _ImagePlaceholder();
    }
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: EmojiText(
          mark,
          maxLines: 1,
          style: TextStyle(
            fontSize: size * 0.62,
            height: 1,
            fontWeight: FontWeight.w600,
            color: iconTheme.color,
          ),
        ),
      ),
    );
  }
}

class _BytesImage extends StatelessWidget {
  const _BytesImage({
    required this.bytes,
    required this.isSvg,
    required this.fallback,
    this.onError,
  });

  final Uint8List bytes;
  final bool isSvg;
  final Widget fallback;
  final VoidCallback? onError;

  Widget _buildFallback() {
    onError?.call();
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final size = IconTheme.of(context).size ?? 24;
    return isSvg
        ? SvgPicture.memory(
            bytes,
            width: size,
            height: size,
            errorBuilder: (_, _, _) => _buildFallback(),
          )
        : Image(
            image: _iconImage(
              bytes,
              logicalSize: size,
              dpr: MediaQuery.maybeDevicePixelRatioOf(context),
            ),
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _buildFallback(),
          );
  }
}

final _cacheManager = CacheManager(
  Config(
    DefaultCacheManager.key,
    fileService: HttpFileService()..concurrentFetches = maxConcurrentIconLoads,
  ),
);

Stream<Uint8List> _readCachedIcon(String src) {
  return _cacheManager
      .getFileStreamV2(src)
      .asyncMap((data) => data.file.readAsBytes());
}

var _readRemoteIcon = _readCachedIcon;

@visibleForTesting
set readRemoteIcon(Stream<Uint8List> Function(String src)? value) {
  _readRemoteIcon = value ?? _readCachedIcon;
}

Stream<Uint8List> _loadRemoteIcon(String src) {
  return _readRemoteIcon(src).map((bytes) {
    final current = _remoteIcons[src];
    final next =
        current != null &&
            (identical(current, bytes) ||
                (current.lengthInBytes == bytes.lengthInBytes &&
                    listEquals(current, bytes)))
        ? current
        : bytes;
    return _remoteIcons[src] = next;
  });
}

Future<void> _decodeAhead(Uint8List bytes, {required double logicalSize}) {
  final completer = Completer<void>();
  final stream = _iconImage(
    bytes,
    logicalSize: logicalSize,
  ).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void finish() {
    stream.removeListener(listener);
    completer.complete();
  }

  listener = ImageStreamListener(
    (_, _) => finish(),
    onError: (_, _) => finish(),
  );
  stream.addListener(listener);
  return completer.future;
}

final _precachePool = TaskPool(maxConcurrentIconLoads);

Future<void> precacheTargetIcons(
  Iterable<String> srcs, {
  double logicalSize = _defaultPrecacheLogicalSize,
}) async {
  final pending = srcs
      .toSet()
      .where(
        (src) =>
            src.isNotEmpty &&
            !_isBase64DataUri(src) &&
            !_remoteIcons.contains(src),
      )
      .map(
        (src) => _precachePool.run(() async {
          try {
            await for (final bytes in _loadRemoteIcon(src)) {
              if (!src.isSvg) {
                await _decodeAhead(bytes, logicalSize: logicalSize);
              }
            }
          } catch (error) {
            commonPrint.log('Failed to precache icon $src: $error');
          }
        }),
      );
  await Future.wait(pending);
}

class ImageCacheWidget extends StatefulWidget {
  final String src;
  final Widget defaultWidget;

  const ImageCacheWidget({
    super.key,
    required this.src,
    required this.defaultWidget,
  });

  @override
  State<ImageCacheWidget> createState() => _ImageCacheWidgetState();
}

class _ImageCacheWidgetState extends State<ImageCacheWidget>
    with RouteSettledMixin<ImageCacheWidget> {
  late final ValueNotifier<Uint8List?> _bytesNotifier;
  StreamSubscription? _streamSubscription;
  var _loadEnded = false;

  @override
  void initState() {
    super.initState();
    _bytesNotifier = ValueNotifier(_remoteIcons[widget.src]);
  }

  @override
  void didSettleRoute() {
    if (_bytesNotifier.value == null) {
      _getImageFormCache();
    }
  }

  @override
  void didUpdateWidget(covariant ImageCacheWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.src != widget.src) {
      _bytesNotifier.value = _remoteIcons[widget.src];
      _loadEnded = false;
      if (routeSettled) {
        _getImageFormCache();
      }
    }
  }

  void _getImageFormCache() {
    final src = widget.src;
    _streamSubscription?.cancel();
    _streamSubscription = null;
    if (src.isEmpty) {
      return;
    }
    _streamSubscription = _loadRemoteIcon(src).listen(
      (bytes) {
        if (mounted) {
          _bytesNotifier.value = bytes;
        }
      },
      onError: (Object error) {
        commonPrint.log('Failed to read icon $src: $error');
      },
      onDone: () {
        if (mounted && _bytesNotifier.value == null) {
          setState(() => _loadEnded = true);
        }
      },
    );
  }

  @override
  void dispose() {
    _streamSubscription?.cancel();
    _bytesNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: _bytesNotifier,
      builder: (context, bytes, _) {
        if (bytes == null) {
          return _loadEnded || widget.src.isEmpty
              ? widget.defaultWidget
              : SizedBox.square(dimension: IconTheme.of(context).size ?? 24);
        }
        return _BytesImage(
          bytes: bytes,
          isSvg: widget.src.isSvg,
          fallback: widget.defaultWidget,
          onError: () => _remoteIcons.remove(widget.src),
        );
      },
    );
  }
}

class PackageIcon extends StatefulWidget {
  final String packageName;
  final double size;
  final Widget? placeholder;

  const PackageIcon({
    super.key,
    required this.packageName,
    required this.size,
    this.placeholder,
  });

  @override
  State<PackageIcon> createState() => _PackageIconState();
}

class _PackageIconState extends State<PackageIcon>
    with RouteSettledMixin<PackageIcon> {
  ImageProvider? _icon;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _showCachedIcon();
  }

  @override
  void didSettleRoute() => _loadIcon();

  @override
  void didUpdateWidget(covariant PackageIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.packageName != widget.packageName) {
      _showCachedIcon();
      if (routeSettled) {
        _loadIcon();
      }
    }
  }

  void _showCachedIcon() {
    _generation++;
    _icon = app?.getCachedPackageIcon(widget.packageName);
  }

  void _loadIcon() {
    final generation = _generation;
    app?.getPackageIcon(widget.packageName).then((icon) {
      if (!mounted ||
          generation != _generation ||
          icon == null ||
          icon == _icon) {
        return;
      }
      setState(() {
        _icon = icon;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final icon = _icon;
    if (icon == null) {
      return widget.placeholder ??
          SizedBox(width: widget.size, height: widget.size);
    }
    return Image(
      image: icon,
      gaplessPlayback: true,
      width: widget.size,
      height: widget.size,
    );
  }
}
