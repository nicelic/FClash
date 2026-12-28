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

void showProxyChainsSheet(BuildContext context) {
  showSheet<void>(context: context, builder: (_) => const ProxyChainsView());
}

class ProxyChainsView extends ConsumerStatefulWidget {
  const ProxyChainsView({super.key});

  @override
  ConsumerState<ProxyChainsView> createState() => _ProxyChainsViewState();
}

class _ProxyChainsViewState extends ConsumerState<ProxyChainsView> {
  int? _expandedId;
  ProxyChain? _newDraft;

  @override
  void initState() {
    super.initState();
    ref.listenManual(currentProfileIdProvider, (previous, next) {
      if (previous != next && mounted) {
        setState(() {
          _expandedId = null;
          _newDraft = null;
        });
      }
    });
  }

  void _startAdd(
    Profile profile,
    List<ProxyChain> existing,
    ProxyChainDefaults defaults,
  ) {
    final draft = ProxyChain(
      id: snowflake.id,
      profileId: profile.id,
      name: '',
      strategy: defaults.strategy,
      testUrl: defaults.testUrl,
      interval: defaults.interval,
      timeout: defaults.timeout,
      maxFailedTimes: defaults.maxFailedTimes,
      lazy: defaults.lazy,
      tolerance: defaults.tolerance,
      expectedStatus: defaults.expectedStatus,
      order: existing.length,
    );
    setState(() {
      _newDraft = draft;
      _expandedId = draft.id;
    });
  }

  Future<void> _openDefaultsDialog({
    required Profile profile,
    required int existingCount,
    required ProxyChainDefaults initial,
    required String fallbackTestUrl,
  }) async {
    await dialogs.showCommonDialog<void>(
      child: _ProxyChainDefaultsDialog(
        profileId: profile.id,
        existingCount: existingCount,
        initial: initial,
        fallbackTestUrl: fallbackTestUrl,
      ),
    );
  }

  void _toggleExpand(int id) {
    setState(() {
      _expandedId = _expandedId == id ? null : id;
    });
  }

  void _handleCancel(ProxyChain chain, {required bool isNew}) {
    setState(() {
      if (isNew && _newDraft?.id == chain.id) {
        _newDraft = null;
      }
      if (_expandedId == chain.id) {
        _expandedId = null;
      }
    });
  }

  Future<String?> _handleSaved(
    ProxyChain saved, {
    required bool isNew,
    String? oldName,
  }) async {
    final appLocalizations = context.appLocalizations;
    try {
      await ref
          .read(profilesActionProvider.notifier)
          .saveProxyChain(saved, previousName: oldName);
    } catch (error) {
      return userFacingErrorMessage(error, appLocalizations);
    }
    if (!mounted) {
      return null;
    }
    // Guard against profile switches while save was in flight.
    final isSameProfile = ref.read(currentProfileIdProvider) == saved.profileId;
    setState(() {
      if (isNew &&
          _newDraft?.profileId == saved.profileId &&
          _newDraft?.id == saved.id) {
        _newDraft = null;
      }
      if (isSameProfile && _expandedId == saved.id) {
        _expandedId = null;
      }
    });
    return null;
  }

  Future<void> _handleDelete(ProxyChain chain, {required bool isNew}) async {
    if (isNew) {
      _handleCancel(chain, isNew: true);
      return;
    }
    final appLocalizations = context.appLocalizations;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(appLocalizations.delete),
        content: Text(appLocalizations.proxyChainDeleteConfirm(chain.name)),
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
      () => ref.read(profilesActionProvider.notifier).deleteProxyChain(chain),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      if (ref.read(currentProfileIdProvider) == chain.profileId &&
          _expandedId == chain.id) {
        _expandedId = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(currentProfileProvider);
    final rawSettingsTestUrl = ref.watch(
      appSettingProvider.select((state) => state.testUrl),
    );
    final settingsTestUrl = rawSettingsTestUrl.trim().isEmpty
        ? defaultTestUrl
        : rawSettingsTestUrl.trim();
    final profileDefaults = resolveProxyChainDefaults(
      profile?.proxyChainDefaults,
      settingsTestUrl,
    );
    final isSupported = profile != null && profile.type != ProfileType.custom;
    final chainsAsync = isSupported
        ? ref.watch(proxyChainsProvider(profile.id))
        : null;
    final rawConfigAsync = isSupported
        ? ref.watch(effectiveProfileConfigProvider(profile.id))
        : null;
    final chains = chainsAsync?.value ?? const <ProxyChain>[];
    final rawConfig = rawConfigAsync?.value ?? const <String, dynamic>{};

    if (isSupported && chainsAsync?.hasValue == true) {
      final expandedId = _expandedId;
      final draftId = _newDraft?.id;
      if (expandedId != null &&
          expandedId != draftId &&
          chains.every((item) => item.id != expandedId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _expandedId == expandedId) {
            setState(() => _expandedId = null);
          }
        });
      }
    }

    final proxyMap = extractRawProxyMap(rawConfig);
    final allRawProxyNames = extractAllRawProxyNames(rawConfig);
    final rawGroupNames = extractRawGroupNames(rawConfig);
    final selectableRelayGroups = extractSelectableRelayGroupNames(rawConfig);
    final items = <({ProxyChain chain, bool isNew})>[
      for (final chain in chains) (chain: chain, isNew: false),
      if (_newDraft case final draft? when draft.profileId == profile?.id)
        (chain: draft, isNew: true),
    ];

    final isLoading =
        isSupported &&
        ((chainsAsync?.isLoading ?? false) &&
                !(chainsAsync?.hasValue ?? false) ||
            (rawConfigAsync?.isLoading ?? false) &&
                !(rawConfigAsync?.hasValue ?? false));
    final loadError = isSupported
        ? (!(chainsAsync?.hasValue ?? false) ? chainsAsync?.error : null) ??
              (!(rawConfigAsync?.hasValue ?? false)
                  ? rawConfigAsync?.error
                  : null)
        : null;

    final nullLabel = switch (profile) {
      null => appLocalizations.proxyChainNoProfile,
      _ when profile.type == ProfileType.custom =>
        appLocalizations.proxyChainCustomUnsupported,
      _ => appLocalizations.proxyChainEmpty,
    };

    return CommonScaffold(
      title: appLocalizations.proxyChains,
      iconActions: [
        if (isSupported && !isLoading && loadError == null)
          IconButtonData(
            glyph: AppGlyphs.settings,
            tooltip: appLocalizations.proxyChainDefaultsTitle,
            onPressed: () => _openDefaultsDialog(
              profile: profile,
              existingCount: chains.length,
              initial: profileDefaults,
              fallbackTestUrl: settingsTestUrl,
            ),
          ),
      ],
      primaryAction: isSupported && !isLoading && loadError == null
          ? IconButtonData(
              glyph: AppGlyphs.add,
              tooltip: appLocalizations.proxyChainAdd,
              onPressed: () => _startAdd(profile, chains, profileDefaults),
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
                                    proxyChainsProvider(profile.id),
                                  );
                                  ref.invalidate(
                                    effectiveProfileConfigProvider(profile.id),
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
                    : NullStatusSwitcher(
                        isLoading: isLoading,
                        isEmpty: !isSupported || items.isEmpty,
                        isSearching: false,
                        nullStatus: NullStatus(
                          illustration: NullStatusIllustration.proxies,
                          label: isLoading ? null : nullLabel,
                        ),
                        child: ListView.builder(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            profile == null ? topPadding : 4,
                            16,
                            24 + bottomInset,
                          ),
                          itemCount: items.length,
                          itemBuilder: (_, index) {
                            final entry = items[index];
                            final chain = entry.chain;
                            return Padding(
                              key: ValueKey('${chain.profileId}_${chain.id}'),
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _ProxyChainCard(
                                chain: chain,
                                isNew: entry.isNew,
                                expanded: _expandedId == chain.id,
                                profileDefaults: profileDefaults,
                                fallbackTestUrl: settingsTestUrl,
                                proxyMap: proxyMap,
                                selectableRelayGroups: selectableRelayGroups,
                                rawGroupNames: rawGroupNames,
                                takenNames: {
                                  ...proxyChainReservedNames,
                                  ...allRawProxyNames,
                                  ...rawGroupNames,
                                  for (final other in chains)
                                    if (other.id != chain.id) other.name.trim(),
                                },
                                onToggle: () => _toggleExpand(chain.id),
                                onCancel: () =>
                                    _handleCancel(chain, isNew: entry.isNew),
                                onSave: (saved) => _handleSaved(
                                  saved,
                                  isNew: entry.isNew,
                                  oldName: entry.isNew ? null : chain.name,
                                ),
                                onDelete: () =>
                                    _handleDelete(chain, isNew: entry.isNew),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProxyChainCard extends StatefulWidget {
  final ProxyChain chain;
  final bool isNew;
  final bool expanded;
  final ProxyChainDefaults profileDefaults;
  final String fallbackTestUrl;
  final Map<String, Map<String, dynamic>> proxyMap;
  final Set<String> selectableRelayGroups;
  final Set<String> rawGroupNames;
  final Set<String> takenNames;
  final VoidCallback onToggle;
  final VoidCallback onCancel;
  final Future<String?> Function(ProxyChain chain) onSave;
  final VoidCallback onDelete;

  const _ProxyChainCard({
    required this.chain,
    required this.isNew,
    required this.expanded,
    required this.profileDefaults,
    required this.fallbackTestUrl,
    required this.proxyMap,
    required this.selectableRelayGroups,
    required this.rawGroupNames,
    required this.takenNames,
    required this.onToggle,
    required this.onCancel,
    required this.onSave,
    required this.onDelete,
  });

  @override
  State<_ProxyChainCard> createState() => _ProxyChainCardState();
}

class _ProxyChainCardState extends State<_ProxyChainCard> {
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _intervalController;
  late final TextEditingController _timeoutController;
  late final TextEditingController _maxFailedController;
  late final TextEditingController _toleranceController;
  late final TextEditingController _statusController;

  late List<String> _relayNodes;
  late List<List<String>> _extraRelayHops;
  late List<String> _landingNodes;
  late ProxyChainStrategy _strategy;
  late bool _lazy;
  var _advancedExpanded = false;
  var _dirty = false;
  var _saving = false;
  var _externalUpdateConflict = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _urlController = TextEditingController();
    _intervalController = TextEditingController();
    _timeoutController = TextEditingController();
    _maxFailedController = TextEditingController();
    _toleranceController = TextEditingController();
    _statusController = TextEditingController();
    _resetFromWidget();
  }

  @override
  void didUpdateWidget(covariant _ProxyChainCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chain != widget.chain && !_saving) {
      if (!widget.expanded || !_dirty) {
        _resetFromWidget();
      } else {
        _externalUpdateConflict = true;
      }
    }
  }

  void _resetFromWidget() {
    final chain = widget.chain;
    _nameController.text = chain.name;
    _urlController.text = chain.testUrl;
    _intervalController.text = chain.interval.toString();
    _timeoutController.text = chain.timeout.toString();
    _maxFailedController.text = chain.maxFailedTimes.toString();
    _toleranceController.text = chain.tolerance.toString();
    _statusController.text = chain.expectedStatus;
    _relayNodes = List<String>.from(chain.relayNodes);
    _extraRelayHops = [
      for (final stage in chain.extraRelayHops) List<String>.from(stage),
    ];
    _landingNodes = List<String>.from(chain.landingNodes);
    _strategy = chain.strategy;
    _lazy = chain.lazy;
    _dirty = false;
    _externalUpdateConflict = false;
    _errorText = null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _intervalController.dispose();
    _timeoutController.dispose();
    _maxFailedController.dispose();
    _toleranceController.dispose();
    _statusController.dispose();
    super.dispose();
  }

  void _markDirty() {
    _dirty = true;
    _errorText = null;
  }

  List<List<String>> get _allStages => [
    _relayNodes,
    ..._extraRelayHops,
    _landingNodes,
  ];

  void _setStageNodes(int stageIndex, List<String> next) {
    if (stageIndex == 0) {
      _relayNodes = next;
    } else if (stageIndex <= _extraRelayHops.length) {
      _extraRelayHops[stageIndex - 1] = next;
    } else {
      _landingNodes = next;
    }
  }

  void _addRelayHop() {
    if (_allStages.length >= proxyChainMaxHops) {
      return;
    }
    setState(() {
      _extraRelayHops = [..._extraRelayHops, <String>[]];
      _markDirty();
    });
  }

  void _removeRelayHop(int extraIndex) {
    if (extraIndex < 0 || extraIndex >= _extraRelayHops.length) {
      return;
    }
    setState(() {
      final next = List<List<String>>.from(_extraRelayHops);
      next.removeAt(extraIndex);
      _extraRelayHops = next;
      _markDirty();
    });
  }

  Future<void> _pickNodes({required int stageIndex}) async {
    final stages = _allStages;
    final current = stages[stageIndex];
    final isEntry = stageIndex == 0;
    final isLanding = stageIndex == stages.length - 1;
    final otherSet = <String>{
      for (var i = 0; i < stages.length; i++)
        if (i != stageIndex) ...stages[i],
    };
    final otherCounts = [
      for (var i = 0; i < stages.length; i++)
        if (i != stageIndex) stages[i].length,
    ];
    final candidates = [
      for (final entry in widget.proxyMap.entries)
        if (!otherSet.contains(entry.key)) entry.key,
      if (isEntry)
        for (final groupName in widget.selectableRelayGroups)
          if (!otherSet.contains(groupName) &&
              !widget.proxyMap.containsKey(groupName))
            groupName,
    ];
    final appLocalizations = context.appLocalizations;
    final title = isLanding
        ? appLocalizations.proxyChainLandingNodes
        : (_extraRelayHops.isEmpty
              ? appLocalizations.proxyChainRelayNodes
              : appLocalizations.proxyChainRelayHopLabel(stageIndex + 1));
    final picked = await showSheet<List<String>>(
      context: context,
      builder: (_) => _NodePickerSheet(
        title: title,
        candidates: candidates,
        proxyMap: widget.proxyMap,
        groupNames: isEntry ? widget.selectableRelayGroups : const {},
        initialSelected: current,
        otherStageCounts: otherCounts,
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _setStageNodes(stageIndex, picked);
      _markDirty();
    });
  }

  void _removeNode(String name, {required int stageIndex}) {
    final current = _allStages[stageIndex];
    setState(() {
      _setStageNodes(
        stageIndex,
        current.where((item) => item != name).toList(),
      );
      _markDirty();
    });
  }

  void _moveNode(int index, int delta, {required int stageIndex}) {
    final source = _allStages[stageIndex];
    final target = index + delta;
    if (target < 0 || target >= source.length) {
      return;
    }
    setState(() {
      final next = List<String>.from(source);
      final moved = next.removeAt(index);
      next.insert(target, moved);
      _setStageNodes(stageIndex, next);
      _markDirty();
    });
  }

  void _applyDefaultsToControllers(ProxyChainDefaults defaults) {
    _urlController.text = defaults.testUrl;
    _intervalController.text = defaults.interval.toString();
    _timeoutController.text = defaults.timeout.toString();
    _maxFailedController.text = defaults.maxFailedTimes.toString();
    _toleranceController.text = defaults.tolerance.toString();
    _statusController.text = defaults.expectedStatus;
    _strategy = defaults.strategy;
    _lazy = defaults.lazy;
  }

  Future<void> _pickTestUrl() async {
    final picked = await _showProxyChainTestUrlPicker(
      currentUrl: _urlController.text.trim(),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _urlController.text = picked;
      _markDirty();
    });
  }

  Future<void> _submit() async {
    if (_saving) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    final name = _nameController.text.trim();
    if (_externalUpdateConflict) {
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(appLocalizations.tip),
          content: Text(appLocalizations.proxyChainOverwriteConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(appLocalizations.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(appLocalizations.confirm),
            ),
          ],
        ),
      );
      if (overwrite != true || !mounted) {
        return;
      }
    }
    final stages = _allStages;
    final usesAutoCheck = stages.any((stage) => stage.length > 1);
    var interval = widget.chain.interval;
    var timeout = widget.chain.timeout;
    var maxFailedTimes = widget.chain.maxFailedTimes;
    var tolerance = widget.chain.tolerance;
    var testUrl = widget.chain.testUrl;
    var expectedStatus = widget.chain.expectedStatus;
    if (usesAutoCheck) {
      final parsed = _parseProxyChainTestSettings(
        strategy: _strategy,
        rawUrl: _urlController.text,
        rawInterval: _intervalController.text,
        rawTimeout: _timeoutController.text,
        rawMaxFailed: _maxFailedController.text,
        rawTolerance: _toleranceController.text,
        rawStatus: _statusController.text,
        lazy: _lazy,
        fallbackTestUrl: widget.fallbackTestUrl,
        localizations: appLocalizations,
      );
      if (parsed.error != null) {
        setState(() => _errorText = parsed.error);
        return;
      }
      final settings = parsed.settings!;
      testUrl = settings.testUrl;
      expectedStatus = settings.expectedStatus;
      interval = settings.interval;
      timeout = settings.timeout;
      maxFailedTimes = settings.maxFailedTimes;
      tolerance = settings.tolerance;
    }
    final candidate = widget.chain.copyWith(
      name: name,
      relayNodes: _relayNodes,
      extraRelayHops: _extraRelayHops,
      landingNodes: _landingNodes,
      strategy: _strategy,
      testUrl: testUrl,
      interval: interval,
      timeout: timeout,
      maxFailedTimes: maxFailedTimes,
      lazy: _lazy,
      tolerance: tolerance,
      expectedStatus: expectedStatus,
    );
    final validationError = validateProxyChainFields(
      candidate,
      existingChainNames: widget.takenNames,
      rawProxyAllNames: const {},
      rawGroupNames: widget.rawGroupNames,
    );
    if (validationError != null) {
      setState(
        () => _errorText = proxyChainValidationErrorMessage(
          validationError,
          localizations: appLocalizations,
        ),
      );
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });
    final error = await widget.onSave(candidate);
    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      if (error != null) {
        _errorText = error;
      } else {
        _dirty = false;
        _externalUpdateConflict = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final stages = _allStages;
    final usesAutoCheck = stages.any((stage) => stage.length > 1);
    final stageCounts = [for (final stage in stages) stage.length];
    final totalPairs = stageCounts.fold<int>(1, (acc, count) => acc * count);
    final estimatedDerived = estimateProxyChainDerivedProxyCount(stageCounts);
    final effectiveInterval = _intervalController.text.trim().isEmpty
        ? proxyChainDefaultIntervalSeconds
        : (int.tryParse(_intervalController.text.trim()) ??
              proxyChainDefaultIntervalSeconds);
    final effectiveTimeout = _timeoutController.text.trim().isEmpty
        ? proxyChainDefaultTimeoutMillis
        : (int.tryParse(_timeoutController.text.trim()) ??
              proxyChainDefaultTimeoutMillis);
    final effectiveMaxFailed = _maxFailedController.text.trim().isEmpty
        ? proxyChainDefaultMaxFailedTimes
        : (int.tryParse(_maxFailedController.text.trim()) ??
              proxyChainDefaultMaxFailedTimes);
    final effectiveTolerance = _toleranceController.text.trim().isEmpty
        ? proxyChainDefaultToleranceMillis
        : (int.tryParse(_toleranceController.text.trim()) ??
              proxyChainDefaultToleranceMillis);
    final effectiveUrl = _urlController.text.trim().isEmpty
        ? widget.fallbackTestUrl
        : _urlController.text.trim();
    final effectiveStatus = _statusController.text.trim();
    final currentDefaultsSnapshot = ProxyChainDefaults(
      strategy: _strategy,
      testUrl: effectiveUrl,
      interval: effectiveInterval,
      timeout: effectiveTimeout,
      maxFailedTimes: effectiveMaxFailed,
      lazy: _lazy,
      tolerance: effectiveTolerance,
      expectedStatus: effectiveStatus,
    );
    final isCustomized =
        currentDefaultsSnapshot !=
        resolveProxyChainDefaults(
          widget.profileDefaults,
          widget.fallbackTestUrl,
        );
    final strategySummary = _strategy == ProxyChainStrategy.fallback
        ? appLocalizations.proxyChainStrategyFallback
        : appLocalizations.proxyChainStrategyUrlTest;
    final titleText = widget.isNew && widget.chain.name.isEmpty
        ? appLocalizations.proxyChainAdd
        : widget.chain.name;
    final baseSummary = _extraRelayHops.isEmpty
        ? '${appLocalizations.proxyChainRelayNodes}: ${_relayNodes.length}  ·  '
              '${appLocalizations.proxyChainLandingNodes}: ${_landingNodes.length}'
        : '${appLocalizations.proxyChainHopCountSummary(stages.length)}  ·  '
              '${[for (var i = 0; i < stages.length - 1; i++) '${appLocalizations.proxyChainRelayHopLabel(i + 1)}: ${stages[i].length}'].join('  ·  ')}'
              '  ·  ${appLocalizations.proxyChainLandingNodes}: ${_landingNodes.length}';
    final summaryText = usesAutoCheck
        ? '$baseSummary  ·  $strategySummary'
        : '$baseSummary  ·  ${appLocalizations.proxyChainSinglePathTag}';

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
                    AppGlyphs.link,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.titleMedium,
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
                                children: [
                                  if (_externalUpdateConflict) ...[
                                    _HintBanner(
                                      text: appLocalizations
                                          .proxyChainExternalChangedWarning,
                                      isWarning: true,
                                    ),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: TextButton(
                                        onPressed: () =>
                                            setState(_resetFromWidget),
                                        child: Text(
                                          appLocalizations
                                              .proxyChainReloadLatest,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                  TextField(
                                    controller: _nameController,
                                    decoration: InputDecoration(
                                      labelText:
                                          appLocalizations.proxyChainName,
                                      isDense: true,
                                    ),
                                    onChanged: (_) => setState(_markDirty),
                                  ),
                                  const SizedBox(height: 12),
                                  _NodeSelectionSection(
                                    label: _extraRelayHops.isEmpty
                                        ? appLocalizations.proxyChainRelayNodes
                                        : appLocalizations
                                              .proxyChainRelayHopLabel(1),
                                    nodes: _relayNodes,
                                    missingNodes: {
                                      for (final node in _relayNodes)
                                        if (!widget.proxyMap.containsKey(
                                              node,
                                            ) &&
                                            !widget.selectableRelayGroups
                                                .contains(node))
                                          node,
                                    },
                                    onAdd: () => _pickNodes(stageIndex: 0),
                                    onRemove: (name) =>
                                        _removeNode(name, stageIndex: 0),
                                    onMove: (index, delta) =>
                                        _moveNode(index, delta, stageIndex: 0),
                                  ),
                                  for (
                                    var i = 0;
                                    i < _extraRelayHops.length;
                                    i++
                                  ) ...[
                                    const SizedBox(height: 12),
                                    _NodeSelectionSection(
                                      label: appLocalizations
                                          .proxyChainRelayHopLabel(i + 2),
                                      nodes: _extraRelayHops[i],
                                      missingNodes: {
                                        for (final node in _extraRelayHops[i])
                                          if (!widget.proxyMap.containsKey(
                                            node,
                                          ))
                                            node,
                                      },
                                      onAdd: () =>
                                          _pickNodes(stageIndex: i + 1),
                                      onRemove: (name) =>
                                          _removeNode(name, stageIndex: i + 1),
                                      onMove: (index, delta) => _moveNode(
                                        index,
                                        delta,
                                        stageIndex: i + 1,
                                      ),
                                      onRemoveStage: () => _removeRelayHop(i),
                                    ),
                                  ],
                                  if (stages.length < proxyChainMaxHops) ...[
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: OutlinedButton.icon(
                                        onPressed: _addRelayHop,
                                        icon: const GlyphIcon(
                                          AppGlyphs.add,
                                          size: 16,
                                        ),
                                        label: Text(
                                          '${appLocalizations.proxyChainAddRelayHop}'
                                          ' (${appLocalizations.proxyChainHopProgress(stages.length, proxyChainMaxHops)})',
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  _NodeSelectionSection(
                                    label:
                                        appLocalizations.proxyChainLandingNodes,
                                    nodes: _landingNodes,
                                    missingNodes: {
                                      for (final node in _landingNodes)
                                        if (!widget.proxyMap.containsKey(node))
                                          node,
                                    },
                                    onAdd: () => _pickNodes(
                                      stageIndex: stages.length - 1,
                                    ),
                                    onRemove: (name) => _removeNode(
                                      name,
                                      stageIndex: stages.length - 1,
                                    ),
                                    onMove: (index, delta) => _moveNode(
                                      index,
                                      delta,
                                      stageIndex: stages.length - 1,
                                    ),
                                  ),
                                  if (widget
                                      .selectableRelayGroups
                                      .isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    _HintBanner(
                                      text: appLocalizations
                                          .proxyChainEntryGroupHint,
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  _HintBanner(
                                    text: usesAutoCheck
                                        ? appLocalizations
                                              .proxyChainAutoCheckHint
                                        : appLocalizations
                                              .proxyChainSingleNodeHint,
                                  ),
                                  if (totalPairs >= 30 ||
                                      estimatedDerived >= 40) ...[
                                    const SizedBox(height: 8),
                                    _HintBanner(
                                      text: estimatedDerived > totalPairs
                                          ? appLocalizations
                                                .proxyChainDerivedCountTip(
                                                  estimatedDerived,
                                                )
                                          : appLocalizations
                                                .proxyChainHighCountTip,
                                      isWarning: true,
                                    ),
                                  ],
                                  if (usesAutoCheck) ...[
                                    const SizedBox(height: 12),
                                    Material(
                                      color: colorScheme.surfaceContainerHighest
                                          .withValues(alpha: 0.4),
                                      shape: AppShape.md,
                                      clipBehavior: Clip.antiAlias,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          InkWell(
                                            customBorder: AppShape.md,
                                            onTap: () => setState(
                                              () => _advancedExpanded =
                                                  !_advancedExpanded,
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 10,
                                                  ),
                                              child: Row(
                                                children: [
                                                  GlyphIcon(
                                                    AppGlyphs.sliders,
                                                    size: 16,
                                                    color: colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          appLocalizations
                                                              .proxyChainAdvancedSettings,
                                                          style: context
                                                              .textTheme
                                                              .labelLarge,
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          '$strategySummary · ${effectiveInterval}s · ${effectiveTimeout}ms · '
                                                          '${isCustomized ? appLocalizations.proxyChainCustomizedTag : appLocalizations.proxyChainUsingDefaultsTag}',
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: context
                                                              .textTheme
                                                              .bodySmall
                                                              ?.copyWith(
                                                                color:
                                                                    isCustomized
                                                                    ? colorScheme
                                                                          .primary
                                                                    : colorScheme
                                                                          .onSurfaceVariant,
                                                              ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  GlyphIcon(
                                                    _advancedExpanded
                                                        ? AppGlyphs.chevronUp
                                                        : AppGlyphs.chevronDown,
                                                    size: 18,
                                                    color: colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          AnimatedSize(
                                            duration: const Duration(
                                              milliseconds: 200,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            child: _advancedExpanded
                                                ? Padding(
                                                    padding:
                                                        const EdgeInsets.fromLTRB(
                                                          12,
                                                          4,
                                                          12,
                                                          12,
                                                        ),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .stretch,
                                                      children: [
                                                        _ProxyChainTestSettingsFields(
                                                          strategy: _strategy,
                                                          urlController:
                                                              _urlController,
                                                          intervalController:
                                                              _intervalController,
                                                          timeoutController:
                                                              _timeoutController,
                                                          maxFailedController:
                                                              _maxFailedController,
                                                          toleranceController:
                                                              _toleranceController,
                                                          statusController:
                                                              _statusController,
                                                          lazy: _lazy,
                                                          fallbackTestUrl: widget
                                                              .fallbackTestUrl,
                                                          onStrategyChanged:
                                                              (value) {
                                                                setState(() {
                                                                  _strategy =
                                                                      value;
                                                                  _markDirty();
                                                                });
                                                              },
                                                          onLazyChanged:
                                                              (value) {
                                                                setState(() {
                                                                  _lazy = value;
                                                                  _markDirty();
                                                                });
                                                              },
                                                          onPickTestUrl:
                                                              _pickTestUrl,
                                                          onChanged: () =>
                                                              setState(
                                                                _markDirty,
                                                              ),
                                                        ),
                                                        if (isCustomized)
                                                          Align(
                                                            alignment:
                                                                AlignmentDirectional
                                                                    .centerEnd,
                                                            child: TextButton.icon(
                                                              onPressed: () {
                                                                setState(() {
                                                                  _applyDefaultsToControllers(
                                                                    widget
                                                                        .profileDefaults,
                                                                  );
                                                                  _markDirty();
                                                                });
                                                              },
                                                              icon:
                                                                  const GlyphIcon(
                                                                    AppGlyphs
                                                                        .reset,
                                                                    size: 16,
                                                                  ),
                                                              label: Text(
                                                                appLocalizations
                                                                    .proxyChainResetToProfileDefaults,
                                                              ),
                                                            ),
                                                          ),
                                                      ],
                                                    ),
                                                  )
                                                : const SizedBox.shrink(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _errorText!,
                            style: context.textTheme.bodySmall?.copyWith(
                              color: colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            TextButton(
                              onPressed: _saving ? null : widget.onDelete,
                              style: TextButton.styleFrom(
                                foregroundColor: colorScheme.error,
                              ),
                              child: Text(appLocalizations.delete),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: _saving
                                  ? null
                                  : () {
                                      setState(_resetFromWidget);
                                      widget.onCancel();
                                    },
                              child: Text(appLocalizations.cancel),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: _saving ? null : _submit,
                              child: Text(appLocalizations.save),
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

class _NodeSelectionSection extends StatelessWidget {
  final String label;
  final List<String> nodes;
  final Set<String> missingNodes;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;
  final void Function(int index, int delta) onMove;
  final VoidCallback? onRemoveStage;

  const _NodeSelectionSection({
    required this.label,
    required this.nodes,
    required this.missingNodes,
    required this.onAdd,
    required this.onRemove,
    required this.onMove,
    this.onRemoveStage,
  });

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$label '
                '(${appLocalizations.proxyChainSelectedCount(nodes.length)})',
                style: context.textTheme.labelLarge,
              ),
            ),
            if (onRemoveStage != null)
              IconButton(
                tooltip: appLocalizations.proxyChainRemoveHop,
                visualDensity: VisualDensity.compact,
                onPressed: onRemoveStage,
                icon: GlyphIcon(
                  AppGlyphs.delete,
                  size: 16,
                  color: colorScheme.error,
                ),
              ),
            TextButton(
              onPressed: onAdd,
              child: Text(appLocalizations.proxyChainSelectNodes),
            ),
          ],
        ),
        if (nodes.length == 1)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              InputChip(
                avatar: missingNodes.contains(nodes.first)
                    ? GlyphIcon(
                        AppGlyphs.warning,
                        size: 16,
                        color: colorScheme.error,
                      )
                    : null,
                label: Text(
                  missingNodes.contains(nodes.first)
                      ? '${nodes.first} (${appLocalizations.proxyChainMissingNodeTag})'
                      : nodes.first,
                  overflow: TextOverflow.ellipsis,
                  style: missingNodes.contains(nodes.first)
                      ? TextStyle(color: colorScheme.error)
                      : null,
                ),
                onDeleted: () => onRemove(nodes.first),
              ),
            ],
          )
        else if (nodes.length > 1)
          Column(
            children: [
              for (var i = 0; i < nodes.length; i++)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: missingNodes.contains(nodes[i])
                          ? colorScheme.errorContainer.withValues(alpha: 0.45)
                          : colorScheme.surfaceContainerHighest.withValues(
                              alpha: 0.45,
                            ),
                      shape: AppShape.md,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 4),
                      child: Row(
                        children: [
                          Text(
                            '${i + 1}',
                            style: context.textTheme.labelSmall?.copyWith(
                              color: missingNodes.contains(nodes[i])
                                  ? colorScheme.error
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              missingNodes.contains(nodes[i])
                                  ? '${nodes[i]} (${appLocalizations.proxyChainMissingNodeTag})'
                                  : nodes[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodyMedium?.copyWith(
                                color: missingNodes.contains(nodes[i])
                                    ? colorScheme.error
                                    : null,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '${appLocalizations.sort} ↑',
                            visualDensity: VisualDensity.compact,
                            onPressed: i == 0 ? null : () => onMove(i, -1),
                            icon: const GlyphIcon(
                              AppGlyphs.chevronUp,
                              size: 16,
                            ),
                          ),
                          IconButton(
                            tooltip: '${appLocalizations.sort} ↓',
                            visualDensity: VisualDensity.compact,
                            onPressed: i == nodes.length - 1
                                ? null
                                : () => onMove(i, 1),
                            icon: const GlyphIcon(
                              AppGlyphs.chevronDown,
                              size: 16,
                            ),
                          ),
                          IconButton(
                            tooltip: appLocalizations.delete,
                            visualDensity: VisualDensity.compact,
                            onPressed: () => onRemove(nodes[i]),
                            icon: GlyphIcon(
                              AppGlyphs.close,
                              size: 16,
                              color: colorScheme.error,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _HintBanner extends StatelessWidget {
  final String text;
  final bool isWarning;

  const _HintBanner({required this.text, this.isWarning = false});

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final fg = isWarning ? colorScheme.error : colorScheme.onSurfaceVariant;
    final bg = isWarning
        ? colorScheme.errorContainer.withValues(alpha: 0.45)
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.6);
    return DecoratedBox(
      decoration: ShapeDecoration(color: bg, shape: AppShape.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlyphIcon(
              isWarning ? AppGlyphs.warning : AppGlyphs.info,
              size: 16,
              color: fg,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: context.textTheme.bodySmall?.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NodePickerSheet extends StatefulWidget {
  final String title;
  final List<String> candidates;
  final Map<String, Map<String, dynamic>> proxyMap;
  final Set<String> groupNames;
  final List<String> initialSelected;
  final List<int> otherStageCounts;

  const _NodePickerSheet({
    required this.title,
    required this.candidates,
    required this.proxyMap,
    this.groupNames = const {},
    required this.initialSelected,
    required this.otherStageCounts,
  });

  @override
  State<_NodePickerSheet> createState() => _NodePickerSheetState();
}

class _NodePickerSheetState extends State<_NodePickerSheet> {
  late final TextEditingController _searchController;
  late final List<String> _selected;
  late final Set<String> _missingNames;
  late final List<String> _allOptions;
  String _query = '';
  String? _limitWarning;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _selected = List<String>.from(widget.initialSelected);
    final candidateSet = widget.candidates.toSet();
    final missing = [
      for (final name in widget.initialSelected)
        if (!candidateSet.contains(name)) name,
    ];
    _missingNames = missing.toSet();
    _allOptions = [...missing, ...widget.candidates];
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggle(String name) {
    setState(() {
      _limitWarning = null;
      if (_selected.contains(name)) {
        _selected.remove(name);
        return;
      }
      final nextCount = _selected.length + 1;
      final nextCounts = [...widget.otherStageCounts, nextCount];
      if (!canSetProxyChainHopCounts(nextCounts)) {
        _limitWarning = nextCounts.length == 2
            ? context.appLocalizations.proxyChainDualLimitTip
            : context.appLocalizations.proxyChainCombinationLimitTip(
                proxyChainMaxTotalCombinations,
              );
        return;
      }
      _selected.add(name);
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _allOptions
        : [
            for (final name in _allOptions)
              if (name.toLowerCase().contains(query)) name,
          ];
    return CommonScaffold(
      title: widget.title,
      primaryAction: IconButtonData(
        glyph: AppGlyphs.check,
        tooltip: appLocalizations.confirm,
        onPressed: () => Navigator.of(context).pop(_selected),
      ),
      body: Builder(
        builder: (context) {
          final bottomInset = BottomInsetScope.of(context);
          final topPadding = context.contentTopPadding;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, topPadding, 16, 8),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: appLocalizations.search,
                    prefixIcon: const Padding(
                      padding: EdgeInsets.all(12),
                      child: GlyphIcon(AppGlyphs.search, size: 18),
                    ),
                    isDense: true,
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              if (_limitWarning != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: _HintBanner(text: _limitWarning!, isWarning: true),
                ),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + bottomInset),
                  itemCount: filtered.length,
                  itemBuilder: (_, index) {
                    final name = filtered[index];
                    final isMissing = _missingNames.contains(name);
                    final isGroup = widget.groupNames.contains(name);
                    final type = isMissing
                        ? appLocalizations.unknown
                        : (isGroup
                              ? appLocalizations.proxyChainGroupTag
                              : (widget.proxyMap[name]?['type']?.toString() ??
                                    ''));
                    final isSelected = _selected.contains(name);
                    return CheckboxListTile(
                      shape: AppShape.md,
                      value: isSelected,
                      title: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: isMissing
                            ? TextStyle(color: colorScheme.error)
                            : null,
                      ),
                      subtitle: type.isEmpty ? null : Text(type),
                      onChanged: (_) => _toggle(name),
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

({ProxyChainDefaults? settings, String? error}) _parseProxyChainTestSettings({
  required ProxyChainStrategy strategy,
  required String rawUrl,
  required String rawInterval,
  required String rawTimeout,
  required String rawMaxFailed,
  required String rawTolerance,
  required String rawStatus,
  required bool lazy,
  required String fallbackTestUrl,
  required AppLocalizations localizations,
}) {
  final trimmedUrl = rawUrl.trim();
  if (!isValidProxyChainTestUrl(trimmedUrl)) {
    return (settings: null, error: localizations.invalidLinkTip);
  }
  final testUrl = trimmedUrl.isEmpty ? fallbackTestUrl : trimmedUrl;
  final expectedStatus = rawStatus.trim();
  if (!isValidProxyChainExpectedStatus(expectedStatus)) {
    return (settings: null, error: localizations.invalidRangeContent);
  }
  final interval = rawInterval.trim().isEmpty
      ? proxyChainDefaultIntervalSeconds
      : parseNonNegativeInt(rawInterval);
  if (interval == null) {
    return (
      settings: null,
      error: localizations.proxyChainNonNegativeIntError(
        localizations.proxyChainIntervalSeconds,
      ),
    );
  }
  final timeout = rawTimeout.trim().isEmpty
      ? proxyChainDefaultTimeoutMillis
      : parseNonNegativeInt(rawTimeout);
  if (timeout == null) {
    return (
      settings: null,
      error: localizations.proxyChainNonNegativeIntError(
        localizations.proxyChainTimeoutMillis,
      ),
    );
  }
  final maxFailedTimes = rawMaxFailed.trim().isEmpty
      ? proxyChainDefaultMaxFailedTimes
      : parseNonNegativeInt(rawMaxFailed);
  if (maxFailedTimes == null) {
    return (
      settings: null,
      error: localizations.proxyChainNonNegativeIntError(
        localizations.maxFailedTimes,
      ),
    );
  }
  final tolerance = strategy == ProxyChainStrategy.urlTest
      ? (rawTolerance.trim().isEmpty
            ? proxyChainDefaultToleranceMillis
            : parseNonNegativeInt(rawTolerance))
      : (rawTolerance.trim().isEmpty
            ? proxyChainDefaultToleranceMillis
            : (parseNonNegativeInt(rawTolerance) ??
                  proxyChainDefaultToleranceMillis));
  if (tolerance == null) {
    return (
      settings: null,
      error: localizations.proxyChainNonNegativeIntError(
        localizations.proxyChainToleranceMillis,
      ),
    );
  }
  return (
    settings: ProxyChainDefaults(
      strategy: strategy,
      testUrl: testUrl,
      interval: interval,
      timeout: timeout,
      maxFailedTimes: maxFailedTimes,
      lazy: lazy,
      tolerance: tolerance,
      expectedStatus: expectedStatus,
    ),
    error: null,
  );
}

Future<String?> _showProxyChainTestUrlPicker({required String currentUrl}) {
  return dialogs.showCommonDialog<String>(
    child: _ProxyChainTestUrlPickerDialog(currentUrl: currentUrl),
  );
}

class _ProxyChainTestUrlPickerDialog extends ConsumerWidget {
  final String currentUrl;

  const _ProxyChainTestUrlPickerDialog({required this.currentUrl});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final setting = ref.watch(
      appSettingProvider.select(
        (state) =>
            (testUrl: state.testUrl, customTestUrls: state.customTestUrls),
      ),
    );
    final presetSet = defaultTestUrls.toSet();
    final entries = <String>{
      ...defaultTestUrls,
      ...setting.customTestUrls,
      if (currentUrl.isNotEmpty) currentUrl,
    }.toList();

    void deleteCustomUrl(String url) {
      ref.read(appSettingProvider.notifier).update((state) {
        final nextCustom = [
          for (final item in state.customTestUrls)
            if (item != url) item,
        ];
        return state.copyWith(
          customTestUrls: nextCustom,
          testUrl: state.testUrl == url ? defaultTestUrl : state.testUrl,
        );
      });
    }

    Future<void> addCustomUrl() async {
      final res = await dialogs.showCommonDialog<String>(
        child: InputDialog(
          title: appLocalizations.customUrl,
          value: '',
          hintText: defaultTestUrl,
          maxLength: TextInputLimits.url,
          selectAll: true,
          validator: (value) {
            final trimmed = value?.trim() ?? '';
            if (trimmed.isEmpty) {
              return appLocalizations.emptyTip(appLocalizations.customUrl);
            }
            if (!trimmed.isUrl) {
              return appLocalizations.urlTip(appLocalizations.customUrl);
            }
            if (entries.contains(trimmed)) {
              return appLocalizations.existsTip(appLocalizations.customUrl);
            }
            return null;
          },
        ),
      );
      if (!context.mounted || res == null) {
        return;
      }
      final next = res.trim();
      if (next.isEmpty) {
        return;
      }
      ref.read(appSettingProvider.notifier).update((state) {
        if (presetSet.contains(next) || state.customTestUrls.contains(next)) {
          return state;
        }
        return state.copyWith(customTestUrls: [...state.customTestUrls, next]);
      });
    }

    return CommonDialog(
      title: appLocalizations.proxyChainPickTestUrl,
      maxWidth: 380,
      maxHeight: 460,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(appLocalizations.cancel),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RadioGroup<String>(
            groupValue: currentUrl,
            onChanged: (value) {
              if (value != null) {
                Navigator.of(context).pop(value);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final url in entries)
                  ListItem<String>.radio(
                    value: url,
                    onTap: () => Navigator.of(context).pop(url),
                    title: Text(
                      url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing:
                        !presetSet.contains(url) &&
                            setting.customTestUrls.contains(url)
                        ? IconButton(
                            tooltip: appLocalizations.delete,
                            onPressed: () => deleteCustomUrl(url),
                            icon: const GlyphIcon(AppGlyphs.delete, size: 18),
                          )
                        : null,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: addCustomUrl,
              icon: const GlyphIcon(AppGlyphs.add, fill: 1, size: 18),
              label: Text(appLocalizations.customUrl),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProxyChainTestSettingsFields extends StatelessWidget {
  final ProxyChainStrategy strategy;
  final TextEditingController urlController;
  final TextEditingController intervalController;
  final TextEditingController timeoutController;
  final TextEditingController maxFailedController;
  final TextEditingController toleranceController;
  final TextEditingController statusController;
  final bool lazy;
  final String fallbackTestUrl;
  final ValueChanged<ProxyChainStrategy> onStrategyChanged;
  final ValueChanged<bool> onLazyChanged;
  final VoidCallback onPickTestUrl;
  final VoidCallback onChanged;

  const _ProxyChainTestSettingsFields({
    required this.strategy,
    required this.urlController,
    required this.intervalController,
    required this.timeoutController,
    required this.maxFailedController,
    required this.toleranceController,
    required this.statusController,
    required this.lazy,
    required this.fallbackTestUrl,
    required this.onStrategyChanged,
    required this.onLazyChanged,
    required this.onPickTestUrl,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final parsedInterval = intervalController.text.trim().isEmpty
        ? proxyChainDefaultIntervalSeconds
        : int.tryParse(intervalController.text.trim());
    final parsedTimeout = timeoutController.text.trim().isEmpty
        ? proxyChainDefaultTimeoutMillis
        : int.tryParse(timeoutController.text.trim());
    final trimmedUrl = urlController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<ProxyChainStrategy>(
          key: ValueKey(strategy),
          initialValue: strategy,
          decoration: InputDecoration(
            labelText: appLocalizations.proxyChainStrategy,
            isDense: true,
          ),
          items: [
            for (final item in ProxyChainStrategy.values)
              DropdownMenuItem(value: item, child: Text(item.label)),
          ],
          onChanged: (value) {
            if (value != null) {
              onStrategyChanged(value);
            }
          },
        ),
        const SizedBox(height: 6),
        _HintBanner(
          text: strategy == ProxyChainStrategy.fallback
              ? appLocalizations.proxyChainStrategyFallbackDesc
              : appLocalizations.proxyChainStrategyUrlTestDesc,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: urlController,
          decoration: InputDecoration(
            labelText: appLocalizations.testUrl,
            hintText: fallbackTestUrl,
            isDense: true,
            suffixIcon: IconButton(
              tooltip: appLocalizations.proxyChainPickTestUrl,
              onPressed: onPickTestUrl,
              icon: const GlyphIcon(AppGlyphs.layoutList, size: 18),
            ),
          ),
          onChanged: (_) => onChanged(),
        ),
        if (trimmedUrl.toLowerCase().startsWith('http://')) ...[
          const SizedBox(height: 6),
          _HintBanner(
            text: appLocalizations.proxyChainHttpUrlWarning,
            isWarning: true,
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: intervalController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: appLocalizations.proxyChainIntervalSeconds,
                  hintText: '$proxyChainDefaultIntervalSeconds',
                  isDense: true,
                ),
                onChanged: (_) => onChanged(),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: timeoutController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: appLocalizations.proxyChainTimeoutMillis,
                  hintText: '$proxyChainDefaultTimeoutMillis',
                  isDense: true,
                ),
                onChanged: (_) => onChanged(),
              ),
            ),
          ],
        ),
        if (parsedInterval != null &&
            parsedInterval > 0 &&
            parsedInterval < 15) ...[
          const SizedBox(height: 6),
          _HintBanner(
            text: appLocalizations.proxyChainIntervalWarning,
            isWarning: true,
          ),
        ],
        if (parsedTimeout != null &&
            parsedTimeout > 0 &&
            parsedTimeout < 5500) ...[
          const SizedBox(height: 6),
          _HintBanner(
            text: appLocalizations.proxyChainTimeoutBelowDialWarning,
            isWarning: true,
          ),
        ],
        if (parsedInterval != null &&
            parsedTimeout != null &&
            parsedInterval > 0 &&
            parsedTimeout > parsedInterval * 1000) ...[
          const SizedBox(height: 6),
          _HintBanner(
            text: appLocalizations.proxyChainTimeoutWarning,
            isWarning: true,
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: maxFailedController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: appLocalizations.maxFailedTimes,
                  hintText: '$proxyChainDefaultMaxFailedTimes',
                  isDense: true,
                ),
                onChanged: (_) => onChanged(),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: statusController,
                decoration: InputDecoration(
                  labelText: appLocalizations.expectedStatus,
                  hintText: '*',
                  isDense: true,
                ),
                onChanged: (_) => onChanged(),
              ),
            ),
          ],
        ),
        if (statusController.text.trim().isEmpty) ...[
          const SizedBox(height: 6),
          _HintBanner(text: appLocalizations.proxyChainEmptyExpectedStatusHint),
        ],
        if (strategy == ProxyChainStrategy.urlTest) ...[
          const SizedBox(height: 10),
          TextField(
            controller: toleranceController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: appLocalizations.proxyChainToleranceMillis,
              hintText: '$proxyChainDefaultToleranceMillis',
              isDense: true,
            ),
            onChanged: (_) => onChanged(),
          ),
        ],
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(appLocalizations.proxyChainLazy),
          subtitle: Text(appLocalizations.proxyChainLazyDesc),
          value: lazy,
          onChanged: onLazyChanged,
        ),
      ],
    );
  }
}

class _ProxyChainDefaultsDialog extends ConsumerStatefulWidget {
  final int profileId;
  final int existingCount;
  final ProxyChainDefaults initial;
  final String fallbackTestUrl;

  const _ProxyChainDefaultsDialog({
    required this.profileId,
    required this.existingCount,
    required this.initial,
    required this.fallbackTestUrl,
  });

  @override
  ConsumerState<_ProxyChainDefaultsDialog> createState() =>
      _ProxyChainDefaultsDialogState();
}

class _ProxyChainDefaultsDialogState
    extends ConsumerState<_ProxyChainDefaultsDialog> {
  late final TextEditingController _urlController;
  late final TextEditingController _intervalController;
  late final TextEditingController _timeoutController;
  late final TextEditingController _maxFailedController;
  late final TextEditingController _toleranceController;
  late final TextEditingController _statusController;

  late ProxyChainStrategy _strategy;
  late bool _lazy;
  var _applyToExisting = false;
  var _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController();
    _intervalController = TextEditingController();
    _timeoutController = TextEditingController();
    _maxFailedController = TextEditingController();
    _toleranceController = TextEditingController();
    _statusController = TextEditingController();
    _applyModel(widget.initial);
  }

  void _applyModel(ProxyChainDefaults defaults) {
    _strategy = defaults.strategy;
    _lazy = defaults.lazy;
    _urlController.text = defaults.testUrl;
    _intervalController.text = defaults.interval.toString();
    _timeoutController.text = defaults.timeout.toString();
    _maxFailedController.text = defaults.maxFailedTimes.toString();
    _toleranceController.text = defaults.tolerance.toString();
    _statusController.text = defaults.expectedStatus;
    _errorText = null;
  }

  @override
  void dispose() {
    _urlController.dispose();
    _intervalController.dispose();
    _timeoutController.dispose();
    _maxFailedController.dispose();
    _toleranceController.dispose();
    _statusController.dispose();
    super.dispose();
  }

  Future<void> _pickTestUrl() async {
    final picked = await _showProxyChainTestUrlPicker(
      currentUrl: _urlController.text.trim(),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _urlController.text = picked;
      _errorText = null;
    });
  }

  Future<void> _submit() async {
    if (_saving) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    final parsed = _parseProxyChainTestSettings(
      strategy: _strategy,
      rawUrl: _urlController.text,
      rawInterval: _intervalController.text,
      rawTimeout: _timeoutController.text,
      rawMaxFailed: _maxFailedController.text,
      rawTolerance: _toleranceController.text,
      rawStatus: _statusController.text,
      lazy: _lazy,
      fallbackTestUrl: widget.fallbackTestUrl,
      localizations: appLocalizations,
    );
    if (parsed.error != null) {
      setState(() => _errorText = parsed.error);
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      await ref
          .read(profilesActionProvider.notifier)
          .saveProxyChainDefaults(
            widget.profileId,
            parsed.settings!,
            applyToExisting: _applyToExisting,
          );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _errorText = userFacingErrorMessage(error, appLocalizations);
      });
      return;
    }
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return CommonDialog(
      title: appLocalizations.proxyChainDefaultsTitle,
      maxWidth: 420,
      maxHeight: 560,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      actions: [
        TextButton(
          onPressed: _saving
              ? null
              : () => setState(
                  () => _applyModel(
                    ProxyChainDefaults(testUrl: widget.fallbackTestUrl),
                  ),
                ),
          child: Text(appLocalizations.proxyChainRestoreDefaults),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(appLocalizations.cancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(appLocalizations.save),
        ),
      ],
      child: ExcludeFocus(
        excluding: _saving,
        child: AbsorbPointer(
          absorbing: _saving,
          child: Opacity(
            opacity: _saving ? 0.6 : 1,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _HintBanner(text: appLocalizations.proxyChainDefaultsSubtitle),
                const SizedBox(height: 12),
                _ProxyChainTestSettingsFields(
                  strategy: _strategy,
                  urlController: _urlController,
                  intervalController: _intervalController,
                  timeoutController: _timeoutController,
                  maxFailedController: _maxFailedController,
                  toleranceController: _toleranceController,
                  statusController: _statusController,
                  lazy: _lazy,
                  fallbackTestUrl: widget.fallbackTestUrl,
                  onStrategyChanged: (value) => setState(() {
                    _strategy = value;
                    _errorText = null;
                  }),
                  onLazyChanged: (value) => setState(() {
                    _lazy = value;
                    _errorText = null;
                  }),
                  onPickTestUrl: _pickTestUrl,
                  onChanged: () => setState(() => _errorText = null),
                ),
                if (widget.existingCount > 0)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _applyToExisting,
                    title: Text(
                      appLocalizations.proxyChainApplyDefaultsToExisting(
                        widget.existingCount,
                      ),
                    ),
                    onChanged: (value) =>
                        setState(() => _applyToExisting = value ?? false),
                  ),
                if (_errorText != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _errorText!,
                    style: context.textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
