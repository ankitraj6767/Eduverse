import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'reviewed_class_catalogue_proof.dart';

/// Native consistency framing only. The signed API remains the authority.
abstract final class HomeworkCreationProof {
  static bool nonce(String value)=>value.length==36&&
      RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
        .stringMatch(value)==value;
  static bool validText(String value){
    final units=value.codeUnits;
    for(var i=0;i<units.length;i++){
      final x=units[i];
      if(x==0)return false;
      if(x>=0xd800&&x<=0xdbff){
        if(++i>=units.length||units[i]<0xdc00||units[i]>0xdfff) return false;
      }else if(x>=0xdc00&&x<=0xdfff){
        return false;
      }
    }
    return true;
  }
  static void _frame(BytesBuilder out,String value){
    if(!validText(value))throw const FormatException('Invalid proof text');
    final bytes=utf8.encode(value);
    out.add((ByteData(4)..setInt32(0,bytes.length,Endian.big)).buffer.asUint8List());
    out.add(bytes);
  }
  static BytesBuilder _scope(String domain,String actor,List<String> scope,String operation){
    if(actor.trim().isEmpty||actor.length>255||scope.length!=3||
        !scope.every(ClassCatalogueProof.exactId)||!nonce(operation)){
      throw const FormatException('Invalid homework proof scope');
    }
    final out=BytesBuilder(copy:false);
    for(final value in [domain,actor,...scope,operation]){
      _frame(out,value);
    }
    return out;
  }
  static String fingerprint(String actor,List<String> scope,String operation,
      String term,String subject,String due,String title,String instructions){
    if(![term,subject].every(ClassCatalogueProof.exactId)||
        RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').stringMatch(due)!=due||
        title.trim().isEmpty||title.length>140||instructions.trim().isEmpty||instructions.length>4000){
      throw const FormatException('Invalid homework intent');
    }
    final out=_scope('eduverse:homework-creation-intent-v1',actor,scope,operation);
    for(final value in [term,subject,due,title,instructions]){
      _frame(out,value);
    }
    return sha256.convert(out.takeBytes()).toString();
  }
  static String homeworkId(String actor,List<String> scope,String operation){
    final out=_scope('eduverse:homework-creation-row-v1',actor,scope,operation);
    final bytes=List<int>.of(sha256.convert(out.takeBytes()).bytes.take(16));
    bytes[6]=(bytes[6]&15)|128;bytes[8]=(bytes[8]&63)|128;
    final h=bytes.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
    return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-'
        '${h.substring(16,20)}-${h.substring(20)}';
  }
}
