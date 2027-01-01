import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/webdav.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/l10n/l10n.dart';

enum _Kind {
  timeout,
  hostLookup,
  connection,
  tls,
  httpStatus,
  cancelled,
  unknown,
}

final class _Failure {
  final _Kind kind;
  final int? statusCode;
  final String? detail;

  const _Failure(this.kind, {this.detail}) : statusCode = null;

  const _Failure.httpStatus(int this.statusCode)
    : kind = _Kind.httpStatus,
      detail = null;
}

String? networkErrorMessage(Object error, AppLocalizations appLocalizations) {
  final failure = _failureOf(error);
  return failure == null ? null : _messageOf(failure, appLocalizations);
}

/// Bare socket and timeout exceptions are left alone: outside an HTTP request
/// they come from the local Core or Helper channel, where "check your network"
/// would send the user the wrong way.
_Failure? _failureOf(Object error) {
  return switch (error) {
    HttpClientException() => _fromHttp(error),
    DAVException(:final statusCode?) => _Failure.httpStatus(statusCode),
    DAVException() => const _Failure(_Kind.connection),
    CoreMethodException() => _fromCore(error),
    _ => null,
  };
}

_Failure _fromHttp(HttpClientException error) {
  return switch (error.kind) {
    HttpErrorKind.timeout => const _Failure(_Kind.timeout),
    HttpErrorKind.hostLookup => const _Failure(_Kind.hostLookup),
    HttpErrorKind.connection => const _Failure(_Kind.connection),
    HttpErrorKind.tls => const _Failure(_Kind.tls),
    HttpErrorKind.cancelled => const _Failure(_Kind.cancelled),
    HttpErrorKind.badResponse =>
      error.statusCode != null
          ? _Failure.httpStatus(error.statusCode!)
          : _Failure(_Kind.unknown, detail: error.message ?? error.detail),
    HttpErrorKind.unknown => _Failure(
      _Kind.unknown,
      detail: error.message ?? error.detail,
    ),
  };
}

_Failure? _fromCore(CoreMethodException error) {
  final details = error.details;
  final reason = details is Map ? details['reason'] : null;
  final statusCode = switch (details) {
    {'statusCode': final int code} => code,
    _ => int.tryParse(error.message.split(' ').first),
  };
  return switch (error.code) {
    'request_bad_response' when statusCode != null => _Failure.httpStatus(
      statusCode,
    ),
    'request_bad_response' || 'request_error' => _Failure(switch (reason) {
      'timeout' => _Kind.timeout,
      'dns' => _Kind.hostLookup,
      'tls' => _Kind.tls,
      'connection' => _Kind.connection,
      _ => _Kind.unknown,
    }, detail: error.message),
    _ => null,
  };
}

String _messageOf(_Failure failure, AppLocalizations appLocalizations) {
  return switch (failure.kind) {
    _Kind.timeout => appLocalizations.networkTimeoutError,
    _Kind.hostLookup => appLocalizations.networkHostLookupError,
    _Kind.connection => appLocalizations.networkConnectionError,
    _Kind.tls => appLocalizations.networkTlsError,
    _Kind.cancelled => appLocalizations.networkCancelledError,
    _Kind.httpStatus => _httpStatusMessage(
      failure.statusCode ?? 0,
      appLocalizations,
    ),
    _Kind.unknown => switch (failure.detail) {
      final detail? when detail.isNotEmpty =>
        appLocalizations.networkRequestFailed(detail),
      _ => appLocalizations.unknownNetworkError,
    },
  };
}

String _httpStatusMessage(int statusCode, AppLocalizations appLocalizations) {
  return switch (statusCode) {
    401 || 403 || 407 => appLocalizations.networkAccessDeniedError(statusCode),
    404 || 410 => appLocalizations.networkNotFoundError(statusCode),
    429 => appLocalizations.networkRateLimitedError,
    >= 500 && <= 599 => appLocalizations.networkServerError(statusCode),
    _ => appLocalizations.networkBadResponseError(statusCode),
  };
}
