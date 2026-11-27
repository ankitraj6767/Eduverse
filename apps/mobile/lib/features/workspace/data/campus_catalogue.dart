part of 'school_directory.dart';

typedef _CampusCatalogueScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

const _campusPageSize = 30;
final _campusCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$');
final _campusLabel = RegExp(r"^[\p{L}\p{M}\p{N} .,'’()&_–—-]+$", unicode: true);
final _campusLabelMeaningful = RegExp(r'[\p{L}\p{N}]', unicode: true);

class CampusCatalogueRecord {
  const CampusCatalogueRecord._(
    this._scope,
    this._key,
    this.code,
    this.label,
    this.retired,
    this._revision,
  );
  final _CampusCatalogueScope _scope;
  final String _key;
  final String code;
  final String label;
  final bool retired;
  final int _revision;

  static CampusCatalogueRecord _parse(
    _CampusCatalogueScope scope,
    Map<String, Object?> raw,
  ) {
    if (raw.length != 5) throw _invalid;
    final code = _field(raw, 'code', 32);
    final label = _field(raw, 'label', 200);
    final revision = raw['revision'];
    final retired = switch (raw['state']) {
      'ACTIVE' => false,
      'RETIRED' => true,
      _ => throw _invalid,
    };
    if (revision is! int ||
        revision < (retired ? 1 : 0) ||
        revision > 9007199254740991 ||
        _campusCode.stringMatch(code) != code ||
        _campusLabel.stringMatch(label) != label ||
        !_campusLabelMeaningful.hasMatch(label) ||
        label.runes.length > 100 ||
        label.trim() != label) {
      throw _invalid;
    }
    return CampusCatalogueRecord._(
      scope,
      _id(raw),
      code,
      label,
      retired,
      revision,
    );
  }
}

class CampusCatalogueCursor {
  const CampusCatalogueCursor._(this._scope, this._last);
  final _CampusCatalogueScope _scope;
  final String _last;
}

class CampusCataloguePage {
  const CampusCataloguePage._(this.records, this.next);
  final List<CampusCatalogueRecord> records;
  final CampusCatalogueCursor? next;
}

extension CampusCatalogueDirectory on SchoolDirectory {
  _CampusCatalogueScope _campusCatalogueScope(SchoolMembership school) => (
    _campusCatalogueAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _campusRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/campuses';

  Future<void> _proveCampusCatalogue(
    SchoolMembership school,
    _CampusCatalogueScope scope,
    CancelToken cancel,
  ) async {
    bool current() =>
        !_session.protectedReadsSuspended &&
        !cancel.isCancelled &&
        school.canReadCampusCatalogue &&
        scope == _campusCatalogueScope(school);
    if (!current()) throw _forbidden;
    final read = await _read(
      '/api/v1/me/schools',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! List) throw _invalid;
        final seen = <String>{};
        var allowed = false;
        for (final item in raw) {
          if (item is! Map<String, Object?>) throw _invalid;
          final member = SchoolMembership.fromJson(item);
          if (!seen.add(member.id)) throw _invalid;
          if (member.id == school.id) allowed = member.canReadCampusCatalogue;
        }
        return allowed;
      },
    );
    if (!current() || !read) throw _forbidden;
    await _read(
      '${_campusRoot(school)}/capabilities',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! Map<String, Object?> ||
            raw.length != 2 ||
            raw['canRead'] is! bool ||
            raw['canManage'] is! bool) {
          throw _invalid;
        }
        if (raw['canRead'] != true) throw _forbidden;
        return true;
      },
    );
    if (!current()) throw _forbidden;
  }

  Future<CampusCataloguePage> campusCatalogue(
    SchoolMembership school, {
    CampusCatalogueCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _campusCatalogueScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    await _proveCampusCatalogue(school, scope, cancel);
    final rows = await _read<List<CampusCatalogueRecord>>(
      _campusRoot(school),
      query: {'limit': _campusPageSize, 'after': ?after?._last},
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! List || raw.length > _campusPageSize) throw _invalid;
        final records = <CampusCatalogueRecord>[];
        final codes = <String>{};
        var last = after?._last;
        for (final item in raw) {
          if (item is! Map<String, Object?>) throw _invalid;
          final row = CampusCatalogueRecord._parse(scope, item);
          if ((last != null && row._key.compareTo(last) <= 0) ||
              !codes.add(row.code)) {
            throw _invalid;
          }
          last = row._key;
          records.add(row);
        }
        return List<CampusCatalogueRecord>.unmodifiable(records);
      },
    );
    await _proveCampusCatalogue(school, scope, cancel);
    return CampusCataloguePage._(
      rows,
      rows.length == _campusPageSize
          ? CampusCatalogueCursor._(scope, rows.last._key)
          : null,
    );
  }

  Future<CampusCatalogueRecord> exactCampusCatalogueRecord(
    SchoolMembership school,
    CampusCatalogueRecord selected, {
    required CancelToken cancel,
  }) async {
    final scope = selected._scope;
    await _proveCampusCatalogue(school, scope, cancel);
    final row = await _read(
      '${_campusRoot(school)}/${selected._key}',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! Map<String, Object?>) throw _invalid;
        return CampusCatalogueRecord._parse(scope, raw);
      },
    );
    if (row._key != selected._key ||
        row.code != selected.code ||
        row._revision < selected._revision ||
        (selected.retired && row._revision != selected._revision) ||
        (row._revision == selected._revision &&
            (row.retired != selected.retired || row.label != selected.label)) ||
        (!selected.retired &&
            row.retired &&
            row._revision == selected._revision + 1 &&
            row.label != selected.label)) {
      throw _invalid;
    }
    await _proveCampusCatalogue(school, scope, cancel);
    return row;
  }
}
