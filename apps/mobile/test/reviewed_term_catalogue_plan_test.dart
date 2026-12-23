import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/reviewed_term_catalogue_proof.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId, firstYear, secondId, secondYear, membership, yearsPath;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const actor='synthetic-term-review',day='2028-10-01',zone='UTC';
const a='ac134000-0000-4000-8000-000000000005',b='ac134000-0000-4000-8000-000000000006';
const root='$yearsPath/$firstId/term-catalogue-plan/$secondId';
const comparison='$yearsPath/$firstId/configuration-comparison';
final manager={...membership,'permissions':['academics.read','academics.manage','academic_rollover.preview']};
final school=SchoolMembership.fromJson(manager);
final sourceRows=[
  {'id':a,'label':'Term A','startsOn':'2028-03-01','endsOn':'2028-06-01'},
  {'id':b,'label':'Term B','startsOn':'2028-07-01','endsOn':'2028-10-01'},
];
const dates=<ExplicitTermDates>[
  (sourceTermId:a,startsOn:'2029-03-15',endsOn:'2029-05-15'),
  (sourceTermId:b,startsOn:'2029-09-01',endsOn:'2030-01-15'),
];
final rowFields=[
  [a,'Term A','2028-03-01','2028-06-01','2029-03-15','2029-05-15'],
  [b,'Term B','2028-07-01','2028-10-01','2029-09-01','2030-01-15'],
];
final rows=rowFields.map((r)=>{'sourceTermId':r[0],'label':r[1],'sourceStartsOn':r[2],
  'sourceEndsOn':r[3],'startsOn':r[4],'endsOn':r[5]}).toList();
final fingerprint=TermCatalogueProof.fingerprint(actor,schoolId,
  [firstId,firstYear['label']!,firstYear['startsOn']!,firstYear['endsOn']!],
  [secondId,secondYear['label']!,secondYear['startsOn']!,secondYear['endsOn']!],day,zone,rowFields);
final operation=TermCatalogueProof.operation(actor,schoolId,firstId,secondId,fingerprint);
final proof={'reviewedSchoolDay':day,'reviewedTimezone':zone,'expectedFingerprint':fingerprint,'operationId':operation};
final options={'schoolId':schoolId,'source':firstYear,'target':secondYear,'reviewedSchoolDay':day,'reviewedTimezone':zone,'terms':sourceRows};
final review={'schoolId':schoolId,'source':firstYear,'target':secondYear,...proof,'terms':rows};
final planBody={'terms':dates.map((r)=>{'sourceTermId':r.sourceTermId,'startsOn':r.startsOn,'endsOn':r.endsOn}).toList()};
Map<String,Object?> receipt({bool wrong=false,bool changed=false})=>{'schoolId':schoolId,'sourceYearId':firstId,'targetYearId':secondId,...proof,
  'recordedTerms':[
    for(final row in rows) {...row,'generatedTermId':wrong?a:TermCatalogueProof.destination(actor,schoolId,firstId,secondId,operation,row['sourceTermId']!),
      if(changed&&row['sourceTermId']==a)'endsOn':'2029-05-16'},
  ]};
final compared={'schoolId':schoolId,'source':firstYear,'target':secondYear,'classes':[],
  'subjects':[],'terms':sourceRows.map((r)=>{'label':r['label'],'sourceStartsOn':r['startsOn'],'sourceEndsOn':r['endsOn'],
    'targetStartsOn':null,'targetEndsOn':null,'status':'SOURCE_ONLY'}).toList()};
String bearer()=> 'a.${base64Url.encode(utf8.encode(jsonEncode({'sub':actor}))).replaceAll('=','')}.b';

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late DateTime clock;
  var disabled=false,revoked=false,changed=false,lost=false,wrong=false,badReceipt=false,badOptions=false,
    rotate=false,duplicate=false,cacheable=false,partialReview=false,conflict=false;
  setUp(()async{
    disabled=false;revoked=false;changed=false;lost=false;wrong=false;badReceipt=false;badOptions=false;
    rotate=false;duplicate=false;cacheable=false;partialReview=false;conflict=false;clock=now;
    final auth=FakeAuth()..login=issued(bearer(),refresh:'refresh-initial')
      ..onRefresh=(_)=>issued('${bearer()}-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control',cacheable&&response.requestOptions.path=='$root/options'?'public':'no-store');
      handler.next(response);
    }));
    adapter=DirectoryAdapter((r){
      if(r.path==membershipPath)return (200,[revoked?membership:manager,if(duplicate) manager]);
      if(r.path==yearsPath)return (200,[firstYear,secondYear]);
      if(r.path==comparison)return (200,compared);
      if(r.path=='$root/options'){
        expect(r.method,'GET');
        if(rotate) clock=now.add(const Duration(seconds:280));
        if(disabled)return (404,null);
        if(conflict)return (409,null);
        return (200,badOptions?{...options,'terms':[sourceRows.first,sourceRows.first]}:
          changed?{...options,'reviewedTimezone':'Asia/Kolkata'}:options);
      }
      if(r.path=='$root/review'){
        expect(r.method,'POST');expect(r.data is String?jsonDecode(r.data as String):r.data,planBody);
        return (partialReview?201:200,review);
      }
      if(r.path=='$root/confirm'){
        expect(r.method,'POST');expect(r.data is String?jsonDecode(r.data as String):r.data,{...proof,...planBody});
        return lost?(503,null):(201,receipt(wrong:wrong));
      }
      if(r.path=='$root/receipts/$operation'){
        expect(r.method,'GET');expect(r.queryParameters,{'reviewedSchoolDay':day,'reviewedTimezone':zone,'expectedFingerprint':fingerprint});
        return (200,receipt(changed:badReceipt));
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session,reviewedTermPlanEnabled:true);
    await session.restore();await session.signIn();
  });
  tearDown((){dio.close(force:true);session.dispose();});
  Future<ReviewedTermOptions> inspect()async{
    final years=await directory.academicYears(school);
    final found=await directory.inspectReviewedTermPlan(school,years.first,years.last,cancel:CancelToken());
    return found.options!;
  }
  Future<ReviewedTermPlan> prepare()async => directory.prepareReviewedTermPlan(school,await inspect(),dates,cancel:CancelToken());
  int confirms()=>adapter.requests.where((r)=>r.path=='$root/confirm').length;
  int reviews()=>adapter.requests.where((r)=>r.path=='$root/review').length;
  int gets()=>adapter.requests.where((r)=>r.path=='$root/receipts/$operation').length;

  test('exact options only source dates, explicit gap allowed, one confirm and independent historical GET',()async{
    final initial=await inspect();
    expect(initial.terms,hasLength(2));expect(initial.terms.first.startsOn,'2028-03-01');
    expect(reviews(),0);expect(confirms(),0);
    final r=await directory.prepareReviewedTermPlan(school,initial,dates,cancel:CancelToken());
    expect(r.terms.first.startsOn,'2029-03-15');expect(r.terms.last.endsOn,'2030-01-15');
    expect(confirms(),0);
    expect(await directory.confirmReviewedTermPlan(school,r,cancel:CancelToken()),ReviewedTermCopyOutcome.recorded);
    expect(confirms(),1);expect(gets(),1);expect(reviews(),2);
    expect(await directory.confirmReviewedTermPlan(school,r,cancel:CancelToken()),ReviewedTermCopyOutcome.notSent);
    expect(confirms(),1);
  });

  test('blank incomplete duplicate overlapping and out-of-year dates do not send even read-only review',()async{
    final initial=await inspect();
    for(final bad in <List<ExplicitTermDates>>[
      [dates.first], [dates.first,dates.first],
      [(sourceTermId:a,startsOn:'',endsOn:dates.first.endsOn),dates.last],
      [dates.first,(sourceTermId:b,startsOn:dates.first.endsOn,endsOn:dates.last.endsOn)],
      [(sourceTermId:a,startsOn:'2029-02-28',endsOn:dates.first.endsOn),dates.last],
    ]){
      await expectLater(directory.prepareReviewedTermPlan(school,initial,bad,cancel:CancelToken()),throwsA(anything));
    }
    expect(reviews(),0);expect(confirms(),0);
  });

  test('late source zone or current grant changes and wrong review status prevent confirmation',()async{
    final r=await prepare();
    changed=true;
    expect(await directory.confirmReviewedTermPlan(school,r,cancel:CancelToken()),ReviewedTermCopyOutcome.notSent);
    changed=false;final next=await prepare();revoked=true;
    expect(await directory.confirmReviewedTermPlan(school,next,cancel:CancelToken()),ReviewedTermCopyOutcome.notSent);
    revoked=false;partialReview=true;
    await expectLater(prepare(),throwsA(anything));
    expect(confirms(),0);
  });

  test('lost or invalid confirmation response no resend; current exact GET only can recover',()async{
    final r=await prepare();lost=true;
    expect(await directory.confirmReviewedTermPlan(school,r,cancel:CancelToken()),ReviewedTermCopyOutcome.uncertain);
    expect(confirms(),1);
    expect(await directory.checkReviewedTermPlanReceipt(school,r,cancel:CancelToken()),ReviewedTermCopyOutcome.recorded);
    expect(confirms(),1);expect(gets(),1);
    final years=await directory.academicYears(school);
    final reopened=await directory.inspectReviewedTermPlan(school,years.first,years.last,cancel:CancelToken());
    expect(reopened.options,isNull);expect(reopened.receiptAvailable,isTrue);
    expect(confirms(),1);
  });

  test('wrong generated identity cannot claim recorded; known receipt date drift fails fingerprint',()async{
    final r=await prepare();wrong=true;
    expect(await directory.confirmReviewedTermPlan(school,r,cancel:CancelToken()),ReviewedTermCopyOutcome.uncertain);
    expect(confirms(),1);expect(gets(),0);
    final years=await directory.academicYears(school);
    expect(await directory.checkKnownTermPlanReceipt(school,years.first,years.last,day,zone,fingerprint,operation,cancel:CancelToken()),ReviewedTermCopyOutcome.recorded);
    badReceipt=true;
    expect(await directory.checkKnownTermPlanReceipt(school,years.first,years.last,day,zone,fingerprint,operation,cancel:CancelToken()),ReviewedTermCopyOutcome.uncertain);
    expect(confirms(),1);expect(gets(),2);
  });

  test('default off, denied options, partial scope or duplicate current authority never create a plan',()async{
    final years=await directory.academicYears(school);
    final ordinary=SchoolDirectory(dio,session);
    final local=await ordinary.academicYears(school);
    final previous=adapter.requests.length;
    final off=await ordinary.inspectReviewedTermPlan(school,local.first,local.last,cancel:CancelToken());
    expect(off.options,isNull);expect(off.receiptAvailable,isFalse);
    expect(adapter.requests.length,previous);
    for(final problem in ['off','cache','duplicate','malformed']){
      disabled=problem=='off';cacheable=problem=='cache';duplicate=problem=='duplicate';badOptions=problem=='malformed';
      final found=await directory.inspectReviewedTermPlan(school,years.first,years.last,cancel:CancelToken());
      expect(found.options,isNull);expect(found.receiptAvailable,isFalse);
    }
    disabled=false;cacheable=false;duplicate=false;badOptions=false;conflict=true;
    final history=await directory.inspectReviewedTermPlan(school,years.first,years.last,cancel:CancelToken());
    expect(history.options,isNull);expect(history.receiptAvailable,isTrue);
    expect(confirms(),0);expect(reviews(),0);
  });

  test('same-generation bearer refresh rejects old options without mutation',()async{
    final years=await directory.academicYears(school);
    final generation=session.generation;rotate=true;
    final found=await directory.inspectReviewedTermPlan(school,years.first,years.last,cancel:CancelToken());
    expect(found.options,isNull);expect(found.receiptAvailable,isFalse);
    expect(session.generation,generation);expect((await session.access()).token,'${bearer()}-rotated');
    expect(confirms(),0);
  });
}
