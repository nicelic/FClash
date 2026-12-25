import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

typedef CreateProfileGroupResult = ({
  String name,
  Profile mainProfile,
  List<Profile> subProfiles,
});

typedef MultiLinkImportResult = ({
  String label,
  GroupLinkInput main,
  List<GroupLinkInput> subs,
});

class GroupLinkRowState {
  final int memberId;
  final GroupMemberKind kind;
  final String label;
  final TextEditingController urlController;
  final TextEditingController ageSecretKeyController;
  bool showAgeKey;

  GroupLinkRowState({
    int? memberId,
    this.kind = GroupMemberKind.url,
    this.label = '',
    String url = '',
    String ageSecretKey = '',
    bool? showAgeKey,
  }) : memberId = memberId ?? snowflake.id,
       urlController = TextEditingController(text: url),
       ageSecretKeyController = TextEditingController(text: ageSecretKey),
       showAgeKey = showAgeKey ?? ageSecretKey.isNotEmpty;

  factory GroupLinkRowState.fromMember(ProfileGroupMember member) {
    return GroupLinkRowState(
      memberId: member.id,
      kind: member.kind,
      label: member.label,
      url: member.url,
      ageSecretKey: member.ageSecretKey,
    );
  }

  ProfileGroupMember toMember() {
    final trimmedUrl = urlController.text.trim();
    if (kind == GroupMemberKind.file) {
      return ProfileGroupMember(
        id: memberId,
        kind: GroupMemberKind.file,
        label: label,
      );
    }
    return ProfileGroupMember(
      id: memberId,
      kind: trimmedUrl.isShareLink
          ? GroupMemberKind.shareLink
          : GroupMemberKind.url,
      label: label,
      url: trimmedUrl,
      ageSecretKey: ageSecretKeyController.text.trim(),
    );
  }

  void dispose() {
    urlController.dispose();
    ageSecretKeyController.dispose();
  }
}

String stripGroupLabelPrefix(String label) {
  var trimmed = label.trim();
  while (trimmed.startsWith(profileGroupLabelPrefix)) {
    trimmed = trimmed.substring(profileGroupLabelPrefix.length).trimLeft();
  }
  return trimmed;
}

String? validateGroupLink(
  BuildContext context,
  String? value, {
  required bool requiredField,
}) {
  final appLocalizations = context.appLocalizations;
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return requiredField
        ? appLocalizations.emptyTip(appLocalizations.link)
        : null;
  }
  if (trimmed.length > TextInputLimits.url) {
    return appLocalizations.maxLengthTip(
      appLocalizations.link,
      TextInputLimits.url,
    );
  }
  if (!trimmed.isUrl && !trimmed.isShareLink) {
    return appLocalizations.invalidLinkTip;
  }
  return null;
}

Future<CreateProfileGroupResult?> showCreateProfileGroupDialog(
  BuildContext context,
  List<Profile> profiles,
) {
  final candidates = [
    for (final profile in profiles)
      if (profile.type != ProfileType.group) profile,
  ];
  return dialogs.showCommonDialog<CreateProfileGroupResult>(
    context: context,
    child: _CreateProfileGroupDialog(candidates: candidates),
  );
}

Future<MultiLinkImportResult?> showMultiLinkImportDialog(BuildContext context) {
  return dialogs.showCommonDialog<MultiLinkImportResult>(
    context: context,
    child: const _MultiLinkImportDialog(),
  );
}

class _CreateProfileGroupDialog extends ConsumerStatefulWidget {
  final List<Profile> candidates;

  const _CreateProfileGroupDialog({required this.candidates});

  @override
  ConsumerState<_CreateProfileGroupDialog> createState() =>
      _CreateProfileGroupDialogState();
}

class _CreateProfileGroupDialogState
    extends ConsumerState<_CreateProfileGroupDialog> {
  final _nameController = TextEditingController();
  late final List<Profile> _mainCandidates;
  late int? _mainProfileId;
  // Secondary profile count is intentionally unlimited per user requirement.
  final _subRows = <({int key, int profileId})>[];
  var _nextRowKey = 0;

  @override
  void initState() {
    super.initState();
    _mainCandidates = [
      for (final profile in widget.candidates)
        if (profile.type != ProfileType.custom) profile,
    ];
    _mainProfileId = _mainCandidates.firstOrNull?.id;
    final firstSub = _firstUnusedCandidate();
    if (firstSub != null) {
      _subRows.add((key: _nextRowKey++, profileId: firstSub.id));
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Set<int> _selectedIds({int? exceptRowIndex}) {
    return {
      ?_mainProfileId,
      for (var i = 0; i < _subRows.length; i++)
        if (i != exceptRowIndex) _subRows[i].profileId,
    };
  }

  Profile? _firstUnusedCandidate() {
    final used = _selectedIds();
    for (final profile in widget.candidates) {
      if (!used.contains(profile.id)) {
        return profile;
      }
    }
    return null;
  }

  Profile? _findProfile(int? id) {
    if (id == null) return null;
    for (final profile in widget.candidates) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  void _insertSubRowAfter(int index) {
    final nextProfile = _firstUnusedCandidate();
    if (nextProfile == null) return;
    setState(() {
      _subRows.insert(index + 1, (
        key: _nextRowKey++,
        profileId: nextProfile.id,
      ));
    });
  }

  void _removeSubRowAt(int index) {
    setState(() {
      _subRows.removeAt(index);
    });
  }

  void _handleSubmit() {
    final mainProfile = _findProfile(_mainProfileId);
    if (mainProfile == null) return;
    final seen = <int>{mainProfile.id};
    final subProfiles = <Profile>[];
    for (final row in _subRows) {
      final profile = _findProfile(row.profileId);
      if (profile != null && seen.add(profile.id)) {
        subProfiles.add(profile);
      }
    }
    Navigator.of(context).pop<CreateProfileGroupResult>((
      name: _nameController.text.trim(),
      mainProfile: mainProfile,
      subProfiles: subProfiles,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    if (_mainCandidates.isEmpty) {
      return CommonDialog(
        title: appLocalizations.profileGroup,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(appLocalizations.confirm),
          ),
        ],
        child: Text(appLocalizations.profileGroupNoOtherProfiles),
      );
    }
    final canAddSub = _firstUnusedCandidate() != null;
    return CommonDialog(
      title: appLocalizations.profileGroup,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(appLocalizations.cancel),
        ),
        TextButton(
          onPressed: _mainProfileId == null ? null : _handleSubmit,
          child: Text(appLocalizations.submit),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameController,
            inputFormatters: TextInputLimits.limit(
              TextInputLimits.name - profileGroupLabelPrefix.length,
            ),
            decoration: InputDecoration(
              labelText: appLocalizations.profileGroupName,
              prefixText: profileGroupLabelPrefix,
              helperText: appLocalizations.optional,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            appLocalizations.mainProfile,
            style: context.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            key: ValueKey('main_$_mainProfileId'),
            initialValue: _mainProfileId,
            isExpanded: true,
            items: [
              for (final profile in _mainCandidates)
                DropdownMenuItem(
                  value: profile.id,
                  child: Text(
                    profile.realLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              setState(() {
                _mainProfileId = value;
                _subRows.removeWhere((row) => row.profileId == value);
              });
            },
          ),
          const SizedBox(height: 16),
          Text(
            appLocalizations.subProfiles,
            style: context.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _subRows.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              key: ValueKey('sub_row_${_subRows[i].key}'),
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    key: ValueKey(
                      'sub_${_subRows[i].key}_${_subRows[i].profileId}',
                    ),
                    initialValue: _subRows[i].profileId,
                    isExpanded: true,
                    items: [
                      for (final profile in widget.candidates)
                        if (!_selectedIds(
                          exceptRowIndex: i,
                        ).contains(profile.id))
                          DropdownMenuItem(
                            value: profile.id,
                            child: Text(
                              profile.realLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _subRows[i] = (key: _subRows[i].key, profileId: value);
                      });
                    },
                  ),
                ),
                IconButton(
                  tooltip: appLocalizations.removeFromGroup,
                  onPressed: () => _removeSubRowAt(i),
                  icon: GlyphIcon(
                    AppGlyphs.removeCircle,
                    color: context.colorScheme.error,
                  ),
                ),
                if (canAddSub)
                  IconButton(
                    tooltip: appLocalizations.addSubProfile,
                    onPressed: () => _insertSubRowAfter(i),
                    icon: const GlyphIcon(AppGlyphs.addCircle),
                  ),
              ],
            ),
          ],
          if (_subRows.isEmpty && canAddSub)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _insertSubRowAfter(-1),
                icon: const GlyphIcon(AppGlyphs.addCircle),
                label: Text(appLocalizations.addSubProfile),
              ),
            ),
        ],
      ),
    );
  }
}

class _MultiLinkImportDialog extends StatefulWidget {
  const _MultiLinkImportDialog();

  @override
  State<_MultiLinkImportDialog> createState() => _MultiLinkImportDialogState();
}

class _MultiLinkImportDialogState extends State<_MultiLinkImportDialog> {
  final _formKey = GlobalKey<FormState>();
  final _labelController = TextEditingController();
  final _mainRow = GroupLinkRowState();
  // Secondary link count is intentionally unlimited per user requirement.
  final _subRows = <GroupLinkRowState>[];
  var _hadSubLinks = false;

  bool get _hasSubLinks =>
      _subRows.any((row) => row.urlController.text.trim().isNotEmpty);

  void _onLinkChanged() {
    final hasSubs = _hasSubLinks;
    if (hasSubs && !_hadSubLinks) {
      const maxLen = TextInputLimits.name - profileGroupLabelPrefix.length;
      final truncated = _labelController.text.take(maxLen);
      if (truncated != _labelController.text) {
        _labelController.value = TextEditingValue(
          text: truncated,
          selection: TextSelection.collapsed(offset: truncated.length),
        );
      }
    }
    _hadSubLinks = hasSubs;
    setState(() {});
  }

  @override
  void dispose() {
    _labelController.dispose();
    _mainRow.dispose();
    for (final row in _subRows) {
      row.dispose();
    }
    super.dispose();
  }

  void _addSubRow() {
    setState(() {
      _subRows.add(GroupLinkRowState());
    });
  }

  void _removeSubRow(int index) {
    final removed = _subRows.removeAt(index);
    removed.dispose();
    _onLinkChanged();
  }

  void _handleSubmit() {
    if (_formKey.currentState?.validate() == false) {
      return;
    }
    final subs = <GroupLinkInput>[
      for (final row in _subRows)
        if (row.urlController.text.trim().isNotEmpty)
          (
            url: row.urlController.text.trim(),
            ageSecretKey: row.ageSecretKeyController.text.trim(),
          ),
    ];
    Navigator.of(context).pop<MultiLinkImportResult>((
      label: _labelController.text.trim(),
      main: (
        url: _mainRow.urlController.text.trim(),
        ageSecretKey: _mainRow.ageSecretKeyController.text.trim(),
      ),
      subs: subs,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final hasSubs = _hasSubLinks;
    return CommonDialog(
      title: appLocalizations.importFromLink,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(appLocalizations.cancel),
        ),
        TextButton(
          onPressed: _handleSubmit,
          child: Text(appLocalizations.submit),
        ),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _labelController,
              textInputAction: TextInputAction.next,
              inputFormatters: TextInputLimits.limit(
                hasSubs
                    ? TextInputLimits.name - profileGroupLabelPrefix.length
                    : TextInputLimits.name,
              ),
              decoration: InputDecoration(
                labelText: appLocalizations.name,
                prefixText: hasSubs ? profileGroupLabelPrefix : null,
                helperText: appLocalizations.optional,
              ),
            ),
            const SizedBox(height: 16),
            GroupLinkRowEditor(
              row: _mainRow,
              label: appLocalizations.mainLink,
              requiredField: true,
              onChanged: _onLinkChanged,
              onToggleAgeKey: () =>
                  setState(() => _mainRow.showAgeKey = !_mainRow.showAgeKey),
            ),
            const SizedBox(height: 16),
            Text(
              appLocalizations.subLinks,
              style: context.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              appLocalizations.subLinkHint,
              style: context.textTheme.bodySmall?.toLighter,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _subRows.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              GroupLinkRowEditor(
                key: ValueKey(_subRows[i].memberId),
                row: _subRows[i],
                label: '${appLocalizations.subLinks} ${i + 1}',
                requiredField: false,
                onChanged: _onLinkChanged,
                onToggleAgeKey: () => setState(
                  () => _subRows[i].showAgeKey = !_subRows[i].showAgeKey,
                ),
                onRemove: () => _removeSubRow(i),
              ),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _addSubRow,
                icon: const GlyphIcon(AppGlyphs.addCircle),
                label: Text(appLocalizations.addSubLink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GroupLinkRowEditor extends StatelessWidget {
  final GroupLinkRowState row;
  final String label;
  final bool requiredField;
  final VoidCallback? onChanged;
  final VoidCallback onToggleAgeKey;
  final VoidCallback? onRemove;

  const GroupLinkRowEditor({
    super.key,
    required this.row,
    required this.label,
    required this.requiredField,
    this.onChanged,
    required this.onToggleAgeKey,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    if (row.kind == GroupMemberKind.file) {
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.label.isEmpty ? label : row.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodyMedium,
                ),
                Text(
                  appLocalizations.localProfileNoUpdate,
                  style: context.textTheme.bodySmall?.toLighter,
                ),
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: appLocalizations.removeFromGroup,
              onPressed: onRemove,
              icon: GlyphIcon(AppGlyphs.close, color: colorScheme.error),
            ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: row.urlController,
                keyboardType: TextInputType.url,
                minLines: 1,
                maxLines: 3,
                onChanged: (_) => onChanged?.call(),
                validator: (value) => validateGroupLink(
                  context,
                  value,
                  requiredField: requiredField,
                ),
                decoration: InputDecoration(
                  labelText: label,
                  helperText: row.kind == GroupMemberKind.shareLink
                      ? appLocalizations.staticShareLinkNoUpdate
                      : null,
                ),
              ),
            ),
            IconButton(
              tooltip: appLocalizations.profileGroupAgeKeyTooltip,
              onPressed: onToggleAgeKey,
              icon: GlyphIcon(
                AppGlyphs.key,
                color:
                    row.showAgeKey ||
                        row.ageSecretKeyController.text.trim().isNotEmpty
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: appLocalizations.removeFromGroup,
                onPressed: onRemove,
                icon: GlyphIcon(AppGlyphs.close, color: colorScheme.error),
              ),
          ],
        ),
        if (row.showAgeKey) ...[
          const SizedBox(height: 8),
          SecretTextFormField(
            controller: row.ageSecretKeyController,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: appLocalizations.ageSecretKey,
              hintText: appLocalizations.optional,
            ),
          ),
        ],
      ],
    );
  }
}
