import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'6df86578-1765-4d01-89fd-'+String(n).padStart(12,'0');
const origin='http://127.0.0.1:8080',token='synthetic-timetable-manager';
const scope={schoolId:id(1),yearId:id(2),classId:id(3),termId:id(4)};
const subjectId=id(5);
const path='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+
  '/classes/'+scope.classId+'/terms/'+scope.termId+'/timetable';
const body={subjectId,weekday:2,startsAt:'09:10',endsAt:'09:45',room:null,teacherSubject:null};
const {teacherSubject:_notReturned,...echo}=body;
const exact={id:id(6),subjectCode:'FIXTURE',subjectLabel:'Synthetic subject',...echo};
const membership='/api/v1/me/schools';

function fixture(reply:Response,permissions=['academics.read','academics.manage']){
  const calls:{path:string;method:string;body?:string}[]=[],revalidated:string[]=[];
  const loaded=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,'');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    assert.ok(options?.method);
    calls.push({path:url.pathname,method:options.method,...(options.body?{body:String(options.body)}:{})});
    if(url.pathname===membership){
      assert.equal(options.method,'GET');
      return Response.json([{id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    }
    assert.equal(url.pathname,path);
    assert.equal(options.method,'POST');
    assert.deepEqual(JSON.parse(String(options.body)),body);
    return reply;
  };
  function load(file:string):Record<string,unknown>{
    const cached=loaded.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    loaded.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/cache')return {revalidatePath:(value:string)=>revalidated.push(value)};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(web,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=>token};
      return load([target,target+'.ts'].find(existsSync)??target);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const action=load(resolve(web,'app/workspace/[schoolId]/timetable/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/timetable/actions');
  const fields=new FormData();
  for(const [key,value] of Object.entries(body))fields.set(key,value===null?'':String(value));
  return {calls,revalidated,submit:()=>action.schedulePeriod(scope,fields)};
}
const submissions=[{path:membership,method:'GET'},{path,method:'POST',body:JSON.stringify(body)}];

test('timetable scheduling cannot confirm a different subject, weekday or school-local clock',async context=>{
  for(const [name,changed] of [
    ['subject',{subjectId:id(7)}],
    ['weekday',{weekday:3}],
    ['start',{startsAt:'09:20'}],
    ['end',{endsAt:'09:55'}],
  ] as const){
    await context.test(name,async()=>{
      const f=fixture(Response.json({...exact,...changed},{status:201}));
      assert.deepEqual(await f.submit(),{kind:'error',message:'We could not confirm the period. Reload the timetable before trying again.'});
      assert.deepEqual(f.calls,submissions);
      assert.deepEqual(f.revalidated,[]);
    });
  }
});

test('verified exact timetable success and ordinary conflict or denied scope behave as before',async()=>{
  const f=fixture(Response.json(exact,{status:201}));
  assert.deepEqual(await f.submit(),{kind:'success',message:'Weekly period scheduled.'});
  assert.deepEqual(f.calls,submissions);
  assert.deepEqual(f.revalidated,['/workspace/'+scope.schoolId+'/timetable']);
  const conflict=fixture(new Response(null,{status:409}));
  assert.match((await conflict.submit()).message??'',/^Timetable clash:/);
  assert.deepEqual(conflict.calls,submissions);
  assert.deepEqual(conflict.revalidated,[]);
  const readOnly=fixture(Response.json(exact,{status:201}),['academics.read']);
  assert.deepEqual(await readOnly.submit(),{kind:'error',message:'You do not have permission to schedule a period.'});
  assert.deepEqual(readOnly.calls,[{path:membership,method:'GET'}]);
  assert.deepEqual(readOnly.revalidated,[]);
});
