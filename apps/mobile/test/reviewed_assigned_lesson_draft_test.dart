import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assigned_classes_test.dart' show firstAssignment, membershipPath,myClassesPath,staffMember;
import 'assigned_timetable_test.dart' show earlyTerm,firstTable,mathematics,termsPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grant='lesson_plans.assigned',_date='2028-02-28',_today='2028-02-21',_zone='Asia/Kolkata';
final _member={...staffMember,'permissions':[_grant]};
final _school=SchoolMembership.fromJson(_member);
final _path='$firstTable/${mathematics['id']}/lesson-plans/$_date';
final _context='$_path/context';
String _snapshotId(int revision)=>'aa830000-0000-4000-8000-${revision.toString().padLeft(12,'0')}';

Map<String,Object?> _saved(int revision,String objective,List<Object?> activities,String? wrap)=>
    {'snapshotId':_snapshotId(revision),'revision':revision,'lessonOn':_date,'plannedTimezone':_zone,
      'objective':objective,'activities':activities,'wrapUp':wrap};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  late DateTime clock;
  bool denied=false,duplicate=false,unassigned=false,closed=false,canDraft=true,
    lost=false,wrongReceipt=false,lateLoss=false,rotateAfter=false,normalizedDiff=false;
  String schoolDay=_today,zone=_zone;
  String? wireFault;
  Map<String,Object?>? saved;
  Map<String,Object?>? submitted;
  int puts=0;

  setUp(()async{
    denied=false;duplicate=false;unassigned=false;closed=false;canDraft=true;
    lost=false;wrongReceipt=false;lateLoss=false;rotateAfter=false;normalizedDiff=false;
    schoolDay=_today;zone=_zone;wireFault=null;saved=null;submitted=null;puts=0;clock=now;
    final auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_path||r.requestOptions.path==_context){
        if(r.statusCode==404)r.headers.set('Content-Type','application/problem+json');
        if(r.statusCode==200&&(r.requestOptions.path==_context||r.requestOptions.method=='PUT')){
          if(wireFault!='markerOld'&&!(wireFault=='receiptMarkerOld'&&r.requestOptions.method=='PUT')){
            r.headers.set('X-Eduverse-Lesson-Write-Scope',wireFault=='markerWrong'
              ?'original-v2':wireFault=='markerDuplicate'?['original-v1','original-v1']:'original-v1');
          }
        }
        if(wireFault=='cache')r.headers.set('Cache-Control','public');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
        if(wireFault=='age')r.headers.set('Age','8');
        if(wireFault=='length')r.headers.set('Content-Length','1');
        if(wireFault=='encoding')r.headers.set('Content-Encoding','br');
        if(wireFault=='range')r.headers.set('Content-Range','bytes 0-9/10');
        if(wireFault=='missingMedia'&&r.statusCode==404)r.headers.set('Content-Type','application/json');
      }
      h.next(r);
    }));
    api=DirectoryAdapter((r){
      if(r.path==membershipPath){
        return (200,[denied?{..._member,'permissions':['academics.read','lesson_plans.draft']}:_member,
          if(duplicate)_member]);
      }
      if(r.path==myClassesPath)return (200,unassigned?[]:[firstAssignment]);
      if(r.path==termsPath)return (200,[earlyTerm]);
      if(r.path==firstTable)return (200,[mathematics]);
      if(r.path==_context){
        expect(r.method,'GET');
        expect(r.queryParameters,{'originalAssignmentOnly':'true'});
        return (200,{'lessonOn':_date,'startsAt':mathematics['startsAt'],
          'endsAt':mathematics['endsAt'],'timezone':zone,'schoolToday':schoolDay,
          'classLabel':firstAssignment['label'],'subjectLabel':mathematics['subjectLabel'],
          'closed':closed,'canDraft':canDraft});
      }
      if(r.path==_path){
        expect(r.queryParameters,{'originalAssignmentOnly':'true'});
        expect(r.followRedirects,isFalse);
        if(r.method=='GET'){
          return saved==null?(404,{'type':'about:blank','title':'Not Found','status':404}):(200,saved);
        }
        expect(r.method,'PUT');
        puts++;
        final raw=r.data is String?jsonDecode(r.data as String):r.data;
        final body=Map<String,Object?>.from(raw as Map);
        submitted=body;
        expect(body['expectedRevision'],saved?['revision']??0);
        expect(body['expectedSchoolDay'],schoolDay);
        expect(body['expectedTimezone'],zone);
        final next=(body['expectedRevision'] as int)+1;
        saved=_saved(next,normalizedDiff?'Café':body['objective'] as String,
          body['activities'] as List<Object?>,body['wrapUp'] as String?);
        if(lateLoss)denied=true;
        if(rotateAfter)clock=now.add(const Duration(seconds:280));
        return lost?(503,null):(200,{'snapshotId':wrongReceipt?_snapshotId(next+10):_snapshotId(next),'revision':next});
      }
      return (404,null);
    });
    dio.httpClientAdapter=api;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});

  Future<(AssignedClass,AssignedLessonDate)> select() async {
    final assigned=(await directory.myClasses(_school)).single;
    final term=(await directory.assignedTimetableTerms(_school,assigned)).single;
    final period=(await directory.assignedWeeklyTimetable(_school,assigned,term)).single;
    return (assigned,AssignedLessonDate.review(term,period,_date)!);
  }
  Future<ReviewedAssignedLessonDraft> review((AssignedClass,AssignedLessonDate) row)=>
      directory.reviewAssignedLessonDraft(_school,row.$1,row.$2,cancel:CancelToken());
  ReviewedAssignedLessonIntent intent(ReviewedAssignedLessonDraft r,{String title=' Neutral group objective. '})=>
      directory.prepareAssignedLessonDraft(r,title,[' Compare examples. '],' ')!;
  Future<ReviewedLessonDraftOutcome> send((AssignedClass,AssignedLessonDate) row,ReviewedAssignedLessonIntent i)=>
      directory.confirmAssignedLessonDraft(_school,row.$1,row.$2,i,cancel:CancelToken());

  test('first exact reviewed original draft keeps no roster or curriculum writes; subsequent revised review only',()async{
    final row=await select();
    final first=await review(row);
    expect(first.revision,0);
    expect(first.content,isNull);
    final prepared=intent(first),staleHeld=intent(first,title:'Different held text');
    expect(prepared.content.objective,'Neutral group objective.');
    expect(prepared.content.activities,['Compare examples.']);
    expect(prepared.content.wrapUp,isNull);
    expect(puts,0);
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.recorded);
    expect(submitted,{'expectedRevision':0,'expectedSchoolDay':_today,
      'expectedTimezone':_zone,'objective':'Neutral group objective.',
      'activities':['Compare examples.'],'wrapUp':null});
    expect(await send(row,staleHeld),ReviewedLessonDraftOutcome.notSent);
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.notSent);
    expect(puts,1);
    final revised=await review(row);
    expect(revised.revision,1);
    expect(revised.content?.objective,'Neutral group objective.');
    expect(await send(row,intent(revised,title:'Updated group objective.')),ReviewedLessonDraftOutcome.recorded);
    expect(puts,2);
    expect(saved?['revision'],2);
    expect(api.requests.where((r)=>r.method!='GET').every((r)=>r.method=='PUT'&&r.path==_path),isTrue);
    expect(api.requests.where((r)=>r.path.contains('/attendance')||r.path.contains('/students')||
      r.path.contains('/curriculum-objectives')),isEmpty);
  });

  test('plain text, one through eight activities, malformed unicode and links are rejected before review',(){
    expect(reviewAssignedLessonContent('', ['Activity'],'') ,isNull);
    expect(reviewAssignedLessonContent('Objective',[],'') ,isNull);
    expect(reviewAssignedLessonContent('Objective',List.filled(9,'Activity'),'') ,isNull);
    expect(reviewAssignedLessonContent('Objective',[''],'') ,isNull);
    expect(reviewAssignedLessonContent('Objective',['One\nTwo'],'') ,isNull);
    expect(reviewAssignedLessonContent('Objective',['https://example.test'],'') ,isNull);
    expect(reviewAssignedLessonContent('Objective',['Activity'],String.fromCharCode(0xd800)),isNull);
    expect(reviewAssignedLessonContent('Objective',['Activity'],'Résumé')?.wrapUp,'Résumé');
    expect(puts,0);
  });

  test('original authority, duplicate membership, assignment and current native canDraft are mandatory',()async{
    final row=await select();
    denied=true;
    await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
    denied=false;duplicate=true;
    await expectLater(review(row),throwsA(isA<DirectoryFailure>()));
    duplicate=false;unassigned=true;
    await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
    unassigned=false;closed=true;
    await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
    closed=false;canDraft=false;
    await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
    expect(puts,0);
  });

  test('stale context, changed exact snapshot or current grant does not send',()async{
    final row=await select();
    final first=intent(await review(row));
    schoolDay='2028-02-22';
    expect(await send(row,first),ReviewedLessonDraftOutcome.notSent);
    schoolDay=_today;
    final second=intent(await review(row));
    saved=_saved(1,'Intervening plan',['Intervening example'],null);
    expect(await send(row,second),ReviewedLessonDraftOutcome.notSent);
    final third=intent(await review(row));
    denied=true;
    expect(await send(row,third),ReviewedLessonDraftOutcome.notSent);
    expect(puts,0);
  });

  test('strict no-store complete envelopes, including native missing-pointer problem, before authoring',()async{
    final row=await select();
    for(final bad in ['cache','duplicate','age','encoding','length','range','missingMedia','markerOld','markerWrong','markerDuplicate']){
      wireFault=bad;
      await expectLater(review(row),failure(DirectoryFailureKind.invalidResponse));
    }
    wireFault=null;
    expect((await review(row)).revision,0);
    expect(puts,0);
  });

  test('lost save response stays unresolved across view reopening and foreground relock; no automatic resend',()async{
    final row=await select(),draft=await review(row);
    final prepared=intent(draft);
    lost=true;
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.uncertain);
    expect(puts,1);
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.notSent);
    expect(directory.prepareAssignedLessonDraft(draft,'Other',['Activity'],''),isNull);
    await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    final reopened=await select();
    await expectLater(review(reopened),failure(DirectoryFailureKind.forbidden));
    expect(puts,1);
  });

  test('wrong immutable receipt is uncertain even when an exact current revision exists',()async{
    final row=await select(),prepared=intent(await review(row));
    wrongReceipt=true;
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.uncertain);
    expect(puts,1);
    await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
  });

  test('native normalized text mismatch is not exact confirmation',()async{
    final row=await select(),prepared=intent(await review(row),title:'Cafe\u0301');
    normalizedDiff=true;
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.uncertain);
    expect(saved?['objective'],'Café');
    expect(puts,1);
  });

  test('late current original role loss after mutation rejects receipt',()async{
    final row=await select(),prepared=intent(await review(row));
    lateLoss=true;
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.uncertain);
    expect(puts,1);
  });

  test('same generation bearer refresh after mutation cannot confirm prior bearer result',()async{
    final row=await select(),prepared=intent(await review(row));
    final generation=session.generation;
    rotateAfter=true;
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.uncertain);
    expect((await session.access()).token,'access-rotated');
    expect(session.generation,generation);
    expect(puts,1);
  });
  test('absent scoped receipt marker after dispatch is uncertain, old server context never sends',()async{
    final row=await select();
    wireFault='markerOld';
    await expectLater(review(row),failure(DirectoryFailureKind.invalidResponse));
    expect(puts,0);
    wireFault=null;
    final prepared=intent(await review(row));
    wireFault='receiptMarkerOld';
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.uncertain);
    expect(puts,1);
    expect(await send(row,prepared),ReviewedLessonDraftOutcome.notSent);
  });

}
