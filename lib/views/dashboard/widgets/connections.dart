import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/connection/connections.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'feed_card.dart';

class ConnectionsCard extends ConsumerStatefulWidget {
  final Future<int> Function()? countReader;

  const ConnectionsCard({super.key, @visibleForTesting this.countReader});

  @override
  ConsumerState<ConnectionsCard> createState() => _ConnectionsCardState();
}

class _ConnectionsCardState extends ConsumerState<ConnectionsCard> {
  final _countNotifier = ValueNotifier(0);
  // Each card needs a distinct identity for the shared store client registry.
  final _client = Object(); // ignore: prefer_const_constructors
  Timer? _testTimer;
  var _registered = false;

  late final ConnectionStore _store;

  @override
  void initState() {
    super.initState();
    _store = ref.read(connectionStoreProvider.notifier);
    if (widget.countReader != null) {
      unawaited(_pollTestCount());
      _testTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_pollTestCount()),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.countReader != null) {
      return;
    }
    final isActive = PageActivityScope.isActiveOf(context);
    if (!_registered) {
      _registered = true;
      _store.attach(_client, active: isActive);
    } else {
      _store.setClientActive(_client, isActive);
    }
  }

  @override
  void dispose() {
    _testTimer?.cancel();
    _testTimer = null;
    if (_registered) {
      _store.detach(_client);
    }
    _countNotifier.dispose();
    super.dispose();
  }

  Future<void> _pollTestCount() async {
    final countReader = widget.countReader;
    if (countReader == null) {
      return;
    }
    try {
      final count = await countReader();
      if (mounted) {
        _countNotifier.value = count;
      }
    } catch (error) {
      commonPrint.log(
        'updateConnectionCount error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  void _openConnections(BuildContext context) {
    showSnapSheet(
      context,
      builder: (_, controller) => NestedPagedSheet(
        builder: (_) => ConnectionsView(scrollController: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = ref.watch(
      connectionStoreProvider.select((state) => state.trackerInfos.length),
    );
    return FeedCard(
      label: PageLabel.connections.label,
      glyph: AppGlyphs.connections,
      onPressed: () => _openConnections(context),
      child: widget.countReader != null
          ? ValueListenableBuilder(
              valueListenable: _countNotifier,
              builder: (_, count, _) => FeedCount(count: count),
            )
          : FeedCount(count: count),
    );
  }
}
