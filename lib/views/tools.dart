import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/kernel_manager.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/views/app_access_control.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:fl_clash/views/hotkey.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/advanced.dart';
import 'config/custom_resources.dart';
import 'developer.dart';
import 'disclaimer.dart';
import 'theme.dart';

class ToolsView extends ConsumerStatefulWidget {
  const ToolsView({super.key});

  @override
  ConsumerState<ToolsView> createState() => _ToolViewState();
}

class _ToolViewState extends ConsumerState<ToolsView> {
  Widget _buildNavigationMenuItem(NavigationItem navigationItem) {
    return ListItem.open(
      leading: GlyphIcon(navigationItem.glyph),
      title: Text(navigationItem.label.label),
      widget: navigationItem.builder(context),
      forceFull: navigationItem.modes.contains(NavigationItemMode.moreFull),
    );
  }

  List<Widget> _getOtherList(bool enableDeveloperMode) {
    return generateSection(
      title: context.appLocalizations.other,
      items: [
        const CoreVersionItem(),
        const _DisclaimerItem(),
        if (enableDeveloperMode) const _DeveloperItem(),
        const _InfoItem(),
      ],
    );
  }

  List<Widget> _getSettingList() {
    return generateSection(
      title: context.appLocalizations.settings,
      items: [
        const _LocaleItem(),
        const _ThemeItem(),
        const _BackupItem(),
        if (system.isDesktop) const _HotkeyItem(),
        const _AccessItem(),
        const _AdvancedConfigItem(),
        const _CustomResourcesItem(),
        const _GeneralItem(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appSetting = ref.watch(
      appSettingProvider.select(
        (state) => (locale: state.locale, developerMode: state.developerMode),
      ),
    );
    final items = [
      Consumer(
        builder: (_, ref, _) {
          final state = ref.watch(moreToolsSelectorStateProvider);
          if (state.navigationItems.isEmpty) {
            return Container();
          }
          return Column(
            children: generateSection(
              title: context.appLocalizations.more,
              items: state.navigationItems.map(_buildNavigationMenuItem),
            ),
          );
        },
      ),
      ..._getSettingList(),
      ..._getOtherList(appSetting.developerMode),
    ];
    return CommonScaffold(
      title: context.appLocalizations.tools,
      body: Builder(
        builder: (context) => ListView.builder(
          key: toolsStoreKey,
          itemCount: items.length,
          itemBuilder: (_, index) => items[index],
          padding: EdgeInsets.only(
            top: context.appBarInset,
            bottom: 20 + BottomInsetScope.of(context),
          ),
        ),
      ),
    );
  }
}

class _LocaleItem extends ConsumerWidget {
  const _LocaleItem();

  String _getLocaleString(BuildContext context, Locale? locale) {
    if (locale == null) return context.appLocalizations.defaultText;
    return locale.label;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(
      appSettingProvider.select((state) => state.locale),
    );
    final currentLocale = getLocaleForString(locale);
    return ListItem<Locale?>.options(
      leading: const GlyphIcon(AppGlyphs.language),
      title: Text(context.appLocalizations.language),
      subtitle: Text(_getLocaleString(context, currentLocale)),
      dialogTitle: context.appLocalizations.language,
      options: [null, ...AppLocalizations.delegate.supportedLocales],
      onChanged: (Locale? locale) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(locale: locale?.toString()));
      },
      textBuilder: (locale) => _getLocaleString(context, locale),
      value: currentLocale,
    );
  }
}

class _ThemeItem extends StatelessWidget {
  const _ThemeItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.paintbrush),
      title: Text(context.appLocalizations.theme),
      subtitle: Text(context.appLocalizations.themeDesc),
      widget: const ThemeView(),
    );
  }
}

class _BackupItem extends StatelessWidget {
  const _BackupItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.cloudSync),
      title: Text(context.appLocalizations.backupAndRestore),
      subtitle: Text(context.appLocalizations.backupAndRestoreDesc),
      widget: const BackupAndRestore(),
    );
  }
}

class _HotkeyItem extends StatelessWidget {
  const _HotkeyItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.keyboard),
      title: Text(context.appLocalizations.hotkeyManagement),
      widget: const HotKeyView(),
    );
  }
}

class _AccessItem extends StatelessWidget {
  const _AccessItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.appsList),
      title: Text(context.appLocalizations.accessControl),
      subtitle: Text(context.appLocalizations.accessControlDesc),
      widget: const AppAccessControlView(),
    );
  }
}

class _GeneralItem extends StatelessWidget {
  const _GeneralItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.settings),
      title: Text(context.appLocalizations.general),
      widget: const GeneralView(),
    );
  }
}

class _AdvancedConfigItem extends StatelessWidget {
  const _AdvancedConfigItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.wrench),
      title: Text(context.appLocalizations.advancedConfig),
      subtitle: Text(context.appLocalizations.advancedConfigDesc),
      widget: const AdvancedConfigView(),
    );
  }
}

class _CustomResourcesItem extends StatelessWidget {
  const _CustomResourcesItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.customize),
      title: Text(context.appLocalizations.customProfileResources),
      subtitle: Text(context.appLocalizations.customProfileResourcesDesc),
      widget: const CustomResourcesView(),
    );
  }
}

enum _KernelIndicatorState { hidden, connecting, connected, disconnected }

@visibleForTesting
class CoreVersionItem extends ConsumerWidget {
  const CoreVersionItem({super.key});

  static _KernelIndicatorState _resolveIndicatorState({
    required bool isActive,
    required bool switching,
    required CoreStatus coreStatus,
  }) {
    if (!isActive) {
      return _KernelIndicatorState.hidden;
    }
    if (switching) {
      return _KernelIndicatorState.connecting;
    }
    return switch (coreStatus) {
      CoreStatus.connected => _KernelIndicatorState.connected,
      CoreStatus.connecting => _KernelIndicatorState.connecting,
      CoreStatus.disconnected => _KernelIndicatorState.disconnected,
    };
  }

  Future<void> _copy(BuildContext context, String rawVersion) async {
    await Clipboard.setData(ClipboardData(text: rawVersion));
    if (!context.mounted) return;
    context.showNotifier(context.appLocalizations.copySuccess);
  }

  Future<void> _requestSwitch(
    BuildContext context,
    WidgetRef ref,
    KernelKind current,
    KernelKind target,
  ) async {
    if (current == target || ref.read(kernelSwitchingProvider)) {
      return;
    }
    final l10n = context.appLocalizations;
    final message = system.isAndroid
        ? l10n.switchKernelConfirmAndroid(
            current.displayLabel,
            target.displayLabel,
          )
        : l10n.switchKernelConfirmDesktop(
            current.displayLabel,
            target.displayLabel,
          );
    final confirmed = await dialogs.showMessage(
      context: context,
      title: l10n.switchKernelTitle,
      message: TextSpan(text: message),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    await switchKernel(
      container,
      target,
      onSuccess: (label) {
        if (!context.mounted) return;
        context.showNotifier(l10n.switchKernelSuccess(label));
      },
      onError: (error) {
        if (!context.mounted) return;
        context.showNotifier(
          l10n.switchKernelFailed(error),
          level: MessageLevel.error,
        );
      },
    );
  }

  Widget _buildKernelOption(
    BuildContext context,
    WidgetRef ref, {
    required KernelKind option,
    required KernelKind active,
    required bool switching,
    required CoreStatus coreStatus,
  }) {
    final isActive = option == active;
    final indicatorState = _resolveIndicatorState(
      isActive: isActive,
      switching: switching,
      coreStatus: coreStatus,
    );
    final l10n = context.appLocalizations;
    final statusLabel = switch (indicatorState) {
      _KernelIndicatorState.hidden => null,
      _KernelIndicatorState.connecting => l10n.connecting,
      _KernelIndicatorState.connected => l10n.connected,
      _KernelIndicatorState.disconnected => l10n.disconnected,
    };
    final colorScheme = context.colorScheme;
    final textStyle = context.textTheme.labelMedium?.copyWith(
      color: isActive ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
      fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
    );
    final optionWidget = InkWell(
      customBorder: AppShape.sm,
      onTap: switching || isActive
          ? null
          : () => _requestSwitch(context, ref, active, option),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _KernelStatusIndicator(state: indicatorState),
            const SizedBox(width: 5),
            Text(option.displayLabel, style: textStyle),
          ],
        ),
      ),
    );
    if (statusLabel == null) {
      return optionWidget;
    }
    return Tooltip(message: statusLabel, child: optionWidget);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeKernel = ref.watch(activeKernelProvider);
    final switching = ref.watch(kernelSwitchingProvider);
    final coreStatus = ref.watch(coreStatusProvider);
    final rawVersion = kernelVersionRaw(activeKernel);
    final label = kernelVersionLabel(activeKernel);
    final mihomoOption = _buildKernelOption(
      context,
      ref,
      option: KernelKind.mihomo,
      active: activeKernel,
      switching: switching,
      coreStatus: coreStatus,
    );
    final concordOption = _buildKernelOption(
      context,
      ref,
      option: KernelKind.concord,
      active: activeKernel,
      switching: switching,
      coreStatus: coreStatus,
    );
    final versionText = Text(rawVersion.isEmpty ? '—' : label);
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 440;
        return ListItem(
          leading: const GlyphIcon(AppGlyphs.layers),
          title: Text(context.appLocalizations.core),
          subtitle: isCompact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    versionText,
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [mihomoOption, concordOption],
                    ),
                  ],
                )
              : versionText,
          trailing: isCompact
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    mihomoOption,
                    const SizedBox(width: 2),
                    concordOption,
                  ],
                ),
          onTap: rawVersion.isEmpty ? null : () => _copy(context, rawVersion),
        );
      },
    );
  }
}

class _KernelStatusIndicator extends StatelessWidget {
  const _KernelStatusIndicator({required this.state});

  static const _slotSize = 10.0;
  static const _dotSize = 8.0;

  final _KernelIndicatorState state;

  Widget _buildDot({required Key key, required Color color}) {
    return SizedBox.square(
      key: key,
      dimension: _slotSize,
      child: Center(
        child: SizedBox.square(
          dimension: _dotSize,
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final child = switch (state) {
      _KernelIndicatorState.hidden => const SizedBox.shrink(
        key: ValueKey(_KernelIndicatorState.hidden),
      ),
      _KernelIndicatorState.connecting => const SizedBox.square(
        key: ValueKey(_KernelIndicatorState.connecting),
        dimension: _slotSize,
        child: CommonCircleLoading(),
      ),
      _KernelIndicatorState.connected => _buildDot(
        key: const ValueKey(_KernelIndicatorState.connected),
        color: colorScheme.success,
      ),
      _KernelIndicatorState.disconnected => _buildDot(
        key: const ValueKey(_KernelIndicatorState.disconnected),
        color: colorScheme.error,
      ),
    };
    return SizedBox.square(
      dimension: _slotSize,
      child: FadeThroughBox(alignment: Alignment.center, child: child),
    );
  }
}

class _DisclaimerItem extends StatelessWidget {
  const _DisclaimerItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.gavel),
      title: Text(context.appLocalizations.disclaimer),
      widget: const DisclaimerView(),
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.info),
      title: Text(context.appLocalizations.about),
      widget: const AboutView(),
    );
  }
}

class _DeveloperItem extends StatelessWidget {
  const _DeveloperItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.cpu),
      title: Text(context.appLocalizations.developerMode),
      widget: const DeveloperView(),
    );
  }
}
