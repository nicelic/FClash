import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:rust_api/rust_api.dart';

enum HttpErrorKind {
  timeout,
  hostLookup,
  connection,
  tls,
  badResponse,
  cancelled,
  unknown,
}

final class HttpClientException implements Exception {
  const HttpClientException({
    required this.kind,
    this.statusCode,
    this.message,
    this.detail,
  });

  final HttpErrorKind kind;
  final int? statusCode;
  final String? message;
  final String? detail;

  factory HttpClientException.fromRustError(Object error) {
    final text = error.toString();
    if (text.contains('http_cancelled')) {
      return HttpClientException(kind: HttpErrorKind.cancelled, detail: text);
    }
    if (text.contains('http_timeout')) {
      return HttpClientException(kind: HttpErrorKind.timeout, detail: text);
    }
    if (text.contains('http_host_lookup')) {
      return HttpClientException(kind: HttpErrorKind.hostLookup, detail: text);
    }
    if (text.contains('http_tls')) {
      return HttpClientException(kind: HttpErrorKind.tls, detail: text);
    }
    if (text.contains('http_connect_error')) {
      return HttpClientException(kind: HttpErrorKind.connection, detail: text);
    }
    final lower = text.toLowerCase();
    if (lower.contains('failed to lookup') ||
        lower.contains('dns error') ||
        lower.contains('failed host lookup') ||
        lower.contains('name or service not known')) {
      return HttpClientException(kind: HttpErrorKind.hostLookup, detail: text);
    }
    if (lower.contains('tls') ||
        lower.contains('certificate') ||
        lower.contains('handshake') ||
        lower.contains('ssl')) {
      return HttpClientException(kind: HttpErrorKind.tls, detail: text);
    }
    return HttpClientException(kind: HttpErrorKind.unknown, detail: text);
  }

  @override
  String toString() => statusCode != null
      ? 'HttpClientException(${kind.name}, HTTP $statusCode)'
      : 'HttpClientException(${kind.name})';
}

final class HttpHeadersMap {
  HttpHeadersMap([Map<String, List<String>>? raw])
    : _values = {
        if (raw != null)
          for (final entry in raw.entries)
            entry.key.toLowerCase(): List<String>.unmodifiable(entry.value),
      };

  final Map<String, List<String>> _values;

  List<String>? operator [](String name) => _values[name.toLowerCase()];

  String? value(String name) {
    final list = _values[name.toLowerCase()];
    return list == null || list.isEmpty ? null : list.first;
  }

  Map<String, List<String>> get map => Map.unmodifiable(_values);
}

final class HttpResponse<T> {
  const HttpResponse({
    required this.statusCode,
    required this.headers,
    this.data,
    this.reasonPhrase = '',
  });

  final int statusCode;
  final HttpHeadersMap headers;
  final T? data;
  final String reasonPhrase;
}

final class CancelSignal {
  bool _cancelled = false;
  final _completer = Completer<void>();
  final _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  Future<void> get whenCancelled => _completer.future;

  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel([String? reason]) {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    if (!_completer.isCompleted) {
      _completer.complete();
    }
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }
}

final class HttpRequestOptions {
  const HttpRequestOptions({
    required this.method,
    required this.uri,
    this.headers = const {},
    this.body,
    this.timeout,
    this.connectTimeout,
    this.routed = false,
    this.insecure = false,
    this.followRedirects = true,
    this.cancelSignal,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final Uint8List? body;
  final Duration? timeout;
  final Duration? connectTimeout;
  final bool routed;
  final bool insecure;
  final bool followRedirects;
  final CancelSignal? cancelSignal;
}

abstract class HttpTransport {
  Future<HttpResponse<Uint8List>> send(HttpRequestOptions options);
}

final class RustHttpTransport implements HttpTransport {
  RustHttpTransport({HttpHubBridge? hub})
    : _hub = hub ?? HttpHubBridge.create();

  final HttpHubBridge _hub;

  HttpHubBridge get hub => _hub;

  void setUserAgent(String userAgent) {
    _hub.setUserAgent(userAgent: userAgent);
  }

  void updateProxy(Map<String, Object?>? proxy) {
    _hub.updateProxyJson(proxyJson: proxy == null ? null : json.encode(proxy));
  }

  @override
  Future<HttpResponse<Uint8List>> send(HttpRequestOptions options) async {
    final signal = options.cancelSignal;
    if (signal != null && signal.isCancelled) {
      throw const HttpClientException(kind: HttpErrorKind.cancelled);
    }
    final spec = {
      'method': options.method,
      'url': options.uri.toString(),
      'headers': options.headers,
      if (options.timeout != null) 'timeoutMs': options.timeout!.inMilliseconds,
      if (options.connectTimeout != null)
        'connectTimeoutMs': options.connectTimeout!.inMilliseconds,
      'routed': options.routed,
      'insecure': options.insecure,
      'followRedirects': options.followRedirects,
    };
    final requestId = signal == null ? null : _hub.nextRequestId();
    final detach = signal?.addListener(() {
      _hub.cancelRequest(requestId: requestId!);
    });
    final future = _hub.requestBytes(
      specJson: json.encode(spec),
      body: options.body,
      requestId: requestId,
    );
    final RustHttpResponse resp;
    try {
      if (signal == null) {
        resp = await future;
      } else {
        resp = await Future.any<RustHttpResponse>([
          future,
          signal.whenCancelled.then<RustHttpResponse>(
            (_) =>
                throw const HttpClientException(kind: HttpErrorKind.cancelled),
          ),
        ]);
      }
    } on HttpClientException {
      rethrow;
    } catch (error) {
      throw HttpClientException.fromRustError(error);
    } finally {
      detach?.call();
    }
    final headersRaw = json.decode(resp.headersJson);
    final headers = <String, List<String>>{};
    if (headersRaw is Map) {
      for (final entry in headersRaw.entries) {
        final values = entry.value;
        if (values is List) {
          headers[entry.key.toString()] = [
            for (final v in values) v.toString(),
          ];
        }
      }
    }
    return HttpResponse<Uint8List>(
      statusCode: resp.status,
      headers: HttpHeadersMap(headers),
      data: resp.body,
      reasonPhrase: resp.reason,
    );
  }
}
