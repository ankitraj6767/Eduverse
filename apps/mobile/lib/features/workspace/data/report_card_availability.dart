part of 'school_directory.dart';

/// Minted only after the existing report-list audience and list have passed.
/// A supplied ID or a generic school membership cannot construct this proof.
class ReportAvailabilityAccess {
  const ReportAvailabilityAccess._(
    this._scope,
    this._child,
    this._originalPage,
  );
  final _ReportScope _scope;
  final ReportCardChild? _child;
  final List<ReportCardSelection> _originalPage;
}

enum ReportAvailability { none, recent }

typedef ReportAvailabilityHandoff = ({
  ReportAvailability status,
  ReportCardSelection? exactSelection,
});

// Twenty canonical rows use a few KiB; leave room for valid JSON escaping
// and whitespace, but cap bytes before UTF-8/JSON decoding or copying.
const _maxAvailabilityBytes = 16384;

extension ReportAvailabilityDirectory on SchoolDirectory {
  Future<ReportAvailability> checkReportAvailability(
    SchoolMembership school,
    ReportAvailabilityAccess proof, {
    ReportCardChild? child,
    required CancelToken cancel,
  }) async => (await _checkReportAvailability(
    school,
    proof,
    child: child,
    cancel: cancel,
  )).status;

  Future<ReportAvailabilityHandoff> checkLinkedReportAvailabilityHandoff(
    SchoolMembership school,
    ReportAvailabilityAccess proof, {
    required ReportCardChild child,
    required CancelToken cancel,
  }) => _checkReportAvailability(
    school,
    proof,
    child: child,
    cancel: cancel,
    allowHandoff: true,
  );

  Future<ReportAvailabilityHandoff> _checkReportAvailability(
    SchoolMembership school,
    ReportAvailabilityAccess proof, {
    ReportCardChild? child,
    required CancelToken cancel,
    bool allowHandoff = false,
  }) async {
    bool current() =>
        !_session.protectedReadsSuspended &&
        !cancel.isCancelled &&
        proof._scope == _reportScope(school) &&
        identical(proof._child, child) &&
        (child == null || child._scope == proof._scope);
    if (!current()) throw _forbidden;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }
    if (!current() || !_session.isCurrent(lease)) throw _signedOut;
    final root = '/api/v1/schools/${school.id}/my-report-card-availability';
    try {
      final response = await _dio.get<ResponseBody>(
        child == null ? root : '$root/children/${child._id}',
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
      if (!_isPrivateAvailabilityEnvelope(response.headers)) {
        // The availability bit itself is private, even without an open action.
        cancel.cancel();
        throw _invalid;
      }
      final body = response.data;
      if (body == null) throw _invalid;
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!current() || !_session.isCurrent(lease)) {
          if (!cancel.isCancelled) cancel.cancel();
          throw _signedOut;
        }
        if (chunk.length > _maxAvailabilityBytes - bytes.length) {
          // Detaching this downstream stream is not enough to stop Dio's
          // upstream pipe on early abandonment. This request owns its token.
          cancel.cancel();
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!current() || !_session.isCurrent(lease)) throw _signedOut;
      final parser = _AvailabilityJson(utf8.decode(bytes));
      if (!allowHandoff || child == null) {
        return (status: parser.parse(), exactSelection: null);
      }
      // Only a selection originally minted by the normal complete report list
      // can leave this check. Signal tuples are neither returned nor turned
      // into cursors. Opening still rereads that exact list and report.
      var matches = 0;
      ReportCardSelection? matched;
      final status = parser.parse(
        onRow: (year, term, version) {
          for (final row in proof._originalPage) {
            if (row._yearId == year &&
                row._termId == term &&
                row.version == version) {
              matches++;
              matched = row;
            }
          }
        },
      );
      return (status: status, exactSelection: matches == 1 ? matched : null);
    } on DioException catch (failure) {
      if (!current() || !_session.isCurrent(lease)) throw _signedOut;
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
      if (!current() || !_session.isCurrent(lease)) throw _signedOut;
      throw _unavailable;
    }
  }
}

bool _isPrivateAvailabilityEnvelope(Headers headers) {
  final entries = headers.map.entries;
  if (entries.any((header) => header.key.toLowerCase() == 'content-range')) {
    return false;
  }
  final media = entries
      .where((header) => header.key.toLowerCase() == 'content-type')
      .expand((header) => header.value)
      .toList();
  if (media.length != 1 || !_exactUtf8JsonMedia.hasMatch(media.single.trim())) {
    return false;
  }
  final cache = entries
      .where((header) => header.key.toLowerCase() == 'cache-control')
      .expand((header) => header.value)
      .expand((value) => value.split(','))
      .map((part) => part.trim().toLowerCase())
      .toList();
  const allowed = {
    'no-store',
    'private',
    'no-cache',
    'max-age=0',
    'must-revalidate',
  };
  return cache.contains('no-store') && cache.every(allowed.contains);
}

// The projection has one nonrecursive grammar: an array of at most twenty
// flat rows, with these exact keys once each. Decode individual string
// tokens, never a map, so escaped equivalents are also duplicate keys.
class _AvailabilityJson {
  _AvailabilityJson(this._text);
  final String _text;
  int _at = 0;

  ReportAvailability parse({
    void Function(String year, String term, int version)? onRow,
  }) {
    _require(0x5b); // [
    var count = 0;
    final seen = <(String, String)>{};
    if (!_take(0x5d)) {
      do {
        if (++count > 20) throw _invalid;
        final (year, term, version) = _row();
        if (!seen.add((year, term))) throw _invalid;
        onRow?.call(year, term, version);
      } while (_take(0x2c)); // ,
      _require(0x5d); // ]
    }
    _skipWhitespace();
    if (_at != _text.length) throw _invalid;
    // The returned indicator has no identifiers, count or version.
    return count == 0 ? ReportAvailability.none : ReportAvailability.recent;
  }

  (String, String, int) _row() {
    _require(0x7b); // {
    final keys = <String>{};
    String? year;
    String? term;
    int? version;
    for (var field = 0; field < 3; field++) {
      if (field != 0) _require(0x2c); // ,
      final key = _string(64);
      if (!keys.add(key)) throw _invalid;
      _require(0x3a); // :
      switch (key) {
        case 'yearId':
          year = _uuidValue();
        case 'termId':
          term = _uuidValue();
        case 'version':
          version = _version();
        default:
          throw _invalid;
      }
    }
    _require(0x7d); // }
    if (year == null || term == null || version == null) {
      throw _invalid;
    }
    return (year, term, version);
  }

  String _uuidValue() {
    final value = _string(256);
    if (value.length != 36 || _uuid.stringMatch(value) != value) {
      throw _invalid;
    }
    return value;
  }

  int _version() {
    _skipWhitespace();
    final start = _at;
    if (start >= _text.length || _text.codeUnitAt(start) == 0x30) {
      throw _invalid;
    }
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char < 0x30 || char > 0x39) break;
      if (++_at - start > 16) throw _invalid;
    }
    final num = int.tryParse(_text.substring(start, _at));
    if (num == null || num < 1 || num > 9007199254740991) throw _invalid;
    return num;
  }

  String _string(int maxLength) {
    _skipWhitespace();
    final start = _at;
    _require(0x22);
    while (_at < _text.length && _at - start < maxLength) {
      final char = _text.codeUnitAt(_at++);
      if (char == 0x22) {
        final result = jsonDecode(_text.substring(start, _at));
        if (result is! String) throw _invalid;
        return result;
      }
      if (char == 0x5c) {
        // Skip the escaped character while searching for the end quote;
        // strict JSON string decoding validates the complete escape later.
        _at++;
      }
    }
    throw _invalid;
  }

  bool _take(int token) {
    _skipWhitespace();
    if (_at == _text.length || _text.codeUnitAt(_at) != token) return false;
    _at++;
    return true;
  }

  void _require(int token) {
    if (!_take(token)) throw _invalid;
  }

  void _skipWhitespace() {
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}
