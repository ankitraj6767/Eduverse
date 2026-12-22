import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/reviewed_subject_catalogue_proof.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId, firstYear, secondId, secondYear, membership, yearsPath;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const actor='synthetic-subject-review';
const rowId='ac134000-0000-4000-8000-000000000005';
const root='$yearsPath/$firstId/subject-catalogue-copy/$secondId';
const comparison='$yearsPath/$firstId/configuration-comparison';
const day='2028-10-01';
final manager={...membership,'permissions':['academics.read','academics.manage','academic_rollover.preview']};
final school=SchoolMembership.fromJson(manager);
final row={'id':rowId,'code':'MATH','label':'Mathematics'};
final fingerprint=SubjectCatalogueProof.fingerprint(actor,schoolId,
  [firstId,firstYear['label']!,firstYear['startsOn']!,firstYear['endsOn']!],
  [secondId,secondYear['label']!,secondYear['startsOn']!,secondYear['endsOn']!],
  day,[[rowId,'MATH','Mathematics']]);
final operation=SubjectCatalogueProof.operation(actor,schoolId,firstId,secondId,fingerprint);
final destination=SubjectCatalogueProof.destination(actor,schoolId,firstId,secondId,operation,rowId);
final proof={'reviewedSchoolDay':day,'expectedFingerprint':fingerprint,'operationId':operation};
final review={'schoolId':schoolId,'source':firstYear,'target':secondYear,...proof,'subjects':[row]};
Map<String,Object?> receipt(String dest)=>{'schoolId':schoolId,'sourceYearId':firstId,'targetYearId':secondId,...proof,
  'recordedSubjects':[{'sourceSubjectId':rowId,'generatedSubjectId':dest,'code':'MATH','label':'Mathematics'}]};
final compared={'schoolId':schoolId,'source':firstYear,'target':secondYear,'classes':[],
  'subjects':[{'code':'MATH','sourceLabel':'Mathematics','targetLabel':null,'status':'SOURCE_ONLY'}],'terms':[]};
String bearer()=> 'a.${base64Url.encode(utf8.encode(jsonEncode({'sub':actor}))).replaceAll('=','')}.b';

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  var revoked=false,lost=false,wrong=false,disabled=false,cacheable=false,duplicateCache=false,badLength=false,unsupportedCoding=false;
  setUp(()async{
    revoked=false;lost=false;wrong=false;disabled=false;cacheable=false;duplicateCache=false;badLength=false;unsupportedCoding=false;
    final auth=FakeAuth()..login=issued(bearer(),refresh:'refresh-initial');
    session=WorkspaceSession(auth,MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control',cacheable&&response.requestOptions.path=='$root/review'?'public':'no-store');
      if(response.requestOptions.path=='$root/review'){
        if(duplicateCache)response.headers.set('Cache-Control',['no-store','no-store']);
        if(badLength)response.headers.set('Content-Length','0001');
        if(unsupportedCoding)response.headers.set('Content-Encoding','br');
      }
      handler.next(response);
    }));
    adapter=DirectoryAdapter((r){
      if(r.path==membershipPath)return (200,[revoked?membership:manager]);
      if(r.path==yearsPath)return (200,[firstYear,secondYear]);
      if(r.path==comparison)return (200,compared);
      if(r.path=='$root/review')return disabled?(404,null):(200,review);
      if(r.path=='$root/confirm'){
        expect(r.method,'POST');expect(r.data is String?jsonDecode(r.data as String):r.data,proof);
        return lost?(503,null):(201,receipt(wrong?rowId:destination));
      }
      if(r.path=='$root/receipts/$operation'){
        expect(r.method,'GET');expect(r.queryParameters,{'reviewedSchoolDay':day,'expectedFingerprint':fingerprint});
        return (200,receipt(destination));
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session,reviewedSubjectCatalogueEnabled:true);
    await session.restore();await session.signIn();
  });
  tearDown((){dio.close(force:true);session.dispose();});

  Future<ReviewedSubjectCatalogue> prepare()async{
    final years=await directory.academicYears(school);
    return directory.prepareReviewedSubjectCatalogue(school,years.first,years.last,cancel:CancelToken());
  }
  int posts()=>adapter.requests.where((r)=>r.path=='$root/confirm'&&r.method=='POST').length;
  int gets()=>adapter.requests.where((r)=>r.path=='$root/receipts/$operation'&&r.method=='GET').length;

  test('complete exact review, one confirmed POST, fresh exact authorized GET; no repeat',()async{
    final r=await prepare();expect(r.subjects.single.code,'MATH');expect(posts(),0);
    expect(await directory.confirmReviewedSubjectCatalogue(school,r,cancel:CancelToken()),ReviewedSubjectCopyOutcome.recorded);
    expect(posts(),1);expect(gets(),1);
    expect(await directory.confirmReviewedSubjectCatalogue(school,r,cancel:CancelToken()),ReviewedSubjectCopyOutcome.notSent);
    expect(posts(),1);
    await expectLater(prepare(),throwsA(anything));
    expect(posts(),1);
  });
  test('loss after dispatch is uncertain and recovery only reads same exact receipt',()async{
    final r=await prepare();lost=true;
    expect(await directory.confirmReviewedSubjectCatalogue(school,r,cancel:CancelToken()),ReviewedSubjectCopyOutcome.uncertain);
    expect(posts(),1);
    expect(await directory.checkReviewedSubjectCatalogueReceipt(school,r,cancel:CancelToken()),ReviewedSubjectCopyOutcome.recorded);
    expect(posts(),1);expect(gets(),1);
    final years=await directory.academicYears(school);
    final reopened=await directory.inspectReviewedSubjectCatalogue(school,years.first,years.last,cancel:CancelToken());
    expect(reopened.review,isNull);expect(reopened.receiptAvailable,isTrue);expect(posts(),1);
  });
  test('late permission loss and malformed generated identity never claim saved',()async{
    final r=await prepare();revoked=true;
    expect(await directory.confirmReviewedSubjectCatalogue(school,r,cancel:CancelToken()),ReviewedSubjectCopyOutcome.notSent);
    expect(posts(),0);
    revoked=false;final next=await prepare();wrong=true;
    expect(await directory.confirmReviewedSubjectCatalogue(school,next,cancel:CancelToken()),ReviewedSubjectCopyOutcome.uncertain);
    expect(posts(),1);expect(gets(),0);
  });
  test('native off and cacheable private response never create review or mutation',()async{
    disabled=true;await expectLater(prepare(),throwsA(anything));
    disabled=false;cacheable=true;await expectLater(prepare(),throwsA(anything));
    cacheable=false;duplicateCache=true;await expectLater(prepare(),throwsA(anything));
    duplicateCache=false;badLength=true;await expectLater(prepare(),throwsA(anything));
    badLength=false;unsupportedCoding=true;await expectLater(prepare(),throwsA(anything));
    expect(posts(),0);
  });
  test('known operation recovery stays GET only and same actor proof required',()async{
    final years=await directory.academicYears(school);
    expect(await directory.checkKnownSubjectCatalogueReceipt(school,years.first,years.last,day,fingerprint,operation,cancel:CancelToken()),ReviewedSubjectCopyOutcome.recorded);
    expect(gets(),1);expect(posts(),0);
    expect(await directory.checkKnownSubjectCatalogueReceipt(school,years.first,years.last,day,fingerprint,rowId,cancel:CancelToken()),ReviewedSubjectCopyOutcome.uncertain);
    expect(gets(),1);expect(posts(),0);
  });
}
