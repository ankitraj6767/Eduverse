import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {createHash} from 'node:crypto';
import {EncryptJWT} from 'jose';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {exactHomeworkIdSchema,exactHomeworkItemSchema} from '../lib/homework-contracts.ts';
import {readExactHomeworkWire} from '../lib/homework-item-wire.ts';
import type {HomeworkState} from '../app/workspace/[schoolId]/homework/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const where='app/workspace/[schoolId]/homework';
const id=(n:number)=>'464b32c8-8f56-47a7-9b83-'+String(n).padStart(12,'0');
const school=id(1),year=id(2),cls=id(3),term=id(4),subject=id(5);
const scope={schoolId:school,yearId:year,classId:cls};
const route='/workspace/'+school+'/homework';
const api='/api/v1/schools/'+school+'/academic-years',classApi=api+'/'+year+'/classes',homeworkApi=classApi+'/'+cls+'/homework';
const fields={termId:term,subjectId:subject,title:'Synthetic reviewed assignment',instructions:'Synthetic private draft text',dueOn:'2026-11-30'};
const saved={...fields,id:id(9),subjectLabel:'Synthetic subject',published:false,revision:0};
const termRow={id:term,label:'Synthetic term',startsOn:'2026-11-01',endsOn:'2026-12-31'};
const subjectRow={id:subject,code:'MATH',label:'Synthetic subject'};
const requiredOptions={canManage:true,terms:[termRow],subjects:[subjectRow]};
const member='/api/v1/me/schools',origin='https://eduverse.example',itemApi=homeworkApi+'/'+saved.id;
const noStore={'Cache-Control':'no-store'};

function fixture(options:{mode?:'success'|'committed-timeout'|'invalid-receipt'|'browser-loss';optionsStatus?:number;writeStatus?:number;existingDraft?:boolean;listReplies?:(Response|Error)[];after?:string;optionsAfterPublicationStatus?:number;assignedReader?:boolean;reviewSubmissions?:boolean;draftRead?:Response;draftWrite?:Response;publicationWrite?:Response;canManage?:boolean;itemReplies?:(Response|Error)[];changeSessionAfterItemRead?:boolean;loseManageAfterPublication?:boolean}={}){
  const calls:{path:string;method:string;body?:string}[]=[],invalidations:string[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  let row:typeof saved|undefined=options.existingDraft?saved:undefined, current:HomeworkState={kind:'idle'},pending=false,stateIndex=0,clientCalls=0;
  type Dispatch = (previous:HomeworkState,data:FormData)=>Promise<HomeworkState>;
  let dispatch:Dispatch|undefined;
  const mode=options.mode??'success';
  let actor='synthetic-teacher';
  const fetchFixture:typeof fetch=async(url,request)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(request?.cache,'no-store');
    assert.equal(new Headers(request?.headers).get('Authorization'),'Bearer '+actor);
    const path=url.pathname,method=request?.method??'GET';
    calls.push({path,method,body:typeof request?.body==='string'?request.body:undefined});
    if(path===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:options.assignedReader||options.loseManageAfterPublication&&row?.published?['academics.assignments.read']:['academics.read','academics.assignments.read','academics.assignments.manage',...(options.reviewSubmissions?['academics.submissions.read']:[])]}]);
    if(path==='/api/v1/schools/'+school+'/my-classes'&&options.assignedReader)
      return Response.json([{yearId:year,yearLabel:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31',
        classId:cls,label:'Synthetic class',section:'A',attendanceAvailable:false,canMarkAttendance:false}]);
    if(path===api)return Response.json([{id:year,label:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31'}]);
    if(path===classApi)return Response.json([{id:cls,yearId:year,label:'Synthetic class',section:'A'}]);
    if(path===classApi+'/'+cls+'/homework-options'){
      const status=(row?.published&&options.optionsAfterPublicationStatus)||options.optionsStatus;
      return status?new Response(null,{status}):Response.json({...requiredOptions,canManage:options.canManage??!options.assignedReader});
    }
    if(path===itemApi){
      assert.equal(method,'GET');assert.equal(url.search,'');
      const reply=options.itemReplies?.shift();
      if(options.changeSessionAfterItemRead)actor='changed-synthetic-teacher';
      if(reply instanceof Error)throw reply;
      return reply??options.draftRead??(row?Response.json(row,{headers:noStore}):new Response(null,{status:404,headers:noStore}));
    }
    if(path===itemApi+'/publication'){
      assert.equal(method,'PUT');assert.equal(url.search,'');
      const body=JSON.parse(request!.body as string);
      assert.ok(row);assert.equal(body.expectedRevision,row.revision);assert.equal(body.published,!row.published);
      row={...row,published:body.published,revision:row.revision+1};
      return options.publicationWrite??Response.json(row,{headers:noStore});
    }
    assert.equal(path,homeworkApi);
    if(method==='GET'){
      assert.equal(url.searchParams.get('limit'),'31');
      assert.equal(url.searchParams.get('after'),options.after??null);
      const reply=options.listReplies?.shift();
      if(reply instanceof Error)throw reply;
      if(reply)return reply;
      return Response.json(row?[row]:[]);
    }
    assert.equal(method,'POST');
    assert.deepEqual(JSON.parse(request!.body as string),fields);
    if(options.writeStatus)return new Response(null,{status:options.writeStatus});
    row=saved;
    if(mode==='committed-timeout')throw new DOMException('Synthetic lost response after commit','TimeoutError');
    return options.draftWrite??Response.json(mode==='invalid-receipt'?{...saved,termId:id(99)}:saved,{status:201});
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const module={exports:{}};modules.set(file,module.exports);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const importer=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw new Error('Synthetic not found');},redirect:()=>{throw new Error('Synthetic needs sign-in');}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>invalidations.push(path)};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name==='react')return {
        useActionState:(callback:typeof dispatch)=>{dispatch=callback;return [current,()=>{},pending];},
        useState:()=>[stateIndex++%2===0?term:0,()=>{}],useSyncExternalStore:()=>true,useEffect:()=>{},
      };
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,appOrigin:()=>origin,key:()=>new Uint8Array(32).fill(29)};
      if(path===resolve(web,where,'actions')&&mode==='browser-loss')return {
        saveHomeworkDraft:async()=>{clientCalls++;throw new Error('Synthetic unreadable browser response');},
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const form=load(resolve(web,where,'forms.tsx')) as typeof import('../app/workspace/[schoolId]/homework/forms.tsx');
  const page=load(resolve(web,where,'page.tsx')) as typeof import('../app/workspace/[schoolId]/homework/page.tsx');
  const view=(state:HomeworkState={kind:'idle'},busy=false)=>{
    stateIndex=0;current=state;pending=busy;dispatch=undefined;
    const tree=form.DraftForm({scope,terms:[termRow],subjects:[subjectRow]}) as ReactElement<{children:ReactNode[]}>;
    const nativeForm=tree.props.children.find(node=>isValidElement(node)&&node.type==='form') as
      ReactElement<{onSubmit?:(event:{preventDefault:()=>void})=>void}>|undefined;
    let blocked=false;
    nativeForm?.props.onSubmit?.({preventDefault:()=>{blocked=true;}});
    const captured=dispatch as Dispatch|undefined;
    assert.ok(captured);
    return {html:renderToStaticMarkup(tree),dispatch:captured,blocked};
  };
  const apply=(fn:ReturnType<typeof view>['dispatch'],previous:HomeworkState={kind:'idle'})=>{
    const data=new FormData();
    for(const [key,value] of Object.entries(fields))data.set(key,value);
    return fn(previous,data);
  };
  const render=async(query:Record<string,string>)=>{
    current={kind:'idle'};pending=false;stateIndex=0;
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}));
  };
  const publish=(next='true',revision='0',duplicate=false)=> {
    const actions=load(resolve(web,where,'actions.ts')) as typeof import('../app/workspace/[schoolId]/homework/actions.ts');
    const data=new FormData();
    data.set('confirm','on');
    data.set('published',next);
    data.set('expectedRevision',revision);
    if(duplicate)data.append('expectedRevision',revision);
    return actions.setHomeworkPublication(scope,saved.id,data);
  };
  const renderSaved=async(selection:string,schoolId=school)=>{
    current={kind:'idle'};pending=false;stateIndex=0;dispatch=undefined;
    const savedPage=load(resolve(web,where,'saved-draft','page.tsx')) as typeof import('../app/workspace/[schoolId]/homework/saved-draft/page.tsx');
    return renderToStaticMarkup(await savedPage.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve({selection})}));
  };
  const capability=()=>load(resolve(web,'lib/homework-saved-draft.ts')) as typeof import('../lib/homework-saved-draft.ts');
  return {view,apply,publish,render,renderSaved,capability,calls,invalidations,as:(value:string)=>{actor=value;},
    clientCalls:()=>clientCalls,posts:()=>calls.filter(({method})=>method==='POST'),
    setRow(value:typeof saved|undefined){row=value;},
    reviewDispatch:(before:HomeworkState,form:FormData)=>{assert.ok(dispatch);return dispatch(before,form);},
  };
}

test('an unconfirmed draft create locks actual submission and queued replay until a fresh exact class read',async()=>{
  for(const mode of ['committed-timeout','invalid-receipt','browser-loss'] as const){
    const f=fixture({mode});
    const first=f.view();
    assert.equal(first.blocked,false);
    const result=await f.apply(first.dispatch);
    const repeated=await f.apply(first.dispatch,result);
    assert.equal(f.posts().length,mode==='browser-loss'?0:1,'a queued submit cannot create a second draft after uncertain delivery');
    assert.equal(f.clientCalls(),mode==='browser-loss'?1:0);
    assert.equal(repeated,result);
    assert.equal(result.kind,'unconfirmed');
    const readonly=f.view(result);
    assert.ok(readonly.blocked);
    assert.match(readonly.html,/<button[^>]*disabled=""[^>]*>Save draft/);
    assert.match(readonly.html,/<textarea(?=[^>]*name="instructions")(?=[^>]*readonly="")[^>]*>/i);
    assert.doesNotMatch(readonly.html,/Synthetic lost response|Synthetic unreadable browser response/);
    const href=readonly.html.match(/href="([^"]+)">Check class homework list<[/]a>/)?.[1];
    assert.ok(href);
    const url=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(url.pathname,route);
    const query=Object.fromEntries(url.searchParams);
    assert.deepEqual(query,{year,class:cls});
    assert.deepEqual(f.invalidations,[]);
    const beforeRead=f.calls.length;
    const list=await f.render(query);
    if(mode!=='browser-loss')assert.match(list,/Synthetic reviewed assignment/);
    assert.deepEqual(f.calls.slice(beforeRead).map(({method})=>method),['GET','GET','GET','GET','GET']);
    assert.equal(f.posts().length,mode==='browser-loss'?0:1);
  }
});

test('definite unfinished preflight, known write rejection, pending and confirmed draft keep distinct behavior',async()=>{
  const unsent=fixture({optionsStatus:503});
  const stopped=await unsent.apply(unsent.view().dispatch);
  assert.equal(stopped.kind,'error');
  assert.match(stopped.message??'',/No draft was sent/);
  assert.equal(unsent.posts().length,0);
  assert.doesNotMatch(unsent.view(stopped).html,/Check class homework list/);
  for(const status of [400,401,403,404,409]){
    const refused=fixture({writeStatus:status});
    const result=await refused.apply(refused.view().dispatch);
    assert.equal(result.kind,status===409?'conflict':'error');
    assert.equal(refused.posts().length,1);
    assert.doesNotMatch(refused.view(result).html,/Check class homework list/);
  }
  const normal=fixture();
  const active=normal.view({kind:'idle'},true);
  assert.equal(active.blocked,true);
  assert.match(active.html,/<button[^>]*disabled=""[^>]*>Saving…/);
  assert.equal(normal.posts().length,0);
  const result=await normal.apply(normal.view().dispatch);
  assert.equal(result.kind,'success');
  assert.equal(normal.posts().length,1);
  assert.deepEqual(normal.invalidations,[route]);
  assert.doesNotMatch(normal.view(result).html,/Check class homework list/);
});


test('confirmed publication followed by an unavailable class list offers only GET at the same exact class page',async()=>{
  for(const failure of [502,503,504,new DOMException('private timeout detail','TimeoutError')]){
    const after=id(8);
    const f=fixture({existingDraft:true,after,listReplies:[
      typeof failure==='number'?new Response('private upstream detail',{status:failure}):failure,
    ]});
    const result=await f.publish();
    assert.equal(result.kind,'success');
    assert.deepEqual(result.saved,{published:true,revision:1});
    assert.deepEqual(f.invalidations,[route,'/workspace/'+school+'/my-homework']);
    const beforeRead=f.calls.length;
    const fallback=await f.render({year,class:cls,after});
    assert.match(fallback,/Homework list unavailable/);
    assert.match(fallback,/id="class-homework-unavailable" role="alert"/);
    assert.doesNotMatch(fallback,/Synthetic reviewed assignment|Synthetic private draft text|No homework is available|Save draft|Publish homework|Withdraw homework|Review submissions|private (?:upstream|timeout) detail/);
    const href=fallback.match(/aria-describedby="class-homework-unavailable" href="([^"]+)"/)?.[1];
    assert.ok(href);
    const retry=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(retry.pathname,route);
    assert.deepEqual(Object.fromEntries(retry.searchParams),{year,class:cls,after});
    const exact=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(exact,/Synthetic reviewed assignment/);
    assert.match(exact,/>Published<[/]p>/);
    assert.doesNotMatch(exact,/Homework list unavailable/);
    assert.deepEqual(f.calls.slice(beforeRead).map(({method})=>method),Array(10).fill('GET'));
    assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
    assert.equal(f.posts().length,0);
  }
});

test('failed publication verification never masks an options denial, list denial, or malformed list',async()=>{
  const denied=fixture({existingDraft:true,optionsAfterPublicationStatus:403,listReplies:[new Response(null,{status:503})]});
  assert.equal((await denied.publish()).kind,'unconfirmed');
  assert.equal(denied.calls.filter(({method})=>method==='PUT').length,1);assert.deepEqual(denied.invalidations,[]);
  await assert.rejects(denied.render({year,class:cls}),/Synthetic not found/);
  for(const status of [401,403,404,500]){
    const f=fixture({listReplies:[new Response(null,{status})]});
    await assert.rejects(f.render({year,class:cls}),status===500?{status}:{message:status===401?'Synthetic needs sign-in':'Synthetic not found'});
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
  const unknown=fixture({listReplies:[Response.json({diagnostic:'not a homework list'})]});
  await assert.rejects(unknown.render({year,class:cls}),{name:'ZodError'});
});

test('a read-only assigned teacher sees accurate written-answer availability on a later homework page',async()=>{
  const after=id(8);
  const f=fixture({assignedReader:true,after,listReplies:[Response.json([{...saved,published:true,revision:1}])]});
  const html=await f.render({year,class:cls,after});
  assert.match(html,/Your account can view published homework but cannot make changes/);
  assert.match(html,/Synthetic reviewed assignment/);
  assert.ok(html.includes('Due <time dateTime="'+saved.dueOn+'">'+saved.dueOn+'</time>'));
  assert.match(html,/Eligible students can submit written answers for published assignments in the student workspace through the school-local due date/);
  assert.doesNotMatch(html,/Online submission is not available|Review submissions|Save draft|Withdraw homework/);
  assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[
    [member,'GET'],['/api/v1/schools/'+school+'/my-classes','GET'],
    [homeworkApi+'-options','GET'],[homeworkApi,'GET'],
  ]);
  assert.ok(html.includes('href="'+route+'?year='+year+'&amp;class='+cls+'">First page</a>'));
});

const nativeOptions=classApi+'/'+cls+'/homework-options';
function extractSavedSelection(state:HomeworkState){
  assert.equal(state.kind,'success');
  assert.ok(state.draftPath);
  const link=new URL(state.draftPath,origin);
  assert.equal(link.pathname,route+'/saved-draft');
  assert.deepEqual([...link.searchParams.keys()],['selection']);
  assert.doesNotMatch(link.href,new RegExp(saved.id));
  return link.searchParams.get('selection')!;
}
function publicationForm(next='true',revision='0'){
  const data=new FormData();
  data.set('published',next);data.set('expectedRevision',revision);data.set('confirm','on');
  return data;
}
const names=(calls:{path:string;method:string}[])=>calls.map(({method,path})=>method+' '+path);

test('complete exact native draft receipt opens the saved record on a single authorized read, then an explicit publish and submission-review handoff',async()=>{
  const f=fixture({reviewSubmissions:true});
  const start=f.view();
  const savedReply=await f.apply(start.dispatch);
  const selection=extractSavedSelection(savedReply);
  assert.match(f.view(savedReply).html,/Review the exact saved draft/);
  assert.match(f.view(savedReply).html,/Start another homework draft/);
  assert.equal(await f.apply(start.dispatch,savedReply),savedReply);
  assert.equal(f.posts().length,1);
  const at=f.calls.length;
  const html=await f.renderSaved(selection);
  assert.deepEqual(names(f.calls.slice(at)),['GET '+member,'GET '+member,'GET '+nativeOptions,'GET '+itemApi,'GET '+member,'GET '+nativeOptions]);
  assert.match(html,/Synthetic reviewed assignment|Synthetic private draft text/);
  assert.match(html,/Publish homework/);
  assert.equal(f.calls.filter(row=>row.method==='PUT').length,0);
  const idle={kind:'idle'} as const;
  assert.equal(await f.reviewDispatch(idle,publicationForm('false')),idle);
  assert.equal(await f.reviewDispatch(idle,publicationForm('true','1')),idle);
  const confirmed=await f.reviewDispatch(idle,publicationForm());
  assert.equal(confirmed.kind,'success');
  assert.equal(await f.reviewDispatch(confirmed,publicationForm()),confirmed);
  assert.equal(f.calls.filter(row=>row.method==='PUT').length,1);
  const current=await f.renderSaved(selection);
  assert.match(current,/This exact assignment is currently published/);
  assert.match(current,/Review submissions for this assignment/);
  assert.doesNotMatch(current,/Publish homework|Withdraw homework/);
});

test('unknown, partial or wrong creation values offer no exact draft or publication action',async()=>{
  for(const response of [
    Response.json(saved,{status:202}),Response.json(saved,{status:206}),Response.json(saved,{status:201,headers:{'Content-Range':'bytes 0-225/300'}}),
    Response.json({...saved,title:'Other synthetic title'},{status:201}),Response.json({...saved,instructions:'Other assignment'},{status:201}),
    Response.json({...saved,dueOn:'2026-12-01'},{status:201}),Response.json({...saved,published:true,revision:1},{status:201}),
  ]){
    const f=fixture({draftWrite:response}), view=f.view();
    const reply=await f.apply(view.dispatch);
    assert.equal(reply.kind,'unconfirmed');
    assert.equal(reply.draftPath,undefined);
    assert.doesNotMatch(f.view(reply).html,/Review the exact saved draft/);
    assert.equal(await f.apply(view.dispatch,reply),reply);
    assert.equal(f.posts().length,1);
  }
});

test('fresh owner/class capability, complete ordered target and exact basis are required before showing the private assignment',async()=>{
  const source=fixture();
  const selection=extractSavedSelection(await source.apply(source.view().dispatch));
  for(const broken of [
    Response.json([],{headers:noStore}),Response.json({...saved,id:id(11),title:'Hidden following draft'},{headers:noStore}),
    Response.json({...saved,instructions:'Changed hidden draft body'},{headers:noStore}),
    Response.json({...saved,title:saved.title+' '},{headers:noStore}),Response.json({...saved,subjectLabel:'Changed hidden subject'},{headers:noStore}),
    Response.json(saved,{status:206,headers:noStore}),
    Response.json(saved,{status:202,headers:noStore}),Response.json(saved),Response.json({...saved,privateField:'private'},{headers:noStore}),
  ]){
    const f=fixture({draftRead:broken});
    const html=await f.renderSaved(selection);
    assert.match(html,/The exact saved draft could not be verified/);
    assert.doesNotMatch(html,/Synthetic private draft text|changed hidden|Hidden following|Publish homework/i);
    assert.deepEqual(names(f.calls),['GET '+member,'GET '+member,'GET '+nativeOptions,'GET '+itemApi]);
  }
  const wrong=fixture();
  wrong.as('different-synthetic-teacher');
  await assert.rejects(wrong.renderSaved(selection),/Synthetic not found/);
  assert.deepEqual(names(wrong.calls),['GET '+member]);
  const otherSchool=fixture();
  await assert.rejects(otherSchool.renderSaved(selection,id(88)),/Synthetic not found/);
  assert.deepEqual(names(otherSchool.calls),['GET '+member]);
  const noManage=fixture({canManage:false});
  await assert.rejects(noManage.renderSaved(selection),/Synthetic not found/);
  assert.deepEqual(names(noManage.calls),['GET '+member,'GET '+member,'GET '+nativeOptions]);
  const noOptions=fixture({optionsStatus:202});
  assert.doesNotMatch(await noOptions.renderSaved(selection),/Publish homework|Synthetic private draft text/);
  assert.deepEqual(names(noOptions.calls),['GET '+member,'GET '+member,'GET '+nativeOptions]);
  const permission=fixture({assignedReader:true});
  await assert.rejects(permission.renderSaved(selection),/Synthetic not found/);
  assert.deepEqual(names(permission.calls),['GET '+member]);
  const deprived=fixture({draftRead:new Response('Private denial',{status:403})});
  await assert.rejects(deprived.renderSaved(selection),/Synthetic not found/);
  assert.deepEqual(names(deprived.calls),['GET '+member,'GET '+member,'GET '+nativeOptions,'GET '+itemApi]);
});

test('a partial publish response does not claim publication and cannot dispatch an automatic second transition',async()=>{
  const f=fixture({publicationWrite:Response.json({...saved,published:true,revision:1},{status:206})});
  const selection=extractSavedSelection(await f.apply(f.view().dispatch));
  await f.renderSaved(selection);
  const uncertain=await f.reviewDispatch({kind:'idle'},publicationForm());
  assert.equal(uncertain.kind,'unconfirmed');
  assert.equal(uncertain.saved,undefined);
  assert.equal(await f.reviewDispatch(uncertain,publicationForm()),uncertain);
  assert.equal(f.calls.filter(row=>row.method==='PUT').length,1);
  // Independent exact GET observes current published state, not the original request's identity.
  assert.match(await f.renderSaved(selection),/This exact assignment is currently published/);
  assert.equal(f.calls.filter(row=>row.method==='PUT').length,1);
});

test('known item proof accepts only canonical nonnil UUIDs; no predecessor cursor fallback',()=>{
  assert.equal(exactHomeworkIdSchema.parse(saved.id),saved.id);
  for(const invalid of ['00000000-0000-0000-0000-000000000000','bad',saved.id.toUpperCase(),saved.id+'\n',saved.id+'?after=other'])
    assert.equal(exactHomeworkIdSchema.safeParse(invalid).success,false);
});
test('publication stale, duplicate, same-state and changed session never send a PUT',async()=>{
  for(const extra of [
    {itemReplies:[Response.json({...saved,revision:1},{headers:noStore})]},
    {itemReplies:[Response.json({...saved,published:true},{headers:noStore})]},
    {itemReplies:[Response.json({...saved,id:id(11)},{headers:noStore})]},
    {itemReplies:[Response.json(saved)]},
    {itemReplies:[new Response(JSON.stringify(saved).replace('"revision":0','"revision":0.0'),{headers:{...noStore,'Content-Type':'application/json'}})]},
    {changeSessionAfterItemRead:true},
  ]){
    const f=fixture({existingDraft:true,...extra});
    const result=await f.publish();assert.notEqual(result.kind,'success');assert.equal(f.calls.filter(({method})=>method==='PUT').length,0);
  }
  for(const rev of ['0\n','0\r','0.0','0e0','-0']){
    const f=fixture({existingDraft:true});assert.equal((await f.publish('true',rev)).kind,'error');assert.deepEqual(f.calls,[]);
  }
  const duplicate=fixture({existingDraft:true});assert.equal((await duplicate.publish('true','0',true)).kind,'error');assert.deepEqual(duplicate.calls,[]);
});
test('one publication PUT requires exact immutable receipt and independent current exact readback; no false success',async()=>{
  const published={...saved,published:true,revision:1};
  for(const extra of [
    {publicationWrite:Response.json({...published,instructions:'Other assignment'},{headers:noStore})},
    {publicationWrite:Response.json({...published,title:published.title+' '},{headers:noStore})},
    {publicationWrite:Response.json({...published,subjectLabel:'Changed subject'},{headers:noStore})},
    {publicationWrite:Response.json(published)},
    {publicationWrite:new Response(JSON.stringify(published).replace('"revision":1','"revision":1e0'),{headers:{...noStore,'Content-Type':'application/json'}})},
    {itemReplies:[Response.json(saved,{headers:noStore}),Response.json({...published,revision:2},{headers:noStore})]},
    {itemReplies:[Response.json(saved,{headers:noStore}),Response.json({...published,title:'Changed'},{headers:noStore})]},
    {itemReplies:[Response.json(saved,{headers:noStore}),Response.json({...published,instructions:' '+published.instructions},{headers:noStore})]},
    {itemReplies:[Response.json(saved,{headers:noStore}),Response.json({...published,subjectLabel:'Changed subject'},{headers:noStore})]},
    {itemReplies:[Response.json(saved,{headers:noStore}),new Response(null,{status:404,headers:noStore})]},
    {loseManageAfterPublication:true},
  ]){
    const f=fixture({existingDraft:true,...extra});
    const result=await f.publish();assert.equal(result.kind,'unconfirmed');assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);assert.deepEqual(f.invalidations,[]);
  }
  const f=fixture({existingDraft:true});f.setRow(published);
  const result=await f.publish('false','1');assert.deepEqual(result.saved,{published:false,revision:2});
  assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
  assert.equal(f.calls.filter(({path,method})=>path===itemApi&&method==='GET').length,2);
  assert.equal(f.calls.filter(({path})=>path===homeworkApi).length,0);
});

test('an incomplete staff assignment history keeps the exact class and cursor without rendering records or editors',async()=>{
  const after=id(8), query={year,class:cls,after};
  const release={...saved,published:true,revision:1};
  const incomplete=[
    Response.json([release],{status:202}),Response.json([release],{status:206}),
    Response.json([],{headers:{'Content-Range':'items 0-0/2'}}),
    new Response(JSON.stringify([release]),{headers:{'Content-Type':'text/plain'}}),
  ];
  for(const reply of incomplete){
    const f=fixture({after,reviewSubmissions:true,listReplies:[reply,Response.json([release])]});
    const html=await f.render(query);
    assert.match(html,/Homework list unavailable/);
    assert.doesNotMatch(html,/Synthetic reviewed assignment|Synthetic private draft text|No homework is available|Save draft|Review submissions|Next page/);
    const href=html.match(/aria-describedby="class-homework-unavailable" href="([^"]+)"/)?.[1];
    assert.ok(href);
    const retry=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(retry.pathname,route);
    assert.deepEqual(Object.fromEntries(retry.searchParams),query);
    const recovered=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(recovered,/Synthetic reviewed assignment/);
    assert.doesNotMatch(recovered,/Homework list unavailable/);
    assert.equal(f.calls.filter(({path})=>path===homeworkApi).length,2);
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
});

test('staff assignment pages require strictly advancing UUIDs through the non-visible lookahead',async()=>{
  const after=id(8), query={year,class:cls,after};
  const ordered=Array.from({length:31},(_,i)=>({...saved,id:id(9+i),title:'Synthetic history '+String(i+1),published:true,revision:1}));
  for(const rows of [
    [{...ordered[0],id:after.toUpperCase()}],[{...ordered[0],id:id(7)}],
    [ordered[1],ordered[0]],[...ordered.slice(0,30),{...ordered[29],id:ordered[29].id.toUpperCase()}],
  ]){
    const f=fixture({after,assignedReader:true,listReplies:[Response.json(rows)]});
    const html=await f.render(query);
    assert.match(html,/Homework list unavailable/);
    assert.doesNotMatch(html,/Synthetic history|Next page|No homework is available/);
    assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[
      [member,'GET'],['/api/v1/schools/'+school+'/my-classes','GET'],[homeworkApi+'-options','GET'],[homeworkApi,'GET'],
    ]);
  }
  const f=fixture({after,assignedReader:true,listReplies:[Response.json(ordered)]});
  const html=await f.render(query);
  assert.match(html,/Synthetic history 30/);
  assert.doesNotMatch(html,/Synthetic history 31|Homework list unavailable|Save draft/);
  const next=html.match(/href="([^"]+)"[^>]*>Next page <span/)?.[1];
  assert.ok(next);
  assert.deepEqual(Object.fromEntries(new URL(next.replaceAll('&amp;','&'),origin).searchParams),{year,class:cls,after:id(38)});
});

test('exact homework wire rejects partial/cache/duplicate/numeric/UTF8/decoded size ambiguity',async()=>{
  const raw=JSON.stringify(saved),headers={...noStore,'Content-Type':'application/json','Content-Length':String(Buffer.byteLength(raw))};
  assert.deepEqual(await readExactHomeworkWire(new Response(raw,{headers})),saved);
  const bad:Record<string,string>[]=[{'Cache-Control':'public,no-store'},{'Cache-Control':'no-store,no-store'},{'Content-Length':'1'},
    {'Content-Range':'bytes 0-5/10'},{'Content-Encoding':'unknown'},{'Content-Encoding':'gzip,br'},{Age:'1'}];
  for(const change of bad)await assert.rejects(readExactHomeworkWire(new Response(raw,{headers:{...headers,...change}})));
  await assert.rejects(readExactHomeworkWire(Response.json(saved)));
  await assert.rejects(readExactHomeworkWire(new Response(raw,{status:206,headers})));
  for(const malformed of [raw.replace('"revision":0','"revision":0.0'),raw.replace('"revision":0','"revision":-0'),
    raw.replace('"revision":0','"revision":9007199254740993'),raw.replace('"revision":0','"revision":1e0'),
    raw.replace('{','{"revision":1,')])
    await assert.rejects(readExactHomeworkWire(new Response(malformed,{headers:{...noStore,'Content-Type':'application/json'}})));
  await assert.rejects(readExactHomeworkWire(new Response(new Uint8Array([0xff]),{headers:{...noStore,'Content-Type':'application/json'}})));
  for(const coding of ['gzip','deflate','br']){
    assert.deepEqual(await readExactHomeworkWire(new Response(raw,{headers:{...headers,'Content-Encoding':coding,'Content-Length':'20'}})),saved);
    await assert.rejects(readExactHomeworkWire(new Response(' '.repeat(32*1024+1),{headers:{...headers,'Content-Encoding':coding,'Content-Length':'20'}})));
  }
});

test('exact homework item preserves raw strings; nonblank and exact canonical IDs remain required',()=>{
  const raw={...saved,title:saved.title+' ',instructions:' '+saved.instructions,subjectLabel:saved.subjectLabel+' '};
  assert.deepEqual(exactHomeworkItemSchema.parse(raw),raw);
  for(const value of [{...saved,title:' '},{...saved,instructions:''},{...saved,subjectLabel:' '},
    {...saved,termId:term.toUpperCase()},{...saved,subjectId:'00000000-0000-0000-0000-000000000000'},{...saved,id:saved.id+'\n'}])
    assert.equal(exactHomeworkItemSchema.safeParse(value).success,false);
});
test('saved draft authenticated ticket requires exact header, claims, scope and eight-minute integer TTL',async()=>{
  const f=fixture(),cap=f.capability(),key=new Uint8Array(32).fill(29),token='synthetic-teacher';
  const good=await cap.sealSavedHomework(key,token,scope,saved);assert.ok(good);
  assert.ok(await cap.openSavedHomework(key,token,school,good));
  const now=Math.floor(Date.now()/1000),issuer='eduverse-web',audience='eduverse-saved-homework-draft-v1';
  const payload={actor:createHash('sha256').update(token).digest('hex'),scope,id:saved.id,basis:cap.immutableHomeworkBasis(saved)};
  const extra=await new EncryptJWT({...payload,extra:'unknown'}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+480).encrypt(key);
  const arrayAudience=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience([audience]).setIssuedAt(now).setExpirationTime(now+480).encrypt(key);
  const header=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM',typ:'JWT'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+480).encrypt(key);
  const long=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+481).encrypt(key);
  const fractional=await new EncryptJWT({...payload,iat:now-0.5,exp:now+479.5}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).encrypt(key);
  for(const bad of [extra,arrayAudience,header,long,fractional])assert.equal(await cap.openSavedHomework(key,token,school,bad),null);
});
