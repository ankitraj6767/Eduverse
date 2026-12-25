part of 'school_directory.dart';

// Withdraw only a known published title to its existing private DRAFT state.
// Neither archive nor any physical-copy, loan, borrower or reservation action.
enum LibraryTitleWithdrawalOutcome { notSent, uncertain, recorded, observed }

final _libraryWithdrawalFences = Expando<_ReportTemplateVersionFence>();

final class ReviewedLibraryTitleWithdrawal {
  ReviewedLibraryTitleWithdrawal._(this._directory, this._school, this._lease,
      this._lifetime, this._fence, this._claim, this._book);

  final SchoolDirectory _directory;
  SchoolMembership? _school;
  final AccessLease _lease;
  final CancelToken _lifetime;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  StaffCatalogBook? _book;
  void Function()? _unregister;
  CancelToken? _transport;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    if (_lifetime.isCancelled || !_directory._session.isCurrentBearer(_lease)) {
      forget();
    }
    return _book != null;
  }

  String? get title => _current ? _book!.title : null;
  String? get author => _current ? _book!.author : null;
  String? get isbn => _current ? _book!.isbn : null;
  int? get expectedRevision => _current ? _book!._revision : null;
  bool get mayCheck => _current && _attempted && !_busy && !_finished && !_contradiction;

  void forget() {
    _unregister?.call();
    _unregister = null;
    _transport?.cancel();
    _transport = null;
    _school = null;
    _book = null;
  }
}

extension ReviewedLibraryTitleWithdrawalDirectory on SchoolDirectory {
  _ReportTemplateVersionFence _withdrawLibraryFence() {
    var fence = _libraryWithdrawalFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ReportTemplateVersionFence(_session.generation);
      _libraryWithdrawalFences[this] = fence;
    }
    return fence;
  }

  bool canReviewLibraryTitleWithdrawal(SchoolMembership school, StaffCatalogBook selected) =>
      school.permissions.contains('library.manage') &&
      selected._scope == _staffCatalogScope(school) &&
      selected.state == StaffCatalogBookState.published &&
      selected._revision < _libraryTitleMaxRevision &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended;

  bool _withdrawLibraryCurrent(SchoolMembership school, ReviewedLibraryTitleWithdrawal review) =>
      identical(review._directory, this) && identical(review._school, school) &&
      review._current && canReviewLibraryTitleWithdrawal(school, review._book!) &&
      identical(review._fence, _withdrawLibraryFence());

  Future<T> _withdrawLibraryRun<T>(CancelToken caller, Future<T> Function(CancelToken) action) =>
      _withStaffFollowupTransport(caller, (request) => action(request).timeout(
        const Duration(seconds: 15), onTimeout: () {
          if (!request.isCancelled) request.cancel();
          throw _unavailable;
        },
      ));

  Future<ReviewedLibraryTitleWithdrawal> reviewLibraryTitleWithdrawal(
      SchoolMembership school, StaffCatalogBook selected, AccessLease selectionLease,
      {required CancelToken cancel}) async {
    if (cancel.isCancelled || !_session.isCurrentBearer(selectionLease) ||
        !canReviewLibraryTitleWithdrawal(school, selected)) {
      throw _forbidden;
    }
    final fence = _withdrawLibraryFence();
    final key = Object.hash(fence.salt, school.id, selected._id, selected._revision);
    if (!fence.available(key)) throw _forbidden;
    final point = await _withdrawLibraryRun(cancel, (request) async {
      final reader = _LibraryTitleWithdrawalReader(this, school, selected._scope, selectionLease, request);
      await reader.prove();
      final title = await reader.read(selected._id);
      await reader.prove();
      return title;
    });
    if (cancel.isCancelled || !_session.isCurrentBearer(selectionLease) ||
        !canReviewLibraryTitleWithdrawal(school, selected) || !point._sameRecord(selected) ||
        !identical(fence, _withdrawLibraryFence()) || !fence.available(key)) {
      throw _forbidden;
    }
    final review = ReviewedLibraryTitleWithdrawal._(this, school, selectionLease, cancel, fence, key, point);
    try {
      review._unregister = _session.registerAccessCleanup(selectionLease, review.forget);
      if (!canConfirmLibraryTitleWithdrawal(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  bool canConfirmLibraryTitleWithdrawal(SchoolMembership school, ReviewedLibraryTitleWithdrawal review) =>
      !review._attempted && !review._busy && !review._finished && !review._contradiction &&
      _withdrawLibraryCurrent(school, review) && review._fence.available(review._claim);

  Future<LibraryTitleWithdrawalOutcome> confirmLibraryTitleWithdrawal(
      SchoolMembership school, ReviewedLibraryTitleWithdrawal review,
      {required bool confirmed, required CancelToken cancel}) async {
    final book = review._book;
    if (!confirmed || book == null || cancel.isCancelled || !canConfirmLibraryTitleWithdrawal(school, review)) {
      return LibraryTitleWithdrawalOutcome.notSent;
    }
    review._busy = true;
    try {
      await _withdrawLibraryRun(cancel, (request) async {
        review._transport = request;
        final reader = _LibraryTitleWithdrawalReader(this, school, book._scope, review._lease, request);
        void current() {
          reader.current();
          if (!_withdrawLibraryCurrent(school, review) || !identical(book, review._book)) {
            throw _forbidden;
          }
        }
        await reader.prove();
        final prior = await reader.read(book._id);
        await reader.prove();
        current();
        if (!prior._sameRecord(book)) throw _forbidden;
        final receipt = await reader.read(book._id, revision: book._revision, beforeSend: () {
          current();
          if (review._attempted || !review._fence.claim(review._claim)) throw _forbidden;
          review._attempted = true;
        });
        current();
        if (!_matchesLibraryWithdrawal(book, receipt)) {
          review._contradiction = true;
          throw _invalid;
        }
        await _observeLibraryWithdrawal(reader, review, book);
        current();
      });
      if (cancel.isCancelled || !_withdrawLibraryCurrent(school, review) || review._contradiction) {
        return LibraryTitleWithdrawalOutcome.uncertain;
      }
      review._finished = true;
      return LibraryTitleWithdrawalOutcome.recorded;
    } catch (_) {
      return review._attempted ? LibraryTitleWithdrawalOutcome.uncertain : LibraryTitleWithdrawalOutcome.notSent;
    } finally {
      review._transport = null;
      review._busy = false;
    }
  }

  Future<void> _observeLibraryWithdrawal(_LibraryTitleWithdrawalReader reader,
      ReviewedLibraryTitleWithdrawal review, StaffCatalogBook before) async {
    if (review._contradiction || !_withdrawLibraryCurrent(reader.school, review)) throw _forbidden;
    await reader.prove();
    final point = await reader.read(before._id);
    await reader.prove();
    reader.current();
    if (!_withdrawLibraryCurrent(reader.school, review) || !identical(before, review._book)) {
      throw _forbidden;
    }
    if (!_matchesLibraryWithdrawal(before, point)) {
      // Any other state, metadata or revision cannot become proof after
      // a subsequent stale/regressing response. Exact unchanged state is
      // uncertainty, not proof that the operation was not recorded.
      if (!point._sameRecord(before)) {
        review._contradiction = true;
      }
      throw _invalid;
    }
  }

  Future<LibraryTitleWithdrawalOutcome> checkLibraryTitleWithdrawal(
      SchoolMembership school, ReviewedLibraryTitleWithdrawal review,
      {required CancelToken cancel}) async {
    final before = review._book;
    if (before == null || cancel.isCancelled || !review.mayCheck ||
        !_withdrawLibraryCurrent(school, review)) {
      return LibraryTitleWithdrawalOutcome.uncertain;
    }
    review._busy = true;
    try {
      await _withdrawLibraryRun(cancel, (request) async {
        review._transport = request;
        final reader = _LibraryTitleWithdrawalReader(this, school, before._scope, review._lease, request);
        await _observeLibraryWithdrawal(reader, review, before);
      });
      if (cancel.isCancelled || !_withdrawLibraryCurrent(school, review) || review._contradiction) {
        return LibraryTitleWithdrawalOutcome.uncertain;
      }
      review._finished = true;
      // Exact historical state observed, not evidence of which request
      // changed it. The one-attempt revision fence remains claimed.
      return LibraryTitleWithdrawalOutcome.observed;
    } catch (_) {
      return LibraryTitleWithdrawalOutcome.uncertain;
    } finally {
      review._transport = null;
      review._busy = false;
    }
  }
}

bool _matchesLibraryWithdrawal(StaffCatalogBook before, StaffCatalogBook after) =>
    before._scope == after._scope && before._id == after._id &&
    before.title == after.title && before.author == after.author && before.isbn == after.isbn &&
    before.state == StaffCatalogBookState.published && after.state == StaffCatalogBookState.draft &&
    after._revision == before._revision + 1;

final class _LibraryTitleWithdrawalReader {
  _LibraryTitleWithdrawalReader(this.directory, this.school, this.scope, this.lease, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _StaffCatalogScope scope;
  final AccessLease lease;
  final CancelToken request;

  void current() {
    directory._assertStaffCatalogScope(school, scope, request);
    if (!directory._session.isCurrentBearer(lease)) throw _signedOut;
    if (!school.permissions.contains('library.manage')) throw _forbidden;
    _comparisonId(school.id);
  }

  Future<void> prove() async {
    current();
    final members = await directory._readMemberships(cancel: request,
        retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
    current();
    final exact = members.where((member) => member.id == school.id);
    if (members.map((member) => _comparisonId(member.id)).toSet().length != members.length ||
        exact.length != 1 || exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName ||
        !exact.single.permissions.contains('library.manage')) {
      throw _forbidden;
    }
  }

  Future<StaffCatalogBook> read(String id, {int? revision, void Function()? beforeSend}) async {
    ResponseBody? remaining;
    try {
      current();
      final path = '${directory._staffBooksPath(school)}/${_comparisonId(id)}';
      if (revision != null) {
        if (beforeSend == null || revision < 0 || revision >= _libraryTitleMaxRevision) {
          throw _forbidden;
        }
        beforeSend();
      }
      final reply = await directory._dio.request<ResponseBody>(
        revision == null ? path : '$path/state',
        data: revision == null ? null : {'state': 'DRAFT', 'expectedRevision': revision},
        cancelToken: request,
        options: Options(
          method: revision == null ? 'GET' : 'PUT',
          responseType: ResponseType.stream,
          followRedirects: false,
          receiveDataWhenStatusError: false,
          validateStatus: (code) => code == 200,
          contentType: revision == null ? null : Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'},
        ),
      );
      remaining = reply.data;
      current();
      final body = remaining, envelope = _libraryTitleEnvelope(reply.headers);
      if (body == null || reply.statusCode != 200) throw _invalid;
      remaining = null;
      final raw = await readBoundedUtf8Body(body.stream, maxBytes: _libraryTitleWireLimit,
        ensureCurrent: current, abort: request.cancel);
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return _parseLibraryTitlePublication(raw, scope);
    } on DioException catch (error) {
      current();
      throw switch (error.response?.statusCode) {
        401 => _signedOut, 403 || 404 => _forbidden, _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        if (!request.isCancelled) request.cancel();
        unawaited(_discardLibraryWithdrawalBody(body));
      }
    }
  }
}

Future<void> _discardLibraryWithdrawalBody(ResponseBody body) async {
  try {
    await body.stream.listen((_) {}).cancel();
  } catch (_) {
    // The private response was rejected and the request already aborted.
  }
}
