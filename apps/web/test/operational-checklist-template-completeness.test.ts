import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import type {ChecklistAdminSave} from '../app/workspace/[schoolId]/operational-checklist-admin/actions.ts';

type Adapter={
  getOperationalChecklistTemplates:(token:string,school:string)=>Promise<unknown>;
  getCompleteOperationalChecklistTemplates:(token:string,school:string)=>Promise<unknown>;
};
type Scope={school:string;kind:string};
type Actions={
  configureReviewedChecklist:(scope:Scope,prior:unknown,codes:string[],form:FormData)=>Promise<ChecklistAdminSave>;
  retireReviewedChecklist:(scope:Scope,prior:unknown,form:FormData)=>Promise<ChecklistAdminSave>;
};

const school='e278c001-0000-4000-8000-000000000001',id='e278c001-0000-4000-8000-000000000002';
const scope={school,kind:'OPENING'},codes=['SHARED_AREAS_READY'];
const path='/api/v1/schools/'+school+'/operational-checklists/templates';
const prior={id,kind:scope.kind,revision:1,version:1,state:'ACTIVE',itemCodes:codes};
const same=(a:unknown,b:unknown)=>JSON.stringify(a)===JSON.stringify(b);
const form=(revision:number)=>{
  const input=new FormData();input.set('confirmed','yes');input.set('expectedRevision',String(revision));return input;
};

function moduleFrom<T>(relative:string,names:string[],injected:Record<string,unknown>):T{
  const file=new URL(relative,import.meta.url);
  const source=readFileSync(file,'utf8').replace(/^import(?: [\s\S]*?)?;\r?$/gm,'').replace(/^export /gm,'');
  const js=stripTypeScriptTypes(source);
  return compileFunction(js+'\nreturn {'+names.join(',')+'};',Object.keys(injected),{filename:file.pathname})(...Object.values(injected));
}

function fixture(result:Response,canRead=true){
  const trace:unknown[][]=[];
  const proof={status:result.status,headers:result.headers,json:async()=>{
    trace.push(['decode']);return result.json();
  }};
  const response=async(...args:unknown[])=>{trace.push(args);return proof;};
  const writeChecklistTemplate=async(...args:unknown[])=>{trace.push(['PUT',...args]);return {id,revision:1,state:'ACTIVE'};};
  const retireChecklistTemplate=async(...args:unknown[])=>{trace.push(['POST',...args]);return {id,revision:2,state:'RETIRED'};};
  const parser={parse:(value:unknown)=>{
    if(!Array.isArray(value))throw Error('Synthetic malformed template array');
    return value;
  }};
  const adapter=moduleFrom<Adapter>('../lib/operational-checklist-day-api.ts',
    ['getOperationalChecklistTemplates','getCompleteOperationalChecklistTemplates'],{response,
      operationalChecklistPath:{shape:{school:{parse:(value:unknown)=>{assert.equal(value,school);return value;}}}},
      operationalChecklistTemplates:parser});
  const proofRead=adapter.getCompleteOperationalChecklistTemplates;
  const exact=<T,>(expected:T)=>({safeParse:(x:unknown)=>({success:same(x,expected),data:expected})});
  const identity={safeParse:(x:unknown)=>({success:true,data:x})};
  const action=moduleFrom<Actions>('../app/workspace/[schoolId]/operational-checklist-admin/actions.ts',
    ['configureReviewedChecklist','retireReviewedChecklist'],{
      headers:()=>new Headers({origin:'http://eduverse.test'}),appOrigin:()=>'http://eduverse.test',
      checklistAdminAccess:async(current:string,grant:string)=>{
        assert.equal(current,school);assert.equal(grant,'canConfigure');return {token:'synthetic',grants:{canRead}};
      },
      checklistAdminConfiguration:identity,checklistAdminKnownRevision:{safeParse:(x:string)=>({success:true,data:Number(x)})},
      checklistAdminRevision:identity,checklistAdminTemplateScope:exact(scope),operationalChecklistTemplate:{...identity,nullable:()=>identity},
      sameChecklistCodes:same,sameChecklistTemplate:same,ApiError:class extends Error{},
      getOperationalChecklistTemplates:adapter.getOperationalChecklistTemplates,getCompleteOperationalChecklistTemplates:proofRead,
      writeChecklistTemplate,retireChecklistTemplate,
    });
  return {trace,read:()=>proofRead('synthetic',school),
    create:()=>action.configureReviewedChecklist(scope,null,codes,form(0)),
    retire:()=>action.retireReviewedChecklist(scope,prior,form(1))};
}

const reply=(status=200,body:unknown=[],headers:HeadersInit={'cache-control':'no-store'})=>
  new Response(JSON.stringify(body),{status,headers});

test('only complete private template evidence may read a verified empty list; incomplete bodies never decode',async()=>{
  for(const result of [reply(202),reply(206),reply(200,[],{'cache-control':'no-store','content-range':'items 0-0/1'}),
    reply(200,[],{}),reply(200,[],{'cache-control':'public,max-age=60'})]){
    const f=fixture(result);
    await assert.rejects(f.read,/Incomplete operational checklist template list/);
    assert.deepEqual(f.trace,[[path,'synthetic']]);
  }
  const f=fixture(reply());
  assert.deepEqual(await f.read(),[]);
  assert.deepEqual(f.trace,[[path,'synthetic'],['decode']]);
});

test('partial or unparseable preflight never sends the reviewed Create PUT',async()=>{
  for(const result of [reply(202),reply(206),reply(200,[],{'cache-control':'no-store','content-range':'items 0-0/1'}),
    reply(200,[],{}),reply(200,{not:'a full list'})]){
    const f=fixture(result),outcome=await f.create();
    assert.equal(outcome.kind,'invalid');
    assert.match(outcome.message??'',/Nothing was submitted/);
    assert.equal(f.trace.some(([name])=>name==='PUT'),false);
  }
  const f=fixture(reply()),outcome=await f.create();
  assert.equal(outcome.kind,'saved');
  assert.deepEqual(f.trace,[[path,'synthetic'],['decode'],['PUT','synthetic',scope,{expectedRevision:0,itemCodes:codes}]]);
});

test('partial preflight with the exact visible row still cannot POST retirement',async()=>{
  const f=fixture(reply(206,[prior]));
  const outcome=await f.retire();
  assert.equal(outcome.kind,'invalid');
  assert.match(outcome.message??'',/Nothing was submitted/);
  assert.deepEqual(f.trace,[[path,'synthetic']]);
  const verified=fixture(reply(200,[prior]));
  assert.equal((await verified.retire()).kind,'saved');
  assert.deepEqual(verified.trace,[[path,'synthetic'],['decode'],['POST','synthetic',scope,{expectedRevision:1}]]);
});

test('configure-only revision-zero operation never reads or decodes template list',async()=>{
  const f=fixture(reply(206),false),outcome=await f.create();
  assert.equal(outcome.kind,'saved');
  assert.deepEqual(f.trace,[['PUT','synthetic',scope,{expectedRevision:0,itemCodes:codes}]]);
});
