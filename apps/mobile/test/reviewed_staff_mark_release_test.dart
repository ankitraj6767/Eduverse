import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'my_children_test.dart' show activeMember,membershipPath;
import 'workspace_directory_test.dart' show schoolId,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _school='/api/v1/schools/$schoolId';
const _exams='$_school/exam-mark-sessions';
const _exam='af72a4ad-2d28-415f-8d2a-000000000002';
const _student='bf72a4ad-2d28-415f-8d2a-000000000048';
const _examPoint='$_exams/$_exam';
const _mode='$_school/exam-sessions/$_exam/mark-roster-mode';
const _roster='$_school/exam-sessions/$_exam/recorded-mark-roster';
const _legacy='$_school/exam-sessions/$_exam/mark-roster';
const _mark='$_school/exam-sessions/$_exam/students/$_student/mark',_release='$_mark/state';
const _schedule={'id':_exam,'title':'Synthetic recorded exam','examOn':'2031-03-20',
  'classLabel':'Year 7','section':'A','subjectLabel':'Mathematics','state':'PUBLISHED','maximumPoints':80};
const _before={'revision':4,'version':2,'approvedVersion':2,'releasedVersion':1,
  'status':'SCORED','points':74.50,'maximumPoints':80,'gradeLabel':'Private grade'};
const _after={'revision':5,'version':2,'approvedVersion':2,'releasedVersion':2,
  'status':'SCORED','points':74.50,'maximumPoints':80,'gradeLabel':'Private grade'};

class _ReleaseFixture implements HttpClientAdapter{
  final calls=<RequestOptions>[];
  List<String> grants=['exams.marks.publish'];
  String mode='LEGACY';
  String studentName='Synthetic Pupil';
  bool lost=false,lateLoss=false,wrongReceipt=false,hideMark=false,allowCorrection=false,conflict=false;
  String? fault;
  Map<String,Object?> mark={..._before};
  Map<String,Object?> session={..._schedule};
  Completer<void>? started,release;
  int get puts=>calls.where((r)=>r.method=='PUT').length;
  ResponseBody wire(Object? row,{int code=200,bool strictMark=false})=>ResponseBody.fromString(
    jsonEncode(row),code,headers:{
      'content-type':['application/json'],'cache-control':['no-store'],
      if(strictMark&&fault=='age')'age':['3'],
      if(strictMark&&fault=='coding')'content-encoding':['br'],
      if(strictMark&&fault=='length')'content-length':['1'],
    });
  @override
  Future<ResponseBody> fetch(RequestOptions r,Stream<Uint8List>? bytes,Future<void>? cancel)async{
    calls.add(r);
    expect(r.headers['Authorization'],'Bearer access-initial');
    expect(r.followRedirects,isFalse);
    expect(r.headers['Cache-Control'],'no-store');
    if(r.method=='PUT'){
      expect(r.queryParameters,isEmpty);
      expect(mark,_before);
      if(conflict){
        expect(r.path,_release);
        expect(r.data,{'action':'RELEASE','expectedRevision':4,'version':2});
        return wire(null,code:409);
      }
      if(allowCorrection){
        expect(r.path,_mark);
        expect(r.data,{'status':'SCORED','points':76.25,'expectedRevision':4});
        mark={..._before,'revision':5,'version':3,'approvedVersion':null,'points':76.25};
      }else{
        expect(r.path,_release);
        expect(r.data,{'action':'RELEASE','expectedRevision':4,'version':2});
        mark={..._after};
      }
      started?.complete();
      if(release!=null)await release!.future;
      if(lateLoss)grants=['exams.marks.enter'];
      return lost?wire(null,code:503):wire(wrongReceipt?{...mark,'points':75.25}:mark);
    }
    expect(r.method,'GET');expect(r.data,isNull);
    switch(r.path){
      case membershipPath:return wire([{...activeMember,'permissions':grants}]);
      case _exams:return wire([session]);
      case _examPoint:return wire(session);
      case _mode:return wire({'schoolId':schoolId,'examId':_exam,'mode':mode,
        'firstAvailable':false,'recordedAvailable':mode=='SPLIT'});
      case _roster:
      case _legacy:return wire([{'studentId':_student,'studentName':studentName}]);
      case _mark:return hideMark?wire(null,code:404):wire(mark,strictMark:true);
      default:fail('Unexpected request: ${r.path}');
    }
  }
  @override
  void close({bool force=false}){}
}

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _ReleaseFixture api;
  late SchoolMembership school;
  late StaffMarkStudent student;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    api=_ReleaseFixture();
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    student=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    api.calls.clear();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedStaffRecordedMarkRelease> review()=>directory.reviewStaffRecordedMarkRelease(school,student,cancel:CancelToken());
  Future<StaffRecordedMarkReleaseOutcome> send(ReviewedStaffRecordedMarkRelease r)=>
    directory.confirmStaffRecordedMarkRelease(school,student,r,cancel:CancelToken());
  Future<StaffRecordedMarkReleaseOutcome> check(ReviewedStaffRecordedMarkRelease r)=>
    directory.checkStaffRecordedMarkRelease(school,student,r,cancel:CancelToken());

  test('exact current private mark release increments revision but does not change version, points, approval or grade',()async{
    final basis=await review();
    expect(basis.version,2);expect(basis.revision,4);expect(basis.maximum,'80');
    expect(basis.studentName,'Synthetic Pupil');expect(basis.points,'74.5');
    expect(basis.releasedVersion,1);expect(api.puts,0);
    final reads=api.calls.where((r)=>r.path==_mark&&r.method=='GET').length;
    expect(await send(basis),StaffRecordedMarkReleaseOutcome.recorded);
    expect(api.mark,_after);expect(api.puts,1);
    expect(api.calls.where((r)=>r.path==_mark&&r.method=='GET'),hasLength(reads+2));
    expect(await send(basis),StaffRecordedMarkReleaseOutcome.notSent);
    expect(api.calls.where((r)=>r.path==_roster),isEmpty);
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_release]);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
  });
  test('missing existing mark, unapproved or already released, enter-only or changed mode/name all deny before release',()async{
    api.hideMark=true;
    await expectLater(review(),throwsA(isA<DirectoryFailure>()));
    api.hideMark=false;api.mark={..._before,'approvedVersion':null};
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.mark={..._after};
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.mark={..._before};api.grants=['exams.marks.enter'];
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.grants=['exams.marks.approve'];
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.grants=['exams.marks.publish'];api.mode='SPLIT';
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.mode='LEGACY';api.studentName='Changed identity';
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.puts,0);
  });
  test('stale current revision or changed configured maximum stops release before PUT',()async{
    final r=await review();
    api.mark={..._before,'revision':5};
    expect(await send(r),StaffRecordedMarkReleaseOutcome.notSent);
    api.mark={..._before};api.session={..._schedule,'maximumPoints':90};
    expect(await send(r),StaffRecordedMarkReleaseOutcome.notSent);
    expect(api.puts,0);
  });
  test('uncertain release never resends and shared exact correction fence blocks held competing intent',()async{
    api.grants=['exams.marks.publish','exams.marks.enter'];
    school=(await directory.memberships()).single;
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    student=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    final correction=await directory.reviewStaffMarkCorrection(school,student,cancel:CancelToken());
    final held=directory.prepareStaffMarkCorrection(correction,StaffRecordedMarkStatus.scored,'76.25')!;
    final r=await review();api.lost=true;
    expect(await send(r),StaffRecordedMarkReleaseOutcome.uncertain);
    expect(api.mark,_after);expect(api.puts,1);
    final prior=api.calls.length;
    expect(await directory.confirmStaffMarkCorrection(school,student,held,cancel:CancelToken()),StaffMarkCorrectionOutcome.notSent);
    expect(await send(r),StaffRecordedMarkReleaseOutcome.notSent);
    expect(api.calls.length,prior);
    expect(await check(r),StaffRecordedMarkReleaseOutcome.observed);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_release]);
  });
  test('uncertain correction blocks held release through same exact school exam student fence',()async{
    api.grants=['exams.marks.publish','exams.marks.enter'];
    school=(await directory.memberships()).single;
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    student=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    final held=await review();
    final correction=await directory.reviewStaffMarkCorrection(school,student,cancel:CancelToken());
    final i=directory.prepareStaffMarkCorrection(correction,StaffRecordedMarkStatus.scored,'76.25')!;
    api.allowCorrection=true;api.lost=true;
    expect(await directory.confirmStaffMarkCorrection(school,student,i,cancel:CancelToken()),StaffMarkCorrectionOutcome.uncertain);
    expect(api.puts,1);expect(api.mark['version'],3);
    final prior=api.calls.length;
    expect(await send(held),StaffRecordedMarkReleaseOutcome.notSent);
    expect(api.calls.length,prior);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_mark]);
  });
  test('contradictory same-next receipt cannot become observed even if stored exact release matches',()async{
    final r=await review();api.wrongReceipt=true;
    expect(await send(r),StaffRecordedMarkReleaseOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    final before=api.calls.length;
    expect(await check(r),StaffRecordedMarkReleaseOutcome.uncertain);
    expect(await send(r),StaffRecordedMarkReleaseOutcome.notSent);
    expect(api.calls.length,before);expect(api.puts,1);
  });
  test('later withdrawal observation cannot regress into matching earlier release',()async{
    final r=await review();api.lost=true;
    expect(await send(r),StaffRecordedMarkReleaseOutcome.uncertain);
    api.mark={..._after,'revision':6,'releasedVersion':null};
    expect(await check(r),StaffRecordedMarkReleaseOutcome.uncertain);
    api.mark={..._after};
    expect(await check(r),StaffRecordedMarkReleaseOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(api.puts,1);
  });
  test('direct concurrent observation cannot read while release confirmation waits',()async{
    final r=await review(),started=Completer<void>(),release=Completer<void>();
    api.started=started;api.release=release;
    final pending=send(r);
    await started.future;
    try{
      final before=api.calls.length;
      expect(await check(r),StaffRecordedMarkReleaseOutcome.uncertain);
      expect(await send(r),StaffRecordedMarkReleaseOutcome.notSent);
      expect(api.calls.length,before);
    }finally{release.complete();}
    expect(await pending,StaffRecordedMarkReleaseOutcome.recorded);
    expect(api.puts,1);
  });
  test('late publish loss after dispatch and malformed exact private envelopes fail closed',()async{
    for(final fault in ['age','coding','length']){
      api.fault=fault;
      await expectLater(review(),failure(DirectoryFailureKind.invalidResponse));
    }
    api.fault=null;
    final r=await review();api.lateLoss=true;
    expect(await send(r),StaffRecordedMarkReleaseOutcome.uncertain);
    expect(await check(r),StaffRecordedMarkReleaseOutcome.uncertain);
    expect(api.puts,1);
  });
  test('raw relock and same-generation bearer rotation clear release evidence before new request',()async{
    final basis=await review();
    final lease=await session.access(),generation=session.generation;
    expect((await session.access(rejected:lease)).token,'access-rotated');
    expect(session.generation,generation);
    expect(basis.studentName,isNull);expect(basis.points,isNull);
    expect(await send(basis),StaffRecordedMarkReleaseOutcome.notSent);expect(api.puts,0);
  });
  test('native conflict for previously withdrawn version remains unresolved and cannot resend',()async{
    final r=await review();api.conflict=true;
    expect(await send(r),StaffRecordedMarkReleaseOutcome.uncertain);
    expect(api.mark,_before);expect(api.puts,1);
    expect(await check(r),StaffRecordedMarkReleaseOutcome.uncertain);
    expect(await send(r),StaffRecordedMarkReleaseOutcome.notSent);
    expect(api.puts,1);
  });
  test('draft exam state cannot enter release even with publish authority',()async{
    api.session={..._schedule,'state':'DRAFT'};
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    final selected=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    final before=api.calls.length;
    expect(directory.canReviewStaffRecordedMarkRelease(school,selected),isFalse);
    await expectLater(directory.reviewStaffRecordedMarkRelease(school,selected,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.calls.length,before);expect(api.puts,0);
  });
  test('raw relock clears release review immediately',()async{
    final basis=await review();
    session.suspendProtectedReads();
    expect(basis.studentName,isNull);expect(basis.points,isNull);
    expect(await send(basis),StaffRecordedMarkReleaseOutcome.notSent);expect(api.puts,0);
  });
  test('explicit SPLIT recorded roster remains readable but never permits release adapter entry',()async{
    api.mode='SPLIT';
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    final split=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    expect((await directory.staffRecordedMark(school,split,cancel:CancelToken())).version,2);
    final before=api.calls.length;
    expect(directory.canReviewStaffRecordedMarkRelease(school,split),isFalse);
    await expectLater(directory.reviewStaffRecordedMarkRelease(school,split,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.calls.length,before);expect(api.puts,0);
  });
  Future<Finder> visible(WidgetTester t,Finder finder,{double step=140})async{
    if(finder.hitTestable().evaluate().isEmpty){
      if(finder.evaluate().length==1){
        await t.ensureVisible(finder);await t.pump();
      }else{
        await t.scrollUntilVisible(finder,step,maxScrolls:50,scrollable:find.byType(Scrollable).last);
        await t.pump();
      }
    }
    expect(finder.hitTestable(),findsOneWidget);return finder.hitTestable();
  }
  Future<void> tap(WidgetTester t,String label,String shown,{double step=140})async{
    final f=await visible(t,find.text(label),step:step);
    await t.runAsync(()async{await t.tap(f);});
    for(var i=0;i<100;i++){
      await t.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await t.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){
        break;
      }
    }
    expect(find.text(shown),findsOneWidget);
  }
  int pointReads()=>api.calls.where((r)=>r.path==_mark&&r.method=='GET').length;
  Future<void> openMark(WidgetTester t,{bool missing=false})async{
    await t.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await t.pumpAndSettle();
    await tap(t,activeMember['displayName']! as String,'School tools · Read only');
    await tap(t,'Read recorded exam marks','Synthetic recorded exam');
    await tap(t,'Synthetic recorded exam','Synthetic Pupil');
    await tap(t,'Synthetic Pupil',missing?'This exact recorded mark could not be verified':'Recorded mark');
    if(!missing)await visible(t,find.text('Version 2 · Scored'));
    expect(pointReads(),1);
    expect(api.puts,0);
  }


  Future<void> openRelease(WidgetTester t)async{
    await openMark(t);
    await tap(t,'Review existing approved mark release','Check exact approved mark for release');
    expect(pointReads(),1);expect(api.puts,0);
    await tap(t,'Check exact approved mark for release','Approved recorded version 2 · Revision 4');
    expect(pointReads(),2);expect(api.puts,0);
  }
  testWidgets('one deliberate release of exact approved version, disabled before checkbox, fresh point and return',(t)async{
    await openRelease(t);
    final button=find.widgetWithText(FilledButton,'Release reviewed mark version');
    await visible(t,button);
    expect(t.widget<FilledButton>(button).onPressed,isNull);expect(api.puts,0);
    await tap(t,'I confirm releasing this exact approved current version only.','Release reviewed mark version',step:-140);
    expect(t.widget<FilledButton>(button).onPressed,isNotNull);expect(api.puts,0);
    const result='Exact mark release recorded and verified by fresh read-back. This does not confirm delivery or actual access.';
    await tap(t,'Release reviewed mark version',result);
    expect(api.mark,_after);expect(api.puts,1);expect(pointReads(),4);
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_release]);
    await tap(t,'Return to exam roster','Synthetic Pupil',step:-140);
    expect(find.text(result),findsNothing);
    expect(find.text('Approved recorded version 2 · Revision 4'),findsNothing);
    expect(pointReads(),4);
    await tap(t,'Synthetic Pupil','Recorded mark');
    await visible(t,find.text('Current version recorded as released'));
    expect(find.text('Review existing approved mark release'),findsNothing);
    expect(pointReads(),5);expect(api.puts,1);
  });
  testWidgets('approve-only legacy reader of current approved mark never enters release',(t)async{
    api.grants=['exams.marks.approve'];
    await openMark(t);
    await visible(t,find.text('Version 1 remains recorded as released; current version is private'));
    expect(find.text('Review existing approved mark release'),findsNothing);expect(api.puts,0);
  });
  testWidgets('split recorded-only mark remains readable but never enters release',(t)async{
    api.mode='SPLIT';
    await openMark(t);
    await visible(t,find.text('Version 1 remains recorded as released; current version is private'));
    expect(find.text('Review existing approved mark release'),findsNothing);expect(api.puts,0);
  });
  testWidgets('draft session with approved mark does not offer release',(t)async{
    api.session={..._schedule,'state':'DRAFT'};
    await openMark(t);
    await visible(t,find.text('Version 1 remains recorded as released; current version is private'));
    expect(find.text('Review existing approved mark release'),findsNothing);expect(api.puts,0);
  });
  testWidgets('unapproved current mark does not offer release',(t)async{
    api.mark={..._before,'approvedVersion':null};
    await openMark(t);
    await visible(t,find.text('Current version not approved'));
    await visible(t,find.text('Version 1 remains recorded as released; current version is private'));
    expect(find.text('Review existing approved mark release'),findsNothing);expect(api.puts,0);
  });
  testWidgets('late publish authority loss denies explicit review and no confirmation',(t)async{
    await openMark(t);
    await tap(t,'Review existing approved mark release','Check exact approved mark for release');
    api.grants=['exams.marks.approve'];
    await tap(t,'Check exact approved mark for release','The exact current approved and unreleased version or authority could not be verified. No release request was sent.');
    expect(find.text('Release reviewed mark version'),findsNothing);
    expect(find.text('Approved recorded version 2 · Revision 4'),findsNothing);
    expect(pointReads(),1);expect(api.puts,0);
  });
  testWidgets('raw relock immediately clears exact release review without any mutation',(t)async{
    await openRelease(t);
    final before=api.calls.length;
    session.suspendProtectedReads();await t.pumpAndSettle();
    expect(find.text('Approved recorded version 2 · Revision 4'),findsNothing);
    expect(find.text('Release reviewed mark version'),findsNothing);
    expect(api.calls.length,before);expect(api.puts,0);expect(t.takeException(),isNull);
  });
}
