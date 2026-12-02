import assert from 'node:assert/strict';
import test from 'node:test';
import {readOwnExamPrintJson,UnverifiedOwnExamPrint} from '../lib/personal-exam-print-response.ts';

const expected=JSON.stringify({version:3,status:'SCORED',points:7.45,maximumPoints:10,gradeLabel:'A'});
function native(body:BodyInit|null=expected,init:ResponseInit={}){
  return new Response(body,{status:200,headers:{
    'Cache-Control':'private, no-store','Content-Type':'application/json;charset=UTF-8',
  },...init});
}
test('only a complete bounded current result body can be parsed; missing metadata is not evidence',async()=>{
  assert.deepEqual(await readOwnExamPrintJson(native()),JSON.parse(expected));
  for(const value of [
    native(null),native(expected,{status:206}),
    native(expected,{status:201}),
    native(expected,{headers:{'Cache-Control':'private','Content-Type':'application/json'}}),
    native(expected,{headers:{'Cache-Control':'no-store','Content-Type':'text/plain'}}),
    native(expected,{headers:{'Cache-Control':'no-store','Content-Type':'application/json','Content-Range':'bytes 1-22/*'}}),
    native(expected+' '.repeat(8193-expected.length)),native(expected.slice(0,-1)),
    native(new Uint8Array([255,254,183])),
  ]) await assert.rejects(readOwnExamPrintJson(value),UnverifiedOwnExamPrint);
});
test('valid split stream is joined, failed stream never returns a partial mark',async()=>{
  const enc=new TextEncoder();
  const complete=new ReadableStream<Uint8Array>({start(c){
    c.enqueue(enc.encode(expected.slice(0,13))); c.enqueue(enc.encode(expected.slice(13))); c.close();
  }});
  assert.deepEqual(await readOwnExamPrintJson(native(complete)),JSON.parse(expected));
  let step=0;
  const failed=new ReadableStream<Uint8Array>({pull(c){
    if(step++===0)c.enqueue(enc.encode(expected));
    else c.error(new Error('synthetic incomplete response'));
  }});
  await assert.rejects(readOwnExamPrintJson(native(failed)),UnverifiedOwnExamPrint);
});
