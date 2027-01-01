import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/common/string.dart';
import 'package:rust_api/rust_api.dart';

final class DAVException implements Exception {
  final String method;
  final String path;
  final int? statusCode;
  final String? reasonPhrase;

  const DAVException({
    required this.method,
    required this.path,
    this.statusCode,
    this.reasonPhrase,
  });

  @override
  String toString() {
    final reason = reasonPhrase?.trim();
    final detail = [
      if (statusCode != null) '$statusCode',
      if (reason != null && reason.isNotEmpty) reason,
    ].join(' ');
    return 'WebDAV $method $path failed: ${detail.isEmpty ? 'no response' : detail}';
  }
}

/// Delegates to Rust `fc_net::webdav` (reqwest + rustls aws-lc-rs) in
/// production and accepts an injected [HttpTransport] in unit tests.
class DAVTransport {
  DAVTransport({
    required String uri,
    required this.user,
    required this.password,
    HttpTransport? transport,
  }) : _base = Uri.parse(uri.trim()),
       _injectedTransport = transport;

  static const _maxRedirects = 5;
  static const _timeout = Duration(seconds: 60);
  static const _connectTimeout = Duration(seconds: 8);
  static final _statusCodePattern = RegExp(r'webdav_status_(\d{3})');

  final String user;
  final String password;
  final Uri _base;
  final HttpTransport? _injectedTransport;

  WebDavClientBridge? _rustClient;
  String? _rustClientKey;
  _DigestChallenge? _digest;
  int _digestNonceCount = 0;

  Uri resolve(String path, {bool collection = false}) {
    final segments = [
      ..._base.pathSegments.where((segment) => segment.isNotEmpty),
      ...path.split('/').where((segment) => segment.isNotEmpty),
    ];
    return Uri(
      scheme: _base.scheme,
      host: _base.host,
      port: _base.hasPort ? _base.port : null,
      pathSegments: collection ? [...segments, ''] : segments,
    );
  }

  Future<void> options(String path) async {
    await _send('OPTIONS', path, collection: true, accept: const {200, 204});
  }

  /// 405 means the collection is already there, which is the common case: the
  /// backup directory only has to be created once per account.
  Future<void> mkcol(String path) async {
    await _send(
      'MKCOL',
      path,
      collection: true,
      accept: const {200, 201, 204, 405},
    );
  }

  Future<void> put(String path, List<int> bytes) async {
    await _send(
      'PUT',
      path,
      body: bytes,
      headers: {
        'content-type': 'application/octet-stream',
        'content-length': '${bytes.length}',
      },
      accept: const {200, 201, 204},
    );
  }

  Future<Uint8List> get(String path) async {
    final response = await _send('GET', path, accept: const {200});
    return response.data ?? Uint8List(0);
  }

  Future<HttpResponse<Uint8List>> _send(
    String method,
    String path, {
    bool collection = false,
    List<int>? body,
    Map<String, String> headers = const {},
    required Set<int> accept,
  }) async {
    final injected = _injectedTransport;
    if (injected == null) {
      final state = request.syncRoutedState(_base);
      final clientKey =
          '${_base.toString()}\u0000$user\u0000${state.routed}\u0000${state.insecure}';
      final WebDavClientBridge client;
      if (_rustClient != null && _rustClientKey == clientKey) {
        client = _rustClient!;
      } else {
        client = WebDavClientBridge.create(
          hub: request.rustHub,
          baseUri: _base.toString(),
          user: user,
          password: password,
          routed: state.routed,
          insecure: state.insecure,
        );
        _rustClient = client;
        _rustClientKey = clientKey;
      }
      try {
        final reply = await client.execute(
          method: method,
          path: path,
          body: body == null
              ? null
              : (body is Uint8List ? body : Uint8List.fromList(body)),
        );
        return HttpResponse<Uint8List>(
          statusCode: reply.status,
          headers: HttpHeadersMap(),
          data: reply.body,
        );
      } catch (error) {
        final text = error.toString();
        final match = _statusCodePattern.firstMatch(text);
        final statusCode = match == null ? null : int.tryParse(match.group(1)!);
        throw DAVException(
          method: method,
          path: path,
          statusCode: statusCode,
          reasonPhrase: text,
        );
      }
    }
    final origin = resolve(path, collection: collection);
    var uri = origin;
    var retriedAuth = false;
    final payload = body == null
        ? null
        : (body is Uint8List ? body : Uint8List.fromList(body));
    for (var redirects = 0; ; redirects++) {
      final response = await injected.send(
        HttpRequestOptions(
          method: method,
          uri: uri,
          headers: {...headers, ..._authorization(method, uri, origin)},
          body: payload,
          timeout: _timeout,
          connectTimeout: _connectTimeout,
          followRedirects: false,
        ),
      );
      final status = response.statusCode;
      if (accept.contains(status)) {
        return response;
      }
      if (status == 401 && !retriedAuth && _adoptChallenge(response)) {
        retriedAuth = true;
        continue;
      }
      final location = _redirectTarget(response);
      if (location != null && redirects < _maxRedirects) {
        uri = uri.resolveUri(location);
        continue;
      }
      throw DAVException(
        method: method,
        path: path,
        statusCode: status,
        reasonPhrase: response.reasonPhrase,
      );
    }
  }

  Uri? _redirectTarget(HttpResponse<Uint8List> response) {
    const redirects = {301, 302, 303, 307, 308};
    if (!redirects.contains(response.statusCode)) {
      return null;
    }
    final location = response.headers.value('location');
    if (location == null || location.isEmpty) {
      return null;
    }
    return Uri.tryParse(location);
  }

  bool _adoptChallenge(HttpResponse<Uint8List> response) {
    final headerValues = response.headers['www-authenticate'];
    if (headerValues == null) {
      return false;
    }
    for (final header in headerValues) {
      final challenge = _DigestChallenge.parse(header);
      if (challenge != null) {
        _digest = challenge;
        _digestNonceCount = 0;
        return true;
      }
    }
    return false;
  }

  static bool _sameOrigin(Uri a, Uri b) {
    return a.scheme == b.scheme && a.host == b.host && _port(a) == _port(b);
  }

  static int _port(Uri uri) {
    if (uri.hasPort) return uri.port;
    return uri.scheme == 'https' ? 443 : 80;
  }

  Map<String, String> _authorization(String method, Uri uri, Uri origin) {
    if (!_sameOrigin(uri, origin)) {
      return const {};
    }
    if (user.isEmpty && password.isEmpty) {
      return const {};
    }
    final digest = _digest;
    if (digest == null) {
      final credentials = base64.encode(utf8.encode('$user:$password'));
      return {'authorization': 'Basic $credentials'};
    }
    return {
      'authorization': digest.authorize(
        user: user,
        password: password,
        method: method,
        uri: uri,
        nonceCount: ++_digestNonceCount,
      ),
    };
  }
}

class _DigestChallenge {
  const _DigestChallenge({
    required this.realm,
    required this.nonce,
    this.qop,
    this.opaque,
    this.algorithm,
  });

  final String realm;
  final String nonce;
  final String? qop;
  final String? opaque;
  final String? algorithm;

  static final _fieldPattern = RegExp(r'(\w+)\s*=\s*(?:"([^"]*)"|([^\s,]+))');

  static _DigestChallenge? parse(String? header) {
    if (header == null) return null;
    final start = header.toLowerCase().indexOf('digest');
    if (start == -1) return null;
    final values = <String, String>{};
    for (final match in _fieldPattern.allMatches(header.substring(start + 6))) {
      values[match.group(1)!.toLowerCase()] = match.group(2) ?? match.group(3)!;
    }
    final nonce = values['nonce'];
    if (nonce == null) return null;
    final algorithm = values['algorithm'];
    if (algorithm != null && algorithm.toUpperCase() != 'MD5') {
      return null;
    }
    return _DigestChallenge(
      realm: values['realm'] ?? '',
      nonce: nonce,
      qop: _pickQop(values['qop']),
      opaque: values['opaque'],
      algorithm: algorithm,
    );
  }

  static String? _pickQop(String? raw) {
    if (raw == null) return null;
    final options = raw.split(',').map((item) => item.trim().toLowerCase());
    return options.contains('auth') ? 'auth' : null;
  }

  String authorize({
    required String user,
    required String password,
    required String method,
    required Uri uri,
    required int nonceCount,
  }) {
    final path = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    final ha1 = '$user:$realm:$password'.toMd5();
    final ha2 = '$method:$path'.toMd5();
    final count = nonceCount.toRadixString(16).padLeft(8, '0');
    final cnonce = _cnonce();
    final response = qop == null
        ? '$ha1:$nonce:$ha2'.toMd5()
        : '$ha1:$nonce:$count:$cnonce:$qop:$ha2'.toMd5();
    final parts = [
      'username="$user"',
      'realm="$realm"',
      'nonce="$nonce"',
      'uri="$path"',
      'response="$response"',
      if (algorithm != null) 'algorithm=$algorithm',
      if (opaque != null) 'opaque="$opaque"',
      if (qop != null) 'qop=$qop',
      if (qop != null) 'nc=$count',
      if (qop != null) 'cnonce="$cnonce"',
    ];
    return 'Digest ${parts.join(', ')}';
  }

  static String _cnonce() {
    final random = Random.secure();
    final bytes = List<int>.generate(8, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}
