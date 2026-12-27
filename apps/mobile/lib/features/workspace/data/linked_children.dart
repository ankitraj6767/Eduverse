part of 'school_directory.dart';

typedef _FamilyScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

/// Authorizes navigation from an in-session, server-returned linked child list.
/// The server rechecks the guardian relationship for each feature read.
class FamilyAccess {
  const FamilyAccess._(this._scope);
  final _FamilyScope _scope;
}

class LinkedChild {
  const LinkedChild._(this._studentId, this.displayName);

  final String _studentId;
  final String displayName;

  static LinkedChild _parse(Map<String, Object?> json) =>
      LinkedChild._(_id(json, 'studentId'), _field(json, 'displayName', 160));
}

/// An opaque cursor issued by this directory for one school and session.
class LinkedChildCursor {
  const LinkedChildCursor._(
    this._authority,
    this._schoolId,
    this._generation,
    this._readEpoch,
    this._studentId,
  );

  final Object _authority;
  final String _schoolId;
  final int _generation;
  final int _readEpoch;
  final String _studentId;
}

class LinkedChildPage {
  const LinkedChildPage._(
    this.children,
    this.next,
    this.familyAccess,
    this._after,
  );

  final List<LinkedChild> children;
  final LinkedChildCursor? next;
  final FamilyAccess? familyAccess;
  final LinkedChildCursor? _after;
}

extension LinkedChildrenDirectory on SchoolDirectory {
  _FamilyScope _familyScope(SchoolMembership school) => (
    _familyAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<LinkedChildPage> myChildren(
    SchoolMembership school, {
    LinkedChildCursor? after,
    CancelToken? cancel,
  }) => _readLinkedChildren(school, after: after, cancel: cancel);

  Future<LinkedChildPage> _readLinkedChildren(
    SchoolMembership school, {
    LinkedChildCursor? after,
    CancelToken? cancel,
    bool requireCompleteResponse = false,
    bool exactPrivateJson = false,
  }) async {
    final generation = _session.generation;
    final readEpoch = _session.protectedReadEpoch;
    final familyScope = _familyScope(school);
    if (after != null &&
        (!identical(after._authority, _childrenAuthority) ||
            after._schoolId != school.id ||
            after._generation != generation ||
            after._readEpoch != readEpoch)) {
      throw _forbidden;
    }
    final cursor = after?._studentId;
    final children = await _get(
      '/api/v1/schools/${school.id}/my-children',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?cursor},
      cancel: cancel,
      retryUnauthorized: !exactPrivateJson,
      requireCompleteResponse: requireCompleteResponse,
      exactPrivateJson: exactPrivateJson,
      parse: LinkedChild._parse,
    );
    String? previous = cursor;
    for (final child in children) {
      // PostgreSQL sorts UUIDs by unsigned byte order, equivalent to lexical
      // ordering for their fixed-width canonical lowercase representation.
      if (previous != null && child._studentId.compareTo(previous) <= 0) {
        throw _invalid;
      }
      previous = child._studentId;
    }
    if (children.length > SchoolDirectory.pageSize) throw _invalid;
    return LinkedChildPage._(
      List.unmodifiable(children),
      children.length == SchoolDirectory.pageSize
          ? LinkedChildCursor._(
              _childrenAuthority,
              school.id,
              generation,
              readEpoch,
              children.last._studentId,
            )
          : null,
      children.isEmpty ? null : FamilyAccess._(familyScope),
      after,
    );
  }

  /// Confirm only an already displayed exact child. The original list is
  /// navigation, not authority; this point independently rechecks membership
  /// and the current relationship. No page probe, retry or new entitlement.
  Future<String> confirmLinkedChild(
    SchoolMembership school,
    LinkedChildPage page,
    LinkedChild selected,
    AccessLease lease, {
    required CancelToken cancel,
  }) async {
    final scope = _familyScope(school);
    if (page.familyAccess?._scope != scope ||
        !page.children.any((row) => identical(row, selected))) {
      throw _forbidden;
    }
    if (cancel.isCancelled || !_session.isCurrentBearer(lease)) {
      throw _signedOut;
    }
    return _withStaffFollowupTransport(cancel, (request) async {
      void current() {
        if (scope != _familyScope(school) ||
            !_session.isCurrentBearer(lease)) {
          throw _signedOut;
        }
        if (request.isCancelled || cancel.isCancelled) throw _unavailable;
      }

      Future<String> observe() async {
        current();
        final response = await _dio.get<ResponseBody>(
          '/api/v1/schools/${school.id}/my-children/${selected._studentId}',
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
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
        Iterable<String> values(String name) => response.headers.map.entries
            .where((field) => field.key.toLowerCase() == name)
            .expand((field) => field.value);
        final media = values('content-type').toList();
        final cache = values('cache-control').toList();
        if (response.statusCode != 200 || body == null ||
            response.headers.map.keys.any(
              (name) => name.toLowerCase() == 'content-range',
            ) ||
            media.length != 1 ||
            !_exactUtf8JsonMedia.hasMatch(media.single.trim()) ||
            cache.length != 1 ||
            cache.single.trim().toLowerCase() != 'no-store') {
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 2048,
          ensureCurrent: current,
          abort: request.cancel,
          cancellation: request.whenCancel,
        );
        current();
        final lengths = values('content-length').toList();
        if (lengths.isNotEmpty && values('content-encoding').isEmpty &&
            (lengths.length != 1 ||
                int.tryParse(lengths.single) != utf8.encode(raw).length)) {
          throw _invalid;
        }
        final reader = _StaffCategoryWire(raw);
        final fields = reader._object(2, (name) => switch (name) {
          'studentId' || 'displayName' => reader._string(),
          _ => throw _invalid,
        });
        reader._end();
        final checked = LinkedChild._parse(fields);
        if (checked._studentId != selected._studentId ||
            checked.displayName.runes.any(
              (unit) => unit < 0x20 || (unit >= 0x7f && unit <= 0x9f),
            )) {
          throw _invalid;
        }
        current();
        return checked.displayName;
      }

      void Function()? unregister;
      StreamSubscription<int>? expiry;
      try {
        current();
        unregister = _session.registerAccessCleanup(lease, request.cancel);
        expiry = Stream<int>.periodic(
          const Duration(milliseconds: 250), (tick) => tick,
        ).listen((_) {
          if (!_session.isCurrentBearer(lease)) request.cancel();
        });
        final name = await Future.any<String>([
          observe(),
          request.whenCancel.then<String>(
            (_) => throw (_session.isCurrentBearer(lease) ? _unavailable : _signedOut),
          ),
        ]).timeout(const Duration(seconds: 30), onTimeout: () {
          request.cancel();
          throw _unavailable;
        });
        current();
        return name;
      } on DioException catch (error) {
        current();
        if (error.response?.statusCode == 401) throw _signedOut;
        // A neutral miss is unavailable, not evidence of a revoked link.
        throw _unavailable;
      } on FormatException {
        throw _invalid;
      } on NoWorkspaceSession {
        throw _signedOut;
      } finally {
        unregister?.call();
        await expiry?.cancel();
        if (!request.isCancelled) request.cancel();
      }
    });
  }
}
