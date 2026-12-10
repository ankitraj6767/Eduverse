import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import {z} from 'zod';
import * as contracts from '../lib/learning-staff-contracts.ts';

const id=(n:number)=>'ed0f0000-7aab-4100-8100-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3)};
const course=id(4),origin='https://eduverse-course.fixture.test',token='synthetic-staff';
const path='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+'/classes/'+scope.classId+'/learning-courses/'+course;
const book={id:course,subjectId:id(5),subjectLabel:'Fixture subject',title:'Reviewed title',summary:'Reviewed plain text',
  state:'DRAFT' as 'DRAFT'|'PUBLISHED'|'ARCHIVED',revision:3};
const lesson={id:id(6),position:1,title:'Reviewed lesson',body:'Inert lesson'};
const people='/workspace/'+scope.schoolId+'/learning-courses';
const wantRetry={kind:'stale',message:'The save could not be confirmed. Reload the current course list before trying again.'};

function load<T>(path:string,deps:Record<string,unknown>):T {
  const filename=new URL(path,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(filename,'utf8'),{
    fileName:filename.pathname,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022},
  });
  assert.deepEqual(diagnostics,[]);
  const exports={} as T;
  compileFunction(outputText,['require','exports'])((specifier:string)=>{
    assert.ok(Object.hasOwn(deps,specifier),'Unexpected dependency '+specifier);
    return deps[specifier];
  },exports);
  return exports;
}

function fixture(target:'PUBLISHED'|'ARCHIVED',reply:(after:typeof book)=>Response) {
  let row={...book,state:target==='PUBLISHED'?'DRAFT' as const:'PUBLISHED' as const} as typeof book;
  const calls:unknown[][]=[],refreshed:string[]=[];
  class ApiError extends Error { readonly status:number; constructor(status:number){super('synthetic');this.status=status;} }
  const api=load<typeof import('../lib/learning-staff-api.ts')>('../lib/learning-staff-api.ts',{
    'server-only':{},zod:{z},'./learning-staff-contracts':contracts,
    './api':{response:async(p:string,t:string,data?:unknown,method?:string)=>{
      calls.push([p,t,data,method]);
      if(p===path)return Response.json({course:row,lessons:[lesson]});
      assert.equal(p,path+'/publication');
      assert.equal(method,'PUT');
      assert.deepEqual(data,{state:target,expectedRevision:3});
      row={...row,revision:4,state:target};
      return reply(row);
    }},
  });
  const actions=load<typeof import('../app/workspace/[schoolId]/learning-courses/actions.ts')>(
    '../app/workspace/[schoolId]/learning-courses/actions.ts',{
      'next/cache':{revalidatePath:(p:string)=>refreshed.push(p)},
      'next/headers':{headers:async()=>new Headers({origin})},
      '../../../../lib/api':{ApiError},'../../../../lib/auth':{appOrigin:()=>origin},
      '../../../../lib/learning-staff-api':api,'../../../../lib/learning-staff-contracts':contracts,
      './access':{scopedLearningAccess:async(s:typeof scope,managed:boolean)=>{
        assert.deepEqual(s,scope);assert.equal(managed,true);return {token};
      }},
    });
  return {calls,refreshed,run:()=>{
    const form=new FormData();
    form.set('confirmed','yes');form.set('state',target);form.set('expectedRevision','3');
    return actions.changeCoursePublication(scope,course,form);
  }};
}

for(const target of ['PUBLISHED','ARCHIVED'] as const){
  test(target+' refuses incomplete or unrelated receipts and does not retry a committed transition',async()=>{
    const replies=[
      (row:typeof book)=>Response.json(row,{status:202}),
      (row:typeof book)=>Response.json(row,{status:206}),
      (row:typeof book)=>Response.json(row,{headers:{'Content-Range':'bytes 0-8/100'}}),
      (row:typeof book)=>new Response(JSON.stringify(row),{headers:{'Content-Type':'text/plain'}}),
      (row:typeof book)=>new Response(JSON.stringify(row),{headers:{'Content-Type':'application/json; charset=utf-8, text/plain'}}),
      (row:typeof book)=>Response.json({...row,title:'Another title'}),
      (row:typeof book)=>Response.json({...row,summary:'Another summary'}),
      (row:typeof book)=>Response.json({...row,subjectId:id(7)}),
    ];
    for(const reply of replies){
      const f=fixture(target,reply);
      assert.deepEqual(await f.run(),wantRetry);
      assert.deepEqual(f.calls,[[path,token,undefined,undefined],[path+'/publication',token,{state:target,expectedRevision:3},'PUT']]);
      assert.deepEqual(f.refreshed,[]);
      assert.equal((await f.run()).kind,'stale');
      assert.equal(f.calls.filter(call=>call[3]==='PUT').length,1);
      assert.deepEqual(f.refreshed,[]);
    }
  });
  test(target+' verifies the exact receipt, allowing a current subject display label',async()=>{
    const f=fixture(target,row=>Response.json({...row,subjectLabel:'Current subject display label'}));
    assert.equal((await f.run()).kind,'success');
    assert.deepEqual(f.refreshed,[people,people+'/'+course]);
    assert.equal(f.calls.filter(call=>call[3]==='PUT').length,1);
  });
}
