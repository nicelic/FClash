import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/process_endpoints.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/views/app_access_endpoints.dart';
import 'package:fl_clash/widgets/inherited.dart';
import 'package:fl_clash/widgets/page_activity.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      const ProcessEndpointsRequest(
        key: '',
        layout: EndpointLayoutMetrics(
          maxCharsPerLine: 20,
          firstLineHeight: 16,
          lineAdvance: 16,
          bubbleVerticalChrome: 10,
          itemGap: 6,
          bodyHeight: 200,
        ),
      ),
    );
    registerFallbackValue(const ResetProcessEndpointsRequest.all());
  });

  group('buildVisiblePageTokens', () {
    test('returns full list for up to 7 pages', () {
      expect(buildVisiblePageTokens(1, 5), [1, 2, 3, 4, 5]);
      expect(buildVisiblePageTokens(4, 7), [1, 2, 3, 4, 5, 6, 7]);
    });

    test('uses ellipses symmetrically for many pages', () {
      expect(buildVisiblePageTokens(1, 99), [1, 2, 3, 4, null, 99]);
      expect(buildVisiblePageTokens(3, 99), [1, 2, 3, 4, null, 99]);
      expect(buildVisiblePageTokens(50, 99), [1, null, 49, 50, 51, null, 99]);
      expect(buildVisiblePageTokens(97, 99), [1, null, 96, 97, 98, 99]);
      expect(buildVisiblePageTokens(99, 99), [1, null, 96, 97, 98, 99]);
    });
  });

  group('AppAccessEndpointsView', () {
    late _MockCoreHandlerInterface core;
    late List<ProcessEndpointsRequest> requests;
    late List<ResetProcessEndpointsRequest> resets;
    late List<String> clipboardWrites;
    late int rev;
    late bool ipLimitReached;
    late bool domainLimitReached;
    late int totalPages;
    late bool hasAnyData;

    setUp(() {
      core = _MockCoreHandlerInterface();
      requests = [];
      resets = [];
      clipboardWrites = [];
      rev = 1;
      ipLimitReached = false;
      domainLimitReached = false;
      totalPages = 10;
      hasAnyData = true;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<Object?, Object?>;
              clipboardWrites.add(args['text'] as String? ?? '');
            }
            return null;
          });

      when(() => core.getProcessEndpoints(any())).thenAnswer((
        invocation,
      ) async {
        final req =
            invocation.positionalArguments.single as ProcessEndpointsRequest;
        requests.add(req);
        if (req.sinceRev != 0 && req.sinceRev == rev) {
          return ProcessEndpointsSnapshot(rev: rev, unchanged: true);
        }
        final clamped = req.page.clamp(1, totalPages);
        return ProcessEndpointsSnapshot(
          rev: rev,
          page: clamped,
          totalPages: totalPages,
          ipTotal: hasAnyData ? 1 : 0,
          domainTotal: hasAnyData ? 1 : 0,
          hasAnyData: hasAnyData,
          ipLimitReached: ipLimitReached,
          domainLimitReached: domainLimitReached,
          ips: hasAnyData
              ? const [
                  ProcessEndpointItem(
                    value: '1.1.1.1',
                    count: 999,
                    lines: ['1.1.1.1'],
                  ),
                ]
              : const [],
          domains: hasAnyData
              ? const [
                  ProcessEndpointItem(
                    value: 'very-long-domain.example.com',
                    count: 42,
                    lines: ['very-long-domain', '.example.com'],
                    suffixOnNewLine: true,
                  ),
                ]
              : const [],
        );
      });

      when(() => core.resetProcessEndpoints(any())).thenAnswer((
        invocation,
      ) async {
        final req =
            invocation.positionalArguments.single
                as ResetProcessEndpointsRequest;
        resets.add(req);
        hasAnyData = false;
        ipLimitReached = false;
        domainLimitReached = false;
        rev++;
        return true;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    Future<void> pumpView(
      WidgetTester tester, {
      Size size = const Size(900, 640),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        TestApp(
          locale: const Locale('zh', 'CN'),
          withStatusManager: true,
          overrides: [
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          ],
          child: const AppAccessEndpointsView(
            targetKey: 'msedge.exe',
            displayName: 'msedge.exe',
            matchType: AppAccessMatchType.processName,
            isAndroid: false,
            isWindows: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets(
      'keeps search active on refresh and handles page input state machine',
      (tester) async {
        await pumpView(tester);
        final l10n = tester
            .element(find.byType(AppAccessEndpointsView))
            .appLocalizations;

        expect(requests, isNotEmpty);
        expect(
          find.textContaining('1.1.1.1X999', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('X42'), findsOneWidget);

        // Open inline search and trigger a refresh; search field must stay mounted.
        final searchField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == l10n.search,
        );
        await tester.tap(find.byGlyph(AppGlyphs.search));
        await tester.pump();
        await tester.enterText(searchField, 'example');
        await tester.pump(const Duration(milliseconds: 50));

        rev++;
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(searchField, findsOneWidget);
        expect(requests.last.query, 'example');

        // Enter page number and blur: jumps and keeps displaying the jumped page.
        final pageField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.hintText ==
                  l10n.accessControlEndpointsPageInputHint,
        );
        await tester.enterText(pageField, '5');
        await tester.pump();
        expect(requests.last.page, 1);

        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 50));
        expect(requests.any((r) => r.page == 5), isTrue);
        expect(tester.widget<TextField>(pageField).controller?.text, '5');

        // Clearing input while focused must NOT trigger a page jump.
        final countBeforeClear = requests.length;
        await tester.tap(pageField);
        await tester.pump();
        await tester.enterText(pageField, '');
        await tester.pump();
        expect(requests.length, countBeforeClear);

        // Clicking a page number button clears the page input box.
        await tester.enterText(pageField, '7');
        await tester.pump();
        await tester.tap(find.widgetWithText(InkWell, '1'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(requests.last.page, 1);
        expect(tester.widget<TextField>(pageField).controller?.text, isEmpty);

        // 1 -> 2 prefetches 3 into the 3-page window.
        await tester.tap(find.widgetWithText(InkWell, '2'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(requests.any((r) => r.page == 2), isTrue);
        await tester.tap(pageField);
        await tester.pump();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.widget<TextField>(pageField).controller?.text, isEmpty);

        // Exit search so the overflow sort menu is visible, then switch sort.
        await tester.tap(find.byGlyph(AppGlyphs.arrowBack));
        await tester.pumpAndSettle();
        expect(requests.last.query, isEmpty);
        await tester.tap(find.widgetWithText(InkWell, '2'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(requests.any((r) => r.page == 2 && r.query.isEmpty), isTrue);

        // Sort menu changes sort order and resets page back to 1.
        await tester.tap(find.byGlyph(AppGlyphs.more));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.accessControlEndpointsSortNameAsc));
        await tester.pumpAndSettle();
        expect(requests.last.sort, EndpointSortOrder.nameAsc);
        expect(requests.last.page, 1);
      },
    );

    testWidgets(
      'slides 3-page window forward/back and releases Rust session on dispose',
      (tester) async {
        await pumpView(tester);
        expect(requests.map((r) => r.page).toList(), [1]);

        await tester.tap(find.widgetWithText(InkWell, '2'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(requests.map((r) => r.page).toList(), [1, 2, 3]);

        await tester.tap(find.widgetWithText(InkWell, '3'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(requests.map((r) => r.page).toList(), [1, 2, 3, 4]);

        await tester.tap(find.widgetWithText(InkWell, '2'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(requests.map((r) => r.page).toList(), [1, 2, 3, 4, 1]);

        await tester.pumpWidget(const SizedBox.shrink());
        verify(() => core.releaseProcessEndpointsSession()).called(1);
      },
    );

    testWidgets(
      'supports 2s long-press copy popup with 3s auto-dismiss and triple-tap copy',
      (tester) async {
        await pumpView(tester);
        final l10n = tester
            .element(find.byType(AppAccessEndpointsView))
            .appLocalizations;

        final ipBubble = find.textContaining('1.1.1.1X999', findRichText: true);
        final gesture = await tester.startGesture(tester.getCenter(ipBubble));
        await tester.pump(const Duration(milliseconds: 1500));
        expect(find.text(l10n.accessControlEndpointsCopy), findsNothing);

        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text(l10n.accessControlEndpointsCopy), findsOneWidget);

        await gesture.up();
        await tester.pump(const Duration(seconds: 2));
        expect(find.text(l10n.accessControlEndpointsCopy), findsOneWidget);

        await tester.pump(const Duration(seconds: 2));
        expect(find.text(l10n.accessControlEndpointsCopy), findsNothing);

        // Triple-tap copies raw value without X999 suffix.
        await tester.tap(ipBubble);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(ipBubble);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(ipBubble);
        await tester.pump();
        expect(clipboardWrites, ['1.1.1.1']);

        // Triple-tap wrapped domain copies raw single-line domain without X42.
        final domainBubble = find.text('very-long-domain');
        await tester.tap(domainBubble);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(domainBubble);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(domainBubble);
        await tester.pump();
        expect(clipboardWrites, ['1.1.1.1', 'very-long-domain.example.com']);
      },
    );

    testWidgets(
      'shows limit warnings, clears current process data, and fits narrow window',
      (tester) async {
        ipLimitReached = true;
        domainLimitReached = true;
        await pumpView(tester, size: const Size(360, 480));
        final l10n = tester
            .element(find.byType(AppAccessEndpointsView))
            .appLocalizations;

        expect(find.text(l10n.accessControlEndpointsLimitBoth), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(l10n.accessControlEndpointsClearData));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.confirm));
        await tester.pumpAndSettle();

        expect(resets, hasLength(1));
        expect(resets.single.all, isFalse);
        expect(resets.single.key, 'msedge.exe');
        expect(resets.single.matchType, 'processName');
        expect(resets.single.isWindows, isTrue);
        expect(find.text(l10n.accessControlEndpointsLimitBoth), findsNothing);
      },
    );

    testWidgets(
      'stops polling on tab hide and covering route, reclaims only on tab '
      'hide, and keeps 1s while inactive',
      (tester) async {
        tester.view.physicalSize = const Size(900, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );

        Widget buildScoped({
          required bool isActive,
          required bool isRouteVisible,
        }) {
          return TestApp(
            locale: const Locale('zh', 'CN'),
            withStatusManager: true,
            overrides: [
              coreHandlerProvider.overrideWithValue(
                CoreController.scoped(core),
              ),
            ],
            homeBuilder: (child) => PageActivityScope(
              isActive: isActive,
              isRouteVisible: isRouteVisible,
              child: child,
            ),
            child: const AppAccessEndpointsView(
              targetKey: 'msedge.exe',
              displayName: 'msedge.exe',
              matchType: AppAccessMatchType.processName,
              isAndroid: false,
              isWindows: true,
            ),
          );
        }

        try {
          await tester.pumpWidget(
            buildScoped(isActive: true, isRouteVisible: true),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(requests, hasLength(1));

          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();
          expect(requests, hasLength(2));
          expect(requests.last.sinceRev, 1);

          await tester.pumpWidget(
            buildScoped(isActive: true, isRouteVisible: false),
          );
          await tester.pump();
          await tester.pump(backgroundReclaimDelay);
          expect(requests, hasLength(2));

          await tester.pumpWidget(
            buildScoped(isActive: true, isRouteVisible: true),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(requests, hasLength(3));
          expect(requests.last.sinceRev, 1);

          await tester.pumpWidget(
            buildScoped(isActive: false, isRouteVisible: false),
          );
          await tester.pump();
          await tester.pump(
            backgroundReclaimDelay - const Duration(seconds: 1),
          );
          expect(requests, hasLength(3));

          await tester.pumpWidget(
            buildScoped(isActive: true, isRouteVisible: true),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(requests, hasLength(4));
          expect(requests.last.sinceRev, 1);

          await tester.pumpWidget(
            buildScoped(isActive: false, isRouteVisible: false),
          );
          await tester.pump();
          await tester.pump(backgroundReclaimDelay);
          expect(requests, hasLength(4));

          await tester.pumpWidget(
            buildScoped(isActive: true, isRouteVisible: true),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(requests, hasLength(5));
          expect(requests.last.sinceRev, 0);
        } finally {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
      },
    );

    testWidgets('waits for pushed route settle before first fetch', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        TestApp(
          locale: const Locale('zh', 'CN'),
          withStatusManager: true,
          overrides: [
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          ],
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  PageRouteBuilder<void>(
                    transitionDuration: const Duration(milliseconds: 300),
                    pageBuilder: (_, _, _) => const PageActivityRouteScope(
                      child: AppAccessEndpointsView(
                        targetKey: 'msedge.exe',
                        displayName: 'msedge.exe',
                        matchType: AppAccessMatchType.processName,
                        isAndroid: false,
                        isWindows: true,
                      ),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(requests, isEmpty);

      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(requests, hasLength(1));
    });
  });
}
