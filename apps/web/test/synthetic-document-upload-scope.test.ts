import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { isValidElement, type ReactElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/admission-document-content-contracts.ts';

const external=createRequire(import.meta.url);
const component=new URL('../app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]/upload-form.tsx',import.meta.url);
const idA='8ea71c4a-c241-475b-93ca-ac7878918221', idB='10998712-0875-4fff-a17b-c1fc82301202';
const caseBase='/workspace/52966702-0fbd-4b86-a534-000000000001/admissions/';
const scope=(caseId:string,docId:string)=>{
  const path=caseBase+caseId+'/test-documents/'+docId;
  return {url:path+'/content',docId,statusUrl:path+'?after=2abeb7c8-dfcb-4edd-8c81-bd92b3853c1b&caseListAfter=59755b70-1673-4746-b31e-41a40a20a82c'};
};
const oldSlot=scope('22c0db69-f8a6-4e86-a380-63f89370aba4',idA), other=scope('540fb019-386d-4c8e-a210-1e6c99ab6ab9',idB);
const prefix=new Uint8Array([37,80,68,70,45,49,46,52]);
type Slot=ReturnType<typeof scope>;
type Form={contains: (node:unknown)=>boolean; ownerDocument:{activeElement:unknown;body:unknown}; reset:()=>void};
type FormEvent={currentTarget:Form;preventDefault:()=>void};
type View=ReactElement<{onSubmit?: (event:FormEvent)=>Promise<void>}>;

function deferred<T>() {
  let resolve!: (value:T)=>void;
  const promise=new Promise<T>(accept=>{resolve=accept;});
  return {promise,resolve};
}

function harness(send:(url:string,options:RequestInit)=>Promise<Response>) {
  const calls:{url:string;signal:AbortSignal}[]=[];
  const timers=new Map<number,()=>void>();
  let serial=0;
  let file: File;
  let focused=0;
  let resets=0;
  type Frame={slots:unknown[]; index:number; layouts:(()=>void)[]; effects:(()=>void)[];
    teardown:(()=>void)[]; started:boolean};
  const frame=():Frame=>({slots:[],index:0,layouts:[],effects:[],teardown:[],started:false});
  const outer=frame();
  let selected:{key:string|null;child:Frame}|null=null;
  let running=outer;

  const {outputText,diagnostics}=ts.transpileModule(readFileSync(component,'utf8'),{fileName:component.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022}});
  assert.deepEqual(diagnostics,[]);
  const js: {SyntheticUploadForm?: (props:Slot)=>View}={};
  // Deterministic hook/effect scheduler for this client unit. It models only
  // committed render/keys and layout cleanup, not real browser navigation.
  const react={
    useSyncExternalStore:()=>true,
    useRef:(initial:unknown)=>{
      const n=running.index++;
      return running.slots[n]??=( {current:initial} );
    },
    useState:(initial:unknown)=>{
      const instance=running,n=instance.index++;
      if (!(n in instance.slots)) instance.slots[n]=initial;
      return [instance.slots[n],(value:unknown)=>{instance.slots[n]=value;}];
    },
    useLayoutEffect:(fn:()=>()=>void)=>{if(!running.started)running.layouts.push(()=>running.teardown.push(fn()));},
    useEffect:(fn:()=>void)=>{running.effects.push(fn);},
  };
  const fetch=async(url:string,options:RequestInit)=>{
    assert.equal(options.method,'PUT');
    assert.equal(options.credentials,'same-origin');
    assert.equal(options.cache,'no-store');
    assert.ok(options.signal);
    assert.ok(options.body instanceof File);
    calls.push({url,signal:options.signal});
    return send(url,options);
  };
  const fields=function(){
    return {get:(name:string)=>name==='file'?file:name==='synthetic'?'yes':null};
  };
  const req=(name:string)=>{
    if(name==='react')return react;
    if(name==='react/jsx-runtime')return external(name);
    assert.ok(name.endsWith('/admission-document-content-contracts'),name);
    return contracts;
  };
  compileFunction(outputText,['require','exports','fetch','FormData','setTimeout','clearTimeout'])(
    req,js,fetch,fields,(callback:()=>void,ms:number)=>{assert.equal(ms,30_000);timers.set(++serial,callback);return serial;},
    (timer:number)=>timers.delete(timer));
  assert.ok(js.SyntheticUploadForm);
  const render=js.SyntheticUploadForm;
  function run(target:Frame,fn:(s:Slot)=>View,slot:Slot) {
    running=target;target.index=0;
    const view=fn(slot);
    assert.ok(isValidElement(view));
    target.layouts.splice(0).forEach(call=>call());
    target.started=true;
    target.effects.splice(0).forEach(call=>call());
    return view;
  }
  function show(slot:Slot) {
    const rendered=run(outer,render,slot);
    if(typeof rendered.type!=='function')return rendered;
    if(!selected||selected.key!==rendered.key) {
      selected?.child.teardown.forEach(close=>close());
      selected={key:rendered.key,child:frame()};
    }
    return run(selected.child,rendered.type as (p:Slot)=>View,slot);
  }
  const form:Form={contains:()=>true,ownerDocument:{activeElement:{},body:{}},reset:()=>{resets++;}};
  function choose(delay?:Promise<ArrayBuffer>) {
    // In-memory canary signature only; not a stored or real admissions file.
    file=new File([prefix],'synthetic.pdf',{type:'application/pdf'});
    if(delay)Object.defineProperty(file,'slice',{value:()=>({arrayBuffer:()=>delay})});
  }
  function submit(view:View) {
    assert.equal(view.type,'form');assert.ok(view.props.onSubmit);
    return view.props.onSubmit({currentTarget:form,preventDefault:()=>{focused++;}});
  }
  const dispose=()=>{selected?.child.teardown.forEach(close=>close());selected=null;outer.teardown.forEach(close=>close());};
  return {show,choose,submit,dispose,calls,timers,resets:()=>resets,handled:()=>focused,
    html:(slot:Slot)=>renderToStaticMarkup(show(slot))};
}

test('leaving the exact synthetic slot during signature check never starts the abandoned PUT',async()=>{
  const bytes=deferred<ArrayBuffer>(), h=harness(async()=>new Response(null,{status:409}));
  h.choose(bytes.promise);
  const work=h.submit(h.show(oldSlot));
  h.dispose();
  bytes.resolve(prefix.buffer);
  await work;
  assert.equal(h.handled(),1);
  assert.deepEqual(h.calls,[]);
  assert.equal(h.resets(),0);
});

test('switching case with same document id aborts old transfer and ignores late receipt headers',async()=>{
  const late=deferred<Response>(),started=deferred<void>();
  const h=harness(async()=>{started.resolve();return late.promise;});
  h.choose();
  const work=h.submit(h.show(oldSlot));
  await started.promise;
  const sameDocElsewhere=scope('540fb019-386d-4c8e-a210-1e6c99ab6ab9',oldSlot.docId);
  h.show(sameDocElsewhere);
  const reply=Response.json({id:idA,state:'SCANNING'},{status:201});
  let parsed=false;
  const original=reply.json.bind(reply);
  reply.json=async()=>{parsed=true;return original();};
  late.resolve(reply);
  await work;
  assert.equal(h.calls[0]?.url,oldSlot.url);
  assert.equal(h.calls[0]?.signal.aborted,true);
  assert.equal(parsed,false);
  assert.equal(h.timers.size,0);
  assert.equal(h.resets(),0);
  const current=h.html(sameDocElsewhere);
  assert.doesNotMatch(current,/Test file received|Upload could not be confirmed|<fieldset disabled/);
  assert.match(current,/Refresh slot status/);
  assert.ok(current.includes(sameDocElsewhere.statusUrl.replaceAll('&','&amp;')));
  assert.equal(h.calls.length,1);
});

test('switching document during receipt parsing cannot reset or mark the new slot as uploaded',async()=>{
  const arrived=deferred<void>(),body=deferred<unknown>();
  const h=harness(async()=>{
    const reply=Response.json({id:idA,state:'SCANNING'},{status:201});
    reply.json=()=>{arrived.resolve();return body.promise;};
    return reply;
  });
  h.choose();
  const work=h.submit(h.show(oldSlot));
  await arrived.promise;
  h.show(other);
  body.resolve({id:idA,state:'SCANNING'});
  await work;
  assert.equal(h.calls[0]?.signal.aborted,true);
  assert.equal(h.resets(),0);
  assert.equal(h.calls.length,1);
  assert.doesNotMatch(h.html(other),/Test file received|awaiting a scan verdict/);
});

test('a current-slot confirmation still locks one PUT and offers only the exact status refresh',async()=>{
  const h=harness(async()=>Response.json({id:idA,state:'SCANNING'},{status:201}));
  h.choose();
  await h.submit(h.show(oldSlot));
  await h.submit(h.show(oldSlot));
  const html=h.html(oldSlot);
  assert.match(html,/Test file received.*awaiting a scan verdict/);
  assert.match(html,/<fieldset disabled/);
  assert.ok(html.includes(oldSlot.statusUrl.replaceAll('&','&amp;')));
  assert.equal(h.resets(),1);
  assert.equal(h.calls.length,1);
  assert.equal(h.timers.size,0);
});

test('a timed-out current-slot transfer is unconfirmed and never becomes a late success',async()=>{
  const late=deferred<Response>(),started=deferred<void>();
  const h=harness(async()=>{started.resolve();return late.promise;});
  h.choose();
  const work=h.submit(h.show(oldSlot));
  await started.promise;
  assert.equal(h.timers.size,1);
  for(const timeout of h.timers.values())timeout();
  late.resolve(Response.json({id:idA,state:'SCANNING'},{status:201}));
  await work;
  const html=h.html(oldSlot);
  assert.match(html,/Upload could not be confirmed/);
  assert.match(html,/<fieldset disabled/);
  assert.doesNotMatch(html,/Test file received/);
  assert.equal(h.calls.length,1);
  assert.equal(h.timers.size,0);
});
