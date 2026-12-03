import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import {z} from 'zod';
import * as contracts from '../lib/report-template-contracts.ts';

const school='c07f6910-0c06-44e1-a973-000000000100';
const other='c07f6910-0c06-44e1-a973-000000000101';
const source='c07f6910-0c06-44e1-a973-000000000102';
const created='c07f6910-0c06-44e1-a973-000000000103';
const root='/api/v1/schools/'+school+'/report-card-templates';
const origin='https://synthetic.test';
const seed={id:source,key:'main-report',label:'Synthetic source',version:4,
  sections:[{kind:'TEACHER_REMARKS',heading:'Teacher notes'},{kind:'EXAM_RESULTS',heading:'Original marks'}]};
const payload={key:'new-report',expectedVersion:0,label:'Synthetic copy',sections:seed.sections};
class ApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic API failure');this.status=status;}
}
const external=createRequire(import.meta.url);
function load<T>(path:string, deps:Record<string,unknown>):T{
  const file=new URL(path,import.meta.url);
  const body=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText;
  const exports={};
  compileFunction(body,['require','exports'])((key:string)=>Object.hasOwn(deps,key)?deps[key]:external(key),exports);
  return exports as T;
}
function setup({get=()=>Response.json(seed),post=()=>Response.json({...payload,id:created,version:1},{status:201}),
  permissions=[contracts.REPORT_TEMPLATE_CONFIGURE],requestOrigin=origin}:{
    get?:()=>Response;post?:()=>Response;permissions?:string[];requestOrigin?:string;
  }={}){
  const trace:unknown[][]=[];
  const api={ApiError,
    async memberships(token:string){assert.equal(token,'synthetic-configurator');trace.push(['membership']);return [{id:school,permissions}];},
    async response(path:string,token:string,input?:unknown,method='GET'){
      assert.equal(token,'synthetic-configurator');trace.push([method,path,input]);
      return method==='POST'?post():get();
    }};
  const helper=load<typeof import('../lib/report-template-api.ts')>('../lib/report-template-api.ts',
    {'server-only':{},'./api':api,'./report-template-contracts':contracts});
  const action=load<typeof import('../app/workspace/[schoolId]/report-card-templates/actions.ts')>(
    '../app/workspace/[schoolId]/report-card-templates/actions.ts',{
      'next/cache':{revalidatePath:(p:string)=>trace.push(['invalidate',p])},
      'next/headers':{headers:()=>new Headers({origin:requestOrigin})},
      '../../../../lib/api':api,'../../../../lib/contracts':{schoolIdSchema:z.uuid()},
      '../../../../lib/auth':{appOrigin:()=>origin,sessionToken:()=>Promise.resolve('synthetic-configurator')},
      '../../../../lib/report-template-api':helper,'../../../../lib/report-template-contracts':contracts,
    });
  const form=(key=payload.key,confirm=true)=>{
    const form=new FormData();form.set('key',key);form.set('label',payload.label);
    if(confirm)form.set('confirmedCopy','yes');
    form.set('expectedVersion','42');form.set('sourceKey','forged');
    for(const part of seed.sections){form.append('kind',part.kind);form.append('heading',part.heading);}
    return form;
  };
  return {trace,form,copy:(form:FormData,selected=source,tenant=school)=>action.appendTemplate(tenant,undefined,form,selected),
    append:(form:FormData)=>action.appendTemplate(school,source,form)};
}
test('separate template copy checks current configuration authority, reads the exact source and creates only version 1 under the new key',async()=>{
  const f=setup();
  const result=await f.copy(f.form());
  assert.deepEqual(result.saved,{id:created,version:1});
  assert.match(result.message!,/source was not changed/);
  assert.deepEqual(f.trace,[['membership'],['GET',root+'/'+source,undefined],['POST',root,payload],
    ['invalidate',contracts.reportTemplateUrl(school)]]);
});
test('source scope, same-origin authority, confirmation and a genuinely different key gate the create request',async()=>{
  const noOrigin=setup({requestOrigin:'https://outside.synthetic.test'});
  const readOnly=setup({permissions:[contracts.REPORT_TEMPLATE_DRAFT]});
  const noConfirm=setup();
  const mixed=setup();
  const sameKey=setup();
  assert.equal((await noOrigin.copy(noOrigin.form())).kind,'error');
  assert.equal((await readOnly.copy(readOnly.form())).kind,'error');
  assert.equal((await noConfirm.copy(noConfirm.form('new-report',false))).kind,'error');
  assert.equal((await mixed.copy(mixed.form(),source,other)).kind,'error');
  assert.match((await sameKey.copy(sameKey.form(seed.key))).message!,/different permanent key/);
  assert.deepEqual([noOrigin.trace,readOnly.trace,noConfirm.trace,mixed.trace,sameKey.trace],
    [[],[['membership']],[],[['membership']],[['membership'],['GET',root+'/'+source,undefined]]]);
});
test('a partial, malformed, missing or nonmatching exact copy source cannot reach the create endpoint',async()=>{
  for(const get of [()=>Response.json(seed,{status:206}),
    ()=>Response.json(seed,{headers:{'Content-Range':'items 0-0/1'}}),
    ()=>Response.json({...seed,id:created}),()=>new Response('{',{headers:{'Content-Type':'application/json'}}),
    ()=>{throw new ApiError(404);}]){
    const f=setup({get});
    assert.equal((await f.copy(f.form())).kind,'error');
    assert.deepEqual(f.trace,[['membership'],['GET',root+'/'+source,undefined]]);
  }
});
test('uncertain new-key response is not a success or a retry; known key collision is distinct from uncertainty',async()=>{
  for(const post of [()=>{throw new ApiError(503);},
    ()=>Response.json({...payload,id:source,version:1},{status:201}),
    ()=>Response.json({...payload,id:created,version:1},{status:201,headers:{'Content-Range':'items 0-0/1'}})]){
    const f=setup({post});
    const result=await f.copy(f.form());
    assert.equal(result.kind,'uncertain');
    assert.equal(result.saved,undefined);
    assert.deepEqual(f.trace,[['membership'],['GET',root+'/'+source,undefined],['POST',root,payload]]);
  }
  const conflict=setup({post:()=>{throw new ApiError(409);}});
  assert.equal((await conflict.copy(conflict.form())).kind,'conflict');
  assert.deepEqual(conflict.trace,[['membership'],['GET',root+'/'+source,undefined],['POST',root,payload]]);
});
test('normal append stays on the existing permanent key and current reviewed source version',async()=>{
  const appended={...payload,key:seed.key,expectedVersion:4};
  const f=setup({post:()=>Response.json({...appended,id:created,version:5},{status:201})});
  assert.deepEqual((await f.append(f.form())).saved,{id:created,version:5});
  assert.deepEqual(f.trace,[['membership'],['GET',root+'/'+source,undefined],['POST',root,appended],
    ['invalidate',contracts.reportTemplateUrl(school)]]);
});

test('queued copy actions preserve the first success or unconfirmed outcome without making another request',async()=>{
  type Save=import('../app/workspace/[schoolId]/report-card-templates/actions.ts').TemplateSaveState;
  type Reduce=(previous:Save, form:FormData)=>Promise<Save>;
  const outcomes:('success'|'uncertain'|'network error')[]=['success','uncertain','network error'];
  for(const outcome of outcomes){
    const queuedReducers:Reduce[]=[];
    let writes=0;
    const control=load<typeof import('../app/workspace/[schoolId]/report-card-templates/form')>(
      '../app/workspace/[schoolId]/report-card-templates/form.tsx',{
        'react':{
          useState:<T,>(seed:T)=>[seed,()=>{}],
          useSyncExternalStore:()=>true,
          useActionState:(submit:Reduce,idle:Save)=>{queuedReducers.push(submit);return [idle,()=>{},false];},
        },
        'next/link':()=>null,
        '../../../../lib/report-template-contracts':contracts,'./templates.module.css':{},
        './actions':{async appendTemplate(){
          writes++;
          if(outcome==='network error')throw TypeError('Synthetic lost browser response');
          return outcome==='success'?{kind:'success',saved:{id:created,version:1}}:{kind:'uncertain'};
        }},
      });
    control.ReportTemplateEditor({schoolId:school,template:contracts.reportTemplateSchema.parse(seed),copying:true});
    const action=queuedReducers.at(-1);
    assert.ok(action);
    const first=await action({kind:'idle'},new FormData());
    assert.equal(first.kind,outcome==='success'?'success':'uncertain');
    const queued=await action(first,new FormData());
    assert.equal(queued,first);
    assert.equal(writes,1);
  }
});
