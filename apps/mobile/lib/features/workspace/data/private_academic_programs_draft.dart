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
