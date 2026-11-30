import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import test from 'node:test';
import ts from 'typescript';
import * as contracts from '../lib/family-report-availability-contracts.ts';

const file=new URL('../lib/family-report-availability-api.ts',import.meta.url);
const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
  fileName:file.pathname,reportDiagnostics:true,
  compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022},
});
assert.deepEqual(diagnostics,[]);
const id=(n:number)=>'fd070000-0000-4000-8000-'+String(n).padStart(12,'0');
const linked={mode:'children',schoolId:id(1),child:id(2)} as const;
const row={yearId:id(3),termId:id(4),version:1};
const token='transport-unit-test-only';

// Test the exact adapter and real grammar with a controlled local response.
// This does not mint credentials or simulate an authenticated server.
function harness(status:number, text:string, additional:HeadersInit={}){
  const headers=new Headers({'cache-control':'no-store','content-type':'application/json'});
  for(const [field,value] of new Headers(additional))headers.set(field,value);
  const calls:unknown[][]=[];
  const streams={read:0,cancel:0,release:0};
  const bytes=new TextEncoder().encode(text);
  const reply={
    status,headers,
    body:{getReader:()=>({
      read:async()=>++streams.read===1?{done:false,value:bytes}:{done:true},
      cancel:async()=>{streams.cancel++;},
      releaseLock:()=>{streams.release++;},
    })},
  };
  const implementation={} as typeof import('../lib/family-report-availability-api.ts');
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(name==='server-only')return {};
    if(name==='./api')return {response:async(...args:unknown[])=>{calls.push(args);return reply;}};
    if(name==='./family-report-availability-contracts')return contracts;
    throw new Error('Unexpected availability adapter dependency');
  },implementation);
  const result=()=>implementation.checkExactReportAvailability(token,linked);
  return {
    result,
    assertUsedExactScope:()=>assert.deepEqual(calls,[[contracts.reportAvailabilityApiPath(linked),token]]),
    streams,
  };
}

test('complete HTTP 200 remains neutral for exact selected-child available and none',async()=>{
  for(const [body,state] of [[JSON.stringify([row]),{kind:'available'}],['[]',{kind:'none'}]] as const){
    const h=harness(200,body);
    assert.deepEqual(await h.result(),state);
    h.assertUsedExactScope();
    assert.deepEqual(h.streams,{read:2,cancel:1,release:1});
  }
});

test('non-200 successes cannot look available or empty even with otherwise exact JSON and headers',async()=>{
  for(const code of [201,202,203,204,205,206,226]){
    for(const body of [JSON.stringify([row]),'[]']){
      const h=harness(code,body);
      await assert.rejects(h.result(),{message:'Invalid report availability response.'});
      h.assertUsedExactScope();
      assert.deepEqual(h.streams,{read:0,cancel:1,release:1});
    }
  }
});

test('a range-marked response is unavailable even if it reports 200 and looks complete',async()=>{
  const h=harness(200,JSON.stringify([row]),{'content-range':'bytes 0-47/48'});
  await assert.rejects(h.result(),{message:'Invalid report availability response.'});
  h.assertUsedExactScope();
  assert.deepEqual(h.streams,{read:0,cancel:1,release:1});
});

test('exact status does not weaken existing no-store or JSON validation',async()=>{
  for(const headers of [{'cache-control':'public, max-age=30'},{'content-type':'text/plain'}] as HeadersInit[]){
    const h=harness(200,JSON.stringify([row]),headers);
    await assert.rejects(h.result(),{message:'Invalid report availability response.'});
    h.assertUsedExactScope();
    assert.deepEqual(h.streams,{read:0,cancel:1,release:1});
  }
});
