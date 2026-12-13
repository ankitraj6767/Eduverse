part of 'school_directory.dart';

final _issuedInvoiceReferencePattern = RegExp(
  r'^ *([Ff][Ee][Ee]-[0-9A-Fa-f]{32}) *$',
);

String? normalizeIssuedInvoiceReference(String input) {
  if (input.length > 40) return null;
  final match = _issuedInvoiceReferencePattern.firstMatch(input);
  if (match == null || match.end != input.length) return null;
  return match[1]!.toUpperCase();
}

// PostgreSQL issued_at is stored at microsecond precision. Dart's general
// date parser can silently truncate finer digits, which cannot prove a match.
final _finerIssuedInvoiceInstant = RegExp(r'\.[0-9]{6}[0-9]*[1-9][0-9]*');

DateTime _issuedInvoiceStoredInstant(Map<String, Object?> invoice) {
  final stamp = _field(invoice, 'issuedAt', 48);
  if (_finerIssuedInvoiceInstant.hasMatch(stamp)) throw _invalid;
  return _directoryInstant(invoice, 'issuedAt');
}

extension IssuedInvoiceReferenceDirectory on SchoolDirectory {
  /// The existing POST is a read-only exact lookup; the reference stays in its
  /// body. No invoice is opened; its exact identity stays in an opaque handle.
  Future<IssuedInvoiceReferenceMatch> readIssuedInvoiceReference(
    SchoolMembership school,
    String reference, {
    required CancelToken cancel,
  }) async {
    final normalized = normalizeIssuedInvoiceReference(reference);
    if (normalized == null) throw _invalid;
    final scope = _invoiceEvidenceScope(school);
    return _withStaffFollowupTransport(cancel, (request) async {
      void requireCurrent() {
        if (request.isCancelled) throw _unavailable;
        if (_session.phase != SessionPhase.signedIn ||
            _session.protectedReadsSuspended ||
            scope != _invoiceEvidenceScope(school) ||
            !school.canLookupIssuedInvoiceReference) {
          throw _forbidden;
        }
      }

      Future<void> proveMembership() async {
        requireCurrent();
        final rows = await _readMemberships(
          cancel: request,
          retryUnauthorized: false,
          requireCompleteResponse: true,
          exactPrivateJson: true,
        );
        requireCurrent();
        final exact = rows.where((row) => row.id == school.id);
        if (exact.length != 1 ||
            !exact.single.canLookupIssuedInvoiceReference) {
          throw _forbidden;
        }
      }

      await proveMembership();
      final AccessLease lease;
      try {
        lease = await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      } catch (_) {
        throw _unavailable;
      }

      void verifyLease() {
        requireCurrent();
        if (!_session.isCurrent(lease)) throw _signedOut;
      }

      final DateTime time;
      final String invoice;
      try {
        verifyLease();
        final response = await _dio.post<ResponseBody>(
          '/api/v1/schools/${school.id}/fee-invoices/issued/reference-lookup',
          data: {'reference': normalized},
          cancelToken: request,
          options: Options(
            contentType: Headers.jsonContentType,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            followRedirects: false,
            validateStatus: (code) => code == 200,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        verifyLease();
        final body = response.data;
        if (response.statusCode != 200 ||
            body == null ||
            !_staffFollowupPrivateReceipt(response.headers)) {
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1024,
          ensureCurrent: verifyLease,
          abort: request.cancel,
        );
        final wire = _StaffCategoryWire(raw);
        final fields = wire._object(
          3,
          (name) => switch (name) {
            'id' || 'planId' || 'issuedAt' => wire._string(),
            _ => throw _invalid,
          },
        );
        wire._end();
        invoice = _id(fields);
        _id(fields, 'planId');
        time = _issuedInvoiceStoredInstant(fields).toUtc();
      } on DioException catch (error) {
        verifyLease();
        throw switch (error.response?.statusCode) {
          401 => _signedOut,
          403 => _forbidden,
          // The missed exact read must not distinguish draft, absent or foreign.
          _ => _unavailable,
        };
      } on FormatException {
        throw _invalid;
      }
      verifyLease();
      await proveMembership();
      verifyLease();
      return IssuedInvoiceReferenceMatch._(scope, invoice, time);
    });
  }
}
