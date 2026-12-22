import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { ApplicationState } from '../app/schools/[slug]/apply/[formKey]/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const source='app/schools/[slug]/apply/[formKey]/';
const slug='cedar-school', formKey='grade-five', token='synthetic-applicant';
const origin='https://eduverse.invalid';
const formPage='/schools/'+slug+'/apply/'+formKey;
const publicSchoolApi='/api/v1/public/schools/'+slug;
const publicFormsApi=publicSchoolApi+'/admission-forms';
const formApi=publicFormsApi+'/'+formKey;
const upstream=formApi+'/applications', mine=formApi+'/my-application';
const formView={formKey,title:'Grade Five Admission',guidance:'Fixture admissions form',questions:[]};
const schoolId='37c941f3-cc20-4cf1-8031-000000000101';
const pipeline={id:'37c941f3-cc20-4cf1-8031-000000000102',label:'Synthetic admissions',createdAt:'2026-01-01T00:00:00Z'};
const managedApi='/api/v1/schools/'+schoolId+'/admission-forms';
const pipelinesApi='/api/v1/schools/'+schoolId+'/admission-pipelines';
const memberApi='/api/v1/me/schools';
const syntheticPreviewQuestions=[
  {key:'cycle',label:'Cycle',required:true,options:['Autumn','Spring']},
  {key:'backup-cycle',label:'Cycle',required:false,options:['Winter','Summer']},
];
const managedPage='app/workspace/[schoolId]/admissions/forms/';
const notFound=new Error('Synthetic not found');
const exactReceipt={reference:'APP-'+'A'.repeat(32),outcome:'OPEN',submittedAt:'2026-01-01T00:00:00Z'};
const input=()=>{
  const form=new FormData();
  form.set('reviewed','yes');
  form.set('applicantName','Synthetic applicant');
  form.set('q:attendance','Choice A');
  return form;
};
type Reducer=(previous:ApplicationState,fields:FormData)=>ApplicationState|Promise<ApplicationState>;
type FocusOwner='inside'|'body'|'outside';
type Options={ready?:boolean; pending?:boolean; state?:ApplicationState; focusOwner?:FocusOwner; simulateSubmit?:boolean};
type ResetFixture={preventDefault:()=>void;currentTarget:{querySelector:(selector:string)=>{checked:boolean}}};
function fixture(reply:object|number|Error=exactReceipt,{signed=true,requestOrigin=origin,loseBrowserReply=false,writeCode=200,readback=404,publicDefinition=formView,publicList=[],managedTitles,grants=['admissions.configure']}:{signed?:boolean;requestOrigin?:string;loseBrowserReply?:boolean;writeCode?:number;readback?:number|object|Error|(()=>Response);publicDefinition?:object|number;publicList?:object|number|Error;managedTitles?:readonly [string,string];grants?:string[]}={}){
  const writes:unknown[][]=[], invalidations:string[]=[], reads:Array<[string,string|null]>=[];
  let options:Options={}, reducer:Reducer|undefined, clientCalls=0, hookIndex=0, focusCalls=0;
  const refs:{current:unknown}[]=[], effects:(()=>void)[]=[];
  const inside={},body={},outside={};
  const document={activeElement:inside,body};
  const returnLink={focus:()=>{focusCalls++;document.activeElement=returnLink;}};
  const reviewTitle={focus:()=>{focusCalls++;document.activeElement=reviewTitle;}};
  const formElement={ownerDocument:document,contains:(element:unknown)=>element===inside||element===returnLink||element===reviewTitle};
  const focusOwner=(owner:FocusOwner)=>({inside,body,outside})[owner];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    const authorization=new Headers(init?.headers).get('Authorization');
    if (init?.method==='GET') {
      assert.equal(init.cache,'no-store');
      assert.equal(init.redirect,'error');
      reads.push([url.pathname,authorization]);
      if (url.pathname===publicSchoolApi) {
        assert.equal(authorization,null);
        assert.equal(url.search,'');
        return Response.json({slug,displayName:'Fictional school',brandColor:'#112244',timezone:'Asia/Kolkata',locale:'en-IN'});
      }
      if (url.pathname===publicFormsApi) {
        assert.equal(authorization,null);
        if(publicList instanceof Error)throw publicList;
        if(publicList instanceof Response)return publicList;
        return typeof publicList==='number'?new Response(null,{status:publicList}):Response.json(publicList);
      }
      if (url.pathname===formApi) {
        assert.equal(authorization,null);
        return typeof publicDefinition==='number'?new Response(null,{status:publicDefinition}):Response.json(publicDefinition);
      }
      assert.equal(authorization,'Bearer '+token);
      if (url.pathname===memberApi) return Response.json([{id:schoolId,slug,displayName:'Fictional school',permissions:grants}]);
      if (url.pathname===pipelinesApi) return Response.json([pipeline]);
      if (url.pathname===managedApi) return Response.json([
        {...formView,questions:syntheticPreviewQuestions,id:'37c941f3-cc20-4cf1-8031-000000000103',pipelineId:pipeline.id,revision:8,enabled:false,title:managedTitles?.[0]??formView.title},
        {...formView,id:'37c941f3-cc20-4cf1-8031-000000000104',pipelineId:pipeline.id,revision:4,enabled:true,formKey:'grade-six',title:managedTitles?.[1]??'Grade Six Admission'},
      ]);
      if (url.pathname===mine+'/cancellation') return new Response(null,{status:404});
      assert.equal(url.pathname,mine);
      if(readback instanceof Error)throw readback;
      if(typeof readback==='function')return readback();
      if(readback instanceof Response)return readback;
      return typeof readback==='number'?new Response('Synthetic private receipt response',{status:readback}):Response.json(readback);
    }
    assert.equal(url.pathname,upstream);
    assert.equal(init?.method,'POST');
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.redirect,'error');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+token);
    writes.push([url.pathname,init?.body]);
    if(reply instanceof Error)throw reply;
    if(reply instanceof Response)return reply;
    return typeof reply==='number'?new Response('Private upstream detail',{status:reply}):Response.json(reply,{status:writeCode});
  };
  function load(file:string):Record<string,unknown>{
    const memo=modules.get(file);
    if(memo)return memo;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,
        target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;}};
      if(name==='next/link')return ({children,href,className}:{children:ReactNode;href:string;className?:string}) =>
        createElement('a',{href,className},children);
      if(name==='next/cache')return {revalidatePath:(path:string)=>invalidations.push(path)};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:requestOrigin})};
      if(name==='react'&&file===resolve(web,managedPage,'editor.tsx'))return external(name);
      if(name==='react')return {
        useEffect:(effect:()=>void)=>effects.push(effect),
        useRef:(seed:unknown)=>refs[hookIndex++]??(refs[hookIndex-1]={current:seed}),
        useSyncExternalStore:()=>options.ready??true,
        useActionState:(callback:Reducer)=>{
          reducer=callback;
          return [options.state??{kind:'idle'},()=>{},options.pending??false];
        },
      };
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(loseBrowserReply&&path===resolve(web,source,'actions'))return {
        applyForSchool:async()=>{clientCalls++;throw new Error('Synthetic browser reply lost');},
      };
      if(!managedTitles&&path===resolve(web,managedPage,'editor'))return {FormEditor:()=>null,PublicationControl:()=>null};
      if(path===resolve(web,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=>signed?token:null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const {applyForSchool}=load(resolve(web,source+'actions.ts')) as typeof import('../app/schools/[slug]/apply/[formKey]/actions.ts');
  const {ApplicantForm}=load(resolve(web,source+'form.tsx')) as typeof import('../app/schools/[slug]/apply/[formKey]/form');
  return {
    writes,invalidations,reads,clientCalls:()=>clientCalls,
    async renderManaged(verifyPublic?:string|string[]){
      const {default:Page}=load(resolve(web,managedPage+'page.tsx')) as typeof import('../app/workspace/[schoolId]/admissions/forms/page');
      return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve({verifyPublic})}));
    },
    async renderFreshStatus(applicationSlug=slug,applicationFormKey=formKey,view?:string|string[],
      extraQuery:Record<string,string>={}){
      options={ready:false};
      const {default:Page}=load(resolve(web,source+'page.tsx')) as typeof import('../app/schools/[slug]/apply/[formKey]/page');
      return renderToStaticMarkup(await Page({
        params:Promise.resolve({slug:applicationSlug,formKey:applicationFormKey}),
        searchParams:view===undefined?undefined:Promise.resolve({view,...extraQuery}),
      }));
    },
    apply:(fields=input(),rawSchool=slug,rawForm=formKey)=>applyForSchool(rawSchool,rawForm,{kind:'idle'},fields),
    form(renderOpts:Options){
      options=renderOpts;
      reducer=undefined;
      hookIndex=0;
      effects.length=0;
      document.activeElement=focusOwner(renderOpts.focusOwner??'inside');
      const form=ApplicantForm({slug,formKey,questions:[{key:'attendance',label:'Attendance',required:true,options:['Choice A','Choice B']}]}) as ReactElement<{
        children:ReactElement<{ref?:{current:unknown}}>[];onSubmit?:(event:{preventDefault:()=>void;currentTarget:typeof formElement})=>void;
        onReset?:(event:ResetFixture)=>void;
      }>;
      assert.ok(reducer);
      const queued:Reducer=reducer;
      let blocked=false;
      if(renderOpts.simulateSubmit!==false)
        form.props.onSubmit?.({preventDefault:()=>{blocked=true;},currentTarget:formElement});
      const fieldset=form.props.children[1]!;
      assert.equal(fieldset.type,'fieldset');
      function resetAttempt(){
        let prevented=false;
        const review={checked:true};
        form.props.onReset?.({preventDefault:()=>{prevented=true;},currentTarget:{querySelector:(selector)=>{
          assert.equal(selector,'input[name="reviewed"]');
          return review;
        }}});
        return {prevented,reviewed:review.checked};
      }
      function commitFocus(owner:FocusOwner){
        const link=form.props.children.find((child)=>child?.type==='a');
        if(link?.props.ref)link.props.ref.current=returnLink;
        const heading=form.props.children.find((child)=>child?.type==='h2');
        if(heading?.props.ref)heading.props.ref.current=reviewTitle;
        document.activeElement=focusOwner(owner);
        effects.forEach((effect)=>effect());
        return focusCalls;
      }
      return {html:renderToStaticMarkup(form),blocked,submitQueued:queued,fieldsetKey:fieldset.key,resetAttempt,commitFocus,
        focusedDetails:()=>document.activeElement===reviewTitle};
    },
  };
}
const submitDisabled=/<button(?=[^>]*type="submit")(?=[^>]*disabled="")[^>]*>/;
const reloadMarkup=new RegExp('href="'+formPage+'">\\s*Check application status\\s*</a>');
const receiptEntry=formPage+'?view=receipt';
const receiptCheckMarkup=new RegExp('href="'+formPage+'\\?view=receipt">\\s*Check application status\\s*</a>');
const anyStatusMarkup=new RegExp(reloadMarkup.source+'|'+receiptCheckMarkup.source);
test('uncertain acknowledgement keeps the actual intake form locked with a fixed status read',async()=>{
  for(const reply of [503,new DOMException('Private timeout','TimeoutError'),{...exactReceipt,reference:'malformed'}]){
    const f=fixture(reply);
    const result=await f.apply();
    assert.equal(result.kind,'unconfirmed');
    assert.match(result.message??'',/Check application status for a receipt before trying again/);
    const rendered=f.form({state:result});
    assert.ok(rendered.blocked);
    assert.match(rendered.html,submitDisabled);
    assert.match(rendered.html,/<fieldset[^>]*disabled=""/);
    assert.match(rendered.html,/role="alert"/);
    assert.match(rendered.html,receiptCheckMarkup);
    assert.doesNotMatch(rendered.html,/Private upstream detail|Private timeout|malformed|APP-[A-Z0-9]+/);
    assert.deepEqual(await rendered.submitQueued(result,input()),result);
    assert.deepEqual(f.writes,[[upstream,JSON.stringify({applicantName:'Synthetic applicant',answers:{attendance:'Choice A'}})]]);
    assert.deepEqual(f.invalidations,[]);
  }
});
test('confirmed receipt offers the same fresh status route without returning its reference to the client',async()=>{
  const f=fixture();
  const state=await f.apply();
  assert.equal(state.kind,'success');
  assert.match(state.message??'',/reference number/);
  assert.deepEqual(Object.keys(state).sort(),['kind','message']);
  const rendered=f.form({state});
  assert.ok(rendered.blocked);
  assert.match(rendered.html,submitDisabled);
  assert.match(rendered.html,/role="status"/);
  assert.match(rendered.html,reloadMarkup);
  assert.doesNotMatch(rendered.html,new RegExp(exactReceipt.reference));
  assert.equal(await rendered.submitQueued(state,input()),state);
  assert.equal(f.writes.length,1);
  assert.deepEqual(f.invalidations,[formPage]);
});
test('known rejections still allow correction, while unsent origin/route/consent/session failures make no writes',async()=>{
  const expected=new Map([
    [400,/required questions/],[401,/Sign in again/],[403,/verified account email/],[404,/no longer accepting/],
  ]);
  for(const [status,message] of expected){
    const f=fixture(status);
    const state=await f.apply();
    assert.equal(state.kind,'error');
    assert.match(state.message??'',message);
    const rendered=f.form({state});
    assert.equal(rendered.blocked,false);
    assert.doesNotMatch(rendered.html,submitDisabled);
    assert.doesNotMatch(rendered.html,anyStatusMarkup);
  }
  const noConsent=input(); noConsent.delete('reviewed');
  for(const [f,fields,s] of [[fixture(),noConsent,slug],[fixture({},{signed:false}),input(),slug],
    [fixture({},{requestOrigin:'https://different.invalid'}),input(),slug],[fixture(),input(),'bad/path']] as const){
    const state=await f.apply(fields,s);
    assert.equal(state.kind,'error');
    assert.deepEqual(f.writes,[]);
  }
  for(const options of [{ready:false},{pending:true}]){
    const rendered=fixture().form(options);
    assert.ok(rendered.blocked);
    assert.match(rendered.html,submitDisabled);
    assert.doesNotMatch(rendered.html,anyStatusMarkup);
  }
});

test('a rejected browser request cannot trigger a queued applicant retry',async()=>{
  const f=fixture(exactReceipt,{loseBrowserReply:true});
  const form=f.form({});
  const reply=await form.submitQueued({kind:'idle'},input());
  assert.equal(reply.kind,'unconfirmed');
  assert.equal(f.clientCalls(),1);
  assert.equal(await form.submitQueued(reply,input()),reply);
  assert.equal(f.clientCalls(),1);
  const locked=f.form({state:reply});
  assert.ok(locked.blocked);
  assert.match(locked.html,receiptCheckMarkup);
  assert.deepEqual(f.writes,[]);
  assert.deepEqual(f.invalidations,[]);
});


test('non-200 success envelopes cannot confirm submission; only the later exact signed route can show status',async()=>{
  for(const writeCode of [201,202,203]){
    const f=fixture(exactReceipt,{writeCode,readback:{...exactReceipt,outcome:'ADMITTED'}});
    const result=await f.apply();
    assert.deepEqual(Object.keys(result).sort(),['kind','message']);
    assert.equal(result.kind,'unconfirmed');
    assert.deepEqual(f.reads,[]);
    const locked=f.form({state:result});
    assert.ok(locked.blocked);
    assert.match(locked.html,receiptCheckMarkup);
    assert.doesNotMatch(locked.html,/Application received|APP-[A-Z0-9]+/);
    assert.equal(await locked.submitQueued(result,input()),result);
    assert.equal(f.writes.length,1);
    assert.deepEqual(f.invalidations,[]);

    const readback=await f.renderFreshStatus(slug,formKey,'receipt');
    assert.match(readback,/Check application receipt/);
    assert.match(readback,new RegExp(exactReceipt.reference));
    assert.doesNotMatch(readback,/Submit application|>Approved<|Under review/);
    assert.deepEqual(f.reads,[[mine,'Bearer '+token]]);
    assert.equal(f.writes.length,1);
  }

  const absent=fixture(exactReceipt,{writeCode:202});
  assert.equal((await absent.apply()).kind,'unconfirmed');
  const readback=await absent.renderFreshStatus(slug,formKey,'receipt');
  assert.doesNotMatch(readback,/Application received|Application reference|APP-[A-Z0-9]+|Submit application/);
  assert.deepEqual(absent.reads,[[mine,'Bearer '+token]]);
  assert.equal(absent.writes.length,1);
});


test('a temporarily unavailable private receipt offers one neutral exact retry without submitting again',async()=>{
  for(const publicDefinition of [formView,404]){
    for(const readback of [503,new DOMException('Synthetic private receipt timeout','TimeoutError')]){
      const f=fixture(exactReceipt,{readback,publicDefinition});
      const html=await f.renderFreshStatus();
      assert.match(html,/Application status temporarily unavailable/);
      assert.match(html,/role="alert">We couldn’t check your application status/);
      const retry=html.match(/href="([^"]+)">Try checking application status again<\/a>/)?.[1];
      assert.equal(retry,formPage);
      assert.doesNotMatch(html,/Synthetic private|APP-[A-Z0-9]+|Application reference|Under review|Application details|Submit application|Review application cancellation|not currently accepting/);
      assert.deepEqual(f.reads,[[formApi,null],[mine,'Bearer '+token]]);
      assert.deepEqual(f.writes,[]);
      assert.deepEqual(f.invalidations,[]);

      const recovered=fixture(exactReceipt,{readback:exactReceipt,publicDefinition});
      assert.match(await recovered.renderFreshStatus(),new RegExp(exactReceipt.reference));
      assert.deepEqual(recovered.reads,[[formApi,null],[mine,'Bearer '+token],[mine+'/cancellation','Bearer '+token]]);
      assert.deepEqual(recovered.writes,[]);
      const signedOut=fixture(exactReceipt,{readback:exactReceipt,publicDefinition,signed:false});
      assert.doesNotMatch(await signedOut.renderFreshStatus(),/APP-[A-Z0-9]+|Submit application|Try checking application status again/);
      assert.deepEqual(signedOut.reads,publicDefinition===404
        ?[[formApi,null],[publicFormsApi,null]]:[[formApi,null],[publicSchoolApi,null]]);
    }
  }
});

test('only an exact 200 signed receipt confirms an outcome; other successful envelopes preserve manual read-only retry',async()=>{
  for(const publicDefinition of [formView,404]){
    for(const status of [201,202,204,206]){
      for(const outcome of ['OPEN','ADMITTED'] as const){
        const body={...exactReceipt,outcome};
        const readback=new Response(status===204?null:JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}});
        let reads=0;
        const decode=readback.json.bind(readback);
        readback.json=async()=>{reads++;return decode();};
        const f=fixture(exactReceipt,{publicDefinition,readback});
        const html=await f.renderFreshStatus();
        assert.match(html,/Application status temporarily unavailable/);
        assert.ok(html.includes('href="'+formPage+'">Try checking application status again</a>'));
        assert.doesNotMatch(html,/Application reference|APP-[A-Z0-9]+|Under review|>Approved<|Review application cancellation|Submit application|not currently accepting/);
        assert.equal(reads,0,'an inexact envelope must not be decoded');
        assert.deepEqual(f.reads,[[formApi,null],[mine,'Bearer '+token]]);
        assert.deepEqual(f.writes,[]);
        assert.deepEqual(f.invalidations,[]);
      }
    }
  }
  const exact=fixture(exactReceipt,{readback:Response.json({...exactReceipt,outcome:'ADMITTED'})});
  const html=await exact.renderFreshStatus();
  assert.match(html,/>Approved</);
  assert.ok(html.includes(exactReceipt.reference));
  assert.doesNotMatch(html,/Try checking application status again|Submit application/);
  assert.deepEqual(exact.reads,[[formApi,null],[mine,'Bearer '+token]]);
  assert.deepEqual(exact.writes,[]);
});

test('owner refusal and malformed receipt still reject without revealing intake or acknowledging a submission',async()=>{
  for(const [readback,expected] of [
    [403,{status:403}],
    [{...exactReceipt,reference:'Invalid fixture reference'},{name:'ZodError'}],
    [new TypeError('Synthetic implementation error'),{name:'TypeError',message:'Synthetic implementation error'}],
    [new TypeError('fetch failed'),{name:'TypeError',message:'fetch failed'}],
  ] as const){
    const f=fixture(exactReceipt,{readback});
    await assert.rejects(f.renderFreshStatus(),expected);
    assert.deepEqual(f.reads,[[formApi,null],[mine,'Bearer '+token]]);
    assert.deepEqual(f.writes,[]);
    assert.deepEqual(f.invalidations,[]);
  }
});

test('throttling and a failed connection give only a manual same-form receipt retry',async()=>{
  const network=new TypeError('fetch failed', {cause:Object.assign(new Error('Private fixture network detail'), {code:'UND_ERR_SOCKET'})});
  for(const readback of [429,network,new DOMException('Private fixture network detail','TimeoutError'),
    new DOMException('Private fixture network detail','AbortError')]){
    const f=fixture(exactReceipt,{readback});
    const unavailable=await f.renderFreshStatus();
    assert.match(unavailable,/<h2 id="receipt-unavailable">Application status temporarily unavailable<[/]h2>/);
    assert.match(unavailable,/Check again before trying to submit an application/);
    assert.ok(unavailable.includes('href="'+formPage+'">Try checking application status again</a>'));
    assert.doesNotMatch(unavailable,/Application reference|APP-[A-Z0-9]+|Submitted at|>Approved<|Under review|Application details|Submit application|Review application cancellation|not currently accepting|Private fixture network detail|Synthetic private receipt response/);
    assert.deepEqual(f.reads,[[formApi,null],[mine,'Bearer '+token]]);
    assert.deepEqual(f.writes,[]);
    assert.deepEqual(f.invalidations,[]);
  }
});

test('a failed receipt and public-form read cannot reopen intake; the same-form read can recover',async()=>{
  const failedBoth=fixture(exactReceipt,{readback:503,publicDefinition:500});
  const uncertain=await failedBoth.renderFreshStatus();
  assert.match(uncertain,/<h2 id="receipt-unavailable">Application status temporarily unavailable<[/]h2>/);
  assert.match(uncertain,/Check again before trying to submit an application/);
  assert.doesNotMatch(uncertain,/Application reference|APP-[A-Z0-9]+|>Approved<|Under review|Submit application|Review application cancellation|not currently accepting/);
  const retry=uncertain.match(/href="([^"]+)">Try checking application status again<[/]a>/)?.[1];
  assert.equal(retry,formPage);
  assert.deepEqual(failedBoth.reads,[[formApi,null],[mine,'Bearer '+token]]);
  assert.deepEqual(failedBoth.writes,[]);
  assert.deepEqual(failedBoth.invalidations,[]);

  assert.ok(retry);
  const [, , retrySlug, , retryKey]=new URL(retry,origin).pathname.split('/');
  const recovered=fixture(exactReceipt,{publicDefinition:404,readback:{...exactReceipt,outcome:'ADMITTED'}});
  const restored=await recovered.renderFreshStatus(retrySlug,retryKey);
  assert.match(restored,/>Approved</);
  assert.ok(restored.includes(exactReceipt.reference));
  assert.doesNotMatch(restored,/Submit application|Try checking application status again/);
  assert.deepEqual(recovered.reads,[[formApi,null],[mine,'Bearer '+token]]);
  assert.deepEqual(recovered.writes,[]);
  assert.deepEqual(recovered.invalidations,[]);
  const unauthorized=fixture(exactReceipt,{readback:401});
  const expired=await unauthorized.renderFreshStatus();
  assert.match(expired,/Sign in again to check application status/);
  assert.doesNotMatch(expired,/Try checking application status again|Submit application/);
  const absent=fixture(exactReceipt,{readback:404});
  const clean=await absent.renderFreshStatus();
  assert.match(clean,/Submit application/);
  assert.doesNotMatch(clean,/Try checking application status again|APP-[A-Z0-9]+/);
});

const requiredExactChoice={key:'attendance',label:'Requested grade',required:true,options:['Grade  5','Grade 6 & 7']};

test('a required application choice renders its exact configured value, including interior spaces',async()=>{
  const f=fixture(exactReceipt,{publicDefinition:{...formView,questions:[requiredExactChoice]}});
  const html=await f.renderFreshStatus();
  assert.match(html,/<label for="q-attendance">Requested grade \(required\)<[/]label>/);
  assert.match(html,/<select(?=[^>]*name="q:attendance")(?=[^>]*required="")[^>]*>/);
  assert.match(html,/<option value="" selected="">Select an option<[/]option>/);
  assert.match(html,/<option value="Grade  5">Grade  5<[/]option>/);
  assert.match(html,/<option value="Grade 6 &amp; 7">Grade 6 &amp; 7<[/]option>/);
  const fields=input();
  fields.set('q:attendance',requiredExactChoice.options[0]);
  assert.equal((await f.apply(fields)).kind,'success');
  assert.deepEqual(f.writes,[[upstream,JSON.stringify({applicantName:'Synthetic applicant',answers:{attendance:'Grade  5'}})]]);
});

test('separate intake questions with the same spoken label have distinct visible exact select labels',async()=>{
  const optional={key:'second-choice',label:'Preferred grade',required:false,options:['Grade 6','Grade 7']};
  const unique={key:'route',label:'Travel choice',required:false,options:['Walk','Bus']};
  for(const [firstLabel,firstRequired,secondLabel,secondRequired] of [
    ['Preferred grade',true,'Preferred grade',true],
    ['Préfèrred  grade',true,'PRE\u0301FE\u0300RRED grade',false],
    ['Preferred grade',true,'Preferred grade (required)',false],
  ] as const){
    const first={...requiredExactChoice,label:firstLabel,required:firstRequired};
    const second={...optional,label:secondLabel,required:secondRequired};
    const f=fixture(exactReceipt,{publicDefinition:{...formView,questions:[first,second,unique]}});
    const html=await f.renderFreshStatus();
    const labels=Array.from(html.matchAll(/<label for="q-([^"]+)">([^<]+)<[/]label>/g),([,key,caption])=>[key,caption]);
    assert.deepEqual(labels,[
      [first.key,'Question 1: '+firstLabel+(firstRequired?' (required)':'')],
      [second.key,'Question 2: '+secondLabel+(secondRequired?' (required)':'')],
      [unique.key,'Question 3: Travel choice'],
    ]);
    assert.match(html,/<select(?=[^>]*name="q:attendance")(?=[^>]*required="")[^>]*>/);
    assert.match(html,/<option value="Grade  5">Grade  5<[/]option>/);
    const fields=input();
    fields.set('q:attendance',first.options[0]);
    fields.set('q:'+second.key,second.options[1]);
    assert.equal((await f.apply(fields)).kind,'success');
    assert.deepEqual(f.writes,[[upstream,JSON.stringify({applicantName:'Synthetic applicant',answers:{
      attendance:first.options[0],[second.key]:second.options[1],
    }})]]);
  }
  const uniqueLabels=fixture(exactReceipt,{publicDefinition:{...formView,questions:[requiredExactChoice,unique]}});
  assert.doesNotMatch(await uniqueLabels.renderFreshStatus(),/Question [123]:/);
});

test('a corrupted public definition cannot render multiple controls for the same required answer',async()=>{
  const f=fixture(exactReceipt,{publicDefinition:{...formView,questions:[
    requiredExactChoice,{...requiredExactChoice,label:'Duplicate requested grade'},
  ]}});
  await assert.rejects(f.renderFreshStatus(),{name:'ZodError'});
  assert.deepEqual(f.writes,[]);
  assert.deepEqual(f.invalidations,[]);
});


test('a correctable response preserves the mounted draft but asks for fresh review instead of a native reset',async()=>{
  const f=fixture(400);
  const source=f.form({});
  const result=await source.submitQueued({kind:'idle'},input());
  assert.equal(result.kind,'error');
  assert.match(result.message??'',/required questions/);
  const correction=f.form({state:result});
  assert.deepEqual(correction.resetAttempt(),{prevented:true,reviewed:false});
  assert.equal(correction.fieldsetKey,source.fieldsetKey);
  assert.equal(correction.blocked,false);
  assert.doesNotMatch(correction.html,/checked=""/);
  assert.equal(f.writes.length,1);
});

test('status-only outcomes replace draft field nodes without echoing the values or reopening submission',async()=>{
  for(const [reply,expected] of [[exactReceipt,'success'],[503,'unconfirmed']] as const){
    const f=fixture(reply),source=f.form({});
    const result=await source.submitQueued({kind:'idle'},input());
    assert.equal(result.kind,expected);
    const status=f.form({state:result});
    assert.notEqual(status.fieldsetKey,source.fieldsetKey);
    assert.ok(status.blocked);
    assert.match(status.html,submitDisabled);
    assert.match(status.html,expected==='success'?reloadMarkup:receiptCheckMarkup);
    assert.doesNotMatch(status.html,/Synthetic applicant|APP-[A-Z0-9]+|checked=""/);
    assert.equal(f.writes.length,1);
  }
});


test('configured forms give staff a stable exact applicant link and a closed form still protects owner status',async()=>{
  const staff=fixture();
  const html=await staff.renderManaged();
  const byLabel=Array.from(html.matchAll(/<a[^>]*href="([^"]+)"[^>]*referrerPolicy="no-referrer"[^>]*aria-label="Open applicant page for ([^"]+)"[^>]*>Open applicant page<[/]a>/g));
  assert.deepEqual(byLabel.map((match)=>[match[1],match[2]]),[[formPage,'Grade Five Admission'],
    ['/schools/'+slug+'/apply/grade-six','Grade Six Admission']]);
  assert.match(html,/New applications still require public school branding and open intake/);
  assert.deepEqual(staff.reads,[[memberApi,'Bearer '+token],[pipelinesApi,'Bearer '+token],[managedApi,'Bearer '+token]]);
  assert.deepEqual(staff.writes,[]);
  const destination=new URL(byLabel[0]![1]!,origin);
  assert.equal(destination.origin,origin);
  assert.equal(destination.search,'');
  const [, , linkedSlug, , linkedKey]=destination.pathname.split('/');
  const anonymous=fixture(exactReceipt,{publicDefinition:404,signed:false});
  const publicView=await anonymous.renderFreshStatus(linkedSlug,linkedKey);
  assert.match(publicView,/not currently accepting applications/);
  assert.match(publicView,/Sign in to check application status/);
  assert.doesNotMatch(publicView,/Application reference|APP-[A-Z0-9]+|Submit application/);
  assert.deepEqual(anonymous.reads,[[formApi,null],[publicFormsApi,null]]);

  const owner=fixture(exactReceipt,{publicDefinition:404,readback:{...exactReceipt,outcome:'ADMITTED'}});
  const signedView=await owner.renderFreshStatus(linkedSlug,linkedKey);
  assert.match(signedView,/Application status/);
  assert.match(signedView,new RegExp(exactReceipt.reference));
  assert.doesNotMatch(signedView,/Submit application/);
  assert.deepEqual(owner.reads,[[formApi,null],[mine,'Bearer '+token]]);
  assert.deepEqual(owner.writes,[]);
});

test('saved closed form preview is inert, ordered, exact, and needs only the existing authorized reads',async()=>{
  const school=fixture();
  const html=await school.renderManaged();
  const preview=html.match(/<section[^>]+aria-labelledby="applicant-preview-[^"]+-heading"[^>]*>[\s\S]*?<\/section>/)?.[0];
  assert.ok(preview);
  assert.match(preview,/Grade Five Admission: private applicant preview/);
  assert.match(preview,/Fixture admissions form/);
  assert.match(preview,/Applicant name/);
  assert.match(preview,/Question 1: Cycle \(required\)[\s\S]*Autumn[\s\S]*Spring[\s\S]*Question 2: Cycle[\s\S]*Winter[\s\S]*Summer/);
  assert.match(preview,/<fieldset disabled=""/);
  assert.doesNotMatch(preview,/<(?:a |form|button)| name=|Grade Six Admission/);
  assert.equal((html.match(/private applicant preview/g)??[]).length,1);
  assert.deepEqual(school.reads,[[memberApi,'Bearer '+token],[pipelinesApi,'Bearer '+token],[managedApi,'Bearer '+token]]);
  assert.deepEqual(school.writes,[]);
});

test('configured same-title forms have distinct exact applicant, definition and publication control names',async()=>{
  const titles=['Intake form','INTAKE  FORM'] as const;
  const staff=fixture(exactReceipt,{managedTitles:titles});
  const html=await staff.renderManaged();
  const keys=[formKey,'grade-six'];
  const names=titles.map((title,index)=>title+' (form key '+keys[index]+')');
  const links=Array.from(html.matchAll(/<a[^>]*href="([^"]+)"[^>]*referrerPolicy="no-referrer"[^>]*aria-label="Open applicant page for ([^"]+)"[^>]*>Open applicant page<[/]a>/g),
    ([,href,name])=>({href,name}));
  assert.deepEqual(links,keys.map((key,index)=>({href:'/schools/'+slug+'/apply/'+key,name:names[index]})));
  for(const [index,name] of names.entries()){
    assert.ok(html.includes('<summary aria-label="Review form definition for '+name+'">Review form definition<[/]summary>'.replace('[/]','/')));
    assert.ok(html.includes('aria-label="Publication for '+name+'"'));
    const action=index===0?'Open intake':'Close intake';
    assert.ok(html.includes('aria-label="'+action+' for '+name+'">'+action+'</button>'));
    assert.ok(html.includes('<h3>'+titles[index]+'</h3>'));
  }
  assert.deepEqual(staff.reads,[[memberApi,'Bearer '+token],[pipelinesApi,'Bearer '+token],[managedApi,'Bearer '+token]]);
  assert.deepEqual(staff.writes,[]);
  assert.deepEqual(staff.invalidations,[]);
  const unique=await fixture(exactReceipt,{managedTitles:['Unique grade A','Unique grade B']}).renderManaged();
  assert.match(unique,/aria-label="Publication for Unique grade A"/);
  assert.doesNotMatch(unique,/aria-label="[^"]* \(form key /);
});

test('staff cannot get configured form links without existing admissions configuration permission',async()=>{
  const reviewer=fixture(exactReceipt,{grants:['admissions.read']});
  await assert.rejects(reviewer.renderManaged(),notFound);
  assert.deepEqual(reviewer.reads,[[memberApi,'Bearer '+token]]);
  assert.deepEqual(reviewer.writes,[]);
});


test('configurators can verify the current public list without equating a configured form with public intake',async()=>{
  const requested=fixture(exactReceipt,{publicList:[{formKey:'grade-six',title:'Grade Five Admission'}]});
  const html=await requested.renderManaged('1');
  assert.match(html,/<form(?=[^>]*method="get")(?=[^>]*aria-label="Check public forms list")[^>]*>/);
  assert.match(html,/<input type="hidden" name="verifyPublic" value="1"/);
  assert.match(html,/Check public listing again/);
  assert.match(html,/Grade Five Admission<[/]h3>.*?Public list at time of check: <strong>Not listed<[/]strong>/);
  assert.match(html,/Grade Six Admission<[/]h3>.*?Public list at time of check: <strong>Listed<[/]strong>/);
  assert.doesNotMatch(html,/Application reference|public forms list could not be verified/);
  assert.deepEqual(requested.reads,[[memberApi,'Bearer '+token],[pipelinesApi,'Bearer '+token],[managedApi,'Bearer '+token],[publicFormsApi,null]]);
  assert.equal(requested.writes.length,0);

  const hidden=fixture(exactReceipt,{publicList:404});
  const hiddenView=await hidden.renderManaged('1');
  assert.equal((hiddenView.match(/<strong>Not listed<[/]strong>/g)??[]).length,2);
  assert.doesNotMatch(hiddenView,/<strong>Listed/);
  assert.equal(hidden.reads.filter(([path])=>path===publicFormsApi).length,1);
});

test('public list outages and an invalid or unauthorized query do not claim non-public intake',async()=>{
  for(const publicList of [401,403,503,new DOMException('Private publication timeout','TimeoutError')]){
    const unavailable=fixture(exactReceipt,{publicList});
    const html=await unavailable.renderManaged('1');
    assert.match(html,/role="status">The public forms list could not be verified/);
    assert.doesNotMatch(html,/<strong>(?:Not listed|Listed)<[/]strong>|Private publication timeout/);
    assert.match(html,/Open applicant page/);
    assert.deepEqual(unavailable.reads.at(-1),[publicFormsApi,null]);
    assert.equal(unavailable.writes.length,0);
  }
  for(const query of [undefined,['1','1'],'true']){
    const normal=fixture();
    const html=await normal.renderManaged(query);
    assert.match(html,/>Check public listing<[/]button>/);
    assert.doesNotMatch(html,/Public list at time of check/);
    assert.ok(!normal.reads.some(([path])=>path===publicFormsApi));
  }
  const forbidden=fixture(exactReceipt,{grants:['admissions.read']});
  await assert.rejects(forbidden.renderManaged('1'),notFound);
  assert.deepEqual(forbidden.reads,[[memberApi,'Bearer '+token]]);
});

test('an unconfirmed keyboard submission focuses only the exact status link after the controls go away',async()=>{
  const f=fixture(503);
  const draft=f.form({focusOwner:'inside'});
  const result=await draft.submitQueued({kind:'idle'},input());
  assert.equal(result.kind,'unconfirmed');
  assert.equal(f.form({pending:true}).commitFocus('body'),0);
  const terminal=f.form({state:result});
  assert.equal(terminal.commitFocus('body'),1);
  assert.match(terminal.html,/aria-describedby="application-submission-result"[^>]*>\s*Check application status/);
  assert.match(terminal.html,/<p id="application-submission-result" role="alert"/);
  assert.match(terminal.html,receiptCheckMarkup);
  assert.equal(terminal.commitFocus('body'),1);
  assert.equal(await terminal.submitQueued(result,input()),result);
  assert.equal(f.writes.length,1);
  assert.deepEqual(f.invalidations,[]);
});

test('status focus does not steal from another control or activate on permission denials',async()=>{
  for(const initialOwner of ['inside','outside','body'] as const){
    const f=fixture(503);
    const result=await f.form({focusOwner:initialOwner}).submitQueued({kind:'idle'},input());
    f.form({pending:true}).commitFocus('body');
    const terminal=f.form({state:result});
    assert.equal(terminal.commitFocus(initialOwner==='inside'?'outside':'body'),0);
    assert.equal(terminal.commitFocus('body'),0);
  }
  for(const denial of [401,403,404]){
    const f=fixture(denial);
    const result=await f.form({focusOwner:'inside'}).submitQueued({kind:'idle'},input());
    assert.equal(result.kind,'error');
    const failed=f.form({state:result,simulateSubmit:false});
    assert.doesNotMatch(failed.html,anyStatusMarkup);
    assert.equal(failed.commitFocus('body'),0);
    assert.equal(failed.focusedDetails(),false);
  }
});


test('definite applicant validation returns keyboard focus to the preserved draft, not the receipt path',async()=>{
  const f=fixture(400);
  const initial=f.form({focusOwner:'inside'});
  const draft=input();
  const result=await initial.submitQueued({kind:'idle'},draft);
  assert.equal(result.kind,'error');
  assert.equal(f.form({pending:true,simulateSubmit:false}).commitFocus('body'),0);
  const correction=f.form({state:result,simulateSubmit:false});
  assert.equal(correction.commitFocus('body'),1,'validation should restore a logical keyboard starting point');
  assert.equal(correction.focusedDetails(),true);
  assert.equal(correction.commitFocus('body'),1,'the same response must not steal focus again');
  assert.match(correction.html,/<h2(?=[^>]*id="application-detail")(?=[^>]*tabindex="-1")(?=[^>]*aria-describedby="application-submission-result")[^>]*>Application details<[/]h2>/i);
  assert.ok(correction.html.indexOf('>Application details</h2>') < correction.html.indexOf('name="applicantName"'),'the first input follows the heading');
  assert.match(correction.html,/<p id="application-submission-result" role="alert"[^>]*>Check that you answered all required questions/);
  assert.doesNotMatch(correction.html,anyStatusMarkup);
  assert.equal(correction.fieldsetKey,initial.fieldsetKey,'validation must not replace the draft controls');
  assert.deepEqual(correction.resetAttempt(),{prevented:true,reviewed:false},'only explicit review is cleared');
  assert.deepEqual(f.writes,[[upstream,JSON.stringify({applicantName:'Synthetic applicant',answers:{attendance:'Choice A'}})]]);
  assert.deepEqual(f.invalidations,[]);
});

test('validation does not move focus that started or ended outside the applicant details',async()=>{
  for(const [initialOwner,settledOwner] of [['inside','outside'],['outside','body']] as const){
    const f=fixture(400);
    const result=await f.form({focusOwner:initialOwner}).submitQueued({kind:'idle'},input());
    const correction=f.form({state:result,simulateSubmit:false});
    assert.equal(correction.commitFocus(settledOwner),0);
    assert.equal(correction.focusedDetails(),false);
    assert.equal(correction.commitFocus('body'),0);
    assert.equal(f.writes.length,1);
  }
});


const rangedReceipt={reference:'APP-'+'B'.repeat(32),outcome:'ADMITTED',submittedAt:exactReceipt.submittedAt};
const rangedEnvelope=()=>Response.json(rangedReceipt,{headers:{'Content-Range':'bytes 0-120/171'}});

test('a ranged synchronous-looking applicant POST cannot confirm receipt or replay submitted fields',async()=>{
  const f=fixture(rangedEnvelope());
  const original=f.form({}),fields=input();
  // An intentionally unanswered optional choice must stay absent on the wire.
  fields.set('q:route','');
  const result=await original.submitQueued({kind:'idle'},fields);
  assert.equal(result.kind,'unconfirmed');
  assert.match(result.message??'',/Check application status for a receipt/);
  assert.doesNotMatch(result.message??'',/Application received|Approved|APP-/);
  assert.equal(await original.submitQueued(result,fields),result);
  assert.deepEqual(f.writes,[[upstream,JSON.stringify({applicantName:'Synthetic applicant',answers:{attendance:'Choice A'}})]]);
  assert.deepEqual(f.reads,[]);
  assert.deepEqual(f.invalidations,[]);
});

test('after uncertain application submission, ranged owner read never presents the wrong receipt and exact fresh check succeeds',async()=>{
  let n=0;
  const f=fixture(new DOMException('Synthetic lost write reply','TimeoutError'),{readback:()=>++n===1?rangedEnvelope():Response.json(exactReceipt)});
  const original=f.form({});
  const unconfirmed=await original.submitQueued({kind:'idle'},input());
  assert.equal(unconfirmed.kind,'unconfirmed');
  const statusEntry=f.form({state:unconfirmed}).html;
  assert.match(statusEntry,receiptCheckMarkup);
  assert.match(statusEntry,/>\s*Check application status\s*<[/]a>/);
  assert.deepEqual(f.reads,[]);
  const neutral=await f.renderFreshStatus(slug,formKey,'receipt');
  assert.match(neutral,/We couldn’t verify the receipt/);
  assert.ok(neutral.includes('href="'+receiptEntry+'">Check this receipt again</a>'));
  assert.doesNotMatch(neutral,/Application reference|Approved|Under review|APP-|Submit application|Review application cancellation/);
  assert.deepEqual(f.reads,[[mine,'Bearer '+token]]);
  const verified=await f.renderFreshStatus(slug,formKey,'receipt');
  assert.match(verified,new RegExp(exactReceipt.reference));
  assert.doesNotMatch(verified,new RegExp(rangedReceipt.reference));
  assert.doesNotMatch(verified,/Under review|>Approved<|Submit application/);
  assert.deepEqual(f.reads,[[mine,'Bearer '+token],[mine,'Bearer '+token]]);
  assert.equal(f.writes.length,1);
  assert.deepEqual(f.invalidations,[]);
});


test('a partial anonymous list cannot certify a configured form as listed or not listed',async()=>{
  const f=fixture(exactReceipt,{publicList:Response.json([{formKey:'grade-six',title:'Grade Six Admission'}],
    {headers:{'Content-Range':'items 0-0/10'}})});
  const html=await f.renderManaged('1');
  assert.match(html,/role="status">The public forms list could not be verified/);
  assert.match(html,/Open applicant page/);
  assert.doesNotMatch(html,/<strong>(?:Not listed|Listed)<[/]strong>/);
  assert.deepEqual(f.reads,[[memberApi,'Bearer '+token],[pipelinesApi,'Bearer '+token],
    [managedApi,'Bearer '+token],[publicFormsApi,null]]);
  assert.equal(f.writes.length,0);
});

test('the real ambiguous-submit status link stays read-only across an initial genuine missing receipt and later receipt',async()=>{
  let observations=0;
  const f=fixture(503,{publicDefinition:formView,readback:()=>++observations===1
    ? new Response(null,{status:404}) : Response.json(exactReceipt)});
  const state=await f.apply();
  assert.equal(state.kind,'unconfirmed');
  const entry=f.form({state}).html.match(/href="([^"]+)">\s*Check application status\s*<\/a>/)?.[1];
  assert.equal(entry,receiptEntry);
  const target=new URL(entry!,origin);
  const view=target.searchParams.get('view')!;
  const missing=await f.renderFreshStatus(slug,formKey,view);
  assert.match(missing,/No receipt was available when we checked/);
  assert.ok(missing.includes('href="'+receiptEntry+'">Check this receipt again</a>'));
  assert.doesNotMatch(missing,/Application details|Submit application|Application reference|APP-[A-Z0-9]+/);
  assert.doesNotMatch(missing,new RegExp('href="'+formPage+'"'));
  const found=await f.renderFreshStatus(slug,formKey,view);
  assert.match(found,new RegExp(exactReceipt.reference));
  assert.doesNotMatch(found,/Submit application|Under review|>Approved<|Review application cancellation/);
  assert.deepEqual(f.reads,[[mine,'Bearer '+token],[mine,'Bearer '+token]]);
  assert.equal(f.writes.length,1);
  assert.deepEqual(f.invalidations,[]);
});

test('receipt check has no public reads, resumption or private leakage on unrelated or ambiguous input',async()=>{
  const invalid=fixture();
  for(const view of [['receipt','receipt'],['receipt','other'],'wrong','receipt ','']){
    await assert.rejects(invalid.renderFreshStatus(slug,formKey,view),notFound);
  }
  await assert.rejects(invalid.renderFreshStatus(slug,formKey,'receipt',{reference:exactReceipt.reference}),notFound);
  assert.deepEqual(invalid.reads,[]);
  for(const config of [{signed:false},{readback:401}]){
    const f=fixture(exactReceipt,config);
    const html=await f.renderFreshStatus(slug,formKey,'receipt');
    assert.match(html,/applyView=receipt-check/);
    assert.match(html,/same verified account/);
    assert.doesNotMatch(html,/Application reference|Submit application|APP-[A-Z0-9]+/);
    assert.deepEqual(f.reads,config.signed===false?[]:[[mine,'Bearer '+token]]);
    assert.deepEqual(f.writes,[]);
  }
  const denied=fixture(exactReceipt,{readback:403});
  await assert.rejects(denied.renderFreshStatus(slug,formKey,'receipt'),{status:403});
  assert.deepEqual(denied.reads,[[mine,'Bearer '+token]]);
});
