part of 'school_directory.dart';

/// An observation of configured dates and recorded placement facts, never a
/// participation interval, an effective enrollment date, or an eligibility
/// or transition decision.
final class PlacementTransitionContext {
  const PlacementTransitionContext._(
    this.schoolToday,
    this.timezone,
    this.sourceYearContainsSchoolToday,
    this.hasExactOutgoingPromotion,
    this.otherPlacementYearIncludesSchoolToday,
    this.hasLaterDatedPlacementYear,
  );

  final DateTime schoolToday;
  final String timezone;
  final bool sourceYearContainsSchoolToday;
  final bool hasExactOutgoingPromotion;
  final bool otherPlacementYearIncludesSchoolToday;
  final bool hasLaterDatedPlacementYear;

  static PlacementTransitionContext _parse(
    StudentPlacement selected,
    Map<String, Object?> raw,
  ) {
    final observed = _date(raw, 'schoolToday');
    final source = raw['sourceYearContainsSchoolToday'];
    final promotion = raw['hasExactOutgoingPromotion'];
    final other = raw['otherPlacementYearIncludesSchoolToday'];
    final later = raw['hasLaterDatedPlacementYear'];
    if (source is! bool ||
        promotion is! bool ||
        other is! bool ||
        later is! bool ||
        source !=
            (!observed.isBefore(selected.startsOn) &&
                !observed.isAfter(selected.endsOn))) {
      throw _invalid;
    }
    return PlacementTransitionContext._(
      observed,
      _lessonPlanZone(raw, 'timezone'),
      source,
      promotion,
      other,
      later,
    );
  }
}

extension PlacementTransitionContextDirectory on SchoolDirectory {
  Future<PlacementTransitionContext> readPlacementTransitionContext(
    SchoolMembership school,
    StudentPlacementLink student,
    StudentPlacement selected, {
    required CancelToken cancel,
  }) async {
    bool hasScope() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        identical(selected._student, student) &&
        school.canReadPlacementTransitionContext &&
        student._scope == _placementScope(school);

    Future<void> reprove() async {
      if (!hasScope()) throw _forbidden;
      // This existing membership endpoint exposes effective grants only.
      // The exact context endpoint rechecks opt-in and authority atomically.
      final member = (await memberships(
        cancel: cancel,
        retryUnauthorized: false,
      )).where((entry) => entry.id == school.id).firstOrNull;
      if (!hasScope() || member?.canReadPlacementTransitionContext != true) {
        throw _forbidden;
      }
    }

    await reprove();
    final projection = await _readTransitionContextWire(
      '/api/v1/schools/${school.id}/academic-years/${selected._yearId}'
      '/classes/${selected._classId}/students/${student._studentId}'
      '/placement-transition-context',
      selected,
      hasScope,
      cancel,
    );
    await reprove();
    return projection;
  }

  Future<PlacementTransitionContext> _readTransitionContextWire(
    String path,
    StudentPlacement selected,
    bool Function() hasScope,
    CancelToken cancel,
  ) async {
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }

    bool current() => hasScope() && _session.isCurrent(lease);
    if (!current()) throw _signedOut;
    try {
      final response = await _dio.get<ResponseBody>(
        path,
        cancelToken: cancel,
        options: Options(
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
      final headers = response.headers.map.entries;
      final media = headers
          .where((field) => field.key.toLowerCase() == 'content-type')
          .expand((field) => field.value)
          .toList();
      final cache = headers
          .where((field) => field.key.toLowerCase() == 'cache-control')
          .expand((field) => field.value)
          .expand((value) => value.split(','))
          .map((directive) => directive.trim().toLowerCase())
          .toList();
      const privateDirectives = {
        'no-store',
        'private',
        'no-cache',
        'max-age=0',
        'must-revalidate',
      };
      if (!current()) throw _signedOut;
      if (headers.any((field) => field.key.toLowerCase() == 'content-range') ||
          media.length != 1 ||
          !_exactUtf8JsonMedia.hasMatch(media.single.trim()) ||
          !cache.contains('no-store') ||
          !cache.every(privateDirectives.contains)) {
        // A valid-looking JSON object cannot prove recorded facts when the
        // response is ranged or does not satisfy the native private contract.
        cancel.cancel();
        throw _invalid;
      }
      final body = response.data;
      if (body == null) throw _invalid;
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!current()) {
          if (!cancel.isCancelled) cancel.cancel();
          throw _signedOut;
        }
        if (chunk.length > _maxTransitionContextBytes - bytes.length) {
          // Dio may keep consuming upstream unless this request is cancelled.
          cancel.cancel();
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!current()) throw _signedOut;
      final raw = _TransitionContextJson(utf8.decode(bytes)).parse();
      return PlacementTransitionContext._parse(selected, raw);
    } on DioException catch (failure) {
      if (!current()) throw _signedOut;
      throw switch (failure.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } on DirectoryFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw _signedOut;
      throw _unavailable;
    }
  }
}

// Closed six-field scalar object; no nested/decoded-map parsing before
// checking decoded field identities. Cap bytes before copying or decoding.
const _maxTransitionContextBytes = 2048;

final class _TransitionContextJson {
  _TransitionContextJson(this._text);

  final String _text;
  int _at = 0;

  Map<String, Object?> parse() {
    _require(0x7b); // {
    final fields = <String, Object?>{};
    for (var index = 0; index < 6; index++) {
      if (index != 0) _require(0x2c); // ,
      final key = _string();
      if (fields.containsKey(key)) throw _invalid;
      _require(0x3a); // :
      fields[key] = switch (key) {
        'schoolToday' || 'timezone' => _string(),
        'sourceYearContainsSchoolToday' ||
        'hasExactOutgoingPromotion' ||
        'otherPlacementYearIncludesSchoolToday' ||
        'hasLaterDatedPlacementYear' => _boolean(),
        _ => throw _invalid,
      };
    }
    _require(0x7d); // }
    _skipWhitespace();
    if (_at != _text.length) throw _invalid;
    return fields;
  }

  String _string() {
    _skipWhitespace();
    final start = _at;
    _require(0x22);
    while (_at < _text.length) {
      final token = _text.codeUnitAt(_at++);
      if (token == 0x22) {
        final result = jsonDecode(_text.substring(start, _at));
        if (result is! String) throw _invalid;
        return result;
      }
      if (token == 0x5c) _at++; // JSON escape syntax is checked by jsonDecode.
    }
    throw _invalid;
  }

  bool _boolean() {
    _skipWhitespace();
    if (_text.startsWith('true', _at)) {
      _at += 4;
      return true;
    }
    if (_text.startsWith('false', _at)) {
      _at += 5;
      return false;
    }
    throw _invalid;
  }

  void _require(int token) {
    _skipWhitespace();
    if (_at == _text.length || _text.codeUnitAt(_at++) != token) throw _invalid;
  }

  void _skipWhitespace() {
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}
