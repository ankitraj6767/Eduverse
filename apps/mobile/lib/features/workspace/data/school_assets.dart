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
// One existing bounded page of 50 rows. Leave room for maximum label lengths
// and JSON escaping while refusing an unbounded or partial private response.
const _assetPageMaxBytes = 128 * 1024;
final _assetJsonType = RegExp(
  r'^application/json(?:\s*;|$)',
  caseSensitive: false,
);

Map<String, Object?> _assetObject(Object? payload) {
  if (payload is! Map<String, Object?>) throw _invalid;
  return payload;
}

List<T> _assetRows<T>(
  Object? payload,
  T Function(Map<String, Object?>) parse,
) {
  if (payload is! List<Object?> || payload.length > SchoolDirectory.pageSize) {
    throw _invalid;
  }
  return List.unmodifiable(payload.map((row) => parse(_assetObject(row))));
}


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

  Future<Object?> _readAssetJson(
    SchoolMembership school,
    _AssetScope scope,
    String path,
    CancelToken? cancel, {
    Map<String, Object>? query,
  }) async {
    final request = cancel ?? CancelToken();
    AccessLease? rejected;
    // Preserve the ordinary protected GET's single rejected-lease refresh.
    for (var attempt = 0; attempt < 2; attempt++) {
      if (request.isCancelled) throw _unavailable;
      if (scope != _assetScope(school)) throw _forbidden;
      final AccessLease lease;
      try {
        lease = await _session.access(rejected: rejected);
      } on NoWorkspaceSession {
        throw _signedOut;
      } catch (_) {
        throw _unavailable;
      }

      void ensureCurrent() {
        if (scope != _assetScope(school) || !_session.isCurrent(lease)) {
          if (!request.isCancelled) request.cancel();
          throw _signedOut;
        }
        if (request.isCancelled) throw _unavailable;
      }

      ensureCurrent();
      try {
        final response = await _dio.get<ResponseBody>(
          path,
          queryParameters: query,
          cancelToken: request,
          options: Options(
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            followRedirects: false,
            validateStatus: (status) =>
                status != null && status >= 200 && status < 300,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        ensureCurrent();
        final body = response.data;
        final type = response.headers[Headers.contentTypeHeader];
        final cache = response.headers['cache-control'];
        // Native complete asset projections use HTTP 200 and no-store.
        if (response.statusCode != 200 ||
            response.headers.map.keys.any(
              (name) => name.toLowerCase() == 'content-range',
            ) ||
            type == null ||
            type.length != 1 ||
            !_assetJsonType.hasMatch(type.single) ||
            cache == null ||
            cache.any((value) => value.contains('"')) ||
            !cache
                .expand((value) => value.split(','))
                .any((value) => value.trim().toLowerCase() == 'no-store') ||
            body == null) {
          request.cancel();
          throw _invalid;
        }
        final wire = await readBoundedUtf8Body(
          body.stream,
          maxBytes: _assetPageMaxBytes,
          ensureCurrent: ensureCurrent,
          abort: () {
            if (!request.isCancelled) request.cancel();
          },
        );
        ensureCurrent();
        return jsonDecode(wire);
      } on DioException catch (error) {
        ensureCurrent();
        final code = error.response?.statusCode;
        if (code == 401 && attempt == 0) {
          rejected = lease;
          continue;
        }
        if (code == 401) throw _signedOut;
        if (code == 403 || code == 404) throw _forbidden;
        throw _unavailable;
      } on FormatException {
        throw _invalid;
      }
    }
    throw _signedOut;
  }

  Future<void> _checkAssets(
    SchoolMembership school,
    _AssetScope scope,
    CancelToken? cancel,
  ) async {
    if (!school.canReadAssets || scope != _assetScope(school)) throw _forbidden;
    final json = _assetObject(
      await _readAssetJson(
        school,
        scope,
        '${_assetsRoot(school)}/capabilities',
        cancel,
      ),
    );
    final allowed = json['canRead'];
    if (json.length != 2 || allowed is! bool || json['canManage'] is! bool) {
      throw _invalid;
    }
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
    final rows = _assetRows<T>(
      await _readAssetJson(
        school,
        scope,
        category == null ? root : '$root/$category/items',
        cancel,
        query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      ),
      (json) => parse(scope, json),
    );
    if (scope != _assetScope(school)) throw _forbidden;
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
    final exact = SchoolAssetRecord._parse(
      scope,
      selected._exact.$1,
      _assetObject(
        await _readAssetJson(
          school,
          scope,
          _exactAssetPath(school, selected._exact),
          cancel,
        ),
      ),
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
    final events = _assetRows(
      await _readAssetJson(
        school,
        scope,
        '${_exactAssetPath(school, selected._exact)}/state-events',
        cancel,
        query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._revision},
      ),
      SchoolAssetStateEvent._parse,
    );
    if (scope != _assetScope(school)) throw _forbidden;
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
