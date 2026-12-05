part of 'school_directory.dart';

extension StaffCanteenPublicationGrant on SchoolMembership {
  bool get canPublishStaffCanteen =>
      canReadStaffCanteen && permissions.contains('canteen.menus.publish');
}

final class StaffCanteenPublishReview {
  const StaffCanteenPublishReview._(this._category, this._draft);

  final StaffCanteenCategory _category;
  final StaffCanteenMenu _draft;

  DateTime get servingOn => _draft.servingOn;
  String get startsAt => _draft.startsAt;
  String get endsAt => _draft.endsAt;
  String get timezone => _draft.timezone;
  List<String> get foods => List.unmodifiable(_draft._foods);
}

enum StaffCanteenPublicationStatus { draftRecorded, publicationRecorded }

enum StaffCanteenPublicationIssue { unavailable, stale, attempted, unconfirmed }

final class StaffCanteenPublicationFailure implements Exception {
  const StaffCanteenPublicationFailure(this.issue);
  final StaffCanteenPublicationIssue issue;
}

const _mealPublishUnavailable = StaffCanteenPublicationFailure(
  StaffCanteenPublicationIssue.unavailable,
);
const _mealPublishStale = StaffCanteenPublicationFailure(
  StaffCanteenPublicationIssue.stale,
);
const _mealPublishAttempted = StaffCanteenPublicationFailure(
  StaffCanteenPublicationIssue.attempted,
);
const _mealPublishUnconfirmed = StaffCanteenPublicationFailure(
  StaffCanteenPublicationIssue.unconfirmed,
);

typedef _MealPublishKey = (String, String, String, int, int);
final _mealPublishAttempts = Expando<Set<_MealPublishKey>>();

extension StaffCanteenPublicationDirectory on SchoolDirectory {
  void _assertMealPublishScope(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu draft,
    CancelToken cancel,
  ) {
    if (!school.canPublishStaffCanteen || draft._scope.$2.id != school.id) {
      throw _forbidden;
    }
    _assertStaffMealScope(school, draft._scope, cancel);
    if (category._scope != draft._scope ||
        category._id != draft._category ||
        draft.state != StaffCanteenMenuState.draft ||
        draft._revision >= 9007199254740991) {
      throw _mealPublishUnavailable;
    }
  }

  Future<Object?> _mealPublishRead(String path, CancelToken cancel) => _read(
    path,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireJsonMediaType: true,
    rawJsonByteLimit: 8 * 1024,
    parse: (body) {
      if (body is! String) throw _invalid;
      try {
        return jsonDecode(body);
      } on FormatException {
        throw _invalid;
      }
    },
  );

  Future<void> _proveMealPublish(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu draft,
    CancelToken cancel,
  ) async {
    void check() => _assertMealPublishScope(school, category, draft, cancel);
    check();
    final members = await _readMemberships(
      cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true,
    );
    check();
    final selected = members.where((entry) => entry.id == school.id).toList();
    if (selected.length != 1 ||
        selected.single.displayName != school.displayName ||
        !selected.single.canPublishStaffCanteen) {
      throw _forbidden;
    }
    final caps = _staffMealObject(
      await _mealPublishRead('${_staffMealPath(school)}/capabilities', cancel),
      const {'canRead', 'canConfigureCategories', 'canDraft', 'canPublish',
        'schoolToday', 'timezone', 'guidance'},
    );
    check();
    if (caps['canRead'] is! bool || caps['canPublish'] is! bool ||
        caps['canConfigureCategories'] is! bool || caps['canDraft'] is! bool) {
      throw _invalid;
    }
    _date(caps, 'schoolToday');
    _staffMealTimezone(caps);
    _canteenLine(caps['guidance'], 240);
    if (caps['canRead'] != true || caps['canPublish'] != true) throw _forbidden;
  }

  String _mealPublishPath(SchoolMembership school, StaffCanteenMenu draft) =>
      '${_staffMealPath(school)}/categories/${draft._category}/menus/${draft._id}';

  _MealPublishKey _mealPublishKey(SchoolMembership school, StaffCanteenMenu draft) =>
      (school.id, draft._category, draft._id, draft._revision, _session.generation);

  Future<StaffCanteenMenu> _exactMealPublishRead(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu draft,
    CancelToken cancel,
  ) async {
    _assertMealPublishScope(school, category, draft, cancel);
    final current = _staffMealMenu(
      await _mealPublishRead(_mealPublishPath(school, draft), cancel),
      draft._scope, draft._category,
    );
    _assertMealPublishScope(school, category, draft, cancel);
    if (current._id != draft._id) throw _invalid;
    return current;
  }

  Future<StaffCanteenPublishReview> reviewStaffCanteenPublication(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu selected, {
    required CancelToken cancel,
  }) async {
    await _proveMealPublish(school, category, selected, cancel);
    if (_mealPublishAttempts[this]?.contains(_mealPublishKey(school, selected)) ?? false) {
      throw _mealPublishAttempted;
    }
    final before = await _exactMealPublishRead(school, category, selected, cancel);
    if (!before._sameSnapshot(selected)) throw _mealPublishStale;
    final actions = _staffMealObject(
      await _mealPublishRead('${_mealPublishPath(school, selected)}/actions', cancel),
      const {'canEdit', 'canPublish', 'canAbandon', 'canWithdraw'},
    );
    if (actions.values.any((value) => value is! bool)) throw _invalid;
    if (actions['canPublish'] != true) throw _mealPublishUnavailable;
    // The native action projection does not carry a revision. Sandwich it
    // between two exact snapshots and leave final authorization to native CAS.
    final after = await _exactMealPublishRead(school, category, selected, cancel);
    if (!after._sameSnapshot(before)) throw _mealPublishStale;
    await _proveMealPublish(school, category, selected, cancel);
    if (_mealPublishAttempts[this]?.contains(_mealPublishKey(school, selected)) ?? false) {
      throw _mealPublishAttempted;
    }
    return StaffCanteenPublishReview._(category, after);
  }

  Future<void> publishReviewedStaffCanteenDraft(
    SchoolMembership school,
    StaffCanteenPublishReview review, {
    required CancelToken cancel,
  }) async {
    final draft = review._draft, category = review._category;
    await reviewStaffCanteenPublication(school, category, draft, cancel: cancel);
    final lease = await _session.access();

    void current() {
      _assertMealPublishScope(school, category, draft, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    current();
    final key = _mealPublishKey(school, draft);
    final attempts = _mealPublishAttempts[this] ??= <_MealPublishKey>{};
    // No await between checking, reserving and invoking the only PUT.
    // Session generation is part of the key; new mounts/epochs do not resend.
    if (!attempts.add(key)) throw _mealPublishAttempted;
    try {
      final reply = await _dio.put<ResponseBody>(
        '${_mealPublishPath(school, draft)}/state',
        data: {'state': 'PUBLISHED', 'expectedRevision': draft._revision},
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          receiveDataWhenStatusError: false,
          responseType: ResponseType.stream,
          validateStatus: (code) => code == 200,
          contentType: Headers.jsonContentType,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': Headers.jsonContentType,
            'Cache-Control': 'no-store',
          },
        ),
      );
      current();
      final stream = reply.data?.stream;
      if (!_wholeMealPublicationReceipt(reply) || stream == null) {
        await stream?.listen((_) {}).cancel();
        throw _invalid;
      }
      final receipt = _staffMealObject(
        jsonDecode(await readBoundedUtf8Body(
          stream, maxBytes: 768, ensureCurrent: current,
          abort: () {
            if (!cancel.isCancelled) cancel.cancel();
          },
        )),
        const {'id', 'state', 'revision'},
      );
      if (_id(receipt) != draft._id || receipt['state'] != 'PUBLISHED' ||
          _staffMealRevision(receipt) != draft._revision + 1) {
        throw _invalid;
      }
      current();
      final observed = await checkReviewedStaffCanteenPublication(
        school, review, cancel: cancel,
      );
      current();
      if (observed != StaffCanteenPublicationStatus.publicationRecorded) {
        throw _mealPublishUnconfirmed;
      }
    } catch (_) {
      // A rejected, lost, malformed, or canceled reply never re-arms a
      // reserved revision. The immutable exact recovery path below only reads.
      throw _mealPublishUnconfirmed;
    }
  }

  Future<StaffCanteenPublicationStatus> checkReviewedStaffCanteenPublication(
    SchoolMembership school,
    StaffCanteenPublishReview review, {
    required CancelToken cancel,
  }) async {
    final draft = review._draft, category = review._category;
    await _proveMealPublish(school, category, draft, cancel);
    final current = await _exactMealPublishRead(school, category, draft, cancel);
    await _proveMealPublish(school, category, draft, cancel);
    if (current._sameSnapshot(draft)) return StaffCanteenPublicationStatus.draftRecorded;
    // V72 allows publication to snapshot the category’s *current* label.
    if (current.state != StaffCanteenMenuState.published ||
        current._revision != draft._revision + 1 ||
        current.servingOn != draft.servingOn ||
        current.startsAt != draft.startsAt || current.endsAt != draft.endsAt ||
        current.timezone != draft.timezone || current._foods.length != draft._foods.length ||
        !Iterable<int>.generate(draft._foods.length).every(
          (i) => current._foods[i] == draft._foods[i],
        )) {
      throw _mealPublishUnavailable;
    }
    return StaffCanteenPublicationStatus.publicationRecorded;
  }
}

bool _wholeMealPublicationReceipt(Response<Object?> response) {
  if (response.statusCode != 200 ||
      response.headers.map.keys.any((key) => key.toLowerCase() == 'content-range')) {
    return false;
  }
  List<String> values(String key) => response.headers.map.entries
      .where((header) => header.key.toLowerCase() == key)
      .expand((header) => header.value).toList(growable: false);
  const cacheDirectives = {'no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate'};
  final cache = values('cache-control').expand((line) => line.split(','))
      .map((part) => part.trim().toLowerCase());
  final media = values('content-type');
  return media.length == 1 &&
      media.single.split(';').first.trim().toLowerCase() == Headers.jsonContentType &&
      cache.contains('no-store') && cache.every(cacheDirectives.contains);
}
