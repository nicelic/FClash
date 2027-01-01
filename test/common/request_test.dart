import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/request.dart';
import 'package:flutter_test/flutter_test.dart';

class _StalledTransport implements HttpTransport {
  @override
  Future<HttpResponse<Uint8List>> send(HttpRequestOptions options) =>
      Completer<HttpResponse<Uint8List>>().future;
}

class _HostTransport implements HttpTransport {
  _HostTransport(this.byHost);

  final Map<String, HttpResponse<Uint8List> Function()> byHost;

  @override
  Future<HttpResponse<Uint8List>> send(HttpRequestOptions options) async {
    return byHost[options.uri.host]!();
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
  TestWidgetsFlutterBinding.ensureInitialized();

  test('getTextResponseForUrl propagates typed HttpClientException', () async {
    final client = Request(
      transport: _HostTransport({'127.0.0.1': () => _reply('', 400)}),
    );
    await expectLater(
      client.getTextResponseForUrl('http://127.0.0.1/anything'),
      throwsA(
        isA<HttpClientException>().having(
          (e) => e.kind,
          'kind',
          HttpErrorKind.badResponse,
        ),
      ),
    );
  });

  test('getFileResponseForUrl propagates typed HttpClientException', () async {
    final client = Request(
      transport: _HostTransport({'127.0.0.1': () => _reply('', 400)}),
    );
    await expectLater(
      client.getFileResponseForUrl('http://127.0.0.1/anything'),
      throwsA(
        isA<HttpClientException>().having(
          (e) => e.kind,
          'kind',
          HttpErrorKind.badResponse,
        ),
      ),
    );
  });

  group('latestRelease', () {
    Request requestAnswering(
      Map<String, HttpResponse<Uint8List> Function()> byHost,
    ) {
      return Request(transport: _HostTransport(byHost));
    }

    test('reads the release from the API', () async {
      final request = requestAnswering({
        'api.github.com': () => _reply(
          '{"tag_name":"v1.2.3","body":"notes"}',
          200,
          headers: const {
            'content-type': ['application/json'],
          },
        ),
      });

      expect(await request.latestRelease(), {
        'tag_name': 'v1.2.3',
        'body': 'notes',
      });
    });

    test(
      'falls back to the release page when the API is rate limited',
      () async {
        final request = requestAnswering({
          'api.github.com': () => _reply('{}', 403),
          'github.com': () => _reply(
            '',
            302,
            headers: const {
              HttpHeaders.locationHeader: [
                'https://github.com/owner/repo/releases/tag/v1.2.4',
              ],
            },
          ),
        });

        expect(await request.latestRelease(), {'tag_name': 'v1.2.4'});
      },
    );

    test('fails instead of answering when neither endpoint does', () async {
      final request = requestAnswering({
        'api.github.com': () => _reply('{}', 403),
        'github.com': () => _reply('', 503),
      });

      await expectLater(
        request.latestRelease(),
        throwsA(isA<HttpClientException>()),
      );
    });
  });

  group('downloadTarget', () {
    test('sends a URL without credentials unchanged', () {
      final target = downloadTarget('https://example.com/a.yaml?x=1');

      expect(target.uri.toString(), 'https://example.com/a.yaml?x=1');
      expect(target.headers, isEmpty);
    });

    test('moves decoded credentials into the Authorization header', () {
      for (final url in [
        'https://me@mail.com:p:w@dav.example.com/dav/a.yaml',
        'https://me%40mail.com:p%3Aw@dav.example.com/dav/a.yaml',
      ]) {
        final target = downloadTarget(url);

        expect(target.uri.toString(), 'https://dav.example.com/dav/a.yaml');
        expect(
          target.headers[HttpHeaders.authorizationHeader],
          'Basic ${base64.encode(utf8.encode('me@mail.com:p:w'))}',
        );
      }
    });
  });

  group('decompressUnlabeled', () {
    final yaml = utf8.encode('proxies: []\n');

    test('inflates a gzip or zlib body that arrived unlabeled', () {
      for (final codec in [gzip, zlib]) {
        final body = Uint8List.fromList(codec.encode(yaml));

        expect(decompressUnlabeled(body), yaml);
      }
    });

    test('leaves a plain body untouched', () {
      final body = Uint8List.fromList(yaml);

      expect(decompressUnlabeled(body), same(body));
    });

    test('keeps a body that only starts like gzip', () {
      final body = Uint8List.fromList([0x1f, 0x8b, 1, 2, 3]);

      expect(decompressUnlabeled(body), same(body));
    });
  });

  testWidgets('a stalled download fails at the shared download deadline', (
    tester,
  ) async {
    final pending = Request(
      transport: _StalledTransport(),
    ).getTextResponseForUrl('http://127.0.0.1/stalled');
    var settled = false;
    final outcome = expectLater(
      pending.whenComplete(() => settled = true),
      throwsA(
        isA<HttpClientException>().having(
          (e) => e.kind,
          'kind',
          HttpErrorKind.timeout,
        ),
      ),
    );

    await tester.pump(downloadTimeoutDuration - const Duration(seconds: 1));
    expect(settled, isFalse);
    await tester.pump(const Duration(seconds: 1));
    await outcome;
  });
}
