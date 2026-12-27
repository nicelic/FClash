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

    test(
      'treats 0 and blank as unset for every numeric field and rejects sub-threshold decimals',
      () {
        final sq = validateProtocolParamInputs(ProtocolParamType.shadowquic, {
          'up': '0',
          'down': '0.0',
          'max-open-streams': '0',
          'cwnd': '0',
          'recv-window-conn': '0.00',
          'recv-window': '',
          'keep-alive-interval': '0',
        });
        expect(sq.fieldErrors, isEmpty);
        expect(sq.normalizedValues, isEmpty);

        final tiny = validateProtocolParamInputs(ProtocolParamType.hysteria2, {
          'up': '0.04',
          'initial-stream-receive-window': '0.049',
          'down': '0.05',
          'max-stream-receive-window': '0.05',
        });
        expect(
          tiny.fieldErrors['up'],
          ProtocolParamInputError.tooSmallRoundedToZero,
        );
        expect(
          tiny.fieldErrors['initial-stream-receive-window'],
          ProtocolParamInputError.tooSmallRoundedToZero,
        );
        expect(tiny.normalizedValues, {
          'down': '0.1',
          'max-stream-receive-window': '0.1',
        });

        final zeroPair = validateProtocolParamInputs(
          ProtocolParamType.hysteria2,
          {
            'initial-stream-receive-window': '16',
            'max-stream-receive-window': '0',
          },
        );
        expect(zeroPair.fieldErrors, isEmpty);
        expect(zeroPair.normalizedValues, {
          'initial-stream-receive-window': '16',
        });
      },
    );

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
      'countProxiesByProtocol ignores derived chains and counts inline providers',
      () {
        final counts = countProxiesByProtocol({
          'proxies': [
            {'name': 'n1', 'type': 'Hysteria2'},
            {'name': 'n2', 'type': 'shadowquic'},
            {'name': '__fc_chain__1_0_0_n1 <- n2', 'type': 'hysteria2'},
            {'name': 'n3', 'type': 'vmess'},
          ],
          'Proxy_Providers': {
            'inline-src': {
              'Type': 'INLINE',
              'Payload': [
                {'name': 'ih1', 'Type': 'hysteria'},
                {'name': '__fc_chain__2_0_0_x', 'type': 'hysteria'},
              ],
            },
            'remote-src': {'type': 'http', 'url': 'https://example.com/sub'},
          },
        });
        expect(counts[ProtocolParamType.hysteria], 1);
        expect(counts[ProtocolParamType.hysteria2], 1);
        expect(counts[ProtocolParamType.shadowquic], 1);
        expect(
          hasNonInlineProxyProviders({
            'Proxy_Providers': {
              'remote-src': {'Type': 'HTTP'},
            },
          }),
          isTrue,
        );
        expect(
          hasNonInlineProxyProviders({
            'proxy-providers': {
              'inline-src': {'type': 'inline'},
            },
          }),
          isFalse,
        );
      },
    );

    test(
      'handles snake_case keys, merge anchor speeds, scalar/node/list aliases, block scalars, and inline providers',
      () {
        const source = '''
defaults: &hy1_base
  type: hysteria
  up_speed: 5
  down_speed: 6
def_up: &def_up 10 Mbps
shared_node: &shared_sq
  name: shared-sq
  type: shadowquic
  server: s.example.com
  port: 443
proxies:
  - name: hy1-merged
    <<: *hy1_base
    server: h1.example.com
    port: 443
    up: *def_up
    recv_window_conn: 100
  - name: hy2-block
    type: hysteria2
    server: h2.example.com
    port: 443
    up: |
      20 Mbps
  - *shared_sq
proxy-providers:
  inline-p:
    type: inline
    payload:
      - name: inline-hy2
        type: hysteria2
        server: i.example.com
        port: 443
        down: 5 Mbps
''';
        final rules = [
          ProtocolParamOverride.defaultFor(
            id: 1,
            profileId: 1,
            protocol: ProtocolParamType.hysteria,
          ).copyWith(values: {'up': '40', 'recv-window-conn': '8'}),
          ProtocolParamOverride.defaultFor(
            id: 2,
            profileId: 1,
            protocol: ProtocolParamType.hysteria2,
          ).copyWith(values: {'up': '10', 'down': '20'}),
          ProtocolParamOverride.defaultFor(
            id: 3,
            profileId: 1,
            protocol: ProtocolParamType.shadowquic,
          ).copyWith(values: {'cwnd': '64'}),
        ];

        final patched = patchYamlProtocolParams(source, rules);
        expect(patched.matchedProxies, 4);
        expect(patched.modifiedProxies, 4);
        expect(patched.yaml, contains('  up_speed: 5\n'));
        expect(patched.yaml, contains('def_up: &def_up 10 Mbps\n'));
        expect(patched.yaml, contains('up: 320 Mbps\n'));
        expect(patched.yaml, contains('up-speed: 320\n'));
        expect(patched.yaml, contains('recv_window_conn: 8388608\n'));
        expect(patched.yaml, contains('fast-open: true\n'));
        expect(patched.yaml, isNot(contains('up: 10 Mbps')));

        final parsed = loadYaml(patched.yaml) as YamlMap;
        final proxies = parsed['proxies'] as YamlList;
        final hy1 = proxies[0] as YamlMap;
        expect(hy1['up'], '320 Mbps');
        expect(hy1['up-speed'], 320);
        expect(hy1['recv_window_conn'], 8388608);
        expect(hy1['fast-open'], isTrue);
        final hy2 = proxies[1] as YamlMap;
        expect(hy2['up'], '80 Mbps');
        expect(hy2['down'], '160 Mbps');
        final sq = proxies[2] as YamlMap;
        expect(sq['cwnd'], 64);
        expect(sq['zero-rtt'], isTrue);
        expect(sq['disable-mtu-discovery'], isFalse);
        expect((parsed['shared_node'] as YamlMap).containsKey('cwnd'), isFalse);

        final inlinePayload =
            ((parsed['proxy-providers'] as YamlMap)['inline-p']
                    as YamlMap)['payload']
                as YamlList;
        final inlineHy2 = inlinePayload.first as YamlMap;
        expect(inlineHy2['up'], '80 Mbps');
        expect(inlineHy2['down'], '160 Mbps');

        const listAliasSource = '''
all_nodes: &all_nodes
  - name: a-hy2
    type: hysteria2
    server: a.example.com
    port: 443
proxies: *all_nodes
''';
        final listPatched = patchYamlProtocolParams(listAliasSource, [
          ProtocolParamOverride.defaultFor(
            id: 4,
            profileId: 1,
            protocol: ProtocolParamType.hysteria2,
          ).copyWith(values: {'up': '10'}),
        ]);
        final listParsed = loadYaml(listPatched.yaml) as YamlMap;
        expect(
          ((listParsed['all_nodes'] as YamlList).first as YamlMap).containsKey(
            'up',
          ),
          isFalse,
        );
        expect(
          ((listParsed['proxies'] as YamlList).first as YamlMap)['up'],
          '80 Mbps',
        );

        const flowRootSource =
            '{all_nodes: &all [{name: f-hy2, type: hysteria2, server: f.example.com, port: 443}], proxies: *all}';
        final flowRootPatched = patchYamlProtocolParams(flowRootSource, [
          ProtocolParamOverride.defaultFor(
            id: 5,
            profileId: 1,
            protocol: ProtocolParamType.hysteria2,
          ).copyWith(values: {'up': '10'}),
        ]);
        final flowRootParsed = loadYaml(flowRootPatched.yaml) as YamlMap;
        expect(
          ((flowRootParsed['proxies'] as YamlList).first as YamlMap)['up'],
          '80 Mbps',
        );
      },
    );

    test(
      'buildProtocolOverrideExprs, applyProtocolParamOverridesToProviders, and single-window check',
      () {
        final hy1OnlyConn = ProtocolParamOverride.defaultFor(
          id: 1,
          profileId: 1,
          protocol: ProtocolParamType.hysteria,
        ).copyWith(values: {'up': '10', 'recv-window-conn': '8'});
        expect(hasHysteriaSingleStreamWindow(hy1OnlyConn), isTrue);
        expect(
          hasHysteriaSingleStreamWindow(
            hy1OnlyConn.copyWith(
              values: {'recv-window-conn': '8', 'recv-window': '16'},
            ),
          ),
          isFalse,
        );
        expect(
          hasHysteriaSingleStreamWindow(
            hy1OnlyConn.copyWith(values: {'recv-window-conn': '0'}),
          ),
          isFalse,
        );

        final exprs = buildProtocolOverrideExprs([hy1OnlyConn]);
        expect(
          exprs,
          contains(
            '(select(((.type // "") | tostring | downcase) == "hysteria") | .["up"]) = "80 Mbps"',
          ),
        );
        expect(
          exprs,
          contains(
            '(select(((.type // "") | tostring | downcase) == "hysteria" and has("up_speed")) | .["up_speed"]) = 80',
          ),
        );
        expect(
          exprs,
          contains(
            '(select(((.type // "") | tostring | downcase) == "hysteria") | .["fast-open"]) = true',
          ),
        );

        final updated = applyProtocolParamOverridesToProviders(
          {
            'proxy-providers': {
              'single': {
                'type': 'http',
                'Override': {'override_expr': '.udp = true'},
              },
              'multi': {
                'type': 'file',
                'override': {
                  'override-expr': ['.name = "x"', null],
                },
              },
            },
          },
          [hy1OnlyConn],
        );
        final providers = updated['proxy-providers'] as Map<String, dynamic>;
        final singleExprs =
            ((providers['single'] as Map)['override'] as Map)['override-expr']
                as List<String>;
        expect(singleExprs.first, '.udp = true');
        expect(singleExprs.length, 1 + exprs.length);
        final multiExprs =
            ((providers['multi'] as Map)['override'] as Map)['override-expr']
                as List<String>;
        expect(multiExprs.first, '.name = "x"');
        expect(multiExprs.length, 1 + exprs.length);
      },
    );
  });
}
