import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void showProtocolParamsSheet(BuildContext context) {
  showSheet<void>(context: context, builder: (_) => const ProtocolParamsView());
}

class ProtocolParamsView extends ConsumerStatefulWidget {
  const ProtocolParamsView({super.key});

  @override
  ConsumerState<ProtocolParamsView> createState() => _ProtocolParamsViewState();
}

class _ProtocolParamsViewState extends ConsumerState<ProtocolParamsView> {
  ProtocolParamType? _expandedProtocol;
  final Map<ProtocolParamType, ProtocolParamOverride> _drafts = {};
  (int, int, int)? _cacheCountKey;
  ProviderCacheCountResult? _providerCacheResult;

  @override
  void initState() {
    super.initState();
    ref.listenManual(currentProfileIdProvider, (previous, next) {
      if (previous != next && mounted) {
        setState(() {
          _expandedProtocol = null;
          _drafts.clear();
          _cacheCountKey = null;
          _providerCacheResult = null;
        });
      }
    });
  }

  void _ensureProviderCacheCount(
    int profileId,
    int contentVersion,
    Map<String, dynamic> rawConfig,
  ) {
    final hasNonInline = hasNonInlineProxyProviders(rawConfig);
    final key = (profileId, contentVersion, rawConfig.hashCode);
    if (_cacheCountKey == key) {
      return;
    }
    _cacheCountKey = key;
    if (!hasNonInline) {
      _providerCacheResult = null;
      return;
    }
    unawaited(_loadProviderCacheCounts(key, profileId, rawConfig));
  }

  Future<void> _loadProviderCacheCounts(
    (int, int, int) key,
    int profileId,
    Map<String, dynamic> rawConfig,
  ) async {
    final providersDir = await appPath.getProviderDirPath(
      profileId,
      proxiesProviderDirectoryName,
    );
    final result = await countProxiesInProviderCachesTask((
      providersDirPath: providersDir,
      rawConfig: rawConfig,
    ));
    if (!mounted || _cacheCountKey != key) {
      return;
    }
    setState(() {
      _providerCacheResult = result;
    });
  }

  Future<void> _openAddDialog(
    Profile profile,
    List<ProtocolParamOverride> savedRules,
  ) async {
    final appLocalizations = context.appLocalizations;
    final existing = {
      for (final rule in savedRules) rule.protocol,
      for (final entry in _drafts.entries)
        if (entry.value.profileId == profile.id) entry.key,
    };
    final available = ProtocolParamType.values
        .where((item) => !existing.contains(item))
        .toList();
    if (available.isEmpty) {
      dialogs.showNotifier(appLocalizations.protocolParamsAllAdded);
      return;
    }
    final selected = <ProtocolParamType>{};
    final picked = await showDialog<List<ProtocolParamType>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(appLocalizations.protocolParamsAddTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final protocol in ProtocolParamType.values)
                  CheckboxListTile(
                    value:
                        existing.contains(protocol) ||
                        selected.contains(protocol),
                    controlAffinity: ListTileControlAffinity.leading,
                    shape: AppShape.md,
                    title: Text(protocol.displayName),
                    subtitle: existing.contains(protocol)
                        ? Text(appLocalizations.protocolParamsAddedBadge)
                        : null,
                    onChanged: existing.contains(protocol)
                        ? null
                        : (checked) {
                            setDialogState(() {
                              if (checked == true) {
                                selected.add(protocol);
                              } else {
                                selected.remove(protocol);
                              }
                            });
                          },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(appLocalizations.cancel),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () {
                      Navigator.of(dialogContext).pop(
                        ProtocolParamType.values
                            .where(selected.contains)
                            .toList(),
                      );
                    },
              child: Text(appLocalizations.confirm),
            ),
          ],
        ),
      ),
    );
    if (picked == null ||
        picked.isEmpty ||
        !mounted ||
        ref.read(currentProfileIdProvider) != profile.id) {
      return;
    }
    setState(() {
      var order = savedRules.length + _drafts.length;
      for (final protocol in picked) {
        _drafts[protocol] = ProtocolParamOverride.defaultFor(
          id: snowflake.id,
          profileId: profile.id,
          protocol: protocol,
          order: order++,
        );
      }
      _expandedProtocol = picked.first;
    });
  }

  void _toggleExpand(ProtocolParamType protocol) {
    setState(() {
      _expandedProtocol = _expandedProtocol == protocol ? null : protocol;
    });
  }

  void _handleCancel(ProtocolParamOverride item, {required bool isNew}) {
    setState(() {
      final draft = _drafts[item.protocol];
      if (isNew && draft?.profileId == item.profileId && draft?.id == item.id) {
        _drafts.remove(item.protocol);
      }
      if (ref.read(currentProfileIdProvider) == item.profileId &&
          _expandedProtocol == item.protocol) {
        _expandedProtocol = null;
      }
    });
  }

  Future<String?> _handleSaved(
    ProtocolParamOverride saved, {
    required String targetProfileLabel,
    required bool isNew,
  }) async {
    final appLocalizations = context.appLocalizations;
    final ProtocolParamSaveResult result;
    try {
      result = await ref
          .read(profilesActionProvider.notifier)
          .saveProtocolParamOverride(saved);
    } catch (error) {
      return userFacingErrorMessage(error, appLocalizations);
    }
    if (!mounted) {
      return null;
    }
    final isSameProfile = ref.read(currentProfileIdProvider) == saved.profileId;
    if (result.status == ProtocolParamSaveStatus.rolledBack) {
      final message = appLocalizations.protocolParamsSavedRolledBack(
        targetProfileLabel,
      );
      dialogs.showNotifier(message, level: MessageLevel.error);
      return message;
    }
    if (result.status == ProtocolParamSaveStatus.profileUnavailable) {
      final message = appLocalizations.protocolParamsSavedProfileUnavailable;
      dialogs.showNotifier(message, level: MessageLevel.warning);
      return message;
    }
    // Scope draft removal and collapse to the profile that initiated save.
    setState(() {
      final draft = _drafts[saved.protocol];
      if (isNew &&
          draft?.profileId == saved.profileId &&
          draft?.id == saved.id) {
        _drafts.remove(saved.protocol);
      }
      if (isSameProfile && _expandedProtocol == saved.protocol) {
        _expandedProtocol = null;
      }
    });
    if (result.status == ProtocolParamSaveStatus.providerRefreshed) {
      dialogs.showNotifier(
        appLocalizations.protocolParamsSavedProviderRefreshed(
          targetProfileLabel,
          result.modified,
          result.matched,
        ),
      );
    } else if (result.modified > 0) {
      dialogs.showNotifier(
        appLocalizations.protocolParamsSavedModifiedProfile(
          targetProfileLabel,
          result.modified,
          result.matched,
        ),
      );
    } else {
      dialogs.showNotifier(
        appLocalizations.protocolParamsSavedNoChangeProfile(
          targetProfileLabel,
          result.matched,
        ),
      );
    }
    return null;
  }

  Future<void> _handleDelete(
    ProtocolParamOverride item, {
    required bool isNew,
  }) async {
    if (isNew) {
      _handleCancel(item, isNew: true);
      return;
    }
    final appLocalizations = context.appLocalizations;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(appLocalizations.delete),
        content: Text(
          appLocalizations.protocolParamsDeleteConfirm(
            item.protocol.displayName,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(appLocalizations.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(appLocalizations.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await globalState.safeRun(
      () => ref
          .read(profilesActionProvider.notifier)
          .deleteProtocolParamOverride(item),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      if (ref.read(currentProfileIdProvider) == item.profileId &&
          _expandedProtocol == item.protocol) {
        _expandedProtocol = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(currentProfileProvider);
    // Do not gate on profile.ageSecretKey; decrypted URL profiles and group
    // profiles store plaintext YAML and are validated against actual file bytes.
    final isSupported = profile != null;
    final isCustomProfile = profile?.type == ProfileType.custom;
    final contentVersion = isSupported && !isCustomProfile
        ? ref.watch(
            profileContentVersionProvider.select(
              (state) => state[profile.id] ?? 0,
            ),
          )
        : 0;
    final rulesAsync = isSupported
        ? ref.watch(protocolParamOverridesProvider(profile.id))
        : null;
    final rawConfigAsync = isSupported && !isCustomProfile
        ? ref.watch(rawProfileConfigProvider(profile.id))
        : null;
    final customSetupAsync = isSupported && isCustomProfile
        ? ref.watch(setupStateProvider(profile.id))
        : null;
    final savedRules = rulesAsync?.value ?? const <ProtocolParamOverride>[];
    final targetProfileLabel = profile?.realLabel ?? '';
    final customSetup = customSetupAsync?.value;
    final rawConfig = isCustomProfile
        ? (customSetup == null
              ? null
              : <String, dynamic>{
                  'proxies': appProxiesPayload(
                    customSetup.appProxies,
                    dialers: customSetup.proxyDialers,
                    groups: customSetup.proxyGroups,
                  ),
                })
        : rawConfigAsync?.value;
    if (isSupported && !isCustomProfile && rawConfig != null) {
      _ensureProviderCacheCount(profile.id, contentVersion, rawConfig);
    }
    final baseCounts = countProxiesByProtocol(
      rawConfig ?? const <String, dynamic>{},
    );
    final cacheResult = _providerCacheResult;
    final proxyCounts = <ProtocolParamType, int>{
      for (final protocol in ProtocolParamType.values)
        protocol:
            (baseCounts[protocol] ?? 0) + (cacheResult?.counts[protocol] ?? 0),
    };
    final rawConfigLoading = isCustomProfile
        ? (customSetupAsync?.isLoading ?? false) &&
              !(customSetupAsync?.hasValue ?? false)
        : isSupported &&
              (rawConfigAsync?.isLoading ?? false) &&
              !(rawConfigAsync?.hasValue ?? false);
    final rawConfigError = isCustomProfile
        ? (!(customSetupAsync?.hasValue ?? false)
              ? customSetupAsync?.error
              : null)
        : (isSupported && !(rawConfigAsync?.hasValue ?? false)
              ? rawConfigAsync?.error
              : null);

    final savedByProtocol = {
      for (final rule in savedRules) rule.protocol: rule,
    };
    final items = <({ProtocolParamOverride rule, bool isNew})>[
      for (final protocol in ProtocolParamType.values)
        if (savedByProtocol[protocol] case final saved?)
          (rule: saved, isNew: false)
        else if (_drafts[protocol] case final draft?
            when draft.profileId == profile?.id)
          (rule: draft, isNew: true),
    ];

    final isLoading =
        isSupported &&
        (rulesAsync?.isLoading ?? false) &&
        !(rulesAsync?.hasValue ?? false);
    final loadError = isSupported && !(rulesAsync?.hasValue ?? false)
        ? rulesAsync?.error
        : null;

    final canAddMore =
        isSupported &&
        !isLoading &&
        loadError == null &&
        items.length < ProtocolParamType.values.length;

    final nullLabel = switch (profile) {
      null => appLocalizations.protocolParamsNoProfile,
      _ => appLocalizations.protocolParamsEmpty,
    };

    return CommonScaffold(
      title: appLocalizations.protocolParams,
      primaryAction: canAddMore
          ? IconButtonData(
              glyph: AppGlyphs.add,
              tooltip: appLocalizations.protocolParamsAdd,
              onPressed: () => _openAddDialog(profile, savedRules),
            )
          : null,
      body: Builder(
        builder: (context) {
          final bottomInset = BottomInsetScope.of(context);
          final topPadding = context.contentTopPadding;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (profile != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(16, topPadding, 16, 8),
                  child: Row(
                    children: [
                      GlyphIcon(
                        AppGlyphs.profiles,
                        size: 16,
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          profile.realLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.labelLarge?.copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (isSupported && rawConfigError != null && loadError == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Material(
                    color: context.colorScheme.errorContainer,
                    shape: AppShape.md,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              appLocalizations
                                  .protocolParamsRawConfigLoadFailed,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: context.colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              if (isCustomProfile) {
                                ref.invalidate(setupStateProvider(profile.id));
                              } else {
                                ref.invalidate(
                                  rawProfileConfigProvider(profile.id),
                                );
                              }
                            },
                            child: Text(appLocalizations.retry),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: loadError != null && profile != null
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            24,
                            16,
                            24,
                            24 + bottomInset,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              NullStatus(
                                illustration: NullStatusIllustration.proxies,
                                label: userFacingErrorMessage(
                                  loadError,
                                  appLocalizations,
                                ),
                              ),
                              const SizedBox(height: 16),
                              FilledButton(
                                onPressed: () {
                                  ref.invalidate(
                                    protocolParamOverridesProvider(profile.id),
                                  );
                                  ref.invalidate(
                                    rawProfileConfigProvider(profile.id),
                                  );
                                },
                                child: Text(appLocalizations.retry),
                              ),
                            ],
                          ),
                        ),
                      )
                    : !isSupported || items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            24,
                            16,
                            24,
                            24 + bottomInset,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              NullStatusSwitcher(
                                isLoading: isLoading,
                                isEmpty: true,
                                isSearching: false,
                                nullStatus: NullStatus(
                                  illustration: NullStatusIllustration.proxies,
                                  label: isLoading ? null : nullLabel,
                                ),
                                child: const SizedBox.shrink(),
                              ),
                              if (canAddMore) ...[
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: () =>
                                      _openAddDialog(profile, savedRules),
                                  child: Text(
                                    appLocalizations.protocolParamsAdd,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          4,
                          16,
                          24 + bottomInset,
                        ),
                        itemCount: items.length,
                        itemBuilder: (_, index) {
                          final entry = items[index];
                          final rule = entry.rule;
                          return Padding(
                            key: ValueKey(
                              '${rule.profileId}_${rule.protocol.name}',
                            ),
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _ProtocolParamCard(
                              rule: rule,
                              isNew: entry.isNew,
                              expanded: _expandedProtocol == rule.protocol,
                              matchedCount: proxyCounts[rule.protocol] ?? 0,
                              uncachedProviderCount:
                                  cacheResult?.uncachedCount ?? 0,
                              countsLoading: rawConfigLoading,
                              countsFailed: rawConfigError != null,
                              onToggle: () => _toggleExpand(rule.protocol),
                              onCancel: () =>
                                  _handleCancel(rule, isNew: entry.isNew),
                              onSave: (saved) => _handleSaved(
                                saved,
                                targetProfileLabel: targetProfileLabel,
                                isNew: entry.isNew,
                              ),
                              onDelete: () =>
                                  _handleDelete(rule, isNew: entry.isNew),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProtocolParamCard extends StatefulWidget {
  final ProtocolParamOverride rule;
  final bool isNew;
  final bool expanded;
  final int matchedCount;
  final int uncachedProviderCount;
  final bool countsLoading;
  final bool countsFailed;
  final VoidCallback onToggle;
  final VoidCallback onCancel;
  final Future<String?> Function(ProtocolParamOverride rule) onSave;
  final VoidCallback onDelete;

  const _ProtocolParamCard({
    required this.rule,
    required this.isNew,
    required this.expanded,
    required this.matchedCount,
    required this.uncachedProviderCount,
    required this.countsLoading,
    required this.countsFailed,
    required this.onToggle,
    required this.onCancel,
    required this.onSave,
    required this.onDelete,
  });

  @override
  State<_ProtocolParamCard> createState() => _ProtocolParamCardState();
}

class _ProtocolParamCardState extends State<_ProtocolParamCard> {
  final Map<String, TextEditingController> _controllers = {};
  Map<String, ProtocolParamInputError> _fieldErrors = const {};
  late bool _fastOpen;
  late bool _zeroRtt;
  late bool _disableMtuDiscovery;
  var _dirty = false;
  var _saving = false;
  String? _errorText;

  List<ProtocolParamFieldSpec> get _specs =>
      fieldsForProtocol(widget.rule.protocol);

  @override
  void initState() {
    super.initState();
    for (final spec in _specs) {
      _controllers[spec.key] = TextEditingController();
    }
    _resetFromWidget();
  }

  @override
  void didUpdateWidget(covariant _ProtocolParamCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rule != widget.rule &&
        (oldWidget.isNew != widget.isNew || !widget.expanded || !_dirty)) {
      _resetFromWidget();
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _resetFromWidget() {
    for (final spec in _specs) {
      _controllers[spec.key]?.text = widget.rule.values[spec.key] ?? '';
    }
    _fastOpen = widget.rule.fastOpen;
    _zeroRtt = widget.rule.zeroRtt;
    _disableMtuDiscovery = widget.rule.disableMtuDiscovery;
    _fieldErrors = const {};
    _errorText = null;
    _dirty = false;
  }

  void _markDirty([String? key]) {
    _dirty = true;
    _errorText = null;
    if (key == null || _fieldErrors.isEmpty) {
      return;
    }
    final nextErrors = Map<String, ProtocolParamInputError>.from(_fieldErrors)
      ..remove(key);
    if (key == 'max-stream-receive-window' &&
        nextErrors['initial-stream-receive-window'] ==
            ProtocolParamInputError.initialExceedsMax) {
      nextErrors.remove('initial-stream-receive-window');
    } else if (key == 'max-connection-receive-window' &&
        nextErrors['initial-connection-receive-window'] ==
            ProtocolParamInputError.initialExceedsMax) {
      nextErrors.remove('initial-connection-receive-window');
    }
    _fieldErrors = nextErrors;
  }

  void _handleCancelPressed() {
    if (!widget.isNew) {
      setState(_resetFromWidget);
    }
    widget.onCancel();
  }

  Future<void> _handleSave() async {
    if (_saving) {
      return;
    }
    final rawInputs = {
      for (final spec in _specs) spec.key: _controllers[spec.key]?.text ?? '',
    };
    final validated = validateProtocolParamInputs(
      widget.rule.protocol,
      rawInputs,
    );
    if (validated.fieldErrors.isNotEmpty) {
      setState(() {
        _fieldErrors = validated.fieldErrors;
        _errorText = null;
      });
      return;
    }
    setState(() {
      _saving = true;
      _fieldErrors = const {};
      _errorText = null;
    });
    final nextRule = widget.rule.copyWith(
      values: validated.normalizedValues,
      fastOpen: _fastOpen,
      zeroRtt: _zeroRtt,
      disableMtuDiscovery: _disableMtuDiscovery,
    );
    final error = await widget.onSave(nextRule);
    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      if (error != null) {
        _errorText = error;
      } else {
        for (final spec in _specs) {
          _controllers[spec.key]?.text =
              validated.normalizedValues[spec.key] ?? '';
        }
        _dirty = false;
      }
    });
  }

  String _hintFor(
    ProtocolParamFieldSpec spec,
    AppLocalizations appLocalizations,
  ) {
    return switch (spec.kind) {
      ProtocolParamValueKind.rateMbPerSec =>
        appLocalizations.protocolParamsHintRate,
      ProtocolParamValueKind.windowMb =>
        spec.defaultHint == null
            ? appLocalizations.protocolParamsHintWindow
            : appLocalizations.protocolParamsHintWindowDefault(
                spec.defaultHint!,
              ),
      ProtocolParamValueKind.positiveInt =>
        appLocalizations.protocolParamsHintIntDefault(spec.defaultHint ?? 0),
      ProtocolParamValueKind.nonNegativeInt =>
        appLocalizations.protocolParamsHintMillisDefault(spec.defaultHint ?? 0),
    };
  }

  String? _previewFor(
    ProtocolParamFieldSpec spec,
    AppLocalizations appLocalizations,
  ) {
    final raw = _controllers[spec.key]?.text.trim() ?? '';
    if (raw.isEmpty) {
      return null;
    }
    final parsed = parseProtocolParamField(spec, raw);
    if (!parsed.isValid || parsed.numericValue == null) {
      return null;
    }
    return switch (spec.kind) {
      ProtocolParamValueKind.rateMbPerSec =>
        parsed.normalizedInput != null && parsed.normalizedInput != raw
            ? appLocalizations.protocolParamsPreviewRateRounded(
                parsed.normalizedInput!,
                parsed.numericValue!,
              )
            : appLocalizations.protocolParamsPreviewRate(parsed.numericValue!),
      ProtocolParamValueKind.windowMb =>
        appLocalizations.protocolParamsPreviewBytes(parsed.numericValue!),
      ProtocolParamValueKind.positiveInt ||
      ProtocolParamValueKind.nonNegativeInt => null,
    };
  }

  String _errorMessageFor(
    ProtocolParamInputError error,
    ProtocolParamFieldSpec spec,
    AppLocalizations appLocalizations,
  ) {
    return switch (error) {
      ProtocolParamInputError.invalidNumber =>
        appLocalizations.protocolParamsErrorInvalidNumber,
      ProtocolParamInputError.integerOnly =>
        appLocalizations.protocolParamsErrorIntegerOnly,
      ProtocolParamInputError.negativeNotAllowed =>
        appLocalizations.protocolParamsErrorNegative,
      ProtocolParamInputError.outOfRange =>
        appLocalizations.protocolParamsErrorOutOfRange(spec.maxValue),
      ProtocolParamInputError.initialExceedsMax =>
        appLocalizations.protocolParamsErrorInitialExceedsMax,
      ProtocolParamInputError.tooSmallRoundedToZero =>
        appLocalizations.protocolParamsErrorTooSmall,
    };
  }

  Widget _buildField(
    ProtocolParamFieldSpec spec,
    AppLocalizations appLocalizations,
  ) {
    final error = _fieldErrors[spec.key];
    return TextField(
      controller: _controllers[spec.key],
      enabled: !_saving,
      keyboardType:
          spec.kind == ProtocolParamValueKind.rateMbPerSec ||
              spec.kind == ProtocolParamValueKind.windowMb
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.number,
      decoration: InputDecoration(
        labelText: spec.key,
        hintText: _hintFor(spec, appLocalizations),
        helperText: error == null ? _previewFor(spec, appLocalizations) : null,
        errorText: error == null
            ? null
            : _errorMessageFor(error, spec, appLocalizations),
        helperMaxLines: 2,
        errorMaxLines: 2,
        isDense: true,
      ),
      onChanged: (_) => setState(() => _markDirty(spec.key)),
    );
  }

  Widget _buildSwitchRow({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: InkWell(
        customBorder: AppShape.md,
        onTap: _saving ? null : () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.textTheme.bodyMedium),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Switch(value: value, onChanged: _saving ? null : onChanged),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildFormFields(AppLocalizations appLocalizations) {
    final halfSpecs = _specs.where((item) => item.isHalfWidth).toList();
    final fullSpecs = _specs.where((item) => !item.isHalfWidth).toList();
    final previewRule = widget.rule.copyWith(
      values: {
        for (final spec in _specs) spec.key: _controllers[spec.key]?.text ?? '',
      },
    );
    final showSingleWindowTip = hasHysteriaSingleStreamWindow(previewRule);
    return [
      if (halfSpecs.length == 2) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _buildField(halfSpecs[0], appLocalizations)),
            const SizedBox(width: 12),
            Expanded(child: _buildField(halfSpecs[1], appLocalizations)),
          ],
        ),
        const SizedBox(height: 12),
      ],
      for (final spec in fullSpecs) ...[
        _buildField(spec, appLocalizations),
        const SizedBox(height: 12),
      ],
      // Intentional: these 2-on-1-off switches are always written per rule.
      if (widget.rule.protocol == ProtocolParamType.hysteria) ...[
        _buildSwitchRow(
          title: 'fast-open',
          value: _fastOpen,
          onChanged: (value) => setState(() {
            _fastOpen = value;
            _markDirty();
          }),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            appLocalizations.protocolParamsHysteriaWindowTip,
            style: context.textTheme.bodySmall?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (showSingleWindowTip)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              appLocalizations.protocolParamsHysteriaSingleWindowTip,
              style: context.textTheme.bodySmall?.copyWith(
                color: context.colorScheme.tertiary,
              ),
            ),
          ),
      ],
      if (widget.rule.protocol == ProtocolParamType.shadowquic) ...[
        _buildSwitchRow(
          title: 'zero-rtt',
          subtitle: appLocalizations.protocolParamsZeroRttTip,
          value: _zeroRtt,
          onChanged: (value) => setState(() {
            _zeroRtt = value;
            _markDirty();
          }),
        ),
        _buildSwitchRow(
          title: 'disable-mtu-discovery',
          value: _disableMtuDiscovery,
          onChanged: (value) => setState(() {
            _disableMtuDiscovery = value;
            _markDirty();
          }),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final activeCount = countActiveProtocolParamItems(widget.rule);
    final baseSummary = widget.countsLoading
        ? '...'
        : widget.countsFailed
        ? appLocalizations.protocolParamsRawConfigLoadFailed
        : appLocalizations.protocolParamsCardSummary(
            activeCount,
            widget.matchedCount,
          );
    final summaryText =
        !widget.countsLoading &&
            !widget.countsFailed &&
            widget.uncachedProviderCount > 0
        ? '$baseSummary · '
              '${appLocalizations.protocolParamsUncachedProviders(widget.uncachedProviderCount)}'
        : baseSummary;

    return Material(
      color: colorScheme.surfaceContainerLow,
      shape: AppShape.xl,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            customBorder: AppShape.xl,
            onTap: widget.onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  GlyphIcon(
                    AppGlyphs.sliders,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.rule.protocol.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textTheme.titleMedium,
                              ),
                            ),
                            if (widget.isNew) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: ShapeDecoration(
                                  color: colorScheme.secondaryContainer,
                                  shape: AppShape.sm,
                                ),
                                child: Text(
                                  appLocalizations.protocolParamsUnsavedBadge,
                                  style: context.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          summaryText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GlyphIcon(
                    widget.expanded
                        ? AppGlyphs.chevronUp
                        : AppGlyphs.chevronDown,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: widget.expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ExcludeFocus(
                          excluding: _saving,
                          child: AbsorbPointer(
                            absorbing: _saving,
                            child: Opacity(
                              opacity: _saving ? 0.6 : 1,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: _buildFormFields(appLocalizations),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          appLocalizations.protocolParamsLeaveBlankHint,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _errorText!,
                            style: context.textTheme.bodySmall?.copyWith(
                              color: colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            if (!widget.isNew)
                              TextButton(
                                onPressed: _saving ? null : widget.onDelete,
                                style: TextButton.styleFrom(
                                  foregroundColor: colorScheme.error,
                                ),
                                child: Text(appLocalizations.delete),
                              ),
                            const Spacer(),
                            TextButton(
                              onPressed: _saving ? null : _handleCancelPressed,
                              child: Text(appLocalizations.cancel),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: _saving ? null : _handleSave,
                              child: _saving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(appLocalizations.save),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
