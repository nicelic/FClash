import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/common/auto_update.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/window.dart';
import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/common/system_dns.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/hotkey_manager.dart';
import 'package:fl_clash/manager/manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/focus.dart';
import 'package:fl_clash/widgets/keyboard_inset_hold.dart';
import 'package:fl_clash/widgets/page_activity.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pages/pages.dart';

Widget buildManagerStack({
  required bool isDesktop,
  required Future<void> Function(List<ConnectivityResult> results)
  onConnectivityChanged,
  Stream<ProcessSignal>? terminateSignals,
  required Widget child,
}) {
  final platformApp = isDesktop
      ? WindowHeaderContainer(child: child)
      : VpnManager(child: child);
  final state = AppStateManager(
    child: CoreManager(
      child: ConnectivityManager(
        onConnectivityChanged: onConnectivityChanged,
        child: platformApp,
      ),
    ),
  );
  final platformState = isDesktop
      ? WindowManager(
          terminateSignals: terminateSignals,
          child: TrayManager(
            child: HotKeyManager(child: ProxyManager(child: state)),
          ),
        )
      : AndroidManager(child: TileManager(child: state));
  return AppEnvManager(
    child: LocaleManager(
      child: StatusManager(child: ThemeManager(child: platformState)),
    ),
  );
}

class Application extends ConsumerStatefulWidget {
  const Application({super.key});

  @override
  ConsumerState<Application> createState() => ApplicationState();
}

const _actionIconTheme = ActionIconThemeData(
  backButtonIconBuilder: _backButtonIcon,
  closeButtonIconBuilder: _closeButtonIcon,
);

Widget _backButtonIcon(BuildContext context) =>
    GlyphIcon(AppGlyphs.backFor(Theme.of(context).platform));

Widget _closeButtonIcon(BuildContext context) =>
    const GlyphIcon(AppGlyphs.close);

class ApplicationState extends ConsumerState<Application> {
  final _routeObserver = PageActivityObserver();
  late final AutoUpdateScheduler _autoUpdateScheduler;
  bool _preHasVpn = false;
  // Windows can only watch SIGINT and SIGHUP.
  final _terminateSignals = system.isDesktop && !system.isWindows
      ? ProcessSignal.sigterm.watch()
      : null;

  final _pageTransitionsTheme = const PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: commonSharedXPageTransitions,
      TargetPlatform.windows: commonSharedXPageTransitions,
      TargetPlatform.linux: commonSharedXPageTransitions,
      TargetPlatform.macOS: commonSharedXPageTransitions,
    },
  );
  Object? _lightThemeKey;
  ThemeData? _cachedLightTheme;
  Object? _darkThemeKey;
  ThemeData? _cachedDarkTheme;
  Object? _fallbackKey;
  List<String>? _cachedFallback;

  ColorScheme _getAppColorScheme({required Brightness brightness}) {
    return ref.read(genColorSchemeProvider(brightness));
  }

  @override
  void initState() {
    super.initState();
    SystemNavigator.setFrameworkHandlesBack(true);
    _autoUpdateScheduler = AutoUpdateScheduler(
      runDueProfiles: () => ref
          .read(profilesActionProvider.notifier)
          .autoUpdateProfiles(requireCoreReady: true),
      runDueResources: () =>
          ref.read(resourcesActionProvider.notifier).autoUpdate(),
      onInvalidateResources: () {
        if (!mounted) {
          return;
        }
        ref.read(resourcesActionProvider.notifier).invalidateAutoUpdateCache();
      },
    );
    bindAutoUpdateScheduler(
      onReschedule: _autoUpdateScheduler.reschedule,
      onResume: _autoUpdateScheduler.onResumed,
    );
    ref.listenManual(profilesProvider, (prev, next) {
      if (prev == null || _sameProfileSchedule(prev, next)) {
        return;
      }
      _autoUpdateScheduler.reschedule(delay: const Duration(milliseconds: 300));
    });
    ref.listenManual(
      patchClashConfigProvider.select(
        (state) => (state.geoAutoUpdate, state.geoUpdateInterval),
      ),
      (prev, next) {
        if (prev != next) {
          _autoUpdateScheduler.reschedule(
            delay: const Duration(milliseconds: 300),
            markResourcesDirty: true,
          );
        }
      },
    );
    ref.listenManual(coreStatusProvider, (prev, next) {
      if (next == CoreStatus.connected && prev != CoreStatus.connected) {
        _autoUpdateScheduler.reschedule(delay: const Duration(seconds: 1));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
      if (globalState.navigatorKey.currentContext != null) {
        await bootstrap.attach();
      } else {
        exit(0);
      }
      if (!mounted) {
        return;
      }
      _autoUpdateScheduler.start();
      _initLink();
      if (!safeModeBuild) {
        unawaited(app?.initShortcuts());
      }
    });
  }

  void _initLink() {
    linkManager.initAppLinksListen((url) async {
      unawaited(window?.show());
      final message = currentAppLocalizations.createProfileFromUrlTip(url);
      final parts = message.split(url);
      final res = await dialogs.showMessage(
        title: currentAppLocalizations.addProfile,
        message: TextSpan(
          children: [
            TextSpan(text: parts.first),
            TextSpan(
              text: url,
              style: TextStyle(
                color: context.colorScheme.primary,
                decoration: TextDecoration.underline,
                decorationColor: context.colorScheme.primary,
              ),
            ),
            if (parts.length > 1) TextSpan(text: parts.last),
          ],
        ),
      );
      if (res != true) return;
      unawaited(
        ref.read(profilesActionProvider.notifier).addProfileFromLink(url),
      );
    });
  }

  bool _sameProfileSchedule(List<Profile> prev, List<Profile> next) {
    if (prev.length != next.length) {
      return false;
    }
    for (var i = 0; i < prev.length; i++) {
      final a = prev[i];
      final b = next[i];
      if (a.id != b.id ||
          a.type != b.type ||
          a.autoUpdate != b.autoUpdate ||
          a.autoUpdateDuration != b.autoUpdateDuration ||
          a.lastUpdateDate != b.lastUpdateDate ||
          a.hasRemoteGroupMembers != b.hasRemoteGroupMembers) {
        return false;
      }
    }
    return true;
  }

  Future<void> _handleConnectivityChanged(
    List<ConnectivityResult> results,
  ) async {
    commonPrint.log('connectivityChanged ${results.toString()}');
    unawaited(systemDnsCoordinator?.resync() ?? Future.value());
    unawaited(ref.read(systemActionProvider.notifier).updateLocalIp());
    final hasVpn = results.contains(ConnectivityResult.vpn);
    if (_preHasVpn == hasVpn) {
      ref.read(routeTrackerProvider.notifier).bumpHostEpoch();
    }
    _preHasVpn = hasVpn;
  }

  @override
  Widget build(context) {
    return Consumer(
      builder: (_, ref, child) {
        final locale = ref.watch(
          appSettingProvider.select((state) => state.locale),
        );
        final themeProps = ref.watch(
          themeSettingProvider.select(
            (state) => (
              themeMode: state.themeMode,
              fontFamily: state.fontFamily,
              primaryColor: state.primaryColor,
              schemeVariant: state.schemeVariant,
              pureBlack: state.pureBlack,
            ),
          ),
        );
        final dynamicColor = ref.watch(dynamicColorProvider);
        final platformLocales =
            WidgetsBinding.instance.platformDispatcher.locales;
        final appLocale = getLocaleForString(locale);
        final nextFallbackKey = (
          defaultTargetPlatform,
          appLocale,
          platformLocales.join(','),
          themeProps.fontFamily,
        );
        final fontFamilyFallback = _fallbackKey == nextFallbackKey
            ? _cachedFallback!
            : (() {
                _fallbackKey = nextFallbackKey;
                return _cachedFallback = appFontFamilyFallback(
                  platform: defaultTargetPlatform,
                  locales: [?appLocale, ...platformLocales],
                  fontFamily: themeProps.fontFamily,
                );
              })();
        final lightScheme = _getAppColorScheme(brightness: Brightness.light);
        final darkScheme = _getAppColorScheme(brightness: Brightness.dark);
        final nextLightKey = (
          lightScheme,
          themeProps.fontFamily,
          fontFamilyFallback,
          dynamicColor,
        );
        final lightTheme = _lightThemeKey == nextLightKey
            ? _cachedLightTheme!
            : (() {
                _lightThemeKey = nextLightKey;
                return _cachedLightTheme = ThemeData(
                  useMaterial3: true,
                  pageTransitionsTheme: _pageTransitionsTheme,
                  actionIconTheme: _actionIconTheme,
                  colorScheme: lightScheme,
                  fontFamily: themeProps.fontFamily,
                  fontFamilyFallback: fontFamilyFallback,
                ).withAppShapes;
              })();
        final nextDarkKey = (
          darkScheme,
          themeProps.fontFamily,
          fontFamilyFallback,
          dynamicColor,
        );
        final darkTheme = _darkThemeKey == nextDarkKey
            ? _cachedDarkTheme!
            : (() {
                _darkThemeKey = nextDarkKey;
                return _cachedDarkTheme = ThemeData(
                  useMaterial3: true,
                  pageTransitionsTheme: _pageTransitionsTheme,
                  actionIconTheme: _actionIconTheme,
                  colorScheme: darkScheme,
                  fontFamily: themeProps.fontFamily,
                  fontFamilyFallback: fontFamilyFallback,
                ).withAppShapes;
              })();
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: globalState.navigatorKey,
          navigatorObservers: [_routeObserver],
          onNavigationNotification: (_) => true,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) {
            return buildManagerStack(
              isDesktop: system.isDesktop,
              onConnectivityChanged: _handleConnectivityChanged,
              terminateSignals: _terminateSignals,
              child: RemoteFocusAdapter(enabled: system.isTV, child: child!),
            );
          },
          scrollBehavior: const BaseScrollBehavior(),
          title: appName,
          locale: appLocale,
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          themeMode: themeProps.themeMode,
          theme: lightTheme,
          darkTheme: darkTheme,
          home: PageActivityRouteScope(child: KeyboardInsetHold(child: child!)),
        );
      },
      child: const HomePage(),
    );
  }

  @override
  void dispose() {
    _routeObserver.dispose();
    linkManager.destroy();
    unbindAutoUpdateScheduler();
    _autoUpdateScheduler.dispose();
    super.dispose();
  }
}
