part of 'school_directory.dart';

class SubjectGroupYear {
  const SubjectGroupYear._(this._year);
  final AcademicYear _year;
  String get label => _year.label;
}

class SubjectGroupHeader {
  const SubjectGroupHeader._(
    this._year,
    this.code,
    this.label,
    this.retired,
    this._revision,
  );
  final SubjectGroupYear _year;
  final String code;
  final String label;
  final bool retired;
  final int _revision;
  int get revision => _revision;

  static final _neutralLabel = RegExp(
    r"^[\p{L}\p{N}][\p{L}\p{M}\p{N} .&()/'’+\-]*$",
    unicode: true,
  );

  static SubjectGroupHeader _parse(
    SubjectGroupYear year,
    Map<String, Object?> raw, {
    required bool detail,
  }) {
    if (raw.length != (detail ? 5 : 4)) throw _invalid;
    final revision = raw['revision'];
    final label = _field(raw, 'label', 160);
    final code = _groupSubjectCode(raw);
    final retired = switch (raw['state']) {
      'ACTIVE' => false,
      'RETIRED' => true,
      _ => throw _invalid,
    };
    if (revision is! int ||
        revision < (retired ? 2 : 1) ||
        revision > 9007199254740991 ||
        label.runes.length > 80 ||
        label.trim() != label ||
        _neutralLabel.stringMatch(label) != label ||
        label.toLowerCase().contains('www.')) {
      throw _invalid;
    }
    return SubjectGroupHeader._(year, code, label, retired, revision);
  }
}

String _groupSubjectCode(Map<String, Object?> raw) {
  final code = _field(raw, 'code', 24);
  if (_curriculumSubjectCode.stringMatch(code) != code) throw _invalid;
  return code;
}

class GroupCatalogSubject {
  const GroupCatalogSubject._(this._id, this.code, this.label);
  final String _id;
  final String code;
  final String label;
}

class SubjectGroupDetail {
  const SubjectGroupDetail._(this.header, this.subjects);
  final SubjectGroupHeader header;
  final List<GroupCatalogSubject> subjects;
}

class SubjectGroupCursor {
  const SubjectGroupCursor._(this._year, this._last);
  final SubjectGroupYear _year;
  final String _last;
}

class SubjectGroupPage {
  const SubjectGroupPage._(this.groups, this.next);
  final List<SubjectGroupHeader> groups;
  final SubjectGroupCursor? next;
}

extension SubjectGroupsDirectory on SchoolDirectory {
  static const _groupPageSize = 30;

  SubjectGroupYear subjectGroupYear(
    SchoolMembership school,
    AcademicYear year,
  ) {
    if (!school.canReadSubjectGroups ||
        _session.protectedReadsSuspended ||
        year._discoveryScope != _academicDiscoveryScope(school)) {
      throw _forbidden;
    }
    return SubjectGroupYear._(year);
  }

  String _subjectGroupsPath(SchoolMembership school, SubjectGroupYear year) =>
      '/api/v1/schools/${school.id}/academic-years/${year._year.id}/subject-groups';

  Future<void> _proveSubjectGroups(
    SchoolMembership school,
    SubjectGroupYear year,
    CancelToken? cancel,
  ) async {
    bool exact() =>
        !_session.protectedReadsSuspended &&
        school.canReadSubjectGroups &&
        year._year._discoveryScope == _academicDiscoveryScope(school);
    if (!exact()) throw _forbidden;
    final current = (await memberships(
      cancel: cancel,
    )).where((record) => record.id == school.id).firstOrNull;
    if (!exact() || current?.canReadSubjectGroups != true) throw _forbidden;
  }

  Future<SubjectGroupPage> subjectGroups(
    SchoolMembership school,
    SubjectGroupYear year, {
    SubjectGroupCursor? after,
    CancelToken? cancel,
  }) async {
    if (after != null && !identical(after._year, year)) throw _forbidden;
    await _proveSubjectGroups(school, year, cancel);
    final rows = await _read<List<SubjectGroupHeader>>(
      _subjectGroupsPath(school, year),
      query: {'limit': _groupPageSize, 'after': ?after?._last},
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! List || raw.length > _groupPageSize) throw _invalid;
        final groups = <SubjectGroupHeader>[];
        var previous = after?._last;
        for (final row in raw) {
          if (row is! Map<String, Object?>) throw _invalid;
          final group = SubjectGroupHeader._parse(year, row, detail: false);
          if (previous != null && group.code.compareTo(previous) <= 0) {
            throw _invalid;
          }
          previous = group.code;
          groups.add(group);
        }
        return List<SubjectGroupHeader>.unmodifiable(groups);
      },
    );
    await _proveSubjectGroups(school, year, cancel);
    return SubjectGroupPage._(
      rows,
      rows.length == _groupPageSize
          ? SubjectGroupCursor._(year, rows.last.code)
          : null,
    );
  }

  Future<SubjectGroupDetail> subjectGroupDetail(
    SchoolMembership school,
    SubjectGroupYear year,
    SubjectGroupHeader selected, {
    CancelToken? cancel,
  }) async {
    if (!identical(selected._year, year)) throw _forbidden;
    await _proveSubjectGroups(school, year, cancel);
    final result = await _read(
      '${_subjectGroupsPath(school, year)}/${selected.code}',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! Map<String, Object?>) throw _invalid;
        return _parseSubjectGroupDetail(year, selected, raw);
      },
    );
    await _proveSubjectGroups(school, year, cancel);
    return result;
  }
}

SubjectGroupDetail _parseSubjectGroupDetail(
  SubjectGroupYear year,
  SubjectGroupHeader selected,
  Map<String, Object?> raw,
) {
  final header = SubjectGroupHeader._parse(year, raw, detail: true);
  final entries = raw['subjects'];
  if (header.code != selected.code ||
      header._revision < selected._revision ||
      ((selected.retired || header._revision == selected._revision) &&
          (header._revision != selected._revision ||
              header.retired != selected.retired ||
              header.label != selected.label)) ||
      entries is! List ||
      entries.isEmpty ||
      entries.length > 16) {
    throw _invalid;
  }
  final ids = <String>{};
  final codes = <String>{};
  final result = <GroupCatalogSubject>[];
  for (final item in entries) {
    if (item is! Map<String, Object?> || item.length != 3) throw _invalid;
    final code = _groupSubjectCode(item);
    final id = _id(item);
    if (!ids.add(id) || !codes.add(code)) throw _invalid;
    result.add(
      GroupCatalogSubject._(id, code, _curriculumLabel(item['label'], 100)),
    );
  }
  return SubjectGroupDetail._(header, List.unmodifiable(result));
}
