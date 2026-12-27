part of 'database.dart';

@DataClassName('RawProxyChain')
@TableIndex(
  name: 'idx_proxy_chains_profile_order',
  columns: {#profileId, #order},
)
class ProxyChains extends Table {
  @override
  String get tableName => 'proxy_chains';

  IntColumn get id => integer()();

  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();

  TextColumn get name => text()();

  TextColumn get relayNodes => text().map(const StringListConverter())();

  TextColumn get extraRelayHops => text()
      .map(const StringListListConverter())
      .withDefault(const Constant('[]'))();

  TextColumn get landingNodes => text().map(const StringListConverter())();

  TextColumn get strategy => textEnum<ProxyChainStrategy>()();

  TextColumn get testUrl => text()();

  IntColumn get interval => integer()();

  IntColumn get timeout => integer()();

  IntColumn get maxFailedTimes => integer()();

  BoolColumn get lazy => boolean()();

  IntColumn get tolerance => integer()();

  TextColumn get expectedStatus => text()();

  BoolColumn get disableUdp => boolean()();

  IntColumn get order => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {profileId, name},
  ];
}

@DriftAccessor(tables: [ProxyChains])
class ProxyChainsDao extends DatabaseAccessor<Database>
    with _$ProxyChainsDaoMixin {
  ProxyChainsDao(super.attachedDatabase);

  Selectable<ProxyChain> query(int profileId) {
    return proxyChains.readable(
      (row) => row.toProxyChain(),
      where: (t) => t.profileId.equals(profileId),
      orderBy: [
        (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
        (t) => OrderingTerm.asc(t.id),
      ],
    );
  }

  Selectable<ProxyChain> queryAll() {
    return proxyChains.readable(
      (row) => row.toProxyChain(),
      orderBy: [
        (t) => OrderingTerm.asc(t.profileId),
        (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
        (t) => OrderingTerm.asc(t.id),
      ],
    );
  }

  Future<int> put(ProxyChain chain) {
    return proxyChains.insertOnConflictUpdate(chain.toCompanion());
  }

  Future<int> del(int id) {
    return proxyChains.remove((t) => t.id.equals(id));
  }

  void setProfileChainsWithBatch(
    int profileId,
    Batch batch,
    List<ProxyChain> items,
  ) {
    proxyChains.setAll(
      batch,
      [
        for (var i = 0; i < items.length; i++)
          items[i].copyWith(profileId: profileId, order: i).toCompanion(),
      ],
      deleteFilter: (t) => t.profileId.equals(profileId),
      preDelete: true,
    );
  }

  void setAllWithBatch(Batch batch, Iterable<ProxyChain> items) {
    proxyChains.setAll(
      batch,
      items.map((item) => item.toCompanion()),
      deleteFilter: (_) => const Constant(true),
      preDelete: true,
    );
  }

  void putAllWithBatch(Batch batch, Iterable<ProxyChain> items) {
    batch.insertAllOnConflictUpdate(
      proxyChains,
      items.map((item) => item.toCompanion()),
    );
  }
}

extension RawProxyChainExt on RawProxyChain {
  ProxyChain toProxyChain() {
    return ProxyChain(
      id: id,
      profileId: profileId,
      name: name,
      relayNodes: relayNodes,
      extraRelayHops: extraRelayHops,
      landingNodes: landingNodes,
      strategy: strategy,
      testUrl: testUrl,
      interval: interval,
      timeout: timeout,
      maxFailedTimes: maxFailedTimes,
      lazy: lazy,
      tolerance: tolerance,
      expectedStatus: expectedStatus,
      disableUdp: disableUdp,
      order: order,
    );
  }
}

extension ProxyChainsCompanionExt on ProxyChain {
  ProxyChainsCompanion toCompanion() {
    return ProxyChainsCompanion.insert(
      id: Value(id),
      profileId: profileId,
      name: name,
      relayNodes: relayNodes,
      extraRelayHops: Value(extraRelayHops),
      landingNodes: landingNodes,
      strategy: strategy,
      testUrl: testUrl,
      interval: interval,
      timeout: timeout,
      maxFailedTimes: maxFailedTimes,
      lazy: lazy,
      tolerance: tolerance,
      expectedStatus: expectedStatus,
      disableUdp: disableUdp,
      order: Value(order),
    );
  }
}
