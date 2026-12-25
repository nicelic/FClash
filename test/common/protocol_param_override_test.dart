import 'package:fl_clash/common/protocol_param_override.dart';
import 'package:fl_clash/common/proxy_chain.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('validateProtocolParamInputs and conversions', () {
    test('converts integer and rounded decimal MB/s to integer Mbps', () {
      final result = validateProtocolParamInputs(ProtocolParamType.hysteria2, {
        'up': '40',
        'down': '12.55',
      });
      expect(result.fieldErrors, isEmpty);
      expect(result.normalizedValues, {'up': '40', 'down': '12.6'});

      final entries = buildProtocolYamlEntries(
        ProtocolParamOverride(
          id: 1,
          profileId: 10,
          protocol: ProtocolParamType.hysteria2,
          values: result.normalizedValues,
        ),
      );
      expect(entries['up'], '320 Mbps');
      expect(entries['down'], '101 Mbps');
    });

    test('treats 0 and blank as unset for rate, streams, and cwnd', () {
      final sq = validateProtocolParamInputs(ProtocolParamType.shadowquic, {
        'up': '0',
        'down': '0.04',
        'max-open-streams': '0',
        'cwnd': '0',
        'recv-window-conn': '0',
        'keep-alive-interval': '0',
      });
      expect(sq.fieldErrors, isEmpty);
      expect(sq.normalizedValues, {
        'recv-window-conn': '0',
        'keep-alive-interval': '0',
      });
    });

    test(
      'rejects units, negatives, decimals on ints, and inverted windows',
      () {
        final bad = validateProtocolParamInputs(ProtocolParamType.shadowquic, {
          'up': '40MB',
          'down': '-5',
          'max-open-streams': '12.5',
          'keep-alive-interval': '10000ms',
          'recv-window': '8MB',
        });
        expect(bad.fieldErrors['up'], ProtocolParamInputError.invalidNumber);
        expect(
          bad.fieldErrors['down'],
          ProtocolParamInputError.negativeNotAllowed,
        );
        expect(
          bad.fieldErrors['max-open-streams'],
          ProtocolParamInputError.integerOnly,
        );
        expect(
          bad.fieldErrors['keep-alive-interval'],
          ProtocolParamInputError.invalidNumber,
        );
        expect(
          bad.fieldErrors['recv-window'],
          ProtocolParamInputError.invalidNumber,
        );

        final inverted = validateProtocolParamInputs(
          ProtocolParamType.hysteria2,
          {
            'initial-stream-receive-window': '16',
            'max-stream-receive-window': '8',
          },
        );
        expect(
          inverted.fieldErrors['initial-stream-receive-window'],
          ProtocolParamInputError.initialExceedsMax,
        );
      },
    );

    test('converts MB windows using 1048576 bytes per MB', () {
      final result = validateProtocolParamInputs(ProtocolParamType.hysteria2, {
        'initial-stream-receive-window': '8',
        'max-stream-receive-window': '12.5',
        'initial-connection-receive-window': '20',
        'max-connection-receive-window': '20',
      });
      expect(result.fieldErrors, isEmpty);
      final entries = buildProtocolYamlEntries(
        ProtocolParamOverride(
          id: 1,
          profileId: 10,
          protocol: ProtocolParamType.hysteria2,
          values: result.normalizedValues,
        ),
      );
      expect(entries['initial-stream-receive-window'], '8388608');
      expect(entries['max-stream-receive-window'], '13107200');
      expect(entries['initial-connection-receive-window'], '20971520');
      expect(entries['max-connection-receive-window'], '20971520');
    });
  });

  group('patchYamlProtocolParams', () {
    test(
      'preserves comments, ignored nodes, inline comments, and flow maps',
      () {
        const source = '''
# header comment
proxies:
  # - name: commented-hy1
  #   type: hysteria
  #   up: 10 Mbps
  - name: hy1-node
    type: hysteria
    server: hy1.example.com
    port: 443
    up: "10 Mbps" # keep inline
    up-speed: 10
    # recv-window-conn: 123
  - {name: hy2-flow, type: hysteria2, server: hy2.example.com, port: 443}
  - name: sq-node
    type: shadowquic
    server: sq.example.com
    port: 10443
    username: u
    password: p # tail comment
  - name: vmess-node
    type: vmess
    server: vm.example.com
    port: 443
''';

        final rules = [
          ProtocolParamOverride.defaultFor(
            id: 1,
            profileId: 1,
            protocol: ProtocolParamType.hysteria,
          ).copyWith(values: {'up': '40', 'recv-window-conn': '12'}),
          ProtocolParamOverride.defaultFor(
            id: 2,
            profileId: 1,
            protocol: ProtocolParamType.hysteria2,
          ).copyWith(
            values: {'down': '12.5', 'initial-stream-receive-window': '8'},
          ),
          ProtocolParamOverride.defaultFor(
            id: 3,
            profileId: 1,
            protocol: ProtocolParamType.shadowquic,
          ).copyWith(values: {'keep-alive-interval': '10000', 'cwnd': '64'}),
        ];

        final patched = patchYamlProtocolParams(source, rules);
        expect(patched.matchedProxies, 3);
        expect(patched.modifiedProxies, 3);
        expect(patched.yaml, contains('# header comment'));
        expect(patched.yaml, contains('# - name: commented-hy1'));
        expect(patched.yaml, contains('#   up: 10 Mbps'));
        expect(patched.yaml, contains('up: 320 Mbps # keep inline'));
        expect(patched.yaml, contains('up-speed: 320'));
        expect(patched.yaml, contains('# recv-window-conn: 123'));
        expect(patched.yaml, contains('recv-window-conn: 12582912'));
        expect(patched.yaml, contains('fast-open: true'));
        expect(patched.yaml, contains('password: p # tail comment'));
        expect(
          patched.yaml,
          contains(
            '- {name: hy2-flow, type: hysteria2, server: hy2.example.com, '
            'port: 443, down: 100 Mbps, initial-stream-receive-window: 8388608}',
          ),
        );
        expect(patched.yaml, contains('keep-alive-interval: 10000'));
        expect(patched.yaml, contains('cwnd: 64'));
        expect(patched.yaml, contains('zero-rtt: true'));
        expect(patched.yaml, contains('disable-mtu-discovery: false'));

        final parsed = loadYaml(patched.yaml) as YamlMap;
        final proxies = parsed['proxies'] as YamlList;
        expect(proxies.length, 4);
        final vmess = proxies[3] as YamlMap;
        expect(vmess.containsKey('up'), isFalse);
        expect(vmess.containsKey('fast-open'), isFalse);
      },
    );

    test(
      'preserves CRLF and works with yaml merge anchor without mutating it',
      () {
        const source =
            'base: &base\r\n'
            '  type: shadowquic\r\n'
            'proxies:\r\n'
            '  - name: sq-anchor\r\n'
            '    <<: *base\r\n'
            '    server: a.example.com\r\n';
        final patched = patchYamlProtocolParams(source, [
          ProtocolParamOverride.defaultFor(
            id: 1,
            profileId: 1,
            protocol: ProtocolParamType.shadowquic,
          ).copyWith(values: {'up': '25'}),
        ]);
        expect(patched.matchedProxies, 1);
        expect(patched.modifiedProxies, 1);
        expect(patched.yaml, contains('\r\n'));
        expect(patched.yaml, isNot(contains('  type: shadowquic\r\n  up:')));
        expect(patched.yaml, contains('    up: 200 Mbps\r\n'));
      },
    );

    test(
      'patches empty scalar values and chain proxies inherit updated params',
      () {
        const source = '''
proxies:
  - name: relay-hy2
    type: hysteria2
    server: r.example.com
    port: 443
    up:
  - name: land-sq
    type: shadowquic
    server: l.example.com
    port: 10443
''';
        final patched = patchYamlProtocolParams(source, [
          ProtocolParamOverride.defaultFor(
            id: 1,
            profileId: 1,
            protocol: ProtocolParamType.hysteria2,
          ).copyWith(values: {'up': '20'}),
          ProtocolParamOverride.defaultFor(
            id: 2,
            profileId: 1,
            protocol: ProtocolParamType.shadowquic,
          ).copyWith(values: {'down': '50'}),
        ]);
        expect(patched.yaml, contains('up: 160 Mbps'));
        final parsed = loadYaml(patched.yaml) as YamlMap;
        final configMap = {
          'proxies': [
            for (final item in parsed['proxies'] as YamlList)
              Map<String, dynamic>.from(item as YamlMap),
          ],
          'proxy-groups': <Map<String, dynamic>>[],
        };
        final chained = applyProxyChainsToConfig(configMap, [
          const ProxyChain(
            id: 7,
            profileId: 1,
            name: 'c1',
            relayNodes: ['relay-hy2'],
            landingNodes: ['land-sq'],
          ),
        ]);
        final allProxies = chained['proxies'] as List;
        final derived = allProxies.last as Map<String, dynamic>;
        expect(derived['dialer-proxy'], 'relay-hy2');
        expect(derived['down'], '400 Mbps');
        expect(derived['zero-rtt'], isTrue);
        expect(derived['disable-mtu-discovery'], isFalse);
        final relay = allProxies.first as Map<String, dynamic>;
        expect(relay['up'], '160 Mbps');
      },
    );

    test(
      'handles multiline flow map trailing comma with comment and EOF empty scalar',
      () {
        const flowSource =
            'proxies:\n'
            '  - {\n'
            '      name: flow-comment,\n'
            '      type: hysteria2, # keep comma\n'
            '    }\n';
        final flowPatched = patchYamlProtocolParams(flowSource, [
          ProtocolParamOverride.defaultFor(
            id: 1,
            profileId: 1,
            protocol: ProtocolParamType.hysteria2,
          ).copyWith(values: {'up': '10'}),
        ]);
        expect(flowPatched.yaml, contains('type: hysteria2, # keep comma'));
        expect(flowPatched.yaml, isNot(contains(',,')));
        final parsedFlow = loadYaml(flowPatched.yaml) as YamlMap;
        final flowProxy = (parsedFlow['proxies'] as YamlList).first as YamlMap;
        expect(flowProxy['up'], '80 Mbps');

        const eofSource =
            'proxies:\n'
            '  - name: eof-hy1\n'
            '    type: hysteria\n'
            '    up:';
        final eofPatched = patchYamlProtocolParams(eofSource, [
          ProtocolParamOverride.defaultFor(
            id: 2,
            profileId: 1,
            protocol: ProtocolParamType.hysteria,
          ).copyWith(values: {'up': '40'}),
        ]);
        final parsedEof = loadYaml(eofPatched.yaml) as YamlMap;
        final eofProxy = (parsedEof['proxies'] as YamlList).first as YamlMap;
        expect(eofProxy['up'], '320 Mbps');
        expect(eofProxy['fast-open'], isTrue);
      },
    );

    test(
      'countProxiesByProtocol ignores derived chains and matches case-insensitively',
      () {
        final counts = countProxiesByProtocol({
          'proxies': [
            {'name': 'n1', 'type': 'Hysteria2'},
            {'name': 'n2', 'type': 'shadowquic'},
            {'name': '__fc_chain__1_0_0_n1 <- n2', 'type': 'hysteria2'},
            {'name': 'n3', 'type': 'vmess'},
          ],
        });
        expect(counts[ProtocolParamType.hysteria], 0);
        expect(counts[ProtocolParamType.hysteria2], 1);
        expect(counts[ProtocolParamType.shadowquic], 1);
      },
    );
  });
}
