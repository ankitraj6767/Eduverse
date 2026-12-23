import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:eduverse_mobile/features/workspace/data/reviewed_term_catalogue_proof.dart';

String id(int n) => 'ac134000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
void main(){
  const actor='synthetic-term-plan',day='2030-10-01',zone='UTC';
  final source=[id(3),'Synthetic source','2030-01-01','2030-12-31'];
  final target=[id(4),'Synthetic target','2031-01-01','2031-12-31'];
  final terms=[[id(5),'Term A','2030-02-01','2030-04-01','2031-01-01','2031-03-15'],
    [id(6),'Term B','2030-07-01','2030-09-01','2031-04-01','2031-08-31']];
  // Independently computed Python/Java native framing vector also used by actual Web tests.
  const expected='447ccb236d197e192b5d288a4d8eede58bb28c9123fc985a0db40db52f0c8bab';
  const operation='a43a6eb3-6c89-85b9-85ed-3e0ea743deb8';
  test('exact native SHA-256 framing and UUIDv8 explicit dates, zone, actor and scope',(){
    expect(TermCatalogueProof.fingerprint(actor,id(1),source,target,day,zone,terms),expected);
    expect(TermCatalogueProof.operation(actor,id(1),id(3),id(4),expected),operation);
    expect(TermCatalogueProof.destination(actor,id(1),id(3),id(4),operation,id(5)),'629eeaef-7da3-8c1c-adf4-87cfcc795c48');
    expect(TermCatalogueProof.destination(actor,id(1),id(3),id(4),operation,id(6)),'69028d86-af51-8208-993b-4ce0a5f9c0ea');
    expect(TermCatalogueProof.fingerprint('peer',id(1),source,target,day,zone,terms),isNot(expected));
    expect(TermCatalogueProof.fingerprint(actor,id(2),source,target,day,zone,terms),isNot(expected));
    expect(TermCatalogueProof.fingerprint(actor,id(1),source,target,'2030-10-02',zone,terms),isNot(expected));
    expect(TermCatalogueProof.fingerprint(actor,id(1),source,target,day,'Asia/Kolkata',terms),isNot(expected));
    expect(TermCatalogueProof.fingerprint(actor,id(1),source,target,day,zone,
      [[...terms.first.take(5),'2031-03-16'],terms.last]),isNot(expected));
  });
  test('actor and proof aliases fail closed',(){
    String token(Object sub)=>'a.${base64Url.encode(utf8.encode(jsonEncode({'sub':sub}))).replaceAll('=','')}.b';
    expect(TermCatalogueProof.actor(token(actor)),actor);
    expect(()=>TermCatalogueProof.actor(token('')),throwsFormatException);
    expect(()=>TermCatalogueProof.fingerprint('x${String.fromCharCode(0xD800)}',id(1),source,target,day,zone,terms),throwsFormatException);
    expect(TermCatalogueProof.exactId('${id(1)}\n'),isFalse);
    expect(TermCatalogueProof.exactFingerprint('$expected\n'),isFalse);
  });
}
