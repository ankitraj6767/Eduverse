import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as react from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {openMySurvey,sealMySurvey,staffBallotDigest} from '../lib/my-staff-survey-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const folder=resolve(web,'app/workspace/[schoolId]/my-staff-surveys');
const school='a3a87c20-3f09-4317-854b-76f8f6e90001',survey='a3a87c20-3f09-4317-854b-76f8f6e90002';
const otherSchool='a3a87c20-3f09-4317-854b-76f8f6e90003';
const origin='http://127.0.0.1:8080',token='synthetic-current-staff',key=new Uint8Array(32).fill(41);
const membership='/api/v1/me/schools',prefix='/api/v1/schools/'+school;
const caps=prefix+'/staff-surveys/capabilities',ballot=prefix+'/my-staff-surveys/'+survey;
const questions=[{prompt:'Synthetic workplace topic?',choices:['Option A','Option B']}];
const privacyNotice='Confidential, not anonymous.';
const ballotDefinition={id:survey,title:'Synthetic staff survey',privacyNotice,submitted:false,state:'OPEN' as const,questions};
type E=react.ReactElement<Record<string,unknown>>;
function elements(node:unknown):E[]{
  if(Array.isArray(node))return node.flatMap(elements);
  if(!react.isValidElement<Record<string,unknown>>(node))return [];
  return [node,...elements(node.props.children)];
}
function fixture({allow=true,tokenValue=token,ballotStatus=200,submitted=true,closed=false,wrongId=false,unknownWrite=false,range=false,requestOrigin=origin}:{
  allow?:boolean;tokenValue?:string;ballotStatus?:number;submitted?:boolean;closed?:boolean;wrongId?:boolean;unknownWrite?:boolean;range?:boolean;requestOrigin?:string;
}={}){
  const calls:{method:string;path:string;body:unknown}[]=[],modules=new Map<string,Record<string,unknown>>();
  const values:unknown[]=[];
  let slot=0,transition:Promise<void>=Promise.resolve();
  const hooks={...react,useSyncExternalStore:()=>true,useEffect:()=>{},useRef:(current:unknown)=>({current}),
    useState:(initial:unknown)=>{
      const position=slot++;
      if(!(position in values))values[position]=typeof initial==='function'?initial():initial;
      return [values[position],(next:unknown)=>{values[position]=typeof next==='function'?next(values[position]):next;}];
    },
    useTransition:()=>[false,(go:()=>Promise<void>)=>{transition=go();}],
  };
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+tokenValue);
    assert.equal(url.search,'');
    const body=typeof options?.body==='string'?JSON.parse(options.body) as unknown:undefined;
    const path=url.pathname,method=options?.method??'';
    calls.push({method,path,body});
    if(path===membership)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:allow?['surveys.respond']:[]}]);
    if(path===caps)return Response.json({canRespond:allow,canManage:false,canReadResults:false,privacyNotice,authorGuidance:'Synthetic staff survey only'});
    if(path===ballot&&method==='GET')return [200,206].includes(ballotStatus)?Response.json({
      ...ballotDefinition,id:wrongId?otherSchool:survey,submitted,state:closed?'CLOSED':'OPEN',questions:closed?[]:questions,
    },{status:ballotStatus,headers:range?{'content-range':'bytes 0-39/200'}:undefined}):new Response(null,{status:ballotStatus});
    if(path===ballot+'/responses'&&method==='POST'&&unknownWrite)return new Response(null,{status:503});
    assert.fail('Unexpected request: '+method+' '+path);
  };
  function load(file:string):Record<string,unknown>{
    const previous=modules.get(file);if(previous)return previous;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='react')return hooks;
      if(name==='next/navigation')return {notFound:()=>assert.fail('outside this control'),redirect:()=>assert.fail('outside this control')};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:requestOrigin})};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>key,sessionToken:async()=>tokenValue,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  function render(props:Record<string,unknown>){
    slot=0;
    const Component=load(resolve(folder,'ballot.tsx')).ConfidentialBallot as (args:Record<string,unknown>)=>react.ReactNode;
    const tree=Component(props);
    return {tree,html:renderToStaticMarkup(tree)};
  }
  return {calls,load,render,values,afterInteraction:()=>transition};
}
const submit=({tree}:{tree:react.ReactNode})=>{
  const onSubmit=elements(tree).find(node=>node.type==='form')?.props.onSubmit;
  assert.equal(typeof onSubmit,'function');
  (onSubmit as (event:{preventDefault:()=>void})=>void)({preventDefault(){}});
};
const onButton=({tree}:{tree:react.ReactNode},label:string)=>{
  const handler=elements(tree).find(node=>node.type==='button'&&node.props.children===label)?.props.onClick;
  assert.equal(typeof handler,'function','missing manual '+label+' action');
  (handler as ()=>void)();
};
const sealStatus=(actor=token,selectedSchool=school)=>sealMySurvey(key,actor,selectedSchool,{kind:'ballot',survey});
const sealReview=()=>sealMySurvey(key,token,school,{kind:'review',survey,operation:'a3a87c20-3f09-4317-854b-76f8f6e90004',picks:[1]});
const getPaths=(f:ReturnType<typeof fixture>)=>f.calls.map(({method,path})=>method+' '+path);
const actions=(f:ReturnType<typeof fixture>)=>f.load(resolve(folder,'actions.ts')) as typeof import('../app/workspace/[schoolId]/my-staff-surveys/actions.ts');

async function pendingBallot(f:ReturnType<typeof fixture>,outcome?:{kind:'error';message:string}){
  const statusSelection=await sealStatus(),selection=await sealReview();
  const statusUrl='/workspace/'+school+'/my-staff-surveys?selection='+statusSelection;
  const props={school,selection:statusSelection,statusUrl,questions};
  f.values.push([],{kind:'ready',selection,statusSelection,selected:[{prompt:questions[0].prompt,choice:'Option B'}]},outcome,true);
  return {props,choices:()=>f.render(props)};
}

test('real confidential review offers manual read-only status after an ambiguous submission',async()=>{
  const f=fixture({unknownWrite:true});
  const {props}=await pendingBallot(f);
  submit(f.render(props));
  await f.afterInteraction();
  const ambiguous=f.render(props);
  const writes=f.calls.filter(({method})=>method==='POST');
  assert.equal(writes.length,1);
  assert.doesNotMatch(ambiguous.html,/Option B/);
  onButton(ambiguous,'Check submission status');
  await f.afterInteraction();
  const verified=f.render(props).html;
  assert.match(verified,/A response is recorded for this account/);
  assert.doesNotMatch(verified,/Option B|Retry same response/);
  assert.deepEqual(getPaths(f),['GET '+membership,'GET '+caps,'POST '+ballot+'/responses',
    'GET '+membership,'GET '+caps,'GET '+ballot]);
  assert.equal(f.calls.at(-1)?.body,undefined);
});

test('fresh preparation seals a separate exact read-only intent alongside the existing exact response',async()=>{
  const f=fixture({submitted:false});
  const selection=await sealMySurvey(key,token,school,{kind:'prepare',survey,digest:staffBallotDigest(ballotDefinition)});
  const prepared=await actions(f).prepareStaffBallot({school,selection,picks:[1]});
  assert.equal(prepared.kind,'ready');
  if(prepared.kind!=='ready')return;
  assert.deepEqual(await openMySurvey(key,token,school,prepared.statusSelection),{kind:'ballot',survey});
  const reviewed=await openMySurvey(key,token,school,prepared.selection);
  assert.equal(reviewed?.kind,'review');
  assert.deepEqual(reviewed?.kind==='review'?reviewed.picks:[],[1]);
  assert.deepEqual(getPaths(f),['GET '+membership,'GET '+caps,'GET '+ballot]);
});

test('open and unrecorded observation preserves only the same deliberate operation; no check auto-submits',async()=>{
  const f=fixture({submitted:false,unknownWrite:true});
  const {choices}=await pendingBallot(f);
  submit(choices());
  await f.afterInteraction();
  onButton(choices(),'Check submission status');
  await f.afterInteraction();
  const after=choices();
  assert.match(after.html,/No response was recorded when checked/);
  assert.match(after.html,/Retry same response/);
  assert.doesNotMatch(after.html,/Option B|Edit selections/);
  assert.equal(f.calls.filter(({method})=>method==='POST').length,1);
  submit(after);
  await f.afterInteraction();
  const received=f.calls.filter(({method})=>method==='POST');
  assert.equal(received.length,2);
  assert.deepEqual(received[0],received[1]);
});

test('closed or denied verification stops old review; still-unknown verification never claims a response',async()=>{
  const recordedError={kind:'error' as const,message:'Unconfirmed'};
  for(const [options,expected] of [
    [{closed:true,submitted:false},/survey is closed/],
    [{ballotStatus:403},/not available to this staff account/],
    [{allow:false},/not available to this staff account/],
  ] as const){
    const f=fixture(options),{choices}=await pendingBallot(f,recordedError);
    onButton(choices(),'Check submission status');
    await f.afterInteraction();
    const html=choices().html;
    assert.match(html,expected);
    assert.doesNotMatch(html,/Retry same response|Option B|Edit selections/);
    assert.ok(f.calls.every(({method,body})=>method==='GET'&&body===undefined));
    if('allow' in options)assert.ok(!getPaths(f).includes('GET '+ballot));
  }
  for(const options of [{ballotStatus:503},{ballotStatus:206},{range:true},{wrongId:true}]){
    const f=fixture(options),{choices}=await pendingBallot(f,recordedError);
    onButton(choices(),'Check submission status');
    await f.afterInteraction();
    const html=choices().html;
    assert.match(html,/Submission status could not be checked/);
    assert.doesNotMatch(html,/A response is recorded|No response was recorded|Option B/);
    assert.match(html,/Retry same response/);
    assert.ok(f.calls.every(({method,body})=>method==='GET'&&body===undefined));
  }
});

test('read-only action refuses other-school/session/intent, extra answers, or wrong origin without an exact read',async()=>{
  const status=await sealStatus();
  for(const [options,schoolInput,selection,extras] of [
    [{},otherSchool,status,{}],
    [{},school,await sealStatus(token,otherSchool),{}],
    [{tokenValue:'other-synthetic-staff'},school,status,{}],
    [{},school,await sealReview(),{}],
    [{},school,status,{picks:[1]}],
    [{requestOrigin:'https://unrelated.example.test'},school,status,{}],
  ] as const){
    const f=fixture(options);
    assert.equal(await actions(f).checkStaffBallotStatus({school:schoolInput,selection,...extras}),'denied');
    assert.ok(f.calls.every(({method,path})=>method==='GET'&&[membership,caps].includes(path)));
  }
});
