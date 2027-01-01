import 'package:fl_clash/common/http_types.dart';
import 'package:fl_clash/common/print.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compactError compacts HttpClientException to kind and status', () {
    const error = HttpClientException(
      kind: HttpErrorKind.badResponse,
      statusCode: 403,
    );
    expect(compactError(error), 'HttpClientException(badResponse, HTTP 403)');
  });

  test('compactError omits the status code when missing', () {
    const error = HttpClientException(kind: HttpErrorKind.connection);
    expect(compactError(error), 'HttpClientException(connection)');
  });

  test('compactError keeps other exception messages', () {
    expect(compactError(StateError('boom')), contains('boom'));
  });
}
