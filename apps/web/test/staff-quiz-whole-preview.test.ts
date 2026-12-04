import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'bd8904ab-1ac2-4d46-a633-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3),courseId:id(4)},quizId=id(5);
const endpoint='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+'/classes/'+scope.classId+
  '/learning-courses/'+scope.courseId+'/quizzes/'+quizId;
const item={quiz:{id:quizId,title:'Synthetic quiz',state:'DRAFT',revision:2},
  questions:[{id:id(6),position:1,prompt:'Synthetic prompt',choices:['First','Second'],correctIndex:1}]};
function fixture(result:()=>Response){
  const modules=new Map<string,Record<string,unknown>>(),trace:string[]=[];
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(url.pathname,endpoint);assert.equal(url.search,'');
    assert.equal(options?.method,'GET');assert.equal(options?.cache,'no-store');assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-token');
    trace.push(url.pathname);
    return result();
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const locate=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      return load([target,target+'.ts'].find(existsSync)??target);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      locate,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const api=load(resolve(web,'lib/staff-quiz-api.ts')) as typeof import('../lib/staff-quiz-api.ts');
  return {trace,read:()=>api.exactStaffQuizPreview('synthetic-token',scope,quizId),
    staff:()=>api.exactStaffQuiz('synthetic-token',scope,quizId)};
}
test('whole exact preview returns only question text, choices and order; staff key view is unchanged',async()=>{
  const f=fixture(()=>Response.json(item));
  assert.deepEqual(await f.read(),{quiz:item.quiz,questions:[{position:1,prompt:'Synthetic prompt',choices:['First','Second']}]});
  assert.deepEqual(await f.staff(),item);
  assert.deepEqual(f.trace,[endpoint,endpoint]);
});
test('a shape-valid partial, ranged, malformed or wrong exact paper cannot populate the rehearsal',async()=>{
  const variants=[
    ()=>Response.json(item,{status:206}),()=>Response.json(item,{status:202}),
    ()=>Response.json(item,{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>new Response(JSON.stringify(item),{headers:{'Content-Type':'text/plain'}}),
    ()=>new Response('broken',{headers:{'Content-Type':'application/json'}}),
    ()=>Response.json({...item,quiz:{...item.quiz,id:id(7)}}),
    ()=>Response.json({...item,questions:[{...item.questions[0],position:2}]}),
  ];
  for(const reply of variants){
    const f=fixture(reply);assert.equal(await f.read(),null);assert.deepEqual(f.trace,[endpoint]);
  }
  const partial=fixture(()=>Response.json(item,{status:206}));
  assert.deepEqual(await partial.staff(),item,'guard is preview-only; paper and authoring paths are untouched');
});
test('authorization and exact lookup denials remain hard; the preview never substitutes a different paper',async()=>{
  for(const status of [401,403,404]){
    const f=fixture(()=>new Response(null,{status}));
    await assert.rejects(f.read(),{status});
    assert.deepEqual(f.trace,[endpoint]);
  }
});
