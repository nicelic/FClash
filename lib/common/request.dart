import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rust_api/rust_api.dart';

class Request {
  Request({HttpTransport? transport}) : _injectedTransport = transport;

  final HttpTransport? _injectedTransport;
  @visibleForTesting
  HttpTransport? testTransport;
  RustHttpTransport? _rustTransport;
  String? userAgent;
  String? _lastProxySignature;
  String? _lastUserAgent;
  ProviderReader? _read;

  void attach(ProviderReader read) {
    _read = read;
  }

  HttpTransport? get injectedTransport => testTransport ?? _injectedTransport;

  HttpTransport get transport => injectedTransport ?? _ensureRustTransport();

  HttpHubBridge get rustHub => _ensureRustTransport().hub;

  RustHttpTransport _ensureRustTransport() {
    return _rustTransport ??= RustHttpTransport();
  }

  ({bool routed, bool insecure, String ua}) syncRoutedState(Uri uri) {
    final read = _read;
    final ua = globalState.ua;
    if (injectedTransport != null) {
      return (routed: false, insecure: false, ua: ua);
    }
    final rust = _ensureRustTransport();
    if (_lastUserAgent != ua) {
      _lastUserAgent = ua;
      rust.setUserAgent(ua);
    }
    if (read == null || uri.host == localhost) {
      return (routed: false, insecure: false, ua: ua);
    }
    final isStart = read(isStartProvider);
    final suspend = read(suspendProvider);
    final checkCertificate = read(
      appSettingProvider.select((state) => state.checkCertificate),
    );
    if (!isStart || suspend) {
      if (_lastProxySignature != '') {
        _lastProxySignature = '';
        rust.updateProxy(null);
      }
      return (routed: false, insecure: !checkCertificate, ua: ua);
    }
    final mixedPort = read(
      patchClashConfigProvider.select((state) => state.mixedPort),
    );
    final auth = read(
      networkSettingProvider.select((state) => state.authentication),
    );
    String? username;
    String? password;
    if (auth.credentials.isNotEmpty) {
      final raw = auth.credentials.first;
      final sep = raw.indexOf(':');
      if (sep >= 0) {
        username = raw.substring(0, sep);
        password = raw.substring(sep + 1);
      } else {
        username = raw;
      }
    }
    final signature = '$mixedPort|${username ?? ''}|${password ?? ''}';
    if (_lastProxySignature != signature) {
      _lastProxySignature = signature;
      rust.updateProxy({
        'url': 'http://localhost:$mixedPort',
        if (username != null) 'username': username,
        if (password != null) 'password': password,
      });
    }
    return (routed: true, insecure: !checkCertificate, ua: ua);
  }

  Future<HttpResponse<Uint8List>> _downloadBytes(String url) async {
    final target = downloadTarget(url);
    final state = syncRoutedState(target.uri);
    final cancelSignal = CancelSignal();
    final response = await transport
        .send(
          HttpRequestOptions(
            method: 'GET',
            uri: target.uri,
            headers: {
              for (final entry in target.headers.entries)
                entry.key: entry.value.toString(),
              if (state.ua.isNotEmpty) HttpHeaders.userAgentHeader: state.ua,
            },
            timeout: downloadTimeoutDuration,
            routed: state.routed,
            insecure: state.insecure,
            cancelSignal: cancelSignal,
          ),
        )
        .timeout(
          downloadTimeoutDuration,
          onTimeout: () {
            cancelSignal.cancel('timeout');
            throw const HttpClientException(kind: HttpErrorKind.timeout);
          },
        );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpClientException(
        kind: HttpErrorKind.badResponse,
        statusCode: response.statusCode,
        message: response.reasonPhrase,
      );
    }
    return response;
  }

  Future<HttpResponse<Uint8List>> getFileResponseForUrl(String url) async {
    try {
      return await _downloadBytes(url);
    } catch (e) {
      commonPrint.log(
        'getFileResponseForUrl error ${compactError(e)}',
        logLevel: LogLevel.warning,
      );
      rethrow;
    }
  }

  Future<HttpResponse<String>> getTextResponseForUrl(String url) async {
    try {
      final response = await _downloadBytes(url);
      final bytes = response.data ?? Uint8List(0);
      return HttpResponse<String>(
        statusCode: response.statusCode,
        headers: response.headers,
        data: utf8.decode(bytes, allowMalformed: true),
        reasonPhrase: response.reasonPhrase,
      );
    } catch (e) {
      commonPrint.log(
        'getTextResponseForUrl error ${compactError(e)}',
        logLevel: LogLevel.warning,
      );
      rethrow;
    }
  }

  /// Null when this build is current; throws when GitHub cannot be asked.
  Future<Map<String, dynamic>?> checkForUpdate() async {
    final release = await latestRelease();
    final remoteVersion = release['tag_name'] as String;
    final version = globalState.packageInfo.version;
    final hasUpdate =
        compareVersions(remoteVersion.replaceAll('v', ''), version) > 0;
    return hasUpdate ? release : null;
  }

  /// The release page redirect still answers once the hourly API quota is spent.
  @visibleForTesting
  Future<Map<String, dynamic>> latestRelease() async {
    final injected = _injectedTransport;
    if (injected == null) {
      try {
        final raw = await _ensureRustTransport().hub
            .fetchLatestGithubReleaseJson(repository: repository);
        return Map<String, dynamic>.from(json.decode(raw) as Map);
      } catch (error) {
        if (error.toString().contains('invalid_release_redirect')) {
          throw FormatException(
            'No release tag in the redirect',
            error.toString(),
          );
        }
        throw HttpClientException.fromRustError(error);
      }
    }
    try {
      final response = await injected.send(
        HttpRequestOptions(
          method: 'GET',
          uri: Uri.parse(
            'https://api.github.com/repos/$repository/releases/latest',
          ),
          headers: const {HttpHeaders.userAgentHeader: browserUa},
        ),
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final text = utf8.decode(response.data ?? Uint8List(0));
        return Map<String, dynamic>.from(json.decode(text) as Map);
      }
      commonPrint.log(
        'latest release API failed: HTTP ${response.statusCode}',
        logLevel: LogLevel.warning,
      );
    } on HttpClientException catch (error) {
      commonPrint.log(
        'latest release API failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
    final response = await injected.send(
      HttpRequestOptions(
        method: 'GET',
        uri: Uri.parse('https://github.com/$repository/releases/latest'),
        headers: const {HttpHeaders.userAgentHeader: browserUa},
        followRedirects: false,
      ),
    );
    if (response.statusCode >= 400) {
      throw HttpClientException(
        kind: HttpErrorKind.badResponse,
        statusCode: response.statusCode,
        message: response.reasonPhrase,
      );
    }
    final location = response.headers.value(HttpHeaders.locationHeader);
    final segments = Uri.tryParse(location ?? '')?.pathSegments ?? const [];
    final tagIndex = segments.indexOf('tag') + 1;
    if (tagIndex == 0 || tagIndex >= segments.length) {
      throw FormatException('No release tag in the redirect', location);
    }
    return {'tag_name': segments[tagIndex]};
  }
}

final request = Request();

/// Some subscription servers send a gzip or zlib body without saying so in
/// Content-Encoding, which is the only signal dart:io decompresses on.
Uint8List decompressUnlabeled(Uint8List bytes) {
  return RustUtilsFfi.instance.decompressUnlabeled(bytes) ?? bytes;
}

@visibleForTesting
({Uri uri, Map<String, Object> headers}) downloadTarget(String url) {
  final normalized = (url.webUri ?? Uri.parse(url)).toString();
  final raw = downloadTargetJsonSync(rawUrl: normalized);
  final decoded = json.decode(raw) as Map<String, dynamic>;
  final headersRaw = decoded['headers'];
  final headers = <String, Object>{};
  if (headersRaw is Map) {
    for (final entry in headersRaw.entries) {
      headers[entry.key.toString()] = entry.value.toString();
    }
  }
  return (uri: Uri.parse(decoded['url'] as String), headers: headers);
}

String? getFileNameForDisposition(String? disposition) {
  if (disposition == null) {
    return null;
  }
  return parseContentDispositionFilenameSync(disposition: disposition);
}
