import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'academic_browse_test.dart' show firstId, firstYear, firstClass, firstClassesPath, yearsPath;
import 'assigned_classes_test.dart' show firstAssignment, myClassesPath, staffMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

final broad = {...allowedSchool, 'permissions': ['academics.read', 'attendance.read']};
final broadSchool = SchoolMembership.fromJson(broad);
final assignedSchool = SchoolMembership.fromJson(staffMember);
const membersPath = '/api/v1/me/schools';
final classId = firstClass['id']!;
final assignedId = firstAssignment['classId'] as String;
const from = '2028-02-29', to = '2028-03-01';
String path(String id) => '$firstClassesPath/$id/attendance-summary';
Map<String,Object?> summary(String id, String end) => {
  'schoolId': schoolId, 'yearId': firstId, 'classId': id,
  'from': from, 'to': end,
  'days': [
    {'day': from, 'recordedCount': 4, 'presentCount': 1, 'absentCount': 1,
      'lateCount': 1, 'excusedCount': 1},
  ],
};

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  var denied = false, revoked = false, assigned = false, duplicateMember = false, nilClass = false;
  Map<String, Object?>? malformed;
  setUp(() async {
    denied = false; revoked = false; assigned = false; duplicateMember = false; nilClass = false; malformed = null;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (response, handler) {
      response.headers.set('Cache-Control', 'no-store');
      handler.next(response);
    }));
    adapter = DirectoryAdapter((r) {
      expect(r.method, 'GET');
      if (r.path == membersPath) {
        return (200, [assigned ? staffMember : (denied ? staffMember : broad),
          if (duplicateMember) broad]);
      }
      if (r.path == yearsPath) return (200, [firstYear]);
      if (r.path == firstClassesPath) {
        return (200, [nilClass ? {...firstClass, 'id': '00000000-0000-0000-0000-000000000000'} : firstClass]);
      }
      if (r.path == myClassesPath) return (200, denied ? [] : [firstAssignment]);
      if (r.path == path(assigned ? assignedId : classId)) {
        expect(r.queryParameters, {'from': from, 'to': assigned ? from : to});
        if (revoked) denied = true;
        return (200, malformed ?? summary(assigned ? assignedId : classId, assigned ? from : to));
      }
      return (404, null);
    });
    dio.httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {session.dispose();dio.close(force: true);});

  Future<List<RecordedClassAttendanceDay>> read() async {
    final year = (await directory.academicYears(broadSchool)).single;
    final course = (await directory.academicClasses(broadSchool, year)).single;
    return directory.recordedClassAttendance(broadSchool, year, course, from, to,
      cancel: CancelToken());
  }

  test('catalogue reader sees exact stored days without a roster grant or GET', () async {
    final rows = await read();
    expect(rows.single.recorded, 4);
    expect(rows.single.absent, 1);
    expect(rows.single.day, DateTime.utc(2028,2,29));
    expect(adapter.requests.where((r) => r.path == path(classId)), hasLength(1));
    expect(adapter.requests.where((r) => r.path.endsWith('/students') ||
      r.path.endsWith('/attendance')), isEmpty);
    expect(adapter.requests.last.path, membersPath);
  });

  test('assigned reader rechecks exact active assignment and refuses fallback after loss', () async {
    assigned = true;
    final selected = (await directory.myClasses(assignedSchool)).single;
    final rows = await directory.recordedAssignedClassAttendance(assignedSchool,
      selected, from, from, cancel: CancelToken());
    expect(rows.single.recorded, 4);
    revoked = true;
    await expectLater(directory.recordedAssignedClassAttendance(assignedSchool,
      selected, from, from, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.last.path, myClassesPath);
  });

  test('strict exact range, count, returned scope, additional field, and duplicate dates', () async {
    expect(recordedClassAttendanceRange('2028-2-29', to,
      DateTime.utc(2028,2,29), DateTime.utc(2029,2,28)), isNull);
    expect(recordedClassAttendanceRange(from, '2028-04-01',
      DateTime.utc(2028,2,29), DateTime.utc(2029,2,28)), isNull);
    final sample = summary(classId,to);
    final row = (sample['days'] as List).single as Map<String,Object?>;
    for (final bad in [
      {...sample, 'classId': firstId},
      {...sample, 'days': [{...row, 'recordedCount': 5}]},
      {...sample, 'days': [{...row, 'recordedCount': 9007199254740991,
        'presentCount': 9007199254740991, 'absentCount': 9007199254740991,
        'lateCount': 2, 'excusedCount': 0}]},
      {...sample, 'days': [{...row, 'studentId': firstId}]},
      {...sample, 'days': [row,row]},
      {...sample, 'days': [{...row, 'day':'2028-03-02'}]},
    ]) {
      malformed = bad;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    }
  });

  test('nil class path is rejected before any summary dispatch', () async {
    nilClass = true;
    await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    expect(adapter.requests.where((r) => r.path.endsWith('/attendance-summary')), isEmpty);
  });

  test('duplicate membership or role loss denies the summary', () async {
    duplicateMember=true;
    await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((r) => r.path==path(classId)), isEmpty);
    duplicateMember=false;
    revoked=true;
    await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((r) => r.path==path(classId)), hasLength(1));
  });
}
