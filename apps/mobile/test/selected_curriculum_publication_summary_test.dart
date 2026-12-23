import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember,membershipPath,anotherSchoolId;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId',_cap='$_root/curriculum-objectives/capabilities',_years='$_root/academic-years';
final _member={...activeMember,'permissions':['academics.read','curriculum_objectives.read']};
final _school=SchoolMembership.fromJson(_member);
String _id(int n)=>'0f1b742a-0fac-4a65-93c4-${n.toString().padLeft(12,'0')}';
String _classes(int n)=>'$_years/${_id(n)}/classes';
String _terms(int n)=>'$_years/${_id(n)}/terms';
String _subjects(int n)=>'$_years/${_id(n)}/subjects';
final _path='$_years/${_id(1)}/terms/${_id(21)}/classes/${_id(11)}/curriculum-objectives/selected-publication-summary';
Map<String,Object?> _year(int n)=>{'id':_id(n),'label':'Learning year $n','startsOn':'2028-01-01','endsOn':'2028-12-31'};
Map<String,Object?> _class(int n)=>{'id':_id(10+n),'yearId':_id(n),'label':'Learning class $n','section':'East'};
Map<String,Object?> _term(int n)=>{'id':_id(20+n),'label':'Term $n','startsOn':'2028-02-29','endsOn':'2028-05-31'};
Map<String,Object?> _subject(int n)=>{'id':_id(30+n),'label':'Geometry $n','code':'MATH-$n'};
Map<String,Object?> _count(int n,Object? count)=>{'subjectId':_id(30+n),'publishedObjectiveCount':count};
Map<String,Object?> _body({Object? subjects})=>{
  'schoolId':schoolId,'yearId':_id(1),'termId':_id(21),'classId':_id(11),
  'subjects':subjects??[_count(1,2),_count(2,null),_count(3,12)],
};
class _SummaryAdapter extends DirectoryAdapter{
  _SummaryAdapter(super.reply);
  String? raw;
  @override
  Future<ResponseBody> fetch(RequestOptions request,Stream<Uint8List>? data,Future<void>? cancel)async{
    if(raw==null||request.path!=_path)return super.fetch(request,data,cancel);
    requests.add(request);
    return ResponseBody.fromString(raw!,200,headers:{'content-type':['application/json'],'cache-control':['no-store']});
  }
}

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _SummaryAdapter adapter;
  late DateTime clock;
  bool denied=false,duplicate=false,disabled=false,lateLoss=false,lateDisabled=false,rotate=false;
  String? wireFault,faultPath;
  Object? raw;
  int status=200;
  Completer<void>? hold,started;
  setUp(()async{
    denied=false;duplicate=false;disabled=false;lateLoss=false;lateDisabled=false;rotate=false;
    wireFault=null;faultPath=null;raw=null;status=200;hold=null;started=null;clock=now;
    final auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==faultPath){
        if(wireFault=='cache')r.headers.set('Cache-Control','public');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
        if(wireFault=='age')r.headers.set('Age','5');
        if(wireFault=='length')r.headers.set('Content-Length','1');
        if(wireFault=='encoding')r.headers.set('Content-Encoding','br');
        if(wireFault=='range')r.headers.set('Content-Range','bytes 0-9/10');
        if(wireFault=='media')r.headers.set('Content-Type','text/html');
        if(wireFault=='oversize'){
          r.headers.set('Content-Encoding','gzip');r.headers.set('Content-Length','16385');
        }
      }
      h.next(r);
    }));
    adapter=_SummaryAdapter((r)async{
      if(r.path==membershipPath){
        expect(r.method,'GET');
        final member=denied?{..._member,'permissions':['academics.read']}:_member;
        return (200,[member,if(duplicate)member]);
      }
      if(r.path==_cap)return (disabled?403:200,{'canRead':true,'canDraft':false,'canPublish':false});
      if(r.path==_years)return (200,[_year(1),_year(2)]);
      if(r.path==_classes(1))return (200,[_class(1)]);
      if(r.path==_classes(2))return (200,[_class(2)]);
      if(r.path==_terms(1))return (200,[_term(1)]);
      if(r.path==_terms(2))return (200,[_term(2)]);
      if(r.path==_subjects(1))return (200,List.generate(51,(i)=>_subject(i+1)));
      if(r.path==_subjects(2))return (200,[_subject(100)]);
      if(r.path==_path){
        expect(r.method,'POST');
        expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
        expect(r.headers['Cache-Control'],'no-store');
        expect(r.headers['Authorization'],startsWith('Bearer '));
        expect(r.data,{'subjectIds':[_id(33),_id(31),_id(32)]});
        started?.complete();await hold?.future;
        if(lateLoss)denied=true;
        if(lateDisabled)disabled=true;
        if(rotate)clock=now.add(const Duration(seconds:280));
        return (status,raw??_body());
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<(CurriculumClass,CurriculumTerm,List<CurriculumSubject>)> known({int index=0})async{
    final year=(await directory.curriculumYears(_school))[index];
    final course=(await directory.curriculumClasses(_school,year)).single;
    final term=(await directory.curriculumTerms(_school,course)).single;
    final subjects=await directory.curriculumSubjects(_school,course,term);
    return (course,term,subjects);
  }
  Future<SelectedCurriculumPublicationSelection> selected()async{
    final (course,term,subjects)=await known();
    return SelectedCurriculumPublicationSelection.review(course,term,[subjects[2],subjects[0],subjects[1]])!;
  }
  Future<List<SelectedCurriculumPublicationCount>> read(SelectedCurriculumPublicationSelection selection,{SchoolMembership? school})=>
    directory.selectedCurriculumPublicationSummary(school??_school,selection,cancel:CancelToken());
  int gets()=>adapter.requests.where((r)=>r.path==_path).length;

  test('explicit 3 known subjects only, null distinct from zero and result follows reviewed order',()async{
    final selection=await selected();
    adapter.requests.clear();
    final result=await read(selection);
    expect(result.map((r)=>r.code),['MATH-3','MATH-1','MATH-2']);
    expect(result.map((r)=>r.publishedObjectiveCount),[12,2,null]);
    expect(result.toString(),isNot(contains(_id(31))));
    expect(adapter.requests.map((r)=>r.path),[membershipPath,_cap,_path,membershipPath,_cap]);
    expect(adapter.requests.where((r)=>r.method=='POST'),hasLength(1));
    expect(adapter.requests.where((r)=>r.path.contains('/published')||r.path.contains('/draft')),isEmpty);
  });
  test('bounds and exact immutable same-year selection before dispatch',()async{
    final (course,term,subjects)=await known();
    final other=await known(index:1);
    expect(SelectedCurriculumPublicationSelection.review(course,term,[]),isNull);
    expect(SelectedCurriculumPublicationSelection.review(course,term,subjects),isNull);
    expect(SelectedCurriculumPublicationSelection.review(course,term,subjects.take(50).toList()),isNotNull);
    expect(SelectedCurriculumPublicationSelection.review(course,term,[subjects.first,subjects.first]),isNull);
    expect(SelectedCurriculumPublicationSelection.review(course,other.$2,[subjects.first]),isNull);
    expect(SelectedCurriculumPublicationSelection.review(course,term,[other.$3.first]),isNull);
    final input=[subjects[2],subjects[0],subjects[1]];
    final reviewed=SelectedCurriculumPublicationSelection.review(course,term,input)!;
    input.clear();
    expect(reviewed.subjects,hasLength(3));
    expect(gets(),0);
  });
  test('current two effective grants and module required before and after',()async{
    final selection=await selected();
    for(final grants in [['academics.read'],['curriculum_objectives.read'],['academics.manage','curriculum_objectives.read']]){
      final unrelated=SchoolMembership.fromJson({...activeMember,'permissions':grants});
      await expectLater(read(selection,school:unrelated),failure(DirectoryFailureKind.forbidden));
    }
    denied=true;await expectLater(read(selection),failure(DirectoryFailureKind.forbidden));
    denied=false;duplicate=true;await expectLater(read(selection),throwsA(isA<DirectoryFailure>()));
    duplicate=false;disabled=true;await expectLater(read(selection),failure(DirectoryFailureKind.forbidden));
    expect(gets(),0);
    disabled=false;lateDisabled=true;
    await expectLater(read(selection),failure(DirectoryFailureKind.forbidden));
    disabled=false;lateDisabled=false;lateLoss=true;
    await expectLater(read(selection),failure(DirectoryFailureKind.forbidden));
    expect(gets(),2);
  });
  test('closed exact response, sorted unique set and strict 1–12 or explicit null',()async{
    final selection=await selected();
    for(final bad in [
      {..._body(),'schoolId':anotherSchoolId},
      {..._body(),'yearId':_id(2)},
      {..._body(),'termId':_id(22)},
      {..._body(),'classId':_id(12)},
      {..._body(),'objectives':['private text']},
      _body(subjects:[_count(1,2),_count(2,null)]),
      _body(subjects:[_count(2,null),_count(1,2),_count(3,12)]),
      _body(subjects:[_count(1,2),_count(1,null),_count(3,12)]),
      _body(subjects:[_count(1,2),_count(2,null),_count(4,12)]),
      _body(subjects:[_count(1,0),_count(2,null),_count(3,12)]),
      _body(subjects:[_count(1,-1),_count(2,null),_count(3,12)]),
      _body(subjects:[_count(1,13),_count(2,null),_count(3,12)]),
      _body(subjects:[_count(1,'2'),_count(2,null),_count(3,12)]),
      _body(subjects:[_count(1,2),{'subjectId':_id(32)},_count(3,12)]),
      _body(subjects:[{..._count(1,2),'draftId':'private'},_count(2,null),_count(3,12)]),
    ]){
      raw=bad;
      await expectLater(read(selection),failure(DirectoryFailureKind.invalidResponse));
    }
    adapter.raw='{"schoolId":"$schoolId","yearId":"${_id(1)}","termId":"${_id(21)}","classId":"${_id(11)}","subjects":[{"subjectId":"${_id(31)}","publishedObjectiveCount":2,"publishedObjectiveCount":3}]}';
    await expectLater(read(selection),failure(DirectoryFailureKind.invalidResponse));
  });
  test('private malformed wire and non200 are never authorized nulls',()async{
    final selection=await selected();
    for(final path in [_cap,_path]){
      faultPath=path;
      for(final bad in ['cache','duplicate','age','encoding','length','oversize','range','media']){
        wireFault=bad;await expectLater(read(selection),failure(DirectoryFailureKind.invalidResponse));
      }
    }
    faultPath=null;wireFault=null;
    for(final code in [206,302,400,401,403,404,409,503]){
      status=code;await expectLater(read(selection),throwsA(isA<DirectoryFailure>()));
    }
  });
  test('late bearer rotation or protected read epoch revokes observation',()async{
    final selection=await selected(),generation=session.generation;
    rotate=true;await expectLater(read(selection),failure(DirectoryFailureKind.signInRequired));
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    rotate=false;hold=Completer<void>();started=Completer<void>();
    final pending=expectLater(read(selection),throwsA(isA<DirectoryFailure>()));
    await started!.future;session.suspendProtectedReads();hold!.complete();await pending;
    expect(gets(),2);
  });
}
