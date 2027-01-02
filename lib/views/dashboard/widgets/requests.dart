import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/icons/icons.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/views/connection/requests.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'feed_card.dart';

class RequestsCard extends ConsumerStatefulWidget {
  const RequestsCard({super.key});

  @override
  ConsumerState<RequestsCard> createState() => _RequestsCardState();
}

class _RequestsCardState extends ConsumerState<RequestsCard>
    with WidgetsBindingObserver, ActivePollingMixin<RequestsCard> {
  @override
  Duration get pollInterval => const Duration(seconds: 1);

  @override
  Future<void> poll(PollGuard isCurrent) async {
    if (ref.read(coreStatusProvider) != CoreStatus.connected) {
      return;
    }
    try {
      final count = await ref.read(coreHandlerProvider).getRequestCount();
      if (!isCurrent()) {
        return;
      }
      final current = ref.read(requestCountProvider);
      if (count > current) {
        ref.read(requestCountProvider.notifier).value = count;
      }
    } catch (error) {
      commonPrint.log(
        'updateRequestCount error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  void _openRequests(BuildContext context) {
    showSnapSheet(
      context,
      initialScrollOffset: double.maxFinite,
      builder: (_, controller) => NestedPagedSheet(
        builder: (_) => RequestsView(scrollController: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FeedCard(
      label: PageLabel.requests.label,
      glyph: AppGlyphs.requests,
      onPressed: () => _openRequests(context),
      child: ThrottledFeedCount(provider: requestCountProvider),
    );
  }
}
