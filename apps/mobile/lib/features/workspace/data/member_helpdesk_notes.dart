part of 'school_directory.dart';

class HelpdeskNoteCursor {
  const HelpdeskNoteCursor._(this._scope, this._ticketId, this._ordinal);
  final _HelpdeskScope _scope;
  final String _ticketId;
  final int _ordinal;
}

enum HelpdeskNoteAuthor {
  member('You'),
  support('School support');

  const HelpdeskNoteAuthor(this.label);
  final String label;
}

class MemberHelpdeskNote {
  const MemberHelpdeskNote._(
    this._noteId,
    this.sequence,
    this.author,
    this.body,
    this.createdAt,
  );
  final String _noteId;
  final int sequence;
  final HelpdeskNoteAuthor author;
  final String body;
  final DateTime createdAt;

  static MemberHelpdeskNote _parse(Map<String, Object?> row) {
    final ordinal = row['sequence'];
    if (ordinal is! int || ordinal < 1 || ordinal > 1000) throw _invalid;
    final kind = switch (row['authorKind']) {
      'MEMBER' => HelpdeskNoteAuthor.member,
      'SUPPORT' => HelpdeskNoteAuthor.support,
      _ => throw _invalid,
    };
    return MemberHelpdeskNote._(
      _id(row),
      ordinal,
      kind,
      _helpdeskField(row, 'body', 2400, multiline: true),
      _directoryInstant(row, 'createdAt'),
    );
  }
}

class MemberHelpdeskNotesPage {
  const MemberHelpdeskNotesPage._(this.ticket, this.notes, this.next);
  final MemberHelpdeskTicket ticket;
  final List<MemberHelpdeskNote> notes;
  final HelpdeskNoteCursor? next;

  bool get canWrite => _acceptsHelpdeskNotes(ticket);
}

bool _acceptsHelpdeskNotes(MemberHelpdeskTicket ticket) =>
    ticket.state == MemberHelpdeskState.open ||
    ticket.state == MemberHelpdeskState.inProgress;

class ReviewedHelpdeskNote {
  const ReviewedHelpdeskNote._(this._ticket, this.body, this._operation);
  final MemberHelpdeskTicket _ticket;
  final String body;
  final String _operation;

  static ReviewedHelpdeskNote? review(
    MemberHelpdeskNotesPage page,
    String body,
  ) {
    final normalized = _helpdeskPlain(body, 2400, multiline: true);
    if (!page.canWrite || normalized == null) return null;
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return ReviewedHelpdeskNote._(
      page.ticket,
      normalized,
      '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}',
    );
  }
}

extension MemberHelpdeskNotesDirectory on SchoolDirectory {
  String _helpdeskNotesPath(
    SchoolMembership school,
    MemberHelpdeskTicket ticket,
  ) => '${_memberHelpdesk(school)}/tickets/${ticket._ticketId}/messages';

  Future<MemberHelpdeskNotesPage> memberHelpdeskNotes(
    SchoolMembership school,
    MemberHelpdeskAccess access,
    MemberHelpdeskTicket ticket, {
    HelpdeskNoteCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _helpdeskScope(school);
    if (access._scope != scope ||
        ticket._scope != scope ||
        (after != null &&
            (after._scope != scope || after._ticketId != ticket._ticketId))) {
      throw _forbidden;
    }
    final fresh = await memberHelpdeskTicket(
      school,
      access,
      ticket,
      cancel: cancel,
    );
    if (scope != _helpdeskScope(school)) throw _forbidden;
    final notes = await _get(
      _helpdeskNotesPath(school, fresh),
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._ordinal},
      cancel: cancel,
      parse: MemberHelpdeskNote._parse,
    );
    if (scope != _helpdeskScope(school)) throw _forbidden;
    if (notes.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._ordinal ?? 0;
    final ids = <String>{};
    for (final note in notes) {
      if (note.sequence != previous + 1 || !ids.add(note._noteId)) {
        throw _invalid;
      }
      previous = note.sequence;
    }
    return MemberHelpdeskNotesPage._(
      fresh,
      List.unmodifiable(notes),
      notes.length == SchoolDirectory.pageSize && previous < 1000
          ? HelpdeskNoteCursor._(scope, ticket._ticketId, previous)
          : null,
    );
  }

  Future<void> submitReviewedHelpdeskNote(
    SchoolMembership school,
    MemberHelpdeskAccess access,
    ReviewedHelpdeskNote note, {
    required CancelToken cancel,
  }) async {
    final scope = _helpdeskScope(school);
    const denied = HelpdeskWriteFailure(HelpdeskWriteIssue.denied);
    const signedOut = HelpdeskWriteFailure(HelpdeskWriteIssue.signedOut);
    const stale = HelpdeskWriteFailure(HelpdeskWriteIssue.stale);
    const notSent = HelpdeskWriteFailure(HelpdeskWriteIssue.notSent);
    const unknown = HelpdeskWriteFailure(HelpdeskWriteIssue.unconfirmed);
    if (access._scope != scope ||
        note._ticket._scope != scope ||
        !_acceptsHelpdeskNotes(note._ticket)) {
      throw denied;
    }
    final AccessLease lease;
    try {
      final current = await memberHelpdeskTicket(
        school,
        access,
        note._ticket,
        cancel: cancel,
      );
      if (!_acceptsHelpdeskNotes(current)) throw stale;
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (failure) {
      throw switch (failure.kind) {
        DirectoryFailureKind.forbidden => denied,
        DirectoryFailureKind.signInRequired => signedOut,
        _ => notSent,
      };
    } on HelpdeskWriteFailure {
      rethrow;
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _helpdeskScope(school);
    if (!current()) throw signedOut;
    try {
      final response = await _dio.post<Object?>(
        _helpdeskNotesPath(school, note._ticket),
        data: {'body': note.body, 'operationId': note._operation},
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          contentType: Headers.jsonContentType,
          validateStatus: (status) => status == 200 || status == 201,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      final wire = response.data;
      if (wire is! Map<String, Object?>) throw unknown;
      final receipt = MemberHelpdeskNote._parse(wire);
      if (receipt.author != HelpdeskNoteAuthor.member ||
          receipt.body != note.body) {
        throw unknown;
      }
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        400 || 409 => stale,
        401 => signedOut,
        403 || 404 => denied,
        _ => unknown,
      };
    } on HelpdeskWriteFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unknown;
    }
  }
}
