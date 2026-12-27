import 'package:fl_clash/core/process_endpoints.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EndpointLayoutMetrics', () {
    test('serializes and compares layout buckets with tolerances', () {
      const a = EndpointLayoutMetrics(
        maxCharsPerLine: 24,
        firstLineHeight: 16.0,
        lineAdvance: 16.0,
        bubbleVerticalChrome: 10.0,
        itemGap: 6.0,
        bodyHeight: 300.0,
      );
      const b = EndpointLayoutMetrics(
        maxCharsPerLine: 24,
        firstLineHeight: 16.05,
        lineAdvance: 16.0,
        bubbleVerticalChrome: 10.0,
        itemGap: 6.0,
        bodyHeight: 300.3,
      );
      const c = EndpointLayoutMetrics(
        maxCharsPerLine: 23,
        firstLineHeight: 16.0,
        lineAdvance: 16.0,
        bubbleVerticalChrome: 10.0,
        itemGap: 6.0,
        bodyHeight: 300.0,
      );

      expect(a.matchesBucket(b), isTrue);
      expect(a.matchesBucket(c), isFalse);
      expect(a.toJson(), {
        'maxCharsPerLine': 24,
        'firstLineHeight': 16.0,
        'lineAdvance': 16.0,
        'bubbleVerticalChrome': 10.0,
        'itemGap': 6.0,
        'bodyHeight': 300.0,
      });
    });
  });

  group('ProcessEndpointsRequest', () {
    test('omits empty optional fields and encodes sort wireValue', () {
      const layout = EndpointLayoutMetrics(
        maxCharsPerLine: 20,
        firstLineHeight: 16,
        lineAdvance: 16,
        bubbleVerticalChrome: 10,
        itemGap: 6,
        bodyHeight: 200,
      );
      final minimal = const ProcessEndpointsRequest(
        key: 'com.example.app',
        layout: layout,
      ).toJson();
      expect(minimal.containsKey('matchType'), isFalse);
      expect(minimal.containsKey('isWindows'), isFalse);
      expect(minimal.containsKey('query'), isFalse);
      expect(minimal.containsKey('sinceRev'), isFalse);
      expect(minimal['sort'], 'countDesc');
      expect(minimal['page'], 1);

      final full = const ProcessEndpointsRequest(
        key: 'msedge.exe',
        matchType: 'processName',
        isWindows: true,
        query: 'github',
        sort: EndpointSortOrder.recentDesc,
        page: 3,
        sinceRev: 42,
        layout: layout,
      ).toJson();
      expect(full['matchType'], 'processName');
      expect(full['isWindows'], isTrue);
      expect(full['query'], 'github');
      expect(full['sort'], 'recentDesc');
      expect(full['page'], 3);
      expect(full['sinceRev'], 42);
    });
  });

  group('ProcessEndpointsSnapshot', () {
    test('parses response, clamps page, and falls back empty lines', () {
      final snapshot = ProcessEndpointsSnapshot.fromJson({
        'rev': 99,
        'page': 12,
        'totalPages': 5,
        'ipTotal': 1,
        'domainTotal': 1,
        'hasAnyData': true,
        'ipLimitReached': true,
        'domainLimitReached': false,
        'ips': [
          {
            'value': '1.1.1.1',
            'count': 7,
            'lastSeenMillis': 1000,
          },
        ],
        'domains': [
          {
            'value': 'long.example.com',
            'count': 999,
            'lastSeenMillis': 2000,
            'lines': ['long.examp', 'le.com'],
            'suffixOnNewLine': true,
          },
        ],
      });

      expect(snapshot.rev, 99);
      expect(snapshot.page, 5);
      expect(snapshot.totalPages, 5);
      expect(snapshot.hasAnyData, isTrue);
      expect(snapshot.ipLimitReached, isTrue);
      expect(snapshot.domainLimitReached, isFalse);
      expect(snapshot.ips.single.lines, ['1.1.1.1']);
      expect(snapshot.ips.single.countSuffix, 'X7');
      expect(snapshot.domains.single.lines, ['long.examp', 'le.com']);
      expect(snapshot.domains.single.suffixOnNewLine, isTrue);
      expect(snapshot.domains.single.countSuffix, 'X999');
    });

    test('parses unchanged snapshot safely', () {
      final snapshot = ProcessEndpointsSnapshot.fromJson({
        'rev': 12,
        'unchanged': true,
      });
      expect(snapshot.rev, 12);
      expect(snapshot.unchanged, isTrue);
      expect(snapshot.page, 1);
      expect(snapshot.totalPages, 1);
      expect(snapshot.ips, isEmpty);
      expect(snapshot.domains, isEmpty);
    });
  });

  group('ResetProcessEndpointsRequest', () {
    test('encodes all and single-target requests', () {
      expect(
        const ResetProcessEndpointsRequest.all().toJson(),
        {'all': true},
      );
      expect(
        const ResetProcessEndpointsRequest(
          key: 'msedge.exe',
          matchType: 'processName',
          isWindows: true,
        ).toJson(),
        {
          'key': 'msedge.exe',
          'matchType': 'processName',
          'isWindows': true,
        },
      );
    });
  });
}
