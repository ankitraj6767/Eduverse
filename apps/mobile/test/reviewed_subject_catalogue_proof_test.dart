import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:eduverse_mobile/features/workspace/data/reviewed_subject_catalogue_proof.dart';

String id(int n) => 'ac134000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
void main(){
  const actor='synthetic-subject-copy-actor',day='2030-10-01';
  final source=[id(3),'Synthetic source','2030-01-01','2030-12-31'];
  final target=[id(4),'Synthetic target','2031-01-01','2031-12-31'];
  final subjects=[[id(5),'MATH','Mathematics'],[id(6),'ENG','English']];
  // Independently computed byte-framed Java-compatible vector also used in
  // reviewed Web source, not derived using the implementation under test.
  const expected='2ef3c2a43a5caa78f386090125b3c522c05c1dba7e3bd5938517c591eb49648b';
  const operation='ad9721ce-c732-8a7f-b4a8-0c99cb746e34';
  test('exact native SHA-256 framing and UUIDv8 scope, actor, source and destination',(){
    expect(SubjectCatalogueProof.fingerprint(actor,id(1),source,target,day,subjects),expected);
    expect(SubjectCatalogueProof.operation(actor,id(1),id(3),id(4),expected),operation);
    expect(SubjectCatalogueProof.destination(actor,id(1),id(3),id(4),operation,id(5)),'9af383a8-cf69-8b6c-a4d7-6681192d140d');
    expect(SubjectCatalogueProof.destination(actor,id(1),id(3),id(4),operation,id(6)),'b53ce836-be0c-8ad0-96cf-754d1c7212ca');
    expect(SubjectCatalogueProof.fingerprint('peer',id(1),source,target,day,subjects),isNot(expected));
    expect(SubjectCatalogueProof.fingerprint(actor,id(2),source,target,day,subjects),isNot(expected));
    expect(SubjectCatalogueProof.fingerprint(actor,id(1),source,target,'2030-10-02',subjects),isNot(expected));
  });
  test('actor binding rejects malformed text and exact identifiers reject aliases',(){
    String token(Object sub)=>'a.${base64Url.encode(utf8.encode(jsonEncode({'sub':sub}))).replaceAll('=','')}.b';
    expect(SubjectCatalogueProof.actor(token(actor)),actor);
    expect(()=>SubjectCatalogueProof.actor(token('')),throwsFormatException);
    expect(()=>SubjectCatalogueProof.actor(token(1)),throwsFormatException);
    expect(()=>SubjectCatalogueProof.fingerprint('x${String.fromCharCode(0xD800)}',id(1),source,target,day,subjects),throwsFormatException);
    expect(SubjectCatalogueProof.fingerprint('x${String.fromCharCodes([0xD83D,0xDE00])}',id(1),source,target,day,subjects),isNot(expected));
    expect(SubjectCatalogueProof.exactId('${id(1)}\n'),isFalse);
    expect(SubjectCatalogueProof.exactFingerprint('$expected\n'),isFalse);
    expect(SubjectCatalogueProof.bearerBinding(token(actor)),isNot(SubjectCatalogueProof.bearerBinding(token('peer'))));
  });
}
