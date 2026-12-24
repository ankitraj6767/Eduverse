import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,FilledButton;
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
const _mark='$_school/exam-sessions/$_exam/students/$_student/mark';
const _schedule={'id':_exam,'title':'Synthetic recorded exam','examOn':'2031-03-20',
  'classLabel':'Year 7','section':'A','subjectLabel':'Mathematics','state':'PUBLISHED','maximumPoints':80};
const _before={'revision':4,'version':2,'approvedVersion':2,'releasedVersion':1,
  'status':'SCORED','points':74.50,'maximumPoints':80,'gradeLabel':'Private grade'};
const _after={'revision':5,'version':3,'approvedVersion':null,'releasedVersion':1,
  'status':'SCORED','points':76.25,'maximumPoints':80,'gradeLabel':'Private grade'};

class _CorrectionFixture implements HttpClientAdapter{
  final calls=<RequestOptions>[];
  List<String> grants=['exams.marks.enter'];
  String mode='LEGACY';
  String studentName='Synthetic Pupil';
  bool lost=false,lateLoss=false,wrongReceipt=false,hideMark=false;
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
      expect(r.path,_mark);expect(r.queryParameters,isEmpty);
      expect(r.data,{'status':'SCORED','points':76.25,'expectedRevision':4});
      expect(mark,_before);
      mark={..._after};
      started?.complete();
      if(release!=null)await release!.future;
      if(lateLoss)grants=['exams.marks.approve'];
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
  late _CorrectionFixture api;
  late SchoolMembership school;
  late StaffMarkStudent student;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    api=_CorrectionFixture();
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    student=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    api.calls.clear();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedStaffMarkCorrection> review()=>directory.reviewStaffMarkCorrection(school,student,cancel:CancelToken());
  StaffMarkCorrectionIntent intent(ReviewedStaffMarkCorrection basis)=>
    directory.prepareStaffMarkCorrection(basis,StaffRecordedMarkStatus.scored,'76.25')!;
  Future<StaffMarkCorrectionOutcome> send(StaffMarkCorrectionIntent i)=>
    directory.confirmStaffMarkCorrection(school,student,i,cancel:CancelToken());
  Future<StaffMarkCorrectionOutcome> check(StaffMarkCorrectionIntent i)=>
    directory.checkStaffMarkCorrection(school,student,i,cancel:CancelToken());

  test('known existing version and distinct CAS revision, canonical decimal and one new private version',()async{
    final basis=await review();
    expect(basis.version,2);expect(basis.revision,4);expect(basis.maximum,'80');
    expect(basis.studentName,'Synthetic Pupil');expect(basis.points,'74.5');
    expect(basis.approved,isTrue);expect(basis.releasedVersion,1);
    expect(directory.prepareStaffMarkCorrection(basis,StaffRecordedMarkStatus.scored,'74.50'),isNull);
    for(final bad in ['','-1','01','5.123','81','1e1',' 1','1\n']){
      expect(directory.prepareStaffMarkCorrection(basis,StaffRecordedMarkStatus.scored,bad),isNull);
    }
    expect(directory.prepareStaffMarkCorrection(basis,StaffRecordedMarkStatus.scored,'0'),isNotNull);
    expect(directory.prepareStaffMarkCorrection(basis,StaffRecordedMarkStatus.scored,'80.00'),isNotNull);
    expect(directory.prepareStaffMarkCorrection(basis,StaffRecordedMarkStatus.absent,'1'),isNull);
    expect(directory.prepareStaffMarkCorrection(basis,StaffRecordedMarkStatus.exempt,''),isNotNull);
    final i=intent(basis);
    expect(api.puts,0);
    final reads=api.calls.where((r)=>r.path==_mark&&r.method=='GET').length;
    expect(await send(i),StaffMarkCorrectionOutcome.recorded);
    expect(api.mark,_after);expect(api.puts,1);
    expect(api.calls.where((r)=>r.path==_mark&&r.method=='GET'),hasLength(reads+2));
    expect(await send(i),StaffMarkCorrectionOutcome.notSent);
    expect(api.calls.where((r)=>r.path==_roster),isEmpty);
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_mark]);
  });
  test('no existing mark, missing enter or changed roster mode/name denies without mutation',()async{
    api.hideMark=true;
    await expectLater(review(),throwsA(isA<DirectoryFailure>()));
    api.hideMark=false;api.grants=['exams.marks.approve'];
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.grants=['exams.marks.enter'];api.mode='SPLIT';
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.mode='LEGACY';api.studentName='Changed identity';
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.puts,0);
  });
  test('stale current revision or changed configured maximum stops confirmation before PUT',()async{
    final i=intent(await review());
    api.mark={..._before,'revision':5};
    expect(await send(i),StaffMarkCorrectionOutcome.notSent);
    api.mark={..._before};api.session={..._schedule,'maximumPoints':90};
    expect(await send(i),StaffMarkCorrectionOutcome.notSent);
    expect(api.puts,0);
  });
  test('uncertain one recorded correction uses exact GET only; held stale intent and reopen fenced',()async{
    final basis=await review(),i=intent(basis),held=intent(basis);
    api.lost=true;
    expect(await send(i),StaffMarkCorrectionOutcome.uncertain);
    expect(api.mark,_after);expect(api.puts,1);
    expect(await send(held),StaffMarkCorrectionOutcome.notSent);
    expect(await send(i),StaffMarkCorrectionOutcome.notSent);
    expect(await check(i),StaffMarkCorrectionOutcome.observed);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_mark]);
  });
  test('contradictory same-next receipt does not become observed even if current exact record matches',()async{
    final i=intent(await review());api.wrongReceipt=true;
    expect(await send(i),StaffMarkCorrectionOutcome.uncertain);
    expect(i.mayCheck,isFalse);
    final before=api.calls.length;
    expect(await check(i),StaffMarkCorrectionOutcome.uncertain);
    expect(await send(i),StaffMarkCorrectionOutcome.notSent);
    expect(api.calls.length,before);expect(api.puts,1);
  });
  test('later approval revision prevents regression into matching observed private outcome',()async{
    final i=intent(await review());api.lost=true;
    expect(await send(i),StaffMarkCorrectionOutcome.uncertain);
    api.mark={..._after,'revision':6,'approvedVersion':3};
    expect(await check(i),StaffMarkCorrectionOutcome.uncertain);
    api.mark={..._after};
    expect(await check(i),StaffMarkCorrectionOutcome.uncertain);
    expect(i.mayCheck,isFalse);expect(api.puts,1);
  });
  test('concurrent direct observation cannot read while correction confirmation waits',()async{
    final i=intent(await review()),started=Completer<void>(),release=Completer<void>();
    api.started=started;api.release=release;
    final pending=send(i);
    await started.future;
    try{
      final before=api.calls.length;
      expect(await check(i),StaffMarkCorrectionOutcome.uncertain);
      expect(await send(i),StaffMarkCorrectionOutcome.notSent);
      expect(api.calls.length,before);
    }finally{release.complete();}
    expect(await pending,StaffMarkCorrectionOutcome.recorded);
    expect(api.puts,1);
  });
  test('late enter loss after dispatch and malformed exact private envelopes fail closed',()async{
    for(final fault in ['age','coding','length']){
      api.fault=fault;
      await expectLater(review(),failure(DirectoryFailureKind.invalidResponse));
    }
    api.fault=null;
    final i=intent(await review());api.lateLoss=true;
    expect(await send(i),StaffMarkCorrectionOutcome.uncertain);
    expect(await check(i),StaffMarkCorrectionOutcome.uncertain);
    expect(api.puts,1);
  });
  test('raw relock and same-generation bearer rotation clear correction evidence before any new request',()async{
    final basis=await review(),i=intent(basis);
    final lease=await session.access(),generation=session.generation;
    expect((await session.access(rejected:lease)).token,'access-rotated');
    expect(session.generation,generation);
    expect(basis.studentName,isNull);expect(basis.points,isNull);expect(i.points,isNull);
    expect(await send(i),StaffMarkCorrectionOutcome.notSent);expect(api.puts,0);
  });
  test('raw relock clears review and proposed score immediately',()async{
    final basis=await review(),i=intent(basis);
    session.suspendProtectedReads();
    expect(basis.studentName,isNull);expect(basis.points,isNull);expect(i.points,isNull);
    expect(await send(i),StaffMarkCorrectionOutcome.notSent);expect(api.puts,0);
  });

  test('explicit SPLIT recorded roster remains readable but cannot enter correction adapter',()async{
    api.mode='SPLIT';
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    final split=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    expect((await directory.staffRecordedMark(school,split,cancel:CancelToken())).version,2);
    final before=api.calls.length;
    expect(directory.canReviewStaffMarkCorrection(school,split),isFalse);
    await expectLater(directory.reviewStaffMarkCorrection(school,split,cancel:CancelToken()),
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
  Future<void> openMark(WidgetTester t)async{
    await t.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await t.pumpAndSettle();
    await tap(t,activeMember['displayName']! as String,'School tools · Read only');
    await tap(t,'Read recorded exam marks','Synthetic recorded exam');
    await tap(t,'Synthetic recorded exam','Synthetic Pupil');
    await tap(t,'Synthetic Pupil','Recorded mark');
    await visible(t,find.text('Version 2 · Scored'));
    expect(pointReads(),1);
    expect(api.puts,0);
  }

  Future<void> openReview(WidgetTester t)async{
    await openMark(t);
    await tap(t,'Review existing mark correction','Check exact existing mark for correction');
    expect(pointReads(),1);expect(api.puts,0);
    await tap(t,'Check exact existing mark for correction','Recorded version 2 · Revision 4');
    expect(pointReads(),2);expect(api.puts,0);
  }

  testWidgets('one deliberate legacy existing mark correction, exact current evidence, fresh return and native CAS',(t)async{
    await openReview(t);
    await tap(t,'Scored','Review exact mark correction');
    final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Proposed points');
    await t.enterText(await visible(t,field),'76.25');await t.pump();
    await tap(t,'Review exact mark correction','Proposed points: 76.25');
    final button=find.widgetWithText(FilledButton,'Save reviewed mark correction');
    await visible(t,button);
    expect(t.widget<FilledButton>(button).onPressed,isNull);expect(api.puts,0);
    await tap(t,'I confirm saving one new private version of this exact recorded mark.','Save reviewed mark correction',step:-140);
    expect(t.widget<FilledButton>(button).onPressed,isNotNull);expect(api.puts,0);
    const recorded='Exact new private mark version confirmed by fresh read-back. Nothing was approved or released.';
    await tap(t,'Save reviewed mark correction',recorded);
    expect(api.mark,_after);expect(api.puts,1);expect(pointReads(),4);
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_mark]);
    await tap(t,'Return to exam roster','Synthetic Pupil',step:-140);
    expect(find.text('Proposed points: 76.25'),findsNothing);
    expect(find.text(recorded),findsNothing);expect(pointReads(),4);
    await tap(t,'Synthetic Pupil','Recorded mark');
    await visible(t,find.text('Version 3 · Scored'));
    expect(pointReads(),5);expect(api.puts,1);
  });
  testWidgets('split recorded-only mode never exposes correction entry',(t)async{
    // A known exact SPLIT row is deliberately outside this mutation lane.
    api.mode='SPLIT';
    await openMark(t);
    await visible(t,find.text('Version 1 remains recorded as released; current version is private'));
    expect(find.text('Review existing mark correction'),findsNothing);
    expect(api.puts,0);
  });
  testWidgets('approve-only legacy reader still sees exact private mark but cannot enter correction',(t)async{
    api.grants=['exams.marks.approve'];
    await openMark(t);
    await visible(t,find.text('Version 1 remains recorded as released; current version is private'));
    expect(find.text('Review existing mark correction'),findsNothing);
    expect(api.puts,0);
  });
  testWidgets('raw relock immediately removes reviewed current mark and potential correction',(t)async{
    await openReview(t);
    await tap(t,'Scored','Review exact mark correction');
    final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Proposed points');
    await t.enterText(await visible(t,field),'76.25');await t.pump();
    await tap(t,'Review exact mark correction','Proposed points: 76.25');
    final before=api.calls.length;
    session.suspendProtectedReads();await t.pumpAndSettle();
    expect(find.text('Proposed points: 76.25'),findsNothing);
    expect(find.text('Recorded version 2 · Revision 4'),findsNothing);
    expect(find.text('Save reviewed mark correction'),findsNothing);
    expect(api.calls.length,before);expect(api.puts,0);expect(t.takeException(),isNull);
  });
}
