part of '../action.dart';

@Riverpod(keepAlive: true)
class ScriptsAction extends _$ScriptsAction {
  @override
  void build() {}

  void putScript(Script script) {
    ref.read(scriptsProvider.notifier).put(script);
    ref.read(scriptContentVersionProvider.notifier).bump(script.id);
    unawaited(_syncScriptProfiles(script.id));
  }

  void deleteScript(int scriptId) {
    ref.read(scriptsProvider.notifier).del(scriptId);
    ref.read(scriptContentVersionProvider.notifier).remove(scriptId);
    unawaited(_syncScriptProfiles(scriptId));
  }

  Future<void> updateScript(Script script) async {
    final updatingKeys = ref.read(updatingKeysProvider.notifier);
    final operation = updatingKeys.start(script.updatingKey);
    try {
      putScript(await script.update());
    } finally {
      updatingKeys.stop(script.updatingKey, operation);
    }
  }

  Future<void> _syncScriptProfiles(int scriptId) async {
    try {
      await ref
          .read(profilesActionProvider.notifier)
          .reconcileProxyChainsForScript(scriptId);
    } catch (error) {
      commonPrint.log(
        'reconcileProxyChainsForScript($scriptId) failed: '
        '${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    } finally {
      if (ref.mounted) {
        _applyIfInUse(scriptId);
      }
    }
  }

  void _applyIfInUse(int scriptId) {
    final profile = ref.read(currentProfileProvider);
    if (profile?.extendType != ExtendType.script ||
        profile?.scriptId != scriptId) {
      return;
    }
    ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
  }
}
