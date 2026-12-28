part of 'database.dart';

@DataClassName('RawProfile')
class Profiles extends Table {
  @override
  String get tableName => 'profiles';

  IntColumn get id => integer()();

  TextColumn get type => textEnum<ProfileType>()();

  TextColumn get label => text()();

  TextColumn get currentGroupName => text().nullable()();

  TextColumn get url => text()();

  TextColumn get ageSecretKey => text().nullable()();

  DateTimeColumn get lastUpdateDate => dateTime().nullable()();

  TextColumn get extendType => textEnum<ExtendType>()();

  IntColumn get scriptId => integer().nullable()();

  TextColumn get matchTarget => text().nullable()();

  TextColumn get proxyFallbackGroup => text().nullable()();

  IntColumn get autoUpdateDurationMillis => integer()();

  TextColumn get subscriptionInfo =>
      text().map(const SubscriptionInfoConverter()).nullable()();

  BoolColumn get autoUpdate => boolean()();

  TextColumn get selectedMap => text().map(const StringMapConverter())();

  TextColumn get unfoldSet => text().map(const StringSetConverter())();

  IntColumn get order => integer().nullable()();

  TextColumn get overrides =>
      text().map(const ProfileOverridesConverter()).nullable()();

  TextColumn get proxyChainDefaults =>
      text().map(const ProxyChainDefaultsConverter()).nullable()();

  TextColumn get groupMembers =>
      text().map(const ProfileGroupMembersConverter()).nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class ProfileGroupMembersConverter
    extends TypeConverter<List<ProfileGroupMember>?, String?> {
  const ProfileGroupMembersConverter();

  @override
  List<ProfileGroupMember>? fromSql(String? fromDb) {
    if (fromDb == null) return null;
    return decodeOrRestoreDefault('profile group members', () {
      final raw = json.decode(fromDb);
      if (raw is! List) return null;
      return [
        for (final item in raw)
          if (item is Map)
            ProfileGroupMember.fromJson(Map<String, Object?>.from(item)),
      ];
    }, () => null);
  }

  @override
  String? toSql(List<ProfileGroupMember>? value) {
    if (value == null || value.isEmpty) return null;
    return json.encode([for (final item in value) item.toJson()]);
  }
}

class ProfileOverridesConverter
    extends TypeConverter<ProfileOverrides?, String?> {
  const ProfileOverridesConverter();

  @override
  ProfileOverrides? fromSql(String? fromDb) {
    if (fromDb == null) return null;
    return decodeOrRestoreDefault(
      'profile overrides',
      () => ProfileOverrides.safeFromJson(json.decode(fromDb)),
      () => null,
    );
  }

  @override
  String? toSql(ProfileOverrides? value) {
    if (value == null || value == const ProfileOverrides()) return null;
    return json.encode(value.toJson());
  }
}

class ProxyChainDefaultsConverter
    extends TypeConverter<ProxyChainDefaults?, String?> {
  const ProxyChainDefaultsConverter();

  @override
  ProxyChainDefaults? fromSql(String? fromDb) {
    if (fromDb == null) return null;
    return decodeOrRestoreDefault(
      'proxy chain defaults',
      () => ProxyChainDefaults.safeFromNullableJson(
        Map<String, Object?>.from(json.decode(fromDb) as Map),
      ),
      () => null,
    );
  }

  @override
  String? toSql(ProxyChainDefaults? value) {
    if (value == null) return null;
    return json.encode(value.toJson());
  }
}

class SubscriptionInfoConverter
    extends TypeConverter<SubscriptionInfo?, String?> {
  const SubscriptionInfoConverter();

  @override
  SubscriptionInfo? fromSql(String? fromDb) {
    if (fromDb == null) return null;
    return decodeOrRestoreDefault(
      'subscription info',
      () => SubscriptionInfo.fromJson(json.decode(fromDb)),
      () => null,
    );
  }

  @override
  String? toSql(SubscriptionInfo? value) {
    if (value == null) return null;
    return json.encode(value.toJson());
  }
}

@DriftAccessor(tables: [Profiles])
class ProfilesDao extends DatabaseAccessor<Database> with _$ProfilesDaoMixin {
  ProfilesDao(super.attachedDatabase);

  Selectable<Profile> query() {
    return profiles.readable(
      (row) => row.toProfile(),
      orderBy: [
        (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
        (t) => OrderingTerm.asc(t.id),
      ],
    );
  }

  Future<void> setAll(Iterable<Profile> profiles) async {
    await batch((b) async {
      setAllWithBatch(b, profiles);
    });
  }

  Future<void> putAll<T extends Table, D extends DataClass>(
    Iterable<Insertable<D>> items,
  ) async {
    await batch((b) async {
      putAllWithBatch(b, items);
    });
  }

  void putAllWithBatch<T extends Table, D extends DataClass>(
    Batch batch,
    Iterable<Insertable<D>> items,
  ) {
    batch.insertAllOnConflictUpdate(profiles, items);
  }

  Selectable<int> ids() {
    final query = profiles.selectOnly()..addColumns([profiles.id]);
    return query.map((row) => row.read(profiles.id)!);
  }

  Selectable<int> customIds() {
    final query = profiles.selectOnly()
      ..addColumns([profiles.id])
      ..where(profiles.type.equalsValue(ProfileType.custom));
    return query.map((row) => row.read(profiles.id)!);
  }

  Future<Profile?> get(int id) => profiles
      .readable((row) => row.toProfile(), where: (t) => t.id.equals(id))
      .getSingleOrNull();

  Selectable<String> fileNames() => ids().map((id) => '$id.yaml');

  void setAllWithBatch(Batch batch, Iterable<Profile> profiles) {
    final List<ProfilesCompanion> items = [];
    final List<int> ids = [];
    profiles.forEachIndexed((index, profile) {
      ids.add(profile.id);
      items.add(profile.toCompanion(index));
    });

    this.profiles.setAll(batch, items, deleteFilter: (t) => t.id.isNotIn(ids));
  }
}

extension RawProfilExt on RawProfile {
  Profile toProfile() {
    return Profile(
      id: id,
      type: type,
      label: label,
      currentGroupName: currentGroupName,
      url: url,
      ageSecretKey: ageSecretKey ?? '',
      lastUpdateDate: lastUpdateDate,
      autoUpdateDuration: Duration(milliseconds: autoUpdateDurationMillis),
      subscriptionInfo: subscriptionInfo,
      autoUpdate: autoUpdate,
      selectedMap: selectedMap,
      unfoldSet: unfoldSet,
      extendType: extendType,
      scriptId: scriptId,
      matchTarget: matchTarget,
      proxyFallbackGroup: proxyFallbackGroup,
      order: order,
      overrides: overrides ?? const ProfileOverrides(),
      proxyChainDefaults: proxyChainDefaults,
      groupMembers: groupMembers ?? const [],
    );
  }
}

extension ProfilesCompanionExt on Profile {
  ProfilesCompanion toCompanion([int? order]) {
    return ProfilesCompanion.insert(
      id: Value(id),
      type: type,
      label: label,
      currentGroupName: Value(currentGroupName),
      url: url,
      ageSecretKey: Value(ageSecretKey.isEmpty ? null : ageSecretKey),
      lastUpdateDate: Value(lastUpdateDate),
      autoUpdateDurationMillis: autoUpdateDuration.inMilliseconds,
      subscriptionInfo: Value(subscriptionInfo),
      autoUpdate: autoUpdate,
      selectedMap: selectedMap,
      unfoldSet: unfoldSet,
      extendType: extendType,
      scriptId: Value(scriptId),
      matchTarget: Value(matchTarget),
      proxyFallbackGroup: Value(proxyFallbackGroup),
      order: Value(order ?? this.order),
      overrides: Value(overrides),
      proxyChainDefaults: Value(proxyChainDefaults),
      groupMembers: Value(groupMembers.isEmpty ? null : groupMembers),
    );
  }
}
