part of 'school_directory.dart';

final _enteredAssetTag = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$');
// Java String.strip(), which the existing exact native body lookup uses.
final _assetTagEdgeWhitespace = RegExp(
  r'^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+(?![\s\S])',
);

String? normalizeKnownAssetTag(String raw) {
  if (raw.length > 40) return null;
  final code = raw.replaceAll(_assetTagEdgeWhitespace, '');
  return _enteredAssetTag.stringMatch(code) == code
      ? code.toUpperCase()
      : null;
}

extension SchoolAssetTagLookupDirectory on SchoolDirectory {
  void _checkAssetTagScope(
    SchoolMembership school,
    _AssetScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn ||
        !school.canReadAssets ||
        scope != _assetScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveAssetTagAccess(
    SchoolMembership school,
    _AssetScope scope,
    CancelToken cancel,
  ) async {
    _checkAssetTagScope(school, scope, cancel);
    final members = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _checkAssetTagScope(school, scope, cancel);
    if (!members.any((row) => row.id == school.id && row.canReadAssets)) {
      throw _forbidden;
    }
    final canRead = await _read<bool>(
      '${_assetsRoot(school)}/capabilities',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 256,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final fields = wire._object(
          2,
          (name) => switch (name) {
            'canRead' || 'canManage' => wire._boolean(),
            _ => throw _invalid,
          },
        );
        wire._end();
        return fields['canRead'] == true;
      },
    );
    _checkAssetTagScope(school, scope, cancel);
    if (!canRead) throw _forbidden;
  }

  /// A single explicit lookup. The native POST is read-only; the tag only
  /// travels in its body. An independent point read must confirm the match.
  Future<SchoolAssetRecord> findAssetByTag(
    SchoolMembership school,
    String input, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final tag = normalizeKnownAssetTag(input);
    if (tag == null) throw _invalid;
    final scope = _assetScope(school);
    await _proveAssetTagAccess(school, scope, request);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }

    void current() {
      _checkAssetTagScope(school, scope, request);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    final _AssetIdentity identity;
    final SchoolAssetState state;
    try {
      current();
      final response = await _dio.post<ResponseBody>(
        '${_assetsRoot(school)}/tag-lookup',
        data: {'tag': tag},
        cancelToken: request,
        options: Options(
          contentType: Headers.jsonContentType,
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      current();
      final body = response.data;
      if (response.statusCode != 200 ||
          body == null ||
          !_staffFollowupPrivateReceipt(response.headers)) {
        request.cancel();
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        body.stream,
        maxBytes: 512,
        ensureCurrent: current,
        abort: request.cancel,
      );
      final wire = _StaffCategoryWire(raw);
      final fields = wire._object(
        3,
        (name) => switch (name) {
          'id' || 'categoryId' || 'state' => wire._string(),
          _ => throw _invalid,
        },
      );
      wire._end();
      identity = (_id(fields, 'categoryId'), _id(fields, 'id'));
      state = SchoolAssetState._parse(fields['state']);
    } on DioException catch (error) {
      current();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    }
    current();
    final point = await _read(
      _exactAssetPath(school, identity),
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final fields = wire._object(
          8,
          (name) => switch (name) {
            'id' ||
            'categoryId' ||
            'tag' ||
            'label' ||
            'categoryLabel' ||
            'state' ||
            'registeredOn' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        final asset = SchoolAssetRecord._parse(scope, identity.$1, fields);
        if (asset._exact != identity ||
            asset.tag != tag ||
            asset.state != state) {
          throw _invalid;
        }
        return asset;
      },
    );
    current();
    await _proveAssetTagAccess(school, scope, request);
    current();
    return point;
  });
}
