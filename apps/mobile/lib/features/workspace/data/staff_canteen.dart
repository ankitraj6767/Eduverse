part of 'school_directory.dart';

typedef _StaffMealScope = (Object, SchoolMembership, int, int);
typedef StaffCanteenPage<T> = ({List<T> rows, StaffCanteenCursor? next});

const _staffMealPageSize = 12;
const _staffMealByteLimit = 72 * 1024;

extension StaffCanteenGrant on SchoolMembership {
  bool get canReadStaffCanteen => permissions.contains('canteen.read');
}

final class StaffCanteenCursor {
  const StaffCanteenCursor._(this._scope, this._category, this._last);

  final _StaffMealScope _scope;
  final String? _category;
  final String _last;
}

final class StaffCanteenCategory {
  const StaffCanteenCategory._(this._scope, this._id, this.label, this.enabled);

  final _StaffMealScope _scope;
  final String _id;
  final String label;
  final bool enabled;
}

enum StaffCanteenMenuState {
  draft('Draft'),
  published('Published'),
  withdrawn('Withdrawn');

  const StaffCanteenMenuState(this.label);
  final String label;
}

final class StaffCanteenMenu {
  const StaffCanteenMenu._(
    this._scope,
    this._category,
    this._id,
    this._revision,
    this.categoryLabel,
    this.servingOn,
    this.startsAt,
    this.endsAt,
    this.timezone,
    this.state,
    this._foods,
  );

  final _StaffMealScope _scope;
  final String _category;
  final String _id;
  final int _revision;
  final String categoryLabel;
  final DateTime servingOn;
  final String startsAt;
  final String endsAt;
  final String timezone;
  final StaffCanteenMenuState state;
  final List<String> _foods;

  bool get canCheckArchivedDisposition =>
      state == StaffCanteenMenuState.withdrawn &&
      _revision >= 1 &&
      servingOn.year >= 1900;

  bool _sameSnapshot(StaffCanteenMenu other) =>
      _scope == other._scope &&
      _category == other._category &&
      _id == other._id &&
      _revision == other._revision &&
      categoryLabel == other.categoryLabel &&
      servingOn == other.servingOn &&
      startsAt == other.startsAt &&
      endsAt == other.endsAt &&
      timezone == other.timezone &&
      state == other.state &&
      _foods.length == other._foods.length &&
      Iterable<int>.generate(_foods.length).every(
        (index) => _foods[index] == other._foods[index],
      );
}

typedef StaffCanteenMenuDetail = ({StaffCanteenMenu menu, List<String> foods});
typedef StaffCanteenServingDate = ({StaffCanteenMenu? menu, List<String> foods});

bool staffCanteenServingDateValid(String value) {
  try {
    _date({'servingOn': value}, 'servingOn');
    return true;
  } on DirectoryFailure {
    return false;
  }
}

extension StaffCanteenDirectory on SchoolDirectory {
  _StaffMealScope _staffMealScope(SchoolMembership school) => (
    _staffCanteenAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _staffMealPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/canteen';

  void _assertStaffMealScope(
    SchoolMembership school,
    _StaffMealScope scope,
    CancelToken cancel,
  ) {
    if (!school.canReadStaffCanteen) throw _forbidden;
    if (cancel.isCancelled ||
        _session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn ||
        scope != _staffMealScope(school)) {
      throw _signedOut;
    }
  }

  Future<Object?> _staffMealRead(
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    rawJsonByteLimit: _staffMealByteLimit,
    parse: (body) {
      if (body is! String) throw _invalid;
      return jsonDecode(body);
    },
  );

  Future<void> _proveStaffMealRead(
    SchoolMembership school,
    _StaffMealScope scope,
    CancelToken cancel, {
    bool exactPrivate = false,
  }) async {
    _assertStaffMealScope(school, scope, cancel);
    final current = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: exactPrivate,
    );
    _assertStaffMealScope(school, scope, cancel);
    if (!current.any((entry) => entry.id == school.id && entry.canReadStaffCanteen)) {
      throw _forbidden;
    }
    final capPath = '${_staffMealPath(school)}/capabilities';
    final caps = exactPrivate
        ? await _privateStaffCanteenObject(
            capPath,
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
          )
        : _staffMealObject(await _staffMealRead(capPath, cancel), const {
            'canRead',
            'canConfigureCategories',
            'canDraft',
            'canPublish',
            'schoolToday',
            'timezone',
            'guidance',
          });
    if (caps['canRead'] is! bool ||
        caps['canConfigureCategories'] is! bool ||
        caps['canDraft'] is! bool ||
        caps['canPublish'] is! bool) {
      throw _invalid;
    }
    _date(caps, 'schoolToday');
    _staffMealTimezone(caps);
    _canteenLine(caps['guidance'], 240);
    if (caps['canRead'] != true) throw _forbidden;
    _assertStaffMealScope(school, scope, cancel);
  }

  void _checkStaffMealCursor(
    StaffCanteenCursor? cursor,
    _StaffMealScope scope,
    String? category,
  ) {
    if (cursor != null &&
        (cursor._scope != scope || cursor._category != category)) {
      throw _forbidden;
    }
  }

  Future<StaffCanteenPage<StaffCanteenCategory>> staffCanteenCategories(
    SchoolMembership school, {
    StaffCanteenCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffMealScope(school);
    _checkStaffMealCursor(after, scope, null);
    await _proveStaffMealRead(school, scope, cancel);
    final payload = await _staffMealRead(
      '${_staffMealPath(school)}/categories',
      cancel,
      query: {'limit': _staffMealPageSize, 'after': ?after?._last},
    );
    final rows = _staffMealRows(payload).map((value) {
      final row = _staffMealObject(
        value,
        const {'id', 'code', 'label', 'enabled', 'revision'},
      );
      final code = _field(row, 'code', 32);
      if (!RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$').hasMatch(code) ||
          row['enabled'] is! bool) {
        throw _invalid;
      }
      _staffMealRevision(row);
      return StaffCanteenCategory._(
        scope, _id(row), _canteenLine(row['label'], 100, name: true), row['enabled']! as bool,
      );
    }).toList(growable: false);
    final page = _staffMealPage(rows, (row) => row._id, scope, null, after);
    await _proveStaffMealRead(school, scope, cancel);
    return page;
  }

  Future<StaffCanteenPage<StaffCanteenMenu>> staffCanteenMenus(
    SchoolMembership school,
    StaffCanteenCategory category, {
    StaffCanteenCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffMealScope(school);
    if (category._scope != scope) throw _forbidden;
    _checkStaffMealCursor(after, scope, category._id);
    await _proveStaffMealRead(school, scope, cancel);
    final payload = await _staffMealRead(
      '${_staffMealPath(school)}/categories/${category._id}/menus',
      cancel,
      query: {'limit': _staffMealPageSize, 'after': ?after?._last},
    );
    final rows = _staffMealRows(payload)
        .map((value) => _staffMealMenu(value, scope, category._id))
        .toList(growable: false);
    final page = _staffMealPage(rows, (row) => row._id, scope, category._id, after);
    await _proveStaffMealRead(school, scope, cancel);
    return page;
  }

  Future<StaffCanteenServingDate> staffCanteenMenuOnDate(
    SchoolMembership school,
    StaffCanteenCategory category,
    String servingDate, {
    required CancelToken cancel,
  }) async {
    final scope = _staffMealScope(school);
    if (category._scope != scope) throw _forbidden;
    final date = _date({'servingOn': servingDate}, 'servingOn');
    await _proveStaffMealRead(school, scope, cancel);
    final base = '${_staffMealPath(school)}/categories/${category._id}';
    final point = _staffMealObject(
      await _staffMealRead(
        '$base/current-on-date',
        cancel,
        query: {'day': servingDate},
      ),
      const {'schoolId', 'categoryId', 'servingOn', 'current'},
    );
    if (_id(point, 'schoolId') != school.id ||
        _id(point, 'categoryId') != category._id ||
        _date(point, 'servingOn') != date) {
      throw _invalid;
    }
    StaffCanteenMenu? menu;
    final recorded = point['current'];
    if (recorded != null) {
      final row = _staffMealObject(recorded, const {'id', 'state', 'revision'});
      final id = _id(row);
      final revision = _staffMealRevision(row);
      final state = switch (row['state']) {
        'DRAFT' => StaffCanteenMenuState.draft,
        'PUBLISHED' => StaffCanteenMenuState.published,
        _ => throw _invalid,
      };
      _assertStaffMealScope(school, scope, cancel);
      final exact = _staffMealMenu(
        await _staffMealRead('$base/menus/$id', cancel),
        scope,
        category._id,
      );
      if (exact._id != id ||
          exact._revision != revision ||
          exact.servingOn != date ||
          exact.state != state) {
        throw _invalid;
      }
      menu = exact;
    }
    await _proveStaffMealRead(school, scope, cancel);
    return (menu: menu, foods: menu?._foods ?? const <String>[]);
  }

  Future<StaffCanteenMenuDetail> staffCanteenMenu(
    SchoolMembership school,
    StaffCanteenCategory category,
    StaffCanteenMenu selection, {
    required CancelToken cancel,
  }) async {
    final scope = _staffMealScope(school);
    if (category._scope != scope ||
        selection._scope != scope ||
        selection._category != category._id) {
      throw _forbidden;
    }
    await _proveStaffMealRead(school, scope, cancel);
    final payload = await _staffMealRead(
      '${_staffMealPath(school)}/categories/${category._id}/menus/${selection._id}',
      cancel,
    );
    final menu = _staffMealMenu(payload, scope, category._id);
    if (!menu._sameSnapshot(selection)) throw _forbidden;
    await _proveStaffMealRead(school, scope, cancel);
    return (menu: menu, foods: menu._foods);
  }
}

Map<String, Object?> _staffMealObject(Object? value, Set<String> keys) {
  if (value is! Map<String, Object?> ||
      value.length != keys.length ||
      !keys.every(value.containsKey)) {
    throw _invalid;
  }
  return value;
}

List<Object?> _staffMealRows(Object? value) {
  if (value is! List<Object?> || value.length > _staffMealPageSize) throw _invalid;
  return value;
}

int _staffMealRevision(Map<String, Object?> row) {
  final revision = row['revision'];
  if (revision is! int || revision < 0 || revision > 9007199254740991) {
    throw _invalid;
  }
  return revision;
}

String _staffMealTimezone(Map<String, Object?> row) {
  final zone = _field(row, 'timezone', 64);
  if (_transportZoneLabel.stringMatch(zone) != zone) throw _invalid;
  return zone;
}

StaffCanteenPage<T> _staffMealPage<T>(
  List<T> rows,
  String Function(T) id,
  _StaffMealScope scope,
  String? category,
  StaffCanteenCursor? after,
) {
  var previous = after?._last;
  for (final row in rows) {
    final current = id(row);
    if (previous != null && current.compareTo(previous) <= 0) throw _invalid;
    previous = current;
  }
  return (
    rows: List<T>.unmodifiable(rows),
    next: rows.length == _staffMealPageSize
        ? StaffCanteenCursor._(scope, category, id(rows.last))
        : null,
  );
}

StaffCanteenMenu _staffMealMenu(
  Object? value,
  _StaffMealScope scope,
  String category,
) {
  final row = _staffMealObject(
    value,
    const {'id', 'categoryLabel', 'servingOn', 'startsAt', 'endsAt',
      'timezone', 'foods', 'state', 'revision'},
  );
  final start = _field(row, 'startsAt', 5);
  final end = _field(row, 'endsAt', 5);
  final names = row['foods'];
  if (_canteenClock.stringMatch(start) != start ||
      _canteenClock.stringMatch(end) != end ||
      end.compareTo(start) <= 0 ||
      names is! List<Object?> ||
      names.isEmpty ||
      names.length > 12) {
    throw _invalid;
  }
  final foods = names.map((name) => _canteenLine(name, 80, name: true)).toList();
  if (foods.map((name) => name.toLowerCase()).toSet().length != foods.length) {
    throw _invalid;
  }
  final state = switch (row['state']) {
    'DRAFT' => StaffCanteenMenuState.draft,
    'PUBLISHED' => StaffCanteenMenuState.published,
    'WITHDRAWN' => StaffCanteenMenuState.withdrawn,
    _ => throw _invalid,
  };
  return StaffCanteenMenu._(
    scope,
    category,
    _id(row),
    _staffMealRevision(row),
    _canteenLine(row['categoryLabel'], 100, name: true),
    _date(row, 'servingOn'),
    start,
    end,
    _staffMealTimezone(row),
    state,
    List<String>.unmodifiable(foods),
  );
}
