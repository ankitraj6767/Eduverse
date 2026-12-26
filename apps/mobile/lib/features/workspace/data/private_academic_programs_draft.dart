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

_PrivateProgramsContent _readProgramsContent(_StaffCategoryWire wire, {List<String>? kinds}) {
  final content = wire._object(
    2,
    (key) => switch (key) {
      'title' => wire._string(),
      'blocks' => _readProgramsBlocks(wire, kinds: kinds),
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

List<PrivateAcademicProgramBlock> _readProgramsBlocks(_StaffCategoryWire wire, {List<String>? kinds}) {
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
    kinds?.add(kind);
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

extension PrivateProgramsPublicationGrant on SchoolMembership {
  bool get canReviewPrivateProgramsPublication => permissions.contains('website.pages.publish');
}

final class PrivateProgramsPublication {
  const PrivateProgramsPublication._(this._scope, this.publicationRevision, this.publishedDraftRevision,
      this.draftRevision, this.draft, this._kinds, this.canPublish, this.canWithdraw);
  final _ProgramsDraftScope _scope;
  final int publicationRevision;
  final int? publishedDraftRevision, draftRevision;
  final PrivateAcademicProgramsDraft? draft;
  final List<String> _kinds;
  final bool canPublish, canWithdraw;
}

Object _nullableProgramsValue(_StaffCategoryWire wire, Object Function() read) {
  wire._space();
  if (!wire._wire.startsWith('null', wire._at)) return read();
  wire._at += 4;
  return _programsNoDraft;
}
int? _optionalProgramsRevision(Object? raw) {
  if (identical(raw, _programsNoDraft)) return null;
  if (raw is! int || raw < 1) throw _invalid;
  return raw;
}
PrivateProgramsPublication _readProgramsPublication(String raw, _ProgramsDraftScope scope) {
  final wire = _StaffCategoryWire(raw), kinds = <String>[];
  final row = wire._object(6, (key) => switch (key) {
    'publicationRevision' => wire._revision(),
    'publishedDraftRevision' || 'draftRevision' => _nullableProgramsValue(wire, wire._revision),
    'draft' => _nullableProgramsValue(wire, () => _readProgramsContent(wire, kinds: kinds)),
    'canPublish' || 'canWithdraw' => wire._boolean(),
    _ => throw _invalid,
  });
  wire._end();
  final revision = row['publicationRevision']! as int;
  final published = _optionalProgramsRevision(row['publishedDraftRevision']);
  final draftRevision = _optionalProgramsRevision(row['draftRevision']);
  final content = row['draft'];
  final canPublish = row['canPublish']! as bool, canWithdraw = row['canWithdraw']! as bool;
  if ((revision == 0 && published != null) ||
      (published != null && (draftRevision == null || published > draftRevision)) ||
      (draftRevision == null) != identical(content, _programsNoDraft) ||
      canWithdraw != (published != null) ||
      (canPublish && (draftRevision == null || draftRevision == published))) {
    throw _invalid;
  }
  final draft = content is _PrivateProgramsContent && draftRevision != null
      ? PrivateAcademicProgramsDraft._(draftRevision, content.title, content.blocks) : null;
  if (draftRevision != null && draft == null) throw _invalid;
  return PrivateProgramsPublication._(scope, revision, published, draftRevision, draft,
      List.unmodifiable(kinds), canPublish, canWithdraw);
}
bool _samePublicationDraft(PrivateProgramsPublication a, PrivateProgramsPublication b) {
  if (a.draftRevision != b.draftRevision) return false;
  final first = a.draft, second = b.draft;
  if (first == null || second == null) return first == second;
  if (first.title != second.title || first.blocks.length != second.blocks.length ||
      a._kinds.length != b._kinds.length) {
    return false;
  }
  for (var i = 0; i < first.blocks.length; i++) {
    final left = first.blocks[i], right = second.blocks[i];
    if (a._kinds[i] != b._kinds[i] || left.heading != right.heading || left.body != right.body ||
        left.items.length != right.items.length) {
      return false;
    }
    for (var j = 0; j < left.items.length; j++) {
      if (left.items[j] != right.items[j]) return false;
    }
  }
  return true;
}

enum ProgramsPublicationOutcome { notSent, uncertain, recorded, observed }
final class ReviewedProgramsPublication {
  ReviewedProgramsPublication._(this._basis, this.publish, this.draftRevision, this._epoch);
  PrivateProgramsPublication? _basis;
  final bool publish;
  final int draftRevision;
  final Object _epoch;
  bool _used = false;
  Object? _owner;
  void forget() { _basis = null; }
}

final class _ProgramsPublicationActions {
  _ProgramsPublicationActions(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(SchoolMembership school) => Object.hash(salt, school.id);
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object prior) {
    if (!identical(epochs[key], prior) || pending.containsKey(key)) return null;
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object owner) {
    if (identical(pending[key], owner)) pending.remove(key);
  }
}
final _programsPublicationActions = Expando<_ProgramsPublicationActions>();

extension PrivateProgramsPublicationDirectory on SchoolDirectory {
  _ProgramsPublicationActions _programActions() {
    var actions = _programsPublicationActions[this];
    if (actions == null || actions.generation != _session.generation) {
      actions = _ProgramsPublicationActions(_session.generation);
      _programsPublicationActions[this] = actions;
    }
    return actions;
  }
  void _requireProgramPublisher(SchoolMembership school, _ProgramsDraftScope scope, CancelToken cancel) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReviewPrivateProgramsPublication || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || scope != _programsDraftScope(school)) {
      throw _forbidden;
    }
  }
  Future<void> _proveProgramPublisher(SchoolMembership school, _ProgramsDraftScope scope, CancelToken cancel) async {
    _requireProgramPublisher(school, scope, cancel);
    final rows = await _readMemberships(cancel: cancel, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    _requireProgramPublisher(school, scope, cancel);
    final exact = rows.where((row) => row.id == school.id);
    if (exact.length != 1 || !exact.single.canReviewPrivateProgramsPublication) throw _forbidden;
  }
  String _programPublicationPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/website/pages/academic-programs/publication';
  Future<PrivateProgramsPublication> _readPublisherReview(
      SchoolMembership school, _ProgramsDraftScope scope, CancelToken cancel) async {
    await _proveProgramPublisher(school, scope, cancel);
    final result = await _read<PrivateProgramsPublication>(_programPublicationPath(school),
      cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 32 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _readProgramsPublication(raw, scope);
      });
    await _proveProgramPublisher(school, scope, cancel);
    return result;
  }
  Future<PrivateProgramsPublication> readPrivateProgramsPublication(SchoolMembership school,
      {required CancelToken cancel}) => _readPublisherReview(school, _programsDraftScope(school), cancel);

  bool canPrepareProgramsPublication(SchoolMembership school, PrivateProgramsPublication basis, {required bool publish}) {
    if (!school.canReviewPrivateProgramsPublication || basis._scope != _programsDraftScope(school) ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended ||
        basis.publicationRevision >= 9007199254740991 ||
        !(publish ? basis.canPublish : basis.canWithdraw)) {
      return false;
    }
    final fence = _programActions();
    return !fence.pending.containsKey(fence.key(school));
  }
  bool _samePublicationBasis(PrivateProgramsPublication a, PrivateProgramsPublication b) =>
      a._scope == b._scope && a.publicationRevision == b.publicationRevision &&
      a.publishedDraftRevision == b.publishedDraftRevision &&
      a.canPublish == b.canPublish && a.canWithdraw == b.canWithdraw && _samePublicationDraft(a, b);
  Future<ReviewedProgramsPublication> prepareProgramsPublication(SchoolMembership school,
      PrivateProgramsPublication basis, {required bool publish, required CancelToken cancel}) async {
    if (!canPrepareProgramsPublication(school, basis, publish: publish)) throw _forbidden;
    final fence = _programActions(), key = fence.key(school), epoch = fence.epoch(key);
    final target = publish ? basis.draftRevision : basis.publishedDraftRevision;
    if (epoch == null || target == null) throw _forbidden;
    final current = await _readPublisherReview(school, basis._scope, cancel);
    if (!_samePublicationBasis(basis, current) || !identical(fence.epoch(key), epoch) || fence.pending.containsKey(key)) {
      throw _forbidden;
    }
    return ReviewedProgramsPublication._(current, publish, target, epoch);
  }
  bool _matchesProgramsPointer(PrivateProgramsPublication basis, ReviewedProgramsPublication review,
      PrivateProgramsPublication current) {
    final before = basis.draftRevision ?? 0, after = current.draftRevision ?? 0;
    return current._scope == basis._scope &&
        current.publicationRevision == basis.publicationRevision + 1 &&
        current.publishedDraftRevision == (review.publish ? review.draftRevision : null) &&
        (after > before || (after == before && _samePublicationDraft(basis, current)));
  }
  Future<ProgramsPublicationOutcome> confirmProgramsPublication(SchoolMembership school,
      ReviewedProgramsPublication review, {required CancelToken cancel}) async {
    final basis = review._basis;
    if (basis == null || review._used) return ProgramsPublicationOutcome.notSent;
    var sent = false;
    try {
      if (!canPrepareProgramsPublication(school, basis, publish: review.publish)) return ProgramsPublicationOutcome.notSent;
      final fence = _programActions(), key = fence.key(school);
      return await _withStaffFollowupTransport(cancel, (request) async {
        if (!_samePublicationBasis(basis, await _readPublisherReview(school, basis._scope, request))) {
          return ProgramsPublicationOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _requireProgramPublisher(school, basis._scope, request);
          _requireProgramPublisher(school, basis._scope, cancel);
          if (!_session.isCurrent(lease) || !identical(review._basis, basis)) throw _signedOut;
        }
        live();
        if (review._used) return ProgramsPublicationOutcome.notSent;
        final owner = fence.claim(key, review._epoch);
        if (owner == null) return ProgramsPublicationOutcome.notSent;
        review._owner = owner;
        review._used = true;
        sent = true;
        final action = review.publish ? 'publish' : 'withdraw';
        final response = await _dio.put<ResponseBody>('${_programPublicationPath(school)}/$action',
          data: {'expectedPublicationRevision': basis.publicationRevision, 'expectedDraftRevision': review.draftRevision},
          cancelToken: request, options: Options(followRedirects: false, responseType: ResponseType.stream,
            receiveDataWhenStatusError: false, validateStatus: (status) => status == 200,
            contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        live();
        final body = response.data;
        if (response.statusCode != 200 || body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 1024, ensureCurrent: live, abort: request.cancel);
        final length = response.headers.value('content-length');
        if (length != null && response.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        final wire = _StaffCategoryWire(raw), receipt = wire._object(2, (key) => switch (key) {
          'publicationRevision' => wire._revision(),
          'publishedDraftRevision' => _nullableProgramsValue(wire, wire._revision),
          _ => throw _invalid,
        });
        wire._end();
        if (receipt['publicationRevision'] != basis.publicationRevision + 1 ||
            _optionalProgramsRevision(receipt['publishedDraftRevision']) != (review.publish ? review.draftRevision : null) ||
            !_matchesProgramsPointer(basis, review, await _readPublisherReview(school, basis._scope, request))) {
          throw _invalid;
        }
        live();
        fence.finish(key, owner);
        return ProgramsPublicationOutcome.recorded;
      });
    } catch (_) {
      return sent ? ProgramsPublicationOutcome.uncertain : ProgramsPublicationOutcome.notSent;
    }
  }
  Future<ProgramsPublicationOutcome> checkProgramsPublication(SchoolMembership school,
      ReviewedProgramsPublication review, {required CancelToken cancel}) async {
    final basis = review._basis, owner = review._owner;
    if (basis == null || owner == null) return ProgramsPublicationOutcome.uncertain;
    try {
      final current = await _readPublisherReview(school, basis._scope, cancel);
      if (!identical(review._basis, basis) || !_matchesProgramsPointer(basis, review, current)) {
        return ProgramsPublicationOutcome.uncertain;
      }
      final fence = _programActions();
      fence.finish(fence.key(school), owner);
      return ProgramsPublicationOutcome.observed;
    } catch (_) {
      return ProgramsPublicationOutcome.uncertain;
    }
  }
}

typedef ProgramsAuthorDocument = ({
  String? title, int revision, List<String> kinds, List<PrivateAcademicProgramBlock> blocks,
});

ProgramsAuthorDocument _authorProgramDocument(String raw) {
  final wire = _StaffCategoryWire(raw), kinds = <String>[];
  final row = wire._object(2, (key) => switch (key) {
    'revision' => wire._revision(),
    'draft' => _nullableProgramsValue(wire, () => _readProgramsContent(wire, kinds: kinds)),
    _ => throw _invalid,
  });
  wire._end();
  final revision = row['revision']! as int, draft = row['draft'];
  if (revision == 0 && identical(draft, _programsNoDraft)) {
    return (title: null, revision: 0, kinds: const <String>[], blocks: const <PrivateAcademicProgramBlock>[]);
  }
  if (revision < 1 || draft is! _PrivateProgramsContent) {
    throw _invalid;
  }
  return _checkedAuthorProgramContent(draft, revision, kinds);
}

ProgramsAuthorDocument _checkedAuthorProgramContent(_PrivateProgramsContent draft, int revision, List<String> kinds) {
  _authorProgramText(draft.title, 100);
  for (final block in draft.blocks) {
    _authorProgramText(block.heading, 100);
    if (block.body case final body?) {
      _authorProgramText(body, 480);
    }
    for (final item in block.items) {
      _authorProgramText(item.title, 100);
      _authorProgramText(item.summary, 250);
    }
  }
  return (title: draft.title, revision: revision, kinds: List.unmodifiable(kinds), blocks: draft.blocks);
}

Map<String, Object> _authorProgramBody(ProgramsAuthorDocument doc) => {
  'title': doc.title!,
  'blocks': [
    for (var i = 0; i < doc.blocks.length; i++) {
      'kind': doc.kinds[i], 'heading': doc.blocks[i].heading,
      if (doc.blocks[i].body case final body?) 'body': body else
        'items': [for (final item in doc.blocks[i].items) {'title': item.title, 'summary': item.summary}],
    },
  ],
};

String _authorProgramIdentity(ProgramsAuthorDocument doc) =>
    doc.title == null ? '' : jsonEncode(_authorProgramBody(doc));

final _authorProgramDegree = RegExp(
  r"""(^|[\p{Zs}(\["'‘“])(?:(?:B|M)\.(?:Tech|Sc|Com|Ed)|Ph\.D)\.?(?=$|[\p{Zs})\]"'’”,;!])""",
  unicode: true,
);
final _authorProgramDomain = RegExp(
  r'[\p{L}\p{M}\p{N}-]+[.\u3002\uff0e\uff61](?:xn--[a-z0-9-]+|[\p{L}][\p{L}\p{M}]{1,23})',
  unicode: true, caseSensitive: false,
);
final _authorProgramDegreeLike = RegExp(
  r'(?:B|M)\.(?:Tech|Sc|Com|Ed)|Ph\.D', caseSensitive: false,
);
String _authorProgramText(String raw, int bound) {
  final text = _programDraftText(raw, bound);
  final nonDegrees = text.replaceAllMapped(_authorProgramDegree, (m) => '${m[1]} ');
  if (text.trim() != text || text.contains('//') ||
      _authorProgramDomain.hasMatch(nonDegrees) || _authorProgramDegreeLike.hasMatch(nonDegrees)) {
    throw _invalid;
  }
  return text;
}

List<String> _authorProgramFields(ProgramsAuthorDocument doc) => [
  doc.title ?? '',
  if (doc.revision == 0) ...['', '', ''] else
    for (final block in doc.blocks) ...[
      block.heading,
      if (block.body case final body?) body else
        for (final item in block.items) ...[item.title, item.summary],
    ],
];

ProgramsAuthorDocument _prepareAuthorPrograms(ProgramsAuthorDocument before, List<String> input) {
  if (before.revision >= 9007199254740991 || input.length != _authorProgramFields(before).length) {
    throw _invalid;
  }
  var i = 0;
  final title = input[i++];
  final kinds = before.revision == 0 ? const ['PROGRAMS'] : before.kinds;
  final blocks = <PrivateAcademicProgramBlock>[];
  if (before.revision == 0) {
    blocks.add((heading: input[i++], body: null,
      items: List.unmodifiable([(title: input[i++],
        summary: input[i++])])));
  } else {
    for (final original in before.blocks) {
      final heading = input[i++];
      if (original.body != null) {
        blocks.add((heading: heading, body: input[i++], items: const []));
      } else {
        final entries = <PrivateAcademicProgramEntry>[];
        for (var j = 0; j < original.items.length; j++) {
          final label = input[i++];
          entries.add((title: label, summary: input[i++]));
        }
        blocks.add((heading: heading, body: null, items: List.unmodifiable(entries)));
      }
    }
  }
  final ProgramsAuthorDocument doc = (title: title, revision: before.revision + 1, kinds: kinds, blocks: List<PrivateAcademicProgramBlock>.unmodifiable(blocks));
  if (utf8.encode(jsonEncode({'expectedRevision': before.revision, ..._authorProgramBody(doc)})).length > 24 * 1024) {
    throw _invalid;
  }
  return doc;
}

ProgramsAuthorDocument _canonicalProgramsPreview(String raw, ProgramsAuthorDocument basis, ProgramsAuthorDocument submitted) {
  final wire = _StaffCategoryWire(raw), kinds = <String>[];
  final row = wire._object(2, (key) => switch (key) {
    'expectedRevision' => wire._revision(),
    'proposal' => _readProgramsContent(wire, kinds: kinds),
    _ => throw _invalid,
  });
  wire._end();
  final draft = row['proposal'];
  if (row['expectedRevision'] != basis.revision || draft is! _PrivateProgramsContent ||
      kinds.length != submitted.kinds.length) {
    throw _invalid;
  }
  for (var i = 0; i < kinds.length; i++) {
    if (kinds[i] != submitted.kinds[i] ||
        (draft.blocks[i].body == null) != (submitted.blocks[i].body == null) ||
        draft.blocks[i].items.length != submitted.blocks[i].items.length) {
      throw _invalid;
    }
  }
  final result = _checkedAuthorProgramContent(draft, basis.revision + 1, kinds);
  if (_authorProgramIdentity(result) == _authorProgramIdentity(basis) ||
      utf8.encode(jsonEncode({'expectedRevision': basis.revision, ..._authorProgramBody(result)})).length > 24 * 1024) {
    throw _invalid;
  }
  return result;
}

bool _sameAuthorBasis(ProgramsAuthorDocument before, ProgramsAuthorDocument fresh) =>
    fresh.revision == before.revision && _authorProgramIdentity(fresh) == _authorProgramIdentity(before);

enum ProgramsAuthorOutcome { notSent, uncertain, recorded }
final _programAuthorAttempts = Expando<_MemberInviteAttempts>();

final class ReviewedProgramsAuthor {
  ReviewedProgramsAuthor._(this._directory, this._school, this._lease, this._life);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AccessLease? _lease;
  CancelToken? _life, _active;
  void Function()? _unregister, _detach;
  ProgramsAuthorDocument? _before, _proposed;
  bool _used = false, _sent = false;
  bool get mayHaveSent => _sent;
  bool get current {
    final lease = _lease;
    if (lease == null || _life == null || _life!.isCancelled ||
        !_directory._session.isCurrentBearer(lease)) {
      forget();
    }
    return _lease != null && _school != null;
  }
  ProgramsAuthorDocument? get before => current ? _before : null;
  ProgramsAuthorDocument? get proposed => current ? _proposed : null;
  List<String> get fields => before == null ? const [] : List.unmodifiable(_authorProgramFields(_before!));
  Future<bool> review(List<String> fields, {required CancelToken cancel}) async {
    final basis = before;
    if (basis == null || _used || _active != null || cancel.isCancelled) {
      return false;
    }
    _proposed = null;
    late final ProgramsAuthorDocument submitted;
    try {
      submitted = _prepareAuthorPrograms(basis, fields);
    } catch (_) {
      return false;
    }
    late final String raw;
    try {
      raw = await _directory._runProgramsAuthor(this, cancel, (reader) async {
        if (!_sameAuthorBasis(basis, await reader.prove())) {
          throw _forbidden;
        }
        final response = await reader.read('${reader.path}/preview',
            body: {'expectedRevision': basis.revision, ..._authorProgramBody(submitted)},
            bound: 48 * 1024, preview: true);
        if (!_sameAuthorBasis(basis, await reader.prove())) {
          throw _forbidden;
        }
        reader.current();
        return response;
      });
    } catch (_) {
      forget();
      return false;
    }
    try {
      if (!current || cancel.isCancelled || _before == null || !_sameAuthorBasis(basis, _before!)) {
        return false;
      }
      _proposed = _canonicalProgramsPreview(raw, basis, submitted);
      return true;
    } catch (_) {
      _proposed = null;
      return false;
    }
  }
  void discard() {
    if (current && !_used && _active == null) {
      _proposed = null;
    }
  }
  void forget() {
    _school = null;
    _lease = null;
    _life = null;
    _before = null;
    _proposed = null;
    _active?.cancel();
    _active = null;
    _unregister?.call();
    _unregister = null;
    _detach?.call();
    _detach = null;
  }
}

extension ReviewedProgramsAuthorDirectory on SchoolDirectory {
  _MemberInviteAttempts _programAuthorFence() {
    var fence = _programAuthorAttempts[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _MemberInviteAttempts(_session.generation);
      _programAuthorAttempts[this] = fence;
    }
    return fence;
  }
  Future<ReviewedProgramsAuthor> openProgramsAuthor(SchoolMembership school, AccessLease lease,
      {required CancelToken lifetime}) async {
    if (!school.canReadPrivateAcademicProgramsDraft || lifetime.isCancelled || !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
    final owner = ReviewedProgramsAuthor._(this, school, lease, lifetime);
    try {
      owner._unregister = _session.registerAccessCleanup(lease, owner.forget);
      void Function()? forward = owner.forget;
      owner._detach = () => forward = null;
      unawaited(lifetime.whenCancel.then((_) => forward?.call()));
      final doc = await _runProgramsAuthor(owner, lifetime, (reader) => reader.prove());
      if (!owner.current) {
        throw _forbidden;
      }
      owner._before = doc;
      return owner;
    } catch (_) {
      owner.forget();
      throw _unavailable;
    }
  }

  Future<ProgramsAuthorOutcome> confirmProgramsAuthor(SchoolMembership school, ReviewedProgramsAuthor owner,
      {required bool confirmed, required CancelToken cancel}) async {
    if (!confirmed || cancel.isCancelled || !owner.current || !identical(owner._directory, this) ||
        !identical(owner._school, school) || owner._used || owner._active != null ||
        owner._before == null || owner._proposed == null) {
      return ProgramsAuthorOutcome.notSent;
    }
    final before = owner._before!, proposed = owner._proposed!;
    final fence = _programAuthorFence();
    final key = Object.hash(fence.salt, school.id, before.revision);
    owner._used = true;
    if (fence.claims.contains(key)) {
      owner._sent = true;
      owner.forget();
      return ProgramsAuthorOutcome.uncertain;
    }
    try {
      await _runProgramsAuthor(owner, cancel, (reader) async {
        final fresh = await reader.prove();
        if (fresh.revision != before.revision || _authorProgramIdentity(fresh) != _authorProgramIdentity(before)) {
          throw _forbidden;
        }
        final receipt = _StaffCategoryWire(await reader.read(reader.path,
          body: {'expectedRevision': before.revision, ..._authorProgramBody(proposed)}, bound: 256,
          beforeSend: () {
            if (fence.claims.contains(key)) {
              owner._sent = true;
              throw _forbidden;
            }
            if (fence.claims.length >= 2048 || !fence.claims.add(key)) {
              throw _forbidden;
            }
            owner._sent = true;
          }));
        final row = receipt._object(1, (name) => name == 'revision' ? receipt._revision() : throw _invalid);
        receipt._end();
        if (row['revision'] != proposed.revision) {
          throw _invalid;
        }
        final observed = await reader.prove();
        if (observed.revision != proposed.revision || _authorProgramIdentity(observed) != _authorProgramIdentity(proposed)) {
          throw _invalid;
        }
        reader.current();
      });
      if (cancel.isCancelled || !owner.current) {
        throw _forbidden;
      }
      owner.forget();
      return ProgramsAuthorOutcome.recorded;
    } catch (_) {
      final sent = owner._sent;
      owner.forget();
      return sent ? ProgramsAuthorOutcome.uncertain : ProgramsAuthorOutcome.notSent;
    }
  }

  Future<T> _runProgramsAuthor<T>(ReviewedProgramsAuthor owner, CancelToken caller,
      Future<T> Function(_ProgramsAuthorReader) task) async {
    final school = owner._school, lease = owner._lease;
    if (school == null || lease == null || caller.isCancelled || !owner.current || owner._active != null) {
      throw _forbidden;
    }
    final request = CancelToken();
    owner._active = request;
    void Function()? forward = request.cancel;
    unawaited(caller.whenCancel.then((_) => forward?.call()));
    try {
      return await Future.any<T>([
        task(_ProgramsAuthorReader(this, school, lease, owner, caller, request)).timeout(
          const Duration(seconds: 30), onTimeout: () { request.cancel(); throw _unavailable; }),
        request.whenCancel.then<T>((_) => throw _unavailable),
      ]);
    } finally {
      forward = null;
      if (identical(owner._active, request)) {
        owner._active = null;
      }
    }
  }
}

final class _ProgramsAuthorReader {
  _ProgramsAuthorReader(this.directory, this.school, this.lease, this.owner, this.caller, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AccessLease lease;
  final ReviewedProgramsAuthor owner;
  final CancelToken caller, request;
  String get path => '/api/v1/schools/${school.id}/website/pages/academic-programs/draft';
  void current() {
    if (caller.isCancelled || request.isCancelled || !owner.current ||
        !directory._session.isCurrentBearer(lease) || !school.canReadPrivateAcademicProgramsDraft) {
      throw _forbidden;
    }
  }

  Future<ProgramsAuthorDocument> prove() async {
    await member();
    // This exact endpoint also checks current website module authority natively.
    final doc = _authorProgramDocument(await read(path, bound: 48 * 1024));
    await member();
    current();
    return doc;
  }

  Future<void> member() async {
    final wire = _StaffCategoryWire(await read('/api/v1/me/schools', bound: 1024 * 1024));
    final rows = <SchoolMembership>[];
    wire._require(0x5b);
    if (!wire._take(0x5d)) {
      do {
        if (rows.length >= 400) {
          throw _invalid;
        }
        final fields = wire._object(4, (name) => switch (name) {
          'id' || 'slug' || 'displayName' => wire._string(),
          'permissions' => (() {
            final values = <String>{};
            wire._require(0x5b);
            if (!wire._take(0x5d)) {
              do {
                if (values.length >= 512 || !values.add(wire._string())) {
                  throw _invalid;
                }
              } while (wire._take(0x2c));
              wire._require(0x5d);
            }
            return values.toList();
          })(),
          _ => throw _invalid,
        });
        rows.add(SchoolMembership.fromJson(fields));
      } while (wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    final exact = rows.where((row) => row.id == school.id);
    if (rows.map((row) => _comparisonId(row.id)).toSet().length != rows.length ||
        exact.length != 1 || exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName || !exact.single.canReadPrivateAcademicProgramsDraft) {
      throw _forbidden;
    }
    current();
  }

  Future<String> read(String endpoint, {Map<String, Object>? body, void Function()? beforeSend,
      required int bound, bool preview = false}) async {
    ResponseBody? remaining;
    try {
      current();
      if (preview) {
        if (endpoint != '$path/preview' || body == null || beforeSend != null) {
          throw _invalid;
        }
      } else if (body != null) {
        if (endpoint != path || beforeSend == null) {
          throw _invalid;
        }
        beforeSend();
      }
      final reply = await directory._dio.request<ResponseBody>(endpoint, data: body, cancelToken: request,
        options: Options(method: preview ? 'POST' : body == null ? 'GET' : 'PUT', responseType: ResponseType.stream,
          followRedirects: false, receiveDataWhenStatusError: false, validateStatus: (status) => status == 200,
          contentType: body == null ? null : Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
      remaining = reply.data;
      current();
      final received = remaining, envelope = _classCreationEnvelope(reply.headers, bound);
      if (received == null || reply.statusCode != 200) {
        throw _invalid;
      }
      remaining = null;
      final raw = await readBoundedUtf8Body(received.stream, maxBytes: bound,
        ensureCurrent: current, abort: request.cancel, cancellation: request.whenCancel);
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return raw;
    } finally {
      if (remaining case final body?) {
        if (!request.isCancelled) {
          request.cancel();
        }
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}
