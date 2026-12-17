part of 'school_directory.dart';

typedef _CanteenScope = (
  Object authority,
  String school,
  int generation,
  int epoch,
);

final _canteenControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);
final _canteenClock = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$');
final _canteenNonMenuClaim = RegExp(
  r"[<>₹$€£]|\b(?:(?:allergen|peanut|nuts?|gluten|dairy|lactose|sugar|soy|egg|fat)[\s-]*free|allerg(?:y|ies|ens?)|safe\s+for|diabet(?:ic|es)|heart[ -]healthy)\b",
  caseSensitive: false,
  unicode: true,
);

String _canteenLine(Object? value, int bound, {bool name = false}) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.length > bound ||
      _canteenControls.hasMatch(value) ||
      (name && _canteenNonMenuClaim.hasMatch(value))) {
    throw _invalid;
  }
  return value;
}

class MemberCanteenWindow {
  const MemberCanteenWindow._(this._scope, this.schoolToday, this.disclaimer);

  final _CanteenScope _scope;
  final DateTime schoolToday;
  final String disclaimer;

  String get schoolTodayInput => _schoolDatePath(schoolToday);
  DateTime get earliest => schoolToday.subtract(const Duration(days: 30));
  DateTime get latest => schoolToday.add(const Duration(days: 90));

  bool _allows(DateTime from, DateTime to) =>
      !from.isBefore(earliest) &&
      !to.isAfter(latest) &&
      !to.isBefore(from) &&
      to.difference(from).inDays <= 30;
}

class CanteenDates {
  const CanteenDates._(this._window, this.from, this.to);

  final MemberCanteenWindow _window;
  final DateTime from;
  final DateTime to;
  String get disclaimer => _window.disclaimer;

  static CanteenDates? review(
    MemberCanteenWindow window,
    String fromText,
    String toText,
  ) {
    try {
      final from = _date({'input': fromText.trim()}, 'input');
      final to = _date({'input': toText.trim()}, 'input');
      return window._allows(from, to) ? CanteenDates._(window, from, to) : null;
    } on DirectoryFailure {
      return null;
    }
  }

  /// Adjacent nonoverlapping menu windows retain the same number of school
  /// dates; all values are civil-date UTC carriers, not device-local instants.
  CanteenDates? adjacent({required bool next}) {
    final length = to.difference(from).inDays + 1;
    final shift = Duration(days: next ? length : -length);
    final before = from.add(shift), after = to.add(shift);
    return _window._allows(before, after)
        ? CanteenDates._(_window, before, after)
        : null;
  }

  bool _sameQuery(CanteenDates other) =>
      _window._scope == other._window._scope &&
      _window.schoolToday == other._window.schoolToday &&
      _window.disclaimer == other._window.disclaimer &&
      from == other.from &&
      to == other.to;
}

class PublishedCanteenMenu {
  const PublishedCanteenMenu._(
    this._dates,
    this._menuId,
    this.category,
    this.servingOn,
    this.opens,
    this.closes,
    this.servingTimezone,
    this.foods,
  );

  final CanteenDates _dates;
  final String _menuId;
  final String category;
  final DateTime servingOn;
  // These are original school wall-clock strings, not device-local instants.
  final String opens;
  final String closes;
  final String servingTimezone;
  final List<String> foods;

  static PublishedCanteenMenu _parse(
    CanteenDates dates,
    Map<String, Object?> row,
  ) {
    if (row.length != 8) throw _invalid;
    final day = _date(row, 'servingOn');
    final opens = _field(row, 'startsAt', 5);
    final closes = _field(row, 'endsAt', 5);
    final zone = _field(row, 'timezone', 64);
    final names = row['foods'];
    if (day.isBefore(dates.from) ||
        day.isAfter(dates.to) ||
        _canteenClock.stringMatch(opens) != opens ||
        _canteenClock.stringMatch(closes) != closes ||
        closes.compareTo(opens) <= 0 ||
        _transportZoneLabel.stringMatch(zone) != zone ||
        names is! List ||
        names.isEmpty ||
        names.length > 12 ||
        row['disclaimer'] != dates.disclaimer) {
      throw _invalid;
    }
    final foods = names
        .map((name) => _canteenLine(name, 80, name: true))
        .toList();
    if (foods.map((name) => name.toLowerCase()).toSet().length !=
        foods.length) {
      throw _invalid;
    }
    return PublishedCanteenMenu._(
      dates,
      _id(row),
      _canteenLine(row['categoryLabel'], 100, name: true),
      day,
      opens,
      closes,
      zone,
      List.unmodifiable(foods),
    );
  }

  bool _sameSnapshot(PublishedCanteenMenu previous) =>
      _menuId == previous._menuId &&
      category == previous.category &&
      servingOn == previous.servingOn &&
      opens == previous.opens &&
      closes == previous.closes &&
      servingTimezone == previous.servingTimezone &&
      foods.length == previous.foods.length &&
      Iterable<int>.generate(
        foods.length,
      ).every((i) => foods[i] == previous.foods[i]);
}

class CanteenMenuCursor {
  const CanteenMenuCursor._(this._dates, this._last);
  final CanteenDates _dates;
  final String _last;
}

class CanteenMenusPage {
  const CanteenMenusPage._(this.menus, this.next);
  final List<PublishedCanteenMenu> menus;
  final CanteenMenuCursor? next;
}

extension MemberCanteenDirectory on SchoolDirectory {
  _CanteenScope _canteenScope(SchoolMembership school) => (
    _canteenAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _canteenPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-canteen';

  Future<MemberCanteenWindow> canteenWindow(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _canteenScope(school);
    final window = await _getObject(
      '${_canteenPath(school)}/capabilities',
      cancel: cancel,
      parse: (row) {
        final enabled = row['enabled'];
        final notice = _canteenLine(row['disclaimer'], 240);
        if (row.length != 3 ||
            enabled is! bool ||
            !row.containsKey('schoolToday') ||
            (!enabled && row['schoolToday'] != null)) {
          throw _invalid;
        }
        if (!enabled) throw _forbidden;
        return MemberCanteenWindow._(scope, _date(row, 'schoolToday'), notice);
      },
    );
    if (scope != _canteenScope(school)) throw _forbidden;
    return window;
  }

  Future<void> _proveCanteenDates(
    SchoolMembership school,
    CanteenDates dates,
    CancelToken? cancel,
  ) async {
    final window = dates._window;
    if (window._scope != _canteenScope(school)) throw _forbidden;
    final fresh = await canteenWindow(school, cancel: cancel);
    if (fresh._scope != window._scope) throw _forbidden;
    if (fresh.schoolToday != window.schoolToday ||
        fresh.disclaimer != window.disclaimer ||
        !fresh._allows(dates.from, dates.to)) {
      throw _invalidDate;
    }
  }

  Future<CanteenMenusPage> publishedCanteenMenus(
    SchoolMembership school,
    CanteenDates dates, {
    CanteenMenuCursor? after,
    CancelToken? cancel,
  }) async {
    if (after != null && !dates._sameQuery(after._dates)) throw _forbidden;
    await _proveCanteenDates(school, dates, cancel);
    final menus = await _get(
      '${_canteenPath(school)}/menus',
      query: {
        'from': _schoolDatePath(dates.from),
        'to': _schoolDatePath(dates.to),
        'limit': SchoolDirectory.pageSize,
        'after': ?after?._last,
      },
      cancel: cancel,
      badRequest: _invalidDate,
      parse: (row) => PublishedCanteenMenu._parse(dates, row),
    );
    if (menus.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final menu in menus) {
      if (last != null && menu._menuId.compareTo(last) <= 0) throw _invalid;
      last = menu._menuId;
    }
    await _proveCanteenDates(school, dates, cancel);
    return CanteenMenusPage._(
      menus,
      menus.length == SchoolDirectory.pageSize
          ? CanteenMenuCursor._(dates, menus.last._menuId)
          : null,
    );
  }

  Future<PublishedCanteenMenu> publishedCanteenMenu(
    SchoolMembership school,
    CanteenDates dates,
    PublishedCanteenMenu selected, {
    CancelToken? cancel,
  }) async {
    if (!dates._sameQuery(selected._dates)) throw _forbidden;
    await _proveCanteenDates(school, dates, cancel);
    final menu = await _getObject(
      '${_canteenPath(school)}/menus/${selected._menuId}',
      cancel: cancel,
      parse: (row) => PublishedCanteenMenu._parse(dates, row),
    );
    if (!menu._sameSnapshot(selected)) throw _forbidden;
    await _proveCanteenDates(school, dates, cancel);
    return menu;
  }
}
