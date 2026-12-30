import 'package:rust_api/rust_api.dart';

const _maxLogPayloadCacheEntries = 512;
final _parseCache = <String, LogPayload>{};

class LogRoute {
  final String source;
  final String sourceDetail;
  final String destination;
  final String rule;
  final String proxy;
  final String error;

  const LogRoute({
    required this.source,
    this.sourceDetail = '',
    required this.destination,
    this.rule = '',
    required this.proxy,
    this.error = '',
  });
}

class LogPayload {
  final String tag;
  final String message;
  final LogRoute? route;

  const LogPayload({this.tag = '', required this.message, this.route});

  factory LogPayload.parse(String payload) {
    if (payload.length > _maxLogPayloadCacheEntries) {
      return _parseUncached(payload);
    }
    final cached = _parseCache.remove(payload);
    if (cached != null) {
      _parseCache[payload] = cached;
      return cached;
    }
    final parsed = _parseUncached(payload);
    while (_parseCache.length >= _maxLogPayloadCacheEntries) {
      _parseCache.remove(_parseCache.keys.first);
    }
    _parseCache[payload] = parsed;
    return parsed;
  }

  static LogPayload _parseUncached(String payload) {
    final decoded = RustLiveFfi.instance.parseLogPayload(payload);
    if (decoded == null) {
      return LogPayload(message: payload);
    }
    final routeRaw = decoded['route'];
    final route = routeRaw is Map<String, Object?>
        ? LogRoute(
            source: routeRaw['source'] as String? ?? '',
            sourceDetail: routeRaw['sourceDetail'] as String? ?? '',
            destination: routeRaw['destination'] as String? ?? '',
            rule: routeRaw['rule'] as String? ?? '',
            proxy: routeRaw['proxy'] as String? ?? '',
            error: routeRaw['error'] as String? ?? '',
          )
        : null;
    return LogPayload(
      tag: decoded['tag'] as String? ?? '',
      message: decoded['message'] as String? ?? payload,
      route: route,
    );
  }
}
