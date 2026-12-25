import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId',_membership='/api/v1/me/schools';
const _year='c33f0baa-5d2d-4430-861a-e864231b1a95',_class='b12efd11-35a6-41ff-9cd0-123456789123';
const _years='$_root/academic-years',_brand='$_root/branding',_modules='$_root/modules',
  _home='$_root/website/homepage',_campus='$_root/campuses';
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
  Completer<(int,Object?)>? heldBrand,heldModules,heldSubjects;
  Completer<void>? laterStarted;
  setUp(()async{
    clock=now;grants=[..._grants];failedBrand=false;duplicateYear=false;loseCampus=false;heldBrand=null;heldModules=null;heldSubjects=null;laterStarted=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    api=DirectoryAdapter((r){
      expect(r.method,'GET');
      if(r.path==_membership)return (200,[{...allowedSchool,'permissions':grants}]);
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
        return (200,[{'key':'library','enabled':false,'revision':0}]);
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
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){r.headers.set('Cache-Control','no-store');h.next(r);}));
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
