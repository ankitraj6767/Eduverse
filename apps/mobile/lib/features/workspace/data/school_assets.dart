part of 'school_directory.dart';

typedef _AssetScope = (Object authority, String school, int account, int epoch);

typedef _AssetIdentity = (String category, String asset);

class AssetBrowseCursor {
  const AssetBrowseCursor._(this._scope, this._category, this._last);
  final _AssetScope _scope;
  final String? _category;
  final String _last;
}

class AssetBrowsePage<T> {
  const AssetBrowsePage._(this.rows, this.next);
  final List<T> rows;
  final AssetBrowseCursor? next;
}

final _assetCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$');
final _assetTag = RegExp(r'^[A-Z0-9][A-Z0-9._-]{0,39}$');
final _assetControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]',
);
const _assetMaxRevision = 9007199254740991;

String _assetLabel(Map<String, Object?> json, String key) {
  final value = _field(json, key, 120);
  if (_assetControls.hasMatch(value)) throw _invalid;
  return value;
}

int _assetRevision(Map<String, Object?> json, String key, int minimum) {
  final value = json[key];
  if (value is! int || value < minimum || value > _assetMaxRevision) {
    throw _invalid;
  }
  return value;
}

class SchoolAssetCategory {
  const SchoolAssetCategory._(
    this._scope,
    this._category,
    this.code,
    this.label,
    this.enabled,
  );
  final _AssetScope _scope;
  final String _category;
  final String code;
  final String label;
  final bool enabled;

  static SchoolAssetCategory _parse(
    _AssetScope scope,
    Map<String, Object?> json,
  ) {
    final code = _field(json, 'code', 32);
    final enabled = json['enabled'];
    _assetRevision(json, 'revision', 0);
    if (json.length != 5 ||
        enabled is! bool ||
        _assetCode.stringMatch(code) != code) {
      throw _invalid;
    }
    return SchoolAssetCategory._(
      scope,
      _id(json),
      code,
      _assetLabel(json, 'label'),
      enabled,
    );
  }
}

enum SchoolAssetState {
  available('Available'),
  outOfService('Out of service'),
  retired('Retired');

  const SchoolAssetState(this.label);
  final String label;

  static SchoolAssetState _parse(Object? raw) => switch (raw) {
    'AVAILABLE' => available,
    'OUT_OF_SERVICE' => outOfService,
    'RETIRED' => retired,
    _ => throw _invalid,
  };

  bool _canTransitionTo(SchoolAssetState target) => switch (this) {
    available => target == outOfService,
    outOfService => target == available || target == retired,
    retired => false,
  };
}

class SchoolAssetRecord {
  const SchoolAssetRecord._(
    this._scope,
    this._exact,
    this.tag,
    this.label,
    this.registeredCategoryLabel,
    this.state,
    this.registeredOn,
    this._revision,
  );
  final _AssetScope _scope;
  final _AssetIdentity _exact;
  final String tag;
  final String label;
  final String registeredCategoryLabel;
  final SchoolAssetState state;
  final DateTime registeredOn;
  final int _revision;

  static SchoolAssetRecord _parse(
    _AssetScope scope,
    String category,
    Map<String, Object?> json,
  ) {
    final tag = _field(json, 'tag', 40);
    final parent = _id(json, 'categoryId');
    final state = SchoolAssetState._parse(json['state']);
    final revision = _assetRevision(json, 'revision', 0);
    if (json.length != 8 ||
        parent != category ||
        _assetTag.stringMatch(tag) != tag ||
        (revision == 0 && state != SchoolAssetState.available) ||
        (revision < 2 && state == SchoolAssetState.retired)) {
      throw _invalid;
    }
    return SchoolAssetRecord._(
      scope,
      (parent, _id(json)),
      tag,
      _assetLabel(json, 'label'),
      _assetLabel(json, 'categoryLabel'),
      state,
      _date(json, 'registeredOn'),
      revision,
    );
  }
}

class SchoolAssetStateEvent {
  const SchoolAssetStateEvent._(
    this._event,
    this._revision,
    this.before,
    this.after,
    this.schoolDay,
  );
  final String _event;
  final int _revision;
  final SchoolAssetState before;
  final SchoolAssetState after;
  final DateTime schoolDay;

  static SchoolAssetStateEvent _parse(Map<String, Object?> json) {
    final before = SchoolAssetState._parse(json['beforeState']);
    final after = SchoolAssetState._parse(json['afterState']);
    if (json.length != 6 || !before._canTransitionTo(after)) throw _invalid;
    _directoryInstant(json, 'changedAt');
    return SchoolAssetStateEvent._(
      _id(json),
      _assetRevision(json, 'assetRevision', 1),
      before,
      after,
      _date(json, 'changedOn'),
    );
  }
}

class AssetStateHistoryCursor {
  const AssetStateHistoryCursor._(
    this._scope,
    this._exact,
    this._revision,
    this._state,
  );
  final _AssetScope _scope;
  final _AssetIdentity _exact;
  final int _revision;
  final SchoolAssetState _state;
}

class AssetStateHistoryPage {
  const AssetStateHistoryPage._(this.asset, this.events, this.next);
  final SchoolAssetRecord asset;
  final List<SchoolAssetStateEvent> events;
  final AssetStateHistoryCursor? next;
}

extension SchoolAssetsDirectory on SchoolDirectory {
  _AssetScope _assetScope(SchoolMembership school) => (
    _assetsAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _assetsRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/inventory/assets';

  String _exactAssetPath(SchoolMembership school, _AssetIdentity exact) =>
      '${_assetsRoot(school)}/categories/${exact.$1}/items/${exact.$2}';

  Future<void> _checkAssets(
    SchoolMembership school,
    _AssetScope scope,
    CancelToken? cancel,
  ) async {
    if (!school.canReadAssets || scope != _assetScope(school)) throw _forbidden;
    final allowed = await _getObject(
      '${_assetsRoot(school)}/capabilities',
      cancel: cancel,
      parse: (json) {
        final read = json['canRead'];
        if (json.length != 2 || read is! bool || json['canManage'] is! bool) {
          throw _invalid;
        }
        return read;
      },
    );
    if (!allowed || scope != _assetScope(school)) throw _forbidden;
  }

  Future<AssetBrowsePage<SchoolAssetCategory>> schoolAssetCategories(
    SchoolMembership school, {
    AssetBrowseCursor? after,
    CancelToken? cancel,
  }) => _assetBrowse(
    school,
    null,
    after,
    cancel,
    SchoolAssetCategory._parse,
    (row) => row._category,
  );

  Future<AssetBrowsePage<SchoolAssetRecord>> schoolAssets(
    SchoolMembership school,
    SchoolAssetCategory selected, {
    AssetBrowseCursor? after,
    CancelToken? cancel,
  }) {
    if (selected._scope != _assetScope(school)) return Future.error(_forbidden);
    return _assetBrowse(
      school,
      selected._category,
      after,
      cancel,
      (scope, json) =>
          SchoolAssetRecord._parse(scope, selected._category, json),
      (row) => row._exact.$2,
    );
  }

  Future<AssetBrowsePage<T>> _assetBrowse<T>(
    SchoolMembership school,
    String? category,
    AssetBrowseCursor? after,
    CancelToken? cancel,
    T Function(_AssetScope, Map<String, Object?>) parse,
    String Function(T) id,
  ) async {
    final scope = _assetScope(school);
    if (after != null &&
        (after._scope != scope || after._category != category)) {
      throw _forbidden;
    }
    await _checkAssets(school, scope, cancel);
    final root = '${_assetsRoot(school)}/categories';
    final rows = await _get(
      category == null ? root : '$root/$category/items',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (json) => parse(scope, json),
    );
    if (scope != _assetScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final row in rows) {
      final next = id(row);
      if (last != null && next.compareTo(last) <= 0) throw _invalid;
      last = next;
    }
    return AssetBrowsePage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? AssetBrowseCursor._(scope, category, id(rows.last))
          : null,
    );
  }

  Future<SchoolAssetRecord> schoolAssetRecord(
    SchoolMembership school,
    SchoolAssetRecord selected, {
    CancelToken? cancel,
  }) async {
    final scope = _assetScope(school);
    if (selected._scope != scope) throw _forbidden;
    await _checkAssets(school, scope, cancel);
    final exact = await _getObject(
      _exactAssetPath(school, selected._exact),
      cancel: cancel,
      parse: (json) =>
          SchoolAssetRecord._parse(scope, selected._exact.$1, json),
    );
    if (scope != _assetScope(school) ||
        exact._exact != selected._exact ||
        exact.tag != selected.tag ||
        exact.registeredOn != selected.registeredOn ||
        exact.registeredCategoryLabel != selected.registeredCategoryLabel) {
      throw _forbidden;
    }
    final sameRevision = exact._revision == selected._revision;
    if (exact._revision < selected._revision ||
        (sameRevision &&
            (exact.label != selected.label || exact.state != selected.state)) ||
        (selected.state == SchoolAssetState.retired && !sameRevision)) {
      throw _invalid;
    }
    return exact;
  }

  Future<AssetStateHistoryPage> schoolAssetStateHistory(
    SchoolMembership school,
    SchoolAssetRecord selected, {
    AssetStateHistoryCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _assetScope(school);
    if (selected._scope != scope ||
        (after != null &&
            (after._scope != scope || after._exact != selected._exact))) {
      throw _forbidden;
    }
    final asset = await schoolAssetRecord(school, selected, cancel: cancel);
    var revision = after?._revision ?? 0;
    var state = after?._state ?? SchoolAssetState.available;
    if (revision > asset._revision) throw _invalid;
    final events = await _get(
      '${_exactAssetPath(school, selected._exact)}/state-events',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._revision},
      cancel: cancel,
      parse: SchoolAssetStateEvent._parse,
    );
    if (scope != _assetScope(school)) throw _forbidden;
    if (events.length > SchoolDirectory.pageSize) throw _invalid;
    final seen = <String>{};
    SchoolAssetState? snapshotState;
    for (final event in events) {
      if (event._revision <= revision ||
          event.before != state ||
          !seen.add(event._event)) {
        throw _invalid;
      }
      // The event query follows the detail query. A writer can advance the
      // item between them, so only compare the state at the known revision.
      if (event._revision > asset._revision) snapshotState ??= state;
      if (event.after == SchoolAssetState.retired &&
          event._revision < asset._revision) {
        throw _invalid; // Retired assets cannot consume another revision.
      }
      revision = event._revision;
      state = event.after;
    }
    final more =
        events.length == SchoolDirectory.pageSize &&
        revision < _assetMaxRevision &&
        state != SchoolAssetState.retired;
    if (snapshotState == null && (!more || revision == asset._revision)) {
      snapshotState = state;
    }
    if (snapshotState != null && snapshotState != asset.state) throw _invalid;
    return AssetStateHistoryPage._(
      asset,
      List.unmodifiable(events),
      more
          ? AssetStateHistoryCursor._(scope, selected._exact, revision, state)
          : null,
    );
  }
}
