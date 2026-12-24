part of 'school_directory.dart';

typedef _StaffGradeScope = (Object, SchoolMembership, int, int);

final class StaffGradeScale {
  const StaffGradeScale._(
    this._scope,
    this._lease,
    this._id,
    this._key,
    this.label,
    this.version,
  );
  final _StaffGradeScope _scope;
  final AccessLease _lease;
  final String _id;
  final String _key;
  final String label;
  final int version;
}

final class StaffGradeBand {
  const StaffGradeBand._(this._hundredths, this.label);
  final int _hundredths;
  final String label;

  String get minimumPercent {
    final whole = _hundredths ~/ 100;
    final fraction = _hundredths % 100;
    if (fraction == 0) return '$whole%';
    return '$whole.${fraction.toString().padLeft(2, '0').replaceFirst(RegExp(r'0$'), '')}%';
  }
}

final _exampleGradePoints = RegExp(r'^(?:0|[1-9][0-9]{0,5})(?:\.[0-9]{1,2})?$');

int? _exampleGradePointsHundredths(String input) {
  final value = input.trim();
  final match = _exampleGradePoints.firstMatch(value);
  if (match == null || match.end != value.length) return null;
  final parts = value.split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
}

/// Applies the native minimum-percent rule to example points only.
StaffGradeBand? previewStaffGradeBand(
  List<StaffGradeBand> verifiedBands,
  String earnedPoints,
  String maximumPoints,
) {
  final earned = _exampleGradePointsHundredths(earnedPoints);
  final maximum = _exampleGradePointsHundredths(maximumPoints);
  if (earned == null || maximum == null || maximum == 0 || earned > maximum) {
    return null;
  }
  // Match ExamMarks' exact cross multiplication, without rounding a ratio.
  for (final band in verifiedBands) {
    if (earned * 10000 >= maximum * band._hundredths) return band;
  }
  return null;
}

final class StaffGradeScalesCursor {
  const StaffGradeScalesCursor._(this._scope, this._lease, this._id);
  final _StaffGradeScope _scope;
  final AccessLease _lease;
  final String _id;
}

final class StaffGradeScalesPage {
  const StaffGradeScalesPage._(this.rows, this.next);
  final List<StaffGradeScale> rows;
  final StaffGradeScalesCursor? next;
}

final _gradeScaleKey = RegExp(r'^[a-z][a-z0-9-]{0,39}$');
final _gradeBandControls = RegExp(r'[\p{Cc}\p{Cf}]', unicode: true);
const _staffGradePageSize = 15;
// Fully escaped <=15 x (UUID 36, key 40, label 100, property names 17)
// x six bytes, plus version and punctuation. Exact detail's <=20 bands
// with <=24-unit labels and fixed-precision thresholds are smaller.
const _staffGradeWireMax = 48 * 1024;

({bool identity, int? length}) _staffGradePrivateEnvelope(Headers headers) {
  List<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value).toList();
  final directives = values('cache-control').expand((value) => value.split(','))
      .map((part) => part.trim().toLowerCase()).toList();
  final ages = values('age'), lengths = values('content-length'), encodings = values('content-encoding');
  final length = lengths.length == 1 ? lengths.single.trim() : null;
  final encoding = encodings.length == 1 ? encodings.single.trim().toLowerCase() : null;
  if (!_staffFollowupPrivateReceipt(headers) || directives.toSet().length != directives.length ||
      ages.length > 1 || (ages.isNotEmpty && ages.single.trim() != '0') ||
      encodings.length > 1 || (encoding != null && !['identity', 'gzip'].contains(encoding)) ||
      lengths.length > 1 || (length != null &&
        (RegExp(r'^(0|[1-9][0-9]{0,4})$').stringMatch(length) != length || int.parse(length) > _staffGradeWireMax))) {
    throw _invalid;
  }
  return (identity: encoding == null || encoding == 'identity', length: length == null ? null : int.parse(length));
}

extension StaffGradeScalesDirectory on SchoolDirectory {
  _StaffGradeScope _gradeScope(SchoolMembership school) => (
    _staffGradeScaleAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<StaffGradeScalesPage> staffGradeScales(
    SchoolMembership school, {
    StaffGradeScalesCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _gradeScope(school);
    if (after != null && (after._scope != scope ||
        !_session.isCurrentBearer(after._lease))) {
      throw _forbidden;
    }
    return _readGradeScale(
      school,
      scope,
      cancel,
      query: {'limit': _staffGradePageSize, 'after': ?after?._id},
      selectionLease: after?._lease,
      parse: (wire, lease) {
        final rows = wire.summaries(scope, lease);
        var previous = after?._id;
        for (final row in rows) {
          if (previous != null && row._id.compareTo(previous) <= 0) {
            throw _invalid;
          }
          previous = row._id;
        }
        return StaffGradeScalesPage._(
          List.unmodifiable(rows),
          rows.length == _staffGradePageSize
              ? StaffGradeScalesCursor._(scope, lease, rows.last._id)
              : null,
        );
      },
    );
  }

  Future<List<StaffGradeBand>> staffGradeScaleBands(
    SchoolMembership school,
    StaffGradeScale scale, {
    required CancelToken cancel,
  }) async {
    final scope = _gradeScope(school);
    if (scale._scope != scope || !_session.isCurrentBearer(scale._lease)) {
      throw _forbidden;
    }
    return _readGradeScale(
      school,
      scope,
      cancel,
      id: scale._id,
      selectionLease: scale._lease,
      parse: (wire, _) => wire.bands(scale),
    );
  }

  Future<T> _readGradeScale<T>(
    SchoolMembership school,
    _StaffGradeScope scope,
    CancelToken cancel, {
    String? id,
    Map<String, Object>? query,
    AccessLease? selectionLease,
    required T Function(_StaffGradeWire, AccessLease) parse,
  }) async {
    bool currentScope() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        _session.phase == SessionPhase.signedIn &&
        scope == _gradeScope(school);
    if (!school.canReadStaffGradeScales) throw _forbidden;
    if (!currentScope()) throw _signedOut;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }
    void current() {
      if (!currentScope() || !_session.isCurrentBearer(lease) ||
          (selectionLease != null && !_session.isCurrentBearer(selectionLease))) {
        throw _signedOut;
      }
      _comparisonId(school.id);
      if (id != null) _comparisonId(id);
    }

    return _withStaffFollowupTransport(cancel, (request) async {
      void live() {
        current();
        if (request.isCancelled) throw _unavailable;
      }

      Future<void> prove() async {
        live();
        final members = await _readMemberships(
          cancel: request, retryUnauthorized: false,
          requireCompleteResponse: true, exactPrivateJson: true,
        );
        live();
        final exact = members.where((m) => m.id == school.id);
        if (exact.length != 1 ||
            exact.single.slug.value != school.slug.value ||
            exact.single.displayName != school.displayName ||
            !exact.single.canReadStaffGradeScales) {
          throw _forbidden;
        }
      }

      ResponseBody? remaining;
      try {
        // Both native scale reads enforce the exact exams.manage grant and
        // exams module. The same owned bearer must survive all three reads.
        await prove();
        final path = '/api/v1/schools/${school.id}/exam-grading-scales';
        final response = await _dio.get<ResponseBody>(
          id == null ? path : '$path/$id',
          queryParameters: query,
          cancelToken: request,
          options: Options(
            responseType: ResponseType.stream,
            validateStatus: (code) => code == 200,
            followRedirects: false,
            receiveDataWhenStatusError: false,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Cache-Control': 'no-store',
              'Accept': 'application/json',
            },
          ),
        );
        remaining = response.data;
        live();
        final received = remaining, envelope = _staffGradePrivateEnvelope(response.headers);
        if (received == null || response.statusCode != 200) throw _invalid;
        remaining = null;
        final raw = await readBoundedUtf8Body(
          received.stream, maxBytes: _staffGradeWireMax,
          ensureCurrent: live, abort: request.cancel,
        );
        live();
        if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
          throw _invalid;
        }
        final result = parse(_StaffGradeWire(raw), lease);
        await prove();
        live();
        return result;
      } on DioException catch (error) {
        live();
        throw switch (error.response?.statusCode) {
          401 => _signedOut,
          403 || 404 => _forbidden,
          _ => _unavailable,
        };
      } on FormatException {
        throw _invalid;
      } finally {
        final body = remaining;
        if (body != null) {
          // A rejected private envelope must report its failure immediately.
          // Abort upstream first, then detach the unread response without
          // waiting for its cancellation future (which can stall a UI).
          if (!request.isCancelled) request.cancel();
          unawaited(_detachStaffGradeBody(body));
        }
      }
    });
  }
}

Future<void> _detachStaffGradeBody(ResponseBody body) async {
  try {
    await body.stream.listen((_) {}).cancel();
  } catch (_) {
    // The request was aborted and the protected read already failed.
  }
}

final class _StaffGradeWire {
  _StaffGradeWire(this._wire);
  final String _wire;
  int _at = 0;

  Map<String, Object? Function()> get _summaryFields => {
    'id': _string,
    'key': _string,
    'label': _string,
    'version': _version,
  };

  StaffGradeScale _summary(_StaffGradeScope scope, AccessLease lease, Map<String, Object?> row) {
    final key = _field(row, 'key', 40);
    if (_gradeScaleKey.stringMatch(key) != key) throw _invalid;
    return StaffGradeScale._(
      scope,
      lease,
      _id(row),
      key,
      _field(row, 'label', 100),
      row['version']! as int,
    );
  }

  List<StaffGradeScale> summaries(_StaffGradeScope scope, AccessLease lease) {
    final keys = <String>{};
    final rows = _array(_staffGradePageSize, () {
      final row = _summary(scope, lease, _object(_summaryFields));
      if (!keys.add(row._key)) throw _invalid;
      return row;
    });
    _end();
    return rows;
  }

  List<StaffGradeBand> bands(StaffGradeScale selected) {
    final items = <StaffGradeBand>[];
    final labels = <String>{};
    final fields = _object({
      ..._summaryFields,
      'bands': () => _array(20, () {
        final band = _object({
          'minimumPercent': _percent,
          'gradeLabel': _string,
        });
        final label = _field(band, 'gradeLabel', 24);
        if (_gradeBandControls.hasMatch(label) || !labels.add(label)) {
          throw _invalid;
        }
        final value = band['minimumPercent']! as int;
        if (items.isNotEmpty && value >= items.last._hundredths) throw _invalid;
        final row = StaffGradeBand._(value, label);
        items.add(row);
        return row;
      }),
    });
    _end();
    final detail = _summary(selected._scope, selected._lease, fields);
    if (detail._id != selected._id ||
        detail._key != selected._key ||
        detail.label != selected.label ||
        detail.version != selected.version ||
        items.isEmpty ||
        items.last._hundredths != 0) {
      throw _invalid;
    }
    return List.unmodifiable(items);
  }

  int _version() {
    final value = int.parse(_digits(16));
    if (value < 1 || value > 9007199254740991) throw _invalid;
    return value;
  }

  int _percent() {
    final whole = int.parse(_digits(3));
    // Fixed scale numeric(5,2) is a plain Jackson decimal; do not round
    // doubles or accept malformed numeric tokens/scientific notation.
    var fractional = '';
    if (_at < _wire.length && _wire.codeUnitAt(_at) == 0x2e) {
      _at++;
      fractional = _digits(2, leadingZeros: true, skipSpace: false);
    }
    final value =
        whole * 100 +
        (fractional.isEmpty ? 0 : int.parse(fractional.padRight(2, '0')));
    if (value > 10000) throw _invalid;
    return value;
  }

  String _digits(int max, {bool leadingZeros = false, bool skipSpace = true}) {
    if (skipSpace) _space();
    final start = _at;
    while (_at < _wire.length) {
      final unit = _wire.codeUnitAt(_at);
      if (unit < 0x30 || unit > 0x39) break;
      if (++_at - start > max) throw _invalid;
    }
    final value = _wire.substring(start, _at);
    if (value.isEmpty ||
        (!leadingZeros && value.length > 1 && value.startsWith('0'))) {
      throw _invalid;
    }
    return value;
  }

  List<T> _array<T>(int max, T Function() item) {
    _require(0x5b);
    final values = <T>[];
    if (!_take(0x5d)) {
      do {
        if (values.length == max) throw _invalid;
        values.add(item());
      } while (_take(0x2c));
      _require(0x5d);
    }
    return values;
  }

  Map<String, Object?> _object(Map<String, Object? Function()> read) {
    _require(0x7b);
    final fields = <String, Object?>{};
    do {
      final key = _string();
      final value = read[key];
      if (value == null || fields.containsKey(key)) throw _invalid;
      _require(0x3a);
      fields[key] = value();
    } while (_take(0x2c));
    _require(0x7d);
    if (fields.length != read.length) throw _invalid;
    return fields;
  }

  String _string() {
    _space();
    final start = _at;
    _require(0x22);
    while (_at < _wire.length) {
      final ch = _wire.codeUnitAt(_at++);
      if (ch == 0x22) {
        final value = jsonDecode(_wire.substring(start, _at));
        if (value is String) return value;
        throw _invalid;
      }
      if (ch == 0x5c) _at++;
    }
    throw _invalid;
  }

  bool _take(int token) {
    _space();
    if (_at == _wire.length || _wire.codeUnitAt(_at) != token) return false;
    _at++;
    return true;
  }

  void _require(int token) {
    if (!_take(token)) throw _invalid;
  }

  void _space() {
    while (_at < _wire.length) {
      final ch = _wire.codeUnitAt(_at);
      if (ch != 0x20 && ch != 0x09 && ch != 0x0a && ch != 0x0d) return;
      _at++;
    }
  }

  void _end() {
    _space();
    if (_at != _wire.length) throw _invalid;
  }
}
