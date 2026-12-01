import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {ModuleState} from '../app/workspace/[schoolId]/modules/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const route='app/workspace/[schoolId]/modules';
const school='31c190a2-1cd1-4d09-aadc-000000000001', key='attendance', origin='https://eduverse.example';
const api='/api/v1/schools/'+school+'/modules/'+key;
const setting={key,enabled:false,revision:5};
const receipt={key,enabled:true,revision:6};
type Submit=(previous:ModuleState,data:FormData)=>Promise<ModuleState>;
const data=()=>{const form=new FormData();form.set('revision','5');form.set('enabled','true');return form;};

function fixture(reply:()=>Response){
  const calls:string[]=[],invalidations:string[]=[];
  let state:ModuleState={kind:'idle'},submit:Submit|undefined;
  const request:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(url.search,'');assert.equal(url.pathname,api);
    assert.equal(options?.method,'PUT');assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('authorization'),'Bearer synthetic-school-admin');
    assert.deepEqual(JSON.parse(String(options?.body)),{enabled:true,expectedRevision:5});
    calls.push(url.pathname);return reply();
  };
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>invalidations.push(path)};
      if(name==='react')return {
        useActionState:(callback:Submit)=>{submit=callback;return [state,()=>{},false];},
        useState:()=>[true,()=>{}],useEffect:()=>{},
      };
      if(!name.startsWith('.'))return external(name);
      const absolute=resolve(dirname(file),name);
      if(absolute===resolve(web,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=>'synthetic-school-admin'};
      return load([absolute,absolute+'.ts',absolute+'.tsx'].find(existsSync)??absolute);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  const form=load(resolve(web,route,'form.tsx')) as typeof import('../app/workspace/[schoolId]/modules/form.tsx');
  return {calls,invalidations,render(){
    return renderToStaticMarkup(form.ModuleForm({school,module:setting,label:'Attendance'}));
  },async submit(){
    assert.ok(submit);state=await submit(state,data());return state;
  }};
}

test('admin module save requires the committed exact enabled state, next revision, and whole synchronous response',async()=>{
  for(const candidate of [
    ()=>Response.json({...receipt,enabled:false}),
    ()=>Response.json({...receipt,revision:5}),
    ()=>Response.json({...receipt,revision:7}),
    ()=>Response.json({...receipt,key:'website'}),
    ()=>Response.json(receipt,{status:202}),
    ()=>Response.json(receipt,{status:206}),
    ()=>Response.json(receipt,{headers:{'content-range':'bytes 0-31/62'}}),
    ()=>new Response('{\"key\":',{headers:{'content-type':'application/json'}}),
    ()=>new Response(null,{status:503}),
    ()=>{throw new DOMException('Synthetic timeout','TimeoutError');},
  ]){
    const f=fixture(candidate);f.render();
    const result=await f.submit();
    assert.equal(result.kind,'uncertain','must not confirm a non-matching module receipt');
    assert.equal(result.setting,undefined);
    const html=f.render();
    assert.match(html,/Could not confirm whether this module setting was saved/);
    assert.match(html,/<fieldset[^>]+disabled=""/);
    assert.match(html,/<button type="submit" disabled=""/);
    assert.match(html,/Reload settings/);
    assert.doesNotMatch(html,/Module settings saved/);
    assert.equal(await f.submit(),result,'already queued callbacks do not resend after uncertainty');
    assert.deepEqual(f.calls,[api]);assert.deepEqual(f.invalidations,[]);
  }
});

test('a native exact receipt succeeds; conflict and denial preserve their distinct existing outcomes',async()=>{
  const valid=fixture(()=>Response.json(receipt));valid.render();
  assert.deepEqual(await valid.submit(),{kind:'success',setting:receipt,message:'Module settings saved.'});
  const confirmed=valid.render();
  assert.match(confirmed,/<input type="hidden" name="revision" value="6"/);
  assert.match(confirmed,/Module settings saved/);
  assert.deepEqual(valid.calls,[api]);assert.deepEqual(valid.invalidations,['/workspace/'+school+'/modules']);
  for(const [status,expected] of [[409,'conflict'],[401,'error'],[403,'error']] as const){
    const denial=fixture(()=>new Response(null,{status}));denial.render();
    assert.equal((await denial.submit()).kind,expected);
    assert.doesNotMatch(denial.render(),/Module settings saved|Could not confirm whether/);
    assert.deepEqual(denial.calls,[api]);assert.deepEqual(denial.invalidations,[]);
  }
});
