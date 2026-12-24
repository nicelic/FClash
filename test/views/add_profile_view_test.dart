import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/add.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _RecordingProfilesAction extends ProfilesAction {
  final requests =
      <({String label, GroupLinkInput main, List<GroupLinkInput> subs})>[];

  @override
  Future<void> createProfileFromLinks({
    required String label,
    required GroupLinkInput main,
    required List<GroupLinkInput> subs,
  }) async {
    requests.add((label: label, main: main, subs: subs));
  }
}

ProviderContainer _containerFor(
  WidgetTester tester, {
  ProfilesAction? profilesAction,
  List<Profile> profiles = const [],
}) {
  const size = Size(1400, 1000);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(() => TestProfiles(profiles)),
      if (profilesAction != null)
        profilesActionProvider.overrideWith(() => profilesAction),
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  container.read(viewSizeProvider.notifier).update((_) => size);
  return container;
}

void main() {
  testWidgets('lists the QR code, file, link, custom, and group entries', (
    tester,
  ) async {
    final container = _containerFor(tester);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Scaffold(
            body: Builder(
              builder: (context) =>
                  AddProfileView(context: context, origin: context),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = currentAppLocalizations;
    expect(find.text(l10n.qrcode), findsOne);
    expect(find.text(l10n.file), findsOne);
    expect(find.text(l10n.link), findsOne);
    expect(find.text(l10n.customProfile), findsOne);
    expect(find.text(l10n.profileGroup), findsOne);
    expect(tester.takeException(), null);
  });

  testWidgets('multi-link import submits main and secondary links in order', (
    tester,
  ) async {
    final action = _RecordingProfilesAction();
    final container = _containerFor(tester, profilesAction: action);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Scaffold(
            body: Builder(
              builder: (context) =>
                  AddProfileView(context: context, origin: context),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = currentAppLocalizations;
    await tester.tap(find.text(l10n.link));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, l10n.name), 'SQ');
    await tester.enterText(
      find.widgetWithText(TextFormField, l10n.mainLink),
      'https://example.com/main',
    );
    await tester.tap(find.text(l10n.addSubLink));
    await tester.pumpAndSettle();
    final sub1Field = find.widgetWithText(TextFormField, '${l10n.subLinks} 1');
    await tester.ensureVisible(sub1Field);
    await tester.enterText(sub1Field, 'https://example.com/sub1');
    await tester.pumpAndSettle();
    final addSubBtn = find.text(l10n.addSubLink);
    await tester.ensureVisible(addSubBtn);
    await tester.tap(addSubBtn);
    await tester.pumpAndSettle();
    final sub2Field = find.widgetWithText(TextFormField, '${l10n.subLinks} 2');
    await tester.ensureVisible(sub2Field);
    await tester.enterText(sub2Field, 'https://example.com/sub2');
    await tester.pump();
    await tester.tap(find.text(l10n.submit));
    await tester.pumpAndSettle();

    expect(action.requests, hasLength(1));
    final request = action.requests.single;
    expect(request.label, 'SQ');
    expect(request.main, (url: 'https://example.com/main', ageSecretKey: ''));
    expect(request.subs, [
      (url: 'https://example.com/sub1', ageSecretKey: ''),
      (url: 'https://example.com/sub2', ageSecretKey: ''),
    ]);
    expect(tester.takeException(), null);
  });

  testWidgets('the link import takes a proxy share link', (tester) async {
    final action = _RecordingProfilesAction();
    final container = _containerFor(tester, profilesAction: action);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Scaffold(
            body: Builder(
              builder: (context) =>
                  AddProfileView(context: context, origin: context),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = currentAppLocalizations;
    await tester.tap(find.text(l10n.link));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, l10n.mainLink),
      'trojan://pass@example.com:443#HK',
    );
    await tester.pump();
    await tester.tap(find.text(l10n.submit));
    await tester.pumpAndSettle();

    expect(action.requests.single.main.url, 'trojan://pass@example.com:443#HK');
    expect(action.requests.single.subs, isEmpty);
    expect(tester.takeException(), null);
  });

  testWidgets('the link import passes the age secret key along', (
    tester,
  ) async {
    final action = _RecordingProfilesAction();
    final container = _containerFor(tester, profilesAction: action);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Scaffold(
            body: Builder(
              builder: (context) =>
                  AddProfileView(context: context, origin: context),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = currentAppLocalizations;
    await tester.tap(find.text(l10n.link));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, l10n.mainLink),
      'https://example.com/sub',
    );
    await tester.tap(find.byTooltip(l10n.profileGroupAgeKeyTooltip));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, l10n.ageSecretKey),
      ' AGE-SECRET-KEY-1A ',
    );
    await tester.pump();
    await tester.tap(find.text(l10n.submit));
    await tester.pumpAndSettle();

    expect(action.requests.single.main.url, 'https://example.com/sub');
    expect(action.requests.single.main.ageSecretKey, 'AGE-SECRET-KEY-1A');
    expect(tester.takeException(), null);
  });

  testWidgets('the link import rejects what is neither kind of link', (
    tester,
  ) async {
    final action = _RecordingProfilesAction();
    final container = _containerFor(tester, profilesAction: action);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Scaffold(
            body: Builder(
              builder: (context) =>
                  AddProfileView(context: context, origin: context),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = currentAppLocalizations;
    await tester.tap(find.text(l10n.link));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, l10n.mainLink),
      'wireguard://key@example.com:51820',
    );
    await tester.pump();
    await tester.tap(find.text(l10n.submit));
    await tester.pumpAndSettle();

    expect(find.text(l10n.invalidLinkTip), findsOne);
    expect(action.requests, isEmpty);
    expect(tester.takeException(), null);
  });
}
