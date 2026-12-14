import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {Children,createElement,isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {CancellationState} from '../app/schools/[slug]/apply/[formKey]/cancel/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const base='app/schools/[slug]/apply/[formKey]/';
const slug='cedar-school',formKey='synthetic-cycle',owner='synthetic-owner';
const app='/schools/'+slug+'/apply/'+formKey;
const upstream='/api/v1/public/schools/'+slug+'/admission-forms/'+formKey;
const status=upstream+'/my-application',cancellation=status+'/cancellation',verifiedStatus=status+'/verified-status';
const origin='http://127.0.0.1:8080',secret=new Uint8Array(32).fill(19);
const notFound=new Error('Synthetic notFound');
const reference='APP-'+'B'.repeat(32);
const initial={outcome:'OPEN',revision:2,canCancel:true};
const withdrawn={outcome:'WITHDRAWN',revision:3,canCancel:false};
type Mode='acknowledged'|'uncertain'|'conflict';
type Context={outcome:string;revision:number;canCancel:boolean};
type ClientAction=(prior:CancellationState,fields:FormData)=>Promise<CancellationState>;
type FocusOwner='inside'|'outside'|'body';
type FormTree=ReactElement<{children:ReactNode;onSubmit:(event:{preventDefault:()=>void;currentTarget:MockForm})=>void}>;
type MockForm={ownerDocument:{activeElement:object;body:object};contains:(node:object)=>boolean};
type StatusAnchor=ReactElement<{ref?:{current:object};children?:ReactNode}>;
function statusAnchor(node:ReactNode):StatusAnchor|undefined {
  for(const child of Children.toArray(node)){
    if(!isValidElement<{ref?:{current:object};children?:ReactNode}>(child))continue;
    if(child.type==='a'&&child.props.children==='Return to application status')return child;
    const nested=statusAnchor(child.props.children);
    if(nested)return nested;
  }
}
function fixture({token=owner,context=initial,reply=200,mode='uncertain',replaced=false,client=false,browserLost=false,firstReceiptOutcome,lateReadStatus,writeStatus,verifiedReadStatus,contextEnvelope,writeEnvelope}:{
  token?:string|null;context?:Context;reply?:number;mode?:Mode;replaced?:boolean;client?:boolean;browserLost?:boolean;firstReceiptOutcome?:string;lateReadStatus?:number;writeStatus?:number;verifiedReadStatus?:number;contextEnvelope?:(current:Context,read:number)=>Response;writeEnvelope?:(receipt:{outcome:string;revision:number})=>Response;
}={}){
  const modules=new Map<string,Record<string,unknown>>();
  const issued:string[]=[];
  const calls:Array<{path:string;method:string;body?:string;bearer:string|null}>=[];
  let active=context;
  let keyReads=0, browserCalls=0, contextReads=0;
  let state:CancellationState={kind:'idle'}, reducer:ClientAction|undefined, pending=false;
  let renderedForm:FormTree|undefined, hookIndex=0, focusCount=0;
  const refs:{current:unknown}[]=[],effects:(()=>void)[]=[];
  const owners={inside:{},outside:{},body:{}};
  const document={activeElement:owners.inside,body:owners.body};
  const target={focus:()=>{focusCount++;document.activeElement=target;}};
  const formNode:MockForm={ownerDocument:document,contains:(node)=>node===owners.inside||node===target};
  const fetchFixture:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.redirect,'error');
    const bearer=new Headers(init?.headers).get('Authorization');
    const path=url.pathname,method=init!.method!;
    calls.push({path,method,body:init?.body as string|undefined,bearer});
    if(path===upstream){
      assert.equal(bearer,null);
      return new Response(null,{status:404}); // exact published form is already closed
    }
    assert.ok(path===cancellation||path===status||path===verifiedStatus,path);
    assert.equal(bearer,'Bearer '+token);
    if(token!==owner||replaced)return new Response(null,{status:404});
    if(path===verifiedStatus){
      assert.equal(method,'GET');
      assert.equal(init?.body,undefined);
      const headers={'Cache-Control':'no-store'};
      return verifiedReadStatus===undefined
        ? Response.json({outcome:active.outcome,submittedAt:'2026-11-20T12:30:00Z'},{headers})
        : new Response(null,{status:verifiedReadStatus,headers});
    }
    if(path===status){
      const outcome=firstReceiptOutcome??active.outcome;
      firstReceiptOutcome=undefined;
      return Response.json({reference,outcome,submittedAt:'2026-11-20T12:30:00Z'});
    }
    if(method==='GET'){
      contextReads++;
      const code=contextReads>1&&lateReadStatus!==undefined?lateReadStatus:reply;
      return code===200?(contextEnvelope?.(active,contextReads)??Response.json(active)):new Response('Private upstream denial',{status:code});
    }
    assert.equal(method,'PUT');
    assert.equal(init?.body,JSON.stringify({expectedRevision:2}));
    if(writeStatus!==undefined)return new Response('Private upstream response',{status:writeStatus});
    if(mode==='conflict'){
      active={outcome:'REJECTED',revision:3,canCancel:false};
      return new Response(null,{status:409});
    }
    active=withdrawn;
    if(mode==='uncertain')throw new DOMException('Private response deadline','TimeoutError');
    const receipt={outcome:withdrawn.outcome,revision:withdrawn.revision};
    return writeEnvelope?.(receipt)??Response.json(receipt);
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);
    if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file, reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,
        target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(client&&name==='react'&&file===resolve(web,base+'cancel/form.tsx'))return {
        ...external(name),useSyncExternalStore:()=>true,useRef:(current:unknown)=>refs[hookIndex++]??(refs[hookIndex-1]={current}),
        useEffect:(effect:()=>void)=>effects.push(effect),
        useActionState:(callback:ClientAction)=>{reducer=callback;return [state,()=>{},pending];},
      };
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=>token,key:()=>{keyReads++;return secret;}};
      if(path===resolve(web,base+'cancel/actions')&&browserLost)return {cancelApplication:async (...args:Parameters<
          typeof import('../app/schools/[slug]/apply/[formKey]/cancel/actions.ts')['cancelApplication']>)=>{
        browserCalls++;
        const actual=load(path+'.ts') as typeof import('../app/schools/[slug]/apply/[formKey]/cancel/actions.ts');
        const result=await actual.cancelApplication(...args);
        assert.equal(result.kind,'success','Synthetic browser receives no response only after the upstream action succeeded');
        throw new Error('Private lost browser response');
      }};
      if(path===resolve(web,base+'cancel/form'))return {ApplicantCancellationForm:({review,statusUrl}:{review:string;statusUrl:string})=>{
        issued.push(review);
        if(client){
          const actual=load(path+'.tsx') as typeof import('../app/schools/[slug]/apply/[formKey]/cancel/form');
          const withStatus = actual.ApplicantCancellationForm as (p:{review:string;statusUrl:string})=>FormTree;
          renderedForm=withStatus({review,statusUrl});
          return renderedForm;
        }
        return createElement('form',null,createElement('button',{type:'submit'},'Confirm application cancellation'));
      }};
      if(path===resolve(web,base+'form'))return {ApplicantForm:()=>createElement('span',null,'Unexpected intake form')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const route=async(path:string,params:{slug:string;formKey:string}={slug,formKey})=>{
    const page=load(resolve(web,base+path+'page.tsx')) as {default(p:{params:Promise<typeof params>}):Promise<ReactNode>};
    return page.default({params:Promise.resolve(params)});
  };
  const render=async(path:string,params?:{slug:string;formKey:string})=>renderToStaticMarkup(await route(path,params));
  return {issued,calls,keyReads:()=>keyReads,browserCalls:()=>browserCalls,review:(params?:{slug:string;formKey:string})=>render('cancel/',params),status:()=>render(''),
    followOutcomeCheck(href:string|undefined){
      assert.equal(href,app+'/status');
      return render('status/');
    },
    async mount(){
      const tree=await route('cancel/');
      return (view:CancellationState={kind:'idle'},waiting=false)=>{
        state=view;pending=waiting;reducer=undefined;renderedForm=undefined;hookIndex=0;effects.length=0;
        const html=renderToStaticMarkup(tree);
        assert.ok(reducer,'Real private cancellation client must render');
        const form=renderedForm as FormTree|undefined;
        assert.ok(form);
        return {html,action:reducer as ClientAction,submit(focus:FocusOwner){
          let blocked=false;
          document.activeElement=owners[focus];
          form.props.onSubmit({preventDefault:()=>{blocked=true;},currentTarget:formNode});
          return blocked;
        },commit(focus:FocusOwner){
          const anchor=statusAnchor(form);
          if(anchor?.props.ref)anchor.props.ref.current=target;
          document.activeElement=owners[focus];
          effects.forEach((effect)=>effect());
          return focusCount;
        }};
      };
    },
    async submit(ticket:string){
      const {cancelApplication}=load(resolve(web,base+'cancel/actions.ts')) as typeof import('../app/schools/[slug]/apply/[formKey]/cancel/actions.ts');
      const data=new FormData();data.set('reviewed','yes');
      return cancelApplication(ticket,{kind:'idle'},data);
    },
  };
}
const returnLink='href="'+app+'">Return to application status</a>';
test('an acknowledged or uncertain commit is withdrawn only after the fresh exact cancellation and receipt read',async()=>{
  for(const mode of ['uncertain','acknowledged'] as const){
    const f=fixture({mode});
    assert.match(await f.review(),/Confirm application cancellation/);
    const reviewed=f.issued.at(-1);
    assert.ok(reviewed);
    const result=await f.submit(reviewed);
    assert.equal(result.kind,mode==='uncertain'?'error':'success');
    assert.match(result.message??'',mode==='uncertain'?/Could not confirm cancellation/:/Application cancelled/);
    assert.doesNotMatch(result.message??'',/Private response deadline/);
    const before=f.keyReads();
    const recovered=await f.review();
    assert.match(recovered,/<h1>Application cancellation status<\/h1>/);
    assert.match(recovered,/role="status">This application is marked withdrawn/);
    assert.ok(recovered.includes(returnLink));
    assert.doesNotMatch(recovered,/Confirm application cancellation|<form|APP-[B]+|synthetic-owner/);
    assert.equal(f.issued.length,1);
    assert.equal(f.keyReads(),before);
    const receipt=await f.status();
    assert.match(receipt,/>Withdrawn</);
    assert.ok(receipt.includes(reference));
    assert.doesNotMatch(receipt,/Review application cancellation/);
    assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
  }
});
test('a concurrent 409 or an existing non-actionable context is never treated as a withdrawal',async()=>{
  const f=fixture({mode:'conflict'});
  assert.match(await f.review(),/Confirm application cancellation/);
  const ticket=f.issued.at(-1);
  assert.ok(ticket);
  const result=await f.submit(ticket);
  assert.equal(result.kind,'error');
  assert.match(result.message??'',/Cancellation was not confirmed/);
  const html=await f.review();
  assert.match(html,/Cancellation is not available here/);
  assert.ok(html.includes(returnLink));
  assert.doesNotMatch(html,/marked withdrawn|Confirm application cancellation/);
  assert.match(await f.status(),/>Not approved</);
  for(const outcome of ['ADMITTED','REJECTED','OPEN']){
    const prior=fixture({context:{outcome,revision:3,canCancel:false}});
    const past=await prior.review();
    assert.match(past,/Cancellation is not available here/);
    assert.ok(past.includes(returnLink));
    assert.doesNotMatch(past,/marked withdrawn|Confirm application cancellation/);
    assert.deepEqual(prior.issued,[]);
    assert.equal(prior.keyReads(),0);
  }
});
test('no authenticated positive context means the cancellation route remains not found',async()=>{
  for(const f of [
    fixture({token:null}),fixture({token:'synthetic-other',context:withdrawn}),fixture({reply:401}),
    fixture({reply:403}),fixture({reply:404}),fixture({reply:503}),fixture({replaced:true,context:withdrawn}),
    fixture({context:{...withdrawn,canCancel:true}}),fixture({context:{...withdrawn,revision:-1}}),
  ]){
    await assert.rejects(f.review(),notFound);
    assert.deepEqual(f.issued,[]);
    assert.equal(f.keyReads(),0);
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
  const invalid=fixture({context:withdrawn});
  await assert.rejects(invalid.review({slug,formKey:'bad/path'}),notFound);
  assert.deepEqual(invalid.calls,[]);
});


test('an acknowledged cancellation with a lost browser reply stays in its exact status recovery UI',async()=>{
  const f=fixture({mode:'acknowledged',client:true,browserLost:true});
  const render=await f.mount();
  const before=render();
  assert.match(before.html,/Confirm application cancellation/);
  const fields=new FormData();
  fields.set('reviewed','yes');
  const uncertain=await before.action({kind:'idle'},fields);
  assert.equal(uncertain.kind,'error');
  const locked=render(uncertain);
  assert.match(locked.html,/role="alert"[^>]*>Could not confirm cancellation/);
  assert.ok(locked.html.includes(returnLink));
  assert.doesNotMatch(locked.html,/Confirm application cancellation|Private lost browser response|Application cancelled|APP-[B]+/);
  const priorCalls=f.calls.length;
  assert.equal(await before.action(uncertain,fields),uncertain);
  assert.equal(f.browserCalls(),1);
  assert.equal(f.calls.length,priorCalls);
  assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);

  const exact=await f.status();
  assert.match(exact,/>Withdrawn</);
  assert.ok(exact.includes(reference));
  assert.doesNotMatch(exact,/Review application cancellation/);
});

test('a normal cancellation acknowledgement suppresses any confirmation already queued',async()=>{
  const f=fixture({mode:'acknowledged',client:true});
  const render=await f.mount(),before=render();
  const fields=new FormData();
  fields.set('reviewed','yes');
  const confirmed=await before.action({kind:'idle'},fields);
  assert.equal(confirmed.kind,'success');
  const earlierRequests=f.calls.length;
  const queued=await before.action(confirmed,fields);
  assert.equal(f.calls.length,earlierRequests,'a queued confirmation needs no second authorization read');
  assert.equal(queued,confirmed);
  const after=render(confirmed).html;
  assert.match(after,/role="status"[^>]*>Application cancelled/);
  assert.ok(after.includes(returnLink));
  assert.doesNotMatch(after,/Confirm application cancellation/);
});


test('after keyboard cancellation controls disappear, focus follows the only exact application status link',async()=>{
  for(const mode of ['acknowledged','uncertain','conflict'] as const){
    const f=fixture({mode,client:true});
    const render=await f.mount(),before=render();
    assert.equal(before.submit('inside'),false);
    assert.equal(render({kind:'idle'},true).commit('body'),0,'pending response must not move focus');
    const fields=new FormData();fields.set('reviewed','yes');
    const result=await before.action({kind:'idle'},fields);
    const terminal=render(result);
    assert.equal(terminal.commit('body'),1,'the removed control should yield focus to the exact recovery link');
    assert.equal(terminal.commit('body'),1,'the same outcome never steals focus again');
    assert.match(terminal.html,/id="application-cancellation-result"/);
    assert.ok(terminal.html.includes('aria-describedby="application-cancellation-result" '+returnLink));
    assert.equal(terminal.html.split(returnLink).length-1,1);
    assert.equal(terminal.submit('inside'),true);
    const counts=f.calls.length;
    assert.equal(await terminal.action(result,fields),result);
    assert.equal(f.calls.length,counts);
    assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
  }
});

test('terminal cancellation never steals focus from another control or after an outside activation',async()=>{
  for(const [start,settle] of [['inside','outside'],['outside','body']] as const){
    const f=fixture({client:true});
    const render=await f.mount(),before=render();
    assert.equal(before.submit(start),false);
    const fields=new FormData();fields.set('reviewed','yes');
    const result=await before.action({kind:'idle'},fields);
    assert.equal(render(result).commit(settle),0);
    assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
  }
});


test('a signed original receipt keeps its reference but does not announce a disputed review outcome',async()=>{
  for(const [outcome,label] of [['WITHDRAWN','Withdrawn'],['ADMITTED','Approved'],['REJECTED','Not approved']] as const){
    const f=fixture({context:{outcome,revision:3,canCancel:false},firstReceiptOutcome:'OPEN'});
    const stale=await f.status();
    assert.match(stale,/role="alert">We couldn’t verify the current application outcome/);
    assert.ok(stale.includes(reference));
    assert.match(stale,/aria-describedby="application-outcome-unverified"/);
    assert.match(stale,/<time dateTime="2026-11-20T12:30:00Z">/i);
    assert.doesNotMatch(stale,/Under review|>Withdrawn<|>Approved<|>Not approved<|While your application is under review|Review application cancellation|Unexpected intake form/);
    const recovery=stale.match(/href="([^"]+)">Check application status again<[/]a>/)?.[1];
    assert.deepEqual(f.calls.map(({path,method,bearer})=>[path,method,bearer]),[
      [upstream,'GET',null],[status,'GET','Bearer '+owner],[cancellation,'GET','Bearer '+owner],
    ]);
    const verified=await f.followOutcomeCheck(recovery);
    assert.ok(verified.includes('>'+label+'<'));
    assert.doesNotMatch(verified,new RegExp(reference));
    assert.doesNotMatch(verified,/Unexpected intake form|Review application cancellation|Check application status again|We couldn’t verify the current application outcome/);
    assert.deepEqual(f.calls.slice(3),[{path:verifiedStatus,method:'GET',bearer:'Bearer '+owner,body:undefined}]);

    const signedOriginal=await f.status();
    assert.ok(signedOriginal.includes('>'+label+'<'));
    assert.ok(signedOriginal.includes(reference));
    assert.doesNotMatch(signedOriginal,/Check application status again|We couldn’t verify the current application outcome/);
    assert.deepEqual(f.calls.slice(4).map(({path,method})=>[path,method]),[[upstream,'GET'],[status,'GET']]);
  }
});

test('the disputed outcome recovery never falls back to intake if verified access is lost or unavailable',async()=>{
  for(const statusCode of [401,403,404,503]){
    const f=fixture({context:withdrawn,firstReceiptOutcome:'OPEN',verifiedReadStatus:statusCode});
    const stale=await f.status();
    const recovery=stale.match(/href="([^"]+)">Check application status again<[/]a>/)?.[1];
    if(statusCode===404)await assert.rejects(f.followOutcomeCheck(recovery),notFound);
    else{
      const latest=await f.followOutcomeCheck(recovery);
      if(statusCode===503)assert.match(latest,/We couldn’t verify the current status/);
      else assert.match(latest,/applyView=verified-status/);
      assert.doesNotMatch(latest,new RegExp(reference+'|Unexpected intake form|Review application cancellation|>Withdrawn<'));
    }
    assert.deepEqual(f.calls.slice(3),[{path:verifiedStatus,method:'GET',bearer:'Bearer '+owner,body:undefined}]);
  }
});

test('consistent or unavailable optional cancellation context does not change the original open receipt',async()=>{
  const steady=fixture();
  const ok=await steady.status();
  assert.match(ok,/>Under review</);
  assert.match(ok,/Review application cancellation/);
  for(const reply of [401,403,404,503]){
    const f=fixture({reply});
    const original=await f.status();
    assert.match(original,/>Under review</);
    assert.ok(original.includes(reference));
    assert.doesNotMatch(original,/Review application cancellation|Check application status again|We couldn’t verify/);
    assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[[upstream,'GET'],[status,'GET'],[cancellation,'GET']]);
  }
});


test('definitive denial at the fresh cancellation recheck is reported as not sent, with exact keyboard recovery',async()=>{
  for(const lateReadStatus of [401,403,404]){
    const f=fixture({client:true,lateReadStatus});
    const render=await f.mount(),initialForm=render();
    assert.equal(initialForm.submit('inside'),false);
    const fields=new FormData();fields.set('reviewed','yes');
    const result=await initialForm.action({kind:'idle'},fields);
    assert.equal(result.kind,'error');
    const terminal=render(result);
    assert.match(terminal.html,/role="alert"[^>]*>This attempt did not send a cancellation request/);
    assert.doesNotMatch(terminal.html,/Could not confirm cancellation|Application cancelled|Confirm application cancellation|Private upstream denial/);
    assert.ok(terminal.html.includes('aria-describedby="application-cancellation-result" '+returnLink));
    assert.equal(terminal.commit('body'),1);
    assert.equal(terminal.submit('inside'),true);
    assert.equal(await terminal.action(result,fields),result);
    assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[[cancellation,'GET'],[cancellation,'GET']]);

    const receipt=await f.status();
    assert.match(receipt,/>Under review</);
    assert.ok(receipt.includes(reference));
    assert.doesNotMatch(receipt,/Review application cancellation|Unexpected intake form/);
    await assert.rejects(f.review(),notFound);
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
});

for(const status of [429,502,503,504]){
  test('a pre-write status '+status+' reports cancellation was not sent',async()=>{
    const f=fixture({mode:'acknowledged',client:true,lateReadStatus:status});
    const render=await f.mount(), reviewed=render();
    const fields=new FormData();fields.set('reviewed','yes');
    const result=await reviewed.action({kind:'idle'},fields);
    const terminal=render(result);
    assert.equal(result.kind,'error');
    assert.match(terminal.html,/role="alert"[^>]*>This attempt did not send a cancellation request/);
    assert.doesNotMatch(terminal.html,/Could not confirm cancellation|Application cancelled|Confirm application cancellation|Private upstream denial/);
    assert.ok(terminal.html.includes('aria-describedby="application-cancellation-result" '+returnLink));
    assert.ok(terminal.submit('inside'));
    assert.equal(await terminal.action(result,fields),result);
    assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[[cancellation,'GET'],[cancellation,'GET']]);
    assert.match(await f.status(),/>Under review</);
    assert.ok(f.calls.every(({method})=>method==='GET'));
  });
}

test('a timed-out cancellation recheck did not send a request and preserves exact status recovery',async()=>{
  const f=fixture({mode:'acknowledged',contextEnvelope:(value,read)=>{
    if(read===2)throw new DOMException('Private recheck timeout','TimeoutError');
    return Response.json(value);
  }});
  assert.match(await f.review(),/Confirm application cancellation/);
  const result=await f.submit(f.issued[0]!);
  assert.equal(result.kind,'error');
  assert.match(result.message??'',/This attempt did not send a cancellation request/);
  assert.doesNotMatch(result.message??'',/Could not confirm|Private recheck timeout|Application cancelled/);
  assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[[cancellation,'GET'],[cancellation,'GET']]);
  const exact=await f.status();
  assert.match(exact,/>Under review</);
  assert.ok(exact.includes(reference));
  assert.ok(f.calls.every(({method})=>method==='GET'));
});

test('a comparable failure after attempting cancellation is not reported as unsent',async()=>{
  for(const writeStatus of [401,403,404,503]){
    const f=fixture({client:true,writeStatus});
    const render=await f.mount(),initialForm=render();
    const fields=new FormData();fields.set('reviewed','yes');
    const terminal=render(await initialForm.action({kind:'idle'},fields));
    assert.match(terminal.html,/Could not confirm cancellation/);
    assert.doesNotMatch(terminal.html,/did not send a cancellation request|Private upstream response/);
    assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[[cancellation,'GET'],[cancellation,'GET'],[cancellation,'PUT']]);
  }
});


test('an incomplete cancellation context cannot dispute an exact receipt or even open a cancellation review',async()=>{
  for(const responseInit of [{status:202},{status:206},{headers:{'Content-Range':'bytes 0-7/10'}}]){
    const contextEnvelope=(value:Context)=>Response.json(value,responseInit);
    const unavailable=fixture({context:withdrawn,firstReceiptOutcome:'OPEN',contextEnvelope});
    const original=await unavailable.status();
    assert.match(original,/>Under review</);
    assert.ok(original.includes(reference));
    assert.doesNotMatch(original,/We couldn’t verify the current application outcome|>Withdrawn<|Review application cancellation/);
    assert.deepEqual(unavailable.calls.map(({path,method})=>[path,method]),[[upstream,'GET'],[status,'GET'],[cancellation,'GET']]);

    const candidate=fixture({contextEnvelope});
    const view=await candidate.status();
    assert.match(view,/>Under review</);
    assert.doesNotMatch(view,/Review application cancellation/);
    await assert.rejects(candidate.review(),notFound);
    assert.deepEqual(candidate.issued,[]);
    assert.deepEqual(candidate.calls.map(({path,method})=>[path,method]),
      [[upstream,'GET'],[status,'GET'],[cancellation,'GET'],[cancellation,'GET']]);
  }
});

test('a previously verified review cannot lead to an outbound cancellation when the fresh read is incomplete',async()=>{
  const f=fixture({mode:'acknowledged',contextEnvelope:(value,read)=>Response.json(value,
    read===1?undefined:{status:206})});
  assert.match(await f.review(),/Confirm application cancellation/);
  assert.equal(f.issued.length,1);
  const confirmation=await f.submit(f.issued[0]!);
  assert.equal(confirmation.kind,'error');
  assert.match(confirmation.message??'',/This attempt did not send a cancellation request/);
  assert.doesNotMatch(confirmation.message??'',/Application cancelled|Could not confirm/);
  assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[[cancellation,'GET'],[cancellation,'GET']]);
});

test('a valid-looking accepted or partial cancellation receipt stays unconfirmed and the form cannot resend',async()=>{
  for(const responseInit of [{status:201},{status:202},{status:206},{headers:{'Content-Range':'bytes 0-21/40'}}]){
    let discarded=0;
    const f=fixture({mode:'acknowledged',client:true,writeEnvelope:(receipt)=>new Response(new ReadableStream({
      start(controller){controller.enqueue(new TextEncoder().encode(JSON.stringify(receipt)));controller.close();},
      cancel(){discarded++;}
    }),responseInit)});
    const render=await f.mount();
    const initialForm=render();
    const fields=new FormData();fields.set('reviewed','yes');
    const uncertain=await initialForm.action({kind:'idle'},fields);
    assert.equal(uncertain.kind,'error');
    const terminal=render(uncertain);
    assert.match(terminal.html,/Could not confirm cancellation/);
    assert.doesNotMatch(terminal.html,/Application cancelled|did not send a cancellation request|Confirm application cancellation/);
    assert.equal(discarded,1,'The ambiguous body is discarded without parsing.');
    assert.ok(terminal.submit('inside'),'An uncertain cancellation cannot be sent again.');
    assert.equal(await initialForm.action(uncertain,fields),uncertain);
    assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[[cancellation,'GET'],[cancellation,'GET'],[cancellation,'PUT']]);
    const recovered=await f.status();
    assert.match(recovered,/>Withdrawn</,'A fresh exact receipt can subsequently establish the outcome.');
    assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
  }
});
