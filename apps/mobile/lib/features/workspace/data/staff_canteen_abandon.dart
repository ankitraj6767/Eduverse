part of 'school_directory.dart';

extension StaffCanteenAbandonGrant on SchoolMembership {
  bool get canAbandonStaffCanteenDraft =>
      canReadStaffCanteen && permissions.contains('canteen.menus.manage');
}

final class StaffCanteenAbandonReview {
  const StaffCanteenAbandonReview._(this._category, this._draft);
  final StaffCanteenCategory _category;
  final StaffCanteenMenu _draft;

  DateTime get servingOn => _draft.servingOn;
  String get startsAt => _draft.startsAt;
  String get endsAt => _draft.endsAt;
  String get timezone => _draft.timezone;
  List<String> get foods => _draft._foods;
}

enum StaffCanteenAbandonStatus { draftRecorded, abandonedDraft }

enum StaffCanteenAbandonIssue { stale, attempted, unconfirmed }

final class StaffCanteenAbandonFailure implements Exception {
  const StaffCanteenAbandonFailure(this.issue);
  final StaffCanteenAbandonIssue issue;
}

const _mealAbandonStale = StaffCanteenAbandonFailure(
  StaffCanteenAbandonIssue.stale,
);
const _mealAbandonAttempted = StaffCanteenAbandonFailure(
  StaffCanteenAbandonIssue.attempted,
);
const _mealAbandonUnconfirmed = StaffCanteenAbandonFailure(
  StaffCanteenAbandonIssue.unconfirmed,
);

extension StaffCanteenAbandonDirectory on SchoolDirectory {
  void _assertMealAbandon(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu draft,
    CancelToken cancel,
  ) {
    if (!school.canAbandonStaffCanteenDraft) throw _forbidden;
    _assertStaffMealScope(school, draft._scope, cancel);
    if (category._scope != draft._scope ||
        category._id != draft._category ||
        draft.state != StaffCanteenMenuState.draft ||
        draft._revision >= 9007199254740991) {
      throw _mealAbandonStale;
    }
  }

  Future<void> _proveMealAbandon(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu draft,
    CancelToken cancel,
  ) async {
    void current() => _assertMealAbandon(school, category, draft, cancel);
    current();
    final members = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    current();
    final member = members.where((row) => row.id == school.id).firstOrNull;
    if (member == null ||
        member.displayName != school.displayName ||
        !member.canAbandonStaffCanteenDraft) {
      throw _forbidden;
    }
    final caps = await _privateStaffCanteenObject(
      '${_staffMealPath(school)}/capabilities',
      cancel,
      (wire) => wire._object(
        7,
        (name) => switch (name) {
          'canRead' ||
          'canConfigureCategories' ||
          'canDraft' ||
          'canPublish' => wire._boolean(),
          'schoolToday' || 'timezone' || 'guidance' => wire._string(),
          _ => throw _invalid,
        },
      ),
    );
    current();
    _date(caps, 'schoolToday');
    _staffMealTimezone(caps);
    _canteenLine(caps['guidance'], 240);
    if (caps['canRead'] != true || caps['canDraft'] != true) throw _forbidden;
  }

  Future<StaffCanteenMenu> _currentMealAbandonMenu(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu draft,
    CancelToken cancel,
  ) async {
    _assertMealAbandon(school, category, draft, cancel);
    final row = await _privateStaffCanteenObject(
      _mealPublishPath(school, draft),
      cancel,
      (wire) => wire._object(
        9,
        (name) => switch (name) {
          'id' ||
          'categoryLabel' ||
          'servingOn' ||
          'startsAt' ||
          'endsAt' ||
          'timezone' ||
          'state' => wire._string(),
          'revision' => wire._revision(),
          'foods' => _abandonWireFoods(wire),
          _ => throw _invalid,
        },
      ),
    );
    _assertMealAbandon(school, category, draft, cancel);
    final exact = _staffMealMenu(row, draft._scope, draft._category);
    if (exact._id != draft._id) throw _invalid;
    return exact;
  }

  Future<StaffCanteenAbandonReview> reviewStaffCanteenAbandon(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu selected, {
    required CancelToken cancel,
  }) async {
    await _proveMealAbandon(school, category, selected, cancel);
    void notAttempted() {
      if (_mealPublishAttempts[this]?.contains(
            _mealPublishKey(school, selected),
          ) ??
          false) {
        throw _mealAbandonAttempted;
      }
    }

    notAttempted();
    final before = await _currentMealAbandonMenu(
      school,
      category,
      selected,
      cancel,
    );
    if (!before._sameSnapshot(selected)) throw _mealAbandonStale;
    final actions = await _privateStaffCanteenObject(
      '${_mealPublishPath(school, selected)}/actions',
      cancel,
      (wire) => wire._object(
        4,
        (name) => switch (name) {
          'canEdit' ||
          'canPublish' ||
          'canAbandon' ||
          'canWithdraw' => wire._boolean(),
          _ => throw _invalid,
        },
      ),
    );
    if (actions['canAbandon'] != true || actions['canWithdraw'] != false) {
      throw _forbidden;
    }
    final after = await _currentMealAbandonMenu(
      school,
      category,
      selected,
      cancel,
    );
    if (!after._sameSnapshot(before)) throw _mealAbandonStale;
    await _proveMealAbandon(school, category, after, cancel);
    notAttempted();
    return StaffCanteenAbandonReview._(category, after);
  }

  Future<void> abandonReviewedStaffCanteenDraft(
    SchoolMembership school,
    StaffCanteenAbandonReview review, {
    required CancelToken cancel,
  }) async {
    final category = review._category;
    final draft = review._draft;
    await reviewStaffCanteenAbandon(school, category, draft, cancel: cancel);
    final lease = await _session.access();

    void current() {
      _assertMealAbandon(school, category, draft, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    current();
    final key = _mealPublishKey(school, draft);
    // Both terminal decisions act on the same draft revision. Do not offer
    // publication as an alternative write while abandonment may have landed.
    final decisions = _mealPublishAttempts[this] ??= <_MealPublishKey>{};
    if (!decisions.add(key)) throw _mealAbandonAttempted;
    try {
      final response = await _dio.put<ResponseBody>(
        '${_mealPublishPath(school, draft)}/state',
        data: {'state': 'WITHDRAWN', 'expectedRevision': draft._revision},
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
      final stream = response.data?.stream;
      final media = response.headers.map.entries
          .where((field) => field.key.toLowerCase() == 'content-type')
          .expand((field) => field.value)
          .toList(growable: false);
      if (!_wholeMealPublicationReceipt(response) ||
          media.length != 1 ||
          !_exactUtf8JsonMedia.hasMatch(media.single.trim()) ||
          stream == null) {
        await stream?.listen((_) {}).cancel();
        throw _invalid;
      }
      final wire = _StaffCategoryWire(
        await readBoundedUtf8Body(
          stream,
          maxBytes: 768,
          ensureCurrent: current,
          abort: () {
            if (!cancel.isCancelled) cancel.cancel();
          },
        ),
      );
      final receipt = wire._object(
        3,
        (name) => switch (name) {
          'id' || 'state' => wire._string(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        },
      );
      wire._end();
      if (_id(receipt) != draft._id ||
          receipt['state'] != 'WITHDRAWN' ||
          _staffMealRevision(receipt) != draft._revision + 1) {
        throw _invalid;
      }
      if (await checkReviewedStaffCanteenAbandon(
            school,
            review,
            cancel: cancel,
          ) !=
          StaffCanteenAbandonStatus.abandonedDraft) {
        throw _invalid;
      }
      current();
    } catch (_) {
      // Once the request was attempted, only a deliberate exact GET is safe.
      throw _mealAbandonUnconfirmed;
    }
  }

  Future<StaffCanteenAbandonStatus> checkReviewedStaffCanteenAbandon(
    SchoolMembership school,
    StaffCanteenAbandonReview review, {
    required CancelToken cancel,
  }) async {
    final category = review._category;
    final draft = review._draft;
    await _proveMealAbandon(school, category, draft, cancel);
    final observed = await _currentMealAbandonMenu(
      school,
      category,
      draft,
      cancel,
    );
    if (observed._sameSnapshot(draft)) {
      await _proveMealAbandon(school, category, draft, cancel);
      return StaffCanteenAbandonStatus.draftRecorded;
    }
    if (observed.state != StaffCanteenMenuState.withdrawn ||
        observed._revision != draft._revision + 1 ||
        observed.servingOn != draft.servingOn ||
        observed.startsAt != draft.startsAt ||
        observed.endsAt != draft.endsAt ||
        observed.categoryLabel != draft.categoryLabel ||
        observed.timezone != draft.timezone ||
        observed._foods.length != draft._foods.length ||
        !Iterable<int>.generate(
          draft._foods.length,
        ).every((i) => observed._foods[i] == draft._foods[i])) {
      throw _mealAbandonUnconfirmed;
    }
    final disposition = await staffCanteenArchivedDisposition(
      school,
      category,
      observed,
      cancel: cancel,
    );
    await _proveMealAbandon(school, category, draft, cancel);
    if (disposition != StaffCanteenArchivedDisposition.abandonedDraft) {
      throw _mealAbandonUnconfirmed;
    }
    // This is a current recorded disposition, not proof of who caused it.
    return StaffCanteenAbandonStatus.abandonedDraft;
  }
}

List<String> _abandonWireFoods(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final foods = <String>[];
  if (wire._take(0x5d)) return foods;
  do {
    if (foods.length == 12) throw _invalid;
    foods.add(wire._string());
  } while (wire._take(0x2c));
  wire._require(0x5d);
  return foods;
}
