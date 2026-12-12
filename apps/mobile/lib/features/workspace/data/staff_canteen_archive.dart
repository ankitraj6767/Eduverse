part of 'school_directory.dart';

enum StaffCanteenArchivedDisposition { abandonedDraft, publishedThenWithdrawn }

extension StaffCanteenArchiveDirectory on SchoolDirectory {
  Future<Map<String, Object?>> _privateStaffCanteenObject(
    String path,
    CancelToken cancel,
    Map<String, Object?> Function(_StaffCategoryWire) parse, {
    Map<String, Object>? query,
    bool conflateMissing = false,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 4096,
    onNotFound: conflateMissing ? () => throw _unavailable : null,
    parse: (body) {
      if (body is! String) throw _invalid;
      final wire = _StaffCategoryWire(body);
      final item = parse(wire);
      wire._end();
      return item;
    },
  );

  Future<StaffCanteenArchivedDisposition> staffCanteenArchivedDisposition(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _staffMealScope(school);
    _assertStaffMealScope(school, scope, request);
    if (category._scope != scope ||
        selected._scope != scope ||
        selected._category != category._id ||
        !selected.canCheckArchivedDisposition) {
      throw _forbidden;
    }

    await _proveStaffMealRead(school, scope, request, exactPrivate: true);
    final day = _schoolDatePath(selected.servingOn);
    final row = await _privateStaffCanteenObject(
      '${_staffMealPath(school)}/categories/${category._id}'
      '/menus/${selected._id}/archived-disposition',
      request,
      (wire) => wire._object(
        6,
        (name) => switch (name) {
          'schoolId' ||
          'categoryId' ||
          'menuId' ||
          'servingOn' ||
          'disposition' => wire._string(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        },
      ),
      query: {'day': day},
      conflateMissing: true,
    );
    _assertStaffMealScope(school, scope, request);
    final revision = _staffMealRevision(row);
    if (_id(row, 'schoolId') != school.id ||
        _id(row, 'categoryId') != category._id ||
        _id(row, 'menuId') != selected._id ||
        _date(row, 'servingOn') != selected.servingOn ||
        revision != selected._revision) {
      throw _invalid;
    }
    final disposition = switch (row['disposition']) {
      'ABANDONED_DRAFT' when revision >= 1 =>
        StaffCanteenArchivedDisposition.abandonedDraft,
      'PUBLISHED_THEN_WITHDRAWN' when revision >= 2 =>
        StaffCanteenArchivedDisposition.publishedThenWithdrawn,
      _ => throw _invalid,
    };
    await _proveStaffMealRead(school, scope, request, exactPrivate: true);
    _assertStaffMealScope(school, scope, request);
    return disposition;
  });
}
