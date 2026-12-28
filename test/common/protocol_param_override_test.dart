import 'package:fl_clash/common/protocol_param_override.dart';
import 'package:fl_clash/common/proxy_chain.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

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
            'initial-stream-receive-window': '32',
            'max-stream-receive-window': '16',
          },
        );
        expect(
          inverted.fieldErrors['initial-stream-receive-window'],
          ProtocolParamInputError.initialExceedsMax,
        );
      },
    );
  });

  group('applyNodeOverridesToConfig', () {
    test(
      'applies protocol overrides in memory without mutating source and feeds chains',
      () {
        final source = <String, dynamic>{
          'proxies': [
            {
              'name': 'hy1-node',
              'type': 'hysteria',
              'server': 'hy1.example.com',
              'port': 443,
              'up': '10 Mbps',
              'up_speed': 10,
              'recv_window_conn': 100,
            },
            {
              'name': 'hy2-node',
              'type': 'hysteria2',
              'server': 'hy2.example.com',
              'port': 443,
            },
            {
              'name': 'sq-node',
              'type': 'shadowquic',
              'server': 'sq.example.com',
              'port': 10443,
            },
            {
              'name': '__fc_chain__1_0_0_skip',
              'type': 'hysteria2',
              'server': 'skip.example.com',
              'port': 443,
            },
          ],
          'proxy-providers': {
            'inline-p': {
              'type': 'inline',
              'payload': [
                {
                  'name': 'inline-hy2',
                  'type': 'hysteria2',
                  'server': 'i.example.com',
                  'port': 443,
                  'down': '5 Mbps',
                },
              ],
            },
          },
        };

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
          ).copyWith(values: {'down': '12.5'}),
          ProtocolParamOverride.defaultFor(
            id: 3,
            profileId: 1,
            protocol: ProtocolParamType.shadowquic,
          ).copyWith(values: {'cwnd': '64', 'keep-alive-interval': '10000'}),
        ];

        final applied = applyNodeOverridesToConfig(
          source,
          protocolOverrides: rules,
        );
        expect(applied.matched, 4);
        expect(applied.modified, 4);

        final origHy1 = (source['proxies'] as List)[0] as Map<String, dynamic>;
        expect(origHy1['up'], '10 Mbps');
        expect(origHy1['up_speed'], 10);
        expect(origHy1['recv_window_conn'], 100);
        expect(origHy1.containsKey('fast-open'), isFalse);

        final proxies = applied.config['proxies'] as List<dynamic>;
        final hy1 = proxies[0] as Map<String, dynamic>;
        expect(hy1['up'], '320 Mbps');
        expect(hy1['up_speed'], 320);
        expect(hy1['recv_window_conn'], 8388608);
        expect(hy1['fast-open'], isTrue);

        final sq = proxies[2] as Map<String, dynamic>;
        expect(sq['cwnd'], 64);
        expect(sq['keep-alive-interval'], 10000);
        expect(sq['zero-rtt'], isTrue);
        expect(sq['disable-mtu-discovery'], isFalse);

        final derivedSkipped = proxies[3] as Map<String, dynamic>;
        expect(derivedSkipped.containsKey('down'), isFalse);

        final inlineHy2 =
            (((applied.config['proxy-providers'] as Map)['inline-p']
                        as Map)['payload']
                    as List)
                .first as Map<String, dynamic>;
        expect(inlineHy2['down'], '100 Mbps');

        final chained = applyProxyChainsToConfig(
          {...applied.config, 'proxy-groups': <Map<String, dynamic>>[]},
          const [
            ProxyChain(
              id: 7,
              profileId: 1,
              name: 'c1',
              relayNodes: ['hy2-node'],
              landingNodes: ['sq-node'],
            ),
          ],
        );
        final derived = (chained['proxies'] as List).last as Map<String, dynamic>;
        expect(derived['dialer-proxy'], 'hy2-node');
        expect(derived['cwnd'], 64);
      },
    );

    test(
      'applies outbound udp, udp-over-tcp, and shallow-merged smux per protocol set',
      () {
        final source = <String, dynamic>{
          'proxies': [
            {
              'name': 'ss-node',
              'type': 'ss',
              'server': 'ss.example.com',
              'port': 8388,
              'udp': false,
              'smux': {'protocol': 'yamux', 'padding': true},
            },
            {
              'name': 'vmess-node',
              'type': 'vmess',
              'server': 'vm.example.com',
              'port': 443,
            },
            {
              'name': 'sudoku-node',
              'type': 'sudoku',
              'server': 'sd.example.com',
              'port': 443,
            },
            {
              'name': 'direct-node',
              'type': 'direct',
            },
          ],
        };

        const override = OutboundOverride(
          udp: true,
          udpOverTcp: true,
          smux: SmuxOverride(
            enabled: true,
            protocol: 'h2mux',
            maxConnections: 4,
            minStreams: 0,
            maxStreams: 8,
            statistic: true,
            onlyTcp: false,
          ),
        );

        final counts = countOutboundOverrideTargets(source);
        expect(counts, (udp: 2, udpOverTcp: 1, smux: 3));

        final applied = applyNodeOverridesToConfig(
          source,
          outboundOverride: override,
        );
        expect(applied.matched, 3);
        expect(applied.modified, 3);

        final proxies = applied.config['proxies'] as List<dynamic>;
        final ss = proxies[0] as Map<String, dynamic>;
        expect(ss['udp'], isTrue);
        expect(ss['udp-over-tcp'], isTrue);
        expect(ss['smux'], {
          'enabled': true,
          'protocol': 'h2mux',
          'padding': true,
          'max-connections': 4,
          'max-streams': 8,
          'statistic': true,
          'only-tcp': false,
        });

        final vmess = proxies[1] as Map<String, dynamic>;
        expect(vmess['udp'], isTrue);
        expect(vmess.containsKey('udp-over-tcp'), isFalse);
        expect(vmess['smux'], {
          'enabled': true,
          'protocol': 'h2mux',
          'max-connections': 4,
          'max-streams': 8,
          'statistic': true,
          'only-tcp': false,
        });

        final sudoku = proxies[2] as Map<String, dynamic>;
        expect(sudoku.containsKey('udp'), isFalse);
        expect(sudoku.containsKey('udp-over-tcp'), isFalse);
        expect((sudoku['smux'] as Map)['enabled'], isTrue);

        final direct = proxies[3] as Map<String, dynamic>;
        expect(direct.containsKey('udp'), isFalse);
        expect(direct.containsKey('smux'), isFalse);

        final reverted = applyNodeOverridesToConfig(source);
        final origSs = (reverted.config['proxies'] as List).first as Map;
        expect(origSs['udp'], isFalse);
        expect(origSs.containsKey('udp-over-tcp'), isFalse);
        expect(origSs['smux'], {'protocol': 'yamux', 'padding': true});
      },
    );

    test(
      'supports blank smux protocol, false booleans, and override-expr injection',
      () {
        final hy1OnlyConn = ProtocolParamOverride.defaultFor(
          id: 1,
          profileId: 1,
          protocol: ProtocolParamType.hysteria,
        ).copyWith(values: {'up': '10', 'recv-window-conn': '8'});
        expect(hasHysteriaSingleStreamWindow(hy1OnlyConn), isTrue);

        final normalized = normalizeOutboundOverride(
          const OutboundOverride(
            udp: false,
            udpOverTcp: false,
            smux: SmuxOverride(
              enabled: true,
              protocol: 'invalid',
              maxConnections: 0,
              minStreams: -2,
              maxStreams: 4,
              statistic: false,
              onlyTcp: true,
            ),
          ),
        );
        expect(normalized.smux.protocol, isNull);
        expect(normalized.smux.maxConnections, isNull);
        expect(normalized.smux.minStreams, isNull);
        expect(normalized.smux.maxStreams, 4);

        final smuxMap = buildSmuxOverrideMap(normalized.smux);
        expect(smuxMap, {
          'enabled': true,
          'max-streams': 4,
          'statistic': false,
          'only-tcp': true,
        });

        final exprs = buildAllNodeOverrideExprs(
          protocolOverrides: [hy1OnlyConn],
          outboundOverride: normalized,
        );
        expect(
          exprs,
          contains(
            '(select(((.type // "") | tostring | downcase) == "hysteria") | .["up"]) = "80 Mbps"',
          ),
        );
        expect(exprs.any((e) => e.contains('.["udp"]) = false')), isTrue);
        expect(
          exprs.any((e) => e.contains('.["udp-over-tcp"]) = false')),
          isTrue,
        );
        expect(exprs.any((e) => e.contains('.smux.enabled) = true')), isTrue);
        expect(exprs.any((e) => e.contains('.smux.only-tcp) = true')), isTrue);
        expect(exprs.any((e) => e.contains('.smux.protocol')), isFalse);

        final providers = applyNodeOverridesToProvidersMap(
          {
            'single': {
              'type': 'http',
              'Override': {'override_expr': '.name = "kept"'},
            },
            'multi': {
              'type': 'file',
              'override': {
                'override-expr': ['.name = "x"', null],
              },
            },
          },
          protocolOverrides: [hy1OnlyConn],
          outboundOverride: normalized,
        );
        final singleExprs =
            ((providers['single'] as Map)['override'] as Map)['override-expr']
                as List<String>;
        expect(singleExprs.first, '.name = "kept"');
        expect(singleExprs.length, 1 + exprs.length);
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
  });
}
