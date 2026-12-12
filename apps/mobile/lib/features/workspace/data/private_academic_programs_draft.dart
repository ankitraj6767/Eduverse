part of 'school_directory.dart';

extension PrivateAcademicProgramsDraftGrant on SchoolMembership {
  bool get canReadPrivateAcademicProgramsDraft =>
      permissions.contains('website.pages.draft');
}

typedef _ProgramsDraftScope = (SchoolDirectory, SchoolMembership, int, int);
typedef PrivateAcademicProgramEntry = ({String title, String summary});
typedef PrivateAcademicProgramBlock = ({
  String heading,
  String? body,
  List<PrivateAcademicProgramEntry> items,
});

final class PrivateAcademicProgramsDraft {
  const PrivateAcademicProgramsDraft._(this.revision, this.title, this.blocks);
  final int revision;
  final String? title;
  final List<PrivateAcademicProgramBlock> blocks;
}

final _programDraftControls = RegExp(
  r'[<>@\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]',
  unicode: true,
);
final _programDraftUri = RegExp(
  r'(?:javascript|data|mailto|tel|sms|https?):|\bwww[.\u3002\uff0e\uff61]',
  caseSensitive: false,
);

String _programDraftText(Object? value, int length) {
  if (value is! String ||
      value.length > 2 * length ||
      value.trim().isEmpty ||
      value.runes.length > length ||
      _programDraftControls.hasMatch(value) ||
      _programDraftUri.hasMatch(value)) {
    throw _invalid;
  }
  return value;
}

_PrivateProgramsContent _readProgramsContent(_StaffCategoryWire wire) {
  final content = wire._object(
    2,
    (key) => switch (key) {
      'title' => wire._string(),
      'blocks' => _readProgramsBlocks(wire),
      _ => throw _invalid,
    },
  );
  return (
    title: _programDraftText(content['title'], 100),
    blocks: content['blocks'] as List<PrivateAcademicProgramBlock>,
  );
}

typedef _PrivateProgramsContent = ({
  String title,
  List<PrivateAcademicProgramBlock> blocks,
});

List<PrivateAcademicProgramBlock> _readProgramsBlocks(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final blocks = <PrivateAcademicProgramBlock>[];
  final seen = <String>{};
  do {
    if (blocks.length >= 3) throw _invalid;
    final fields = wire._object(
      3,
      (key) => switch (key) {
        'kind' || 'heading' || 'body' => wire._string(),
        'items' => _readProgramsEntries(wire),
        _ => throw _invalid,
      },
    );
    final kind = fields['kind'];
    if (kind is! String || !seen.add(kind)) throw _invalid;
    final heading = _programDraftText(fields['heading'], 100);
    if (kind == 'PROGRAMS' &&
        fields['items'] is List<PrivateAcademicProgramEntry>) {
      blocks.add((
        heading: heading,
        body: null,
        items: fields['items']! as List<PrivateAcademicProgramEntry>,
      ));
    } else if (kind == 'OVERVIEW' || kind == 'LEARNING_APPROACH') {
      blocks.add((
        heading: heading,
        body: _programDraftText(fields['body'], 480),
        items: const [],
      ));
    } else {
      throw _invalid;
    }
  } while (wire._take(0x2c));
  wire._require(0x5d);
  if (!seen.contains('PROGRAMS')) throw _invalid;
  return List.unmodifiable(blocks);
}

List<PrivateAcademicProgramEntry> _readProgramsEntries(
  _StaffCategoryWire wire,
) {
  wire._require(0x5b);
  final items = <PrivateAcademicProgramEntry>[];
  final titles = <String>{};
  do {
    if (items.length >= 6) throw _invalid;
    final fields = wire._object(
      2,
      (key) => switch (key) {
        'title' || 'summary' => wire._string(),
        _ => throw _invalid,
      },
    );
    final title = _programDraftText(fields['title'], 100);
    if (!titles.add(title.toLowerCase())) throw _invalid;
    items.add((
      title: title,
      summary: _programDraftText(fields['summary'], 250),
    ));
  } while (wire._take(0x2c));
  wire._require(0x5d);
  return List.unmodifiable(items);
}

const _programsNoDraft = Object();

PrivateAcademicProgramsDraft _readPrivateProgramsWorkspace(String raw) {
  final wire = _StaffCategoryWire(raw);
  final model = wire._object(2, (key) {
    if (key == 'revision') return wire._revision();
    if (key != 'draft') throw _invalid;
    wire._space();
    if (wire._wire.startsWith('null', wire._at)) {
      wire._at += 4;
      return _programsNoDraft;
    }
    return _readProgramsContent(wire);
  });
  wire._end();
  final revision = model['revision']! as int;
  final value = model['draft'];
  if (identical(value, _programsNoDraft) && revision == 0) {
    return const PrivateAcademicProgramsDraft._(0, null, []);
  }
  if (value is! _PrivateProgramsContent || revision == 0) throw _invalid;
  return PrivateAcademicProgramsDraft._(revision, value.title, value.blocks);
}

extension PrivateAcademicProgramsDraftDirectory on SchoolDirectory {
  _ProgramsDraftScope _programsDraftScope(SchoolMembership school) =>
      (this, school, _session.generation, _session.protectedReadEpoch);

  Future<PrivateAcademicProgramsDraft> readPrivateAcademicProgramsDraft(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async {
    final scope = _programsDraftScope(school);
    void ensureCurrent() {
      if (cancel.isCancelled) throw _unavailable;
      if (!school.canReadPrivateAcademicProgramsDraft ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          scope != _programsDraftScope(school)) {
        throw _forbidden;
      }
    }

    Future<void> reprove() async {
      ensureCurrent();
      final memberships = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      ensureCurrent();
      final target = memberships.where((row) => row.id == school.id);
      if (target.length != 1 ||
          !target.single.canReadPrivateAcademicProgramsDraft) {
        throw _forbidden;
      }
    }

    await reprove();
    final result = await _read(
      '/api/v1/schools/${school.id}/website/pages/academic-programs/draft',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 32 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _readPrivateProgramsWorkspace(raw);
      },
    );
    await reprove();
    return result;
  }
}
