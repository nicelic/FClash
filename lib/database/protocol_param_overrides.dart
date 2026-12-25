part of 'database.dart';

@DataClassName('RawProtocolParamOverride')
@TableIndex(
  name: 'idx_protocol_param_overrides_profile_order',
  columns: {#profileId, #order},
)
class ProtocolParamOverrides extends Table {
  @override
  String get tableName => 'protocol_param_overrides';

  IntColumn get id => integer()();

  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();

  TextColumn get protocol => textEnum<ProtocolParamType>()();

  TextColumn get values => text().map(const StringMapConverter())();

  BoolColumn get fastOpen => boolean()();

  BoolColumn get zeroRtt => boolean()();

  BoolColumn get disableMtuDiscovery => boolean()();

  IntColumn get order => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {profileId, protocol},
  ];
}

@DriftAccessor(tables: [ProtocolParamOverrides])
class ProtocolParamOverridesDao extends DatabaseAccessor<Database>
    with _$ProtocolParamOverridesDaoMixin {
  ProtocolParamOverridesDao(super.attachedDatabase);

  Selectable<ProtocolParamOverride> query(int profileId) {
    return protocolParamOverrides.readable(
      (row) => row.toProtocolParamOverride(),
      where: (t) => t.profileId.equals(profileId),
      orderBy: [
        (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
        (t) => OrderingTerm.asc(t.id),
      ],
    );
  }

  Selectable<ProtocolParamOverride> queryAll() {
    return protocolParamOverrides.readable(
      (row) => row.toProtocolParamOverride(),
      orderBy: [
        (t) => OrderingTerm.asc(t.profileId),
        (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
        (t) => OrderingTerm.asc(t.id),
      ],
    );
  }

  Future<int> put(ProtocolParamOverride item) {
    return protocolParamOverrides.insertOnConflictUpdate(item.toCompanion());
  }

  Future<int> del(int id) {
    return protocolParamOverrides.remove((t) => t.id.equals(id));
  }

  void setAllWithBatch(Batch batch, Iterable<ProtocolParamOverride> items) {
    protocolParamOverrides.setAll(
      batch,
      items.map((item) => item.toCompanion()),
      deleteFilter: (_) => const Constant(true),
      preDelete: true,
    );
  }

  void putAllWithBatch(Batch batch, Iterable<ProtocolParamOverride> items) {
    batch.insertAllOnConflictUpdate(
      protocolParamOverrides,
      items.map((item) => item.toCompanion()),
    );
  }
}

extension RawProtocolParamOverrideExt on RawProtocolParamOverride {
  ProtocolParamOverride toProtocolParamOverride() {
    return ProtocolParamOverride(
      id: id,
      profileId: profileId,
      protocol: this.protocol,
      values: values,
      fastOpen: fastOpen,
      zeroRtt: zeroRtt,
      disableMtuDiscovery: disableMtuDiscovery,
      order: order,
    );
  }
}

extension ProtocolParamOverridesCompanionExt on ProtocolParamOverride {
  ProtocolParamOverridesCompanion toCompanion() {
    return ProtocolParamOverridesCompanion.insert(
      id: Value(id),
      profileId: profileId,
      protocol: this.protocol,
      values: values,
      fastOpen: fastOpen,
      zeroRtt: zeroRtt,
      disableMtuDiscovery: disableMtuDiscovery,
      order: Value(order),
    );
  }
}
