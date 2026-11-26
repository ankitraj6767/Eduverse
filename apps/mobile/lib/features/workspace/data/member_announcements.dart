part of 'school_directory.dart';

typedef _AnnouncementScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class MemberAnnouncementsAccess {
  const MemberAnnouncementsAccess._(this._scope);
  final _AnnouncementScope _scope;
}

class AnnouncementChild {
  const AnnouncementChild._(
    this._scope,
    this._student,
    this._previous,
    this.displayName,
  );
  final _AnnouncementScope _scope;
  final String _student;
  final LinkedChildCursor? _previous;
  final String displayName;
}

class AnnouncementChildCursor {
  const AnnouncementChildCursor._(this._scope, this._next);
  final _AnnouncementScope _scope;
  final LinkedChildCursor _next;
}

class AnnouncementChildrenPage {
  const AnnouncementChildrenPage._(this.children, this.next);
  final List<AnnouncementChild> children;
  final AnnouncementChildCursor? next;
}

class MemberAnnouncementCursor {
  const MemberAnnouncementCursor._(this._scope, this._child, this._last);
  final _AnnouncementScope _scope;
  final String? _child;
  final String _last;
}

enum NoticeAudience {
  school('School-wide'),
  schoolClass('Current class');

  const NoticeAudience(this.label);
  final String label;
}

final _noticeTitleControls = RegExp(r'[\u0000-\u001f\u007f-\u009f]');
final _noticeBodyControls = RegExp(
  r'[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]',
);

class MemberAnnouncement {
  const MemberAnnouncement._(
    this._cursor,
    this.title,
    this.body,
    this.audience,
    this.publishedAt,
  );
  final String _cursor;
  final String title;
  final String body;
  final NoticeAudience audience;
  final DateTime publishedAt;

  static MemberAnnouncement _parse(Map<String, Object?> row) {
    final title = _field(row, 'title', 160);
    final body = _field(row, 'body', 8000);
    final audience = switch (row['audience']) {
      'SCHOOL' => NoticeAudience.school,
      'CLASS' => NoticeAudience.schoolClass,
      _ => throw _invalid,
    };
    if (_noticeTitleControls.hasMatch(title) ||
        _noticeBodyControls.hasMatch(body) ||
        (row.containsKey('state') && row['state'] != 'PUBLISHED')) {
      throw _invalid;
    }
    return MemberAnnouncement._(
      _id(row, 'cursor'),
      title,
      body,
      audience,
      _directoryInstant(row, 'publishedAt'),
    );
  }
}

class MemberAnnouncementsPage {
  const MemberAnnouncementsPage._(
    this.verifiedChildName,
    this.notices,
    this.next,
  );
  final String? verifiedChildName;
  final List<MemberAnnouncement> notices;
  final MemberAnnouncementCursor? next;
}

extension MemberAnnouncementsDirectory on SchoolDirectory {
  _AnnouncementScope _announcementScope(SchoolMembership school) => (
    _announcementsAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<MemberAnnouncementsAccess> announcementsAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _announcementScope(school);
    final enabled = await _getObject(
      '/api/v1/schools/${school.id}/my-announcements/capabilities',
      cancel: cancel,
      parse: (row) {
        final flag = row['enabled'];
        if (flag is! bool) throw _invalid;
        return flag;
      },
    );
    if (!enabled || scope != _announcementScope(school)) throw _forbidden;
    return MemberAnnouncementsAccess._(scope);
  }

  Future<void> _verifyNoticeAccess(
    SchoolMembership school,
    _AnnouncementScope scope,
    CancelToken? cancel,
  ) async {
    final active = await announcementsAccess(school, cancel: cancel);
    if (active._scope != scope || scope != _announcementScope(school)) {
      throw _forbidden;
    }
  }

  Future<AnnouncementChildrenPage> announcementChildren(
    SchoolMembership school,
    MemberAnnouncementsAccess access, {
    AnnouncementChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _announcementScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    await _verifyNoticeAccess(school, scope, cancel);
    final page = await myChildren(school, after: after?._next, cancel: cancel);
    if (scope != _announcementScope(school)) throw _forbidden;
    return AnnouncementChildrenPage._(
      List.unmodifiable(
        page.children.map(
          (row) => AnnouncementChild._(
            scope,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      page.next == null ? null : AnnouncementChildCursor._(scope, page.next!),
    );
  }

  Future<MemberAnnouncementsPage> memberAnnouncements(
    SchoolMembership school,
    MemberAnnouncementsAccess access, {
    AnnouncementChild? child,
    MemberAnnouncementCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _announcementScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope || after._child != child?._student))) {
      throw _forbidden;
    }
    await _verifyNoticeAccess(school, scope, cancel);
    String? name;
    final root = '/api/v1/schools/${school.id}/my-announcements';
    String path = root;
    if (child != null) {
      final links = await myChildren(
        school,
        after: child._previous,
        cancel: cancel,
      );
      final row = links.children
          .where((entry) => entry._studentId == child._student)
          .firstOrNull;
      if (row == null || links.familyAccess?._scope != _familyScope(school)) {
        throw _forbidden;
      }
      name = row.displayName;
      path = '$root/children/${child._student}';
    }
    if (scope != _announcementScope(school)) throw _forbidden;
    final notices = await _get(
      path,
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: MemberAnnouncement._parse,
    );
    if (scope != _announcementScope(school)) throw _forbidden;
    if (notices.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final notice in notices) {
      if (last != null && notice._cursor.compareTo(last) <= 0) throw _invalid;
      last = notice._cursor;
    }
    // A current student may also receive class notices from the own/member
    // endpoint. Never require a student link to open school-wide notices, but
    // confirm that current account link before rendering any class content.
    if (child == null &&
        notices.any(
          (notice) => notice.audience == NoticeAudience.schoolClass,
        )) {
      final current = await myStudent(school, cancel: cancel);
      if (current._scope != _studentHomeworkScope(school) ||
          scope != _announcementScope(school)) {
        throw _forbidden;
      }
    }
    return MemberAnnouncementsPage._(
      name,
      List.unmodifiable(notices),
      notices.length == SchoolDirectory.pageSize
          ? MemberAnnouncementCursor._(
              scope,
              child?._student,
              notices.last._cursor,
            )
          : null,
    );
  }
}
