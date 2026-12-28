import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, SizedBox;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId',_membership='/api/v1/me/schools';
const _year='c33f0baa-5d2d-4430-861a-e864231b1a95',_class='b12efd11-35a6-41ff-9cd0-123456789123';
const _years='$_root/academic-years',_brand='$_root/branding',_modules='$_root/modules',
  _home='$_root/website/homepage',_campus='$_root/campuses',
  _fees='$_root/fee-plans',_grading='$_root/exam-grading-scales',_profile='$_root/institution-profile',
  _programs='$_root/website/pages/academic-programs/draft',
  _pipelines='$_root/admission-pipelines',_forms='$_root/admission-forms';
const _yearRow={'id':_year,'label':'Review year','startsOn':'2028-01-01','endsOn':'2028-12-31'};
final _grants=['academics.manage','academics.read','schools.brand.configure','schools.modules.manage',
  'campuses.directory.manage','campuses.directory.read','website.homepage.draft'];
void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  late DateTime clock;
  late List<String> grants;
  bool failedBrand=false,duplicateYear=false,loseCampus=false;
  Completer<(int,Object?)>? heldBrand,heldModules,heldSubjects,heldGrading,heldProfile;
  late Map<String,Object?> profile;
  late bool profileEnabled,programsEnabled,programsNoStore,programsPeerGrant;
  late Map<String,Object?> programs;
  Completer<(int,Object?)>? heldPrograms;
  late List<Map<String,Object?>> feeRows,gradeRows,moduleRows,pipelineRows,formRows;
  late int formsStatus;
  late bool formsNoStore;
  Completer<(int,Object?)>? heldForms;
  Completer<void>? laterStarted;
  setUp(()async{
    clock=now;grants=[..._grants];failedBrand=false;duplicateYear=false;loseCampus=false;heldBrand=null;heldModules=null;heldSubjects=null;laterStarted=null;
    heldGrading=null;heldProfile=null;profileEnabled=true;
    heldPrograms=null;programsEnabled=true;programsNoStore=true;programsPeerGrant=false;
    heldForms=null;formsStatus=200;formsNoStore=true;
    pipelineRows=[{'id':_class,'label':'Private pipeline definition','createdAt':'2028-01-01T09:00:00Z'}];
    formRows=[{'id':_year,'pipelineId':_class,'formKey':'fictional-intake','title':'Private form definition',
      'guidance':'Private setup wording','questions':[{'key':'sample','label':'Private question wording',
        'required':true,'options':['Private choice one','Private choice two']}],'enabled':true,'revision':1}];
    programs={'revision':7,'draft':{'title':'Fictional private program review','blocks':[
      {'kind':'OVERVIEW','heading':'Private overview','body':'Fictional school overview'},
      {'kind':'PROGRAMS','heading':'Private programs','items':[{'title':'B.Tech','summary':'Fictional private program summary'}]},
    ]}};
    profile={'schoolId':schoolId,'revision':1,'institutionCategory':'K12','curriculumFramework':'CBSE'};
    feeRows=[{'id':_class,'yearId':_year,'classId':null,'label':'Private fee label',
      'currency':'INR','currencyMinorDigits':2,'published':false,'revision':0}];
    gradeRows=[{'id':_class,'key':'standard','label':'Private grading label','version':1}];
    moduleRows=[{'key':'library','enabled':false,'revision':0}];
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    api=DirectoryAdapter((r){
      expect(r.method,'GET');
      if(r.path==_membership){
        return (200,[{...allowedSchool,'permissions':grants},
          if(programsPeerGrant){...allowedSchool,'id':'f90a0000-0000-4000-8000-000000000001',
            'slug':'peer-fictional-school','displayName':'Peer fictional school','permissions':['website.pages.draft']},
        ]);
      }
      if(r.path==_years)return (200,[_yearRow,if(duplicateYear)_yearRow]);
      if(r.path==_brand){
        if(heldBrand!=null)return heldBrand!.future;
        return failedBrand?(503,null):(200,{
          'slug':allowedSchool['slug'],'displayName':allowedSchool['displayName'],'brandColor':'#123456',
          'timezone':'Asia/Kolkata','locale':'en-IN','publicEnabled':false,'brandRevision':2,
        });
      }
      if(r.path=='$_home/capabilities')return (200,{'enabled':false});
      if(r.path=='$_campus/capabilities')return (200,{'canRead':true,'canManage':true});
      if(r.path==_campus){
        expect(r.queryParameters,{'limit':31});
        if(loseCampus)grants.remove('campuses.directory.read');
        return (200,[{'id':_class,'code':'MAIN','label':'Private campus label','state':'ACTIVE','revision':0}]);
      }
      if(r.path==_modules){
        if(heldModules!=null){laterStarted?.complete();return heldModules!.future;}
        return (200,moduleRows);
      }
      if(r.path==_profile){
        expect(r.queryParameters,isEmpty);
        if(heldProfile!=null){laterStarted?.complete();return heldProfile!.future;}
        return profileEnabled?(200,profile):(403,null);
      }
      if(r.path==_programs){
        expect(r.queryParameters,isEmpty);expect(r.headers['Cache-Control'],'no-store');
        expect(r.followRedirects,isFalse);
        if(heldPrograms!=null){laterStarted?.complete();return heldPrograms!.future;}
        return programsEnabled?(200,programs):(403,null);
      }
      if(r.path==_pipelines){
        expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
        expect(r.headers['Authorization'],'Bearer access-initial');expect(r.headers['Cache-Control'],'no-store');
        return (200,pipelineRows);
      }
      if(r.path==_forms){
        expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
        expect(r.headers['Authorization'],'Bearer access-initial');expect(r.headers['Cache-Control'],'no-store');
        if(heldForms!=null){laterStarted?.complete();return heldForms!.future;}
        return (formsStatus,formRows);
      }
      if(r.path==_fees){
        expect(r.queryParameters,{'limit':25});
        return (200,feeRows);
      }
      if(r.path==_grading){
        expect(r.queryParameters['limit'],anyOf(26,15));
        if(heldGrading!=null){laterStarted?.complete();return heldGrading!.future;}
        return (200,gradeRows);
      }
      if(r.path=='$_years/$_year/terms')return (200,[{'id':_class,'label':'Term one','startsOn':'2028-01-01','endsOn':'2028-06-01'}]);
      if(r.path=='$_years/$_year/classes')return (200,[{'id':_class,'yearId':_year,'label':'Private class','section':'A'}]);
      if(r.path=='$_years/$_year/subjects'){
        if(heldSubjects!=null){laterStarted?.complete();return heldSubjects!.future;}
        return (200,[{'id':_class,'code':'SCI','label':'Private subject'}]);
      }
      throw StateError('Unexpected setup route');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      if((r.requestOptions.path!=_programs||programsNoStore)&&(r.requestOptions.path!=_forms||formsNoStore)){
        r.headers.set('Cache-Control','no-store');
      }
      h.next(r);
    }));
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  SchoolMembership school()=>SchoolMembership.fromJson({...allowedSchool,'permissions':[...grants]});
  Future<SchoolSetupReviewSnapshot> read(SchoolMembership member)async=>
    directory.readSchoolSetupReview(member,await session.access(),cancel:CancelToken());

  test('exact independent grants, bounded metadata and explicit year only',()async{
    final member=school(),snapshot=await read(member);
    expect(snapshot.years.value!.single.label,'Review year');
    expect(snapshot.brand.value!.publicEnabled,isFalse);
    expect(snapshot.homepage.state,SetupReviewState.disabled);
    expect(snapshot.campus.value,(active:true,more:false,returned:1));
    expect(snapshot.modules.value!.single.enabled,isFalse);
    expect(api.requests.where((r)=>r.path.startsWith('$_years/')),isEmpty);
    final review=await directory.readSchoolSetupYear(member,await session.access(),snapshot.years.value!.single,cancel:CancelToken());
    expect((review.terms.value,review.classes.value,review.subjects.value),(1,1,1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    expect(api.requests.where((r)=>r.path==_home),isEmpty);
  });
  test('manage is not read and no ungranted section is fetched',()async{
    grants=['academics.manage','campuses.directory.manage'];
    final snapshot=await read(school());
    expect(snapshot.years.state,SetupReviewState.noGrant);
    expect(snapshot.campus.state,SetupReviewState.noGrant);
    expect(api.requests.every((r)=>r.path==_membership),isTrue);
  });
  test('unavailable malformed and lost grants never become zero records',()async{
    failedBrand=true;duplicateYear=true;loseCampus=true;
    final snapshot=await read(school());
    expect(snapshot.years.state,SetupReviewState.unavailable);
    expect(snapshot.brand.state,SetupReviewState.unavailable);
    expect(snapshot.campus.state,SetupReviewState.denied);
    expect(snapshot.campus.value,isNull);
    expect(snapshot.modules.value!.single.enabled,isFalse);
  });
  test('later held subsection revocation redacts earlier verified and disabled evidence at aggregate return',()async{
    final member=school();
    heldModules=Completer<(int,Object?)>();laterStarted=Completer<void>();
    final pending=read(member);
    await laterStarted!.future;
    // Earlier brand and homepage were already verified while this response
    // waits. A different surviving owner grant must not preserve either.
    grants.remove('schools.brand.configure');
    grants.remove('website.homepage.draft');
    grants.add('website.homepage.publish');
    heldModules!.complete((200,[{'key':'library','enabled':false,'revision':0}]));
    final snapshot=await pending;
    expect(snapshot.brand.state,SetupReviewState.denied);expect(snapshot.brand.value,isNull);
    expect(snapshot.homepage.state,SetupReviewState.denied);expect(snapshot.homepage.value,isNull);
    expect(snapshot.modules.state,SetupReviewState.verified);
    expect(snapshot.years.state,SetupReviewState.verified);
  });

  test('late academic read revocation rejects whole exact year review and retained earlier counts',()async{
    final member=school(),snapshot=await read(member),lease=await session.access();
    heldSubjects=Completer<(int,Object?)>();laterStarted=Completer<void>();
    final pending=directory.readSchoolSetupYear(member,lease,snapshot.years.value!.single,cancel:CancelToken());
    await laterStarted!.future;
    grants.remove('academics.read');
    heldSubjects!.complete((200,[{'id':_class,'code':'SCI','label':'Private subject'}]));
    await expectLater(pending,failure(DirectoryFailureKind.forbidden));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });

  test('exact destination reproof denies newly revoked grant',()async{
    final member=school(),lease=await session.access();
    grants.remove('schools.brand.configure');
    await expectLater(directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.branding,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
  });

  test('policy summaries require exact manage grants without expanding opening authority',()async{
    grants=['academics.manage','fees.read','exams.read'];
    final denied=await read(school());
    expect(denied.fees.state,SetupReviewState.noGrant);
    expect(denied.grading.state,SetupReviewState.noGrant);
    expect(api.requests.where((r)=>r.path==_fees||r.path==_grading),isEmpty);
    grants=['fees.manage','exams.manage'];
    final noOpen=school();
    expect(noOpen.canOpenSchoolSetupReview,isFalse);
    await expectLater(read(noOpen),failure(DirectoryFailureKind.signInRequired));
    grants=['academics.manage','fees.manage','exams.manage'];
    final verified=await read(school());
    expect(verified.fees.value,(count:1,more:false));
    expect(verified.grading.value,(count:1,more:false));
    expect(api.requests.where((r)=>r.path==_modules),isEmpty);
    expect(api.requests.where((r)=>r.path.startsWith('$_fees/')||r.path.startsWith('$_grading/')),isEmpty);
  });

  test('bounded lookahead and malformed duplicated summaries fail closed',()async{
    grants=['academics.manage','fees.manage','exams.manage'];
    String id(int n)=>'a0000000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
    feeRows=[for(var i=0;i<25;i++) {...feeRows.single,'id':id(i)}];
    gradeRows=[for(var i=0;i<26;i++) {...gradeRows.single,'id':id(i),'key':'scale-$i'}];
    final full=await read(school());
    expect(full.fees.value,(count:24,more:true));
    expect(full.grading.value,(count:25,more:true));
    feeRows.add({...feeRows.last,'id':id(25)});
    gradeRows[1]={...gradeRows[1],'key':gradeRows.first['key']};
    final malformed=await read(school());
    expect(malformed.fees.state,SetupReviewState.unavailable);
    expect(malformed.grading.state,SetupReviewState.unavailable);
    expect(malformed.fees.value,isNull);
    expect(malformed.grading.value,isNull);
  });

  test('explicit disabled module metadata uses only current module manager authority',()async{
    grants=['schools.modules.manage'];
    moduleRows=[{'key':'fees','enabled':false,'revision':1},{'key':'exams','enabled':false,'revision':1}];
    final review=await read(school());
    expect(review.fees.state,SetupReviewState.disabled);
    expect(review.grading.state,SetupReviewState.disabled);
    expect(api.requests.where((r)=>r.path==_fees||r.path==_grading),isEmpty);
    expect(api.requests.where((r)=>r.path==_modules),hasLength(3));
    expect(directory.canOpenSchoolSetupDestination(school(),SchoolSetupDestination.fees),isFalse);
    expect(directory.canOpenSchoolSetupDestination(school(),SchoolSetupDestination.grading),isFalse);
  });

  test('held grading read revokes earlier fee and disabled policy evidence at aggregate return',()async{
    grants=['academics.manage','fees.manage','exams.manage','schools.modules.manage'];
    heldGrading=Completer<(int,Object?)>();laterStarted=Completer<void>();
    final pending=read(school());
    await laterStarted!.future;
    grants.remove('fees.manage');
    heldGrading!.complete((200,gradeRows));
    final report=await pending;
    expect(report.fees.state,SetupReviewState.denied);
    expect(report.fees.value,isNull);
    expect(report.grading.value,(count:1,more:false));
    heldGrading=Completer<(int,Object?)>();laterStarted=Completer<void>();
    moduleRows=[{'key':'fees','enabled':false,'revision':1}];
    final disabledPending=read(school());
    await laterStarted!.future;
    grants.remove('schools.modules.manage');
    heldGrading!.complete((200,gradeRows));
    final disabledReport=await disabledPending;
    expect(disabledReport.fees.state,SetupReviewState.denied);
    expect(disabledReport.modules.state,SetupReviewState.denied);
    expect(disabledReport.grading.value,(count:1,more:false));
  });

  test('policy destination rejects changed exact grant before fetching',()async{
    grants=['academics.manage','fees.manage','exams.manage'];
    final member=school(),lease=await session.access();
    grants.remove('fees.manage');
    await expectLater(directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.fees,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_fees),isEmpty);
    await directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.grading,cancel:CancelToken());
    expect(api.requests.where((r)=>r.path==_grading),hasLength(1));
  });

  test('admissions counts require original setup and configure grants, only two exact catalogue reads',()async{
    grants=['admissions.configure'];
    expect(school().canOpenSchoolSetupReview,isFalse);
    await expectLater(read(school()),failure(DirectoryFailureKind.signInRequired));
    grants=['academics.manage','admissions.read'];
    expect((await read(school())).admissions.state,SetupReviewState.noGrant);
    expect(api.requests.where((r)=>r.path==_pipelines||r.path==_forms),isEmpty);
    grants=['academics.manage','admissions.configure'];
    final report=await read(school());
    expect(report.admissions.value,(pipelines:1,forms:1,enabledForms:1));
    expect(api.requests.where((r)=>r.path==_pipelines||r.path==_forms).map((r)=>r.path),[_pipelines,_forms]);
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });

  test('saturated counts and malformed, partial or non-private catalogue never infer a completed setup',()async{
    grants=['academics.manage','admissions.configure'];
    String id(int n)=>'a9100000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
    final p=pipelineRows.single,f=formRows.single;
    pipelineRows=[for(var i=1;i<=100;i++) {...p,'id':id(i)}];
    formRows=[for(var i=1;i<=100;i++) {...f,'id':id(i+100),'formKey':'form-$i','enabled':i.isEven}];
    expect((await read(school())).admissions.value,(pipelines:100,forms:100,enabledForms:50));
    pipelineRows=[p];
    for(final bad in <List<Map<String,Object?>>>[
      [f,f],[{...f,'id':id(201),'formKey':'fictional-intake'},f],
      [{...f,'questions':[{'key':'same','label':'Synthetic','required':true,'options':['A','A']}]}],
      [{...f,'questions':List.filled(2,{'key':'same','label':'Synthetic','required':true,'options':['A','B']})}],
      [{...f,'privateApplicant':'Never read'}],
    ]){
      formRows=bad;
      final result=await read(school());
      expect(result.admissions.state,SetupReviewState.unavailable);expect(result.admissions.value,isNull);
    }
    formRows=[f];
    pipelineRows=[p,p];
    final beforeForms=api.requests.where((r)=>r.path==_forms).length;
    expect((await read(school())).admissions.value,isNull);
    expect(api.requests.where((r)=>r.path==_forms),hasLength(beforeForms));
    pipelineRows=[p];formsStatus=206;
    expect((await read(school())).admissions.value,isNull);
    formsStatus=200;formsNoStore=false;
    expect((await read(school())).admissions.value,isNull);
  });

  test('held admissions catalogue loses grant without discarding unrelated setup evidence',()async{
    grants=['academics.manage','schools.brand.configure','admissions.configure'];
    heldForms=Completer<(int,Object?)>();laterStarted=Completer<void>();
    final pending=read(school());
    await laterStarted!.future;
    grants.remove('admissions.configure');
    heldForms!.complete((200,formRows));
    final result=await pending;
    expect(result.admissions.state,SetupReviewState.denied);
    expect(result.admissions.value,isNull);
    expect(result.brand.state,SetupReviewState.verified);
  });

  test('year selection refuses earlier retained admission counts when they change',()async{
    grants=['academics.manage','academics.read','admissions.configure'];
    final member=school(),snapshot=await read(member),lease=await session.access();
    formRows=[{...formRows.single,'enabled':false}];
    await expectLater(directory.readSchoolSetupYear(member,lease,snapshot.years.value!.single,
      cancel:CancelToken(),expectedAdmissions:snapshot.admissions.value),
      failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_forms),hasLength(2));
  });

  test('institution profile status has independent exact grant and native module proof without expanding opening gate',()async{
    grants=['schools.profile.configure'];
    expect(school().canOpenSchoolSetupReview,isFalse);
    await expectLater(read(school()),failure(DirectoryFailureKind.signInRequired));
    grants=['academics.manage','schools.modules.manage'];
    final noGrant=await read(school());
    expect(noGrant.institutionProfile.state,SetupReviewState.noGrant);
    expect(api.requests.where((r)=>r.path==_profile),isEmpty);
    grants=['academics.manage','schools.profile.configure'];
    expect((await read(school())).institutionProfile.value,isTrue);
    expect(api.requests.where((r)=>r.path==_modules),hasLength(1));
    profile={'schoolId':schoolId,'revision':0,'institutionCategory':null,'curriculumFramework':null};
    expect((await read(school())).institutionProfile.value,isFalse);
    profileEnabled=false;
    final denied=await read(school());
    expect(denied.institutionProfile.state,SetupReviewState.denied);
    expect(denied.institutionProfile.value,isNull);
    profileEnabled=true;
    profile={'schoolId':schoolId,'revision':1,'institutionCategory':'K12','curriculumFramework':null};
    final malformed=await read(school());
    expect(malformed.institutionProfile.state,SetupReviewState.unavailable);
    expect(malformed.institutionProfile.value,isNull);
  });

  test('late profile read revocation redacts own and earlier evidence at aggregate return',()async{
    grants=['academics.manage','schools.brand.configure','schools.profile.configure'];
    heldProfile=Completer<(int,Object?)>();laterStarted=Completer<void>();
    final pending=read(school());
    await laterStarted!.future;
    grants.remove('schools.brand.configure');grants.remove('schools.profile.configure');
    heldProfile!.complete((200,profile));
    final result=await pending;
    expect(result.institutionProfile.state,SetupReviewState.denied);
    expect(result.institutionProfile.value,isNull);
    expect(result.brand.state,SetupReviewState.denied);
    expect(result.brand.value,isNull);
  });

  test('profile destination independently rechecks current native module and exact grant',()async{
    grants=['academics.manage','schools.profile.configure'];
    final member=school(),lease=await session.access();
    await directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.institutionProfile,cancel:CancelToken());
    expect(api.requests.where((r)=>r.path==_profile),hasLength(1));
    profileEnabled=false;
    await expectLater(directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.institutionProfile,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    grants.remove('schools.profile.configure');
    await expectLater(directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.institutionProfile,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_profile),hasLength(2));
  });

  test('Programs review uses private exact metadata without extending setup entry authority',()async{
    grants=['website.pages.draft'];
    final only=school();
    expect(only.canOpenSchoolSetupReview,isFalse);
    await expectLater(read(only),failure(DirectoryFailureKind.signInRequired));
    grants=['academics.manage','website.pages.publish'];
    expect((await read(school())).academicPrograms.state,SetupReviewState.noGrant);
    final old=school();
    grants.add('website.pages.draft');
    expect((await read(old)).academicPrograms.state,SetupReviewState.noGrant);
    expect(api.requests.where((r)=>r.path==_programs),isEmpty);
    final member=school();
    grants.remove('website.pages.draft');programsPeerGrant=true;
    expect((await read(member)).academicPrograms.state,SetupReviewState.denied);
    expect(api.requests.where((r)=>r.path==_programs),isEmpty);
    grants.add('website.pages.draft');programsPeerGrant=false;
    expect((await read(member)).academicPrograms.value,(revision:7,blockCount:2));
    programs={'revision':0,'draft':null};
    expect((await read(member)).academicPrograms.value,(revision:0,blockCount:0));
    expect(api.requests.where((r)=>r.path==_programs),hasLength(2));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });

  test('Programs review fails neutral on denied, nonprivate and malformed native evidence',()async{
    grants=['academics.manage','website.pages.draft','schools.brand.configure'];
    final member=school();
    programsEnabled=false;
    final denied=await read(member);
    expect(denied.academicPrograms.state,SetupReviewState.denied);
    expect(denied.academicPrograms.value,isNull);
    programsEnabled=true;programsNoStore=false;
    final unverified=await read(member);
    expect(unverified.academicPrograms.state,SetupReviewState.unavailable);
    expect(unverified.academicPrograms.value,isNull);
    expect(unverified.brand.state,SetupReviewState.verified);
    programsNoStore=true;
    final original=programs;
    for(final malformed in <Map<String,Object?>>[
      {'revision':0,'draft':original['draft']},
      {'revision':7,'draft':null},
      {...original,'unexpected':'private'},
      {'revision':7,'draft':{'title':'Fictional draft','blocks':[
        {'kind':'PROGRAMS','heading':'One','items':[{'title':'B.Tech','summary':'Private summary'}]},
        {'kind':'PROGRAMS','heading':'Two','items':[{'title':'B.Sc','summary':'Private summary'}]},
      ]}},
    ]){
      programs=malformed;
      final result=await read(member);
      expect(result.academicPrograms.state,SetupReviewState.unavailable);
      expect(result.academicPrograms.value,isNull);
      expect(result.brand.state,SetupReviewState.verified);
    }
  });

  test('held Programs read reproves original exact grant and scrubs earlier evidence',()async{
    grants=['academics.manage','website.pages.draft','schools.brand.configure'];
    heldPrograms=Completer<(int,Object?)>();laterStarted=Completer<void>();
    final pending=read(school());
    await laterStarted!.future;
    grants.remove('website.pages.draft');grants.remove('schools.brand.configure');
    grants.add('website.pages.publish');
    heldPrograms!.complete((200,programs));
    final result=await pending;
    expect(result.academicPrograms.state,SetupReviewState.denied);
    expect(result.academicPrograms.value,isNull);
    expect(result.brand.state,SetupReviewState.denied);
    expect(api.requests.where((r)=>r.path==_programs),hasLength(1));
  });

  test('Programs destination rechecks native module and original exact grant before opening',()async{
    grants=['academics.manage','website.pages.draft'];
    final member=school(),lease=await session.access();
    await directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.academicPrograms,cancel:CancelToken());
    expect(api.requests.where((r)=>r.path==_programs),hasLength(1));
    programsEnabled=false;
    await expectLater(directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.academicPrograms,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    grants.remove('website.pages.draft');grants.add('website.pages.publish');
    await expectLater(directory.verifySchoolSetupDestination(member,lease,SchoolSetupDestination.academicPrograms,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_programs),hasLength(2));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });

  Future<void> tap(WidgetTester tester,String label)async{
    final target=find.text(label).hitTestable();
    await tester.scrollUntilVisible(target,150,scrollable:find.byType(Scrollable).first,maxScrolls:150);
    await tester.tap(target);await tester.pumpAndSettle();
  }
  Future<void> openReview(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();await tap(tester,'Oak Grove');await tap(tester,'Review school setup');
  }
  testWidgets('school setup review selects explicit year, exposes counts not raw child labels, and current editor link',(tester)async{
    await openReview(tester);
    expect(find.text('Review school setup'),findsOneWidget);
    expect(api.requests.where((r)=>r.path.startsWith('$_years/')),isEmpty);
    await tap(tester,'Review year · 2028-01-01 to 2028-12-31');
    expect(find.text('Terms: 1 recorded'),findsOneWidget);
    expect(find.text('Classes and sections: 1 recorded'),findsOneWidget);
    expect(find.text('Subjects: 1 recorded'),findsOneWidget);
    expect(find.text('Private class'),findsNothing);
    expect(find.text('Private subject'),findsNothing);
    await tap(tester,'Open academic setup');
    expect(find.text('Review school setup'),findsNothing);
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  testWidgets('setup review shows only bounded policy counts and current grading configuration link',(tester)async{
    grants=['academics.manage','fees.manage','exams.manage'];
    await openReview(tester);
    await tester.scrollUntilVisible(find.text('1 fee plan recorded on the checked page.'),150,
      scrollable:find.byType(Scrollable).first,maxScrolls:150);
    expect(find.text('1 fee plan recorded on the checked page.'),findsOneWidget);
    await tester.scrollUntilVisible(find.text('1 grading scale recorded on the checked page.'),150,
      scrollable:find.byType(Scrollable).first,maxScrolls:150);
    expect(find.text('1 grading scale recorded on the checked page.'),findsOneWidget);
    expect(find.text('Private fee label'),findsNothing);
    expect(find.text('Private grading label'),findsNothing);
    await tap(tester,'Open grading scale configuration');
    expect(find.text('Review school setup'),findsNothing);
    expect(api.requests.where((r)=>r.path==_grading),hasLength(3));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  testWidgets('held selected-year detail revocation retires all earlier policy and school evidence',(tester)async{
    grants=['academics.manage','academics.read','fees.manage','exams.manage','schools.brand.configure'];
    await openReview(tester);
    await tester.scrollUntilVisible(find.text('1 fee plan recorded on the checked page.'),150,
      scrollable:find.byType(Scrollable).first,maxScrolls:150);
    expect(find.text('1 fee plan recorded on the checked page.'),findsOneWidget);
    await tester.scrollUntilVisible(find.text('Open grading scale configuration'),150,
      scrollable:find.byType(Scrollable).first,maxScrolls:150);
    expect(find.text('1 grading scale recorded on the checked page.'),findsOneWidget);
    expect(find.text('Open grading scale configuration'),findsOneWidget);
    final year=find.text('Review year · 2028-01-01 to 2028-12-31').hitTestable();
    await tester.scrollUntilVisible(year,-150,scrollable:find.byType(Scrollable).first,maxScrolls:150);
    heldSubjects=Completer<(int,Object?)>();laterStarted=Completer<void>();
    await tester.tap(year);
    for(var i=0;i<100&&!laterStarted!.isCompleted;i++){
      await tester.pump(const Duration(milliseconds:10));
    }
    expect(laterStarted!.isCompleted,isTrue);
    expect(find.text('1 fee plan recorded on the checked page.'),findsNothing);
    expect(find.text('1 grading scale recorded on the checked page.'),findsNothing);
    expect(find.text('Open fee plan configuration'),findsNothing);
    expect(find.text('Open grading scale configuration'),findsNothing);
    expect(find.text('Open school accent settings'),findsNothing);
    grants.remove('fees.manage');grants.remove('exams.manage');grants.remove('schools.brand.configure');
    heldSubjects!.complete((200,[{'id':_class,'code':'SCI','label':'Private subject'}]));
    await tester.pumpAndSettle();
    expect(find.text('School setup review unavailable'),findsOneWidget);
    expect(find.text('1 fee plan recorded on the checked page.'),findsNothing);
    expect(find.text('1 grading scale recorded on the checked page.'),findsNothing);
    expect(find.text('Open fee plan configuration'),findsNothing);
    expect(find.text('Open grading scale configuration'),findsNothing);
    expect(find.text('Open school accent settings'),findsNothing);
    expect(find.text('Subjects: 1 recorded'),findsNothing);
    expect(api.requests.where((r)=>r.path==_fees),hasLength(1));
    expect(api.requests.where((r)=>r.path==_grading),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  testWidgets('profile status exposes only a boolean saved fact and opens existing editor',(tester)async{
    grants=['academics.manage','schools.profile.configure'];
    await openReview(tester);
    await tester.scrollUntilVisible(find.text('A private institution profile is recorded.'),150,
      scrollable:find.byType(Scrollable).first,maxScrolls:150);
    expect(find.text('A private institution profile is recorded.'),findsOneWidget);
    expect(find.text('K12'),findsNothing);expect(find.text('CBSE'),findsNothing);
    await tap(tester,'Open institution profile review');
    expect(find.text('Review school setup'),findsNothing);
    expect(find.text('Check exact current profile authority'),findsOneWidget);
    expect(api.requests.where((r)=>r.path==_profile),hasLength(2));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for(final loss in ['grant','module']){
    testWidgets('held year detail loss of profile $loss retires saved status and editor link',(tester)async{
    grants=['academics.manage','academics.read','schools.profile.configure'];
    await openReview(tester);
    await tester.scrollUntilVisible(find.text('Open institution profile review'),150,
      scrollable:find.byType(Scrollable).first,maxScrolls:150);
    expect(find.text('A private institution profile is recorded.'),findsOneWidget);
    expect(find.text('Open institution profile review'),findsOneWidget);
    final year=find.text('Review year · 2028-01-01 to 2028-12-31').hitTestable();
    await tester.scrollUntilVisible(year,-150,scrollable:find.byType(Scrollable).first,maxScrolls:150);
    heldSubjects=Completer<(int,Object?)>();laterStarted=Completer<void>();
    await tester.tap(year);
    for(var i=0;i<100&&!laterStarted!.isCompleted;i++){await tester.pump(const Duration(milliseconds:10));}
    expect(laterStarted!.isCompleted,isTrue);
    expect(find.text('A private institution profile is recorded.'),findsNothing);
    expect(find.text('Open institution profile review'),findsNothing);
    if(loss=='grant'){grants.remove('schools.profile.configure');}
    else{profileEnabled=false;}
    heldSubjects!.complete((200,[{'id':_class,'code':'SCI','label':'Private subject'}]));
    await tester.pumpAndSettle();
    expect(find.text('School setup review unavailable'),findsOneWidget);
    expect(find.text('A private institution profile is recorded.'),findsNothing);
    expect(find.text('Open institution profile review'),findsNothing);
    expect(api.requests.where((r)=>r.path==_profile),hasLength(loss=='grant'?1:2));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    });
  }
  testWidgets('admissions setup shows only capped configuration counts and no definitions',(tester)async{
    grants=['academics.manage','admissions.configure'];
    final p=pipelineRows.single;
    pipelineRows=[for(var i=1;i<=100;i++) {...p,'id':'a9200000-0000-4000-8000-${i.toString().padLeft(12,'0')}'}];
    await openReview(tester);
    await tester.scrollUntilVisible(find.text('At least 100 admissions pipelines recorded on the checked page.'),150,
      scrollable:find.byType(Scrollable).first,maxScrolls:150);
    expect(find.text('At least 100 admissions pipelines recorded on the checked page.'),findsOneWidget);
    expect(find.text('1 configured admissions form recorded on the checked page.'),findsOneWidget);
    expect(find.text('Intake enabled on 1 of the 1 returned forms.'),findsOneWidget);
    expect(find.text('Private pipeline definition'),findsNothing);expect(find.text('Private form definition'),findsNothing);
    expect(find.text('Private question wording'),findsNothing);
    expect(api.requests.where((r)=>r.path==_pipelines||r.path==_forms),hasLength(2));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for(final loss in ['grant','counts']){
    testWidgets('held year details retire admissions summary on $loss',(tester)async{
      grants=['academics.manage','academics.read','admissions.configure'];
      await openReview(tester);
      await tester.scrollUntilVisible(find.text('Intake enabled on 1 of the 1 returned forms.'),150,
        scrollable:find.byType(Scrollable).first,maxScrolls:150);
      final year=find.text('Review year · 2028-01-01 to 2028-12-31').hitTestable();
      await tester.scrollUntilVisible(year,-150,scrollable:find.byType(Scrollable).first,maxScrolls:150);
      heldSubjects=Completer<(int,Object?)>();laterStarted=Completer<void>();
      await tester.tap(year);
      for(var i=0;i<100&&!laterStarted!.isCompleted;i++){await tester.pump(const Duration(milliseconds:10));}
      expect(laterStarted!.isCompleted,isTrue);
      expect(find.text('Intake enabled on 1 of the 1 returned forms.'),findsNothing);
      if(loss=='grant'){grants.remove('admissions.configure');}
      else{formRows=[{...formRows.single,'enabled':false}];}
      heldSubjects!.complete((200,[{'id':_class,'code':'SCI','label':'Private subject'}]));
      await tester.pumpAndSettle();
      expect(find.text('School setup review unavailable'),findsOneWidget);
      expect(find.text('Intake enabled on 1 of the 1 returned forms.'),findsNothing);
      expect(api.requests.where((r)=>r.path==_forms),hasLength(loss=='grant'?1:2));
      expect(api.requests.every((r)=>r.method=='GET'),isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for(final loss in ['rotation','raw lock','expiry']){
    testWidgets('held admissions response never returns private summary after $loss',(tester)async{
      grants=['academics.manage','admissions.configure'];
      heldForms=Completer<(int,Object?)>();laterStarted=Completer<void>();
      await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
        child:const EduverseApp(initialLocation:'/workspace')));
      await tester.pumpAndSettle();await tap(tester,'Oak Grove');
      final target=find.text('Review school setup').hitTestable();
      await tester.scrollUntilVisible(target,150,scrollable:find.byType(Scrollable).first,maxScrolls:150);
      await tester.tap(target);
      for(var i=0;i<100&&!laterStarted!.isCompleted;i++){await tester.pump(const Duration(milliseconds:10));}
      expect(laterStarted!.isCompleted,isTrue);
      if(loss=='rotation'){final lease=await session.access();await session.access(rejected:lease);}
      else if(loss=='raw lock'){session.suspendProtectedReads();}
      else{clock=now.add(const Duration(days:1));await tester.pump(const Duration(milliseconds:300));clock=now;}
      heldForms!.complete((200,formRows));
      await tester.pumpAndSettle();
      expect(find.text('Intake enabled on 1 of the 1 returned forms.'),findsNothing);
      expect(find.text('Private form definition'),findsNothing);
      expect(api.requests.where((r)=>r.path==_forms),hasLength(1));
      expect(api.requests.every((r)=>r.method=='GET'),isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Programs setup displays only saved draft metadata and opens existing private editor',(tester)async{
    grants=['academics.manage','website.pages.draft'];
    await openReview(tester);
    await tester.scrollUntilVisible(find.text('Academic Programs draft revision 7 · 2 saved sections.'),150,
      scrollable:find.byType(Scrollable).first,maxScrolls:150);
    expect(find.text('Academic Programs draft revision 7 · 2 saved sections.'),findsOneWidget);
    expect(find.text('Fictional private program review'),findsNothing);
    expect(find.text('Private programs'),findsNothing);
    expect(find.text('B.Tech'),findsNothing);
    await tap(tester,'Open private Academic Programs draft');
    expect(find.text('Review school setup'),findsNothing);
    expect(find.text('Load saved draft'),findsOneWidget);
    expect(api.requests.where((r)=>r.path==_programs),hasLength(2));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for(final loss in ['grant','module','revision']){
    testWidgets('held year details retire Programs evidence on $loss',(tester)async{
      grants=['academics.manage','academics.read','website.pages.draft'];
      await openReview(tester);
      await tester.scrollUntilVisible(find.text('Open private Academic Programs draft'),150,
        scrollable:find.byType(Scrollable).first,maxScrolls:150);
      expect(find.text('Academic Programs draft revision 7 · 2 saved sections.'),findsOneWidget);
      final year=find.text('Review year · 2028-01-01 to 2028-12-31').hitTestable();
      await tester.scrollUntilVisible(year,-150,scrollable:find.byType(Scrollable).first,maxScrolls:150);
      heldSubjects=Completer<(int,Object?)>();laterStarted=Completer<void>();
      await tester.tap(year);
      for(var i=0;i<100&&!laterStarted!.isCompleted;i++){await tester.pump(const Duration(milliseconds:10));}
      expect(laterStarted!.isCompleted,isTrue);
      expect(find.text('Academic Programs draft revision 7 · 2 saved sections.'),findsNothing);
      expect(find.text('Open private Academic Programs draft'),findsNothing);
      if(loss=='grant'){grants.remove('website.pages.draft');}
      else if(loss=='module'){programsEnabled=false;}
      else{programs={...programs,'revision':8};}
      heldSubjects!.complete((200,[{'id':_class,'code':'SCI','label':'Private subject'}]));
      await tester.pumpAndSettle();
      expect(find.text('School setup review unavailable'),findsOneWidget);
      expect(find.text('Academic Programs draft revision 7 · 2 saved sections.'),findsNothing);
      expect(find.text('Open private Academic Programs draft'),findsNothing);
      expect(api.requests.where((r)=>r.path==_programs),hasLength(loss=='grant'?1:2));
      expect(api.requests.every((r)=>r.method=='GET'),isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  for(final loss in ['rotation','raw lock']){
    testWidgets('held Programs response never revives setup after $loss',(tester)async{
      grants=['academics.manage','website.pages.draft'];
      heldPrograms=Completer<(int,Object?)>();laterStarted=Completer<void>();
      await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
        child:const EduverseApp(initialLocation:'/workspace')));
      await tester.pumpAndSettle();await tap(tester,'Oak Grove');
      final target=find.text('Review school setup').hitTestable();
      await tester.scrollUntilVisible(target,150,scrollable:find.byType(Scrollable).first,maxScrolls:150);
      await tester.tap(target);
      for(var i=0;i<100&&!laterStarted!.isCompleted;i++){await tester.pump(const Duration(milliseconds:10));}
      expect(laterStarted!.isCompleted,isTrue);
      if(loss=='rotation'){final lease=await session.access();await session.access(rejected:lease);}
      else{session.suspendProtectedReads();}
      heldPrograms!.complete((200,programs));
      await tester.pumpAndSettle();
      expect(find.text('Academic Programs draft revision 7 · 2 saved sections.'),findsNothing);
      expect(find.text('Open private Academic Programs draft'),findsNothing);
      expect(find.text('Fictional private program review'),findsNothing);
      expect(api.requests.where((r)=>r.path==_programs),hasLength(1));
      expect(api.requests.every((r)=>r.method=='GET'),isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
    for(final loss in ['rotation','raw lock','idle expiry']){
    testWidgets('setup review clears current private evidence on $loss',(tester)async{
      await openReview(tester);
      expect(find.text('Review year · 2028-01-01 to 2028-12-31'),findsOneWidget);
      final before=api.requests.length;
      if(loss=='rotation'){final lease=await session.access();await session.access(rejected:lease);}
      else if(loss=='raw lock'){session.suspendProtectedReads();}
      else{clock=now.add(const Duration(days:1));await tester.pump(const Duration(milliseconds:300));}
      await tester.pumpAndSettle();
      expect(find.text('Review year · 2028-01-01 to 2028-12-31'),findsNothing);
      expect(find.text('Open academic setup'),findsNothing);
      expect(api.requests.length,before);
    });
  }
}
