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

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'6df86578-1765-4d01-89fd-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const session={id:id(22),title:'Synthetic exam',classLabel:'Synthetic class',section:'A',subjectLabel:'Mathematics',
  examOn:'2026-11-29',state:'PUBLISHED',maximumPoints:40.25};
const learner={studentId:id(41),studentName:'Synthetic learner'};
const validMark={revision:4,version:2,approvedVersion:2,releasedVersion:1,status:'SCORED',points:35.25,maximumPoints:session.maximumPoints};
type MarkFixture=Omit<typeof validMark,'approvedVersion'|'releasedVersion'>&{approvedVersion:number|null;releasedVersion:number|null};
const member='/api/v1/me/schools',base='/api/v1/schools/'+school.id;
const sessions=base+'/exam-mark-sessions',roster=base+'/exam-sessions/'+session.id+'/mark-roster';
const modePath=base+'/exam-sessions/'+session.id+'/mark-roster-mode';
const firstRoster=base+'/exam-sessions/'+session.id+'/first-mark-candidates',recordedRoster=base+'/exam-sessions/'+session.id+'/recorded-mark-roster';
const exact=base+'/exam-sessions/'+session.id+'/students/'+learner.studentId+'/mark';
const app='/workspace/'+school.id+'/exam-marks',token='synthetic-exam-staff',origin='http://127.0.0.1:8080';
const query={exam:session.id,sessionAfter:id(21),student:learner.studentId,after:id(40)};
const unavailable=new Error('Synthetic not found');
const alert=/This mark could not be verified against the exam’s permanent maximum/;

function fixture({mark=validMark,markStatus=200,permissions=['exams.marks.approve','exams.marks.publish'],onRoster=true,confirmedRoster=200,rosterRows,
  sessionReply,rosterReply,reprovedRows,reprovedReply,markReply,exactPath=exact,modeReply}:{
  mark?:MarkFixture;markStatus?:number|Error;permissions?:string[];onRoster?:boolean;confirmedRoster?:number|'empty';rosterRows?:typeof learner[];sessionReply?:()=>Response;rosterReply?:()=>Response;reprovedRows?:typeof learner[];reprovedReply?:()=>Response;markReply?:()=>Response;exactPath?:string;modeReply?:()=>Response;
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  let readRoster=0,selectedStatus=markStatus,selectedMark=mark,modeReads=0;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    if(path===modePath){modeReads++;assert.equal(url.search,'');return modeReply?.()??Response.json({schoolId:school.id,examId:session.id,mode:'LEGACY',firstAvailable:false,recordedAvailable:false},{headers:{'Cache-Control':'no-store'}});}
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json([{...school,permissions}]);
    if(path===sessions)return sessionReply?.()??Response.json([session]);
    if(path===roster||path===firstRoster||path===recordedRoster){
      if(++readRoster>1){
        if(confirmedRoster!==200)return confirmedRoster==='empty'?Response.json([],{headers:{'Cache-Control':'no-store'}}):new Response(null,{status:confirmedRoster});
        if(reprovedReply)return reprovedReply();
        if(reprovedRows)return Response.json(reprovedRows,{headers:{'Cache-Control':'no-store'}});
      }
      return rosterReply?.()??Response.json(rosterRows??(onRoster?[learner]:[]),{headers:{'Cache-Control':'no-store'}});
    }
    assert.equal(path,exactPath);
    if(selectedStatus instanceof Error)throw selectedStatus;
    if(markReply)return markReply();
    return selectedStatus===200?Response.json(selectedMark):new Response('Private synthetic mark error',{status:selectedStatus});
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw unavailable;},redirect:()=>{throw unavailable;}};
      if(name==='next/link')return ({children,href,className,prefetch}:{children?:ReactNode;href:string;className?:string;prefetch?:boolean})=>
        createElement('a',{href,className,'data-prefetch':prefetch===false?'off':undefined},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>new Uint8Array(32).fill(19)};
      if(path===resolve(web,'app/workspace/[schoolId]/exam-marks/forms'))return {
        ExamMarksRosterNavigation:({className,children}:{className:string;children:ReactNode})=>createElement('div',{className},children),
        MarkEditor:({value,permissions}:{value:typeof validMark|null;permissions:string[]})=>
          createElement('p',{'data-mark-maximum':value?.maximumPoints??'none','data-editor-grants':permissions.join(',')},'Existing mark editor'),
      };
      if(path===resolve(web,'app/workspace/[schoolId]/exam-marks/scale-picker'))return {MarkPolicySetup:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const entry=load(resolve(web,'app/workspace/[schoolId]/exam-marks/page.tsx')) as {
    default:(request:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,modeReads:()=>modeReads,setMark:(value:MarkFixture)=>{selectedMark=value;},setMarkStatus:(status:number)=>{selectedStatus=status;},paths:()=>calls.map(({path})=>path),async render(searchParams:Query=query){
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(searchParams)}));
  }};
}
const normalCalls=[{path:member,query:{}},{path:sessions,query:{limit:'26',after:query.sessionAfter}},
  {path:roster,query:{limit:'26',after:query.after}},{path:exact,query:{}}];
const verifiedCalls=[...normalCalls,{path:roster,query:{limit:'26',after:query.after}}];

test('exact mark review cannot present a score or approve/release editor when the permanent maximum disagrees',async()=>{
  for(const maximumPoints of [40.24,40.26,100]){
    const f=fixture({mark:{...validMark,maximumPoints}}),html=await f.render();
    assert.match(html,alert);
    assert.match(html,/Synthetic learner’s mark|Synthetic learner&#x27;s mark/);
    assert.match(html,/Permanent maximum: 40.25 points/);
    assert.doesNotMatch(html,/Current version|remains released|not approved|Existing mark editor|No mark recorded/);
    const href=html.match(/href="([^"]+)"[^>]*data-prefetch="off">Reload this exact mark<\/a>/)?.[1];
    assert.ok(href);
    const url=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(url.pathname,app);
    assert.deepEqual(Object.fromEntries(url.searchParams),query);
    assert.deepEqual(f.calls,verifiedCalls);
  }
});

test('matching cent-precision marks retain recorded, approved and prior released versions and original editor grants',async()=>{
  const f=fixture(),html=await f.render();
  assert.match(html,/35.25 \/ 40.25 points/);
  assert.match(html,/The current version is approved/);
  assert.match(html,/Version 1 remains released/);
  assert.match(html,/data-mark-maximum="40.25" data-editor-grants="exams.marks.approve,exams.marks.publish"/);
  assert.doesNotMatch(html,alert);
  assert.deepEqual(f.calls,verifiedCalls);
});

test('a transient exact mark read preserves the authorized selection and offers only a fresh read before editing',async()=>{
  const permissions=['exams.marks.enter'];
  for(const markStatus of [502,503,504,new DOMException('Private synthetic deadline','TimeoutError')]){
    const f=fixture({markStatus,permissions});
    const html=await f.render();
    assert.match(html,/This mark could not be checked right now/);
    assert.match(html,/Synthetic learner’s mark/);
    assert.doesNotMatch(html,/Private synthetic|Current version|35\.25|remains released|No mark recorded|Existing mark editor/);
    const href=html.match(/href="([^"]+)">Reload this exact mark<\/a>/)?.[1];
    assert.ok(href);
    const url=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(url.pathname,app);
    const retry=Object.fromEntries(url.searchParams);
    assert.deepEqual(retry,query);
    assert.deepEqual(f.calls,normalCalls);

    f.setMarkStatus(200);
    const recovered=await f.render(retry);
    assert.match(recovered,/Current version 2/);
    assert.match(recovered,/Version 1 remains released/);
    assert.match(recovered,/data-editor-grants="exams.marks.enter"/);
    assert.doesNotMatch(recovered,/This mark could not be checked right now/);
    assert.deepEqual(f.calls,[...normalCalls,...verifiedCalls]);
    f.setMarkStatus(403);
    await assert.rejects(f.render(retry),unavailable);
    assert.deepEqual(f.calls,[...normalCalls,...verifiedCalls,...normalCalls]);
  }
});

function interruptedMarkBody(cause:Error, consumed:()=>void){
  let sentPrefix=false;
  return new Response(new ReadableStream<Uint8Array>({pull(controller){
    if(!sentPrefix){
      sentPrefix=true;
      controller.enqueue(new TextEncoder().encode('{"version":2,"points":35.25,'));
      return;
    }
    consumed();
    controller.error(cause);
  }}),{status:200,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
}

test('an interrupted exact mark stream preserves the reviewer’s same read-only continuation',async()=>{
  for(const cause of [new TypeError('terminated'),new DOMException('Synthetic stopped response','AbortError')]){
    let mode:'interrupt'|'valid'|'denied'='interrupt',consumed=0;
    const f=fixture({permissions:['exams.marks.approve'],markReply:()=>mode==='interrupt'
      ? interruptedMarkBody(cause,()=>{consumed++;})
      : mode==='denied'?new Response('Private synthetic denial',{status:403})
      : Response.json({...validMark,approvedVersion:null})});
    const html=await f.render();
    assert.equal(consumed,1);
    assert.match(html,/This mark could not be checked right now/);
    assert.doesNotMatch(html,/Synthetic stopped response|Current version|35\.25|remains released|No mark recorded|Existing mark editor/);
    const href=html.match(/href="([^"]+)">Reload this exact mark<[/]a>/)?.[1];
    assert.ok(href);
    const retry=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(retry.pathname,app);
    assert.deepEqual(Object.fromEntries(retry.searchParams),query);
    assert.deepEqual(f.calls,normalCalls);
    mode='valid';
    const recovered=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(recovered,/Current version 2/);
    assert.match(recovered,/The current version is not approved/);
    assert.match(recovered,/35\.25 \/ 40\.25 points/);
    assert.match(recovered,/data-editor-grants="exams.marks.approve"/);
    assert.deepEqual(f.calls,[...normalCalls,...verifiedCalls]);
    mode='denied';
    await assert.rejects(f.render(Object.fromEntries(retry.searchParams)),unavailable);
    assert.deepEqual(f.calls,[...normalCalls,...verifiedCalls,...normalCalls]);
  }
});

test('an unrelated exact mark body error is not reclassified as an interrupted read',async()=>{
  const unexpected=new TypeError('synthetic unrelated body fault');
  const f=fixture({markReply:()=>interruptedMarkBody(unexpected,()=>{})});
  await assert.rejects(f.render(),unexpected);
  assert.deepEqual(f.calls,normalCalls);
});

test('recorded mark readback fails closed if the learner leaves the exact current roster',async()=>{
  const former=fixture({permissions:['exams.marks.enter'],confirmedRoster:'empty'});
  await assert.rejects(former.render(),unavailable);
  assert.deepEqual(former.calls,verifiedCalls);
  for(const status of [401,403,404]){
    const denied=fixture({permissions:['exams.marks.enter'],confirmedRoster:status});
    await assert.rejects(denied.render(),unavailable);
    assert.deepEqual(denied.calls,verifiedCalls);
  }
});

test('positive mark readback cannot treat incomplete or ranged reproof as a current roster',async()=>{
  for(const reprovedReply of [
    ()=>Response.json([learner],{status:206}),
    ()=>Response.json([learner],{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>new Response(null,{status:503}),
  ]){
    const f=fixture({permissions:['exams.marks.enter'],reprovedReply});
    const html=await f.render();
    assert.match(html,/Could not verify the roster for this exact exam/);
    assert.doesNotMatch(html,/Synthetic learner|35\.25|Current version|Existing mark editor|No mark recorded/);
    const href=html.match(/href="([^"]+)"[^>]*>Retry this exam marks page/)?.[1];
    assert.ok(href);
    assert.deepEqual(Object.fromEntries(new URL(href.replaceAll('&amp;','&'),origin).searchParams),query);
    assert.deepEqual(f.calls,verifiedCalls);
  }
});

test('a complete current roster preserves a recorded zero rather than showing a first mark state',async()=>{
  const renamed={...learner,studentName:'Synthetic current zero-score learner'};
  const f=fixture({
    permissions:['exams.marks.enter'],
    mark:{...validMark,points:0},
    reprovedRows:[renamed],
  });
  const html=await f.render();
  assert.match(html,/Synthetic current zero-score learner’s mark/);
  assert.match(html,/0 \/ 40\.25 points/);
  assert.match(html,/Existing mark editor/);
  assert.doesNotMatch(html,/No mark recorded for this student|Synthetic learner’s mark/);
  assert.deepEqual(f.calls,verifiedCalls);
});

test('a not-yet-recorded mark remains distinct from a contradictory result',async()=>{
  const f=fixture({markStatus:404,permissions:['exams.marks.enter']});
  const html=await f.render();
  assert.match(html,/No mark recorded for this student/);
  assert.match(html,/data-mark-maximum="none" data-editor-grants="exams.marks.enter"/);
  assert.doesNotMatch(html,alert);
  assert.deepEqual(f.calls,[...normalCalls,{path:roster,query:{limit:'26',after:query.after}}]);
});

test('missing grants or roster never read an exact mark; existing server denial still fails closed',async()=>{
  const noGrant=fixture({permissions:[]});
  await assert.rejects(noGrant.render(),unavailable);
  assert.deepEqual(noGrant.paths(),[member]);
  const notInRoster=fixture({onRoster:false});
  await assert.rejects(notInRoster.render(),unavailable);
  assert.deepEqual(notInRoster.paths(),[member,sessions,roster]);
  const denied=fixture({markStatus:403});
  await assert.rejects(denied.render(),unavailable);
  assert.deepEqual(denied.calls,normalCalls);
});

test('an ambiguous empty first-mark response needs a current exact roster before the empty state is presented',async()=>{
  for(const confirmedRoster of ['empty',404,403] as const){
    const f=fixture({markStatus:404,permissions:['exams.marks.enter'],confirmedRoster});
    await assert.rejects(f.render(),unavailable);
    assert.deepEqual(f.calls,[...normalCalls,{path:roster,query:{limit:'26',after:query.after}}]);
  }
});


test('a roster row at or behind the exclusive selected page anchor cannot open a mark',async()=>{
  for(const anchor of [learner.studentId.toUpperCase(),id(42)]){
    const f=fixture();
    await assert.rejects(f.render({...query,after:anchor}),/Unexpected examination roster page order/);
    assert.deepEqual(f.paths(),[member,sessions,roster]);
  }
});

test('duplicate and out-of-order roster lookahead fail rather than render a mark or create the next link',async()=>{
  const visible=Array.from({length:25},(_,i)=>({...learner,studentId:id(41+i)}));
  for(const tail of [visible[24],{...learner,studentId:id(64)}]){
    const f=fixture({rosterRows:[...visible,tail]});
    await assert.rejects(f.render(),/Unexpected examination roster page order/);
    assert.deepEqual(f.paths(),[member,sessions,roster]);
  }
  const ordered=fixture({rosterRows:[...visible,{...learner,studentId:id(66)}]});
  assert.match(await ordered.render(),/Current version 2/);
  assert.deepEqual(ordered.calls,verifiedCalls);
});

test('a confirmed authorized empty roster page stays empty without seeking any individual mark',async()=>{
  const f=fixture({rosterRows:[]});
  const html=await f.render({...query,student:undefined});
  assert.match(html,/No students are available for this exam on this page/);
  assert.doesNotMatch(html,/Synthetic learner|Existing mark editor|No mark recorded for this student/);
  assert.deepEqual(f.paths(),[member,sessions,roster]);
});


test('an unapproved current revision cannot be presented as released or used for review',async()=>{
  const impossible={...validMark,approvedVersion:null,releasedVersion:validMark.version};
  const f=fixture({mark:impossible});
  const html=await f.render();
  assert.match(html,/This mark’s release status could not be verified/);
  assert.doesNotMatch(html,/Current version 2|35\.25 \/ 40\.25 points|The current version is released|The current version is not approved|No mark recorded|Existing mark editor/);
  const href=html.match(/href="([^"]+)"[^>]*data-prefetch="off">Reload this exact mark<\/a>/)?.[1];
  assert.ok(href);
  const retry=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(retry.pathname,app);
  assert.deepEqual(Object.fromEntries(retry.searchParams),query);
  assert.deepEqual(f.calls,verifiedCalls);

  f.setMark({...impossible,approvedVersion:validMark.version});
  const verified=await f.render(Object.fromEntries(retry.searchParams));
  assert.match(verified,/The current version is approved/);
  assert.match(verified,/The current version is released/);
  assert.match(verified,/Existing mark editor/);
  assert.deepEqual(f.calls,[...verifiedCalls,...verifiedCalls]);
});

test('an older release remains visible with a genuinely newer private unapproved draft',async()=>{
  const f=fixture({mark:{...validMark,approvedVersion:null}});
  const html=await f.render();
  assert.match(html,/The current version is not approved/);
  assert.match(html,/Version 1 remains released. The current version is private/);
  assert.match(html,/Existing mark editor/);
  assert.doesNotMatch(html,/This mark’s release status could not be verified|The current version is released/);
  assert.deepEqual(f.calls,verifiedCalls);
});

test('unverified sessions or roster preserve the exact staff retry without names, scores, editor, or false emptiness',async()=>{
  const sessionFaults=[
    ()=>Response.json([session],{status:206}),
    ()=>Response.json([],{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>new Response(null,{status:503}),
  ];
  const rosterFaults=[
    ()=>Response.json([learner],{status:202}),
    ()=>Response.json([],{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>{throw new DOMException('Internal synthetic timeout','TimeoutError');},
  ];
  const recover=(html:string)=>{
    assert.doesNotMatch(html,/Synthetic learner|Synthetic exam|score|Existing mark editor|No students|No mark recorded|Internal synthetic timeout/);
    const href=html.match(/href="([^"]+)"[^>]*>Retry this exam marks page/);
    assert.ok(href);
    const retry=new URL(href[1].replaceAll('&amp;','&'),origin);
    assert.equal(retry.pathname,app);
    assert.deepEqual(Object.fromEntries(retry.searchParams),query);
  };
  for(const sessionReply of sessionFaults){
    const f=fixture({sessionReply}),html=await f.render();
    assert.match(html,/Could not verify the exam sessions/);
    recover(html);
    assert.deepEqual(f.calls,normalCalls.slice(0,2));
  }
  for(const rosterReply of rosterFaults){
    const f=fixture({rosterReply}),html=await f.render();
    assert.match(html,/Could not verify the roster for this exact exam/);
    recover(html);
    assert.deepEqual(f.calls,normalCalls.slice(0,3));
  }
  const reproof=fixture({markStatus:404,confirmedRoster:503});
  const unconfirmed=await reproof.render();
  assert.match(unconfirmed,/Could not verify the roster for this exact exam/);
  recover(unconfirmed);
  assert.deepEqual(reproof.paths(),[member,sessions,roster,exact,roster]);
  const denied=fixture({rosterReply:()=>new Response(null,{status:403})});
  await assert.rejects(denied.render(),unavailable);
  assert.deepEqual(denied.paths(),[member,sessions,roster]);
  assert.match(await fixture().render(),/Existing mark editor/);
});

test('the first-mark view renders only the roster that reconfirmed the selected student, including its next page',async()=>{
  const renamed={...learner,studentName:'Synthetic current name'};
  const earlierPeer={studentId:id(67),studentName:'Synthetic removed peer'};
  const laterPage=Array.from({length:25},(_,i)=>({studentId:id(42+i),studentName:'Synthetic current peer '+String(i+1)}));
  const f=fixture({markStatus:404,permissions:['exams.marks.enter'],rosterRows:[learner,earlierPeer],reprovedRows:[renamed,...laterPage]});
  const html=await f.render();
  assert.match(html,/Synthetic current name’s mark/);
  assert.match(html,/Synthetic current peer 24/);
  assert.doesNotMatch(html,/Synthetic learner|Synthetic removed peer|Synthetic current peer 25/);
  assert.match(html,/No mark recorded for this student/);
  assert.match(html,/data-mark-maximum="none" data-editor-grants="exams.marks.enter"/);
  const href=html.match(/href="([^"]+)"[^>]*>Next page <span/)?.[1];
  assert.ok(href);
  const retry=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(retry.pathname,app);
  assert.deepEqual(Object.fromEntries(retry.searchParams),{exam:session.id,sessionAfter:query.sessionAfter,after:id(65)});
  assert.deepEqual(f.calls,[...normalCalls,{path:roster,query:{limit:'26',after:query.after}}]);
});

test('roster reproof cannot open a selected student that moved beyond the visible page',async()=>{
  const earlier=Array.from({length:25},(_,i)=>({studentId:id(41+i),studentName:'Synthetic earlier peer '+String(i+1)}));
  const selected={studentId:id(66),studentName:'Synthetic later selection'};
  const exactSelected=base+'/exam-sessions/'+session.id+'/students/'+selected.studentId+'/mark';
  for(const markStatus of [404,200]){
    const f=fixture({markStatus,permissions:['exams.marks.enter'],rosterRows:[selected],reprovedRows:[...earlier,selected],exactPath:exactSelected});
    await assert.rejects(f.render({...query,student:selected.studentId}),unavailable);
    assert.deepEqual(f.paths(),[member,sessions,roster,exactSelected,roster]);
  }
});


test('unverified selected mark bodies and rate limits preserve exact class, subject, learner and retry without showing marks',async()=>{
  for(const malformed of [
    ()=>new Response('private 429 detail',{status:429}),
    ()=>new Response('{"private synthetically truncated bytes":',{headers:{'Content-Type':'application/json'}}),
    ()=>Response.json({...validMark,status:'private unsupported status'}),
    ()=>Response.json(validMark,{status:206}),
    ()=>Response.json(validMark,{headers:{'Content-Range':'items 0-0/2'}}),
  ]){
    let fault=true;
    const f=fixture({permissions:['exams.marks.enter'],markReply:()=>fault?malformed():Response.json(validMark)});
    const html=await f.render();
    assert.match(html,/Synthetic class · Section A · Mathematics/);
    assert.match(html,/Synthetic learner’s mark/);
    assert.match(html,/This mark could not be checked right now/);
    assert.doesNotMatch(html,/private 429|private synthetically|private unsupported|35\.25|Current version|remains released|No mark recorded|Existing mark editor/);
    const href=html.match(/href="([^"]+)">Reload this exact mark<\/a>/)?.[1];
    assert.ok(href);
    const retry=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(retry.pathname,app);
    assert.deepEqual(Object.fromEntries(retry.searchParams),query);
    assert.deepEqual(f.calls,normalCalls);
    fault=false;
    const recovered=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(recovered,/Synthetic class · Section A · Mathematics/);
    assert.match(recovered,/35\.25 \/ 40\.25 points/);
    assert.match(recovered,/data-editor-grants="exams.marks.enter"/);
    assert.doesNotMatch(recovered,/This mark could not be checked right now/);
    assert.deepEqual(f.calls,[...normalCalls,...verifiedCalls]);
  }
});

test('a bug before the exact response decode is not converted to an unavailable mark',async()=>{
  const f=fixture({markStatus:new SyntaxError('Synthetic fetch implementation error')});
  await assert.rejects(f.render(),/Synthetic fetch implementation error/);
  assert.deepEqual(f.calls,normalCalls);
});

const splitSignal=(overrides:Record<string,unknown>={})=>Response.json({schoolId:school.id,examId:session.id,mode:'SPLIT',
  firstAvailable:true,recordedAvailable:true,...overrides},{headers:{'Cache-Control':'no-store'}});

test('split mode chooser never falls back to the mixed roster, and first/recorded navigation is explicit',async()=>{
  const chooser=fixture({modeReply:()=>splitSignal(),permissions:['exams.marks.enter']});
  const html=await chooser.render({exam:session.id,sessionAfter:query.sessionAfter});
  assert.match(html,/First mark candidates/);assert.match(html,/Recorded marks/);
  assert.doesNotMatch(html,/Synthetic learner|Existing mark editor/);
  assert.deepEqual(chooser.paths(),[member,sessions]);assert.equal(chooser.modeReads(),1);
  const first=fixture({modeReply:()=>splitSignal(),permissions:['exams.marks.enter'],markStatus:404});
  const firstHtml=await first.render({...query,rosterMode:'first'});
  assert.match(firstHtml,/First-mark candidates for this scheduled exam/);
  assert.match(firstHtml,/No mark recorded for this student/);assert.match(firstHtml,/Existing mark editor/);
  assert.deepEqual(first.paths(),[member,sessions,firstRoster,exact,firstRoster]);
  assert.ok(first.modeReads()>=5);
  const recorded=fixture({modeReply:()=>splitSignal()});
  assert.match(await recorded.render({...query,rosterMode:'recorded'}),/Students with recorded marks/);
  assert.deepEqual(recorded.paths(),[member,sessions,recordedRoster,exact,recordedRoster]);
});
test('a denied or absent split capability, stale mode and filtered candidate never open a mixed/individual mark',async()=>{
  for(const modeReply of [
    ()=>splitSignal({firstAvailable:false}),()=>new Response(null,{status:404}),
    ()=>splitSignal({schoolId:id(999)}),()=>splitSignal({mode:'LEGACY',firstAvailable:false,recordedAvailable:false}),
    ()=>new Response(JSON.stringify({schoolId:school.id,examId:session.id,mode:'SPLIT',firstAvailable:true,recordedAvailable:true}),{headers:{'Content-Type':'application/json'}}),
    ()=>new Response('{"schoolId":"'+school.id+'","examId":"'+session.id+'","mode":"LEGACY","mode":"SPLIT","firstAvailable":true,"recordedAvailable":true}',{headers:{'Content-Type':'application/json','Cache-Control':'no-store'}})
  ]){
    const f=fixture({modeReply,permissions:['exams.marks.enter']});
    try {const html=await f.render({...query,rosterMode:'first'});assert.doesNotMatch(html,/Synthetic learner|Existing mark editor/);}
    catch(error){assert.equal(error,unavailable);}
    assert.deepEqual(f.paths(),[member,sessions]);
  }
  const filtered=fixture({modeReply:()=>splitSignal(),permissions:['exams.marks.enter'],rosterRows:[]});
  await assert.rejects(filtered.render({...query,rosterMode:'first'}),unavailable);
  assert.deepEqual(filtered.paths(),[member,sessions,firstRoster]);
  const stale=fixture({modeReply:()=>splitSignal(),permissions:['exams.marks.enter'],markStatus:404,confirmedRoster:'empty'});
  await assert.rejects(stale.render({...query,rosterMode:'first'}),unavailable);
  assert.deepEqual(stale.paths(),[member,sessions,firstRoster,exact,firstRoster]);
});

test('split private roster signal and rows reject ambiguous cache and invalid lengths without falling back',async()=>{
  const valid={schoolId:school.id,examId:session.id,mode:'SPLIT',firstAvailable:true,recordedAvailable:true};
  const faults:Record<string,string>[]=[{'Cache-Control':'no-store, no-store'},{'Cache-Control':'no-store, public'},
    {'Cache-Control':'no-store','Age':'1'},{'Cache-Control':'no-store','Content-Length':'1'},
    {'Cache-Control':'no-store','Content-Length':'not-a-length'},{'Cache-Control':'no-store','Content-Encoding':'unsupported'}];
  for(const headers of faults){
    const f=fixture({modeReply:()=>Response.json(valid,{headers}),permissions:['exams.marks.enter']});
    const html=await f.render({...query,rosterMode:'first'});
    assert.doesNotMatch(html,/Synthetic learner|Existing mark editor|No first-mark candidates/);
    assert.deepEqual(f.paths(),[member,sessions]);
    const page=fixture({modeReply:()=>splitSignal(),rosterReply:()=>Response.json([learner],{headers}),permissions:['exams.marks.enter']});
    const privatePage=await page.render({...query,rosterMode:'first'});
    assert.doesNotMatch(privatePage,/Synthetic learner|Existing mark editor|No first-mark candidates/);
    assert.deepEqual(page.paths(),[member,sessions,firstRoster]);
  }
  // A supported content encoding can have a different wire length from the
  // body decoded by Fetch. Never confuse it with an incomplete identity body.
  const supported=fixture({modeReply:()=>Response.json(valid,{headers:{'Cache-Control':'private, no-store','Age':'0','Content-Encoding':'gzip','Content-Length':'42'}}),
    permissions:['exams.marks.enter']});
  const confirmed=await supported.render({exam:session.id,sessionAfter:query.sessionAfter});
  assert.match(confirmed,/First mark candidates/);
  assert.deepEqual(supported.paths(),[member,sessions]);
});
