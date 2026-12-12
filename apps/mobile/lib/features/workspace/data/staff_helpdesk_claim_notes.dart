part of 'school_directory.dart';

const _claimedNotePageSize = 20;
const _claimedNoteMaxSequence = 1000;

final class StaffClaimNoteCursor {
  const StaffClaimNoteCursor._(this._target, this._sequence);
  final StaffHelpdeskResolutionTarget _target;
  final int _sequence;
}

typedef StaffClaimNotesPage = ({
  List<MemberHelpdeskNote> notes,
  StaffClaimNoteCursor? next,
});

extension StaffClaimNotesDirectory on SchoolDirectory {
  Future<StaffClaimNotesPage> readClaimedStaffHelpdeskNotes(
    SchoolMembership school,
    StaffHelpdeskResolutionTarget target, {
    StaffClaimNoteCursor? after,
    required CancelToken cancel,
  }) async {
    final item = target._item;
    final scope = item._scope;
    _requireStaffClaimScope(school, scope, cancel, manage: true);
    if (after != null && !identical(after._target, target)) {
      throw _forbidden;
    }

    Future<void> requireCurrentAssignment() async {
      final current = await _readStaffClaimItem(school, item, cancel);
      if (!current._sameTicket(item) ||
          current._state != 'IN_PROGRESS' ||
          !current._assignedToMe ||
          current.revision != item.revision) {
        throw _forbidden;
      }
    }

    await requireCurrentAssignment();
    final prior = after?._sequence ?? 0;
    final notes = await _read(
      '${_staffClaimPath(school, item)}/messages',
      query: {'limit': _claimedNotePageSize + 1, 'after': prior},
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 320 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _parseExactClaimNotes(raw, prior);
      },
    );
    await requireCurrentAssignment();
    _requireStaffClaimScope(school, scope, cancel, manage: true);
    final visible = List<MemberHelpdeskNote>.unmodifiable(
      notes.take(_claimedNotePageSize),
    );
    return (
      notes: visible,
      next: notes.length > _claimedNotePageSize
          ? StaffClaimNoteCursor._(target, visible.last.sequence)
          : null,
    );
  }
}

List<MemberHelpdeskNote> _parseExactClaimNotes(String raw, int prior) {
  final wire = _StaffCategoryWire(raw);
  final rows = <MemberHelpdeskNote>[];
  final ids = <String>{};
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (rows.length >= _claimedNotePageSize + 1) throw _invalid;
      final fields = wire._object(
        5,
        (name) => switch (name) {
          'id' || 'authorKind' || 'body' || 'createdAt' => wire._string(),
          'sequence' => wire._revision(),
          _ => throw _invalid,
        },
      );
      final row = MemberHelpdeskNote._parse(fields);
      if (row.sequence != prior + rows.length + 1 ||
          row.sequence > _claimedNoteMaxSequence ||
          !ids.add(row._noteId)) {
        throw _invalid;
      }
      rows.add(row);
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  return rows;
}
