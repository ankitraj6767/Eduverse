import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:eduverse_mobile/features/workspace/data/reviewed_class_catalogue_proof.dart';

String id(int n) => 'ac134000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
void main(){
  const actor='synthetic-class-copy-actor',day='2030-10-01';
  final source=[id(3),'Synthetic source','2030-01-01','2030-12-31'];
  final target=[id(4),'Synthetic target','2031-01-01','2031-12-31'];
  final classes=[[id(5),'Grade 7','A'],[id(6),'Grade 7','B']];
  // Independently computed byte-framed Java-compatible vector also used in
  // reviewed Web source, not derived using the implementation under test.
  const expected='6861759ae5a55d8096baf3bd9dbf9486aed4001be602a1f14bed44e485510d16';
  const operation='3e4f7e16-7c12-8954-8598-d6baedc0a61c';
  test('exact native SHA-256 framing and UUIDv8 scope, actor, source and destination',(){
    expect(ClassCatalogueProof.fingerprint(actor,id(1),source,target,day,classes),expected);
    expect(ClassCatalogueProof.operation(actor,id(1),id(3),id(4),expected),operation);
    expect(ClassCatalogueProof.destination(actor,id(1),id(3),id(4),operation,id(5)),'6311ee8c-6fde-89c3-b43e-bee0d7dc4f20');
    expect(ClassCatalogueProof.destination(actor,id(1),id(3),id(4),operation,id(6)),'ae402f8b-533e-83c0-a528-6554d0298d99');
    expect(ClassCatalogueProof.fingerprint('peer',id(1),source,target,day,classes),isNot(expected));
    expect(ClassCatalogueProof.fingerprint(actor,id(2),source,target,day,classes),isNot(expected));
    expect(ClassCatalogueProof.fingerprint(actor,id(1),source,target,'2030-10-02',classes),isNot(expected));
  });
  test('actor binding rejects malformed text and exact identifiers reject aliases',(){
    String token(Object sub)=>'a.${base64Url.encode(utf8.encode(jsonEncode({'sub':sub}))).replaceAll('=','')}.b';
    expect(ClassCatalogueProof.actor(token(actor)),actor);
    expect(()=>ClassCatalogueProof.actor(token('')),throwsFormatException);
    expect(()=>ClassCatalogueProof.actor(token(1)),throwsFormatException);
    expect(()=>ClassCatalogueProof.fingerprint('x${String.fromCharCode(0xD800)}',id(1),source,target,day,classes),throwsFormatException);
    expect(ClassCatalogueProof.fingerprint('x${String.fromCharCodes([0xD83D,0xDE00])}',id(1),source,target,day,classes),isNot(expected));
    expect(ClassCatalogueProof.exactId('${id(1)}\n'),isFalse);
    expect(ClassCatalogueProof.exactFingerprint('$expected\n'),isFalse);
    expect(ClassCatalogueProof.bearerBinding(token(actor)),isNot(ClassCatalogueProof.bearerBinding(token('peer'))));
  });
}
