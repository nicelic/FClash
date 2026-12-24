part of '../general.dart';

List<String> _visibleTestUrls(List<String> custom, String selected) => {
  ...defaultTestUrls,
  ...custom,
  if (selected.isNotEmpty) selected,
}.toList();

class _TestUrlDialog extends ConsumerWidget {
  const _TestUrlDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final setting = ref.watch(
      appSettingProvider.select(
        (state) => (
          testUrl: state.testUrl,
          overrideTestUrl: state.overrideTestUrl,
          customTestUrls: state.customTestUrls,
        ),
      ),
    );
    final entries = _visibleTestUrls(setting.customTestUrls, setting.testUrl);
    final presetSet = defaultTestUrls.toSet();

    void selectUrl(String? value) {
      if (value == null) {
        return;
      }
      ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(testUrl: value));
      Navigator.of(context).pop();
    }

    void toggleOverride(bool value) {
      ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(overrideTestUrl: value));
    }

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
      title: appLocalizations.testUrl,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(appLocalizations.overrideConfig)),
                Switch(
                  value: setting.overrideTestUrl,
                  onChanged: toggleOverride,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: setting.testUrl,
            onChanged: selectUrl,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final url in entries)
                  ListItem<String>.radio(
                    value: url,
                    onTap: () => selectUrl(url),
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
