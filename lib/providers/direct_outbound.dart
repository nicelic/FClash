import 'package:fl_clash/common/direct_ip_version.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final activeDirectOutboundProvider =
    NotifierProvider<ActiveDirectOutboundStore, ActiveDirectOutboundSnapshot?>(
      ActiveDirectOutboundStore.new,
    );

class ActiveDirectOutboundStore
    extends Notifier<ActiveDirectOutboundSnapshot?> {
  @override
  ActiveDirectOutboundSnapshot? build() => null;

  void setSnapshot(ActiveDirectOutboundSnapshot? snapshot) {
    state = snapshot;
  }
}
