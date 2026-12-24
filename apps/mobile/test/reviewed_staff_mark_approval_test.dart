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
const _mark='$_school/exam-sessions/$_exam/students/$_student/mark',_approve='$_mark/state';
const _schedule={'id':_exam,'title':'Synthetic recorded exam','examOn':'2031-03-20',
  'classLabel':'Year 7','section':'A','subjectLabel':'Mathematics','state':'PUBLISHED','maximumPoints':80};
const _before={'revision':4,'version':2,'approvedVersion':null,'releasedVersion':1,
  'status':'SCORED','points':74.50,'maximumPoints':80,'gradeLabel':'Private grade'};
const _after={'revision':5,'version':2,'approvedVersion':2,'releasedVersion':1,
  'status':'SCORED','points':74.50,'maximumPoints':80,'gradeLabel':'Private grade'};

class _ApprovalFixture implements HttpClientAdapter{
  final calls=<RequestOptions>[];
  List<String> grants=['exams.marks.approve'];
  String mode='LEGACY';
  String studentName='Synthetic Pupil';
  bool lost=false,lateLoss=false,wrongReceipt=false,hideMark=false,allowCorrection=false;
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
      if(allowCorrection){
        expect(r.path,_mark);
        expect(r.data,{'status':'SCORED','points':76.25,'expectedRevision':4});
        mark={..._before,'revision':5,'version':3,'points':76.25};
      }else{
        expect(r.path,_approve);
        expect(r.data,{'action':'APPROVE','expectedRevision':4,'version':2});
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
  late _ApprovalFixture api;
  late SchoolMembership school;
  late StaffMarkStudent student;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    api=_ApprovalFixture();
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    student=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    api.calls.clear();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedStaffRecordedMarkApproval> review()=>directory.reviewStaffRecordedMarkApproval(school,student,cancel:CancelToken());
  Future<StaffRecordedMarkApprovalOutcome> send(ReviewedStaffRecordedMarkApproval r)=>
    directory.confirmStaffRecordedMarkApproval(school,student,r,cancel:CancelToken());
  Future<StaffRecordedMarkApprovalOutcome> check(ReviewedStaffRecordedMarkApproval r)=>
    directory.checkStaffRecordedMarkApproval(school,student,r,cancel:CancelToken());

  test('exact current private mark approval increments revision but does not change version, points, prior release or grade',()async{
    final basis=await review();
    expect(basis.version,2);expect(basis.revision,4);expect(basis.maximum,'80');
    expect(basis.studentName,'Synthetic Pupil');expect(basis.points,'74.5');
    expect(basis.releasedVersion,1);expect(api.puts,0);
    final reads=api.calls.where((r)=>r.path==_mark&&r.method=='GET').length;
    expect(await send(basis),StaffRecordedMarkApprovalOutcome.recorded);
    expect(api.mark,_after);expect(api.puts,1);
    expect(api.calls.where((r)=>r.path==_mark&&r.method=='GET'),hasLength(reads+2));
    expect(await send(basis),StaffRecordedMarkApprovalOutcome.notSent);
    expect(api.calls.where((r)=>r.path==_roster),isEmpty);
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_approve]);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
  });
  test('missing existing mark, already approved, enter-only or changed mode/name all deny before approval',()async{
    api.hideMark=true;
    await expectLater(review(),throwsA(isA<DirectoryFailure>()));
    api.hideMark=false;api.mark={..._after};
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.mark={..._before};api.grants=['exams.marks.enter'];
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.grants=['exams.marks.approve'];api.mode='SPLIT';
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    api.mode='LEGACY';api.studentName='Changed identity';
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.puts,0);
  });
  test('stale current revision or changed configured maximum stops approval before PUT',()async{
    final r=await review();
    api.mark={..._before,'revision':5};
    expect(await send(r),StaffRecordedMarkApprovalOutcome.notSent);
    api.mark={..._before};api.session={..._schedule,'maximumPoints':90};
    expect(await send(r),StaffRecordedMarkApprovalOutcome.notSent);
    expect(api.puts,0);
  });
  test('uncertain approval never resends and shared exact correction fence blocks held competing intent',()async{
    api.grants=['exams.marks.approve','exams.marks.enter'];
    school=(await directory.memberships()).single;
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    student=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    final correction=await directory.reviewStaffMarkCorrection(school,student,cancel:CancelToken());
    final held=directory.prepareStaffMarkCorrection(correction,StaffRecordedMarkStatus.scored,'76.25')!;
    final r=await review();api.lost=true;
    expect(await send(r),StaffRecordedMarkApprovalOutcome.uncertain);
    expect(api.mark,_after);expect(api.puts,1);
    final prior=api.calls.length;
    expect(await directory.confirmStaffMarkCorrection(school,student,held,cancel:CancelToken()),StaffMarkCorrectionOutcome.notSent);
    expect(await send(r),StaffRecordedMarkApprovalOutcome.notSent);
    expect(api.calls.length,prior);
    expect(await check(r),StaffRecordedMarkApprovalOutcome.observed);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_approve]);
  });
  test('uncertain correction blocks held approval through same exact school exam student fence',()async{
    api.grants=['exams.marks.approve','exams.marks.enter'];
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
    expect(await send(held),StaffRecordedMarkApprovalOutcome.notSent);
    expect(api.calls.length,prior);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_mark]);
  });
  test('contradictory same-next receipt cannot become observed even if stored exact approval matches',()async{
    final r=await review();api.wrongReceipt=true;
    expect(await send(r),StaffRecordedMarkApprovalOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    final before=api.calls.length;
    expect(await check(r),StaffRecordedMarkApprovalOutcome.uncertain);
    expect(await send(r),StaffRecordedMarkApprovalOutcome.notSent);
    expect(api.calls.length,before);expect(api.puts,1);
  });
  test('later release observation cannot regress into matching earlier approval',()async{
    final r=await review();api.lost=true;
    expect(await send(r),StaffRecordedMarkApprovalOutcome.uncertain);
    api.mark={..._after,'revision':6,'releasedVersion':2};
    expect(await check(r),StaffRecordedMarkApprovalOutcome.uncertain);
    api.mark={..._after};
    expect(await check(r),StaffRecordedMarkApprovalOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(api.puts,1);
  });
  test('direct concurrent observation cannot read while approval confirmation waits',()async{
    final r=await review(),started=Completer<void>(),release=Completer<void>();
    api.started=started;api.release=release;
    final pending=send(r);
    await started.future;
    try{
      final before=api.calls.length;
      expect(await check(r),StaffRecordedMarkApprovalOutcome.uncertain);
      expect(await send(r),StaffRecordedMarkApprovalOutcome.notSent);
      expect(api.calls.length,before);
    }finally{release.complete();}
    expect(await pending,StaffRecordedMarkApprovalOutcome.recorded);
    expect(api.puts,1);
  });
  test('late approve loss after dispatch and malformed exact private envelopes fail closed',()async{
    for(final fault in ['age','coding','length']){
      api.fault=fault;
      await expectLater(review(),failure(DirectoryFailureKind.invalidResponse));
    }
    api.fault=null;
    final r=await review();api.lateLoss=true;
    expect(await send(r),StaffRecordedMarkApprovalOutcome.uncertain);
    expect(await check(r),StaffRecordedMarkApprovalOutcome.uncertain);
    expect(api.puts,1);
  });
  test('raw relock and same-generation bearer rotation clear approval evidence before new request',()async{
    final basis=await review();
    final lease=await session.access(),generation=session.generation;
    expect((await session.access(rejected:lease)).token,'access-rotated');
    expect(session.generation,generation);
    expect(basis.studentName,isNull);expect(basis.points,isNull);
    expect(await send(basis),StaffRecordedMarkApprovalOutcome.notSent);expect(api.puts,0);
  });
  test('raw relock clears approval review immediately',()async{
    final basis=await review();
    session.suspendProtectedReads();
    expect(basis.studentName,isNull);expect(basis.points,isNull);
    expect(await send(basis),StaffRecordedMarkApprovalOutcome.notSent);expect(api.puts,0);
  });
  test('explicit SPLIT recorded roster remains readable but never permits approval adapter entry',()async{
    api.mode='SPLIT';
    final exam=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    final split=(await directory.staffMarkRoster(school,exam,cancel:CancelToken())).rows.single;
    expect((await directory.staffRecordedMark(school,split,cancel:CancelToken())).version,2);
    final before=api.calls.length;
    expect(directory.canReviewStaffRecordedMarkApproval(school,split),isFalse);
    await expectLater(directory.reviewStaffRecordedMarkApproval(school,split,cancel:CancelToken()),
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


  Future<void> openApproval(WidgetTester t)async{
    await openMark(t);
    await tap(t,'Review existing mark approval','Check exact mark for approval');
    expect(pointReads(),1);expect(api.puts,0);
    await tap(t,'Check exact mark for approval','Unapproved recorded version 2 · Revision 4');
    expect(pointReads(),2);expect(api.puts,0);
  }
  testWidgets('one deliberate legacy approval uses exact version checkbox, native state CAS, fresh point and return',(t)async{
    await openApproval(t);
    final button=find.widgetWithText(FilledButton,'Approve reviewed mark version');
    await visible(t,button);
    expect(t.widget<FilledButton>(button).onPressed,isNull);expect(api.puts,0);
    await tap(t,'I confirm approving this exact current private mark version only.','Approve reviewed mark version',step:-140);
    expect(t.widget<FilledButton>(button).onPressed,isNotNull);expect(api.puts,0);
    const result='Exact private mark approval confirmed by fresh read-back. No release was requested.';
    await tap(t,'Approve reviewed mark version',result);
    expect(api.mark,_after);expect(api.puts,1);expect(pointReads(),4);
    expect(api.calls.where((r)=>r.method!='GET').map((r)=>r.path),[_approve]);
    await tap(t,'Return to exam roster','Synthetic Pupil',step:-140);
    expect(find.text(result),findsNothing);
    expect(find.text('Unapproved recorded version 2 · Revision 4'),findsNothing);
    expect(pointReads(),4);
    await tap(t,'Synthetic Pupil','Recorded mark');
    await visible(t,find.text('Current version approved'));
    await visible(t,find.text('Version 1 remains recorded as released; current version is private'));
    expect(find.text('Review existing mark approval'),findsNothing);expect(pointReads(),5);expect(api.puts,1);
  });
  testWidgets('enter-only legacy reader retains correction but has no approval entry',(t)async{
    api.grants=['exams.marks.enter'];
    await openMark(t);
    await visible(t,find.text('Review existing mark correction'));
    expect(find.text('Review existing mark approval'),findsNothing);
    expect(api.puts,0);
  });
  testWidgets('split recorded-only mark remains readable but cannot enter approval',(t)async{
    api.mode='SPLIT';
    await openMark(t);
    await visible(t,find.text('Version 1 remains recorded as released; current version is private'));
    expect(find.text('Review existing mark approval'),findsNothing);expect(api.puts,0);
  });
  testWidgets('missing current recorded mark offers no approval entry',(t)async{
    api.hideMark=true;
    await openMark(t,missing:true);
    expect(find.text('Review existing mark approval'),findsNothing);
    expect(find.text('Review existing mark correction'),findsNothing);expect(api.puts,0);
  });
  testWidgets('late current approve loss denies explicit review and leaves no confirm control',(t)async{
    await openMark(t);
    await tap(t,'Review existing mark approval','Check exact mark for approval');
    api.grants=['exams.marks.enter'];
    await tap(t,'Check exact mark for approval','The exact current unapproved mark or authority could not be verified. No approval request was sent.');
    expect(find.text('Approve reviewed mark version'),findsNothing);
    expect(find.text('Unapproved recorded version 2 · Revision 4'),findsNothing);
    expect(pointReads(),1);expect(api.puts,0);
  });
  testWidgets('raw relock immediately clears exact mark approval review without any mutation',(t)async{
    await openApproval(t);
    final before=api.calls.length;
    session.suspendProtectedReads();await t.pumpAndSettle();
    expect(find.text('Unapproved recorded version 2 · Revision 4'),findsNothing);
    expect(find.text('Approve reviewed mark version'),findsNothing);
    expect(api.calls.length,before);expect(api.puts,0);expect(t.takeException(),isNull);
  });
}
