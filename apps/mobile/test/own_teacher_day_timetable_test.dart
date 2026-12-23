import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath,staffMember;
import 'assigned_timetable_test.dart' show earlyTerm,firstTable,termsPath,mathematics;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _day='2028-02-28',_next='2028-02-29';
final _member={...staffMember,'permissions':<String>[]};
final _school=SchoolMembership.fromJson(_member);
final _assigned={...firstAssignment,'attendanceAvailable':false,'canMarkAttendance':false};
final _term={...earlyTerm,'endsOn':_next};
final _path='$firstTable/day'.replaceFirst('/timetable/day','/my-regular-timetable/day');
final _todayPath='$_path/today';
Map<String,Object?> _period(int n,String start,String end,{int weekday=1,String label='Mathematics'})=> {
  'id':'29c75a92-959c-4f9b-ac30-${n.toString().padLeft(12,'0')}',
  'subjectCode':mathematics['subjectCode'],'subjectLabel':label,
  'weekday':weekday,'startsAt':start,'endsAt':end,
};
final _first=_period(1,'09:00','09:45'),_last=_period(2,'13:00','13:45');
Map<String,Object?> _body(String date)=> {
  'schoolId':schoolId,'yearId':_assigned['yearId'],'classId':_assigned['classId'],
  'termId':_term['id'],'on':date,'termStartsOn':_term['startsOn'],'termEndsOn':_term['endsOn'],
  'regularPeriods':date==_day?[_first,_last]:[],
};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late DateTime clock;
  bool missing=false,duplicate=false,unassigned=false,stale=false,lateLoss=false,rotate=false;
  int status=200;
  String? wireFault;
  Object? raw;
  Completer<void>? hold,started;

  setUp(()async{
    missing=false;duplicate=false;unassigned=false;stale=false;lateLoss=false;rotate=false;
    status=200;wireFault=null;raw=null;hold=null;started=null;clock=now;
    final auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_path||r.requestOptions.path==_todayPath){
        if(wireFault=='cache')r.headers.set('Cache-Control','public');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
        if(wireFault=='age')r.headers.set('Age','8');
        if(wireFault=='length')r.headers.set('Content-Length','1');
        if(wireFault=='encoding')r.headers.set('Content-Encoding','br');
        if(wireFault=='range')r.headers.set('Content-Range','bytes 0-9/10');
        if(wireFault=='media')r.headers.set('Content-Type','text/html');
        if(wireFault=='oversize'){
          r.headers.set('Content-Encoding','gzip');
          r.headers.set('Content-Length','524289');
        }
      }
      h.next(r);
    }));
    adapter=DirectoryAdapter((r)async{
      expect(r.method,'GET');
      if(r.path==membershipPath)return (200,missing?[]:[_member,if(duplicate)_member]);
      if(r.path==myClassesPath)return (200,unassigned?[]:[stale?{..._assigned,'section':'Other'}:_assigned]);
      if(r.path==termsPath)return (200,[_term]);
      if(r.path==_path||r.path==_todayPath){
        final today=r.path==_todayPath;
        expect(r.queryParameters.keys,today?isEmpty:equals(['on']));
        expect(r.followRedirects,isFalse);
        final date=today?_next:r.queryParameters['on'] as String;
        expect([_day,_next],contains(date));
        started?.complete();
        await hold?.future;
        if(lateLoss)unassigned=true;
        if(rotate)clock=now.add(const Duration(seconds:280));
        return (status,raw??_body(date));
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});

  Future<(AssignedClass,AssignedTimetableTerm)> select()async{
    final assigned=(await directory.myClasses(_school)).single;
    final term=(await directory.assignedTimetableTerms(_school,assigned)).single;
    return (assigned,term);
  }
  Future<List<OwnRegularTimetablePeriod>> read((AssignedClass,AssignedTimetableTerm) row,
      {String on=_day,CancelToken? cancel})=>directory.currentOwnTeacherDayTimetable(
        _school,row.$1,row.$2,on,cancel:cancel??CancelToken());
  int gets()=>adapter.requests.where((r)=>r.path==_path).length;
  int todayGets()=>adapter.requests.where((r)=>r.path==_todayPath).length;
  Future<OwnTeacherRecordedToday> today((AssignedClass,AssignedTimetableTerm) row)=>
    directory.currentOwnTeacherDayTimetableToday(_school,row.$1,row.$2,cancel:CancelToken());

  test('own recorded exact selected day and empty date are distinct, no broad academic permission or weekly fallback',()async{
    final row=await select();
    expect(_school.permissions,isEmpty);
    expect(row.$1.attendanceAvailable,isFalse);
    adapter.requests.clear();
    final periods=await read(row);
    expect(periods.map((p)=>p.subjectLabel),['Mathematics','Mathematics']);
    expect(periods.map((p)=>p.startsAt),['09:00','13:00']);
    expect(periods.map((p)=>p.endsAt),['09:45','13:45']);
    expect(periods.every((p)=>p.weekday==1),isTrue);
    expect(adapter.requests.map((r)=>r.path),[
      membershipPath,myClassesPath,_path,membershipPath,myClassesPath]);
    expect((await read(row,on:_next)),isEmpty);
    expect(gets(),2);
    expect(adapter.requests.where((r)=>r.path==firstTable||
      r.path.endsWith('/my-regular-timetable')||r.path.contains('/attendance')||
      r.path.contains('/substitutions')||r.path.contains('/students')),isEmpty);
  });

  test('canonical date within exact term and year; current unique membership and assignment before and after',()async{
    final row=await select();
    for(final bad in ['2028-2-28','2028-02-30','2028-02-27','2028-03-04','1899-12-31','2028-02-28\n']){
      await expectLater(read(row,on:bad),failure(DirectoryFailureKind.invalidDate));
    }
    missing=true;
    await expectLater(read(row),failure(DirectoryFailureKind.forbidden));
    missing=false;duplicate=true;
    await expectLater(read(row),throwsA(isA<DirectoryFailure>()));
    duplicate=false;unassigned=true;
    await expectLater(read(row),failure(DirectoryFailureKind.forbidden));
    unassigned=false;stale=true;
    await expectLater(read(row),failure(DirectoryFailureKind.forbidden));
    expect(gets(),0);
    stale=false;lateLoss=true;
    await expectLater(read(row),failure(DirectoryFailureKind.forbidden));
    expect(gets(),1);
  });

  test('exact scope, date, bounds, ordered unique rows and closed projection reject altered or extra fields',()async{
    final row=await select();
    for(final bad in [
      {..._body(_day),'schoolId':_assigned['classId']},
      {..._body(_day),'yearId':schoolId},
      {..._body(_day),'classId':schoolId},
      {..._body(_day),'termId':schoolId},
      {..._body(_day),'on':_next},
      {..._body(_day),'termEndsOn':'2028-03-04'},
      {..._body(_day),'regularPeriods':[_last,_first]},
      {..._body(_day),'regularPeriods':[_first,_first]},
      {..._body(_day),'regularPeriods':[ _period(1,'09:00','09:45',weekday:2)]},
      {..._body(_day),'regularPeriods':[ _period(1,'09:00','09:00')]},
      {..._body(_day),'regularPeriods':[ _period(1,'9:00','09:45')]},
      {..._body(_day),'regularPeriods':[_first,_period(2,'13:00','13:45',label:'Contradictory subject')]},
      {..._body(_day),'regularPeriods':[ {..._first,'teacherSubject':'private'}]},
      {..._body(_day),'regularPeriods':[ {..._first,'room':'private'}]},
      {..._body(_day),'regularPeriods':[ {..._first,'id':'00000000-0000-0000-0000-000000000000'}]},
      {..._body(_day),'regularPeriods':List.filled(501,_first)},
      {..._body(_day),'published':true},
    ]){
      raw=bad;
      await expectLater(read(row),failure(DirectoryFailureKind.invalidResponse));
    }
  });

  test('malformed private wire or non200 is not authorized empty',()async{
    final row=await select();
    for(final bad in ['cache','duplicate','age','encoding','length','oversize','range','media']){
      wireFault=bad;
      await expectLater(read(row),failure(DirectoryFailureKind.invalidResponse));
    }
    wireFault=null;
    for(final code in [206,302,400,401,403,404,503]){
      status=code;
      await expectLater(read(row),throwsA(isA<DirectoryFailure>()));
    }
    expect(adapter.requests.where((r)=>r.path==firstTable||r.path.endsWith('/my-regular-timetable')),isEmpty);
  });

  test('same generation bearer rotation and protected-read epoch revoke late recorded result',()async{
    final row=await select(),generation=session.generation;
    rotate=true;
    await expectLater(read(row),failure(DirectoryFailureKind.signInRequired));
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    rotate=false;hold=Completer<void>();started=Completer<void>();
    final result=expectLater(read(row),throwsA(isA<DirectoryFailure>()));
    await started!.future;
    session.suspendProtectedReads();
    hold!.complete();
    await result;
    expect(gets(),2);
  });

  test('explicit Today uses server date and exact known term, no date query or manual fallback',()async{
    final row=await select();adapter.requests.clear();
    final result=await today(row);
    expect(result.on,_next);expect(result.periods,isEmpty);
    expect(adapter.requests.map((r)=>r.path),[
      membershipPath,myClassesPath,_todayPath,membershipPath,myClassesPath]);
    raw=_body(_day);
    final recorded=await today(row);
    expect(recorded.on,_day);expect(recorded.periods,hasLength(2));
    expect(gets(),0);expect(todayGets(),2);
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('Today malformed server date, wrong term/weekday or unavailable never becomes empty or fallback',()async{
    final row=await select();
    for(final bad in [
      {..._body(_day),'on':'2028-02-30'},
      {..._body(_day),'on':'2028-03-04'},
      {..._body(_day),'termId':schoolId},
      {..._body(_next),'regularPeriods':[_first]},
      {..._body(_day),'regularPeriods':[ {..._first,'teacherSubject':'private'}]},
    ]){
      raw=bad;
      await expectLater(today(row),failure(DirectoryFailureKind.invalidResponse));
    }
    raw=null;status=404;
    await expectLater(today(row),failure(DirectoryFailureKind.forbidden));
    status=200;wireFault='age';
    await expectLater(today(row),failure(DirectoryFailureKind.invalidResponse));
    expect(todayGets(),7);expect(gets(),0);
  });
  test('Today late assignment loss, rotated bearer and prior epoch reject result',()async{
    final row=await select();
    lateLoss=true;
    await expectLater(today(row),failure(DirectoryFailureKind.forbidden));
    lateLoss=false;unassigned=false;rotate=true;
    await expectLater(today(row),failure(DirectoryFailureKind.signInRequired));
    rotate=false;
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectLater(today(row),throwsA(isA<DirectoryFailure>()));
    expect(todayGets(),2);expect(gets(),0);
  });
}
