import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assigned_classes_test.dart' show membershipPath, staffMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _from = '2028-01-01', _to = '2028-01-31', _today = '2028-02-01';
const _path = '/api/v1/schools/$schoolId/fee-recorded-receipt-summary';
final _member = {...staffMember, 'permissions': ['fees.read']};
final _school = SchoolMembership.fromJson(_member);
const _day = {
  'receivedOn': '2028-01-02', 'grossCount': 2,
  'grossMinor': '90071992547409931',
  'currentlyReversedCount': 1, 'currentlyReversedMinor': '90071992547409930',
  'currentlyActiveCount': 1, 'currentlyActiveMinor': '1',
};
const _second = {
  'receivedOn': '2028-01-04', 'grossCount': 1, 'grossMinor': '200',
  'currentlyReversedCount': 0, 'currentlyReversedMinor': '0',
  'currentlyActiveCount': 1, 'currentlyActiveMinor': '200',
};
const _third = {
  'receivedOn': '2028-01-05', 'grossCount': 1, 'grossMinor': '10',
  'currentlyReversedCount': 1, 'currentlyReversedMinor': '10',
  'currentlyActiveCount': 0, 'currentlyActiveMinor': '0',
};
Map<String,Object?> _body({Object? days}) => {
  'schoolId': schoolId, 'currency': 'INR', 'currencyMinorDigits': 2,
  'from': _from, 'to': _to, 'schoolToday': _today, 'timezone': 'Asia/Kolkata',
  'days': days ?? [_day, _second, _third],
};

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late DateTime clock;
  bool denied = false, duplicate = false, lateLoss = false, rotate = false;
  String? wireFault;
  Object? raw;
  int status = 200;
  Completer<void>? hold, started;

  setUp(() async {
    denied = false; duplicate = false; lateLoss = false; rotate = false;
    wireFault = null; raw = null; status = 200; hold = null; started = null;
    clock = now;
    final auth = FakeAuth()..onRefresh = (_) => issued('access-rotated', expires: 600);
    session = WorkspaceSession(auth, MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (r,h) {
      r.headers.set('Cache-Control','no-store');
      if (r.requestOptions.path == _path) {
        if (wireFault == 'cache') r.headers.set('Cache-Control','public');
        if (wireFault == 'duplicate') r.headers.set('Cache-Control',['no-store','no-store']);
        if (wireFault == 'age') r.headers.set('Age','8');
        if (wireFault == 'length') r.headers.set('Content-Length','1');
        if (wireFault == 'encoding') r.headers.set('Content-Encoding','br');
        if (wireFault == 'range') r.headers.set('Content-Range','bytes 0-9/10');
        if (wireFault == 'media') r.headers.set('Content-Type','text/html');
        if (wireFault == 'oversize') {
          r.headers.set('Content-Encoding','gzip');
          r.headers.set('Content-Length','32769');
        }
      }
      h.next(r);
    }));
    adapter = DirectoryAdapter((r) async {
      expect(r.method, 'GET');
      if (r.path == membershipPath) {
        final member = denied ? {..._member, 'permissions': ['fees.manage']} : _member;
        return (200, [member, if (duplicate) member]);
      }
      if (r.path == _path) {
        expect(r.queryParameters, {'from': _from, 'to': _to, 'currency': 'INR'});
        expect(r.followRedirects, isFalse);
        expect(r.headers['Cache-Control'], 'no-store');
        expect(r.headers['Authorization'], startsWith('Bearer '));
        started?.complete();
        await hold?.future;
        if (lateLoss) denied = true;
        if (rotate) clock = now.add(const Duration(seconds:280));
        return (status, raw ?? _body());
      }
      return (404, null);
    });
    dio.httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    session.dispose();
    dio.close(force:true);
  });
  Future<RecordedFeeReceiptSummary> read({SchoolMembership? school,
      String from = _from, String to = _to, String currency = 'INR'}) =>
      directory.recordedFeeReceiptSummary(school ?? _school, from, to, currency,
        cancel: CancelToken());
  int gets() => adapter.requests.where((r) => r.path == _path).length;

  test('exact scoped receipt cohort keeps integers beyond JS precision and zero-sided subsets', () async {
    final reply = await read();
    expect(reply.schoolToday, _today);
    expect(reply.timezone, 'Asia/Kolkata');
    expect(reply.currency.code, 'INR');
    expect(reply.currency.formatBigMinor(reply.days.first.grossMinor), 'INR 900,719,925,474,099.31');
    expect(reply.days.map((r) => r.receivedOn), ['2028-01-02','2028-01-04','2028-01-05']);
    expect(reply.days.first.grossMinor, BigInt.parse('90071992547409931'));
    expect(reply.days.first.currentlyReversedMinor, BigInt.parse('90071992547409930'));
    expect(reply.days[1].currentlyReversedMinor, BigInt.zero);
    expect(reply.days[2].currentlyActiveMinor, BigInt.zero);
    expect(adapter.requests.map((r) => r.path), [membershipPath,_path,membershipPath]);
    raw = _body(days: []);
    expect((await read()).days, isEmpty);
    expect(gets(), 2);
  });
  test('invalid explicit range or missing read never requests cohort; post grant loss denies', () async {
    for (final bad in ['2028-1-01','2028-02-30','1899-12-31','2027-12-31','2028-01-01\n']) {
      await expectLater(read(from:bad), failure(DirectoryFailureKind.invalidDate));
    }
    for (final bad in ['inr',' INR','INR\n','INRR']) {
      await expectLater(read(currency:bad), failure(DirectoryFailureKind.invalidDate));
    }
    final manager = SchoolMembership.fromJson({..._member,'permissions':['fees.manage']});
    await expectLater(read(school:manager), failure(DirectoryFailureKind.forbidden));
    denied = true;
    await expectLater(read(), failure(DirectoryFailureKind.forbidden));
    denied = false; duplicate = true;
    await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    expect(gets(),0);
    duplicate = false; lateLoss = true;
    await expectLater(read(), failure(DirectoryFailureKind.forbidden));
    expect(gets(),1);
  });
  test('strict exact response rejects inconsistent sums/order/scope and any inferred or partial row', () async {
    for (final invalid in [
      {..._body(),'schoolId':'00000000-0000-0000-0000-000000000000'},
      {..._body(),'currency':'USD'},
      {..._body(),'currencyMinorDigits':4},
      {..._body(),'from':'2028-01-03'},
      {..._body(),'to':'2028-01-30'},
      {..._body(),'schoolToday':_to},
      {..._body(),'timezone':'Bad zone\n'},
      {..._body(),'partial':true},
      _body(days:[_second,_day]), _body(days:[_day,_day]),
      _body(days:[{..._day,'receivedOn':'2028-02-01'}]),
      _body(days:[{..._day,'grossMinor':'90071992547409930'}]),
      _body(days:[{..._day,'grossMinor':100}]),
      _body(days:[{..._day,'grossCount':3}]),
      _body(days:[{..._day,'currentlyActiveMinor':'0'}]),
      _body(days:[{..._day,'grossMinor':'090071992547409931'}]),
      _body(days:[{..._day,'learner':'private'}]),
      _body(days:[{..._day,'grossCount':10000,'currentlyReversedCount':9999},_second]),
      _body(days:List.filled(32,_day)),
    ]) {
      raw = invalid;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    }
  });
  test('malformed private wire and non200 unavailable, never authorized empty', () async {
    for (final invalid in ['cache','duplicate','age','encoding','length','oversize','range','media']) {
      wireFault = invalid;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    }
    wireFault = null;
    for (final code in [206,302,400,401,403,404,409,503]) {
      status = code;
      await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    }
  });
  test('same-generation bearer rotation and protected reader relock reject late results', () async {
    final generation = session.generation;
    rotate = true;
    await expectLater(read(), failure(DirectoryFailureKind.signInRequired));
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    rotate = false; hold = Completer<void>(); started = Completer<void>();
    final result = expectLater(read(), throwsA(isA<DirectoryFailure>()));
    await started!.future;
    session.suspendProtectedReads();
    hold!.complete();
    await result;
    expect(gets(),2);
  });
}
