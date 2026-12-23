import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/reviewed_class_catalogue_proof.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId, firstYear, secondId, secondYear, membership, yearsPath;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const actor='synthetic-class-review';
const rowId='ac134000-0000-4000-8000-000000000005';
const root='$yearsPath/$firstId/class-catalogue-copy/$secondId';
const comparison='$yearsPath/$firstId/configuration-comparison';
const day='2028-10-01';
final manager={...membership,'permissions':['academics.read','academics.manage','academic_rollover.preview']};
final school=SchoolMembership.fromJson(manager);
final row={'id':rowId,'label':'Grade 7','section':'A'};
final fingerprint=ClassCatalogueProof.fingerprint(actor,schoolId,
  [firstId,firstYear['label']!,firstYear['startsOn']!,firstYear['endsOn']!],
  [secondId,secondYear['label']!,secondYear['startsOn']!,secondYear['endsOn']!],
  day,[[rowId,'Grade 7','A']]);
final operation=ClassCatalogueProof.operation(actor,schoolId,firstId,secondId,fingerprint);
final destination=ClassCatalogueProof.destination(actor,schoolId,firstId,secondId,operation,rowId);
final proof={'reviewedSchoolDay':day,'expectedFingerprint':fingerprint,'operationId':operation};
final review={'schoolId':schoolId,'source':firstYear,'target':secondYear,...proof,'classes':[row]};
Map<String,Object?> receipt(String dest)=>{'schoolId':schoolId,'sourceYearId':firstId,'targetYearId':secondId,...proof,
  'recordedClasses':[{'sourceClassId':rowId,'generatedClassId':dest,'label':'Grade 7','section':'A'}]};
final compared={'schoolId':schoolId,'source':firstYear,'target':secondYear,'classes':[{'label':'Grade 7','section':'A','status':'SOURCE_ONLY'}],
  'subjects':[],'terms':[]};
String bearer()=> 'a.${base64Url.encode(utf8.encode(jsonEncode({'sub':actor}))).replaceAll('=','')}.b';

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  var revoked=false,lost=false,wrong=false,disabled=false,cacheable=false,duplicateCache=false,badLength=false,unsupportedCoding=false;
  var changedComparison=false, duplicateMembership=false, rotateOnReply=false;
  String? changedReceiptLabel, changedReceiptSection;
  late DateTime clock;
  setUp(()async{
    revoked=false;lost=false;wrong=false;disabled=false;cacheable=false;duplicateCache=false;badLength=false;unsupportedCoding=false;
    changedComparison=false;duplicateMembership=false;rotateOnReply=false;clock=now;
    changedReceiptLabel=null;changedReceiptSection=null;
    final auth=FakeAuth()..login=issued(bearer(),refresh:'refresh-initial')
      ..onRefresh=(_)=>issued('${bearer()}-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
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
      if(r.path==membershipPath)return (200,[revoked?membership:manager,if(duplicateMembership) manager]);
      if(r.path==yearsPath)return (200,[firstYear,secondYear]);
      if(r.path==comparison)return (200,changedComparison?{...compared,'classes':[{'label':'Grade 7','section':'B','status':'SOURCE_ONLY'}]}:compared);
      if(r.path=='$root/review'){
        if(rotateOnReply) clock=now.add(const Duration(seconds:280));
        return disabled?(404,null):(200,review);
      }
      if(r.path=='$root/confirm'){
        expect(r.method,'POST');expect(r.data is String?jsonDecode(r.data as String):r.data,proof);
        return lost?(503,null):(201,receipt(wrong?rowId:destination));
      }
      if(r.path=='$root/receipts/$operation'){
        expect(r.method,'GET');expect(r.queryParameters,{'reviewedSchoolDay':day,'expectedFingerprint':fingerprint});
        return (200,{...receipt(destination),'recordedClasses':[{'sourceClassId':rowId,'generatedClassId':destination,
          'label':changedReceiptLabel??'Grade 7','section':changedReceiptSection??'A'}]});
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session,reviewedClassCatalogueEnabled:true);
    await session.restore();await session.signIn();
  });
  tearDown((){dio.close(force:true);session.dispose();});

  Future<ReviewedClassCatalogue> prepare()async{
    final years=await directory.academicYears(school);
    return directory.prepareReviewedClassCatalogue(school,years.first,years.last,cancel:CancelToken());
  }
  int posts()=>adapter.requests.where((r)=>r.path=='$root/confirm'&&r.method=='POST').length;
  int gets()=>adapter.requests.where((r)=>r.path=='$root/receipts/$operation'&&r.method=='GET').length;

  test('complete exact review, one confirmed POST, fresh exact authorized GET; no repeat',()async{
    final r=await prepare();expect(r.classes.single.label,'Grade 7');expect(posts(),0);
    expect(await directory.confirmReviewedClassCatalogue(school,r,cancel:CancelToken()),ReviewedClassCopyOutcome.recorded);
    expect(posts(),1);expect(gets(),1);
    expect(await directory.confirmReviewedClassCatalogue(school,r,cancel:CancelToken()),ReviewedClassCopyOutcome.notSent);
    expect(posts(),1);
    await expectLater(prepare(),throwsA(anything));
    expect(posts(),1);
  });
  test('loss after dispatch is uncertain and recovery only reads same exact receipt',()async{
    final r=await prepare();lost=true;
    expect(await directory.confirmReviewedClassCatalogue(school,r,cancel:CancelToken()),ReviewedClassCopyOutcome.uncertain);
    expect(posts(),1);
    expect(await directory.checkReviewedClassCatalogueReceipt(school,r,cancel:CancelToken()),ReviewedClassCopyOutcome.recorded);
    expect(posts(),1);expect(gets(),1);
    final years=await directory.academicYears(school);
    final reopened=await directory.inspectReviewedClassCatalogue(school,years.first,years.last,cancel:CancelToken());
    expect(reopened.review,isNull);expect(reopened.receiptAvailable,isTrue);expect(posts(),1);
  });
  test('late permission loss and malformed generated identity never claim saved',()async{
    final r=await prepare();revoked=true;
    expect(await directory.confirmReviewedClassCatalogue(school,r,cancel:CancelToken()),ReviewedClassCopyOutcome.notSent);
    expect(posts(),0);
    revoked=false;final next=await prepare();wrong=true;
    expect(await directory.confirmReviewedClassCatalogue(school,next,cancel:CancelToken()),ReviewedClassCopyOutcome.uncertain);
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
  test('changed class section, duplicate membership and refreshed bearer deny without sending',()async{
    changedComparison=true;
    await expectLater(prepare(),throwsA(anything));
    changedComparison=false;duplicateMembership=true;
    await expectLater(prepare(),throwsA(anything));
    duplicateMembership=false;rotateOnReply=true;
    final generation=session.generation;
    await expectLater(prepare(),throwsA(anything));
    expect(session.generation,generation);
    expect((await session.access()).token,'${bearer()}-rotated');
    expect(posts(),0);
  });
  test('local flag is off by default and never probes a native copy route',()async{
    final ordinary=SchoolDirectory(dio,session);
    final years=await ordinary.academicYears(school);
    final previous=adapter.requests.length;
    final result=await ordinary.inspectReviewedClassCatalogue(school,years.first,years.last,cancel:CancelToken());
    expect(result.review,isNull);expect(result.receiptAvailable,isFalse);
    expect(adapter.requests.length,previous);
    expect(posts(),0);
  });
  test('known operation recovery stays GET only and same actor proof required',()async{
    final years=await directory.academicYears(school);
    expect(await directory.checkKnownClassCatalogueReceipt(school,years.first,years.last,day,fingerprint,operation,cancel:CancelToken()),ReviewedClassCopyOutcome.recorded);
    expect(gets(),1);expect(posts(),0);
    expect(await directory.checkKnownClassCatalogueReceipt(school,years.first,years.last,day,fingerprint,rowId,cancel:CancelToken()),ReviewedClassCopyOutcome.uncertain);
    expect(gets(),1);expect(posts(),0);
    changedReceiptLabel='Other grade';
    expect(await directory.checkKnownClassCatalogueReceipt(school,years.first,years.last,day,fingerprint,operation,cancel:CancelToken()),ReviewedClassCopyOutcome.uncertain);
    changedReceiptLabel=null;changedReceiptSection='B';
    expect(await directory.checkKnownClassCatalogueReceipt(school,years.first,years.last,day,fingerprint,operation,cancel:CancelToken()),ReviewedClassCopyOutcome.uncertain);
    expect(gets(),3);expect(posts(),0);
  });
}
