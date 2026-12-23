import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember,membershipPath,otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _base='/api/v1/schools/$schoolId';
const _years='$_base/academic-years',_cap='$_base/academic-rollover/capabilities';
const _grants=['academic_rollover.preview','academics.manage','academics.read','students.read'];
final _member={...activeMember,'permissions':_grants};
String _id(int n)=>'d1ac5d01-0000-4000-8000-${n.toString().padLeft(12,'0')}';
String _classes(int n)=>'$_years/${_id(n)}/classes';
final _roster='${_classes(1)}/${_id(11)}/students';
final _selected='${_classes(1)}/${_id(11)}/rollover-preview/selected';
Map<String,Object?> _year(int n)=>{'id':_id(n),'label':'Year $n',
  'startsOn':n==1?'2026-06-01':'2027-06-01','endsOn':n==1?'2027-05-31':'2028-05-31'};
Map<String,Object?> _course(int n)=>{'id':_id(n+10),'yearId':_id(n),'label':'Class $n','section':'A'};
Map<String,Object?> _student(int n)=>{'id':_id(n+30),'studentNumber':'S-$n','displayName':'Synthetic learner $n'};
Map<String,Object?> _counts()=>{'total':2,'readyNewPlacement':1,'readyExistingTargetPlacement':0,
  'alreadyPromoted':0,'otherPromotion':1,'targetClassConflict':0,'targetNotNextYear':0};
Map<String,Object?> _result()=>{'schoolId':schoolId,'sourceYearId':_id(1),'sourceClassId':_id(11),
  'targetYearId':_id(2),'targetClassId':_id(12),'schoolDay':'2027-05-31','policy':'manual-next-year-v1',
  'targetIsNextYear':true,'rows':[{'studentId':_id(31),'reason':'READY_NEW_PLACEMENT'},
    {'studentId':_id(33),'reason':'OTHER_PROMOTION'}],'counts':_counts()};
class _Adapter extends DirectoryAdapter {
  _Adapter(super.reply);
  String? raw;
  @override
  Future<ResponseBody> fetch(RequestOptions options,Stream<Uint8List>? data,Future<void>? cancel)async{
    requests.add(options);
    final (status,body)=await reply(options);
    return ResponseBody.fromString(options.path==_selected&&raw!=null?raw!:jsonEncode(body),
      status,headers:{'content-type':['application/json'],'cache-control':['no-store']});
  }
}
void main(){
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late _Adapter adapter;
  late DateTime clock;
  late bool revoke,rename,missing,lateRevoke,lateMissing,lateRotate,duplicate;
  Object? result;
  final school=SchoolMembership.fromJson(_member);
  setUp(()async{
    clock=now;revoke=false;rename=false;missing=false;lateRevoke=false;lateMissing=false;lateRotate=false;duplicate=false;result=null;
    final auth=FakeAuth()..onRefresh=(_)=>issued('rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    adapter=_Adapter((r){
      if(r.path==membershipPath){
        return (200,[revoke?{..._member,'permissions':['students.read']}:_member,if(duplicate)_member]);
      }
      if(r.path==_cap)return (200,{'enabled':true});
      if(r.path==_years)return (200,[_year(1),_year(2)]);
      if(r.path==_classes(1))return (200,[_course(1)]);
      if(r.path==_classes(2))return (200,[rename?{..._course(2),'label':'Changed'}:_course(2)]);
      if(r.path==_roster){
        expect(r.method,'GET');expect(r.queryParameters,{'limit':50});
        return (200,[_student(1),_student(2),if(!missing)_student(3)]);
      }
      if(r.path==_selected){
        expect(r.method,'POST');expect(r.queryParameters,isEmpty);
        expect(r.data,{'targetYearId':_id(2),'targetClassId':_id(12),'studentIds':[_id(31),_id(33)]});
        expect(r.followRedirects,isFalse);
        if(lateRevoke)revoke=true;
        if(lateMissing)missing=true;
        if(lateRotate)clock=now.add(const Duration(seconds:280));
        return (200,result??_result());
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<RolloverSelection> select()async{
    final years=await directory.rolloverYears(school);
    final source=(await directory.rolloverClasses(school,years.first)).single;
    final target=(await directory.rolloverClasses(school,years.last)).single;
    return RolloverSelection.review(source,target)!;
  }
  Future<SelectedRolloverRoster> load(RolloverSelection selection)=>
    directory.selectedRolloverRoster(school,selection,cancel:CancelToken());
  Future<SelectedRolloverObservation> preview(SelectedRolloverRoster roster,
      [List<SelectedRolloverLearner>? items])=>directory.selectedRolloverPreview(
    school,roster,items??[roster.learners.last,roster.learners.first],cancel:CancelToken());
  int posts()=>adapter.requests.where((r)=>r.path==_selected).length;
  test('explicit selected existing first-page scope, ordered exact response and no mutation or unselected data',()async{
    final selection=await select();
    expect(adapter.requests.where((r)=>r.path==_roster||r.path==_selected),isEmpty);
    final roster=await load(selection);
    expect(roster.learners.map((r)=>r.label),['Synthetic learner 1','Synthetic learner 2','Synthetic learner 3']);
    expect(posts(),0);
    final observed=await preview(roster);
    expect(observed.schoolDay,DateTime.utc(2027,5,31));
    expect(observed.targetIsNextYear,isTrue);
    expect(observed.rows.map((r)=>r.reason),[RecordedLearnerRolloverReason.otherPromotion,RecordedLearnerRolloverReason.sourcePlacementOnly]);
    expect(observed.rows.map((r)=>r.label),['Synthetic learner 3','Synthetic learner 1']);
    expect(observed.rows.toString(),isNot(contains(_id(31))));
    expect(posts(),1);
    expect(adapter.requests.where((r)=>r.path==_roster),hasLength(3));
    expect(adapter.requests.where((r)=>r.method!='GET'),hasLength(1));
    expect(adapter.requests.every((r)=>r.headers['Authorization'] is String),isTrue);
  });
  test('empty duplicate foreign selection and changed exact current scope stop before selected POST',()async{
    final selection=await select(),roster=await load(selection);
    final forbidden=failure(DirectoryFailureKind.forbidden);
    await expectLater(preview(roster,[]),forbidden);
    await expectLater(preview(roster,[roster.learners.first,roster.learners.first]),forbidden);
    final another=await load(selection);
    await expectLater(preview(roster,[another.learners.first]),forbidden);
    final other=SchoolMembership.fromJson({...otherMember,'permissions':_grants});
    await expectLater(directory.selectedRolloverRoster(other,selection,cancel:CancelToken()),forbidden);
    rename=true;
    await expectLater(preview(roster),throwsA(RolloverPreviewIssue.changedSelection));
    rename=false;missing=true;
    await expectLater(preview(roster),forbidden);
    missing=false;duplicate=true;
    await expectLater(preview(roster),throwsA(isA<DirectoryFailure>()));
    duplicate=false;revoke=true;
    await expectLater(preview(roster),forbidden);
    expect(posts(),0);
  });
  test('partial, foreign, duplicate, mismatched count, unknown reason and malformed private result fail closed',()async{
    final roster=await load(await select());
    final invalid=failure(DirectoryFailureKind.invalidResponse);
    for(final bad in [
      {..._result(),'schoolId':_id(9)},
      {..._result(),'targetClassId':_id(19)},
      {..._result(),'rows':[{'studentId':_id(31),'reason':'READY_NEW_PLACEMENT'}]},
      {..._result(),'rows':[{'studentId':_id(31),'reason':'READY_NEW_PLACEMENT'},
        {'studentId':_id(31),'reason':'OTHER_PROMOTION'}]},
      {..._result(),'rows':[{'studentId':_id(31),'reason':'NEW_RULE'},
        {'studentId':_id(33),'reason':'OTHER_PROMOTION'}]},
      {..._result(),'counts':{..._counts(),'readyNewPlacement':0,'otherPromotion':2}},
      {..._result(),'targetIsNextYear':false},
      {..._result(),'snapshot':'unrequested'},
    ]){
      result=bad;await expectLater(preview(roster),invalid);
    }
    result=null;adapter.raw=jsonEncode(_result()).replaceFirst('"total":2','"total":2,"total":2');
    await expectLater(preview(roster),invalid);
  });
  test('current role and exact selected roster after observation, same-generation bearer rotation or relock withhold rows',()async{
    final roster=await load(await select());
    lateRevoke=true;
    await expectLater(preview(roster),failure(DirectoryFailureKind.forbidden));
    lateRevoke=false;revoke=false;lateMissing=true;
    await expectLater(preview(roster),failure(DirectoryFailureKind.forbidden));
    lateMissing=false;missing=false;
    final generation=session.generation;
    lateRotate=true;
    await expectLater(preview(roster),failure(DirectoryFailureKind.signInRequired));
    expect(session.generation,generation);
    expect((await session.access()).token,'rotated');
    lateRotate=false;
    await expectLater(preview(roster),failure(DirectoryFailureKind.forbidden));
    session.suspendProtectedReads();
    await expectLater(preview(roster),throwsA(isA<DirectoryFailure>()));
    expect(posts(),3);
  });
}
