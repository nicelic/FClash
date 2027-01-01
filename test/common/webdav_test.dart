import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/webdav.dart';
import 'package:flutter_test/flutter_test.dart';

class _ScriptedTransport implements HttpTransport {
  _ScriptedTransport(this._responses);

  final HttpResponse<Uint8List> Function(HttpRequestOptions options) _responses;
  final List<HttpRequestOptions> requests = [];

  @override
  Future<HttpResponse<Uint8List>> send(HttpRequestOptions options) async {
    requests.add(options);
    return _responses(options);
  }
}

HttpResponse<Uint8List> _reply(
  String body,
  int statusCode, {
  Map<String, List<String>> headers = const {},
}) {
  return HttpResponse<Uint8List>(
    statusCode: statusCode,
    headers: HttpHeadersMap(headers),
    data: Uint8List.fromList(utf8.encode(body)),
  );
}

void main() {
  test(
    'redirect to a different origin drops the Authorization header',
    () async {
      var call = 0;
      final adapter = _ScriptedTransport((options) {
        call++;
        if (call == 1) {
          return _reply(
            '',
            302,
            headers: const {
              'location': ['http://other.example/target'],
            },
          );
        }
        return _reply('', 204);
      });
      final transport = DAVTransport(
        uri: 'http://origin.example/base',
        user: 'user',
        password: 'pass',
        transport: adapter,
      );

      await transport.options('probe');

      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[0].headers, contains('authorization'));
      expect(adapter.requests[1].uri.host, 'other.example');
      expect(adapter.requests[1].headers, isNot(contains('authorization')));
    },
  );

  test(
    'redirect within the same origin keeps the Authorization header',
    () async {
      var call = 0;
      final adapter = _ScriptedTransport((options) {
        call++;
        if (call == 1) {
          return _reply(
            '',
            302,
            headers: const {
              'location': ['http://origin.example/base/moved'],
            },
          );
        }
        return _reply('', 204);
      });
      final transport = DAVTransport(
        uri: 'http://origin.example/base',
        user: 'user',
        password: 'pass',
        transport: adapter,
      );

      await transport.options('probe');

      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[1].headers, contains('authorization'));
    },
  );

  test(
    'a Digest challenge is found even behind a Basic www-authenticate line',
    () async {
      var call = 0;
      final adapter = _ScriptedTransport((options) {
        call++;
        if (call == 1) {
          return _reply(
            '',
            401,
            headers: const {
              'www-authenticate': [
                'Basic realm="x"',
                'Digest realm="y", nonce="abc123", qop="auth", opaque="op1"',
              ],
            },
          );
        }
        return _reply('', 204);
      });
      final transport = DAVTransport(
        uri: 'http://origin.example/base',
        user: 'user',
        password: 'pass',
        transport: adapter,
      );

      await transport.options('probe');

      expect(adapter.requests, hasLength(2));
      final retryAuth = adapter.requests[1].headers['authorization']!;
      expect(retryAuth, startsWith('Digest '));
      expect(retryAuth, contains('realm="y"'));
    },
  );
}
