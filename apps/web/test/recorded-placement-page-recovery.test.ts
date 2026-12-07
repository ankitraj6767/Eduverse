import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const root=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'6652a628-a07b-4df8-85f5-'+String(n).padStart(12,'0');
const school=id(1),student=id(2),other=id(3),from='exact.student_7';
const current='/api/v1/me/schools',record='/api/v1/schools/'+school+'/students/'+student,history=record+'/placements';
const origin='http://127.0.0.1:8080',base='/workspace/'+school+'/students/'+student;
const scope='app/workspace/[schoolId]/students/[studentId]/placements/page.tsx';
const denied=new Error('Not found'), signedOut=new Error('Sign-in redirect');
const profile={id:student,studentNumber:'STUDENT-TEST',displayName:'Fictional Learner',revision:1};
const row={yearId:id(11),yearLabel:'Earlier synthetic year',startsOn:'2025-04-01',endsOn:'2026-03-31',
  classId:id(22),classLabel:'Earlier class',section:'A'};

function fixture(reply:Response|Error,permissions=['academics.read','students.read']){
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(input,options)=>{
    assert.ok(input instanceof URL);
    assert.equal(input.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-placement-staff');
    calls.push(input.pathname+input.search);
    if(input.pathname===current)return Response.json([{id:school,displayName:'Synthetic School',slug:'synthetic',permissions}]);
    if(input.pathname===record)return Response.json(profile);
    if(input.pathname===history){
      if(reply instanceof Error)throw reply;
      return reply;
    }
    return assert.fail('Unexpected exact GET '+input.pathname);
  };
  function load(file:string):Record<string,unknown>{
    const previous=modules.get(file);
    if(previous)return previous;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{
        assert.equal(path,'/workspace');throw signedOut;
      }};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(root,'lib/auth'))return {sessionToken:async()=> 'synthetic-placement-staff'};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const {default:page}=load(resolve(root,scope)) as typeof import('../app/workspace/[schoolId]/students/[studentId]/placements/page');
  return {calls,async render(schoolId=school, query:Record<string,string|string[]|undefined>={from}){
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId,studentId:student}),searchParams:Promise.resolve(query)}));
  }};
}

test('a lost exact history connection offers only an explicit same-student retry, not a false empty',async()=>{
  const lost=fixture(new TypeError('Private connection diagnostic'));
  const html=await lost.render();
  assert.match(html,/Could not verify recorded placements/);
  assert.ok(html.includes('href="'+base+'/placements?from='+from+'">Retry this placement history'));
  assert.ok(html.includes('href="'+base+'?from='+from+'">Back to this student record'));
  assert.doesNotMatch(html,/Fictional Learner|Earlier synthetic year|Open class roster|Private connection diagnostic|No academic placements were returned/);
  assert.deepEqual(lost.calls,[current,record,history]);

  const recovered=fixture(Response.json([row]));
  const fresh=await recovered.render();
  assert.match(fresh,/Fictional Learner/);
  assert.match(fresh,/Earlier synthetic year/);
  assert.match(fresh,/They do not confirm current enrollment, transfers or promotions/);
  assert.doesNotMatch(fresh,/Retry this placement history/);
  assert.deepEqual(recovered.calls,[current,record,history]);
});

test('only complete empty JSON shows no rows and native denial stays distinct from retry',async()=>{
  const empty=fixture(Response.json([]));
  const html=await empty.render();
  assert.match(html,/No academic placements were returned for this student/);
  assert.doesNotMatch(html,/Retry this placement history/);
  assert.deepEqual(empty.calls,[current,record,history]);

  const partial=fixture(Response.json([],{status:206}));
  const notEmpty=await partial.render();
  assert.match(notEmpty,/Retry this placement history/);
  assert.doesNotMatch(notEmpty,/No academic placements were returned|Fictional Learner/);
  assert.deepEqual(partial.calls,[current,record,history]);

  for(const [status,error] of [[401,signedOut],[403,denied],[404,denied]] as const){
    const refused=fixture(new Response('Private native refusal',{status}));
    await assert.rejects(refused.render(),error);
    assert.deepEqual(refused.calls,[current,record,history]);
  }
  const missingGrant=fixture(Response.json([]),['students.read']);
  await assert.rejects(missingGrant.render(),denied);
  assert.deepEqual(missingGrant.calls,[current]);
  const wrongSchool=fixture(Response.json([]));
  await assert.rejects(wrongSchool.render(other),denied);
  assert.deepEqual(wrongSchool.calls,[current]);
});
